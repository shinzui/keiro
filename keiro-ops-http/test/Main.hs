{-# LANGUAGE CPP #-}

module Main (main) where

import Control.Concurrent (threadDelay)
import Control.Concurrent.Async
import Control.Concurrent.Chan (newChan, readChan, writeChan)
import Control.Concurrent.MVar
import Control.Exception (IOException, SomeException, bracket, finally, try)
import Control.Monad (forM_, replicateM)
import Data.Aeson (Value (..), object, (.=))
import Data.Aeson qualified as Aeson
import Data.Aeson.KeyMap qualified as KeyMap
import Data.ByteString.Char8 qualified as Char8
import Data.ByteString.Lazy qualified as LazyByteString
import Data.Foldable (for_)
import Data.IORef
import Data.Map.Strict qualified as Map
import Data.Maybe (isJust)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Encoding qualified as Text
import Data.Time (addUTCTime, getCurrentTime)
import Data.UUID qualified as UUID
import Hasql.Connection qualified as Connection
import Hasql.Connection.Settings qualified as Settings
import Hasql.Decoders qualified as D
import Hasql.Encoders qualified as E
import Hasql.Pool qualified as Pool
import Hasql.Pool.Observation qualified as Observation
import Hasql.Session qualified as Session
import Hasql.Statement qualified as Statement
#ifdef KEIRO_OPS_HTTP_COMPOSE_EXAMPLE
import Jitsurei qualified as Demo
import Jitsurei.Inspection (jitsureiProcessManagerInspectors)
import Jitsurei.ReadModels (orderCatalogOperations)
import Keiro.Command qualified as Command
import Keiro.Inspection.Aggregate qualified as Aggregate
import Keiro.Ops.Aggregate qualified as OpsAggregate
import Kiroku.Store.Lifecycle (setStreamTruncateBefore)
#endif
import Keiro.Inspection.Consumers qualified as Consumers
import Keiro.Ops qualified as Ops
import Keiro.Ops.Env
import Keiro.Ops.Http
import Keiro.Ops.Http.Application
import Keiro.Ops.Http.Budget
import Keiro.Ops.Http.Config qualified
import Keiro.Ops.Http.Config qualified as Config
import Keiro.Ops.Http.Cors qualified as Cors
import Keiro.Ops.Http.Protocol qualified as Protocol
import Keiro.Ops.Http.Route
import Keiro.Ops.Http.Views qualified as Views
import Keiro.Ops.Render
import Keiro.Ops.ReplayAudit qualified as Audit
import Keiro.Ops.Workflow qualified as Workflow
import Keiro.Ops.WorkflowHeaderCache
import Keiro.PGMQ
import Keiro.Projection.Catalog qualified as Catalog
import Keiro.Projection.Catalog.Operations qualified as CatalogOperations
import Keiro.Snapshot.Schema qualified as Snapshot
import Keiro.Test.Postgres
import Keiro.Timer qualified as Timer
import Keiro.Workflow (WorkflowId, WorkflowJournalEvent (..), WorkflowName, appendJournalEntry, continueAsNew, runWorkflow)
import Keiro.Workflow.Inspection qualified as Inspection
import Keiro.Workflow.Resume (defaultWorkflowResumeOptions)
import Keiro.Workflow.Types qualified as Identity
import Kiroku.Store.Append (appendToStream)
import Kiroku.Store.Connection
import Kiroku.Store.Effect (runStoreIO)
import Kiroku.Store.Read (getStream)
import Kiroku.Store.Transaction (runTransaction)
import Kiroku.Store.Types
import Network.HTTP.Client qualified as Client
import Network.HTTP.Types
import Network.Socket qualified as Socket
import Network.Socket.ByteString qualified as Socket
import Network.Wai
import Network.Wai.Test hiding (request)
import Network.Wai.Test qualified
import Options.Applicative qualified as Options
import Options.Applicative.Common (mapParser)
import Options.Applicative.Types qualified as Types
import Pgmq.Migration qualified as Pgmq
import System.Exit (ExitCode (..))
import System.Process (readProcessWithExitCode)
import System.Timeout (timeout)
import Test.ComposeSpec qualified as ComposeSpec
import Test.FeedSpec qualified as FeedSpec
import Test.Hspec
import Test.TopologySpec qualified as TopologySpec
import Test.WebSocketSpec qualified as WebSocketSpec

exampleProjectionCatalog :: Maybe CatalogOperations.ProjectionCatalogOperations
exampleProcessManagers :: Maybe Ops.ProcessManagerInspectors
#ifdef KEIRO_OPS_HTTP_COMPOSE_EXAMPLE
exampleProjectionCatalog = Just orderCatalogOperations
exampleProcessManagers = Just jitsureiProcessManagerInspectors
#else
exampleProjectionCatalog = Nothing
exampleProcessManagers = Nothing
#endif

main :: IO ()
main = do
  pgmq <- either (fail . show) pure Pgmq.pgmqMigrations
  withMigratedSuiteWith [pgmq] $ \fixture -> hspec (spec fixture)

spec :: Fixture -> Spec
spec fixture = do
  ComposeSpec.spec fixture
  FeedSpec.spec fixture
  TopologySpec.spec fixture
  WebSocketSpec.spec fixture
  describe "live view parameters" $ do
    it "canonicalizes equivalent status sets and bounds subscription inputs" $ do
      Right one <- pure (Views.workflowsView 500 (object ["status_class" .= (["running", "sleeping", "running"] :: [Text])]))
      Right two <- pure (Views.workflowsView 500 (object ["status_class" .= (["sleeping", "running"] :: [Text])]))
      one.viewId `shouldBe` two.viewId
      either (const True) (const False) (Views.timersView 20 (object ["limit" .= (21 :: Int)])) `shouldBe` True
      case Views.timersView 20 (object ["unexpected_filter" .= True]) of
        Left message -> message `shouldSatisfy` Text.isInfixOf "unexpected_filter"
        Right _ -> expectationFailure "unknown filter was accepted"
    it "compares timer state independently of presentation countdowns" $ do
      let one = Views.Item "timer" (object ["timer_id" .= ("timer" :: Text)]) (object ["status" .= ("scheduled" :: Text), "due_in_seconds" .= (10 :: Int)])
          two = one {Views.body = object ["status" .= ("scheduled" :: Text), "due_in_seconds" .= (9 :: Int)]}
      Views.stableItemBody Protocol.Timers one `shouldBe` Views.stableItemBody Protocol.Timers two
      one.body `shouldNotBe` two.body

  describe "request translation" $ do
    it "preserves path and repeated option order, converting snake_case" $ do
      translateRequest Set.empty ["wf", "show", "approval", "wf-1"] [] `shouldBe` Right ["wf", "show", "approval", "wf-1"]
      translateRequest Set.empty ["wf", "list"] [("status", Just "running"), ("status", Just "failed"), ("min_age", Just "5m")]
        `shouldBe` Right ["wf", "list", "--status=running", "--status=failed", "--min-age=5m"]
    it "translates flags using only the selected command grammar" $ do
      let parser =
            Options.hsubparser
              ( Options.command "flag" (Options.info (Options.switch (Options.long "shared")) mempty)
                  <> Options.command "option" (Options.info ((== ("yes" :: String)) <$> Options.strOption (Options.long "shared")) mempty)
              )
          flags = flagNames parser
      flags ["flag"] `shouldBe` Set.singleton "shared"
      flags ["option"] `shouldBe` Set.empty
      translateRequest (flags ["flag"]) ["flag"] [("shared", Just "true")] `shouldBe` Right ["flag", "--shared"]
      translateRequest (flags ["flag"]) ["flag"] [("shared", Just "false")] `shouldBe` Right ["flag"]
      translateRequest (flags ["option"]) ["option"] [("shared", Just "yes")] `shouldBe` Right ["option", "--shared=yes"]
      translateRequest (flags ["flag"]) ["flag"] [("shared", Just "yes")] `shouldBe` Left (InvalidFlagValue "shared" "yes")
    it "rejects global options, malformed keys, empty and option-like segments" $ do
      forM_ ["json", "force", "database_url", "allow_schema_drift", "help"] $ \key ->
        translateRequest Set.empty ["wf"] [(key, Nothing)] `shouldBe` Left (ReservedQueryKey key)
      forM_ ["Bad", "with-hyphen", "", "x y"] $ \key ->
        translateRequest Set.empty ["wf"] [(key, Nothing)] `shouldBe` Left (InvalidQueryKey key)
      translateRequest Set.empty [""] [] `shouldBe` Left EmptyPathSegment
      translateRequest Set.empty ["--force"] [] `shouldBe` Left (OptionLikePathSegment "--force")
    it "uses the real parser including the legacy two-value after option" $ do
      let parsed path query = either (const False) parses (translateRequest (flagNames (Ops.commandParser Ops.emptyAppHooks) path) path query)
          parses args = case parseArguments Ops.emptyAppHooks args of Parsed _ -> True; Rejected _ -> False
      parsed ["wf", "list", "instance-1"] [("after", Just "approval")] `shouldBe` True
      parsed ["wf", "list"] [("limit", Just "abc")] `shouldBe` False
      case parseArguments Ops.emptyAppHooks ["wf", "list"] of
        Parsed command -> Ops.isMutation command `shouldBe` False
        _ -> expectationFailure "read did not parse"
      case parseArguments Ops.emptyAppHooks ["outbox", "maintenance-pass"] of
        Parsed command -> Ops.isMutation command `shouldBe` True
        _ -> expectationFailure "mutation did not parse"
  describe "budget" $ do
    it "rejects excess work immediately and releases a cancelled permit after cleanup" $ do
      budget <- newInspectionBudget defaultInspectionLimits
      entered <- newChanCounter
      gate <- newEmptyMVar
      let blocked = withInspectionBudget budget 10 (signalCounter entered >> takeMVar gate)
      bracket (replicateM 4 (async blocked)) (mapM_ cancel) $ \jobs -> do
        awaitCounter entered 4
        withInspectionBudget budget 1 (pure ()) `shouldReturn` Left InspectionBusy
        case jobs of first : _ -> cancel first; [] -> expectationFailure "missing jobs"
        withInspectionBudget budget 1 (pure ()) `shouldReturn` Right ()
    it "joins timed-out work and keeps the permit reusable" $ do
      budget <- newInspectionBudget defaultInspectionLimits
      cleaned <- newEmptyMVar
      withInspectionBudget budget 1 (threadDelay 3000000 `finally` putMVar cleaned ()) `shouldReturn` Left InspectionTimedOut
      tryTakeMVar cleaned `shouldReturn` Just ()
      withInspectionBudget budget 1 (pure ()) `shouldReturn` Right ()
    it "bounds encoding and rejects invalid host limits" $ do
      encodeBounded 10 (String (Text.replicate 10000 "x")) `shouldReturn` Nothing
      encodeBounded 4 (String "hi") `shouldReturn` Just "\"hi\""
      encodeBoundedEncoding 4 (Aeson.toEncoding ("hi" :: Text)) `shouldReturn` Just "\"hi\""
      encodeBoundedEncoding 10 (Aeson.toEncoding (replicate 100000 ("x" :: Text))) `shouldReturn` Nothing
      newInspectionBudget defaultInspectionLimits {maxConcurrentReads = 0} `shouldThrow` anyIOException
      forM_ [0, -1, maxBound] $ \seconds ->
        newInspectionBudget defaultInspectionLimits {deliveryDeadlineSeconds = seconds} `shouldThrow` anyIOException
  around (withFreshStore fixture) $ do
    describe "raw snapshot routes" $ do
      it "returns null for absent rows, preserves arbitrary incompatible JSON and reads without mutations" $ \store -> do
        app <- opsApplication defaultOpsHttpConfig Ops.emptyAppHooks store
        Right appended <- runStoreIO store (appendToStream (StreamName "snapshot-http") AnyVersion [EventData Nothing (EventType "test") Null Nothing Nothing Nothing])
        forM_ ["missing", "snapshot-http"] $ \name -> do
          absent <- call app methodGet ("/snapshot/show?stream=" <> name) ""
          simpleStatus absent `shouldBe` status200
          body absent `shouldBe` Null
        let payload = object ["custom" .= [object ["balance" .= (25 :: Int), "active" .= False]], "legacy" .= True]
        Right () <- runStoreIO store (Snapshot.writeSnapshotRow (Snapshot.SnapshotWrite appended.streamId appended.streamVersion payload 999 "old-registers" "old-fold"))
        Right before <- runStoreIO store (Snapshot.lookupSnapshotRow appended.streamId)
        Right streamBefore <- runStoreIO store (getStream (StreamName "snapshot-http"))
        shown <- call app methodGet "/snapshot/show?stream=snapshot-http" ""
        simpleStatus shown `shouldBe` status200
        field "state" (body shown) `shouldBe` Just payload
        field "state_codec_version" (body shown) `shouldBe` Just (Aeson.toJSON (999 :: Int))
        field "regfile_shape_hash" (body shown) `shouldBe` Just (String "old-registers")
        field "state_shape_hash" (body shown) `shouldBe` Just (String "old-fold")
        field "compatibility" (body shown) `shouldBe` Nothing
        refused <- call app methodPost "/snapshot/show?stream=snapshot-http" ""
        assertError refused status405 "method_not_allowed"
        runStoreIO store (Snapshot.lookupSnapshotRow appended.streamId) `shouldReturn` Right before
        runStoreIO store (getStream (StreamName "snapshot-http")) `shouldReturn` Right streamBefore

      it "bounds stored payloads and releases the only admission slot after oversized encoding" $ \store -> do
        Right appended <- runStoreIO store (appendToStream (StreamName "snapshot-large") AnyVersion [EventData Nothing (EventType "test") Null Nothing Nothing Nothing])
        Right () <- runStoreIO store (Snapshot.writeSnapshotRow (Snapshot.SnapshotWrite appended.streamId appended.streamVersion (String (Text.replicate 4096 "x")) 1 "regs" "fold"))
        Right before <- runStoreIO store (Snapshot.lookupSnapshotRow appended.streamId)
        Right streamBefore <- runStoreIO store (getStream (StreamName "snapshot-large"))
        let config = defaultOpsHttpConfig {inspectionLimits = defaultInspectionLimits {maxResponseBytes = 1024, maxConcurrentReads = 1}}
        app <- opsApplication config Ops.emptyAppHooks store
        oversized <- call app methodGet "/snapshot/show?stream=snapshot-large" ""
        assertError oversized status413 "inspection_result_too_large"
        health <- call app methodGet "/ready" ""
        simpleStatus health `shouldBe` status200
        small <- call app methodGet "/snapshot/show?stream=missing" ""
        simpleStatus small `shouldBe` status200
        body small `shouldBe` Null
        runStoreIO store (Snapshot.lookupSnapshotRow appended.streamId) `shouldReturn` Right before
        runStoreIO store (getStream (StreamName "snapshot-large")) `shouldReturn` Right streamBefore

    describe "category consumers HTTP" $ do
      for_ exampleProjectionCatalog $ \orderCatalogOperations -> it "serves the real catalog before checkpoints and agrees with the CLI" $ \store -> do
        let mounted = Ops.emptyAppHooks {Ops.projectionCatalog = Just orderCatalogOperations}
        app <- opsApplication defaultOpsHttpConfig mounted store
        forM_ ["order", "creditLimit", "ir59-unused-category"] $ \category -> do
          response <- call app methodGet ("/projection/consumers?category=" <> category) ""
          simpleStatus response `shouldBe` status200
          case parseArguments mounted ["projection", "consumers", "--category", category] of
            Parsed command -> do
              Succeeded result <- Ops.runCommand mounted (OpsEnv store Json False [] False) command
              body response `shouldBe` result.jsonValue
            _ -> expectationFailure "CLI consumers did not parse"
          field "coverage" (body response) `shouldBe` Just (object ["projection_catalog" .= True, "durable_subscribers" .= False])
        matching <- call app methodGet "/projection/consumers?category=order" ""
        let source = object ["kind" .= ("category" :: Text), "category" .= ("order" :: Text)]
            binding projection handler subscription =
              object
                [ "projection_id" .= (projection :: Text),
                  "handler_name" .= (handler :: Text),
                  "delivery" .= (if isJust subscription then "subscription" else "inline" :: Text),
                  "subscription_id" .= subscription,
                  "subscription_name" .= (subscription :: Maybe Text),
                  "source" .= source
                ]
            expectedGroup =
              object
                [ "kind" .= ("projection_group" :: Text),
                  "name" .= ("jitsurei-order-reporting" :: Text),
                  "group_id" .= ("jitsurei-order-reporting" :: Text),
                  "bindings" .= [binding "jitsurei-order-audit" "jitsurei-order-audit-async" (Just "jitsurei-order-audit-subscription"), binding "jitsurei-order-summary" "jitsurei-order-summary-inline" Nothing]
                ]
        field "items" (body matching) `shouldBe` Just (Aeson.toJSON [expectedGroup])
        empty <- call app methodGet "/projection/consumers?category=creditLimit" ""
        field "items" (body empty) `shouldBe` Just (Aeson.toJSON ([] :: [Value]))
        post <- call app methodPost "/projection/consumers?category=order" ""
        assertError post status405 "method_not_allowed"
      it "validates categories, limits and cursors and distinguishes absent and empty hooks" $ \store -> do
        absent <- opsApplication defaultOpsHttpConfig Ops.emptyAppHooks store
        refused <- call absent methodGet "/projection/consumers?category=order" ""
        assertError refused status400 "invalid_request"
        Right registry <- pure (Consumers.durableConsumerRegistry [])
        app <- opsApplication defaultOpsHttpConfig Ops.emptyAppHooks {Ops.durableConsumers = Just registry} store
        empty <- call app methodGet "/projection/consumers?category=order" ""
        simpleStatus empty `shouldBe` status200
        field "items" (body empty) `shouldBe` Just (Aeson.toJSON ([] :: [Value]))
        forM_ [("category=", "invalid_category"), ("category=%20order", "invalid_category"), ("category=order&limit=501", "invalid_page_size"), ("category=order&after=bad", "invalid_cursor")] $ \(query, code) -> do
          invalid <- call app methodGet ("/projection/consumers?" <> query) ""
          assertError invalid status400 code
        oversizedCursor <- call app methodGet ("/projection/consumers?category=order&after=" <> Text.replicate 4097 "a") ""
        simpleStatus oversizedCursor `shouldBe` status400
        zero <- call app methodGet "/projection/consumers?category=order&limit=0" ""
        simpleStatus zero `shouldBe` status400
      it "pages durable bindings through HTTP and rejects cross-category or stale continuations" $ \store -> do
        let description name = Consumers.DurableConsumerDescription Consumers.DurableSubscriber name ("sub-" <> name) Consumers.AllCategories
        Right registry <- pure (Consumers.durableConsumerRegistry (map description ["a", "b", "c"]))
        let mounted = Ops.emptyAppHooks {Ops.durableConsumers = Just registry}
        app <- opsApplication defaultOpsHttpConfig mounted store
        first <- call app methodGet "/projection/consumers?category=order&limit=1" ""
        simpleStatus first `shouldBe` status200
        Just (String cursor) <- pure (field "next_cursor" (body first))
        second <- call app methodGet ("/projection/consumers?category=order&limit=1&after=" <> cursor) ""
        simpleStatus second `shouldBe` status200
        body second `shouldNotBe` body first
        wrong <- call app methodGet ("/projection/consumers?category=invoice&after=" <> cursor) ""
        assertError wrong status400 "invalid_cursor"
        Right changed <- pure (Consumers.durableConsumerRegistry [description "changed"])
        changedApp <- opsApplication defaultOpsHttpConfig mounted {Ops.durableConsumers = Just changed} store
        stale <- call changedApp methodGet ("/projection/consumers?category=order&after=" <> cursor) ""
        assertError stale status400 "invalid_cursor"
      for_ exampleProjectionCatalog $ \orderCatalogOperations -> it "orders combined sources and paginates across the source boundary" $ \store -> do
        Right registry <-
          pure
            ( Consumers.durableConsumerRegistry
                [ Consumers.DurableConsumerDescription Consumers.ProcessManagerConsumer "fulfillment" "orders" (Consumers.ExactCategory "order"),
                  Consumers.DurableConsumerDescription Consumers.DurableSubscriber "audit" "auditor" Consumers.AllCategories
                ]
            )
        let mounted = Ops.emptyAppHooks {Ops.durableConsumers = Just registry, Ops.projectionCatalog = Just orderCatalogOperations}
        app <- opsApplication defaultOpsHttpConfig mounted store
        first <- call app methodGet "/projection/consumers?category=order&limit=2" ""
        simpleStatus first `shouldBe` status200
        Just (Array items) <- pure (field "items" (body first))
        map (field "kind") (foldr (:) [] items) `shouldBe` [Just (String "durable_subscriber"), Just (String "process_manager")]
        Just (String cursor) <- pure (field "next_cursor" (body first))
        last <- call app methodGet ("/projection/consumers?category=order&limit=2&after=" <> cursor) ""
        Just (Array rest) <- pure (field "items" (body last))
        map (field "kind") (foldr (:) [] rest) `shouldBe` [Just (String "projection_group")]
        field "next_cursor" (body last) `shouldBe` Nothing
      it "bounds an oversized single item without truncating bindings and keeps schema refusal" $ \store -> do
        let description = Consumers.DurableConsumerDescription Consumers.DurableSubscriber "large" (Text.replicate 1100000 "s") (Consumers.ExactCategory "order")
        Right registry <- pure (Consumers.durableConsumerRegistry [description])
        app <- opsApplication defaultOpsHttpConfig Ops.emptyAppHooks {Ops.durableConsumers = Just registry} store
        oversized <- call app methodGet "/projection/consumers?category=order&limit=1" ""
        assertError oversized status413 "inspection_result_too_large"
        Right () <- Pool.use store.pool (Session.script "ALTER TABLE keiro.keiro_timers ADD COLUMN consumers_drift text")
        drift <- call app methodGet "/projection/consumers?category=order" ""
        assertError drift status409 "schema_drift"
    describe "mounted process-manager discovery" $ do
      for_ exampleProcessManagers $ \jitsureiProcessManagerInspectors -> it "serves Jitsurei metadata without journal instances and agrees with the parsed CLI" $ \store -> do
        let mounted = Ops.emptyAppHooks {Ops.processManagers = Just jitsureiProcessManagerInspectors}
            expected = object ["items" .= [object ["name" .= ("jitsurei-fulfillment" :: Text), "category" .= ("fulfillment" :: Text), "snapshots_configured" .= False, "snapshot_policy" .= ("never" :: Text), "timers_configured" .= Null]]]
        app <- opsApplication defaultOpsHttpConfig mounted store
        response <- call app methodGet "/pm/types" ""
        simpleStatus response `shouldBe` status200
        body response `shouldBe` expected
        case parseArguments mounted ["pm", "types"] of
          Parsed command -> do
            Succeeded result <- Ops.runCommand mounted (OpsEnv store Json False [] False) command
            result.jsonValue `shouldBe` body response
          _ -> expectationFailure "CLI pm types did not parse"
        refused <- call app methodPost "/pm/types" ""
        assertError refused status405 "method_not_allowed"
        named <- call app methodGet "/pm/types?name=jitsurei-fulfillment" ""
        assertError named status400 "invalid_request"
      it "distinguishes absent and empty process manager hooks" $ \store -> do
        absent <- opsApplication defaultOpsHttpConfig Ops.emptyAppHooks store
        forM_ ["/pm/types", "/pm/list?name=missing"] $ \path -> do
          response <- call absent methodGet path ""
          assertError response status400 "invalid_request"
        empty <- opsApplication defaultOpsHttpConfig Ops.emptyAppHooks {Ops.processManagers = Just Map.empty} store
        response <- call empty methodGet "/pm/types" ""
        simpleStatus response `shouldBe` status200
        body response `shouldBe` object ["items" .= ([] :: [Value])]
      for_ exampleProcessManagers $ \jitsureiProcessManagerInspectors -> it "bounds large mounted process manager catalogs" $ \store -> do
        let descriptor = snd (Map.findMin jitsureiProcessManagerInspectors)
            catalog = Map.fromList [("alias-" <> Text.pack (show n), descriptor) | n <- [1 .. 1000 :: Int]]
            mounted = Ops.emptyAppHooks {Ops.processManagers = Just catalog}
            config = defaultOpsHttpConfig {inspectionLimits = defaultInspectionLimits {maxResponseBytes = 1024}}
        bounded <- opsApplication config mounted store
        oversized <- call bounded methodGet "/pm/types" ""
        assertError oversized status413 "inspection_result_too_large"
      for_ exampleProcessManagers $ \jitsureiProcessManagerInspectors -> it "keeps fresh schema refusal for metadata reads" $ \store -> do
        app <- opsApplication defaultOpsHttpConfig Ops.emptyAppHooks {Ops.processManagers = Just jitsureiProcessManagerInspectors} store
        Right () <- Pool.use store.pool (Session.script "ALTER TABLE keiro.keiro_timers ADD COLUMN pm_types_drift text")
        response <- call app methodGet "/pm/types" ""
        assertError response status409 "schema_drift"
    describe "workflow counts routes" $ do
      it "agrees with the owner read, translates exact names, and returns zeroes" $ \store -> do
        seedInspection store
        Right () <- Pool.use store.pool (Session.script "INSERT INTO keiro.keiro_workflows(workflow_id,workflow_name,status) VALUES ('special','支払_%''\\ λ','failed')")
        app <- opsApplication defaultOpsHttpConfig hooks store
        forM_ [Nothing, Just "approval", Just "missing", Just "支払_%'\\ λ"] $ \name -> do
          expected <- runStoreIO store (Inspection.countWorkflowInstancesByStatus (Inspection.WorkflowCountsQuery name)) >>= either (fail . show) pure
          let query = maybe "" (\n -> "?workflow_name=" <> Text.decodeUtf8 (urlEncode True (Text.encodeUtf8 n))) name
          response <- call app methodGet ("/wf/inspect/counts" <> query) ""
          simpleStatus response `shouldBe` status200
          field "counts" (body response) `shouldBe` Just (Aeson.toJSON expected.counts)
          field "observed_at" (body response) `shouldSatisfy` maybe False (\case String _ -> True; _ -> False)
        rejected <- call app methodGet "/wf/inspect/counts?limit=1" ""
        assertError rejected status400 "invalid_request"
        Right () <- Pool.use store.pool (Session.script "ALTER TABLE keiro.keiro_timers ADD COLUMN counts_drift text")
        drift <- call app methodGet "/wf/inspect/counts" ""
        assertError drift status409 "schema_drift"
      it "shares admission and returns its permit after a deadline" $ \store -> do
        entered <- newEmptyMVar
        let config = defaultOpsHttpConfig {inspectionLimits = defaultInspectionLimits {maxConcurrentReads = 1, readDeadlineSeconds = 1}}
            operations = OpsHttpOperations (putMVar entered () >> threadDelay 3000000 >> pure (Right [])) (\_ _ -> pure (Succeeded emptyResult))
        budget <- newInspectionBudget config.inspectionLimits
        app <- opsApplicationWithOperations config budget Ops.emptyAppHooks store operations
        withAsync (call app methodGet "/wf/inspect/counts" "") $ \job -> do
          takeMVar entered
          refused <- call app methodGet "/wf/inspect/counts" ""
          assertError refused status503 "inspection_busy"
          expired <- wait job
          assertError expired status504 "inspection_timeout"
        healthy <- opsApplicationWithBudget config budget Ops.emptyAppHooks store
        recovered <- call healthy methodGet "/wf/inspect/counts" ""
        simpleStatus recovered `shouldBe` status200
    describe "workflow page routes" $ do
      it "rejects an unrepresentable outgoing cursor instead of returning an unusable token" $ \store -> do
        result <- Pool.use store.pool (Session.script "INSERT INTO keiro.keiro_workflows(workflow_id,workflow_name,status) VALUES ('a',repeat('界',2000),'running'),('b',repeat('界',2000),'running')")
        either (fail . show) pure result
        app <- opsApplication defaultOpsHttpConfig hooks store
        response <- call app methodGet "/wf/inspect/list?limit=1" ""
        assertError response status413 "inspection_result_too_large"
      it "returns wide workflow keys within the continuation and response caps" $ \store -> do
        result <- Pool.use store.pool (Session.script "INSERT INTO keiro.keiro_workflows(workflow_id,workflow_name,status) SELECT 'wide-'||n,repeat('x',2700),'running' FROM generate_series(1,65) n")
        either (fail . show) pure result
        app <- opsApplication defaultOpsHttpConfig hooks store
        response <- call app methodGet "/wf/inspect/list?limit=1" ""
        simpleStatus response `shouldBe` status200
        field "next_cursor" (body response) `shouldSatisfy` isJust
      it "pages supported reads through the same parser and maps typed failures" $ \store -> do
        seedInspection store
        now <- getCurrentTime
        forM_ ["wf-2", "wf-3"] $ \wid ->
          runStoreIO store (appendJournalEntry (requireWorkflowName "approval") (requireWorkflowId wid) (StepRecorded "received" Null now)) >>= either (fail . show) pure
        app <- opsApplication defaultOpsHttpConfig hooks store
        let pages cursor = do
              response <- call app methodGet ("/wf/inspect/list?limit=1" <> maybe "" ("&after=" <>) cursor) ""
              simpleStatus response `shouldBe` status200
              field "observed_at" (body response) `shouldSatisfy` maybe False (\case String _ -> True; _ -> False)
              let items = case field "items" (body response) of Just (Array rows) -> foldr (:) [] rows; _ -> []
              length items `shouldBe` 1
              rest <- case field "next_cursor" (body response) of Just (String token) -> pages (Just token); _ -> pure []
              pure (items <> rest)
        rows <- pages Nothing
        map (field "workflow_id") rows `shouldBe` map (Just . String) ["wf-1", "wf-2", "wf-3"]
        header <- call app methodGet "/wf/inspect/header/approval/wf-1" ""
        legacy <- call app methodGet "/wf/show/approval/wf-1" ""
        field "instance" (body legacy) `shouldBe` Just (body header)
        forM_ ["header", "journal", "steps", "children", "awakeables"] $ \command -> do
          response <- call app methodGet ("/wf/inspect/" <> command <> "/approval/wf-1") ""
          simpleStatus response `shouldBe` status200
        malformed <- call app methodGet "/wf/inspect/list?after=not-a-cursor" ""
        assertError malformed status400 "invalid_cursor"
        oversized <- call app methodGet "/wf/inspect/list?limit=501" ""
        assertError oversized status400 "invalid_page_size"
        runStoreIO store (appendJournalEntry (requireWorkflowName "approval") (requireWorkflowId "wf-1") (StepRecorded "second" Null now)) >>= either (fail . show) pure
        first <- call app methodGet "/wf/inspect/steps/approval/wf-1?limit=1" ""
        token <- case field "next_cursor" (body first) of Just (String value) -> pure value; _ -> fail "missing step cursor"
        _ <- runStoreIO store (runWorkflow (requireWorkflowName "approval") (requireWorkflowId "wf-1") (continueAsNew () >> pure ())) >>= either (fail . show) pure
        rotated <- call app methodGet ("/wf/inspect/steps/approval/wf-1?after=" <> token) ""
        assertError rotated status409 "cursor_generation_mismatch"
        freshHeader <- call app methodGet "/wf/inspect/header/approval/wf-1" ""
        field "generation" (body freshHeader) `shouldBe` Just (Number 1)
    describe "fresh header presentation reuse" $ do
      it "preserves canonical bytes and observes edits, deletion and recreation" $ \store -> do
        seedInspection store
        app <- opsApplication defaultOpsHttpConfig hooks store
        let readHeader = call app methodGet "/wf/inspect/header/approval/wf-1" ""
            sql statement = Pool.use store.pool (Session.script statement) >>= either (fail . show) pure
        first <- readHeader
        second <- readHeader
        shouldBe (simpleBody second) (simpleBody first)
        sql "UPDATE keiro.keiro_workflows SET attempts=7,last_error='changed',leased_by='new-owner' WHERE workflow_name='approval' AND workflow_id='wf-1'"
        changed <- readHeader
        shouldBe (field "attempts" (body changed)) (Just (Number 7))
        shouldBe (field "last_error" (body changed)) (Just (String "changed"))
        shouldBe (field "leased_by" (body changed)) (Just (String "new-owner"))
        legacy <- call app methodGet "/wf/show/approval/wf-1" ""
        shouldBe (field "instance" (body legacy)) (Just (body changed))
        sql "DELETE FROM keiro.keiro_workflows WHERE workflow_name='approval' AND workflow_id='wf-1'"
        missing <- readHeader
        assertError missing status422 "command_failed"
        sql "INSERT INTO keiro.keiro_workflows(workflow_name,workflow_id,status) VALUES ('approval','wf-1','failed')"
        recreated <- readHeader
        shouldBe (field "status" (body recreated)) (Just (String "failed"))
      it "enforces byte and entry limits through churn, oversized changes and misses" $ \store -> do
        let sql statement = Pool.use store.pool (Session.script statement) >>= either (fail . show) pure
            encode value = fmap LazyByteString.toStrict <$> encodeBounded (1024 * 1024) value
        sql "INSERT INTO keiro.keiro_workflows(workflow_name,workflow_id,status) SELECT 'cache','id-'||n,'running' FROM generate_series(1,96) n"
        cache <- newWorkflowHeaderCache (1024 * 1024) encode
        let readHeader wid = Ops.runCommandWithHeaderCache cache hooks (OpsEnv store Json False [] False) (Ops.Workflow (Workflow.Inspect (Workflow.InspectHeader (Workflow.WorkflowRef "cache" wid))))
            bounded = do
              (count, bytes) <- workflowHeaderCacheUsage cache
              shouldSatisfy count (<= 32)
              shouldSatisfy bytes (<= 1024 * 1024)
        forM_ [1 .. (96 :: Int)] $ \n -> do
          (outcome, encoded) <- readHeader ("id-" <> Text.pack (show n))
          shouldSatisfy outcome (\case Succeeded _ -> True; _ -> False)
          shouldSatisfy encoded isJust
          bounded
        shouldReturn (fmap fst (workflowHeaderCacheUsage cache)) 32
        sql "UPDATE keiro.keiro_workflows SET last_error=repeat('x',20000)"
        forM_ [1 .. (96 :: Int)] $ \n -> readHeader ("id-" <> Text.pack (show n)) >> bounded
        (largeCount, _) <- workflowHeaderCacheUsage cache
        shouldSatisfy largeCount (< 32)
        sql "DELETE FROM keiro.keiro_workflows"
        forM_ [1 .. (96 :: Int)] $ \n -> readHeader ("id-" <> Text.pack (show n)) >> bounded
        shouldReturn (workflowHeaderCacheUsage cache) (0, 0)
      it "fails oversized changes explicitly and reapplies schema policy to warm headers" $ \store -> do
        seedInspection store
        let sql statement = Pool.use store.pool (Session.script statement) >>= either (fail . show) pure
            config = defaultOpsHttpConfig {inspectionLimits = defaultInspectionLimits {maxResponseBytes = 1024}}
        app <- opsApplication config hooks store
        let readHeader = call app methodGet "/wf/inspect/header/approval/wf-1" ""
        warm <- readHeader
        shouldBe (simpleStatus warm) status200
        sql "UPDATE keiro.keiro_workflows SET last_error=repeat('x',100000) WHERE workflow_id='wf-1'"
        tooLarge <- readHeader
        assertError tooLarge status413 "inspection_result_too_large"
        sql "UPDATE keiro.keiro_workflows SET last_error=NULL WHERE workflow_id='wf-1'"
        restored <- readHeader
        shouldBe (body restored) (body warm)
        sql "ALTER TABLE keiro.keiro_timers ADD COLUMN header_test_drift text"
        refused <- readHeader
        assertError refused status409 "schema_drift"
        allowed <- opsApplication config {Keiro.Ops.Http.Config.schemaDrift = AllowDrift} hooks store
        first <- call allowed methodGet "/wf/inspect/header/approval/wf-1" ""
        second <- call allowed methodGet "/wf/inspect/header/approval/wf-1" ""
        shouldBe (simpleBody second) (simpleBody first)
        shouldBe (lookup "Keiro-Ops-Schema-Drift" (simpleHeaders second)) (Just "1")
    describe "HTTP boundary" $ do
      it "shares the supported read/write classification across every mounted domain" $ \store -> do
        seedInspection store
        app <- opsApplication defaultOpsHttpConfig hooks store
        let domainWords = Set.fromList (concat (mapParser (\_ option -> case Types.optMain option of Types.CmdReader _ commands -> map (Text.pack . fst) commands; _ -> []) (Ops.commandParser hooks)))
        domainWords `shouldBe` Set.fromList ("pgmq" : "replay-audit" : "preflight" : map (Text.takeWhile (/= '/') . Text.drop 1 . fst) commandPairs)
        -- The stored-data preflight is read-only; a clean database answers 200
        -- without the exit-code header.
        preflight <- call app methodGet "/preflight/stored-data" ""
        simpleStatus preflight `shouldBe` status200
        lookup "Keiro-Ops-Exit-Code" (simpleHeaders preflight) `shouldBe` Nothing
        forM_ commandPairs $ \(readPath, mutationPath) -> do
          response <- call app methodGet readPath ""
          (readPath, simpleStatus response, body response) `shouldSatisfy` (\(_, status, _) -> status == status200)
          readPost <- call app methodPost readPath ""
          simpleStatus readPost `shouldBe` status405
          lookup hAllow (simpleHeaders readPost) `shouldBe` Just methodGet
          mutationGet <- call app methodGet mutationPath ""
          simpleStatus mutationGet `shouldBe` status405
          lookup hAllow (simpleHeaders mutationGet) `shouldBe` Just methodPost
          disabled <- call app methodPost mutationPath "{\"confirm\":\"execute\"}"
          assertError disabled status403 "mutations_disabled"
      it "renders a real preview and applies the confirmed operation only" $ \store -> do
        seedInspection store
        app <- opsApplication defaultOpsHttpConfig {mutations = MutationsEnabled} hooks store
        preview <- call app methodPost "/stream/soft-delete/order-1" ""
        simpleStatus preview `shouldBe` status200
        field "outcome" (body preview) `shouldBe` Just (String "preview")
        beforeStream <- runStoreIO store (getStream (StreamName "order-1")) >>= either (fail . show) pure
        fmap (isJust . (.deletedAt)) beforeStream `shouldBe` Just False
        direct <- case parseArguments hooks ["stream", "soft-delete", "order-1"] of
          Parsed command -> Ops.runCommand hooks (OpsEnv store Json False [] False) command
          Rejected err -> fail (Text.unpack err)
        case direct of
          PreviewRequired result invocation -> do
            field "result" (body preview) `shouldBe` Just result.jsonValue
            field "cli_reinvocation" (body preview) `shouldBe` Just (String invocation)
          _ -> expectationFailure "expected supported preview"
        confirmed <- call app methodPost "/stream/soft-delete/order-1" "{\"confirm\":\"execute\"}"
        simpleStatus confirmed `shouldBe` status200
        field "outcome" (body confirmed) `shouldBe` Just (String "executed")
        afterStream <- runStoreIO store (getStream (StreamName "order-1")) >>= either (fail . show) pure
        fmap (isJust . (.deletedAt)) afterStream `shouldBe` Just True
        forM_ ["{\"confirm\":true}", "{\"confirm\":\"yes\"}", "{\"confirm\":\"execute\",\"extra\":1}", "[]"] $ \bad -> do
          response <- call app methodPost "/stream/soft-delete/order-1" bad
          assertError response status400 "invalid_confirmation"
      it "requires preview and confirmation for DLQ reads that reserve messages" $ \store -> do
        seedInspection store
        readOnly <- opsApplication defaultOpsHttpConfig hooks store
        denied <- call readOnly methodPost "/pgmq/dlq/read?queue=http_test" ""
        assertError denied status403 "mutations_disabled"
        getResponse <- call readOnly methodGet "/pgmq/dlq/read?queue=http_test" ""
        assertError getResponse status405 "method_not_allowed"
        app <- opsApplication defaultOpsHttpConfig {mutations = MutationsEnabled} hooks store
        preview <- call app methodPost "/pgmq/dlq/read?queue=http_test" ""
        field "outcome" (body preview) `shouldBe` Just (String "preview")
        response <- call app methodPost "/pgmq/dlq/read?queue=http_test" "{\"confirm\":\"execute\"}"
        field "outcome" (body response) `shouldBe` Just (String "executed")
        field "result" (body response) `shouldSatisfy` maybe False (\case Array items -> not (null items); _ -> False)
        next <- call app methodPost "/pgmq/dlq/read?queue=http_test" "{\"confirm\":\"execute\"}"
        field "result" (body next) `shouldBe` Just (Array mempty)
      it "rejects invalid requests and has structured errors" $ \store -> do
        app <- opsApplication defaultOpsHttpConfig Ops.emptyAppHooks store
        forM_ ["/wf/list?limit=abc", "/wf", "/nope", "/wf/list?force=true", "/wf/list?%FF=x", "/wf/list?name=%FF", "/wf/--force"] $ \path -> do
          response <- call app methodGet path ""
          assertError response status400 "invalid_request"
        response <- call app methodGet "/" ""
        assertError response status404 "not_found"
      it "normalizes parsed origins and rejects malformed or repeated origins" $ \_ -> do
        let allowed headers = Cors.originAllowed ["example.test"] ["https://console.example"] False headers
        forM_ [[], [("Origin", "http://EXAMPLE.test:80"), (hHost, "example.test")], [("Origin", "HTTPS://CONSOLE.EXAMPLE:443")]] $ \headers ->
          allowed headers `shouldBe` True
        -- The same-origin fallback holds only for an allowed Host.
        Cors.originAllowed defaultAllowedHosts ["https://console.example"] False [("Origin", "http://example.test"), (hHost, "example.test")] `shouldBe` False
        Cors.originAllowed defaultAllowedHosts [] False [("Origin", "http://localhost:9092"), (hHost, "localhost:9092")] `shouldBe` True
        forM_ [[("Origin", "null")], [("Origin", "https://console.example/path")], [("Origin", "https://console.example#fragment")], [("Origin", "https://user@console.example")], [("Origin", "https://console.example https://other.example")], [("Origin", "https://console.example"), ("Origin", "https://console.example")], [("Origin", "http://console.example")], [("Origin", "https://console.example:444")], [("Origin", "https://evil.example"), ("X-Forwarded-Host", "evil.example")]] $ \headers ->
          allowed headers `shouldBe` False
      it "accepts only an allowed Host, exactly once, on an allowed port" $ \_ -> do
        let listed = defaultAllowedHosts <> ["ops.example:8443"]
            allowed = Cors.hostAllowed listed False
        forM_ ["LOCALHOST", "localhost:9092", "127.0.0.1:1", "[::1]:9092", "ops.example:8443"] $ \host ->
          allowed [(hHost, host)] `shouldBe` True
        Cors.hostAllowed (defaultAllowedHosts <> ["ops.example"]) False [(hHost, "ops.example:9443")] `shouldBe` True
        Cors.hostAllowed defaultAllowedHosts False [(hHost, "ops.example")] `shouldBe` False
        forM_ [[], [(hHost, "localhost"), (hHost, "localhost")], [(hHost, "evil.example:9092")], [(hHost, "localhost.")], [(hHost, "localhost@evil.example")], [(hHost, "ops.example:9443")], [(hHost, "ops.example")]] $ \headers ->
          allowed headers `shouldBe` False
      it "refuses a foreign Host with 421 before routing, CORS or schema verification" $ \store -> do
        count <- newIORef (0 :: Int)
        budget <- newInspectionBudget defaultInspectionLimits
        -- Even an allow-listed origin does not help a request for a foreign host.
        app <-
          opsApplicationWithOperations
            defaultOpsHttpConfig {mutations = MutationsEnabled, Config.allowedOrigins = ["http://evil.example:9092"]}
            budget
            hooks
            store
            (OpsHttpOperations (modifyIORef' count (+ 1) >> pure (Right [])) (\_ _ -> modifyIORef' count (+ 1) >> pure (Succeeded emptyResult)))
        let foreignHeaders = [(hHost, "evil.example:9092"), ("Origin", "http://evil.example:9092")]
            send method path headers payload = runSession (srequest (SRequest ((setPath defaultRequest path) {requestMethod = method, requestHeaders = foreignHeaders <> headers}) payload)) app
        listed <- send methodGet "/wf/list" [] ""
        posted <- send methodPost "/outbox/maintenance-pass" [(hContentType, "application/json")] "{\"confirm\":\"execute\"}"
        preflight <- send methodOptions "/wf/list" [("Access-Control-Request-Method", "POST")] ""
        forM_ [listed, posted, preflight] $ \response -> do
          statusCode (simpleStatus response) `shouldBe` 421
          simpleBody response `shouldBe` "{\"error\":{\"code\":\"host_not_allowed\",\"message\":\"request host is not served here\"}}"
          lookup "Access-Control-Allow-Origin" (simpleHeaders response) `shouldBe` Nothing
        readIORef count `shouldReturn` 0
      it "reads the HTTP/2 authority when a request has no Host header" $ \store -> do
        app <- opsApplication defaultOpsHttpConfig Ops.emptyAppHooks store
        let request authority = (setPath defaultRequest "/wf/list") {requestHeaders = [], requestHeaderHost = Just authority}
        refused <- runSession (srequest (SRequest (request "evil.example:9092") "")) app
        statusCode (simpleStatus refused) `shouldBe` 421
        served <- runSession (srequest (SRequest (request "localhost:9092") "")) app
        simpleStatus served `shouldBe` status200
      it "refuses an empty or malformed host list when mounting" $ \store ->
        forM_ [[], ["evil.example/path"], ["user@localhost"], ["localhost:port"]] $ \listed ->
          (opsApplication defaultOpsHttpConfig {Config.allowedHosts = listed} Ops.emptyAppHooks store >> pure ()) `shouldThrow` anyIOException
      it "rejects foreign mutations before reading their body or verifying schema" $ \store -> do
        count <- newIORef (0 :: Int)
        budget <- newInspectionBudget defaultInspectionLimits
        app <-
          opsApplicationWithOperations
            defaultOpsHttpConfig {mutations = MutationsEnabled}
            budget
            hooks
            store
            (OpsHttpOperations (modifyIORef' count (+ 1) >> pure (Right [])) (\_ _ -> modifyIORef' count (+ 1) >> pure (Succeeded emptyResult)))
        let foreignApp request respond = app (request {requestBody = fail "foreign request body was read"}) respond
            req = (setPath localRequest "/stream/soft-delete/order-1") {requestMethod = methodPost, requestHeaders = (hHost, "localhost") : [("Origin", "https://evil.example"), (hContentType, "application/json")]}
        refused <- runSession (srequest (SRequest req "{\"confirm\":\"execute\"}")) foreignApp
        assertError refused status403 "origin_not_allowed"
        readIORef count `shouldReturn` 0
      it "requires JSON for nonempty bodies including chunked confirmation, and permits empty previews" $ \store -> do
        app <- opsApplication defaultOpsHttpConfig {mutations = MutationsEnabled} hooks store
        let post headers payload chunked =
              let req = (setPath localRequest "/stream/soft-delete/order-1") {requestMethod = methodPost, requestHeaders = (hHost, "localhost") : headers}
                  wrapped request respond = app (if chunked then request {requestBodyLength = ChunkedBody} else request) respond
               in runSession (srequest (SRequest req payload)) wrapped
        forM_ [False, True] $ \chunked -> do
          forM_ [[], [(hContentType, "text/plain")]] $ \headers ->
            post headers "{\"confirm\":\"execute\"}" chunked >>= \response -> assertError response status415 "unsupported_media_type"
          preview <- post [] "" chunked
          simpleStatus preview `shouldBe` status200
        forM_ [[("Origin", "http://localhost:80"), (hHost, "LOCALHOST")], [("Origin", "https://console.example")], []] $ \origins -> do
          allowed <- opsApplication defaultOpsHttpConfig {mutations = MutationsEnabled, Config.allowedOrigins = ["https://console.example"]} hooks store
          response <- runSession (srequest (SRequest ((setPath localRequest "/outbox/maintenance-pass") {requestMethod = methodPost, requestHeaders = (hContentType, "Application/JSON; charset=utf-8") : withLocalHost origins}) "{\"confirm\":\"execute\"}")) allowed
          simpleStatus response `shouldBe` status200
      it "applies exact-origin CORS without credentials or duplicate headers" $ \store -> do
        app <- opsApplication defaultOpsHttpConfig {Config.allowedOrigins = ["http://ui.example"]} Ops.emptyAppHooks store
        let request origin method = (setPath localRequest "/wf/list") {requestMethod = method, requestHeaders = (hHost, "localhost") : [("Origin", origin), ("Access-Control-Request-Method", "GET")]}
        allowed <- runSession (srequest (SRequest (request "http://ui.example" methodGet) "")) app
        lookup "Access-Control-Allow-Origin" (simpleHeaders allowed) `shouldBe` Just "http://ui.example"
        lookup "Access-Control-Allow-Credentials" (simpleHeaders allowed) `shouldBe` Nothing
        preflight <- runSession (srequest (SRequest (request "http://ui.example" methodOptions) "")) app
        simpleStatus preflight `shouldBe` status204
        denied <- runSession (srequest (SRequest (request "http://other.example" methodGet) "")) app
        lookup "Access-Control-Allow-Origin" (simpleHeaders denied) `shouldBe` Nothing
        disabledApp <- opsApplication defaultOpsHttpConfig Ops.emptyAppHooks store
        disabled <- runSession (srequest (SRequest (request "http://ui.example" methodGet) "")) disabledApp
        lookup "Access-Control-Allow-Origin" (simpleHeaders disabled) `shouldBe` Nothing
      it "bounds requests and results before responding" $ \store -> do
        let config = defaultOpsHttpConfig {inspectionLimits = defaultInspectionLimits {maxRequestBytes = 30, maxResponseBytes = 2}}
        app <- opsApplication config Ops.emptyAppHooks store
        tooLarge <- call app methodGet ("/wf/list?name=" <> Text.replicate 100 "x") ""
        assertError tooLarge status413 "inspection_request_too_large"
        health <- call app methodGet "/ready" ""
        assertError health status413 "inspection_result_too_large"
        enabled <- opsApplication defaultOpsHttpConfig {mutations = MutationsEnabled} hooks store
        oversized <- call enabled methodPost "/outbox/maintenance-pass" (LazyByteString.replicate 1025 32)
        assertError oversized status413 "inspection_request_too_large"
      it "keeps hook-dependent commands absent unless mounted and preserves supported failures" $ \store -> do
        standalone <- opsApplication defaultOpsHttpConfig Ops.emptyAppHooks store
        absent <- call standalone methodGet "/rebuild/list" ""
        assertError absent status400 "invalid_request"
        app <- opsApplication defaultOpsHttpConfig hooks store
        audited <- call app methodGet "/replay-audit?full=true" ""
        assertError audited status422 "command_failed"
        listed <- call app methodGet "/rebuild/list" ""
        direct <- case parseArguments hooks ["rebuild", "list"] of
          Parsed command -> Ops.runCommand hooks (OpsEnv store Json False [] False) command
          Rejected err -> fail (Text.unpack err)
        case direct of
          Succeeded result -> body listed `shouldBe` result.jsonValue
          _ -> expectationFailure "expected supported catalog read"
      it "refuses excess requests before verification and cancels schema work on deadline" $ \store -> do
        count <- newIORef (0 :: Int)
        entered <- newEmptyMVar
        let config = defaultOpsHttpConfig {inspectionLimits = defaultInspectionLimits {maxConcurrentReads = 1, readDeadlineSeconds = 1}}
            operations = OpsHttpOperations (modifyIORef' count (+ 1) >> putMVar entered () >> threadDelay 3000000 >> pure (Right [])) (\_ _ -> pure (Succeeded emptyResult))
        budget <- newInspectionBudget config.inspectionLimits
        app <- opsApplicationWithOperations config budget Ops.emptyAppHooks store operations
        withAsync (call app methodGet "/wf/list" "") $ \job -> do
          takeMVar entered
          refused <- call app methodGet "/wf/list" ""
          assertError refused status503 "inspection_busy"
          readIORef count `shouldReturn` 1
          response <- wait job
          assertError response status504 "inspection_timeout"
      it "holds admission during response delivery and releases it when the client cancels" $ \store -> do
        entered <- newEmptyMVar
        gate <- newEmptyMVar
        count <- newIORef (0 :: Int)
        let config = defaultOpsHttpConfig {inspectionLimits = defaultInspectionLimits {maxConcurrentReads = 1}}
            operations = OpsHttpOperations (modifyIORef' count (+ 1) >> pure (Right [])) (\_ _ -> pure (Succeeded emptyResult))
        budget <- newInspectionBudget config.inspectionLimits
        app <- opsApplicationWithOperations config budget Ops.emptyAppHooks store operations
        let slow request respond = app request (\response -> putMVar entered () >> takeMVar gate >> respond response)
        withAsync (call slow methodGet "/ready" "") $ \job -> do
          takeMVar entered
          refused <- call app methodGet "/ready" ""
          assertError refused status503 "inspection_busy"
          readIORef count `shouldReturn` 1
          cancel job
        recovered <- call app methodGet "/ready" ""
        simpleStatus recovered `shouldBe` status200
      it "expires four blocked deliveries once, returns all permits, and recovers health" $ \store -> do
        entered <- newChan
        blocked <- newEmptyMVar
        responses <- newIORef (0 :: Int)
        cancelled <- newIORef (0 :: Int)
        let config = defaultOpsHttpConfig {inspectionLimits = defaultInspectionLimits {maxConcurrentReads = 4, deliveryDeadlineSeconds = 1}}
        budget <- newInspectionBudget config.inspectionLimits
        app <- opsApplicationWithOperations config budget Ops.emptyAppHooks store (OpsHttpOperations (pure (Right [])) (\_ _ -> pure (Succeeded emptyResult)))
        let slow request respond =
              app
                request
                ( \response -> do
                    atomicModifyIORef' responses (\n -> (n + 1, ()))
                    writeChan entered ()
                    (takeMVar blocked >> respond response) `finally` atomicModifyIORef' cancelled (\n -> (n + 1, ()))
                )
        jobs <- replicateM 4 (async (try (call slow methodGet "/ready" "") :: IO (Either SomeException SResponse)))
        timeout 1000000 (replicateM 4 (readChan entered)) `shouldReturn` Just [(), (), (), ()]
        refused <- call app methodGet "/ready" ""
        assertError refused status503 "inspection_busy"
        finished <- timeout 3000000 (mapM wait jobs)
        case finished of
          Just outcomes -> forM_ outcomes $ \outcome -> outcome `shouldSatisfy` either (const True) (const False)
          Nothing -> mapM_ cancel jobs >> expectationFailure "delivery did not terminate"
        readIORef responses `shouldReturn` 4
        readIORef cancelled `shouldReturn` 4
        call app methodGet "/ready" "" >>= \response -> simpleStatus response `shouldBe` status200
      it "answers liveness without a permit or verification while every slot is held" $ \store -> do
        entered <- newChan
        release <- newEmptyMVar
        count <- newIORef (0 :: Int)
        let config = defaultOpsHttpConfig {inspectionLimits = defaultInspectionLimits {maxConcurrentReads = 4}}
            operations = OpsHttpOperations (atomicModifyIORef' count (\n -> (n + 1, ())) >> pure (Right [])) (\_ _ -> pure (Succeeded emptyResult))
        budget <- newInspectionBudget config.inspectionLimits
        app <- opsApplicationWithOperations config budget Ops.emptyAppHooks store operations
        let slow request respond = app request (\response -> writeChan entered () >> readMVar release >> respond response)
        jobs <- replicateM 4 (async (call slow methodGet "/ready" ""))
        timeout 1000000 (replicateM 4 (readChan entered)) `shouldReturn` Just [(), (), (), ()]
        verified <- readIORef count
        live <- call app methodGet "/health" ""
        simpleStatus live `shouldBe` status200
        body live `shouldBe` object ["status" .= ("ok" :: Text), "mutations_enabled" .= False]
        readIORef count `shouldReturn` verified
        refused <- call app methodGet "/ready" ""
        assertError refused status503 "inspection_busy"
        putMVar release ()
        mapM_ wait jobs
      it "keeps database and verification detail out of every response body" $ \store -> do
        let secret = "secret-host:5432 password" :: Text
            config = defaultOpsHttpConfig {mutations = MutationsEnabled}
            unverifiable = OpsHttpOperations (pure (Left secret)) (\_ _ -> pure (Succeeded emptyResult))
            failing = OpsHttpOperations (pure (Right [])) (\_ _ -> pure (InternalFailure secret))
            leaks response = "secret" `Char8.isInfixOf` LazyByteString.toStrict (simpleBody response)
        budget <- newInspectionBudget config.inspectionLimits
        unverified <- opsApplicationWithOperations config budget Ops.emptyAppHooks store unverifiable
        ready <- call unverified methodGet "/ready" ""
        simpleStatus ready `shouldBe` status503
        body ready `shouldBe` object ["status" .= ("unavailable" :: Text)]
        listed <- call unverified methodGet "/wf/list" ""
        assertError listed status500 "schema_verification_failed"
        mutated <- call unverified methodPost "/outbox/maintenance-pass" "{\"confirm\":\"execute\"}"
        assertError mutated status500 "schema_verification_failed"
        failed <- opsApplicationWithOperations config budget Ops.emptyAppHooks store failing
        storeRead <- call failed methodGet "/wf/list" ""
        assertError storeRead status500 "store_error"
        storeMutation <- call failed methodPost "/outbox/maintenance-pass" "{\"confirm\":\"execute\"}"
        assertError storeMutation status500 "store_error"
        forM_ [ready, listed, mutated, storeRead, storeMutation] $ \response -> response `shouldNotSatisfy` leaks
      it "reads and refuses a confirmation body before admission" $ \store -> do
        entered <- newEmptyMVar
        release <- newEmptyMVar
        count <- newIORef (0 :: Int)
        let config = defaultOpsHttpConfig {mutations = MutationsEnabled, inspectionLimits = defaultInspectionLimits {maxConcurrentReads = 1}}
            operations = OpsHttpOperations (atomicModifyIORef' count (\n -> (n + 1, ())) >> pure (Right [])) (\_ _ -> pure (Succeeded emptyResult))
        budget <- newInspectionBudget config.inspectionLimits
        app <- opsApplicationWithOperations config budget Ops.emptyAppHooks store operations
        let slow request respond = app request (\response -> putMVar entered () >> readMVar release >> respond response)
        withAsync (call slow methodGet "/ready" "") $ \job -> do
          takeMVar entered
          held <- readIORef count
          oversized <- call app methodPost "/outbox/maintenance-pass" (LazyByteString.replicate 2048 32)
          assertError oversized status413 "inspection_request_too_large"
          let plain = (setPath localRequest "/outbox/maintenance-pass") {requestMethod = methodPost, requestHeaders = [(hHost, "localhost"), (hContentType, "text/plain")]}
          unsupported <- runSession (srequest (SRequest plain "{\"confirm\":\"execute\"}")) app
          assertError unsupported status415 "unsupported_media_type"
          invalid <- call app methodPost "/outbox/maintenance-pass" "{\"confirm\":\"maybe\"}"
          assertError invalid status400 "invalid_confirmation"
          readIORef count `shouldReturn` held
          putMVar release ()
          simpleStatus <$> wait job `shouldReturn` status200
      it "answers 408 when the confirmation body stalls past the read deadline" $ \store -> do
        count <- newIORef (0 :: Int)
        let config = defaultOpsHttpConfig {mutations = MutationsEnabled, inspectionLimits = defaultInspectionLimits {maxConcurrentReads = 1, readDeadlineSeconds = 1}}
            operations = OpsHttpOperations (atomicModifyIORef' count (\n -> (n + 1, ())) >> pure (Right [])) (\_ _ -> pure (Succeeded emptyResult))
        budget <- newInspectionBudget config.inspectionLimits
        app <- opsApplicationWithOperations config budget Ops.emptyAppHooks store operations
        let stalled =
              setRequestBodyChunks
                (threadDelay 10000000 >> pure "")
                (setPath localRequest "/outbox/maintenance-pass") {requestMethod = methodPost, requestHeaders = [(hHost, "localhost"), (hContentType, "application/json")]}
        withAsync (runSession (Network.Wai.Test.request stalled) app) $ \job -> do
          -- While the body is outstanding, the only permit is still free.
          threadDelay 200000
          ready <- call app methodGet "/ready" ""
          simpleStatus ready `shouldBe` status200
          response <- wait job
          assertError response status408 "confirmation_timeout"
        readIORef count `shouldReturn` 1
      it "mounts idly without recurring verification and skips SQL for disabled/invalid requests" $ \store -> do
        count <- newIORef (0 :: Int)
        budget <- newInspectionBudget defaultInspectionLimits
        app <-
          opsApplicationWithOperations
            defaultOpsHttpConfig
            budget
            Ops.emptyAppHooks
            store
            (OpsHttpOperations (modifyIORef' count (+ 1) >> pure (Right [])) (\_ _ -> pure (Succeeded emptyResult)))
        threadDelay 100000
        _ <- call app methodGet "/wf/list?force=true" ""
        _ <- call app methodGet "/wf/inspect/list?after=not-a-cursor" ""
        _ <- call app methodGet "/wf/inspect/list?limit=501" ""
        _ <- call app methodPost "/outbox/maintenance-pass" ""
        readIORef count `shouldReturn` 0
      it "serves through a loopback socket and releases its port" $ \store -> do
        app <- opsApplication defaultOpsHttpConfig Ops.emptyAppHooks store
        manager <- Client.newManager Client.defaultManagerSettings
        port <- withOpsHttpServer defaultOpsHttpServerConfig {port = 0} app $ \server -> do
          request <- Client.parseRequest ("http://127.0.0.1:" <> show server.serverPort <> "/health")
          response <- Client.httpLbs request manager
          Client.responseStatus response `shouldBe` status200
          pure server.serverPort
        request <- Client.parseRequest ("http://127.0.0.1:" <> show port <> "/health")
        freshManager <- Client.newManager Client.defaultManagerSettings
        Client.httpLbs request manager `shouldThrow` (\(_ :: Client.HttpException) -> True)
        Client.httpLbs request freshManager `shouldThrow` (\(_ :: Client.HttpException) -> True)
      it "refuses foreign origins and non-JSON confirmation over a real HTTP socket" $ \store -> do
        app <- opsApplication defaultOpsHttpConfig {mutations = MutationsEnabled} hooks store
        manager <- Client.newManager Client.defaultManagerSettings
        withOpsHttpServer defaultOpsHttpServerConfig {port = 0} app $ \server -> do
          base <- Client.parseRequest ("http://127.0.0.1:" <> show server.serverPort <> "/outbox/maintenance-pass")
          forM_ [([("Origin", "https://evil.example"), (hContentType, "application/json")], status403), ([(hContentType, "text/plain")], status415)] $ \(headers, status) -> do
            let request = base {Client.method = methodPost, Client.requestHeaders = headers, Client.requestBody = Client.RequestBodyLBS "{\"confirm\":\"execute\"}"}
            response <- Client.httpLbs request manager
            Client.responseStatus response `shouldBe` status
      it "terminates a backpressured Warp delivery and recovers admission" $ \store -> do
        entered <- newEmptyMVar
        delivered <- newEmptyMVar
        let bodyBytes = 32 * 1024 * 1024
            config = defaultOpsHttpConfig {inspectionLimits = defaultInspectionLimits {maxConcurrentReads = 1, deliveryDeadlineSeconds = 1, maxResponseBytes = 64 * 1024 * 1024}}
            large = emptyResult {jsonValue = String (Text.replicate bodyBytes "x")}
        budget <- newInspectionBudget config.inspectionLimits
        app <- opsApplicationWithOperations config budget Ops.emptyAppHooks store (OpsHttpOperations (pure (Right [])) (\_ _ -> pure (Succeeded large)))
        let watched request respond =
              app
                request
                ( \response -> do
                    putMVar entered ()
                    respond response `finally` putMVar delivered ()
                )
        withOpsHttpServer defaultOpsHttpServerConfig {port = 0} watched $ \server ->
          bracket (Socket.socket Socket.AF_INET Socket.Stream Socket.defaultProtocol) Socket.close $ \client -> do
            Socket.setSocketOption client Socket.RecvBuffer 4096
            Socket.connect client (Socket.SockAddrInet (fromIntegral server.serverPort) (Socket.tupleToHostAddress (127, 0, 0, 1)))
            Socket.sendAll client "GET /wf/list HTTP/1.1\r\nHost: localhost\r\nConnection: keep-alive\r\n\r\n"
            timeout 5000000 (takeMVar entered) `shouldReturn` Just ()
            tryTakeMVar delivered `shouldReturn` Nothing
            -- The 32-MiB response exceeds socket buffers; no response bytes
            -- have been read. The callback is still inside actual Warp delivery.
            refused <- call app methodGet "/ready" ""
            assertError refused status503 "inspection_busy"
            timeout 3000000 (takeMVar delivered) `shouldReturn` Just ()
            -- `delivered` is filled inside the response callback; the permit is
            -- returned only after the callback unwinds to the admission bracket.
            -- What must hold is that a request is admitted again.
            eventuallyStatus app "/ready" status200
            Socket.setSocketOption client Socket.RecvBuffer (1024 * 1024)
            let drain total = do
                  chunk <- Socket.recv client 65536
                  if Char8.null chunk then pure total else drain (total + Char8.length chunk)
            terminated <- timeout 5000000 (try (drain 0) :: IO (Either IOException Int))
            case terminated of
              Just (Right count) -> count `shouldSatisfy` (< bodyBytes)
              Just (Left _) -> pure ()
              Nothing -> expectationFailure "expired Warp connection remained open"
      it "joins idle accepted connections across repeated start/stop churn" $ \store -> do
        app <- opsApplication defaultOpsHttpConfig Ops.emptyAppHooks store
        -- Connect returning does not mean the worker has started. Stop
        -- immediately to exercise both queued and accepted connections,
        -- including workers whose Warp body is skipped during shutdown.
        forM_ [1 .. (100 :: Int)] $ \iteration ->
          withOpsHttpServer defaultOpsHttpServerConfig {port = 0} app $ \server ->
            bracket (Socket.socket Socket.AF_INET Socket.Stream Socket.defaultProtocol) Socket.close $ \client -> do
              Socket.connect client (Socket.SockAddrInet (fromIntegral server.serverPort) (Socket.tupleToHostAddress (127, 0, 0, 1)))
              stopOpsHttpServer server
              result <- timeout 1000000 (try (Socket.recv client 1))
              case result of
                Just (Left (_ :: IOException)) -> pure ()
                Just (Right bytes) | Char8.null bytes -> pure ()
                _ -> expectationFailure ("stopped runner retained an idle connection on iteration " <> show iteration)
  around (withFreshDatabase fixture) $ do
    for_ exampleProjectionCatalog $ \orderCatalogOperations -> describe "category consumers database boundary" $ do
      it "rejects invalid input before borrowing and uses only ordinary schema verification" $ \url ->
        withStore (defaultConnectionSettings url) $ \store -> do
          calls <- newIORef (0 :: Int)
          let observe = \case Observation.ConnectionObservation _ Observation.InUseConnectionStatus -> atomicModifyIORef' calls (\n -> (n + 1, ())); _ -> pure ()
              settings = (defaultConnectionSettings url) {observationHandler = Just observe}
              mounted = Ops.emptyAppHooks {Ops.projectionCatalog = Just orderCatalogOperations, Ops.aggregates = Just Map.empty}
          withOpsInspectionPool defaultInspectionLimits settings $ \pool -> do
            app <- opsApplication defaultOpsHttpConfig mounted store {pool}
            before <- readIORef calls
            invalid <- call app methodGet "/projection/consumers?category=order&after=bad" ""
            assertError invalid status400 "invalid_cursor"
            readIORef calls `shouldReturn` before
            aggregate <- call app methodGet "/aggregate/types" ""
            simpleStatus aggregate `shouldBe` status200
            afterAggregate <- readIORef calls
            consumers <- call app methodGet "/projection/consumers?category=order" ""
            simpleStatus consumers `shouldBe` status200
            afterConsumers <- readIORef calls
            afterConsumers - afterAggregate `shouldBe` afterAggregate - before
            afterAggregate - before `shouldBe` 1
            repeated <- call app methodGet "/projection/consumers?category=order" ""
            body repeated `shouldBe` body consumers
            readIORef calls `shouldReturn` (afterConsumers + 1)
    for_ exampleProcessManagers $ \jitsureiProcessManagerInspectors -> describe "process-manager discovery database boundary" $ do
      it "performs only aggregate-types verifier work and rejects parsing before borrowing" $ \url ->
        withStore (defaultConnectionSettings url) $ \store -> do
          calls <- newIORef (0 :: Int)
          let observe = \case Observation.ConnectionObservation _ Observation.InUseConnectionStatus -> atomicModifyIORef' calls (\n -> (n + 1, ())); _ -> pure ()
              settings = (defaultConnectionSettings url) {observationHandler = Just observe}
              mounted = Ops.emptyAppHooks {Ops.processManagers = Just jitsureiProcessManagerInspectors, Ops.aggregates = Just Map.empty}
          withOpsInspectionPool defaultInspectionLimits settings $ \pool -> do
            app <- opsApplication defaultOpsHttpConfig mounted store {pool}
            before <- readIORef calls
            invalid <- call app methodGet "/pm/types?name=invalid" ""
            assertError invalid status400 "invalid_request"
            readIORef calls `shouldReturn` before
            aggregate <- call app methodGet "/aggregate/types" ""
            simpleStatus aggregate `shouldBe` status200
            afterAggregate <- readIORef calls
            manager <- call app methodGet "/pm/types" ""
            simpleStatus manager `shouldBe` status200
            afterManager <- readIORef calls
            afterAggregate `shouldSatisfy` (> before)
            afterManager - afterAggregate `shouldBe` afterAggregate - before
            repeated <- call app methodGet "/pm/types" ""
            body repeated `shouldBe` body manager
            afterRepeated <- readIORef calls
            afterRepeated - afterManager `shouldBe` afterAggregate - before
    describe "bounded workflow header" $ do
      it "uses one supported instance read even with 100000 children" $ \url ->
        withStore (defaultConnectionSettings url) $ \store -> do
          seedInspection store
          executeSql url "INSERT INTO keiro.keiro_workflow_children(child_id,child_name,parent_id,parent_name,await_step) SELECT 'child-'||n,'child','wf-1','approval','await-'||n FROM generate_series(1,100000) n"
          calls <- newIORef (0 :: Int)
          let observe = \case Observation.ConnectionObservation _ Observation.InUseConnectionStatus -> atomicModifyIORef' calls (\n -> (n + 1, ())); _ -> pure ()
              settings = (defaultConnectionSettings url) {observationHandler = Just observe}
          withOpsInspectionPool defaultInspectionLimits settings $ \pool -> do
            app <- opsApplication defaultOpsHttpConfig hooks store {pool}
            response <- call app methodGet "/wf/inspect/header/approval/wf-1" ""
            simpleStatus response `shouldBe` status200
            field "workflow_id" (body response) `shouldBe` Just (String "wf-1")
            field "children" (body response) `shouldBe` Nothing
            -- One schema-verification session and one instance-read session.
            readIORef calls `shouldReturn` 2
    describe "schema handshake" $ do
      it "cancels a blocked count statement and recovers the pool and admission permit" $ \url ->
        withStore (defaultConnectionSettings url) $ \store -> do
          let limits = defaultInspectionLimits {statementTimeoutMillis = 100, maxConcurrentReads = 1}
              config = defaultOpsHttpConfig {inspectionLimits = limits}
          withOpsInspectionPool limits (defaultConnectionSettings url) $ \pool -> do
            app <- opsApplication config hooks store {pool}
            bracket (Connection.acquire (Settings.connectionString url) >>= either (fail . show) pure) Connection.release $ \control -> do
              Right () <- Connection.use control (Session.script "BEGIN; LOCK TABLE keiro.keiro_workflows IN ACCESS EXCLUSIVE MODE")
              expired <- call app methodGet "/wf/inspect/counts" ""
              simpleStatus expired `shouldSatisfy` (\status -> status /= status200)
              field "counts" (body expired) `shouldBe` Nothing
              Right () <- Connection.use control (Session.script "ROLLBACK")
              recovered <- call app methodGet "/wf/inspect/counts" ""
              simpleStatus recovered `shouldBe` status200

      it "bounds SQL on every inspection connection and releases pool capacity on cancellation" $ \url -> do
        let limits = defaultInspectionLimits {statementTimeoutMillis = 100, maxConcurrentReads = 1}
        withOpsInspectionPool limits (defaultConnectionSettings url) $ \pool -> do
          Right () <- Pool.use pool (Session.script "DO $$ BEGIN IF current_setting('max_parallel_workers_per_gather') <> '0' THEN RAISE EXCEPTION 'inspection parallel workers are enabled'; END IF; END $$")
          slow <- Pool.use pool (Session.script "SELECT pg_sleep(1)")
          slow `shouldSatisfy` either (const True) (const False)
          result <- timeout 1000000 (Pool.use pool (Session.script "SELECT 1"))
          result `shouldBe` Just (Right ())
        withOpsInspectionPool defaultInspectionLimits {maxConcurrentReads = 1} (defaultConnectionSettings url) $ \pool ->
          bracket (Connection.acquire (Settings.connectionString url) >>= either (fail . show) pure) Connection.release $ \control ->
            withAsync (Pool.use pool (Session.script "SELECT pg_sleep(10)")) $ \job -> do
              let active = do
                    result <- Connection.use control (Session.statement () (Statement.preparable "SELECT EXISTS(SELECT 1 FROM pg_stat_activity WHERE datname=current_database() AND query='SELECT pg_sleep(10)' AND state='active')" E.noParams (D.singleRow (D.column (D.nonNullable D.bool)))))
                    case result of Right True -> pure (); Right False -> threadDelay 1000 >> active; Left err -> fail (show err)
              timeout 1000000 active `shouldReturn` Just ()
              cancel job
              timeout 1000000 (Pool.use pool (Session.script "SELECT 1")) `shouldReturn` Just (Right ())
        -- The host's ordinary connection was never configured by the pool.
        executeSql url "DO $$ BEGIN IF current_setting('statement_timeout') <> '0' THEN RAISE EXCEPTION 'writer timeout changed'; END IF; END $$"
      it "detects drift after construction, refuses previews/confirmation, and supports explicit policy" $ \url ->
        withStore (defaultConnectionSettings url) $ \store -> do
          app <- opsApplication defaultOpsHttpConfig {mutations = MutationsEnabled} Ops.emptyAppHooks store
          healthy <- call app methodGet "/ready" ""
          simpleStatus healthy `shouldBe` status200
          executeSql url "ALTER TABLE keiro.keiro_timers ADD COLUMN http_test_drift text"
          forM_ [(methodGet, "/wf/list", ""), (methodPost, "/outbox/maintenance-pass", ""), (methodPost, "/outbox/maintenance-pass", "{\"confirm\":\"execute\"}")] $ \(method, path, payload) -> do
            response <- call app method path payload
            assertError response status409 "schema_drift"
          health <- call app methodGet "/ready" ""
          simpleStatus health `shouldBe` status503
          live <- call app methodGet "/health" ""
          simpleStatus live `shouldBe` status200
          allowed <- opsApplication defaultOpsHttpConfig {Keiro.Ops.Http.Config.schemaDrift = AllowDrift} Ops.emptyAppHooks store
          response <- call allowed methodGet "/wf/list" ""
          simpleStatus response `shouldBe` status200
          lookup "Keiro-Ops-Schema-Drift" (simpleHeaders response) `shouldBe` Just "1"
    boundedAggregateSpec
    describe "CLI agreement" $ do
      it "agrees with executable JSON across the database-only command domains" $ \url ->
        withStore (defaultConnectionSettings url) $ \store -> do
          seedInspection store
          executable <- opsExecutable
          app <- opsApplication defaultOpsHttpConfig Ops.emptyAppHooks store
          forM_ cliReads $ \(path, args) -> do
            (exit, out, err) <- readProcessWithExitCode executable (["--database-url", Text.unpack url] <> args <> ["--json"]) ""
            (path, exit, out, err) `shouldSatisfy` (\(_, code, _, _) -> code == ExitSuccess)
            response <- call app methodGet path ""
            simpleStatus response `shouldBe` status200
            -- These are two observations at different times. Compare stable
            -- fields while retaining the timestamp/age shape checks in ops.
            fmap stableObservation (Aeson.eitherDecode (simpleBody response)) `shouldBe` (fmap stableObservation (Aeson.eitherDecode (LazyByteString.fromStrict (Char8.pack out))) :: Either String Value)
            err `shouldBe` ""

boundedAggregateSpec :: SpecWith Text
#ifdef KEIRO_OPS_HTTP_COMPOSE_EXAMPLE
boundedAggregateSpec = describe "bounded aggregate show" $ do
  it "agrees with the embedded CLI and preserves the entire head response" $ \url ->
    withStore (defaultConnectionSettings url) $ \store -> do
      seedOrder store
      Right (Just info) <- runStoreIO store (getStream (StreamName "order-snapshot-100"))
      Right (Just row) <- runStoreIO store (Snapshot.lookupSnapshotRow info.id)
      app <- opsApplication defaultOpsHttpConfig (Demo.jitsureiOpsHooks Nothing) store
      forM_ [True, False] $ \bounded -> do
        let args = if bounded then ["--at-version", "1"] else []
            query = if bounded then "&at_version=1" else ""
        (exit, out, err) <- orderCLI (Text.unpack url) args
        (exit, err) `shouldBe` (ExitSuccess, "")
        cli <- either fail pure (Aeson.eitherDecodeStrict (Text.encodeUtf8 (Text.pack out)))
        response <- call app methodGet (orderPath <> query) ""
        simpleStatus response `shouldBe` status200
        stableCLI <- stableOrder cli
        stableHTTP <- stableOrder (body response)
        stableHTTP `shouldBe` stableCLI
        stableCLI `shouldBe` expectedOrder info row bounded
  it "rejects invalid versions before borrowing, dispatch or CLI database resolution" $ \url ->
    withStore (defaultConnectionSettings url) $ \store -> do
      calls <- newIORef (0 :: Int)
      let observe = \case Observation.ConnectionObservation _ Observation.InUseConnectionStatus -> atomicModifyIORef' calls (\n -> (n + 1, ())); _ -> pure ()
          settings = (defaultConnectionSettings url) {observationHandler = Just observe}
          mounted = Demo.jitsureiOpsHooks Nothing
      withOpsInspectionPool defaultInspectionLimits settings $ \pool -> do
        app <- opsApplication defaultOpsHttpConfig mounted store {pool}
        initial <- readIORef calls
        forM_ ["0", "-1"] $ \raw -> do
          invalid <- call app methodGet (orderPath <> "&at_version=" <> raw) ""
          assertError invalid status400 "invalid_aggregate_version"
        malformed <- call app methodGet (orderPath <> "&at_version=9223372036854775808") ""
        assertError malformed status400 "invalid_request"
        readIORef calls `shouldReturn` initial
        let invalid = OpsAggregate.ShowAt (OpsAggregate.ShowOptions "unknown" "one") (StreamVersion 0)
        OpsAggregate.runCommand (OpsEnv store Json False [] False) Map.empty invalid
          `shouldReturn` OpsAggregate.inspectionFailure (Aggregate.InvalidAggregateVersion (StreamVersion 0))
        (exit, _, err) <- orderCLI "host=/nonexistent dbname=invalid" ["--at-version", "0"]
        exit `shouldBe` ExitFailure 1
        err `shouldContain` "keiro-ops: invalid_aggregate_version:"
        unknown <- call app methodGet "/aggregate/show?name=unknown&id=one&at_version=1" ""
        assertError unknown status422 "command_failed"
        readIORef calls >>= (`shouldSatisfy` (> initial))
        standalone <- opsApplication defaultOpsHttpConfig Ops.emptyAppHooks store
        absent <- call standalone methodGet (orderPath <> "&at_version=1") ""
        assertError absent status400 "invalid_request"

  it "reports the observed head and truncation marker as distinct refusals on both transports" $ \url ->
    withStore (defaultConnectionSettings url) $ \store -> do
      seedOrder store
      app <- opsApplication defaultOpsHttpConfig (Demo.jitsureiOpsHooks Nothing) store
      let refused raw code = do
            response <- call app methodGet (orderPath <> "&at_version=" <> raw) ""
            assertError response status400 code
            Just (String message) <- pure (field "error" (body response) >>= field "message")
            message `shouldSatisfy` Text.isInfixOf raw
            message `shouldSatisfy` Text.isInfixOf "2"
            (exit, _, err) <- orderCLI (Text.unpack url) ["--at-version", Text.unpack raw]
            exit `shouldBe` ExitFailure 1
            err `shouldContain` Text.unpack (code <> ": " <> message)
      refused "3" "aggregate_version_above_head"
      Right (Just _) <- runStoreIO store (setStreamTruncateBefore (StreamName "order-snapshot-100") (StreamVersion 2))
      refused "1" "aggregate_prefix_hidden"

  it "maps an unfinished output to HTTP 400 and applies admission and byte limits to valid reads" $ \url ->
    withStore (defaultConnectionSettings url) $ \store -> do
      seedOrder store
      let path = orderPath <> "&at_version=1"
          mounted = Demo.jitsureiOpsHooks Nothing
          config = defaultOpsHttpConfig {inspectionLimits = defaultInspectionLimits {maxConcurrentReads = 1, maxResponseBytes = 512}}
          failure = OpsAggregate.inspectionFailure (Aggregate.AggregateVersionInFlight (StreamVersion 1))
          operations = OpsHttpOperations (pure (Right [])) (\_ _ -> pure failure)
      budget <- newInspectionBudget config.inspectionLimits
      simulated <- opsApplicationWithOperations config budget mounted store operations
      unfinished <- call simulated methodGet path ""
      assertError unfinished status400 "aggregate_version_in_flight"
      app <- opsApplicationWithBudget config budget mounted store
      Right busy <- withInspectionAdmission budget (call app methodGet path "")
      assertError busy status503 "inspection_busy"
      oversized <- call app methodGet path ""
      assertError oversized status413 "inspection_result_too_large"

orderPath :: Text
orderPath = "/aggregate/show?name=order&id=snapshot-100"

orderCLI :: String -> [String] -> IO (ExitCode, String, String)
orderCLI url args =
  readProcessWithExitCode "jitsurei-demo" (["ops", "--database-url", url, "aggregate", "show", "--name", "order", "--id", "snapshot-100"] <> args <> ["--json"]) ""

seedOrder :: KirokuStore -> IO ()
seedOrder store = do
  let key = Demo.OrderId "snapshot-100"
      place = Demo.PlaceOrder (Demo.PlaceOrderData key (Demo.Sku "SKU-RED-MUG") (Demo.Quantity 3))
      pay = Demo.ApprovePayment (Demo.ApprovePaymentData key (Demo.PaymentRef "pay_123"))
  forM_ [place, pay] $ \command -> do
    Right (Right _) <- runStoreIO store (Command.runCommand Command.defaultRunCommandOptions Demo.snapshotOrderEventStream (Demo.orderStream key) command)
    pure ()

-- Only the observation clock and derived age may differ across requests.
stableOrder :: Value -> IO Value
stableOrder (Object fields) = do
  Just (Object snapshot) <- pure (KeyMap.lookup "snapshot" fields)
  Just (String _) <- pure (KeyMap.lookup "observed_at" snapshot)
  Just (Object stored) <- pure (KeyMap.lookup "stored" snapshot)
  Just (Number _) <- pure (KeyMap.lookup "age_seconds" stored)
  let stable = KeyMap.insert "stored" (Object (KeyMap.delete "age_seconds" stored)) (KeyMap.delete "observed_at" snapshot)
  pure (Object (KeyMap.insert "snapshot" (Object stable) fields))
stableOrder other = fail ("expected aggregate object, got " <> show other)

expectedOrder :: StreamInfo -> Snapshot.SnapshotRow -> Bool -> Value
expectedOrder info row bounded =
  let version = Number (if bounded then 1 else 2)
      label = String (if bounded then "placed" else "paid")
      name = String "order-snapshot-100"
      identifiers =
        [ "state_codec_version" .= Number 1,
          "regfile_shape_hash" .= row.regfileShapeHash,
          "state_shape_hash" .= row.stateShapeHash
        ]
      stored =
        object $
          identifiers
            <> [ "stream_version" .= Number 2,
                 "created_at" .= row.createdAt,
                 "updated_at" .= row.updatedAt,
                 "events_since" .= Number 0,
                 "ahead_of_observed_head" .= False,
                 "compatibility" .= String "compatible",
                 "mismatched" .= ([] :: [Text])
               ]
      hydration =
        if bounded
          then object ["source" .= String "full_replay", "reason" .= String "snapshot_ahead_of_bound", "snapshot_version" .= Number 2]
          else object ["source" .= String "snapshot", "snapshot_version" .= Number 2]
   in object $
        [ "name" .= String "order",
          "category" .= String "order",
          "aggregate_id" .= String "snapshot-100",
          "stream_name" .= name,
          "stream_version" .= version,
          "state_version" .= version,
          "created_at" .= info.createdAt,
          "deleted_at" .= Null,
          "truncate_before" .= Number 0,
          "hydration" .= hydration,
          "state_label" .= label,
          "state" .= object ["state" .= label, "registers" .= object []],
          "snapshot" .= object ["status" .= String "present", "configured" .= object (("policy" .= String "every:2") : identifiers), "stored" .= stored],
          "history" .= object ["owner" .= String "kiroku", "stream_name" .= name, "head_version" .= Number 2]
        ]
          <> ["at_version" .= version | bounded]
#else
boundedAggregateSpec = pure ()
#endif

stableObservation :: Value -> Value
stableObservation (Object fields) = Object (KeyMap.map stableObservation (foldr KeyMap.delete fields ["observed_at", "lease_age_seconds", "due_in_seconds"]))
stableObservation (Array items) = Array (fmap stableObservation items)
stableObservation value = value

hooks :: Ops.AppHooks
hooks =
  Ops.emptyAppHooks
    { Ops.workflowResume = Just (Map.empty, defaultWorkflowResumeOptions),
      Ops.timerFire = Just (\_ -> pure Nothing),
      Ops.replayAudit = Just (Audit.OpsAuditConfig []),
      Ops.projectionCatalog =
        Just
          ( case Catalog.validateProjectionCatalog Catalog.emptyProjectionCatalog of
              Catalog.Success catalog -> CatalogOperations.projectionCatalogOperations catalog
              Catalog.Failure errors -> error (show errors)
          )
    }

commandPairs :: [(Text, Text)]
commandPairs =
  [ ("/wf/list", "/wf/cancel/missing/missing"),
    ("/timer/stuck/list", "/timer/cancel/00000000-0000-0000-0000-000000000001"),
    ("/outbox/backlog", "/outbox/maintenance-pass"),
    ("/inbox/backlog", "/inbox/gc"),
    ("/projection/position?subscription=http_test", "/projection/prune-dedup?projection=http_test&before=2026-01-01T00%3A00%3A00Z"),
    ("/shard/status?subscription=http_test", "/shard/relinquish?subscription=http_test&worker=00000000-0000-0000-0000-000000000001"),
    ("/snapshot/show?stream=missing", "/snapshot/delete?stream=missing"),
    ("/stream/subscriptions", "/stream/soft-delete/missing"),
    ("/rebuild/list", "/rebuild/start/missing?run_id=test&requested_by=test&reason=test")
  ]

cliReads :: [(Text, [String])]
cliReads =
  [ ("/wf/inspect/counts", ["wf", "inspect", "counts"]),
    ("/wf/inspect/counts?workflow_name=approval", ["wf", "inspect", "counts", "--workflow-name", "approval"]),
    ("/wf/list", ["wf", "list"]),
    ("/timer/pending/list?limit=1", ["timer", "pending", "list", "--limit", "1"]),
    ("/shard/list", ["shard", "list"]),
    ("/timer/stuck/list?min_age=0s", ["timer", "stuck", "list", "--min-age", "0s"]),
    ("/outbox/backlog", ["outbox", "backlog"]),
    ("/inbox/backlog", ["inbox", "backlog"]),
    ("/projection/position?subscription=http_test", ["projection", "position", "--subscription", "http_test"]),
    ("/projection/status?limit=1", ["projection", "status", "--limit", "1"]),
    ("/shard/status?subscription=http_test", ["shard", "status", "--subscription", "http_test"]),
    ("/snapshot/show?stream=missing", ["snapshot", "show", "--stream", "missing"]),
    ("/stream/show/order-1", ["stream", "show", "order-1"]),
    ("/stream/subscriptions", ["stream", "subscriptions"])
  ]

call :: Application -> Method -> Text -> LazyByteString.ByteString -> IO SResponse
call app method path payload = runSession (srequest (SRequest ((setPath localRequest (Text.encodeUtf8 path)) {requestMethod = method, requestHeaders = (hHost, "localhost") : [(hContentType, "application/json")]}) payload)) app

body :: SResponse -> Value
body response = either error Prelude.id (Aeson.eitherDecode (simpleBody response))

field :: Aeson.Key -> Value -> Maybe Value
field key (Object value) = KeyMap.lookup key value
field _ _ = Nothing

-- | Request @path@ every 10 ms until it answers @expected@, for at most five
-- seconds, and fail with the last status otherwise.
eventuallyStatus :: Application -> Text -> Status -> Expectation
eventuallyStatus app path expected = go (500 :: Int)
  where
    go remaining = do
      response <- call app methodGet path ""
      if simpleStatus response == expected
        then pure ()
        else
          if remaining <= 1
            then expectationFailure ("expected " <> show expected <> " from " <> Text.unpack path <> " within five seconds; last " <> show (simpleStatus response))
            else threadDelay 10000 >> go (remaining - 1)

assertError :: SResponse -> Status -> Text -> Expectation
assertError response expected code = do
  simpleStatus response `shouldBe` expected
  (field "error" (body response) >>= field "code") `shouldBe` Just (String code)

executeSql :: Text -> Text -> IO ()
executeSql url sql = bracket acquire Connection.release $ \connection -> do
  result <- Connection.use connection (Session.script sql)
  either (fail . show) pure result
  where
    acquire = Connection.acquire (Settings.connectionString url) >>= either (fail . show) pure

opsExecutable :: IO FilePath
opsExecutable = do
  (exit, out, err) <- readProcessWithExitCode "cabal" ["list-bin", "exe:keiro-ops"] ""
  if exit == ExitSuccess then pure (Text.unpack (Text.strip (Text.pack out))) else fail err

newChanCounter :: IO (MVar Int)
newChanCounter = newMVar 0

signalCounter :: MVar Int -> IO ()
signalCounter counter = modifyMVar_ counter (pure . (+ 1))

awaitCounter :: MVar Int -> Int -> IO ()
awaitCounter counter expected = do
  result <- timeout 2000000 loop
  result `shouldBe` Just ()
  where
    loop = do count <- readMVar counter; if count == expected then pure () else threadDelay 1000 >> loop

seedInspection :: KirokuStore -> IO ()
seedInspection store = do
  now <- getCurrentTime
  _ <-
    runStoreIO
      store
      ( appendToStream
          (StreamName "order-1")
          AnyVersion
          [ EventData Nothing (EventType "order.created") (object ["order" .= (1 :: Int)]) Nothing Nothing Nothing,
            EventData Nothing (EventType "order.confirmed") (object ["order" .= (1 :: Int)]) Nothing Nothing Nothing
          ]
      )
      >>= either (fail . show) pure
  runStoreIO store (appendJournalEntry (requireWorkflowName "approval") (requireWorkflowId "wf-1") (StepRecorded "received" Null now)) >>= either (fail . show) pure
  let timer = Timer.TimerRequest (Timer.TimerId UUID.nil) "billing" "invoice-1" (addUTCTime (-60) now) Null Nothing
  runStoreIO store (runTransaction (Timer.scheduleTimerTx timer)) >>= either (fail . show) pure
  let job = Job {jobName = "http_test", jobQueue = queueRef "http_test", jobCodec = aesonJobCodec, jobOrdering = Unordered, jobPolicy = defaultRetryPolicy} :: Job Value
  result <- runJobEff (JobRuntime store.pool Nothing) $ do
    ensureJobQueue job
    _ <- enqueue job (object ["poison" .= True])
    _ <- runJobOnce 1 job (\_ -> pure (Dead "test poison"))
    pure ()
  either (fail . show) pure result

requireWorkflowName :: Text.Text -> Identity.WorkflowName
requireWorkflowName = either (error . show) (\checked -> checked) . Identity.mkWorkflowDefinitionName

requireWorkflowId :: Text.Text -> Identity.WorkflowId
requireWorkflowId = either (error . show) (\checked -> checked) . Identity.mkWorkflowId

-- Synthetic WAI requests carry no Host; a browser always sends one.
localRequest :: Request
localRequest = defaultRequest {requestHeaders = [(hHost, "localhost")]}

withLocalHost :: RequestHeaders -> RequestHeaders
withLocalHost headers
  | any ((== hHost) . fst) headers = headers
  | otherwise = (hHost, "localhost") : headers
