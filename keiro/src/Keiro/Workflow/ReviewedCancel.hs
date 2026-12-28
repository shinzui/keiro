-- | A review is a portable observation. Only the transaction that appends
-- the marker can decide whether it still describes the requested execution.
module Keiro.Workflow.ReviewedCancel
  ( WorkflowKey,
    WorkflowExpectation (..),
    CancellationReview (..),
    ReviewRefusal (..),
    previewWorkflowCancellation,
    CancellationRequest (..),
    CancellationReceipt (..),
    CancellationDelivery (..),
    WithheldReason (..),
    ReviewedCancellationOutcome (..),
    cancelReviewedWorkflow,
  )
where

import Contravariant.Extras (contrazip2, contrazip4)
import Data.Aeson qualified as A
import Data.Aeson.KeyMap qualified as KM
import Data.Functor.Compose (Compose (..))
import Data.Functor.Contravariant ((>$<))
import Data.Int (Int16, Int32)
import Data.List (nub, sortOn)
import Data.Maybe (catMaybes)
import Data.Text qualified as Text
import Data.UUID (UUID)
import Data.UUID qualified as UUID
import Effectful (Eff, IOE, (:>))
import Effectful.Exception (throwIO)
import Hasql.Decoders qualified as D
import Hasql.Encoders qualified as E
import Hasql.Statement (preparable)
import Keiro.Prelude hiding (indexed, op, review)
import Keiro.Workflow.Child.Cancel (cancellationEnvelope)
import Keiro.Workflow.Child.Schema (lockChildRegistrationTx, markChildCancelledTx)
import Keiro.Workflow.Identity (readStoredWorkflowIdentity, storedWorkflowCoordinates)
import Keiro.Workflow.Instance.Schema (WorkflowStatus (..), statusFromText, updateReviewedInstanceTx)
import Keiro.Workflow.Journal (JournalAppendOutcome (..), deterministicJournalId, lockLifecycleTx, prepareJournalAppendWithWriter)
import Keiro.Workflow.Schema (lockWorkflowStepTx, workflowLifecycleMarkersTx, workflowStepLockKey)
import Keiro.Workflow.Types hiding (generation)
import Kiroku.Store.Effect (Store)
import Kiroku.Store.Transaction (runTransaction)
import Kiroku.Store.Types (EventId (..))
import "hasql-transaction" Hasql.Transaction qualified as Tx

type WorkflowKey = (WorkflowName, WorkflowId)

-- | The incarnation stays fixed across rotation and changes on recreation.
data WorkflowExpectation = WorkflowExpectation
  { key :: !WorkflowKey,
    generation :: !Int32,
    incarnation :: !UUID
  }
  deriving stock (Eq, Show, Generic)

-- | 'Nothing' explicitly asserts that the target has no parent link.
data CancellationReview = CancellationReview
  { target :: !WorkflowExpectation,
    parent :: !(Maybe (WorkflowExpectation, Text))
  }
  deriving stock (Eq, Show, Generic)

data ReviewRefusal
  = ReviewTargetMissing
  | ReviewParentUnavailable
  | CollectionStarted
  | ReviewUnsafeIdentity
  | ReviewInvalidAttribution
  | ReviewInconsistentEvidence
  deriving stock (Eq, Show)

instance ToJSON WorkflowExpectation where
  toJSON (WorkflowExpectation (name, wid) gen token) =
    A.object
      [ "name" A..= unWorkflowName name,
        "id" A..= unWorkflowId wid,
        "generation" A..= gen,
        "incarnation" A..= token
      ]

instance FromJSON WorkflowExpectation where
  parseJSON = A.withObject "WorkflowExpectation" $ \o -> do
    name <- o A..: "name"
    wid <- o A..: "id"
    gen <- o A..: "generation"
    token <- o A..: "incarnation"
    unless (KM.size o == 4 && gen >= 0) (fail "invalid workflow expectation")
    coords <- either (fail . show) pure (readStoredWorkflowIdentity name wid)
    pure (WorkflowExpectation coords gen token)

