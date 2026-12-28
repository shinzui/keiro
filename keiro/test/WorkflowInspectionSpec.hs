{-# LANGUAGE OverloadedRecordDot #-}

module WorkflowInspectionSpec (spec) where

import Control.Concurrent (forkFinally, killThread)
import Control.Concurrent.MVar
import Control.Exception (bracket, throwIO)
import Control.Monad (forM, forM_, replicateM)
import Control.Monad.IO.Class (liftIO)
import Data.Aeson (Value (..))
import Data.Aeson qualified as Aeson
import Data.Int (Int64)
import Data.List (nub, sort)
import Data.List.NonEmpty (NonEmpty (..))
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Encoding (encodeUtf8)
import Data.Time (UTCTime)
import Data.UUID qualified as UUID
import Effectful (Eff, IOE)
import Effectful.Error.Static (Error)
import Hasql.Decoders qualified as D
import Hasql.Encoders qualified as E
import Hasql.Pool qualified as Pool
import Hasql.Session qualified as Session
import Hasql.Statement qualified as Statement
import Hasql.Transaction.Sessions qualified as Transactions
import Keiro.Inspection.Cursor
import Keiro.Test.Postgres
import Keiro.Workflow (appendJournalEntry, continueAsNew, runWorkflow)
import Keiro.Workflow.Awakeable.Schema qualified as Awakeable
import Keiro.Workflow.Child.Schema qualified as Child
import Keiro.Workflow.Inspection
import Keiro.Workflow.Instance qualified as Instance
import Keiro.Workflow.Schema qualified as Schema
import Keiro.Workflow.Types
import Keiro.Workflow.Types qualified as Identity
import Kiroku.Store.Append (appendToStream)
import Kiroku.Store.Connection (KirokuStore (..))
import Kiroku.Store.Effect (Store, runStoreIO)
import Kiroku.Store.Error (StoreError)
import Kiroku.Store.Transaction (runTransaction)
import Kiroku.Store.Types (EventData (..), EventType (..), ExpectedVersion (..))
import System.Timeout (timeout)
import Test.Hspec
import "hasql-transaction" Hasql.Transaction qualified as Tx

spec :: Fixture -> Spec
spec fixture = describe "Keiro.Workflow.Inspection" $ do
  describe "current workflow batch" $ do
    around (withFreshStore fixture) $ do
      it "preserves ordered hits, misses, absent labels and recorded JSON nulls" $ \store -> do
        let a@(name, wid) = workflowKey "test" "owner"
            keys = [a, workflowKey "test" "missing", a]
        clock <- expectStore store Schema.inspectionObservedAt
        forM_ [("present", String "value"), ("null", Null)] $ \(label, value) ->
          expectStore store (appendJournalEntry name wid (StepRecorded label value clock))
        row <- expectStore store (Instance.lookupInstance name wid) >>= maybe (fail "missing fixture") pure
        forM_ [(["present", "missing", "null"], [Just (String "value"), Nothing, Just Null]), (["missing", "null", "null"], [Nothing, Just Null, Just Null]), ([], [])] $ \(labels, values) -> do
          let hit = Just (CurrentWorkflow row values)
          checkParity store keys labels `shouldReturn` [hit, Nothing, hit]
      it "checks counts before text, including duplicate inputs and empty keys" $ \store -> do
        let key = workflowKey "a" "b"
            keys = replicate 100 key
            labels = replicate 8 "label"
            batch ks ls = use store (lookupCurrentWorkflowsSession ks ls)
        batch keys labels `shouldReturn` Right (replicate 100 Nothing)
        sql store "INSERT INTO keiro.keiro_workflows(workflow_name,workflow_id,status) VALUES ('a','b','running')"
        full <- checkParity store keys labels
        map (fmap (.selectedResults)) full `shouldBe` replicate 100 (Just (replicate 8 Nothing))
        batch (key : keys) labels `shouldReturn` Left TooManyWorkflowKeys
        batch keys ("label" : labels) `shouldReturn` Left TooManyWorkflowLabels
        batch [] labels `shouldReturn` Right []
        batch [] ("label" : labels) `shouldReturn` Left TooManyWorkflowLabels
        batch [] ["bad\0label"] `shouldReturn` Left InvalidWorkflowBatchText
        forM_ [workflowKey "a\0" "b", workflowKey "a" "b\0"] $ \bad ->
          batch [bad] [] `shouldReturn` Left InvalidWorkflowBatchText
        validateWorkflowBatch (repeat key) (repeat "\0") `shouldBe` Left TooManyWorkflowKeys
        validateWorkflowBatch [key] (repeat "\0") `shouldBe` Left TooManyWorkflowLabels
      it "counts UTF-8 bytes across all occurrences up to 256 KiB" $ \store -> do
        let keys = replicate 2 (workflowKey "界" "a")
            label = Text.replicate 65534 "é"
            batch suffix = use store (lookupCurrentWorkflowsSession keys [label, label <> suffix])
        batch "" `shouldReturn` Right [Nothing, Nothing]
        batch "x" `shouldReturn` Left WorkflowBatchInputTooLarge
      it "fails the whole read on a partially null header even with no labels" $ \store -> do
        sql store "INSERT INTO keiro.keiro_workflows(workflow_name,workflow_id,status) VALUES ('test','owner','running')"
        let keys = [workflowKey "test" "owner", workflowKey "test" "absent"]
        _ <- checkParity store keys []
        sql store "ALTER TABLE keiro.keiro_workflows ALTER COLUMN attempts DROP NOT NULL; UPDATE keiro.keiro_workflows SET attempts=NULL"
        result <- Pool.use store.pool (lookupCurrentWorkflowsSession keys [])
        case result of
          Left err -> show err `shouldContain` "Invalid workflow batch header"
          Right _ -> expectationFailure "accepted a malformed header"
      it "charges the complete header and refuses even one excess byte" $ \store -> do
        sql
          store
          """
          INSERT INTO keiro.keiro_workflows(workflow_name,workflow_id,status,leased_by)
          VALUES ('界','owner','running','worker');
          UPDATE keiro.keiro_workflows SET last_error = repeat('x',
            4194304 - octet_length(workflow_name || workflow_id || status || leased_by))
          """
        let keys = [workflowKey "界" "owner"]
        _ <- checkParity store keys []
        sql store "UPDATE keiro.keiro_workflows SET last_error=last_error || 'x'"
        use store (lookupCurrentWorkflowsSession keys []) `shouldReturn` Left WorkflowBatchResultTooLarge
      it "uses both coordinates and the header generation, even for retained and parked rows" $ \store -> do
        sql
          store
          """
          INSERT INTO keiro.keiro_workflows(workflow_name,workflow_id,generation,status,attempts,
            last_error,next_attempt_at,wake_after,leased_by,lease_expires_at,completed_at,stream_share)
          VALUES ('支払_%''\\λ','same',2,'suspended',3,'問題',now(),now(),'worker',now(),NULL,0),
                 ('other','same',0,'completed',0,NULL,NULL,NULL,NULL,NULL,now(),0),
                 ('other','different',1,'failed',1,'parked',NULL,NULL,NULL,NULL,now(),2);
          INSERT INTO keiro.keiro_workflow_steps(workflow_name,workflow_id,generation,step_name,result)
          VALUES ('支払_%''\\λ','same',2,'_%''','1'), ('other','same',0,'_%''','2'),
                 ('other','different',0,'_%''','3'), ('orphan','gone',0,'_%''','4')
          """
        let name = "支払_%'\\λ"
            keys = [workflowKey name "same", workflowKey "other" "same", workflowKey name "different", workflowKey "other" "different", workflowKey "orphan" "gone"]
        rows <- checkParity store keys ["_%'"]
        map (fmap (.selectedResults)) rows `shouldBe` [Just [Just (Number 1)], Just [Just (Number 2)], Nothing, Just [Nothing], Nothing]
      it "follows continueAsNew even before a selected step is recorded again" $ \store -> do
        let key@(name, wid) = workflowKey "rotation" "owner"
            readCurrent = map (fmap (\r -> (r.header.generation, r.selectedResults))) <$> checkParity store [key] ["old"]
        clock <- expectStore store Schema.inspectionObservedAt
        expectStore store (appendJournalEntry name wid (StepRecorded "old" Null clock))
        readCurrent `shouldReturn` [Just (0, [Just Null])]
        _ <- expectStore store (runWorkflow name wid (continueAsNew () >> pure ()))
        readCurrent `shouldReturn` [Just (1, [Nothing])]
      it "sizes escaped JSON and JSON null precisely, ignoring other labels and generations" $ \store -> do
        sql
          store
          """
          INSERT INTO keiro.keiro_workflows(workflow_name,workflow_id,generation,status)
          VALUES ('batch','owner',1,'running');
          INSERT INTO keiro.keiro_workflow_steps(workflow_name,workflow_id,generation,step_name,result)
          VALUES ('batch','owner',0,'value',to_jsonb(repeat('x',4194305))),
                 ('batch','owner',1,'other',to_jsonb(repeat('x',4194305))),
                 ('batch','owner',1,'null','null'),
                 ('batch','owner',1,'value',to_jsonb(repeat(chr(1),600000)));
          UPDATE keiro.keiro_workflow_steps s
          SET result = to_jsonb((s.result #>> '{}') || repeat('x',
             4194304 - octet_length(w.workflow_id || w.workflow_name || w.status)
                     - octet_length(s.result::text) - octet_length('null'::jsonb::text)))
          FROM keiro.keiro_workflows w WHERE s.generation=1 AND s.step_name='value'
          """
        let keys = [workflowKey "batch" "owner"]
            labels = ["value", "null"]
        _ <- checkParity store keys labels
        sql store "UPDATE keiro.keiro_workflow_steps SET result=to_jsonb((result #>> '{}') || 'x') WHERE generation=1 AND step_name='value'"
        use store (lookupCurrentWorkflowsSession keys labels) `shouldReturn` Left WorkflowBatchResultTooLarge
      it "charges repeated small results together and leaves the header, steps and journal untouched" $ \store -> do
        let key@(name, wid) = workflowKey "batch" "owner"
            observe = do
              row <- expectStore store (Instance.lookupInstance name wid)
              steps <- expectStore store (loadStepIndexPage name wid (DetailPageQuery Nothing 10 Nothing)) >>= right
              journal <- expectStore store (readWorkflowJournalPage name wid (DetailPageQuery Nothing 10 Nothing)) >>= right
              pure (row, steps.items, journal.items)
            batch count = lookupCurrentWorkflowsSession (replicate count key) (replicate 8 "value")
        clock <- expectStore store Schema.inspectionObservedAt
        expectStore store (appendJournalEntry name wid (StepRecorded "value" (String (Text.replicate 5300 "v")) clock))
        original <- observe
        (small, large) <- use store $ do
          Session.script "BEGIN READ ONLY"
          success <- batch 98
          overflow <- batch 100
          Session.script "COMMIT"
          pure (success, overflow)
        fmap length small `shouldBe` Right 98
        large `shouldBe` Left WorkflowBatchResultTooLarge
        observe `shouldReturn` original
      it "keeps unavailable step storage in the outer error channel" $ \store -> do
        sql store "ALTER TABLE keiro.keiro_workflow_steps RENAME TO unavailable_steps"
        result <- Pool.use store.pool (lookupCurrentWorkflowsSession [workflowKey "test" "owner"] ["value"])
        case result of
          Left err -> show err `shouldContain` "42P01"
          Right _ -> expectationFailure "storage failure became a batch response"
      it "checks statement counts against point reads with unrelated journal history" $ \store -> do
        let number = Text.pack . show
            keys = [workflowKey "batch" (number n) | n <- [1000, 990 .. 10 :: Int]]
            labels = map number [1 .. 8 :: Int]
            compareReads selected wanted = do
              (((points, final), baseline), (result, executions)) <- use store $ do
                baseline <- measure (pointReads selected wanted)
                batch <- measure (lookupCurrentWorkflowsSession selected wanted)
                pure (baseline, batch)
              expectPointCounts (length selected) (length wanted) baseline
              expectOneBatch executions
              map (fmap (.header)) points `shouldBe` final
              result `shouldBe` Right points
              map (fmap (.selectedResults)) points
                `shouldBe` [Just [Just (String (unWorkflowId wid <> "/" <> label)) | label <- wanted] | (_, wid) <- selected]
        sql
          store
          """
          INSERT INTO keiro.keiro_workflows(workflow_name,workflow_id,status)
          SELECT 'batch', n::text, 'running' FROM generate_series(1,1000) n;
          INSERT INTO keiro.keiro_workflow_steps(workflow_name,workflow_id,step_name,result)
          SELECT 'batch', n::text, l::text, to_jsonb(n || '/' || l)
          FROM generate_series(10,1000,10) n CROSS JOIN generate_series(1,8) l
          """
        compareReads keys labels
        clock <- expectStore store Schema.inspectionObservedAt
        let record wid label value = expectStore store (appendJournalEntry (requireWorkflowName "batch") (requireWorkflowId wid) (StepRecorded label (String value) clock))
        forM_ [1 .. 1024 :: Int] $ \n -> record "1" (number n) (Text.replicate 8192 "x")
        record "1000" "large" (Text.replicate 4194305 "x")
        sql store "ANALYZE keiro.keiro_workflows; ANALYZE keiro.keiro_workflow_steps"
        forM_ [1, 20, 100] $ \size -> compareReads (take size keys) labels
        compareReads keys ["1"]
        compareReads keys []
        (overflow, executions) <- use store (measure (lookupCurrentWorkflowsSession keys ["large"]))
        overflow `shouldBe` Left WorkflowBatchResultTooLarge
        expectOneBatch executions
        forM_ [([], labels, Right []), (keys <> keys, labels, Left TooManyWorkflowKeys), ([], "extra" : labels, Left TooManyWorkflowLabels), (keys, ["\0"], Left InvalidWorkflowBatchText), (keys, [Text.replicate 262145 "x"], Left WorkflowBatchInputTooLarge)] $ \(selected, wanted, expected) ->
          use store (measure (lookupCurrentWorkflowsSession selected wanted)) `shouldReturn` (expected, [])
    it "observes one side of an atomic two-owner rotation across independent pools" $
      withFreshResourceStoresSameDatabase fixture $ \((reader, _), (writer, _)) -> do
        sql
          reader
          """
          INSERT INTO keiro.keiro_workflows(workflow_name,workflow_id,status)
          VALUES ('race','a','running'), ('race','b','running');
          INSERT INTO keiro.keiro_workflow_steps(workflow_name,workflow_id,step_name,result)
          SELECT workflow_name, workflow_id, 'value', to_jsonb('old-' || workflow_id)
          FROM keiro.keiro_workflows
          """
        let keys = map (workflowKey "race") ["a", "b"]
            observe = use reader (lookupCurrentWorkflowsSession keys ["value"]) >>= right
            signature = map (fmap (\r -> (r.header.generation, r.selectedResults)))
            expected gen prefix = [Just (gen, [Just (String (prefix <> wid))]) | wid <- ["a", "b"]]
        ready <- newEmptyMVar
        release <- newEmptyMVar
        done <- newEmptyMVar
        let rotate = use writer $ do
              Session.script
                """
                BEGIN;
                UPDATE keiro.keiro_workflows SET generation=1;
                INSERT INTO keiro.keiro_workflow_steps(workflow_name,workflow_id,generation,step_name,result)
                SELECT workflow_name, workflow_id, generation, 'value', to_jsonb('new-' || workflow_id)
                FROM keiro.keiro_workflows
                """
              liftIO (putMVar ready () >> readMVar release)
              Session.script "COMMIT"
            cleanup tid = do
              _ <- tryPutMVar release ()
              timeout 5000000 (readMVar done) >>= \case
                Nothing -> killThread tid
                Just _ -> pure ()
        bracket (forkFinally rotate (putMVar done)) cleanup $ \_ -> do
          outcome <- timeout 15000000 $ do
            takeMVar ready
            old <- observe
            signature old `shouldBe` expected 0 "old-"
            putMVar release ()
            samples <- replicateM 20 observe
            readMVar done >>= either throwIO pure
            new <- observe
            signature new `shouldBe` expected 1 "new-"
            forM_ samples $ \sample -> sample `shouldSatisfy` (\rows -> rows == old || rows == new)
          outcome `shouldBe` Just ()
  describe "opaque cursors" $ do
    it "round-trips Unicode and exact timestamps, rejects foreign kinds and oversized tokens" $ do
      let payload = ("承認" :: Text, "workflow/1" :: Text, read "2026-10-20 01:02:03.123456 UTC" :: UTCTime)
          token = encodeCursor "wf-key2" payload
      decodeCursor "wf-key2" token `shouldBe` Right payload
      encodeCursorBounded "wf-key2" payload `shouldBe` Just token
      encodeCursorBounded "wf-key2" (Text.replicate 100000 "界") `shouldBe` Nothing
      (decodeCursor "wf-created" token :: Either CursorError Value) `shouldBe` Left (CursorKindMismatch "wf-created" "wf-key2")
      forM_ ["not-a-cursor", "", Text.replicate 4097 "a", "===="] $ \bad ->
        (decodeCursor "wf-key2" (InspectionCursor bad) :: Either CursorError Value) `shouldSatisfy` (\case Left (MalformedCursor _) -> True; _ -> False)
  around (withFreshStore fixture) $ do
    it "encodes every count as a JSON integer beyond 32 bits" $ \_ -> do
      let counts = WorkflowStatusCounts 4294967296 0 0 0 0 0 0
      Aeson.toJSON counts `shouldBe` Aeson.object ["running" Aeson..= (4294967296 :: Integer), "retrying" Aeson..= (0 :: Int), "sleeping" Aeson..= (0 :: Int), "awaiting" Aeson..= (0 :: Int), "completed" Aeson..= (0 :: Int), "cancelled" Aeson..= (0 :: Int), "failed" Aeson..= (0 :: Int)]
    it "counts empty selections and exact names with one database observation" $ \store -> do
      empty <- expectStore store (countWorkflowInstancesByStatus (WorkflowCountsQuery Nothing))
      empty.counts `shouldBe` WorkflowStatusCounts 0 0 0 0 0 0 0
      empty.observedAt `shouldSatisfy` (> read "2026-01-01 00:00:00 UTC")
      sql store "INSERT INTO keiro.keiro_workflows(workflow_id,workflow_name,status) VALUES ('one','支払_%''\\ λ','running'),('two','支払_other','failed')"
      exact <- expectStore store (countWorkflowInstancesByStatus (WorkflowCountsQuery (Just "支払_%'\\ λ")))
      exact.counts `shouldBe` WorkflowStatusCounts 1 0 0 0 0 0 0
      absent <- expectStore store (countWorkflowInstancesByStatus (WorkflowCountsQuery (Just "absent")))
      absent.counts `shouldBe` empty.counts
    it "counts every class beyond one list page and ignores lease and retry clocks" $ \store -> do
      sql store "INSERT INTO keiro.keiro_workflows(workflow_id,workflow_name,status,attempts,wake_after,next_attempt_at,leased_by,lease_expires_at,generation) SELECT 'counts-'||lpad(n::text,4,'0'),'counts',CASE n%7 WHEN 0 THEN 'running' WHEN 1 THEN 'running' WHEN 2 THEN 'suspended' WHEN 3 THEN 'suspended' WHEN 4 THEN 'completed' WHEN 5 THEN 'cancelled' ELSE 'failed' END,CASE WHEN n%7=1 THEN -1 ELSE 0 END,CASE WHEN n%7=2 THEN '2020-01-01+00'::timestamptz END,'2099-01-01+00'::timestamptz,'worker','2099-01-01+00'::timestamptz,5 FROM generate_series(1,700) n"
      result <- expectStore store (countWorkflowInstancesByStatus (WorkflowCountsQuery Nothing))
      result.counts `shouldBe` WorkflowStatusCounts 100 100 100 100 100 100 100
      pages <- drain store defaultWorkflowListQuery {pageSize = 500}
      let rows = concatMap (.items) pages
      length rows `shouldBe` 700
      forM_ [minBound .. maxBound] $ \cls ->
        length (filter ((== cls) . statusClassOf) rows) `shouldBe` 100
      sql store "UPDATE keiro.keiro_workflows SET attempts=0 WHERE status='running'; UPDATE keiro.keiro_workflows SET wake_after=NULL WHERE status='suspended'"
      transitioned <- expectStore store (countWorkflowInstancesByStatus (WorkflowCountsQuery Nothing))
      transitioned.counts `shouldBe` WorkflowStatusCounts 200 0 0 200 100 100 100
    it "rechecks every header field against its exact image, including old and far-future dates" $ \store -> do
      let fields =
            [ ("workflow_id", "'two'"),
              ("workflow_name", "'other'"),
              ("generation", "1"),
              ("status", "'failed'"),
              ("attempts", "0"),
              ("last_error", "'revised'"),
              ("next_attempt_at", "NULL"),
              ("wake_after", "NULL"),
              ("leased_by", "NULL"),
              ("lease_expires_at", "NULL"),
              ("created_at", "'0002-01-01 00:00:00 BC'"),
              ("updated_at", "'294276-01-01 00:00:00.123456+00'"),
              ("completed_at", "NULL"),
              ("created_at", "'infinity'"),
              ("updated_at", "'-infinity'"),
              ("next_attempt_at", "'infinity'"),
              ("wake_after", "'-infinity'"),
              ("lease_expires_at", "'infinity'"),
              ("completed_at", "'-infinity'")
            ]
          readHeader known name wid =
            Pool.use store.pool (Instance.lookupInstanceConditionalSession 4096 known (requireWorkflowName name) (requireWorkflowId wid)) >>= either (fail . show) pure
      forM_ fields $ \(field, value) -> do
        sql store "DELETE FROM keiro.keiro_workflows; INSERT INTO keiro.keiro_workflows(workflow_id,workflow_name,status,attempts,last_error,next_attempt_at,wake_after,leased_by,lease_expires_at,created_at,updated_at,completed_at) VALUES ('one','header','running',2,'問題','1910-01-01 01:02:03.123456+00','2050-01-01+00','worker','2070-01-01+00','0001-01-01 00:00:00 BC','1970-01-01 00:00:00.123456+00','2026-01-01+00')"
        initial <- readHeader Nothing "header" "one"
        (key, original) <- case initial of
          Just (Instance.HeaderChanged key row) -> pure (key, row)
          other -> fail (show other)
        shouldBe (Just original) =<< expectStore store (Instance.lookupInstance (requireWorkflowName "header") (requireWorkflowId "one"))
        shouldReturn (readHeader (Just key) "header" "one") (Just Instance.HeaderUnchanged)
        sql store ("UPDATE keiro.keiro_workflows SET " <> field <> "=" <> value)
        let name = if field == "workflow_name" then "other" else "header"
            wid = if field == "workflow_id" then "two" else "one"
        changed <- readHeader (Just key) name wid
        case changed of
          Just (Instance.HeaderChanged next row) -> do
            shouldBe (Just row) =<< expectStore store (Instance.lookupInstance (requireWorkflowName name) (requireWorkflowId wid))
            shouldReturn (readHeader (Just next) name wid) (Just Instance.HeaderUnchanged)
          other -> fail ("did not observe changed " <> Text.unpack field <> ": " <> show other)
        shouldReturn (readHeader (Just key) "absent" "one") Nothing
        sql store "DELETE FROM keiro.keiro_workflows"
        shouldReturn (readHeader (Just key) name wid) Nothing
    it "rejects header images before returning oversized text or escaped JSON" $ \store -> do
      sql store "INSERT INTO keiro.keiro_workflows(workflow_id,workflow_name,status,last_error) VALUES ('one','header','running',repeat('x',5000))"
      let readHeader = Pool.use store.pool (Instance.lookupInstanceConditionalSession 512 Nothing (requireWorkflowName "header") (requireWorkflowId "one"))
      shouldReturn readHeader (Right (Just Instance.HeaderImageTooLarge))
      sql store "UPDATE keiro.keiro_workflows SET last_error=repeat(chr(1),100)"
      shouldReturn readHeader (Right (Just Instance.HeaderImageTooLarge))
    it "reads fresh, owner-scoped headers through a reused session action" $ \store -> do
      sql store "INSERT INTO keiro.keiro_workflows(workflow_id,workflow_name,status) VALUES ('one','header','running')"
      let readHeader = Pool.use store.pool (Instance.lookupInstanceSession (requireWorkflowName "header") (requireWorkflowId "one")) >>= either (fail . show) pure
      initial <- readHeader
      shouldBe initial =<< expectStore store (Instance.lookupInstance (requireWorkflowName "header") (requireWorkflowId "one"))
      sql store "UPDATE keiro.keiro_workflows SET generation=1,status='failed',last_error='new' WHERE workflow_id='one' AND workflow_name='header'"
      refreshed <- readHeader
      shouldBe (fmap (\row -> (row.generation, row.status, row.lastError)) refreshed) (Just (1, Instance.WfFailed, Just "new"))
      shouldReturn (Pool.use store.pool (Instance.lookupInstanceSession (requireWorkflowName "other") (requireWorkflowId "one"))) (Right Nothing)
    it "rejects an outgoing cursor that clients could not resume within the cursor limit" $ \store -> do
      sql store "INSERT INTO keiro.keiro_workflows(workflow_id,workflow_name,status) VALUES ('a',repeat('界',2000),'running'),('b',repeat('界',2000),'running')"
      result <- expectStore store (listWorkflowInstancesPage defaultWorkflowListQuery {pageSize = 1})
      result `shouldBe` Left CursorResultTooLarge
    it "preserves large ordinary keys and includes them in both list orderings" $ \store -> do
      sql store "WITH bytes AS (SELECT string_agg(md5(n::text),'') value FROM generate_series(1,120) n) INSERT INTO keiro.keiro_workflows(workflow_id,workflow_name,status) SELECT left(value,2680),'a','running' FROM bytes UNION ALL SELECT 'b',left(value,2680),'completed' FROM bytes"
      original <- expectStore store (Instance.listWorkflowInstances Instance.defaultWorkflowInstanceFilter)
      length original `shouldBe` 2
      forM_ [ByKey, ByCreatedDesc] $ \ordering -> do
        pages <- drain store defaultWorkflowListQuery {pageSize = 1, ordering = ordering}
        sort (map (.workflowId) (concatMap (.items) pages)) `shouldBe` sort (map (.workflowId) original)
        map (length . (.items)) pages `shouldBe` [1, 1]
      running <- inspect store defaultWorkflowListQuery {classes = Just (ClassRunning :| [])}
      map statusClassOf running.items `shouldBe` [ClassRunning]
    it "pages wide keys without an obsolete exceptional-population limit" $ \store -> do
      sql store "INSERT INTO keiro.keiro_workflows(workflow_id,workflow_name,status) SELECT 'wide-'||lpad(n::text,3,'0'),repeat('x',2700),'running' FROM generate_series(1,65) n; INSERT INTO keiro.keiro_workflows(workflow_id,workflow_name,status) VALUES ('normal','normal','running')"
      forM_ [ByKey, ByCreatedDesc] $ \ordering -> do
        pages <- drain store defaultWorkflowListQuery {pageSize = 10, ordering}
        length (concatMap (.items) pages) `shouldBe` 66
      absent <- inspect store defaultWorkflowListQuery {workflowName = Just "absent"}
      absent.items `shouldBe` []
      normal <- inspect store defaultWorkflowListQuery {workflowName = Just "normal"}
      map (.workflowId) normal.items `shouldBe` ["normal"]
      sql store "DELETE FROM keiro.keiro_workflows; INSERT INTO keiro.keiro_workflows(workflow_id,workflow_name,status) SELECT 'bytes-'||n,repeat('x',131072),'running' FROM generate_series(1,2) n"
      expectStore store (listWorkflowInstancesPage defaultWorkflowListQuery {pageSize = 1}) `shouldReturn` Left CursorResultTooLarge
    it "orders by id before name and refuses the old key cursor kind" $ \store -> do
      sql store "INSERT INTO keiro.keiro_workflows(workflow_id,workflow_name,status) VALUES ('a','z','running'),('z','a','running')"
      pages <- drain store defaultWorkflowListQuery {pageSize = 1}
      map (\row -> (row.workflowId, row.workflowName)) (concatMap (.items) pages) `shouldBe` [("a", "z"), ("z", "a")]
      legacy <- expectStore store (Instance.listWorkflowInstances Instance.defaultWorkflowInstanceFilter)
      map (.workflowId) legacy `shouldBe` ["z", "a"]
      let old = encodeCursor "wf-key" ("a" :: Text, "z" :: Text)
      validateWorkflowListQuery defaultWorkflowListQuery {cursor = Just old} `shouldBe` Left (InvalidCursor (CursorKindMismatch "wf-key2" "wf-key"))
      expectStore store (listWorkflowInstancesPage defaultWorkflowListQuery {cursor = Just old}) `shouldReturn` Left (InvalidCursor (CursorKindMismatch "wf-key2" "wf-key"))
    it "classifies every stored row identically in Haskell and SQL without modifying rows" $ \store -> do
      sql store "INSERT INTO keiro.keiro_workflows(workflow_id, workflow_name, status, attempts, wake_after) VALUES ('running','test','running',0,NULL),('retrying','test','running',2,NULL),('sleeping','test','suspended',0,now()+interval '1 hour'),('awaiting','test','suspended',0,NULL),('completed','test','completed',0,NULL),('cancelled','test','cancelled',0,NULL),('failed','test','failed',0,NULL)"
      sql store "UPDATE keiro.keiro_workflows SET status='running' WHERE workflow_id='failed'"
      _ <- expectStore store (Instance.claimInstance "stuck-worker" 30 (requireWorkflowName "test") (requireWorkflowId "failed"))
      expectStore store (runTransaction (Instance.upsertInstanceTx "failed" "test" 0 Instance.WfFailed (Just "exhausted")))
      original <- expectStore store (Instance.listWorkflowInstances Instance.defaultWorkflowInstanceFilter)
      pages <- forM [minBound .. maxBound] $ \status -> do
        page <- inspect store defaultWorkflowListQuery {classes = Just (status :| [])}
        map statusClassOf page.items `shouldBe` [status]
        if status == ClassFailed then map (.leasedBy) page.items `shouldBe` [Just "stuck-worker"] else pure ()
        pure page.items
      sort (map (.workflowId) (concat pages)) `shouldBe` sort (map (.workflowId) original)
      afterRows <- expectStore store (Instance.listWorkflowInstances Instance.defaultWorkflowInstanceFilter)
      afterRows `shouldBe` original
    it "pages key order completely, and omits continuation on a full final page" $ \store -> do
      seed store 23
      sql store "UPDATE keiro.keiro_workflows SET status=CASE WHEN right(workflow_id,1) IN ('1','4','7') THEN 'failed' WHEN right(workflow_id,1) IN ('2','5','8') THEN 'completed' ELSE status END"
      pages <- drain store defaultWorkflowListQuery {pageSize = 5}
      map (length . (.items)) pages `shouldBe` [5, 5, 5, 5, 3]
      let keys = map (\row -> (row.workflowId, row.workflowName)) (concatMap (.items) pages)
      length (nub keys) `shouldBe` 23
      keys `shouldBe` sort keys
      filtered <- drain store defaultWorkflowListQuery {pageSize = 3, classes = Just (ClassFailed :| [ClassCompleted, ClassFailed])}
      concatMap (.items) filtered `shouldBe` filter (\row -> statusClassOf row `elem` [ClassFailed, ClassCompleted]) (concatMap (.items) pages)
      sql store "DELETE FROM keiro.keiro_workflows WHERE workflow_id > 'w-020'"
      full <- drain store defaultWorkflowListQuery {pageSize = 5}
      map (length . (.items)) full `shouldBe` [5, 5, 5, 5]
      map (.nextCursor) full `shouldSatisfy` (\tokens -> case reverse tokens of Nothing : _ -> True; _ -> False)
    it "pages newest creation first including tied timestamps and observes an empty page clock" $ \store -> do
      seed store 12
      pages <- drain store defaultWorkflowListQuery {pageSize = 5, ordering = ByCreatedDesc}
      map (length . (.items)) pages `shouldBe` [5, 5, 2]
      let keys = map (\row -> (row.createdAt, row.workflowName, row.workflowId)) (concatMap (.items) pages)
      keys `shouldBe` reverse (sort keys)
      empty <- inspect store defaultWorkflowListQuery {workflowName = Just "absent"}
      empty.items `shouldBe` []
      empty.nextCursor `shouldBe` Nothing
      empty.observedAt `shouldSatisfy` (> read "2026-01-01 00:00:00 UTC")
    it "rejects sizes and malformed or cross-order cursors before reading" $ \store -> do
      forM_ [0, 501, maxBound] $ \size ->
        expectStore store (listWorkflowInstancesPage defaultWorkflowListQuery {pageSize = size}) `shouldReturn` Left (InvalidPageSize size)
      malformed <- expectStore store (listWorkflowInstancesPage defaultWorkflowListQuery {cursor = Just (InspectionCursor "not-a-cursor")})
      malformed `shouldSatisfy` (\case Left (InvalidCursor (MalformedCursor _)) -> True; _ -> False)
      seed store 2
      first <- inspect store defaultWorkflowListQuery {pageSize = 1}
      crossOrder <- expectStore store (listWorkflowInstancesPage defaultWorkflowListQuery {ordering = ByCreatedDesc, cursor = first.nextCursor})
      crossOrder `shouldSatisfy` (\case Left (InvalidCursor (CursorKindMismatch "wf-created" "wf-key2")) -> True; _ -> False)
    it "applies half-open creation and update windows" $ \store -> do
      sql store "INSERT INTO keiro.keiro_workflows(workflow_id,workflow_name,status,created_at,updated_at) SELECT 'window-'||n,'window','running','2026-10-01 00:00:00+00'::timestamptz+n*interval '1 hour','2026-10-01 00:00:00+00'::timestamptz+n*interval '1 hour' FROM generate_series(0,2) n"
      let boundary = read "2026-10-01 01:00:00 UTC" :: UTCTime
      forM_ [defaultWorkflowListQuery {createdSince = Just boundary}, defaultWorkflowListQuery {updatedSince = Just boundary}] $ \query -> do
        page <- inspect store query
        length page.items `shouldBe` 2
      forM_ [defaultWorkflowListQuery {createdBefore = Just boundary}, defaultWorkflowListQuery {updatedBefore = Just boundary}] $ \query -> do
        page <- inspect store query
        length page.items `shouldBe` 1
    it "observes then-current inserts strictly beyond the cursor" $ \store -> do
      seed store 3
      first <- inspect store defaultWorkflowListQuery {pageSize = 1}
      sql store "INSERT INTO keiro.keiro_workflows(workflow_id,workflow_name,status) VALUES ('a','a','running'),('z','z','running')"
      second <- inspect store defaultWorkflowListQuery {cursor = first.nextCursor}
      map (.workflowId) second.items `shouldSatisfy` elem "z"
      map (.workflowId) second.items `shouldSatisfy` not . elem "a"
    it "independently pages journal and steps and rejects cross-owner and rotated generation cursors" $ \store -> do
      clock <- expectStore store Schema.inspectionObservedAt
      forM_ ["a", "b", "c"] $ \step -> expectStore store (appendJournalEntry (requireWorkflowName "test") (requireWorkflowId "owner") (StepRecorded step Null clock))
      first <- expectStore store (readWorkflowJournalPage (requireWorkflowName "test") (requireWorkflowId "owner") (DetailPageQuery Nothing 2 Nothing)) >>= right
      length first.items `shouldBe` 2
      second <- expectStore store (readWorkflowJournalPage (requireWorkflowName "test") (requireWorkflowId "owner") (DetailPageQuery Nothing 2 first.nextCursor)) >>= right
      length second.items `shouldBe` 1
      second.nextCursor `shouldBe` Nothing
      steps <- expectStore store (loadStepIndexPage (requireWorkflowName "test") (requireWorkflowId "owner") (DetailPageQuery Nothing 2 Nothing)) >>= right
      length steps.items `shouldBe` 2
      other <- expectStore store (loadStepIndexPage (requireWorkflowName "test") (requireWorkflowId "different") (DetailPageQuery Nothing 2 steps.nextCursor))
      other `shouldSatisfy` (\case Left (InvalidCursor _) -> True; _ -> False)
      beforeRotation <- expectStore store (countWorkflowInstancesByStatus (WorkflowCountsQuery Nothing))
      _ <- expectStore store (runWorkflow (requireWorkflowName "test") (requireWorkflowId "owner") (continueAsNew () >> pure ()))
      afterRotation <- expectStore store (countWorkflowInstancesByStatus (WorkflowCountsQuery Nothing))
      afterRotation.counts `shouldBe` beforeRotation.counts
      rotated <- expectStore store (loadStepIndexPage (requireWorkflowName "test") (requireWorkflowId "owner") (DetailPageQuery Nothing 2 steps.nextCursor))
      rotated `shouldBe` Left (CursorGenerationMismatch 1 0)
    it "pages children and directly allocated awakeables through their owning tables" $ \store -> do
      expectStore store $ runTransaction $ do
        Child.registerChildTx "child-a" "child" "owner" "test" "await-a"
        Child.registerChildTx "child-b" "child" "owner" "test" "await-b"
        Awakeable.registerAwakeableTx UUID.nil "test" "owner"
        Awakeable.registerAwakeableTx (maybe (error "UUID fixture") (\x -> x) (UUID.fromString "00000000-0000-0000-0000-000000000001")) "test" "owner"
      first <- expectStore store (listWorkflowChildrenPage (requireWorkflowName "test") (requireWorkflowId "owner") (OwnerPageQuery 1 Nothing)) >>= right
      second <- expectStore store (listWorkflowChildrenPage (requireWorkflowName "test") (requireWorkflowId "owner") (OwnerPageQuery 1 first.nextCursor)) >>= right
      map (.childId) (first.items <> second.items) `shouldBe` ["child-a", "child-b"]
      second.nextCursor `shouldBe` Nothing
      awake <- expectStore store (listWorkflowAwakeablesPage (requireWorkflowName "test") (requireWorkflowId "owner") (OwnerPageQuery 1 Nothing)) >>= right
      following <- expectStore store (listWorkflowAwakeablesPage (requireWorkflowName "test") (requireWorkflowId "owner") (OwnerPageQuery 1 awake.nextCursor)) >>= right
      length (awake.items <> following.items) `shouldBe` 2
      following.nextCursor `shouldBe` Nothing
      foreignPage <- expectStore store (listWorkflowAwakeablesPage (requireWorkflowName "test") (requireWorkflowId "different") (OwnerPageQuery 1 awake.nextCursor))
      foreignPage `shouldSatisfy` (\case Left (InvalidCursor _) -> True; _ -> False)
    it "raises the runtime's decode error instead of returning a partial corrupt journal" $ \store -> do
      _ <- expectStore store (appendToStream (workflowGenerationStreamName (requireWorkflowName "corrupt") (requireWorkflowId "owner") 0) AnyVersion [EventData Nothing (EventType "StepRecorded") (String "invalid") Nothing Nothing Nothing])
      expectStore store (readWorkflowJournalPage (requireWorkflowName "corrupt") (requireWorkflowId "owner") (DetailPageQuery Nothing 2 Nothing))
        `shouldThrow` (\case WorkflowJournalDecodeError _ -> True; _ -> False)

-- Deltas are per prepared name on one connection. Include newly prepared
-- statements and transaction control, skipping only the sampler itself.
type Executions = [(Text, Text, Int64)]

measure :: Session.Session a -> Session.Session (a, Executions)
measure action = do
  initial <- counters
  result <- action
  final <- counters
  let previous = Map.fromList [(name, count) | (name, _, count) <- initial]
  pure (result, [(name, query, delta) | (name, query, count) <- final, query /= sampler, let delta = count - Map.findWithDefault 0 name previous, delta /= 0])
  where
    sampler = "SELECT name, statement, generic_plans + custom_plans FROM pg_prepared_statements"
    counters = Session.statement () (Statement.preparable sampler E.noParams (D.rowList ((,,) <$> textColumn <*> textColumn <*> D.column (D.nonNullable D.int8))))
    textColumn = D.column (D.nonNullable D.text)

batchMarker :: Text
batchMarker = "/* keiro-workflow-batch-v1 */"

expectOneBatch :: Executions -> Expectation
expectOneBatch executions = case executions of
  [(_, query, 1)] -> query `shouldSatisfy` Text.isPrefixOf batchMarker
  _ -> expectationFailure ("unexpected executions " <> show executions)

expectPointCounts :: Int -> Int -> Executions -> Expectation
expectPointCounts keyCount labelCount executions = do
  let classify query
        | "BEGIN" `Text.isPrefixOf` query = "begin"
        | "COMMIT" `Text.isPrefixOf` query = "commit"
        | "FROM keiro.keiro_workflows" `Text.isInfixOf` query = "headers"
        | "FROM keiro.keiro_workflow_steps" `Text.isInfixOf` query = "steps"
        | otherwise = query
      counts = Map.fromListWith (+) [(classify q, n) | (_, q, n) <- executions]
  counts `shouldBe` Map.filter (> 0) (Map.fromList [("begin", 1), ("commit", 1), ("headers", fromIntegral (2 * keyCount)), ("steps", fromIntegral (keyCount * labelCount))])

workflowKey :: Text -> Text -> (WorkflowName, WorkflowId)
workflowKey name wid = either (error . show) id (mkWorkflowIdentity name wid)

use :: KirokuStore -> Session.Session a -> IO a
use store session = Pool.use store.pool session >>= right

-- Stable fixtures only. Point reads before and after the step transaction
-- reproduce the consumer's observation and its round-trip cost.
pointReads :: [(WorkflowName, WorkflowId)] -> [Text] -> Session.Session ([Maybe CurrentWorkflow], [Maybe Instance.WorkflowInstanceRow])
pointReads keys labels = do
  let headers = traverse (uncurry Instance.lookupInstanceSession) keys
  initial <- headers
  rows <- Transactions.transaction Transactions.RepeatableRead Transactions.Read $
    forM initial $
      traverse $ \row ->
        CurrentWorkflow row <$> traverse (Schema.lookupStepResultTx row.workflowId row.workflowName (fromIntegral row.generation)) labels
  (rows,) <$> headers

checkParity :: KirokuStore -> [(WorkflowName, WorkflowId)] -> [Text] -> IO [Maybe CurrentWorkflow]
checkParity store keys labels = do
  (expected, final) <- use store (pointReads keys labels)
  map (fmap (.header)) expected `shouldBe` final
  use store (lookupCurrentWorkflowsSession keys labels) `shouldReturn` Right expected
  pure expected

seed :: KirokuStore -> Int -> IO ()
seed store count = sql store ("INSERT INTO keiro.keiro_workflows(workflow_id,workflow_name,status,created_at,updated_at) SELECT 'w-'||lpad(n::text,3,'0'),'name-'||(n%3),'running','2026-10-01 00:00:00+00'::timestamptz+(n/2)*interval '1 minute','2026-10-01 00:00:00+00'::timestamptz FROM generate_series(1," <> Text.pack (show count) <> ") n")

sql :: KirokuStore -> Text -> IO ()
sql store text = expectStore store (runTransaction (Tx.sql (encodeUtf8 text)))

expectStore :: KirokuStore -> Eff '[Store, Error StoreError, IOE] a -> IO a
expectStore store action = runStoreIO store action >>= either (fail . show) pure

right :: (Show err) => Either err a -> IO a
right = either (fail . show) pure

inspect :: KirokuStore -> WorkflowListQuery -> IO WorkflowListPage
inspect store query = expectStore store (listWorkflowInstancesPage query) >>= right

drain :: KirokuStore -> WorkflowListQuery -> IO [WorkflowListPage]
drain store query = do
  page <- inspect store query
  rest <- maybe (pure []) (\token -> drain store query {cursor = Just token}) page.nextCursor
  pure (page : rest)

requireWorkflowName :: Text.Text -> Identity.WorkflowName
requireWorkflowName = either (error . show) (\checked -> checked) . Identity.mkWorkflowDefinitionName

requireWorkflowId :: Text.Text -> Identity.WorkflowId
requireWorkflowId = either (error . show) (\checked -> checked) . Identity.mkWorkflowId
