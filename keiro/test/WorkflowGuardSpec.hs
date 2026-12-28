{-# LANGUAGE BlockArguments #-}

module WorkflowGuardSpec (spec) where

import Contravariant.Extras (contrazip2, contrazip4)
import Control.Concurrent.MVar
import Control.Exception (bracket_, finally)
import Control.Monad (forM_, when)
import Data.Aeson qualified as A
import Data.Bifunctor (first)
import Data.IORef (atomicModifyIORef', newIORef, readIORef)
import Data.Int (Int64)
import Data.List (sort)
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding (encodeUtf8)
import Data.Time (UTCTime, addUTCTime, getCurrentTime)
import Data.UUID (UUID)
import Data.UUID.V4 qualified as UUID
import Effectful (liftIO)
import Effectful.Dispatch.Dynamic (interpose, passthrough)
import Effectful.Error.Static qualified as Error
import GuardedCatalogSpec (awaitWorker, script, waitSql, withController)
import Hasql.Decoders qualified as D
import Hasql.Encoders qualified as E
import Hasql.Pool qualified as Pool
import Hasql.Session qualified as Session
import Hasql.Statement (preparable)
import Hasql.Transaction.Sessions qualified as TS
import Keiro.Snapshot.Schema qualified as Snapshot
import Keiro.Test.Postgres
import Keiro.Workflow hiding (createdAt)
import Keiro.Workflow.Gc qualified as GC
import Keiro.Workflow.Guard
import Keiro.Workflow.Instance qualified as I
import Kiroku.Store qualified as Store
import Kiroku.Store.Effect qualified as StoreEffect
import Kiroku.Store.Types (StreamVersion (..))
import ReviewedCancellationSpec (afterTransaction, bounded, collect, competing, journal, rotate, run, sql, terminate, worker)
import Test.Hspec
import "hasql-transaction" Hasql.Transaction qualified as Tx

spec :: Fixture -> Spec
spec fixture = describe "workflow generation guard" do
  around (withFreshStore fixture) do
    it "round trips the review and commits both owner writes together" \s -> do
      (cmd, saved) <- setup s
      tx s (confirm cmd (pure ())) `shouldReturn` Checked (Right (Right ()))
      published s cmd `shouldReturn` (Just saved, True)

    it "refuses a rotated second member before publication" \s -> do
      (cmd, saved) <- setup s
      rotate s b `shouldReturn` ContinuedAsNew
      Right locked <- tx s (lockWorkflowInstancesTx [a, b])
      map expectation (Map.elems locked)
        `shouldBe` [if k == b then WorkflowExpectation k 1 token else e | (e@(WorkflowExpectation k _ token), _) <- saved]
      refused s cmd (Checked (Left (GenerationChanged b)))

    forM_
      [ ("a renamed member", "UPDATE app.members SET name='other' WHERE name='beta'", MembershipChanged),
        ("a substituted id", "UPDATE app.members SET wid='replacement' WHERE name='beta'", MembershipChanged),
        ("a missing row with retained steps", "DELETE FROM keiro.keiro_workflows WHERE workflow_name='beta'", Checked (Left (Unavailable b))),
        ("an empty missing instance", "DELETE FROM keiro.keiro_workflow_steps WHERE workflow_name='beta'; DELETE FROM keiro.keiro_workflows WHERE workflow_name='beta'", Checked (Left (Unavailable b))),
        ("a representative", "UPDATE keiro.keiro_workflows SET stream_share=1 WHERE workflow_name='beta'", Checked (Left (AmbiguousIdentity b))),
        ("a duplicate", "UPDATE keiro.keiro_workflows SET stream_share=2 WHERE workflow_name='beta'", Checked (Left (AmbiguousIdentity b))),
        ("a negative stored generation", "UPDATE keiro.keiro_workflows SET generation=-1 WHERE workflow_name='beta'", Checked (Left (InconsistentHistory b))),
        ("a generation disagreement", "UPDATE keiro.keiro_workflow_steps SET generation=1 WHERE workflow_name='beta'", Checked (Left (InconsistentHistory b))),
        ("a continued current generation", "UPDATE keiro.keiro_workflow_steps SET step_name='__workflow_continued_as_new__' WHERE workflow_name='beta'", Checked (Left (InconsistentHistory b)))
      ]
      \(label, change, result) ->
        it ("refuses " <> label <> " without entering the callback") \s -> do
          (cmd, _) <- setup s
          sql s change
          refused s cmd result

    it "refuses a collected and restarted key even with identical timestamps" \s -> do
      (cmd, saved) <- setup s
      sql s "CREATE TABLE app.original AS TABLE keiro.keiro_workflows"
      terminate s b WfCompleted
      collect s `shouldReturn` GC.WorkflowGcSummary 1 1
      missing <- UUID.nextRandom
      tx s $ Tx.statement missing $ preparable "INSERT INTO app.reviews SELECT $1,saved FROM app.reviews" uuidParam D.noResult
      refused s missing (Checked (Left (Unavailable b)))
      ingest s b
      sql s "UPDATE keiro.keiro_workflows w SET created_at=o.created_at, updated_at=o.updated_at FROM app.original o WHERE w.workflow_name='beta' AND o.workflow_name=w.workflow_name"
      Right locked <- tx s (lockWorkflowInstancesTx [a, b])
      let now = expectation (locked Map.! b)
      generationOf now `shouldBe` 0
      now `shouldNotBe` fst (last saved)
      refused s cmd (Checked (Left (InstanceReplaced b)))

    forM_
      [ ("missing ingest", "DELETE FROM keiro.keiro_workflow_steps WHERE workflow_name='beta'", Ingest),
        ("changed ingest", "UPDATE keiro.keiro_workflow_steps SET result='true' WHERE workflow_name='beta'", Ingest),
        ("late creation", "UPDATE app.roots SET admitted='2000-01-01'", Admission)
      ]
      \(label, change, reason) ->
        it ("returns a policy refusal inside the callback for " <> label) \s -> do
          (cmd, _) <- setup s
          sql s change
          tx s (confirm cmd (pure ())) `shouldReturn` Checked (Right (Left reason))
          published s cmd `shouldReturn` (Nothing, False)

    it "propagates a failed effect insert and rolls back the prior receipt" \s -> do
      (cmd, _) <- setup s
      sql s "ALTER TABLE app.stops ADD CONSTRAINT reject_stop CHECK (root <> 1)"
      result <- Store.runStoreIO s (Store.runTransactionNoRetry (confirm cmd (pure ())))
      case result of
        Left (Store.UnexpectedServerError "23514" msg) -> msg `shouldSatisfy` T.isInfixOf "reject_stop"
        _ -> expectationFailure (show result)
      published s cmd `shouldReturn` (Nothing, False)

    it "preserves ordinary writes and reads a later generation only with a seed and the exact token" \s -> do
      ingest s b
      Right original <- tx s (lockWorkflowInstancesTx [b])
      let old = expectation (original Map.! b)
      run s (I.claimInstance "guard" 60 (fst b) (snd b)) `shouldReturn` I.ClaimAcquired
      let snapshot = do
            header <- tx s $ Tx.statement () $ preparable "SELECT to_jsonb(w)::text FROM keiro.keiro_workflows w" E.noParams (D.singleRow (col D.text))
            stream <- run s (Store.getStream (uncurry workflowStreamName b))
            steps <- run s (uncurry loadStepIndex b 0)
            pure (header, stream, steps)
      beforeGuard <- snapshot
      tx
        s
        ( withExpectedWorkflowsTx [old] \locked -> do
            let readStep = lookupReviewedStepTx (locked Map.! b) . StepName
            (,) <$> readStep "ingest" <*> readStep "absent"
        )
        `shouldReturn` Right (Just A.Null, Nothing)
      snapshot `shouldReturn` beforeGuard
      run s (I.releaseInstance "guard" False (fst b) (snd b))
      rotate s b `shouldReturn` ContinuedAsNew
      Right fresh <- tx s (lockWorkflowInstancesTx [b])
      let current = expectation (fresh Map.! b)
      tx s (withExpectedWorkflowsTx [current] \locked -> lookupReviewedStepTx (locked Map.! b) (StepName continueSeedStepName))
        `shouldReturn` Right (Just (A.toJSON ()))
      stale <- UUID.nextRandom
      reject s [WorkflowExpectation b 1 stale] (InstanceReplaced b)
      sql s "UPDATE keiro.keiro_workflow_steps SET step_name='other' WHERE generation=1"
      reject s [current] (InconsistentHistory b)

    it "accepts 100 distinct empty instances, including a 512-byte component, and rejects malformed coordinates" \s -> do
      sql
        s
        """
        INSERT INTO keiro.keiro_workflows(workflow_name,workflow_id)
        SELECT 'run', i::text FROM generate_series(1,99) i;
        INSERT INTO keiro.keiro_workflows(workflow_name,workflow_id)
        VALUES ('run',repeat('é',256)),('legacy','id#1'),('legacy','a:b')
        """
      let limit = T.replicate 256 "é"
          keys = map (coords "run" . T.pack . show) [1 .. 99 :: Int] <> [coords "run" limit]
      Right locked <- tx s (lockWorkflowInstancesTx keys)
      Map.keys locked `shouldBe` sort keys
      tx s (withExpectedWorkflowsTx (map expectation (Map.elems locked)) (pure . Map.size)) `shouldReturn` Right 100
      forM_ ["id#1", "a:b"] \bad -> do
        Just stored <- run s (I.lookupStoredWorkflow "legacy" bad)
        tx s (lockWorkflowInstancesTx [(I.storedName stored, I.storedId stored)]) `shouldReturn` Left InvalidCoordinate
      forM_ [coords "run" (limit <> "x"), coords (limit <> "é") "id", coords "run" "bad\0id", coords (T.replicate 513 "x") "id"] \bad ->
        tx s (lockWorkflowInstancesTx [bad]) `shouldReturn` Left InvalidCoordinate

    it "reports the same first stale key by name then id in either input order" \s -> do
      let z = coords "alpha-run" "z"
      mapM_ (ingest s) [a, b, z]
      Right locked <- tx s (lockWorkflowInstancesTx [z, b, a])
      let stale k = case expectation (locked Map.! k) of WorkflowExpectation _ _ token -> WorkflowExpectation k 1 token
      forM_ [b, z] \other -> forM_ [[a, other], [other, a]] \keys ->
        reject s (map stale keys) (GenerationChanged a)

  it "refuses unsupported transactions before locking and preserves connection settings" do
    competing fixture \controller s _ -> do
      (_, saved) <- setup s
      let session :: Session.Session x -> IO x
          session action = Pool.use controller action >>= either (fail . show) pure
          settings =
            session $
              Session.statement () $
                preparable
                  "SELECT pg_backend_pid(),current_setting('transaction_isolation'),current_setting('transaction_read_only')"
                  E.noParams
                  (D.singleRow ((,,) <$> col D.int4 <*> col D.text <*> col D.text))
      initial <- settings
      forM_ [(TS.ReadCommitted, TS.Read), (TS.RepeatableRead, TS.Write), (TS.Serializable, TS.Write)] \(level, mode) -> do
        session (TS.transactionNoRetry level mode (lockWorkflowInstancesTx [a])) `shouldReturn` Left UnsupportedTransaction
        session (TS.transactionNoRetry level mode (withExpectedWorkflowsTx (map fst saved) (const (Tx.sql "SELECT 1/0")))) `shouldReturn` Left UnsupportedTransaction
        settings `shouldReturn` initial
      session (TS.transactionNoRetry TS.ReadCommitted TS.Write (withExpectedWorkflowsTx (map fst saved) (pure . Map.size))) `shouldReturn` Right 2

  it "bounds the spine and rejects structural errors before any valid member is locked" do
    competing fixture \controller s other -> do
      (_, saved) <- setup s
      [ea, eb] <- pure (map fst saved)
      let invalid = coords "beta" "bad\0id"
          change gen = case eb of WorkflowExpectation k _ token -> WorkflowExpectation k gen token
          badInputs =
            [ ([], EmptyReview),
              (replicate 101 ea <> error "read past member 101", TooManyMembers),
              ([ea, eb, eb], DuplicateMember b),
              ([ea, eb, change 1], DuplicateMember b),
              ([ea, change (-1)], InvalidGeneration),
              ([ea, WorkflowExpectation invalid 0 (incarnation eb)], InvalidCoordinate)
            ]
          check (input, _) = withExpectedWorkflowsTx input (const (Tx.sql "SELECT 1/0"))
      (results, ()) <- paused controller s (traverse check badInputs) (sql other updateFirst)
      results `shouldBe` map (Left . snd) badInputs
      tx s (lockWorkflowInstancesTx (replicate 101 a <> error "unbounded preview")) `shouldReturn` Left TooManyMembers

  it "skips a busy last member while retaining the earlier lock until owner exit" do
    withFreshResourceStoresSameDatabaseWithConnection fixture \conn ((s, _), (other, _)) -> withController conn \controller -> withController conn \writer -> do
      (cmd, _) <- setup s
      bracket_
        (script writer "BEGIN; UPDATE keiro.keiro_workflows SET attempts=attempts WHERE workflow_name='beta'")
        (script writer "ROLLBACK")
        do
          refused s cmd (Checked (Left (Unavailable b)))
          (result, ()) <- paused controller s (confirm cmd (Tx.sql "SELECT 1/0")) do
            conflict <- Store.runStoreIO other (Store.runTransactionNoRetry (Tx.sql (encodeUtf8 updateFirst)))
            case conflict of
              Left (Store.UnexpectedServerError "55P03" _) -> pure ()
              _ -> expectationFailure (show conflict)
          result `shouldBe` Checked (Left (Unavailable b))
          sql other updateFirst
      tx s (confirm cmd (pure ())) `shouldReturn` Checked (Right (Right ()))

  it "allows reversed overlapping guards on different roots and an unrelated append" do
    competing fixture \controller s other -> do
      _ <- setup s
      let c = coords "gamma" "c"
          d = coords "independent" "d"
      ingest s c
      Right locked <- tx s (lockWorkflowInstancesTx [a, b, c])
      let guardKeys keys = withExpectedWorkflowsTx (map (expectation . (locked Map.!)) keys) (pure . Map.size)
      (result, ()) <- paused controller s (lockRoot >> guardKeys [a, b, c]) do
        bounded (tx other (Tx.sql "SELECT FROM app.roots WHERE id=2 FOR UPDATE" >> guardKeys [c, b])) `shouldReturn` Right 2
        bounded (ingest other d)
        run other (uncurry stepExists d 0 "ingest") `shouldReturn` True
      result `shouldBe` Right 3
      tx other (guardKeys [c, b]) `shouldReturn` Right 2

  forM_ [False, True] \gc -> forM_ [False, True] \rollback ->
    it ("holds staged publication through " <> (if rollback then "rollback" else "commit") <> " against " <> (if gc then "GC" else "rotation")) do
      competing fixture \controller s other -> do
        (cmd, saved) <- setup s
        when gc (terminate s b WfCompleted)
        let stream = uncurry workflowStreamName b
            contend =
              if gc
                then collect other `shouldReturn` GC.WorkflowGcSummary 1 1
                else rotate other b `shouldReturn` ContinuedAsNew
            owner = do
              result <- confirm cmd (pure ())
              when rollback Tx.condemn
              pure result
        Just sid <- run s (Store.lookupStreamId stream)
        (result, done) <- paused controller s owner do
          contender <- worker contend
          waitSql
            controller
            """
            SELECT EXISTS (
              SELECT FROM pg_stat_activity owner, pg_stat_activity contender
              WHERE owner.application_name='guard-owner' AND owner.datname=current_database()
              AND owner.pid=ANY(pg_blocking_pids(contender.pid))
              AND contender.query ILIKE '%keiro_workflows%'
            )
            """
          waitSql
            controller
            """
            SELECT NOT EXISTS (SELECT FROM app.receipts) AND NOT EXISTS (SELECT FROM app.stops)
              AND EXISTS (SELECT FROM keiro.keiro_workflows WHERE workflow_name='beta'
                          AND generation=0 AND NOT gc_started AND gc_owner IS NULL)
              AND EXISTS (SELECT FROM keiro.keiro_workflow_steps WHERE workflow_name='beta'
                          AND generation=0 AND step_name='ingest' AND result='null'::jsonb)
            """
          run s (Store.lookupStreamId stream) `shouldReturn` Just sid
          pure contender
        result `shouldBe` Checked (Right (Right ()))
        awaitWorker done
        published other cmd `shouldReturn` (if rollback then (Nothing, False) else (Just saved, True))
        sql other updateFirst
        if gc
          then do
            tx s (lockWorkflowInstancesTx [b]) `shouldReturn` Left (Unavailable b)
            run s (Store.lookupStreamId stream) `shouldReturn` Nothing
          else run s (uncurry currentGeneration b) `shouldReturn` 1

  it "excludes a second collector and guards throughout collection while preserving the failure marker" do
    competing fixture \_ s other -> do
      (cmd, _) <- setup s
      terminate s b WfFailed
      let during = do
            gcPass other proceed `shouldReturn` (GC.WorkflowGcSummary 0 0, 0)
            run other (uncurry I.resurrectFailedWorkflow b) `shouldReturn` I.WorkflowNotFailed
            run other (uncurry stepExists b 0 failedStepName) `shouldReturn` True
            tx other (lockWorkflowInstancesTx [b]) `shouldReturn` Left (GuardCollectionStarted b)
            refused other cmd (Checked (Left (GuardCollectionStarted b)))
      (outcome, ()) <- atBarrier (\pause -> gcPass s (\_ -> pause >> pure Nothing)) during
      outcome `shouldBe` (GC.WorkflowGcSummary 1 1, 1)

  forM_ [False, True] \revive ->
    it (if revive then "rechecks revival after listing" else "never deletes the replacement's snapshot, steps or journal from a stale candidate") do
      competing fixture \_ s other -> do
        ingest s b
        terminate s b WfFailed
        Right older <- tx s (lockWorkflowInstancesTx [b])
        let compete = do
              if revive
                then run other (uncurry I.resurrectFailedWorkflow b) `shouldReturn` I.WorkflowResurrected
                else do
                  gcPass other proceed `shouldReturn` (GC.WorkflowGcSummary 1 1, 1)
                  ingest other b
                  terminate other b WfFailed
              Right newer <- tx other (lockWorkflowInstancesTx [b])
              (newer == older) `shouldBe` revive
              Just sid <- run other (Store.lookupStreamId (uncurry workflowStreamName b))
              run other (Snapshot.writeSnapshotRow (Snapshot.SnapshotWrite sid (StreamVersion 1) A.Null 1 "shape" "state"))
              Just snap <- run other (Snapshot.lookupSnapshotRow sid)
              events <- journal other b 0
              steps <- run other (uncurry loadStepIndex b 0)
              pure (newer, sid, snap, events, steps)
        (outcome, (newer, sid, snap, events, steps)) <- atBarrier (\pause -> gcObserved s pause proceed) compete
        outcome `shouldBe` (GC.WorkflowGcSummary 1 0, 0)
        tx s (lockWorkflowInstancesTx [b]) `shouldReturn` Right newer
        run s (Store.lookupStreamId (uncurry workflowStreamName b)) `shouldReturn` Just sid
        run s (Snapshot.lookupSnapshotRow sid) `shouldReturn` Just snap
        run s (uncurry loadStepIndex b 0) `shouldReturn` steps
        journal s b 0 `shouldReturn` events

  it "releases only the owner after a known second-generation cleanup failure and retries the marked row" do
    competing fixture \_ s other -> do
      ingest s b
      rotate s b `shouldReturn` ContinuedAsNew
      terminate s b WfFailed
      Right locked <- tx s (lockWorkflowInstancesTx [b])
      let failSecond call = pure (if call == 2 then Just knownFailure else Nothing)
      gcPass s failSecond `shouldReturn` (GC.WorkflowGcSummary 1 0, 2)
      run s (Store.lookupStreamId (uncurry workflowStreamName b)) `shouldReturn` Nothing
      Just _ <- run s (Store.lookupStreamId (uncurry workflowGenerationStreamName b 1))
      claim other `shouldReturn` (True, Nothing)
      run other (uncurry I.resurrectFailedWorkflow b) `shouldReturn` I.WorkflowNotFailed
      run other (uncurry stepExists b 1 failedStepName) `shouldReturn` True
      tx other (lockWorkflowInstancesTx [b]) `shouldReturn` Left (GuardCollectionStarted b)
      reject other [expectation (locked Map.! b)] (GuardCollectionStarted b)
      gcPass other proceed `shouldReturn` (GC.WorkflowGcSummary 1 1, 2)
      run s (Store.lookupStreamId (uncurry workflowGenerationStreamName b 1)) `shouldReturn` Nothing

  it "retains an uncertain claim until drained recovery matches both UUIDs exactly" do
    competing fixture \_ s other -> do
      ingest s b
      terminate s b WfCompleted
      Right locked <- tx s (lockWorkflowInstancesTx [b])
      let token = incarnation (expectation (locked Map.! b))
      gcPass s (const (pure (Just (Store.ConnectionLost "unknown outcome")))) `shouldReturn` (GC.WorkflowGcSummary 1 0, 1)
      (True, Just abandoned) <- claim other
      gcPass other proceed `shouldReturn` (GC.WorkflowGcSummary 0 0, 0)
      wrong <- UUID.nextRandom
      recover other wrong abandoned `shouldReturn` 0
      recover other token wrong `shouldReturn` 0
      recover other token abandoned `shouldReturn` 1
      claim s `shouldReturn` (True, Nothing)
      let during = do
            (True, Just next) <- claim other
            next `shouldNotBe` abandoned
            recover other token abandoned `shouldReturn` 0
            claim other `shouldReturn` (True, Just next)
      (outcome, ()) <- atBarrier (\pause -> gcPass s (\_ -> pause >> pure Nothing)) during
      outcome `shouldBe` (GC.WorkflowGcSummary 1 1, 1)

  forM_ [False, True] \failDelete ->
    it ("fences a stale collector during " <> if failDelete then "release" else "finalization") do
      competing fixture \_ s other -> do
        ingest s b
        terminate s b WfFailed
        -- Fault injection only. Substitute a different owner to exercise
        -- both stale SQL paths without running a second deleter by name.
        replacement <- UUID.nextRandom
        let changeOwner _ = do
              tx other $ Tx.statement replacement $ preparable "UPDATE keiro.keiro_workflows SET gc_owner=$1" uuidParam D.noResult
              pure (if failDelete then Just knownFailure else Nothing)
        gcPass s changeOwner `shouldReturn` (GC.WorkflowGcSummary 1 0, 1)
        claim s `shouldReturn` (True, Just replacement)
        run s (uncurry stepExists b 0 failedStepName) `shouldReturn` True

type Db = Store.KirokuStore

tx :: Db -> Tx.Transaction a -> IO a
tx s = run s . Store.runTransactionNoRetry

coords :: Text -> Text -> WorkflowKey
coords n = either (error . show) id . mkWorkflowIdentity n

a, b :: WorkflowKey
a = coords "alpha-run" "same"
b = coords "beta" "same"

ingest :: Db -> WorkflowKey -> IO ()
ingest s (n, w) = do
  now <- getCurrentTime
  run s (appendJournalEntry n w (StepRecorded "ingest" A.Null now))

-- The application stores JSON expectations alongside the exact reviewed fact.
type Saved = [(WorkflowExpectation, A.Value)]

data PolicyError = Admission | Ingest deriving stock (Eq, Show)

data Decision = MembershipChanged | Checked (Either WorkflowGuardFailure (Either PolicyError ())) deriving stock (Eq, Show)

setup :: Db -> IO (UUID, Saved)
setup s = do
  mapM_ (ingest s) [a, b]
  sql
    s
    """
    CREATE SCHEMA app;
    CREATE TABLE app.roots (id int PRIMARY KEY, admitted timestamptz NOT NULL DEFAULT now());
    INSERT INTO app.roots(id) VALUES (1),(2);
    CREATE TABLE app.members (root int REFERENCES app.roots, name text, wid text, PRIMARY KEY(root,name,wid));
    INSERT INTO app.members VALUES (1,'alpha-run','same'),(1,'beta','same');
    CREATE TABLE app.reviews (cmd uuid PRIMARY KEY, saved jsonb NOT NULL);
    CREATE TABLE app.receipts (cmd uuid PRIMARY KEY, saved jsonb NOT NULL);
    CREATE TABLE app.stops (cmd uuid PRIMARY KEY REFERENCES app.receipts, root int REFERENCES app.roots);
    """
  cmd <- UUID.nextRandom
  Right (Right saved) <- tx s do
    (admitted, members) <- lockRoot
    locked <- lockWorkflowInstancesTx members
    traverse (inspect admitted) locked
  -- Persist outside preview and decode from owner storage on confirmation.
  tx s $
    Tx.statement (cmd, A.toJSON saved) $
      preparable "INSERT INTO app.reviews VALUES ($1,$2)" (contrazip2 uuidParam (E.param (E.nonNullable E.jsonb))) D.noResult
  pure (cmd, saved)

uuidParam :: E.Params UUID
uuidParam = E.param (E.nonNullable E.uuid)

col :: D.Value a -> D.Row a
col = D.column . D.nonNullable

savedRow :: D.Row Saved
savedRow = col (D.jsonbBytes (first T.pack . A.eitherDecodeStrict))

lockRoot :: Tx.Transaction (UTCTime, [WorkflowKey])
lockRoot = do
  admitted <-
    Tx.statement () $
      preparable "SELECT admitted FROM app.roots WHERE id=1 FOR UPDATE" E.noParams (D.singleRow (col D.timestamptz))
  members <-
    Tx.statement () $
      preparable "SELECT name,wid FROM app.members WHERE root=1" E.noParams (D.rowList (coords <$> col D.text <*> col D.text))
  pure (admitted, sort members)

inspect :: UTCTime -> WorkflowReview -> Tx.Transaction (Either PolicyError Saved)
inspect admitted locked = fmap sequence $ traverse check (Map.elems locked)
  where
    check obs
      | createdAt obs > admitted || generationOf (expectation obs) /= 0 = pure (Left Admission)
      | otherwise = do
          value <- lookupReviewedStepTx obs (StepName "ingest")
          pure (maybe (Left Ingest) (Right . (expectation obs,)) value)

generationOf :: WorkflowExpectation -> Int
generationOf (WorkflowExpectation _ gen _) = fromIntegral gen

confirm :: UUID -> Tx.Transaction () -> Tx.Transaction Decision
confirm cmd onEntry = do
  (admitted, members) <- lockRoot
  saved <-
    Tx.statement cmd $
      preparable "SELECT saved FROM app.reviews WHERE cmd=$1" uuidParam (D.singleRow savedRow)
  if members /= [k | (WorkflowExpectation k _ _, _) <- saved]
    then pure MembershipChanged
    else fmap Checked $ withExpectedWorkflowsTx (map fst saved) \locked -> do
      onEntry
      inspect admitted locked >>= \case
        Left policy -> pure (Left policy)
        Right observed | observed /= saved -> pure (Left Ingest)
        Right _ -> do
          Tx.statement cmd $ preparable "INSERT INTO app.receipts SELECT * FROM app.reviews WHERE cmd=$1" uuidParam D.noResult
          Tx.statement cmd $ preparable "INSERT INTO app.stops VALUES ($1,1)" uuidParam D.noResult
          pure (Right ())

published :: Db -> UUID -> IO (Maybe Saved, Bool)
published s cmd = tx s do
  receipt <- Tx.statement cmd $ preparable "SELECT saved FROM app.receipts WHERE cmd=$1" uuidParam (D.rowMaybe savedRow)
  stopped <- Tx.statement cmd $ preparable "SELECT EXISTS (SELECT FROM app.stops WHERE cmd=$1 AND root=1)" uuidParam (D.singleRow (col D.bool))
  pure (receipt, stopped)

refused :: Db -> UUID -> Decision -> Expectation
refused s cmd reason = do
  tx s (confirm cmd (pure ())) `shouldReturn` reason
  published s cmd `shouldReturn` (Nothing, False)
  tx s (confirm cmd (Tx.sql "SELECT 1/0")) `shouldReturn` reason
  published s cmd `shouldReturn` (Nothing, False)

reject :: Db -> [WorkflowExpectation] -> WorkflowGuardFailure -> Expectation
reject s expected reason = tx s (withExpectedWorkflowsTx expected (const (Tx.sql "SELECT 1/0"))) `shouldReturn` Left reason

updateFirst :: Text
updateFirst = "SET LOCAL lock_timeout='500ms'; UPDATE keiro.keiro_workflows SET attempts=attempts WHERE workflow_name='alpha-run'"

-- The session lock belongs to the single-connection controller. Only pause
-- after the guard has returned, even when the owner has already condemned.
paused :: Pool.Pool -> Db -> Tx.Transaction a -> IO b -> IO (a, b)
paused controller s body observe = do
  (done, observed) <- bracket_
    (script controller "SELECT pg_advisory_lock(372)")
    (script controller "SELECT pg_advisory_unlock(372)")
    do
      done <- worker $ tx s do
        result <- body
        Tx.sql "SET LOCAL application_name='guard-owner'; SET LOCAL statement_timeout='20s'; SELECT pg_advisory_xact_lock(372)"
        pure result
      waitSql
        controller
        """
        SELECT EXISTS (SELECT FROM pg_stat_activity WHERE datname=current_database()
          AND application_name='guard-owner' AND pg_backend_pid()=ANY(pg_blocking_pids(pid)))
        """
      observed <- bounded observe
      pure (done, observed)
  (,observed) <$> awaitWorker done

-- Bound both sides of the barrier and always release the worker.
atBarrier :: (IO () -> IO a) -> IO b -> IO (a, b)
atBarrier start action = do
  ready <- newEmptyMVar
  resume <- newEmptyMVar
  done <- worker (start (putMVar ready () >> bounded (takeMVar resume)))
  result <- bounded (takeMVar ready >> action) `finally` putMVar resume ()
  (,result) <$> awaitWorker done

type BeforeDelete = Int -> IO (Maybe Store.StoreError)

proceed :: BeforeDelete
proceed _ = pure Nothing

knownFailure :: Store.StoreError
knownFailure = Store.UnexpectedServerError "P0001" "confirmed failure"

gcPass :: Db -> BeforeDelete -> IO (GC.WorkflowGcSummary, Int)
gcPass s = gcObserved s (pure ())

gcObserved :: Db -> IO () -> BeforeDelete -> IO (GC.WorkflowGcSummary, Int)
gcObserved s afterListing beforeDelete = do
  firstQuery <- newIORef True
  deletes <- newIORef 0
  now <- getCurrentTime
  let listed = do
        initial <- atomicModifyIORef' firstQuery (\old -> (False, old))
        when initial afterListing
  result <-
    run s $
      afterTransaction listed $
        interpose @Store.Store
          ( \env op -> case op of
              StoreEffect.HardDeleteStream {} -> do
                call <- liftIO (atomicModifyIORef' deletes (\i -> (i + 1, i + 1)))
                liftIO (beforeDelete call) >>= \case
                  Just err -> Error.throwError err
                  Nothing -> passthrough env op
              _ -> passthrough env op
          )
          (GC.gcWorkflowsOnce (addUTCTime 10 now) (GC.WorkflowGcPolicy 0 1))
  (result,) <$> readIORef deletes

claim :: Db -> IO (Bool, Maybe UUID)
claim s =
  tx s $
    Tx.statement () $
      preparable
        "SELECT gc_started,gc_owner FROM keiro.keiro_workflows WHERE workflow_name='beta'"
        E.noParams
        (D.singleRow ((,) <$> col D.bool <*> D.column (D.nullable D.uuid)))

recover :: Db -> UUID -> UUID -> IO Int64
recover s token owner =
  tx s $
    Tx.statement ("beta", "same", token, owner) $
      preparable
        """
        UPDATE keiro.keiro_workflows SET gc_owner = NULL
        WHERE workflow_name = $1 AND workflow_id = $2
          AND incarnation = $3 AND gc_started AND gc_owner = $4
        """
        (contrazip4 textParam textParam uuidParam uuidParam)
        D.rowsAffected
  where
    textParam = E.param (E.nonNullable E.text)