instance ToJSON CancellationReview where
  toJSON (CancellationReview subject owner) =
    A.object ["version" A..= (1 :: Int), "target" A..= subject, "parent" A..= owner]

instance FromJSON CancellationReview where
  parseJSON = A.withObject "CancellationReview" $ \o -> do
    version <- o A..: "version"
    review <- CancellationReview <$> o A..: "target" <*> o A..: "parent"
    unless
      (KM.size o == 3 && version == (1 :: Int) && canonical review)
      (fail "invalid cancellation review")
    pure review

canonical :: CancellationReview -> Bool
canonical (CancellationReview subject owner) = case owner of
  Nothing -> True
  Just (p, step) -> key p /= key subject && step == childResultStepName (snd (key subject))

data InstanceEvidence = InstanceEvidence !WorkflowExpectation !Text !Int16 !Bool

data Link = Link !WorkflowKey !Text !Text

data Evidence = Evidence !InstanceEvidence !(Maybe Link) !(Maybe InstanceEvidence)

-- | One statement snapshot, including the link even when its parent is gone.
readEvidence :: WorkflowKey -> Tx.Transaction (Maybe Evidence)
readEvidence (name, wid) =
  Tx.statement (unWorkflowName name, unWorkflowId wid) $
    preparable
      """
      SELECT w.workflow_name,w.workflow_id,w.generation,w.incarnation,w.status,w.stream_share,w.gc_started,
             c.parent_name,c.parent_id,c.await_step,c.status,
             p.workflow_name,p.workflow_id,p.generation,p.incarnation,p.status,p.stream_share,p.gc_started
      FROM keiro.keiro_workflows w
      LEFT JOIN keiro.keiro_workflow_children c ON (c.child_name,c.child_id)=(w.workflow_name,w.workflow_id)
      LEFT JOIN keiro.keiro_workflows p ON (p.workflow_name,p.workflow_id)=(c.parent_name,c.parent_id)
      WHERE w.workflow_name=$1 AND w.workflow_id=$2
      """
      (contrazip2 textParam textParam)
      (D.rowMaybe (Evidence <$> instanceFields col <*> getCompose link <*> getCompose (instanceFields optional)))
  where
    link =
      Link
        <$> (storedWorkflowCoordinates <$> optional D.text <*> optional D.text)
        <*> optional D.text
        <*> optional D.text
    optional = Compose . D.column . D.nullable

instanceFields :: (Applicative f) => (forall a. D.Value a -> f a) -> f InstanceEvidence
instanceFields field =
  InstanceEvidence
    <$> ( WorkflowExpectation
            <$> (storedWorkflowCoordinates <$> field D.text <*> field D.text)
            <*> field D.int4
            <*> field D.uuid
        )
    <*> field D.text
    <*> field D.int2
    <*> field D.bool

col :: D.Value a -> D.Row a
col = D.column . D.nonNullable

textParam :: E.Params Text
textParam = E.param (E.nonNullable E.text)

previewWorkflowCancellation :: (Store :> es) => WorkflowName -> WorkflowId -> Eff es (Either ReviewRefusal CancellationReview)
previewWorkflowCancellation name wid = runTransaction (inspect <$> readEvidence (name, wid))

inspect :: Maybe Evidence -> Either ReviewRefusal CancellationReview
inspect Nothing = Left ReviewTargetMissing
inspect (Just (Evidence row link owner)) = do
  subject <- checkInstance row
  binding <- case (link, owner) of
    (Nothing, Nothing) -> Right Nothing
    (Just _, Nothing) -> Left ReviewParentUnavailable
    (Just (Link coords step status), Just p) -> do
      expected <- checkInstance p
      unless (key expected == coords && knownStatus status && status /= "suspended") (Left ReviewInconsistentEvidence)
      Right (Just (expected, step))
    _ -> Left ReviewInconsistentEvidence
  let review = CancellationReview subject binding
  unless (canonical review) (Left ReviewInconsistentEvidence)
  pure review
  where
    knownStatus s = s `elem` ["running", "suspended", "completed", "failed", "cancelled"]
    checkInstance (InstanceEvidence expected@(WorkflowExpectation (n, i) gen _) status share collecting)
      | collecting = Left CollectionStarted
      | share /= 0 || isJust (storedIdentityProblem (unWorkflowName n) (unWorkflowId i)) = Left ReviewUnsafeIdentity
      | gen < 0 || not (knownStatus status) = Left ReviewInconsistentEvidence
      | otherwise = Right expected

