{-# LANGUAGE BlockArguments #-}
{-# LANGUAGE DataKinds #-}
{-# LANGUAGE OverloadedRecordDot #-}
{-# LANGUAGE OverloadedStrings #-}

-- | Two accepted workflow identities whose names and ids split one string at
-- different hyphens share the journal stream @wf:\<name\>-\<id\>@ (plan 365).
module WorkflowStreamCollisionSpec
  ( spec,
  )
where

import Control.Exception (try)
import Data.Int (Int64)
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Encoding (encodeUtf8)
import Data.Time (getCurrentTime)
import Effectful (Eff, IOE, (:>))
import Effectful.Error.Static (Error)
import Hasql.Decoders qualified as Decoders
import Hasql.Encoders qualified as Encoders
import Hasql.Statement (preparable)
import Keiro.Test.Postgres (Fixture, withFreshStore)
import Keiro.Workflow
import Keiro.Workflow.Child (awaitChild, spawnChild)
import Keiro.Workflow.Gc (WorkflowGcPolicy (..), WorkflowGcSummary (..), gcWorkflowsOnce)
import Keiro.Workflow.Resume
import Keiro.Workflow.Types qualified as Identity
import Kiroku.Store.Connection (KirokuStore)
import Kiroku.Store.Effect (Store, runStoreIO)
import Kiroku.Store.Error (StoreError (..))
import Kiroku.Store.Transaction (runTransaction)
import Test.Hspec
import "hasql-transaction" Hasql.Transaction qualified as Tx

spec :: Fixture -> Spec
spec fixture = describe "workflow stream collision" $ around (withFreshStore fixture) do
  it "refuses a second identity for an occupied stream and writes nothing" $ \store -> do
    first <- runStoreIO store (runWorkflow fulfillment (wid "x") (reserve 1))
    first `shouldBe` Right (Completed 1)
    before <- count store streamVersion
    second <- try (runStoreIO store (runWorkflow order (wid "fulfillment-x") (reserve 2)))
    second `shouldBe` Left (WorkflowStreamShared "order" "fulfillment-x" "wf:order-fulfillment-x")
    count store streamVersion `shouldReturn` before
    count store "SELECT count(*) FROM keiro.keiro_workflows WHERE workflow_name = 'order'" `shouldReturn` 0
    count store "SELECT count(*) FROM keiro.keiro_workflow_steps WHERE workflow_name = 'order'" `shouldReturn` 0

  it "admits only the first of three identities that name one stream" $ \store -> do
    let run name ident = try (runStoreIO store (runWorkflow (definition name) (wid ident) (reserve 1)))
    run "a" "b-c-x" `shouldReturn` Right (Right (Completed 1))
    run "a-b" "c-x" `shouldReturn` Left (WorkflowStreamShared "a-b" "c-x" "wf:a-b-c-x")
    run "a-b-c" "x" `shouldReturn` Left (WorkflowStreamShared "a-b-c" "x" "wf:a-b-c-x")
    count store "SELECT count(*) FROM keiro.keiro_workflows" `shouldReturn` 1

  it "fails a parent that spawns a colliding child within its crash budget" $ \store -> do
    _ <- expectStore store (runWorkflow fulfillment (wid "x") (reserve 1))
    sql store "INSERT INTO keiro.keiro_workflows (workflow_id, workflow_name, status) VALUES ('p-1', 'parent', 'running')"
    let registry = Map.singleton (definition "parent") (WorkflowDef (\_ -> spawnColliding))
        options = defaultWorkflowResumeOptions {logEvent = const (pure ())}
        loop :: Int -> [ResumeSummary] -> IO (Int, [ResumeSummary])
        loop passes summaries = do
          summary <- expectStore store (resumeWorkflowsOnce options registry)
          -- Each crash paces the row; clearing the pacing makes one pass one
          -- attempt, as if the backoff had elapsed.
          sql store "UPDATE keiro.keiro_workflows SET next_attempt_at = NULL WHERE workflow_id = 'p-1'"
          status <- count store "SELECT count(*) FROM keiro.keiro_workflows WHERE workflow_id = 'p-1' AND status = 'failed'"
          if status == 1 || passes >= 10
            then pure (passes + 1, summary : summaries)
            else loop (passes + 1) (summary : summaries)
    (passes, summaries) <- loop 0 []
    passes `shouldBe` maxAttempts options
    map transientErrors summaries `shouldBe` replicate passes 0
    count store "SELECT count(*) FROM keiro.keiro_workflows WHERE workflow_id = 'p-1' AND last_error LIKE '%wf:parent-p-1%'" `shouldReturn` 1
    count store "SELECT count(*) FROM keiro.keiro_workflows WHERE workflow_name = 'order'" `shouldReturn` 0

  it "recognizes only the exact stream-key constraint" $ \_ -> do
    let violation constraint = UnexpectedServerError "23505" ("duplicate key value violates unique constraint \"" <> constraint <> "\"")
        recognize = workflowStreamSharedFromStoreError order (wid "fulfillment-x")
    recognize (violation "keiro_workflows_stream_key") `shouldBe` Just (WorkflowStreamShared "order" "fulfillment-x" "wf:order-fulfillment-x")
    recognize (violation "keiro_workflows_stream_key_old") `shouldBe` Nothing
    recognize (violation "x_keiro_workflows_stream_key") `shouldBe` Nothing
    recognize (violation "keiro_workflows_pkey") `shouldBe` Nothing
    recognize (UnexpectedServerError "23503" "violates \"keiro_workflows_stream_key\"") `shouldBe` Nothing

  it "starts the second identity once the first is collected" $ \store -> do
    _ <- expectStore store (runWorkflow fulfillment (wid "x") (reserve 1))
    sql store "UPDATE keiro.keiro_workflows SET completed_at = now() - interval '3 days'"
    now <- getCurrentTime
    summary <- expectStore store (gcWorkflowsOnce now WorkflowGcPolicy {retention = 86400, batchSize = 10})
    summary.deleted `shouldBe` 1
    expectStore store (runWorkflow order (wid "fulfillment-x") (reserve 2)) `shouldReturn` Completed 2

  it "never shares a stream between identities whose names are built with mkWorkflowName" $ \_ -> do
    let alphabet = "a-"
        strings = [t | n <- [1 .. 4 :: Int], t <- map Text.pack (sequence (replicate n alphabet))]
        identities = [(n, i) | Right n <- map Identity.mkWorkflowName strings, Right i <- map Identity.mkWorkflowId strings]
        streams = Map.fromListWith (++) [(workflowStreamName n i, [(n, i)]) | (n, i) <- identities]
    length identities `shouldSatisfy` (> 0)
    Map.filter ((> 1) . length) streams `shouldBe` Map.empty

  it "keeps the shared stream while another identity still uses it" $ \store -> do
    pendingWith "BUG-25: plan 365 M3 keeps a shared stream until its last member is collected"
    _ <- expectStore store (runWorkflow fulfillment (wid "x") (reserve 1))
    _ <- expectStore store (runWorkflow order (wid "fulfillment-x") (reserve 2))
    sql
      store
      """
      UPDATE keiro.keiro_workflows
      SET completed_at = now() - CASE WHEN workflow_name = 'order-fulfillment' THEN interval '3 days' ELSE interval '2 days' END
      """
    now <- getCurrentTime
    summary <- expectStore store (gcWorkflowsOnce now WorkflowGcPolicy {retention = 86400, batchSize = 1})
    summary.deleted `shouldBe` 1
    count store "SELECT count(*) FROM keiro.keiro_workflows WHERE workflow_name = 'order' AND workflow_id = 'fulfillment-x'" `shouldReturn` 1
    count store "SELECT count(*) FROM kiroku.streams WHERE stream_name = 'wf:order-fulfillment-x' AND deleted_at IS NULL" `shouldReturn` 1

fulfillment :: WorkflowName
fulfillment = either (error . show) id (Identity.mkWorkflowDefinitionName "order-fulfillment")

order :: WorkflowName
order = either (error . show) id (Identity.mkWorkflowDefinitionName "order")

wid :: Text -> WorkflowId
wid = either (error . show) id . Identity.mkWorkflowId

reserve :: (Workflow :> es) => Int -> Eff es Int
reserve value = step (StepName "reserve") (pure value)

definition :: Text -> WorkflowName
definition = either (error . show) id . Identity.mkWorkflowDefinitionName

spawnColliding :: Eff '[Workflow, Store, Error StoreError, IOE] Int
spawnColliding = spawnChild order (wid "fulfillment-x") (reserve 2) >>= awaitChild

streamVersion :: Text
streamVersion = "SELECT stream_version FROM kiroku.streams WHERE stream_name = 'wf:order-fulfillment-x'"

sql :: KirokuStore -> Text -> IO ()
sql store text = expectStore store (runTransaction (Tx.sql (encodeUtf8 text)))

count :: KirokuStore -> Text -> IO Int64
count store text =
  expectStore store . runTransaction $
    Tx.statement () (preparable text Encoders.noParams (Decoders.singleRow (Decoders.column (Decoders.nonNullable Decoders.int8))))

expectStore :: KirokuStore -> Eff '[Store, Error StoreError, IOE] a -> IO a
expectStore store action = runStoreIO store action >>= either (fail . show) pure
