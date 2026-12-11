{-# LANGUAGE BlockArguments #-}
{-# LANGUAGE DataKinds #-}
{-# LANGUAGE OverloadedRecordDot #-}
{-# LANGUAGE OverloadedStrings #-}

-- | Stored rows that Keiro 0.28.0.0 can no longer construct through its
-- public API (plan 361, REV-21 F17 to F21). Rows are seeded with raw SQL,
-- because the point is data an earlier release wrote.
module RetiredStoredDataSpec
  ( spec,
  )
where

import Control.Monad (forM_, replicateM)
import Data.Aeson qualified as Aeson
import Data.Functor.Contravariant ((>$<))
import Data.IORef (IORef, atomicModifyIORef', modifyIORef', newIORef, readIORef)
import Data.Int (Int64)
import Data.List (sort)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, isJust)
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Encoding (encodeUtf8)
import Data.Time (getCurrentTime)
import Data.UUID qualified as UUID
import Effectful (Eff, IOE, (:>))
import Effectful.Error.Static (Error)
import Hasql.Decoders qualified as Decoders
import Hasql.Encoders qualified as Encoders
import Hasql.Statement (preparable)
import Keiro.Prelude (liftIO)
import Keiro.Test.Postgres (Fixture, withFreshStore)
import Keiro.Workflow
import Keiro.Workflow.Awakeable (AwakeableId (..), cancelAwakeable, signalAwakeable)
import Keiro.Workflow.Child (childCompletionHook)
import Keiro.Workflow.Gc (WorkflowGcPolicy (..), WorkflowGcSummary (..), gcWorkflowsOnce)
import Keiro.Workflow.Resume
import Keiro.Workflow.Sleep (drainWorkflowSleepTimers)
import Keiro.Workflow.Types qualified as Identity
import Kiroku.Store.Connection (KirokuStore)
import Kiroku.Store.Effect (Store, runStoreIO)
import Kiroku.Store.Error (StoreError)
import Kiroku.Store.Transaction (runTransaction)
import Test.Hspec
import "hasql-transaction" Hasql.Transaction qualified as Tx

spec :: Fixture -> Spec
spec fixture = describe "retired stored data" do
  describe "stored identity classifier" do
    it "parks exactly the shapes whose derived identities are ambiguous" $ do
      forM_ notParked $ \(name, wid) ->
        Identity.storedIdentityProblem name wid `shouldBe` Nothing
      forM_ parkedRows $ \(name, wid, problem) -> do
        Identity.storedIdentityProblem name wid `shouldBe` Just problem
        Identity.renderStoredIdentityProblem problem `shouldSatisfy` Text.isPrefixOf "parked: "

    it "never parks a pair the 0.28 constructors accept" $ do
      let alphabet = ["a", "Z", "1", "-", "#", ":", " ", "\t", "λ"]
          texts = concatMap (\n -> map Text.concat (replicateM n alphabet)) [0 .. 3]
          accepted = [(name, wid) | name <- texts, wid <- texts, Right _ <- [Identity.mkWorkflowIdentity name wid]]
      length accepted `shouldSatisfy` (> 1000)
      filter (isJust . uncurry Identity.storedIdentityProblem) accepted `shouldBe` []

  around (withFreshStore fixture) do
    it "agrees with the SQL predicate the preflight uses" $ \store -> do
      forM_ (notParked <> [(n, w) | (n, w, _) <- parkedRows]) $ \(name, wid) ->
        execute store "INSERT INTO keiro.keiro_workflows (workflow_id, workflow_name, status) VALUES ($1, $2, 'running')" (wid, name)
      selected <-
        pairs
          store
          "SELECT workflow_name, workflow_id FROM keiro.keiro_workflows WHERE workflow_name = '' OR workflow_id = '' OR strpos(workflow_name, ':') > 0 OR strpos(workflow_id, ':') > 0 OR workflow_id ~ '#[0-9]+$'"
      sort selected `shouldBe` sort [(n, w) | (n, w, _) <- parkedRows]

    describe "resume" do
      it "parks a running row whose id contains ':' once, then completes the row behind it" $ \store -> do
        sql store "INSERT INTO keiro.keiro_workflows (workflow_id, workflow_name, status) VALUES ('tenant:42', 'orders', 'running'), ('valid-1', 'orders', 'running')"
        effects <- newIORef (0 :: Int)
        events <- newIORef []
        let registry = Map.singleton (requireName "orders") (WorkflowDef (\_ -> countingBody effects))
            options = defaultWorkflowResumeOptions {logEvent = \event -> modifyIORef' events (event :)}
            pass = expectStore store (resumeWorkflowsOnceUpTo 1 options registry)
        first <- pass
        first.discovered `shouldBe` 1
        first.parked `shouldBe` 1
        rowState store "orders" "tenant:42" >>= \(status, lastError) -> do
          status `shouldBe` "suspended"
          lastError `shouldBe` Just "parked: workflow id contains ':'"
        readIORef events `shouldReturn` [ResumeWorkflowParked "orders" "tenant:42" "parked: workflow id contains ':'"]
        second <- pass
        second.completed `shouldBe` 1
        second.parked `shouldBe` 0
        rowState store "orders" "valid-1" >>= \(status, _) -> status `shouldBe` "completed"
        third <- pass
        third.discovered `shouldBe` 0
        readIORef effects `shouldReturn` 1
        length <$> readIORef events `shouldReturn` 1

      it "runs a stored id with a non-numeric '#' suffix on its existing stream" $ \store -> do
        sql store "INSERT INTO keiro.keiro_workflows (workflow_id, workflow_name, status) VALUES ('inv#A12', 'orders', 'running')"
        effects <- newIORef (0 :: Int)
        let registry = Map.singleton (requireName "orders") (WorkflowDef (\_ -> countingBody effects))
        summary <- expectStore store (resumeWorkflowsOnceUpTo 10 quietOptions registry)
        summary.completed `shouldBe` 1
        summary.parked `shouldBe` 0
        rowState store "orders" "inv#A12" >>= \(status, _) -> status `shouldBe` "completed"
        count store "SELECT count(*) FROM kiroku.streams WHERE stream_name = 'wf:orders-inv#A12'" `shouldReturn` 1

      it "counts a stored name no registry can hold as unknown, not parked" $ \store -> do
        sql store "INSERT INTO keiro.keiro_workflows (workflow_id, workflow_name, status) VALUES ('x', 'order-fulfillment v2', 'running')"
        summary <- expectStore store (resumeWorkflowsOnceUpTo 10 quietOptions (Map.empty :: WorkflowRegistry '[Store, Error StoreError, IOE]))
        summary.unknownName `shouldBe` 1
        summary.parked `shouldBe` 0

    describe "collection" do
      it "deletes an old terminal row with ':' in its id and never selects an id ending in '#<digits>'" $ \store -> do
        sql
          store
          """
          INSERT INTO keiro.keiro_workflows (workflow_id, workflow_name, status, completed_at) VALUES
            ('tenant:42', 'orders', 'completed', now() - interval '3 days'),
            ('x#2', 'orders', 'completed', now() - interval '3 days'),
            ('newer-1', 'orders', 'completed', now() - interval '2 days'),
            ('newer-2', 'orders', 'completed', now() - interval '2 days'),
            ('x', 'orders', 'running', NULL);
          INSERT INTO keiro.keiro_workflow_steps (workflow_id, workflow_name, generation, step_name, result) VALUES
            ('tenant:42', 'orders', 0, 'a', '1'::jsonb);
          INSERT INTO keiro.keiro_awakeables (awakeable_id, owner_workflow_name, owner_workflow_id, status) VALUES
            ('00000000-0000-4000-8000-000000000042', 'orders', 'tenant:42', 'completed')
          """
        -- The sibling ("orders", "x") at generation 2 owns the stream that the
        -- stored id "x#2" at generation 0 would also name.
        recordedAt <- getCurrentTime
        expectStore store (appendJournalEntry (requireName "orders") (requireId "x") (StepRecorded "a" (Aeson.Number 1) recordedAt))
        sql store "UPDATE kiroku.streams SET stream_name = 'wf:orders-x#2' WHERE stream_name = 'wf:orders-x'"
        -- The 0.28 API cannot name the stream of "tenant:42"; write one under a
        -- valid id and give it the stored name an earlier release would have used.
        expectStore store (appendJournalEntry (requireName "orders") (requireId "tenant-42") (StepRecorded "a" (Aeson.Number 1) recordedAt))
        sql store "UPDATE kiroku.streams SET stream_name = 'wf:orders-tenant:42' WHERE stream_name = 'wf:orders-tenant-42'"
        now <- getCurrentTime
        let policy = WorkflowGcPolicy {retention = 86400, batchSize = 2}
        summary <- expectStore store (gcWorkflowsOnce now policy)
        summary.scanned `shouldBe` 2
        summary.deleted `shouldBe` 2
        count store "SELECT count(*) FROM keiro.keiro_workflows WHERE workflow_id = 'tenant:42'" `shouldReturn` 0
        count store "SELECT count(*) FROM keiro.keiro_workflow_steps WHERE workflow_id = 'tenant:42'" `shouldReturn` 0
        count store "SELECT count(*) FROM keiro.keiro_awakeables WHERE owner_workflow_id = 'tenant:42'" `shouldReturn` 0
        count store "SELECT count(*) FROM kiroku.streams WHERE stream_name = 'wf:orders-tenant:42'" `shouldReturn` 0
        count store "SELECT count(*) FROM keiro.keiro_workflows WHERE workflow_id = 'x#2'" `shouldReturn` 1
        count store "SELECT count(*) FROM kiroku.streams WHERE stream_name = 'wf:orders-x#2' AND deleted_at IS NULL" `shouldReturn` 1
        count store "SELECT count(*) FROM keiro.keiro_workflows WHERE workflow_id IN ('newer-1', 'newer-2')" `shouldReturn` 1
        again <- expectStore store (gcWorkflowsOnce now policy)
        again.scanned `shouldBe` 1
        count store "SELECT count(*) FROM keiro.keiro_workflows WHERE workflow_id = 'x#2'" `shouldReturn` 1

    describe "wake sources" do
      it "settles a signal and a cancel on awakeables whose owner is parked" $ \store -> do
        sql
          store
          """
          INSERT INTO keiro.keiro_workflows (workflow_id, workflow_name, status) VALUES ('tenant:42', 'orders', 'suspended');
          INSERT INTO keiro.keiro_awakeables (awakeable_id, owner_workflow_name, owner_workflow_id, status) VALUES
            ('00000000-0000-4000-8000-000000000001', 'orders', 'tenant:42', 'pending'),
            ('00000000-0000-4000-8000-000000000002', 'orders', 'tenant:42', 'pending')
          """
        expectStore store (signalAwakeable (awakeable 1) (Aeson.String "approved")) `shouldReturn` True
        expectStore store (cancelAwakeable (awakeable 2)) `shouldReturn` True
        count store "SELECT count(*) FROM keiro.keiro_awakeables WHERE status = 'completed' AND payload = '\"approved\"'::jsonb" `shouldReturn` 1
        count store "SELECT count(*) FROM keiro.keiro_awakeables WHERE status = 'cancelled'" `shouldReturn` 1
        count store "SELECT count(*) FROM keiro.keiro_workflow_steps" `shouldReturn` 0
        count store "SELECT count(*) FROM kiroku.streams WHERE stream_name LIKE 'wf:%'" `shouldReturn` 0
        rowState store "orders" "tenant:42" >>= \(status, lastError) -> do
          status `shouldBe` "suspended"
          lastError `shouldBe` Just "parked: workflow id contains ':'"

      it "stores a child's result and parks its parent when the parent is parked" $ \store -> do
        sql
          store
          """
          INSERT INTO keiro.keiro_workflows (workflow_id, workflow_name, status) VALUES ('tenant:42', 'orders', 'suspended'), ('c1', 'childwf', 'running');
          INSERT INTO keiro.keiro_workflow_children (child_id, child_name, parent_id, parent_name, await_step, status) VALUES
            ('c1', 'childwf', 'tenant:42', 'orders', 'child:c1:result', 'running')
          """
        expectStore store (childCompletionHook (requireName "childwf") (requireId "c1") (Aeson.Number 5))
        count store "SELECT count(*) FROM keiro.keiro_workflow_children WHERE status = 'completed' AND result = '5'::jsonb" `shouldReturn` 1
        count store "SELECT count(*) FROM keiro.keiro_workflow_steps WHERE workflow_id = 'tenant:42'" `shouldReturn` 0
        rowState store "orders" "tenant:42" >>= \(status, lastError) -> do
          status `shouldBe` "suspended"
          lastError `shouldBe` Just "parked: workflow id contains ':'"

    describe "timers" do
      it "dead-letters a sleep without gen for a running workflow and fires the sleep behind it" $ \store -> do
        sql
          store
          """
          INSERT INTO keiro.keiro_workflows (workflow_id, workflow_name, status) VALUES ('w1', 'orders', 'running'), ('w2', 'orders', 'running');
          INSERT INTO keiro.keiro_timers (timer_id, process_manager_name, correlation_id, fire_at, payload) VALUES
            ('00000000-0000-4000-8000-000000000101', 'orders', 'w1', now() - interval '2 minutes', '{"kind": "keiro.workflow.sleep", "step": "sleep:a"}'),
            ('00000000-0000-4000-8000-000000000102', 'orders', 'w2', now() - interval '1 minute', '{"kind": "keiro.workflow.sleep", "step": "sleep:a", "gen": 0}')
          """
        now <- getCurrentTime
        expectStore store (drainWorkflowSleepTimers Nothing now 10 (\_ -> pure Nothing)) `shouldReturn` 2
        timerState store 101 >>= \(status, lastError) -> do
          status `shouldBe` "dead"
          lastError `shouldSatisfy` maybe False ("missing gen" `Text.isInfixOf`)
        fst <$> timerState store 102 `shouldReturn` "fired"

      it "cancels a sleep without gen whose workflow is completed" $ \store -> do
        sql
          store
          """
          INSERT INTO keiro.keiro_workflows (workflow_id, workflow_name, status, completed_at) VALUES ('w1', 'orders', 'completed', now());
          INSERT INTO keiro.keiro_timers (timer_id, process_manager_name, correlation_id, fire_at, payload) VALUES
            ('00000000-0000-4000-8000-000000000101', 'orders', 'w1', now() - interval '1 minute', '{"kind": "keiro.workflow.sleep", "step": "sleep:a"}')
          """
        now <- getCurrentTime
        expectStore store (drainWorkflowSleepTimers Nothing now 10 (\_ -> pure Nothing)) `shouldReturn` 1
        fst <$> timerState store 101 `shouldReturn` "cancelled"

      it "dead-letters a sleep whose owner is parked without calling the fallback" $ \store -> do
        sql
          store
          """
          INSERT INTO keiro.keiro_workflows (workflow_id, workflow_name, status) VALUES ('tenant:42', 'orders', 'running');
          INSERT INTO keiro.keiro_timers (timer_id, process_manager_name, correlation_id, fire_at, payload) VALUES
            ('00000000-0000-4000-8000-000000000101', 'orders', 'tenant:42', now() - interval '1 minute', '{"kind": "keiro.workflow.sleep", "step": "sleep:a", "gen": 0}')
          """
        fallbackCalls <- newIORef (0 :: Int)
        now <- getCurrentTime
        expectStore store (drainWorkflowSleepTimers Nothing now 10 (\_ -> Nothing <$ liftIO (modifyIORef' fallbackCalls (+ 1)))) `shouldReturn` 1
        timerState store 101 >>= \(status, lastError) -> do
          status `shouldBe` "dead"
          lastError `shouldBe` Just "parked: workflow id contains ':'"
        readIORef fallbackCalls `shouldReturn` 0
        count store "SELECT count(*) FROM kiroku.streams WHERE stream_name LIKE 'wf:%'" `shouldReturn` 0

      it "records a throwing fire action on its row and fires the timer behind it" $ \store -> do
        sql
          store
          """
          INSERT INTO keiro.keiro_workflows (workflow_id, workflow_name, status) VALUES ('w2', 'orders', 'running');
          INSERT INTO keiro.keiro_timers (timer_id, process_manager_name, correlation_id, fire_at, payload) VALUES
            ('00000000-0000-4000-8000-000000000101', 'billing', 'invoice-1', now() - interval '2 minutes', '{"kind": "billing.reminder"}'),
            ('00000000-0000-4000-8000-000000000102', 'orders', 'w2', now() - interval '1 minute', '{"kind": "keiro.workflow.sleep", "step": "sleep:a", "gen": 0}')
          """
        now <- getCurrentTime
        expectStore store (drainWorkflowSleepTimers Nothing now 10 (\_ -> liftIO (ioError (userError "billing is down")))) `shouldReturn` 2
        timerState store 101 >>= \(status, lastError) -> do
          status `shouldBe` "firing"
          lastError `shouldSatisfy` maybe False ("billing is down" `Text.isInfixOf`)
        fst <$> timerState store 102 `shouldReturn` "fired"

notParked :: [(Text, Text)]
notParked = [("orders", "42"), ("order-fulfillment v2", "x"), ("orders", "inv#A12"), ("orders", "x#0a")]

parkedRows :: [(Text, Text, Identity.StoredIdentityProblem)]
parkedRows =
  [ ("orders", "tenant:42", Identity.StoredIdContainsColon),
    ("or:ders", "1", Identity.StoredNameContainsColon),
    ("orders", "x#2", Identity.StoredIdGenerationSuffix),
    ("orders", "", Identity.StoredIdEmpty),
    ("", "x", Identity.StoredNameEmpty)
  ]

quietOptions :: WorkflowResumeOptions
quietOptions = defaultWorkflowResumeOptions {logEvent = \_ -> pure ()}

countingBody :: (IOE :> es) => IORef Int -> Eff (Workflow : es) Int
countingBody effects = step (Identity.StepName "count") (liftIO (atomicModifyIORef' effects (\n -> (n + 1, n + 1))))

awakeable :: Int -> AwakeableId
awakeable n = AwakeableId (fromMaybe (error "uuid") (UUID.fromText ("00000000-0000-4000-8000-00000000000" <> Text.pack (show n))))

requireName :: Text -> Identity.WorkflowName
requireName = either (error . show) id . Identity.mkWorkflowName

requireId :: Text -> Identity.WorkflowId
requireId = either (error . show) id . Identity.mkWorkflowId

timerState :: KirokuStore -> Int -> IO (Text, Maybe Text)
timerState store n =
  expectStore store . runTransaction $
    Tx.statement ("00000000-0000-4000-8000-000000000" <> Text.pack (show n), "") $
      preparable
        "SELECT status, last_error FROM keiro.keiro_timers WHERE timer_id = $1::uuid AND $2 = ''"
        textPair
        ( Decoders.singleRow
            ( (,)
                <$> Decoders.column (Decoders.nonNullable Decoders.text)
                <*> Decoders.column (Decoders.nullable Decoders.text)
            )
        )

rowState :: KirokuStore -> Text -> Text -> IO (Text, Maybe Text)
rowState store name wid =
  expectStore store . runTransaction $
    Tx.statement (name, wid) $
      preparable
        "SELECT status, last_error FROM keiro.keiro_workflows WHERE workflow_name = $1 AND workflow_id = $2"
        textPair
        ( Decoders.singleRow
            ( (,)
                <$> Decoders.column (Decoders.nonNullable Decoders.text)
                <*> Decoders.column (Decoders.nullable Decoders.text)
            )
        )

execute :: KirokuStore -> Text -> (Text, Text) -> IO ()
execute store text params =
  expectStore store . runTransaction $ Tx.statement params (preparable text textPair Decoders.noResult)

pairs :: KirokuStore -> Text -> IO [(Text, Text)]
pairs store text =
  expectStore store . runTransaction $
    Tx.statement () $
      preparable
        text
        Encoders.noParams
        (Decoders.rowList ((,) <$> Decoders.column (Decoders.nonNullable Decoders.text) <*> Decoders.column (Decoders.nonNullable Decoders.text)))

count :: KirokuStore -> Text -> IO Int64
count store text =
  expectStore store . runTransaction $
    Tx.statement () (preparable text Encoders.noParams (Decoders.singleRow (Decoders.column (Decoders.nonNullable Decoders.int8))))

textPair :: Encoders.Params (Text, Text)
textPair =
  (fst >$< Encoders.param (Encoders.nonNullable Encoders.text))
    <> (snd >$< Encoders.param (Encoders.nonNullable Encoders.text))

sql :: KirokuStore -> Text -> IO ()
sql store text = expectStore store (runTransaction (Tx.sql (encodeUtf8 text)))

expectStore :: KirokuStore -> Eff '[Store, Error StoreError, IOE] a -> IO a
expectStore store action = runStoreIO store action >>= either (fail . show) pure