-- | Persist the request before submission. The attribution is an opaque,
-- non-secret reference, never a credential or proof of authority.
data CancellationRequest = CancellationRequest
  { cancellationReview :: !CancellationReview,
    operationId :: !UUID,
    attribution :: !Text
  }
  deriving stock (Eq, Show, Generic)

instance ToJSON CancellationRequest where
  toJSON (CancellationRequest review op ref) =
    A.object ["version" A..= (1 :: Int), "review" A..= review, "operationId" A..= op, "attribution" A..= ref]

instance FromJSON CancellationRequest where
  parseJSON = A.withObject "CancellationRequest" $ \o -> do
    version <- o A..: "version"
    req <- CancellationRequest <$> o A..: "review" <*> o A..: "operationId" <*> o A..: "attribution"
    unless
      (KM.size o == 4 && version == (1 :: Int) && validAttribution req)
      (fail "invalid cancellation request")
    pure req

validAttribution :: CancellationRequest -> Bool
validAttribution req = not (Text.null ref || Text.any (== '\0') ref)
  where
    ref = attribution req

data WithheldReason = ParentFailed | ParentCancelled
  deriving stock (Eq, Show)

data CancellationDelivery
  = NoParent
  | Delivered
  | DeliveryAlreadyPresent
  | DeliveryWithheld !WithheldReason
  deriving stock (Eq, Show)

data CancellationReceipt = CancellationReceipt
  { request :: !CancellationRequest,
    receiptTime :: !UTCTime,
    markerId :: !EventId,
    delivery :: !CancellationDelivery
  }
  deriving stock (Eq, Show, Generic)

data ReviewedCancellationOutcome
  = CancellationAccepted !CancellationReceipt
  | CancellationReplayed !CancellationReceipt
  | CancellationKeyConflict
  | CancellationAlreadyTerminal !WorkflowStatus
  | CancellationMissing
  | CancellationStale
  | CancellationUnsupported !ReviewRefusal
  deriving stock (Eq, Show)

-- Read the exact typed request back. Never use the newly prepared timestamp
-- or the deterministic event ID as evidence that this operation won.
lookupReceipt :: UUID -> Tx.Transaction (Maybe CancellationReceipt)
lookupReceipt op =
  Tx.statement op $
    preparable
      """
      SELECT target_name,target_id,target_generation,target_incarnation,
             parent_name,parent_id,parent_generation,parent_incarnation,await_step,
             attribution,recorded_at,marker_id,COALESCE(withheld_reason,delivery)
      FROM keiro.keiro_workflow_cancellation_receipts WHERE operation_id=$1
      """
      (E.param (E.nonNullable E.uuid))
      ( D.rowMaybe
          ( CancellationReceipt
              <$> req
              <*> col D.timestamptz
              <*> (EventId <$> col D.uuid)
              <*> col (D.refine decodeDelivery D.text)
          )
      )
  where
    req =
      CancellationRequest
        <$> (CancellationReview <$> coords col <*> getCompose ((,) <$> coords opt <*> opt D.text))
        <*> pure op
        <*> col D.text
    opt = Compose . D.column . D.nullable
    coords :: (Applicative f) => (forall a. D.Value a -> f a) -> f WorkflowExpectation
    coords field =
      WorkflowExpectation
        <$> (storedWorkflowCoordinates <$> field D.text <*> field D.text)
        <*> field D.int4
        <*> field D.uuid
    decodeDelivery = \case
      "no_parent" -> Right NoParent
      "delivered" -> Right Delivered
      "already_present" -> Right DeliveryAlreadyPresent
      "failed" -> Right (DeliveryWithheld ParentFailed)
      "cancelled" -> Right (DeliveryWithheld ParentCancelled)
      other -> Left ("unexpected cancellation delivery: " <> other)

