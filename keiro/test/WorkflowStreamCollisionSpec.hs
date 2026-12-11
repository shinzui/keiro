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

import Data.Int (Int64)
import Data.Text (Text)
import Data.Text.Encoding (encodeUtf8)
import Data.Time (getCurrentTime)
import Effectful (Eff, IOE)
import Effectful.Error.Static (Error)
import Hasql.Decoders qualified as Decoders
import Hasql.Encoders qualified as Encoders
import Hasql.Statement (preparable)
import Keiro.Test.Postgres (Fixture, withFreshStore)
import Keiro.Workflow
import Keiro.Workflow.Gc (WorkflowGcPolicy (..), WorkflowGcSummary (..), gcWorkflowsOnce)
import Keiro.Workflow.Types qualified as Identity
import Kiroku.Store.Connection (KirokuStore)
import Kiroku.Store.Effect (Store, runStoreIO)
import Kiroku.Store.Error (StoreError)
import Kiroku.Store.Transaction (runTransaction)
import Test.Hspec
import "hasql-transaction" Hasql.Transaction qualified as Tx

spec :: Fixture -> Spec
spec fixture = describe "workflow stream collision" $ around (withFreshStore fixture) do
  it "keeps each identity's own step results when two identities name one stream" $ \store -> do
    pendingWith "BUG-25: plan 365 M2 refuses the second identity"
    first <- runStoreIO store (runWorkflow fulfillment (wid "x") (reserve 1))
    first `shouldBe` Right (Completed 1)
    second <- runStoreIO store (runWorkflow order (wid "fulfillment-x") (reserve 2))
    second `shouldBe` Right (Completed 2)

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

reserve :: Int -> Eff '[Workflow, Store, Error StoreError, IOE] Int
reserve value = step (StepName "reserve") (pure value)

sql :: KirokuStore -> Text -> IO ()
sql store text = expectStore store (runTransaction (Tx.sql (encodeUtf8 text)))

count :: KirokuStore -> Text -> IO Int64
count store text =
  expectStore store . runTransaction $
    Tx.statement () (preparable text Encoders.noParams (Decoders.singleRow (Decoders.column (Decoders.nonNullable Decoders.int8))))

expectStore :: KirokuStore -> Eff '[Store, Error StoreError, IOE] a -> IO a
expectStore store action = runStoreIO store action >>= either (fail . show) pure