-- Use the returned timestamp so the first answer and every retry have
-- precisely PostgreSQL's timestamp precision. A suppressed insert is an error.
insertReceipt :: CancellationRequest -> UTCTime -> EventId -> CancellationDelivery -> Tx.Transaction CancellationReceipt
insertReceipt req now eid@(EventId marker) result =
  Tx.statement () $
    preparable
      """
      INSERT INTO keiro.keiro_workflow_cancellation_receipts
        (operation_id,attribution,target_name,target_id,target_generation,target_incarnation,
         parent_name,parent_id,parent_generation,parent_incarnation,await_step,
         recorded_at,marker_id,delivery,withheld_reason)
      VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14,$15)
      RETURNING recorded_at
      """
      ( val E.uuid (operationId req)
          <> val E.text (attribution req)
          <> val E.text (name subject)
          <> val E.text (wid subject)
          <> val E.int4 (generation subject)
          <> val E.uuid (incarnation subject)
          <> opt E.text (name <$> p)
          <> opt E.text (wid <$> p)
          <> opt E.int4 (generation <$> p)
          <> opt E.uuid (incarnation <$> p)
          <> opt E.text (snd <$> owner)
          <> val E.timestamptz now
          <> val E.uuid marker
          <> val E.text kind
          <> opt E.text why
      )
      (D.singleRow ((\t -> CancellationReceipt req t eid result) <$> col D.timestamptz))
  where
    CancellationReview subject owner = cancellationReview req
    name = unWorkflowName . fst . key
    wid = unWorkflowId . snd . key
    p = fst <$> owner
    val encoder value = const value >$< E.param (E.nonNullable encoder)
    opt encoder value = const value >$< E.param (E.nullable encoder)
    (kind, why) = case result of
      NoParent -> ("no_parent", Nothing)
      Delivered -> ("delivered", Nothing)
      DeliveryAlreadyPresent -> ("already_present", Nothing)
      DeliveryWithheld ParentFailed -> ("withheld", Just "failed")
      DeliveryWithheld ParentCancelled -> ("withheld", Just "cancelled")

-- A retry always starts from receipt lookup against the same request.
-- No branch follows a new generation or repairs another writer's effects.
data Decision = Finish !ReviewedCancellationOutcome | Reclassify | WaitForParent !WorkflowExpectation | Conflict !Text

type CheckedAppend = Tx.Transaction (JournalAppendOutcome, Maybe Bool)

prepareChecked :: (IOE :> es) => WorkflowExpectation -> WorkflowJournalEvent -> WorkflowStatus -> Eff es CheckedAppend
prepareChecked (WorkflowExpectation (n, w) gen token) event status =
  prepareJournalAppendWithWriter
    Nothing
    n
    w
    (fromIntegral gen)
    event
    (updateReviewedInstanceTx (unWorkflowId w) (unWorkflowName n) gen token status)

lockStep :: WorkflowExpectation -> Text -> Tx.Transaction ()
lockStep (WorkflowExpectation (n, w) gen _) step =
  lockWorkflowStepTx (workflowStepLockKey (unWorkflowId w) (unWorkflowName n) (fromIntegral gen) step)

markers :: WorkflowExpectation -> Tx.Transaction [Text]
markers (WorkflowExpectation (n, w) gen _) =
  workflowLifecycleMarkersTx (unWorkflowId w) (unWorkflowName n) (fromIntegral gen)

-- Compare raw coordinates first. A changed link is stale even if its new
-- await step would itself be refused by preview.
compareReview :: CancellationReview -> Maybe Evidence -> Either ReviewedCancellationOutcome Evidence
compareReview _ Nothing = Left CancellationMissing
compareReview expected@(CancellationReview subject owner) actual@(Just evidence@(Evidence (InstanceEvidence observed _ _ _) link _)) = do
  let binding (Link coords step _) = (coords, step)
  unless (subject == observed && fmap binding link == fmap (\(p, step) -> (key p, step)) owner) (Left CancellationStale)
  case inspect actual of
    Left CollectionStarted -> Left CancellationStale
    Left ReviewParentUnavailable -> Left CancellationStale
    Left why -> Left (CancellationUnsupported why)
    Right current | current /= expected -> Left CancellationStale
    Right _ -> Right evidence

inconsistent :: ReviewedCancellationOutcome
inconsistent = CancellationUnsupported ReviewInconsistentEvidence

-- Terminal evidence must agree. Completion may precede its link update,
-- and historical link-only decisions must not be claimed by a new command.
winner :: InstanceEvidence -> Maybe Link -> [Text] -> Either ReviewedCancellationOutcome (Maybe WorkflowStatus)
winner (InstanceEvidence _ status _ _) link indexed
  | continuedAsNewStepName `elem` indexed = Left CancellationStale
  | otherwise = do
      marker <- case indexed of
        [] -> Right Nothing
        [k]
          | k == completedStepName -> Right (Just WfCompleted)
          | k == cancelledStepName -> Right (Just WfCancelled)
          | k == failedStepName -> Right (Just WfFailed)
        _ -> Left inconsistent
      let terminal s = if s `elem` ["running", "suspended"] then Nothing else Just (statusFromText s)
          childStatus (Link _ _ s) = terminal s
      case nub (catMaybes [marker, terminal status, link >>= childStatus]) of
        [] -> Right Nothing
        [outcome] -> Right (Just outcome)
        _ -> Left inconsistent

rollback :: Decision -> Tx.Transaction Decision
rollback decision = decision <$ Tx.condemn

-- | Submit or recover one persisted request. Only the original command can
-- recover its receipt, including after the workflow itself has been collected.
cancelReviewedWorkflow :: (IOE :> es, Store :> es) => CancellationRequest -> Eff es ReviewedCancellationOutcome
cancelReviewedWorkflow req = do
  now <- liftIO getCurrentTime
  append <- prepareChecked subject (WorkflowCancelled now) WfCancelled
  wake <- traverse (\(p, _) -> prepareChecked p (StepRecorded resultStep cancellationEnvelope now) WfRunning) owner
  let submit rechecking =
        runTransaction (attempt now append wake rechecking) >>= \case
          Finish outcome -> pure outcome
          Conflict why -> throwIO (WorkflowJournalAppendError why)
          Reclassify -> submit True
          WaitForParent p -> do
            -- Never block on a collector with the child link held. After
            -- rollback we can wait, then start again at receipt lookup.
            _ <- runTransaction (holdParent False p)
            submit False
  submit False
  where
    review@(CancellationReview subject owner) = cancellationReview req
    WorkflowExpectation (n, w) g _ = subject
    op = operationId req
    resultStep = childResultStepName w
    eid = deterministicJournalId n w (fromIntegral g) cancelledStepName
    attempt now append wake rechecking = do
      lockWorkflowStepTx ("keiro:reviewed-cancellation:" <> UUID.toText op)
      lookupReceipt op >>= \case
        Just receipt -> pure . Finish $ if request receipt == req then CancellationReplayed receipt else CancellationKeyConflict
        Nothing
          | not (validAttribution req) -> pure (Finish (CancellationUnsupported ReviewInvalidAttribution))
          | any ((== key subject) . key . fst) owner -> pure (Finish inconsistent)
          | otherwise -> do
              let targets = subject : maybe [] (pure . fst) owner
              for_ (sortOn (\e -> (key e, generation e)) targets) $ \(WorkflowExpectation (name, wid) gen _) ->
                lockLifecycleTx name wid (fromIntegral gen)
              lockChildRegistrationTx (unWorkflowId w) (unWorkflowName n)
              lockStep subject cancelledStepName
              for_ owner $ \(p, _) -> lockStep p resultStep
              evidence <- readEvidence (key subject)
              indexed <- markers subject
              parentIndexed <- maybe (pure []) (markers . fst) owner
              let eligible = do
                    Evidence row link parentRow <- compareReview review evidence
                    parentWinner <- maybe (Right Nothing) (\p -> winner p Nothing parentIndexed) parentRow
                    result <- winner row link indexed
                    for_ result (Left . CancellationAlreadyTerminal)
                    when rechecking (Left inconsistent)
                    pure parentWinner
              case eligible of
                Left outcome -> pure (Finish outcome)
                Right parentWinner ->
                  append >>= \case
                    (JournalAppended _, Just True) -> case (owner, wake) of
                      (Nothing, Nothing) -> finish now NoParent
                      (Just (p, _), Just publish) -> do
                        changed <- markChildCancelledTx (unWorkflowId w) (unWorkflowName n)
                        if not changed
                          then rollback Reclassify
                          else do
                            current <- readEvidence (key subject)
                            case compareReview review current of
                              Right (Evidence _ (Just (Link _ _ "cancelled")) _) ->
                                deliver now p parentWinner publish
                              _ -> rollback Reclassify
                      _ -> rollback (Finish inconsistent)
                    (JournalAppendConflict err, _) -> rollback (Conflict (Text.pack (show err)))
                    (JournalRefusedParked _, _) -> rollback (Finish inconsistent)
                    _ -> rollback Reclassify

    -- A completed parent can accept an ordinary step without changing its
    -- summary. Failure and cancellation withhold the wake but settle the child.
    deliver now p parentWinner publish = do
      outcome <- publish
      let confirm result = do
            held <- holdParent True p
            if held then finish now result else rollback (WaitForParent p)
      case outcome of
        (JournalAppended _, Just True) -> finish now Delivered
        (JournalAppended _, Just False) | parentWinner == Just WfCompleted -> confirm Delivered
        (JournalAppended _, _) -> rollback Reclassify
        (JournalAlreadyPresent payload, _) | payload == cancellationEnvelope -> confirm DeliveryAlreadyPresent
        (JournalRefusedTerminal k, _)
          | k == failedStepName -> confirm (DeliveryWithheld ParentFailed)
          | k == cancelledStepName -> confirm (DeliveryWithheld ParentCancelled)
        (JournalAppendConflict err, _) -> rollback (Conflict (Text.pack (show err)))
        _ -> rollback (Finish inconsistent)

    finish now result = do
      current <- readEvidence (key subject)
      case compareReview review current of
        Left reason -> rollback (Finish reason)
        Right (Evidence (InstanceEvidence _ "cancelled" _ _) link _)
          | all (\(Link _ _ state) -> state == "cancelled") link ->
              Finish . CancellationAccepted <$> insertReceipt req now eid result
        _ -> rollback (Finish inconsistent)

-- The lock and the equality check must both survive until receipt commit.
holdParent :: Bool -> WorkflowExpectation -> Tx.Transaction Bool
holdParent skip (WorkflowExpectation (n, w) gen token) =
  Tx.statement (unWorkflowName n, unWorkflowId w, gen, token) $
    preparable
      ( """
        SELECT true FROM keiro.keiro_workflows
        WHERE workflow_name=$1 AND workflow_id=$2 AND generation=$3 AND incarnation=$4
          AND stream_share=0 AND NOT gc_started FOR SHARE
        """
          <> if skip then " SKIP LOCKED" else ""
      )
      (contrazip4 textParam textParam (E.param (E.nonNullable E.int4)) (E.param (E.nonNullable E.uuid)))
      (isJust <$> D.rowMaybe (col D.bool))
