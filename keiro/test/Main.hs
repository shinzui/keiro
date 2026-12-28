module Main
  ( main,
  )
where

import CatalogEvolutionSpec qualified
import CatalogOperationsSpec qualified
import CatalogSpec qualified
import ConsumerInspectionSpec qualified
import Contravariant.Extras (contrazip2, contrazip3, contrazip4, contrazip5, contrazip6)
import Control.Concurrent (forkIO, killThread, threadDelay)
import Control.Concurrent.MVar (MVar, modifyMVar, newEmptyMVar, newMVar, putMVar, readMVar, takeMVar, tryPutMVar)
import Control.Concurrent.STM (atomically, putTMVar)
import Control.Exception (AsyncException (..), ErrorCall, Exception, SomeException, displayException, evaluate, finally, throwIO, try)
import Control.Monad (forM, forM_, replicateM_)
import CurrentEventReplaySpec qualified
import Data.Aeson (object, withObject, (.:), (.:?))
import Data.Aeson qualified as Aeson
import Data.Aeson.KeyMap qualified as KeyMap
import Data.Aeson.Types (parseEither)
import Data.ByteString (ByteString)
import Data.ByteString qualified as ByteString
import Data.ByteString.Lazy qualified as LazyByteString
import Data.Char (isDigit)
import Data.IORef (IORef, atomicModifyIORef', modifyIORef', newIORef, readIORef, writeIORef)
import Data.Int (Int32)
import Data.List (isInfixOf, sortOn)
import Data.List.NonEmpty qualified as NonEmpty
import Data.Map.Strict qualified as Map
import Data.Maybe (catMaybes)
import Data.Monoid (mempty)
import Data.Set qualified as Set
import Data.Text qualified as Text
import Data.Text.Encoding qualified as TE
import Data.Text.IO qualified as TextIO
import Data.Time (NominalDiffTime, UTCTime (..), addUTCTime, diffUTCTime, secondsToDiffTime)
import Data.Time.Calendar (Day (ModifiedJulianDay))
import Data.UUID (UUID, fromString, fromWords64)
import Data.UUID qualified as UUID
import Data.UUID.V5 qualified as UUID.V5
import Data.Vector qualified as Vector
import Data.Version (showVersion)
import Data.Word (Word64)
import DurableTracingSpec qualified
import Effectful (Eff, IOE, runEff, (:>))
import Effectful.Error.Static (Error, throwError)
import Effectful.Exception qualified as EffException
import ExternalReadSpec qualified
import GHC.Conc (ThreadStatus (..), listThreads, threadStatus)
import GroupRebuildSpec qualified
import GuardedAwakeableSpec qualified
import GuardedCatalogSpec qualified
import GuardedCatalogVersionedSpec qualified
import Hasql.Decoders qualified as D
import Hasql.Encoders qualified as E
import Hasql.Statement (Statement, preparable)
import Keiki.Core
  ( Edge (..),
    HsPred (..),
    InCtor (..),
    IndexN,
    RegFile (..),
    SymTransducer (..),
    Update (..),
    WireCtor (..),
    inpCtor,
    lit,
    matchInCtor,
    oNil,
    pack,
    proj,
    (*:),
    (.==),
  )
import Keiki.Core qualified as Keiki
import Keiki.Generics (emptyRegFile)
import Keiki.Operators qualified as K
import Keiki.Shape (CanonicalStateShape)
import Keiro
import Keiro qualified as KeiroRoot
import Keiro.Codec.Nominal
  ( NominalBinding (..),
    NominalFixture (..),
    NominalFixtureCases (..),
    nominalDomainRoundTrip,
    nominalRepresentationRoundTrip,
  )
import Keiro.Codec.Structural
  ( StructuralBinding (..),
    bindingDomainRoundTrip,
    bindingShapeRoundTrip,
    decodeViaBinding,
    encodeViaBinding,
  )
import Keiro.Connection (ensureProjectionSchema, qualifyTable, withProjectionSchema)
import Keiro.DeadLetter
  ( DispatchDeadLetter (..),
    DispatcherKind (..),
    listDispatchDeadLetters,
    recordDispatchDeadLetter,
  )
import Keiro.DeadLetter.Replay
  ( ReplayOutcome (..),
    ReplayResult (..),
    listSubscriptionDeadLetters,
    replaySubscriptionDeadLetters,
  )
import Keiro.EventStream (Terminality (..))
import Keiro.EventStream qualified as EventStream
import Keiro.EventStream.Validate
  ( EventStreamWarning (..),
    ValidatedEventStream,
    mkEventStream,
    mkEventStreamOrThrow,
    mkEventStreamUnchecked,
    mkEventStreamWith,
    validateEventStream,
  )
import Keiro.Inbox
  ( DelegatedOutcome (..),
    InboxDedupePolicy (..),
    InboxError (..),
    InboxPersistence (..),
    InboxResult (..),
    InboxStatus (..),
    KafkaDeliveryRef (..),
    garbageCollectCompleted,
    listInbox,
    lookupInbox,
    markFailedTx,
    mkDelegatedRetryContext,
    runInboxDelegated,
    runInboxDelegatedBatch,
    runInboxDelegatedWithRetries,
    runInboxTransaction,
    runInboxTransactionBatch,
    runInboxTransactionWith,
    runInboxTransactionWithRetries,
    runInboxTransactionWithRetriesWith,
    sampleInboxBacklog,
  )
import Keiro.Inbox.Delegated
  ( DelegatedCommandError (..),
    DelegatedDomainCommandError (..),
    DelegatedDomainResult (..),
    DelegatedNoOpReceipt (..),
    delegatedCommand,
    delegatedDomainCommand,
    delegatedEventId,
    delegatedFromPMCommand,
    delegatedNoOpReceiptKey,
  )
import Keiro.Inbox.Kafka qualified as InboxKafka
import Keiro.Inbox.Schema (InboxPage (..), listInboxPage, recordFailedAttemptTx, tryInsertCompletedTx)
import Keiro.Inbox.Types (InboxRow)
import Keiro.Inspection.Aggregate qualified as Aggregate
import Keiro.Inspection.Cursor qualified as Cursor
import Keiro.Integration.Event
  ( IntegrationContentType (..),
    IntegrationEvent (..),
    SchemaReference (..),
    TraceContext (..),
    decodeJsonIntegrationEvent,
    encodeJsonIntegrationEvent,
    headerContentType,
    headerMessageId,
    headerSchemaSubject,
    headerSchemaVersion,
    headerSourceEventId,
    headerSourceGlobalPosition,
    headerTraceParent,
    integrationHeaders,
    integrationPayload,
    parseContentType,
  )
import Keiro.Integration.Event qualified as IntegrationEvent
import Keiro.Migrations qualified as Migrations
import Keiro.Outbox
  ( BackoffSchedule (..),
    EnqueueSeq (..),
    ExponentialBackoffOptions (..),
    IntegrationEventDraft (..),
    IntegrationProducer (..),
    IntegrationProducerConfigError (..),
    OrderingPolicy (..),
    OutboxId (..),
    OutboxPublishConfigError (..),
    OutboxRow (..),
    OutboxStatus (..),
    PublishOutcome (..),
    PublishRejectionError (..),
    claimOutboxBatch,
    defaultMaintenanceOptions,
    defaultPublishOptions,
    draftToEvent,
    enqueueIntegrationEventTx,
    freshIntegrationEvent,
    freshOutboxId,
    garbageCollectSent,
    lookupOutbox,
    markOutboxSent,
    mkIntegrationProducer,
    mkOutboxPublishOptions,
    mkPublishRejection,
    outboxMaintenancePass,
    publishClaimedOutbox,
    publishRejectionCode,
    publishRejectionDetail,
    sampleOutboxBacklog,
  )
import Keiro.Outbox qualified as ProducerOutbox
import Keiro.Outbox.Kafka qualified as OutboxKafka
import Keiro.Outbox.Schema (OutboxClaim (..), markOutboxFailedTx, markOutboxRejectedTx, markOutboxSentBatch, markOutboxSkippedTx, outboxClaim, requeueStuckOutbox)
import Keiro.Prelude
import Keiro.ProcessManager
import Keiro.ProcessManager.Inspect qualified as PMInspection
import Keiro.ProcessManager.Reaction qualified as Reaction
import Keiro.Projection
import Keiro.ReadModel hiding (readModelName)
import Keiro.ReadModel.Rebuild qualified as Rebuild
import Keiro.ReplayAudit qualified as ReplayAudit
import Keiro.Snapshot.Policy (shouldSnapshot, shouldSnapshotSpan)
import Keiro.Snapshot.Schema qualified as SnapshotSchema
import Keiro.Stream qualified as Stream
import Keiro.Subscription.Shard
  ( LeaseState (..),
    ShardCountMismatch (..),
    ShardCountResizeReport (..),
    ShardLease (..),
    ShardResizeActiveLeases (..),
    WorkerId (..),
    ensureShards,
    fairShareTarget,
    leaseAgeAt,
    leaseStateAt,
    listShardedSubscriptions,
    resizeShardCount,
    resizeShardCountTx,
    shardOwnershipView,
  )
import Keiro.Subscription.Shard.Schema
  ( claimShardsTx,
    ensureShardRows,
    listShardCounts,
    listShardOwnership,
    releaseShardsTx,
    renewLeaseTx,
  )
import Keiro.Subscription.Shard.Worker
  ( ShardAck (..),
    ShardWorkerError (..),
    ShardedWorkerConfigError (..),
    ShardedWorkerOptions (..),
    acquireOutcome,
    defaultShardedWorkerOptions,
    mkShardedWorkerOptions,
    reconcileShardsOnce,
    runShardedSubscriptionGroup,
    runShardedSubscriptionGroupAck,
  )
import Keiro.Telemetry qualified as Telemetry
import Keiro.Test.Postgres
  ( StoreRunner (..),
    withFreshDatabase,
    withFreshResourceStore,
    withFreshResourceStorePrepared,
    withFreshResourceStoreWith,
    withFreshResourceStoresSameDatabase,
    withFreshStore,
    withFreshStoreWith,
    withFreshStores2,
    withMigratedSuite,
  )
import Keiro.Timer
import Keiro.Timer qualified as Timer
import Keiro.Wake
  ( WakeReason (..),
    WakeSignal (..),
    neverWake,
    wakeSignalFromStore,
  )
import Keiro.Workflow
  ( LeaseHeartbeat (..),
    PatchId (..),
    StepName (..),
    Workflow,
    WorkflowError (..),
    WorkflowId,
    WorkflowIdentityError (..),
    WorkflowJournalEvent (StepRecorded, WorkflowCancelled, WorkflowCompleted, WorkflowContinuedAsNew, WorkflowFailed),
    WorkflowLeaseLost (..),
    WorkflowName,
    WorkflowOutcome (..),
    appendJournalEntry,
    appendJournalEntryReturningId,
    awaitStep,
    awakeableAllocStepPrefix,
    awakeableStepPrefix,
    cancelledStepName,
    completedStepName,
    continueAsNew,
    continueSeedStepName,
    continuedAsNewStepName,
    currentGeneration,
    defaultWorkflowRunOptions,
    deterministicJournalId,
    failedStepName,
    findUnfinishedWorkflowIds,
    loadStepIndex,
    mkWorkflowId,
    mkWorkflowName,
    patch,
    patchSetStepName,
    patchStepName,
    restoreSeed,
    runWorkflow,
    runWorkflowWith,
    step,
    stepExists,
    workflowGenerationStreamName,
    workflowJournalCodec,
  )
import Keiro.Workflow.Awakeable
  ( AwakeableId (..),
    WorkflowAwakeableCancelled (..),
    awakeableIdText,
    awakeableIdToUuid,
    awakeableNamed,
    cancelAwakeable,
    signalAwakeable,
    signalAwakeableFrom,
  )
import Keiro.Workflow.Awakeable.Schema qualified as Awk
import Keiro.Workflow.Child
  ( ChildHandle (..),
    WorkflowChildCancelled (..),
    WorkflowChildFailed (..),
    awaitChild,
    cancelChild,
    childCompletionHook,
    childResultStepName,
    childSpawnStepName,
    runChildWorkflow,
    spawnChild,
  )
import Keiro.Workflow.Child.Schema qualified as Child
import Keiro.Workflow.Gc qualified as WorkflowGc
import Keiro.Workflow.Instance qualified as Instance
import Keiro.Workflow.Resume
  ( ResumeLogEvent (..),
    ResumeSummary (..),
    WorkflowDef (..),
    defaultWorkflowResumeOptions,
    emptyResumeSummary,
    resumeWorkflowsOnce,
    runPollLoopWith,
    runWorkflowResumeWorkerPush,
    runWorkflowResumeWorkerWith,
  )
import Keiro.Workflow.Sleep
  ( drainWorkflowSleepTimers,
    parseSleepPayload,
    runWorkflowTimerWorker,
    sleepNamed,
    sleepStepName,
    sleepTimerId,
    sleepTimerPayload,
    workflowSleepFireAction,
  )
import Keiro.Workflow.Snapshot
  ( loadWorkflowSnapshot,
    workflowStateCodec,
  )
import Keiro.Workflow.Types qualified as Identity
import Kiroku.Store qualified as Store
import Kiroku.Store.Compaction.Types (mkCompactionDigest)
import Kiroku.Store.Effect (Store)
import Kiroku.Store.SQL qualified as KirokuSQL
import Kiroku.Store.Subscription.Stream (AckItem (..), subscriptionAckStream)
import Kiroku.Store.Subscription.Stream qualified as KirokuStream
import Kiroku.Store.Subscription.Types
  ( SubscriptionName (..),
    SubscriptionTarget (..),
  )
import Kiroku.Store.Subscription.Types qualified as KirokuSub
import Kiroku.Store.Types
  ( CategoryName (..),
    EventData (..),
    EventId (..),
    EventType (..),
    ExpectedVersion (..),
    GlobalPosition (..),
    RecordedEvent (..),
    StreamId (..),
    StreamName (..),
    StreamVersion (..),
  )
import Numeric.Natural (Natural)
import OpenTelemetry.Attributes (Attribute (..), Attributes, PrimitiveAttribute (..), lookupAttribute)
import OpenTelemetry.Attributes.Key (AttributeKey, unkey)
import OpenTelemetry.Exporter.InMemory.Metric (inMemoryMetricExporter)
import OpenTelemetry.Exporter.InMemory.Span (inMemoryListExporter)
import OpenTelemetry.Exporter.Metric
  ( GaugeDataPoint (..),
    HistogramDataPoint (..),
    MetricExport (..),
    NumberValue (..),
    ResourceMetricsExport (..),
    ScopeMetricsExport (..),
    SumDataPoint (..),
  )
import OpenTelemetry.MeterProvider
  ( SdkMeterProviderOptions (..),
    createMeterProvider,
    defaultSdkMeterProviderOptions,
  )
import OpenTelemetry.Metric.Core
  ( forceFlushMeterProvider,
    getMeter,
  )
import OpenTelemetry.Resource (emptyMaterializedResources)
import OpenTelemetry.Trace
  ( SpanStatus (..),
    createTracerProvider,
    emptyTracerProviderOptions,
    makeTracer,
    shutdownTracerProvider,
    tracerOptions,
  )
import OpenTelemetry.Trace.Core
  ( ImmutableSpan (..),
    Link (..),
    NewLink (..),
    Span,
    SpanContext (..),
    SpanHot (..),
    SpanKind,
    defaultSpanArguments,
    getSpanContext,
    inSpan',
  )
import OpenTelemetry.Util (appendOnlyBoundedCollectionValues)
import Paths_keiro qualified as Package
import PreCanonicalRecoverySpec qualified
import PreimageSpec qualified
import ProjectionReplaySpec qualified
import ReactionExample qualified
import ReadModelSpec qualified
import RetiredStoredDataSpec qualified
import ReviewedCancellationSpec qualified
import Shibuya.Adapter (Adapter (..), AdapterTelemetry (traceCorrelation), TraceCorrelation (..), defaultAdapterTelemetry)
import Shibuya.Adapter.Kiroku (defaultKirokuAdapterConfig, kirokuAdapter)
import Shibuya.Core.Ack (AckDecision (..), DeadLetterReason (..), HaltReason (..), RetryDelay (..), deadLetterCodeText, deadLetterReasonCode, deadLetterReasonDetail, renderDeadLetterReason)
import Shibuya.Core.AckHandle (AckHandle (..))
import Shibuya.Core.Ingested (DeliveryStatus (..), Ingested (..))
import Shibuya.Core.Types (Envelope (..))
import Streamly.Data.Stream qualified as Streamly
import System.Exit (ExitCode (..))
import System.Process (readProcessWithExitCode)
import System.Timeout (timeout)
import Test.Hspec
import VersionedRebuildSpec qualified
import VersionedTargetPostgresSpec qualified
import WorkflowContinuationSpec qualified
import WorkflowGuardSpec qualified
import WorkflowInspectionSpec qualified
import WorkflowStreamCollisionSpec qualified
import "hasql-transaction" Hasql.Transaction qualified as Tx

main :: IO ()
main = withMigratedSuite $ \fixture -> hspec $ do
  DurableTracingSpec.spec fixture
  WorkflowInspectionSpec.spec fixture
  ConsumerInspectionSpec.spec
  CatalogSpec.spec
  PreimageSpec.spec
  CatalogEvolutionSpec.spec fixture
  CatalogOperationsSpec.spec fixture
  GroupRebuildSpec.spec fixture
  GuardedAwakeableSpec.spec fixture
  GuardedCatalogSpec.spec fixture
  GuardedCatalogVersionedSpec.spec fixture
  ExternalReadSpec.spec fixture
  VersionedTargetPostgresSpec.spec fixture
  VersionedRebuildSpec.spec fixture
  PreCanonicalRecoverySpec.spec fixture
  ProjectionReplaySpec.spec fixture
  ReadModelSpec.spec
  CurrentEventReplaySpec.spec fixture
  ReviewedCancellationSpec.spec fixture
  WorkflowContinuationSpec.spec fixture
  WorkflowGuardSpec.spec fixture
  WorkflowStreamCollisionSpec.spec fixture
  RetiredStoredDataSpec.spec fixture

  describe "catalog-fenced inline projections" $ around (withFreshResourceStore fixture) $ do
    it "rolls back the event append and target write while its group rebuilds" $ \(_storeHandle, StoreRunner runStore) -> do
      validated <-
        case validateProjectionCatalog catalogInlineProjectionCatalog of
          Failure diagnostics ->
            expectationFailure ("catalog fixture failed validation: " <> show diagnostics)
              >> error "unreachable"
          Success value -> pure value
      Right () <- runStore $ Store.runTransaction (Tx.sql catalogInlineFixtureSql)
      Right (Right _) <- runStore $ Rebuild.registerProjectionCatalog validated

      let targetStream = stream "counter-catalog-fence" :: Stream CounterEventStream
      first <-
        runStore $
          runCommandWithCatalogProjections
            defaultRunCommandOptions
            counterEventStream
            targetStream
            (Add 4)
            validated
            catalogInlineProjectionSet
      first `shouldSatisfy` \case
        Right (Right (ProjectionCommandApplied result)) -> result ^. #eventsAppended == 1
        _ -> False
      Right 1 <- runStore $ Store.runTransaction (Tx.statement () catalogInlineCountStmt)

      Right (Right _) <-
        runStore $
          Rebuild.beginGroupRebuild
            validated
            catalogInlineGroupId
            Rebuild.RebuildRequest
              { rebuildRunId = catalogInlineRunId,
                requestedBy = "keiro-test",
                requestReason = "inline fence proof",
                replayFrom = GlobalPosition 0
              }
      Right 0 <- runStore $ Store.runTransaction (Tx.statement () catalogInlineCountStmt)

      second <-
        runStore $
          runCommandWithCatalogProjections
            defaultRunCommandOptions
            counterEventStream
            targetStream
            (Add 5)
            validated
            catalogInlineProjectionSet
      second
        `shouldBe` Right (Right (ProjectionCommandFenced catalogInlineGroupId catalogInlineRunId))
      Right 0 <- runStore $ Store.runTransaction (Tx.statement () catalogInlineCountStmt)
      Right recorded <-
        runStore $
          Store.readStreamForward (StreamName "counter-catalog-fence") (StreamVersion 0) 10
      Vector.length recorded `shouldBe` 1

      let foreignSource = catalogIdentity mkSourceId "catalog-inline-foreign-source"
          foreignSet = catalogInlineProjectionSet & #projectionSource .~ foreignSource
          foreignStream = stream "counter-catalog-mismatch" :: Stream CounterEventStream
      mismatch <-
        runStore $
          runCommandWithCatalogProjections
            defaultRunCommandOptions
            counterEventStream
            foreignStream
            (Add 6)
            validated
            foreignSet
      mismatch `shouldBe` Right (Right (ProjectionCommandCatalogMismatch foreignSource))
      Right absent <-
        runStore $
          Store.readStreamForward (StreamName "counter-catalog-mismatch") (StreamVersion 0) 10
      Vector.null absent `shouldBe` True

    it "waits for an in-flight writer before preparing and clearing its group" $ \(_storeHandle, StoreRunner runStore) -> do
      validated <-
        case validateProjectionCatalog catalogInlineProjectionCatalog of
          Failure diagnostics ->
            expectationFailure ("catalog fixture failed validation: " <> show diagnostics)
              >> error "unreachable"
          Success value -> pure value
      Right () <- runStore $ Store.runTransaction (Tx.sql catalogInlineFixtureSql)
      Right (Right _) <- runStore $ Rebuild.registerProjectionCatalog validated

      writerDone <- newEmptyMVar
      let targetStream = stream "counter-catalog-lock-order" :: Stream CounterEventStream
      _ <-
        forkIO $
          runStore
            ( runCommandWithCatalogProjections
                defaultRunCommandOptions
                counterEventStream
                targetStream
                (Add 9)
                validated
                catalogSlowInlineProjectionSet
            )
            >>= putMVar writerDone
      threadDelay 200_000
      startedAt <- getCurrentTime
      Right (Right _) <-
        runStore $
          Rebuild.beginGroupRebuild
            validated
            catalogInlineGroupId
            Rebuild.RebuildRequest
              { rebuildRunId = catalogInlineRunId,
                requestedBy = "keiro-test",
                requestReason = "in-flight inline lock proof",
                replayFrom = GlobalPosition 0
              }
      finishedAt <- getCurrentTime

      writer <- takeMVar writerDone
      writer `shouldSatisfy` \case
        Right (Right (ProjectionCommandApplied result)) -> result ^. #eventsAppended == 1
        _ -> False
      diffUTCTime finishedAt startedAt `shouldSatisfy` (> 0.5)
      Right 0 <- runStore $ Store.runTransaction (Tx.statement () catalogInlineCountStmt)
      pure ()

    it "dispatches inline writes through the persisted serving revision before appending" $ \(_storeHandle, StoreRunner runStore) -> do
      validated <- expectValidatedCatalog catalogInlineProjectionCatalog
      v1Only <- expectValidatedCatalog catalogInlineV1Catalog
      Right () <- runStore $ Store.runTransaction (Tx.sql catalogInlineFixtureSql)
      Right (Right _) <- runStore $ Rebuild.registerProjectionCatalog validated
      Right () <- runStore $ Store.runTransaction (Tx.sql seedCatalogInlineVersionedV1Sql)

      let targetStream = stream "counter-versioned-inline" :: Stream CounterEventStream
      first <-
        runStore $
          runCommandWithCatalogProjections
            defaultRunCommandOptions
            counterEventStream
            targetStream
            (Add 4)
            validated
            catalogInlineProjectionSet
      first `shouldSatisfy` \case
        Right (Right (ProjectionCommandApplied result)) -> result ^. #eventsAppended == 1
        _ -> False
      Right [101] <- runStore $ Store.runTransaction (Tx.statement () catalogInlineAmountsStmt)

      Right () <- runStore $ Store.runTransaction (Tx.sql promoteCatalogInlineV2Sql)
      second <-
        runStore $
          runCommandWithCatalogProjections
            defaultRunCommandOptions
            counterEventStream
            targetStream
            (Add 5)
            validated
            catalogInlineProjectionSet
      second `shouldSatisfy` \case
        Right (Right (ProjectionCommandApplied result)) -> result ^. #eventsAppended == 1
        _ -> False
      Right [202] <- runStore $ Store.runTransaction (Tx.statement () catalogInlineAmountsStmt)

      missing <-
        runStore $
          runCommandWithCatalogProjections
            defaultRunCommandOptions
            counterEventStream
            targetStream
            (Add 6)
            v1Only
            catalogInlineProjectionSet
      missing
        `shouldBe` Right
          ( Right
              ( ProjectionCommandServingRevisionUnavailable
                  catalogInlineGroupId
                  catalogInlineRevisionV2Id
              )
          )
      Right recorded <-
        runStore $
          Store.readStreamForward (StreamName "counter-versioned-inline") (StreamVersion 0) 10
      Vector.length recorded `shouldBe` 2
      Right [202] <- runStore $ Store.runTransaction (Tx.statement () catalogInlineAmountsStmt)
      pure ()

  describe "Keiro" $ do
    it "exposes the package metadata version" $
      KeiroRoot.version `shouldBe` Text.pack (showVersion Package.version)

    it "keeps package metadata as the only version authority" $ do
      source <- TextIO.readFile "src/Keiro.hs"
      source `shouldSatisfy` Text.isInfixOf "showVersion Package.version"
      let isNumericVersionAssignment sourceLine =
            "version =" `Text.isInfixOf` sourceLine
              && Text.count "." sourceLine >= 3
              && Text.any isDigit sourceLine
      Text.lines source `shouldSatisfy` all (not . isNumericVersionAssignment)

  describe "Keiro.Telemetry metrics" $ do
    it "records instrument names and values through an SDK meter" $ do
      (exporter, ref) <- inMemoryMetricExporter
      (provider, _env) <-
        createMeterProvider
          emptyMaterializedResources
          defaultSdkMeterProviderOptions {metricExporter = Just exporter}
      meter <- getMeter provider Telemetry.keiroInstrumentationLibrary
      metrics <- Telemetry.newKeiroMetrics meter
      let h = Just metrics
      -- A counter (monotonic sum), a gauge (last value wins), a histogram.
      Telemetry.recordOutboxPublished h 3
      Telemetry.recordOutboxPublished h 2
      Telemetry.recordOutboxBacklog h 7
      Telemetry.recordInboxDuplicates h 1
      Telemetry.recordTimerFireLag h 12.5
      _ <- forceFlushMeterProvider provider Nothing
      exported <- readIORef ref
      let scalars = flattenScalarPoints exported
          hists = flattenHistogramPoints exported
      -- The counter accumulated 3 + 2 = 5.
      lookup "keiro.outbox.published" scalars `shouldBe` Just (IntNumber 5)
      -- The gauge holds its last recorded value.
      lookup "keiro.outbox.backlog" scalars `shouldBe` Just (IntNumber 7)
      -- The duplicate counter holds 1.
      lookup "keiro.inbox.duplicates" scalars `shouldBe` Just (IntNumber 1)
      -- The histogram saw one observation summing to 12.5.
      let lag = [(c, s) | (n, c, s) <- hists, n == "keiro.timer.fire.lag"]
      lag `shouldBe` [(1, 12.5)]
      -- Instruments we never recorded export no points.
      lookup "keiro.timer.stuck" scalars `shouldBe` Nothing

    it "records nothing through a Nothing handle" $ do
      (exporter, ref) <- inMemoryMetricExporter
      (provider, _env) <-
        createMeterProvider
          emptyMaterializedResources
          defaultSdkMeterProviderOptions {metricExporter = Just exporter}
      -- A Nothing handle is the no-op path: helpers must short-circuit.
      let h = Nothing
      Telemetry.recordOutboxPublished h 99
      Telemetry.recordOutboxBacklog h 99
      Telemetry.recordTimerFireLag h 99.0
      _ <- forceFlushMeterProvider provider Nothing
      exported <- readIORef ref
      flattenScalarPoints exported `shouldBe` []
      flattenHistogramPoints exported `shouldBe` []

  describe "Kiroku retry exhaustion observability" $ do
    it "dead-letters after the configured delivery bound, emits the metric, and advances" $ do
      (exporter, metricsRef) <- inMemoryMetricExporter
      (provider, _env) <-
        createMeterProvider
          emptyMaterializedResources
          defaultSdkMeterProviderOptions {metricExporter = Just exporter}
      meter <- getMeter provider Telemetry.keiroInstrumentationLibrary
      metrics <- Telemetry.newKeiroMetrics meter
      forwarded <- newIORef (0 :: Int)
      let observe _ = modifyIORef' forwarded (+ 1)
          installBridge settings =
            settings
              & #eventHandler
              .~ Just (Telemetry.kirokuEventBridge (Just metrics) observe)
      withFreshStoreWith fixture installBridge $ \store -> do
        total <- seedOrders store 1 2
        total `shouldBe` 2
        let subName = SubscriptionName "orders-retry-exhaustion"
            subConfig =
              ( KirokuSub.defaultSubscriptionConfig
                  subName
                  (Category (CategoryName "orders"))
                  (\_ -> pure KirokuSub.Continue)
              )
                { KirokuSub.retryPolicy = KirokuSub.RetryPolicy 2
                }
            pull label source = do
              result <- timeout 5_000_000 (Streamly.uncons source)
              case result of
                Just (Just itemAndRest) -> pure itemAndRest
                Just Nothing -> fail (label <> ": subscription ended early")
                Nothing -> fail (label <> ": timed out waiting for delivery")
            number item =
              parseEither
                (withObject "OrderPlaced" (.: "n"))
                (ackEvent item ^. #payload)
        (stream0, cancelStream) <- subscriptionAckStream store subConfig (either (error . show) id (KirokuStream.mkStreamBufferSize 4))
        ( do
            (first, stream1) <- pull "initial poison delivery" stream0
            ackAttempt first `shouldBe` 0
            number first `shouldBe` Right (0 :: Int)
            atomically $
              putTMVar
                (ackReply first)
                (KirokuSub.Retry (KirokuSub.RetryDelay 0))

            (retry, stream2) <- pull "poison redelivery" stream1
            ackAttempt retry `shouldBe` 1
            ackEvent retry ^. #eventId `shouldBe` ackEvent first ^. #eventId
            atomically $
              putTMVar
                (ackReply retry)
                (KirokuSub.Retry (KirokuSub.RetryDelay 0))

            (next, stream3) <- pull "event after exhausted poison" stream2
            ackAttempt next `shouldBe` 0
            number next `shouldBe` Right (1 :: Int)
            ackEvent next ^. #eventId `shouldNotBe` ackEvent first ^. #eventId
            atomically (putTMVar (ackReply next) KirokuSub.Stop)
            ended <- timeout 5_000_000 (Streamly.uncons stream3)
            case ended of
              Just Nothing -> pure ()
              Just (Just _) -> expectationFailure "subscription delivered after Stop"
              Nothing -> expectationFailure "subscription did not stop after the final acknowledgement"
          )
          `finally` cancelStream

        Right rows <-
          Store.runStoreIO store $
            Store.runTransaction $
              Tx.statement
                ("orders-retry-exhaustion", 0)
                KirokuSQL.readDeadLettersStmt
        case Vector.toList rows of
          [row] -> do
            row ^. #deadLetterReason
              `shouldBe` object
                [ "kind" Aeson..= ("max_attempts_exceeded" :: Text),
                  "attempts" Aeson..= (2 :: Int)
                ]
            row ^. #deadLetterReasonSummary `shouldBe` "max retry attempts exceeded (2)"
            row ^. #deadLetterAttemptCount `shouldBe` 2
          other -> expectationFailure ("expected one Kiroku dead letter, got " <> show (Vector.length rows) <> ": " <> show other)

        _ <- forceFlushMeterProvider provider Nothing
        exported <- readIORef metricsRef
        lookup "keiro.subscription.deadlettered" (flattenScalarPoints exported)
          `shouldBe` Just (IntNumber 1)
        readIORef forwarded >>= (`shouldSatisfy` (> 1))

  describe "Keiro.Stream" $ do
    it "wraps and unwraps kiroku stream names" $ do
      let orderStream = stream "order-123" :: Stream OrderStream
      Stream.streamName orderStream `shouldBe` StreamName "order-123"
      Stream.streamName (mapStreamName (\(StreamName name) -> StreamName (name <> "-archived")) orderStream)
        `shouldBe` StreamName "order-123-archived"

    it "validates categories, rejecting the dash boundary and reserved names" $ do
      fmap Stream.categoryText (Stream.category "incident" :: Either Stream.CategoryError (Stream.StreamCategory ()))
        `shouldBe` Right "incident"
      -- compound categories are camelCase; ':' (reserved for the wf: family) is also accepted
      fmap Stream.categoryText (Stream.category "hospitalSurge" :: Either Stream.CategoryError (Stream.StreamCategory ()))
        `shouldBe` Right "hospitalSurge"
      fmap Stream.categoryText (Stream.category "wf:fulfillment" :: Either Stream.CategoryError (Stream.StreamCategory ()))
        `shouldBe` Right "wf:fulfillment"
      (Stream.category "" :: Either Stream.CategoryError (Stream.StreamCategory ()))
        `shouldBe` Left Stream.CategoryEmpty
      (Stream.category "hospital-surge" :: Either Stream.CategoryError (Stream.StreamCategory ()))
        `shouldBe` Left (Stream.CategoryContainsSeparator "hospital-surge")
      (Stream.category "$all" :: Either Stream.CategoryError (Stream.StreamCategory ()))
        `shouldBe` Left (Stream.CategoryReserved "$all")
      (Stream.category "ord ers" :: Either Stream.CategoryError (Stream.StreamCategory ()))
        `shouldBe` Left (Stream.CategoryContainsIllegalChar ' ' "ord ers")
      (Stream.category "ord\ners" :: Either Stream.CategoryError (Stream.StreamCategory ()))
        `shouldBe` Left (Stream.CategoryContainsIllegalChar '\n' "ord\ners")

    it "builds entity streams that round-trip through kiroku's category rule" $ do
      let cat = Stream.categoryUnsafe "orders" :: Stream.StreamCategory OrderStream
      Stream.streamName (Stream.entityStream cat "1") `shouldBe` StreamName "orders-1"
      Stream.categoryName cat `shouldBe` CategoryName "orders"
      -- The category keiro reports equals kiroku's own parse of the produced
      -- name, even when the id segment itself contains a dash.
      Store.categoryName (Stream.streamName (Stream.entityStream cat "a-b-c"))
        `shouldBe` Stream.categoryName cat

    it "entityStreamId renders ids via StreamIdSegment (Text and String)" $ do
      let cat = Stream.categoryUnsafe "orders" :: Stream.StreamCategory OrderStream
      Stream.streamName (Stream.entityStreamId cat ("o-1" :: Text)) `shouldBe` StreamName "orders-o-1"
      Stream.streamName (Stream.entityStreamId cat ("o-1" :: String)) `shouldBe` StreamName "orders-o-1"

    it "rejects blank entity stream id segments" $ do
      let cat = Stream.categoryUnsafe "orders" :: Stream.StreamCategory OrderStream
      evaluate (Stream.streamName (Stream.entityStream cat "")) `shouldThrow` anyErrorCall
      evaluate (Stream.streamName (Stream.entityStream cat "   ")) `shouldThrow` anyErrorCall

  describe "Keiro.DeadLetter" $ around (withFreshStore fixture) $ do
    it "records a dispatch dead letter idempotently" $ \storeHandle -> do
      let deadLetter =
            DispatchDeadLetter
              { dispatcherKind = DispatcherProcessManager,
                dispatcherName = "orders-pm",
                correlationId = "order-42",
                sourceEventId = EventId sampleUuid,
                sourceGlobalPosition = GlobalPosition 17,
                emitIndex = 0,
                targetStreamName = StreamName "orders-42",
                errorClass = "command_rejected",
                errorDetail = Text.replicate 1100 "x",
                attemptCount = 2
              }
      Right rows <-
        Store.runStoreIO storeHandle $ do
          recordDispatchDeadLetter deadLetter
          recordDispatchDeadLetter deadLetter
          listDispatchDeadLetters "orders-pm"
      case rows of
        [row] -> do
          row ^. #dispatcherKind `shouldBe` DispatcherProcessManager
          row ^. #dispatcherName `shouldBe` "orders-pm"
          row ^. #correlationId `shouldBe` "order-42"
          row ^. #sourceEventId `shouldBe` EventId sampleUuid
          row ^. #sourceGlobalPosition `shouldBe` GlobalPosition 17
          row ^. #emitIndex `shouldBe` 0
          row ^. #targetStreamName `shouldBe` StreamName "orders-42"
          row ^. #errorClass `shouldBe` "command_rejected"
          Text.length (row ^. #errorDetail) `shouldBe` 1024
          row ^. #attemptCount `shouldBe` 2
        other -> expectationFailure ("expected one idempotent dead-letter row, got " <> show other)

  describe "Keiro.Codec" $ do
    it "encodes current events with type tags and schema-version metadata" $ do
      encoded <- shouldBeRight (encodeForAppend orderCodec (OrderPlaced "order-123" 5))
      encoded ^. #eventType `shouldBe` EventType "OrderPlaced"
      encoded ^. #payload `shouldBe` object ["orderId" Aeson..= ("order-123" :: Text), "quantity" Aeson..= (5 :: Int)]
      extractSchemaVersion (recordedFrom encoded) `shouldBe` Right 2

    it "round-trips current events" $ do
      encoded <- shouldBeRight (encodeForAppend orderCodec (OrderPlaced "order-123" 5))
      decodeRecorded orderCodec (recordedFrom encoded) `shouldBe` Right (OrderPlaced "order-123" 5)

    it "decodes by the stored tag, not by payload shape (H1)" $ do
      let recorded =
            recordedFrom
              EventData
                { eventId = Nothing,
                  eventType = EventType "CounterAudited",
                  payload = object ["amount" Aeson..= (5 :: Int)],
                  metadata = Just (metadataForOrDie 1 Nothing),
                  causationId = Nothing,
                  correlationId = Nothing
                }
      decodeRecorded counterCodec recorded `shouldBe` Right (CounterAudited 5)

    it "runs upcasters in source-version order" $
      decodeRaw orderCodec (EventType "OrderPlaced") 1 (object ["orderId" Aeson..= ("order-123" :: Text), "qty" Aeson..= (5 :: Int)])
        `shouldBe` Right (OrderPlaced "order-123" 5)

    it "rejects gaps in upcaster chains" $
      decodeRaw gappyCodec (EventType "OrderPlaced") 1 (object ["orderId" Aeson..= ("order-123" :: Text), "qty" Aeson..= (5 :: Int)])
        `shouldBe` Left (GapInUpcasterChain 2 3)

    it "validates codec construction invariants" $ do
      fmap (const ()) (mkCodec (orderCodec {schemaVersion = 0})) `shouldBe` Left (CodecSchemaVersionInvalid 0)
      fmap (const ()) (mkCodec (orderCodec {eventTypes = EventType "OrderPlaced" :| [EventType "OrderPlaced"]}))
        `shouldBe` Left (CodecDuplicateEventTypes [EventType "OrderPlaced"])
      fmap (const ()) (mkCodec (orderCodec {schemaVersion = 3, upcasters = [(1, const upcastOrderPlacedV1), (1, const upcastOrderPlacedV1)]}))
        `shouldBe` Left (CodecDuplicateUpcasterSources [1])
      fmap (const ()) (mkCodec (orderCodec {schemaVersion = 3, upcasters = [(1, const upcastOrderPlacedV1)]}))
        `shouldBe` Left (CodecUpcasterChainIncomplete [2] 3)
      case mkCodec orderCodec of
        Right _ -> pure ()
        Left err -> expectationFailure ("expected orderCodec to validate, got " <> show err)

    it "rejects future-version, malformed metadata, and incomplete upcaster chains" $ do
      let v1Payload = object ["orderId" Aeson..= ("order-123" :: Text), "qty" Aeson..= (5 :: Int)]
          earlyEndCodec =
            orderCodec
              { schemaVersion = 4,
                upcasters = [(1, const upcastOrderPlacedV1), (2, const Right)]
              }
      decodeRaw orderCodec (EventType "OrderPlaced") 3 v1Payload
        `shouldBe` Left (VersionAhead 3 2)
      decodeRaw earlyEndCodec (EventType "OrderPlaced") 1 v1Payload
        `shouldBe` Left (IncompleteUpcasterChain 3 4)

      let malformedStamp =
            recordedFrom
              EventData
                { eventId = Nothing,
                  eventType = EventType "OrderPlaced",
                  payload = object ["orderId" Aeson..= ("order-123" :: Text), "quantity" Aeson..= (5 :: Int)],
                  metadata = Just (object ["schemaVersion" Aeson..= ("2" :: Text)]),
                  causationId = Nothing,
                  correlationId = Nothing
                }
      extractSchemaVersion malformedStamp
        `shouldBe` Left (MalformedSchemaVersionStamp (Aeson.String "2"))
      fmap (const ()) (encodeForAppendWithMetadata orderCodec (Just (Aeson.String "x")) (OrderPlaced "order-123" 5))
        `shouldBe` Left (NonObjectCallerMetadata (Aeson.String "x"))

    it "rejects recorded events with unknown type tags" $ do
      let encoded =
            recordedFrom
              EventData
                { eventId = Nothing,
                  eventType = EventType "OrderCancelled",
                  payload = object ["orderId" Aeson..= ("order-123" :: Text)],
                  metadata = Just (metadataForOrDie 2 Nothing),
                  causationId = Nothing,
                  correlationId = Nothing
                }
      decodeRecorded orderCodec encoded
        `shouldBe` Left (UnknownEventType (EventType "OrderCancelled") [EventType "OrderPlaced"])

  describe "Keiro.Codec.Structural" $ do
    let pairBinding :: StructuralBinding (Int, Bool) (Bool, Int)
        pairBinding =
          StructuralBinding
            { bindingToShape = \(amount, enabled) -> (enabled, amount),
              bindingFromShape = \(enabled, amount) -> (amount, enabled)
            }
        encodePairShape (enabled, amount) =
          object ["enabled" Aeson..= enabled, "amount" Aeson..= amount]
        decodePairShape value =
          case parseEither (withObject "PairShape" $ \objectValue -> (,) <$> objectValue .: "enabled" <*> objectValue .: "amount") value of
            Left err -> Left (Text.pack err)
            Right shape -> Right shape

    it "checks both total binding laws" $ do
      bindingDomainRoundTrip pairBinding (7, True) `shouldBe` True
      bindingShapeRoundTrip pairBinding (False, 9) `shouldBe` True

    it "delegates encoding to the generated shape codec" $
      encodeViaBinding pairBinding encodePairShape (7, True)
        `shouldBe` object ["enabled" Aeson..= True, "amount" Aeson..= (7 :: Int)]

    it "propagates only shape decode failures before total construction" $ do
      let encoded = object ["enabled" Aeson..= False, "amount" Aeson..= (9 :: Int)]
      decodeViaBinding pairBinding decodePairShape encoded `shouldBe` Right (9, False)
      decodeViaBinding pairBinding (const (Left "shape-error")) Aeson.Null
        `shouldBe` Left "shape-error"

  describe "Keiro.Codec.Nominal" $ do
    let swappedBinding :: NominalBinding (Int, Bool) (Bool, Int)
        swappedBinding =
          NominalBinding
            { nominalToRepresentation = \(amount, enabled) -> (enabled, amount),
              nominalFromRepresentation = \(enabled, amount) -> (amount, enabled)
            }
        fixtures =
          NominalFixtureCases
            ( NominalFixture "enabled" (object ["enabled" Aeson..= True, "amount" Aeson..= (7 :: Int)]) (7, True)
                :| [NominalFixture "disabled" (object ["enabled" Aeson..= False, "amount" Aeson..= (9 :: Int)]) (9, False)]
            )

    it "checks both total nominal binding laws" $ do
      nominalDomainRoundTrip swappedBinding (7, True) `shouldBe` True
      nominalRepresentationRoundTrip swappedBinding (False, 9) `shouldBe` True

    it "retains labelled expected-wire fixtures" $
      nominalFixtureCases fixtures
        `shouldBe` ( NominalFixture "enabled" (object ["enabled" Aeson..= True, "amount" Aeson..= (7 :: Int)]) (7, True)
                       :| [NominalFixture "disabled" (object ["enabled" Aeson..= False, "amount" Aeson..= (9 :: Int)]) (9, False)]
                   )

  describe "Keiro.EventStream" $ do
    it "constructs an author-facing EventStream contract" $ do
      let contract =
            EventStream
              { transducer = emptyTransducer,
                initialState = Idle,
                initialRegisters = RNil,
                eventCodec = orderCodec,
                resolveStreamName = \s -> Stream.streamName s,
                snapshotPolicy = Never,
                stateCodec = Nothing
              }
          typedStream = stream "order-123" :: Stream (EventStream () '[] OrderState OrderCommand OrderEvent)
      contract ^. #initialState `shouldBe` Idle
      (contract ^. #resolveStreamName) typedStream `shouldBe` StreamName "order-123"

    it "evaluates snapshot policies with explicit terminality" $ do
      shouldSnapshot (Every 2) NotTerminal () (StreamVersion 0) `shouldBe` False
      shouldSnapshot (Every 2) NotTerminal () (StreamVersion 2) `shouldBe` True
      shouldSnapshot OnTerminal Terminal () (StreamVersion 1) `shouldBe` True
      shouldSnapshot OnTerminal NotTerminal () (StreamVersion 1) `shouldBe` False
      shouldSnapshot (Custom (\terminality _ _ -> terminality == Terminal)) Terminal () (StreamVersion 1)
        `shouldBe` True
      shouldSnapshot (Custom (\terminality _ _ -> terminality == Terminal)) NotTerminal () (StreamVersion 1)
        `shouldBe` False
      shouldSnapshotSpan (Every 3) NotTerminal () (StreamVersion 2) (StreamVersion 4)
        `shouldBe` True
      shouldSnapshotSpan (Every 3) NotTerminal () (StreamVersion 4) (StreamVersion 5)
        `shouldBe` False

    it "rejects snapshot policies without a state codec" $ do
      let contract :: CounterEventStream
          contract = counterEventStreamDef {snapshotPolicy = Every 10, stateCodec = Nothing}
      fmap (const ()) (mkEventStream "snapshotless" contract)
        `shouldBe` Left [EventStreamWarning "snapshotless" "snapshotPolicy is set but stateCodec is Nothing; snapshots would never be written"]

  describe "EventStream replay-safety (validateEventStream)" $ do
    it "every production-intent stream validates clean" $
      concat
        [ validateEventStream "counter" counterEventStreamDef,
          validateEventStream "counter-no-op" noOpCounterEventStreamDef,
          validateEventStream "counter-multi" multiCounterEventStreamDef,
          validateEventStream "counter-ambiguous" ambiguousCounterEventStreamDef,
          validateEventStream "snapshot-counter" snapshotCounterEventStreamDef,
          validateEventStream "snapshot-counter-multi" multiSnapshotCounterEventStreamDef,
          validateEventStream "snapshot-counter-guarded" guardedSnapshotCounterEventStreamDef,
          validateEventStream "pm-snapshot-counter" pmSnapshotCounterEventStreamDef,
          validateEventStream "rejecting-counter" rejectingEventStreamDef
        ]
        `shouldBe` []

  describe "mkEventStream" $ do
    it "rejects duplicate upcaster sources at the stream boundary" $ do
      let duplicateCodec =
            counterCodec
              { schemaVersion = 3,
                upcasters = [(1, const Right), (1, const Right)]
              }
          duplicateStream = counterEventStreamDef {eventCodec = duplicateCodec}
      case mkEventStream "duplicate-codec" duplicateStream of
        Left warnings -> do
          map eswStreamLabel warnings `shouldSatisfy` all (== "duplicate-codec")
          map eswReason warnings `shouldSatisfy` any (Text.isInfixOf "duplicate upcaster source version(s): 1")
        Right _ -> expectationFailure "expected mkEventStream to reject duplicate upcaster sources"

    it "rejects a missing upcaster rung at the stream boundary" $ do
      let incompleteCodec =
            counterCodec
              { schemaVersion = 3,
                upcasters = [(2, const Right)]
              }
          incompleteStream = counterEventStreamDef {eventCodec = incompleteCodec}
      case mkEventStream "incomplete-codec" incompleteStream of
        Left warnings -> do
          map eswStreamLabel warnings `shouldSatisfy` all (== "incomplete-codec")
          map eswReason warnings `shouldSatisfy` any (Text.isInfixOf "missing upcaster source version(s): 1")
        Right _ -> expectationFailure "expected mkEventStream to reject an incomplete upcaster chain"

    it "includes the stream label when throwing for an invalid codec" $ do
      let incompleteCodec =
            counterCodec
              { schemaVersion = 3,
                upcasters = [(2, const Right)]
              }
          incompleteStream = counterEventStreamDef {eventCodec = incompleteCodec}
      result <- try @ErrorCall (evaluate (mkEventStreamOrThrow "throwing-incomplete-codec" incompleteStream))
      case result of
        Left err -> do
          displayException err `shouldSatisfy` isInfixOf "throwing-incomplete-codec"
          displayException err `shouldSatisfy` isInfixOf "missing upcaster source version(s): 1"
        Right _ -> expectationFailure "expected mkEventStreamOrThrow to reject an incomplete upcaster chain"

    it "keeps invalid codecs available through the unchecked escape hatch" $ do
      let duplicateCodec =
            counterCodec
              { schemaVersion = 3,
                upcasters = [(1, const Right), (1, const Right)]
              }
          incompleteCodec =
            counterCodec
              { schemaVersion = 3,
                upcasters = [(2, const Right)]
              }
      _ <- evaluate (mkEventStreamUnchecked counterEventStreamDef {eventCodec = duplicateCodec})
      _ <- evaluate (mkEventStreamUnchecked counterEventStreamDef {eventCodec = incompleteCodec})
      pure ()

    it "rejects a hidden-input stream by label" $ do
      let warns = validateEventStream "broken" brokenHiddenInputEventStream
      warns `shouldNotBe` []
      map eswStreamLabel warns `shouldSatisfy` all (== "broken")
      map eswReason warns `shouldSatisfy` any (Text.isInfixOf "hidden-input")
      case mkEventStream "broken" brokenHiddenInputEventStream of
        Left ws -> do
          map eswStreamLabel ws `shouldSatisfy` all (== "broken")
          map eswReason ws `shouldSatisfy` any (Text.isInfixOf "hidden-input")
        Right _ -> expectationFailure "expected mkEventStream to reject the hidden-input stream"

    it "rejects a head-unrecoverable multi-event stream" $
      expectValidationWarning
        "head-unrecoverable"
        "head-unrecoverable"
        headUnrecoverableEventStreamDef

    it "rejects replay inversion ambiguity" $
      expectValidationWarning
        "inversion-ambiguity"
        "inversion-ambiguity"
        inversionAmbiguousEventStreamDef

    it "rejects an unguarded command-field read" $
      expectValidationWarning
        "unguarded-input-read"
        "unguarded-input-read"
        unguardedInputReadEventStreamDef

    it "rejects a silent edge that writes registers" $ do
      Keiki.validateTransducer Keiki.defaultValidationOptions stateChangingEpsilonTransducer
        `shouldSatisfy` any isStateChangingEpsilon
      expectValidationWarning
        "state-changing-epsilon"
        "state-changing-epsilon"
        stateChangingEpsilonEventStreamDef

    it "rejects a silent edge that changes vertex" $ do
      Keiki.validateTransducer Keiki.defaultValidationOptions silentMoveTransducer
        `shouldSatisfy` any isStateChangingEpsilon
      expectValidationWarning
        "silent-move"
        "state-changing-epsilon"
        silentMoveEventStreamDef

    it "keeps replay-contract checks enabled when caller options weaken them" $ do
      case mkEventStreamWith
        Keiki.defaultValidationOptions {Keiki.checkStateChangingEpsilon = False}
        "silent-move-weakened"
        silentMoveEventStreamDef of
        Left warnings ->
          map eswReason warnings
            `shouldSatisfy` any (Text.isInfixOf "state-changing-epsilon")
        Right _ -> expectationFailure "expected the durable boundary to restore the state-changing-epsilon check"
      case mkEventStreamWith
        Keiki.defaultValidationOptions {Keiki.checkHeadRecoverability = False}
        "head-unrecoverable-weakened"
        headUnrecoverableEventStreamDef of
        Left warnings ->
          map eswReason warnings
            `shouldSatisfy` any (Text.isInfixOf "head-unrecoverable")
        Right _ -> expectationFailure "expected the durable boundary to restore the head-recoverability check"

    it "provides a loudly named unchecked escape hatch" $ do
      _ <- evaluate (mkEventStreamUnchecked silentMoveEventStreamDef)
      pure ()

    it "accepts every production-intent stream" $ do
      let expectAccepted label eventStream =
            case mkEventStream label eventStream of
              Right _ -> pure ()
              Left ws -> expectationFailure ("expected mkEventStream to accept " <> Text.unpack label <> ", got " <> show ws)
      expectAccepted "counter" counterEventStreamDef
      expectAccepted "counter-no-op" noOpCounterEventStreamDef
      expectAccepted "counter-multi" multiCounterEventStreamDef
      expectAccepted "counter-ambiguous" ambiguousCounterEventStreamDef
      expectAccepted "snapshot-counter" snapshotCounterEventStreamDef
      expectAccepted "snapshot-counter-multi" multiSnapshotCounterEventStreamDef
      expectAccepted "snapshot-counter-guarded" guardedSnapshotCounterEventStreamDef
      expectAccepted "pm-snapshot-counter" pmSnapshotCounterEventStreamDef
      expectAccepted "rejecting-counter" rejectingEventStreamDef

    it "rejects a snapshot codec whose initial register file contains an uninitialized slot" $ do
      case mkEventStream "uninitialized-snapshot" uninitializedSnapshotEventStreamDef of
        Left warns -> do
          map eswStreamLabel warns `shouldSatisfy` all (== "uninitialized-snapshot")
          map eswReason warns `shouldSatisfy` any (Text.isInfixOf "cannot encode the initial state/registers")
          map eswReason warns `shouldSatisfy` any (Text.isInfixOf "uninit: neverWritten")
        Right _ -> expectationFailure "expected mkEventStream to reject an uninitialized snapshot register"

    it "accepts the same snapshot stream when every initial register is initialized" $ do
      case mkEventStream "initialized-snapshot" initializedSnapshotEventStreamDef of
        Right _ -> pure ()
        Left warns -> expectationFailure ("expected initialized snapshot registers to validate, got " <> show warns)

    it "rejects a bare EventStream at runCommand (compile-time)" $ do
      (exitCode, _stdout, stderr) <-
        readProcessWithExitCode
          "cabal"
          [ "exec",
            "ghc",
            "--",
            "-fno-code",
            "-package",
            "keiro-" <> showVersion Package.version,
            "test/ReplaySafetyTypeProbe.hs"
          ]
          ""
      exitCode `shouldSatisfy` (/= ExitSuccess)
      stderr `shouldSatisfy` ("ValidatedEventStream" `isInfixOf`)

  describe "Keiro.Command" $ around (withFreshStore fixture) $ do
    describe "typed domain command outcomes" $ do
      it "returns the exact ordered accepted batch and compatibility result" $ \storeHandle -> do
        let target = stream "domain-command-accepted" :: Stream CounterEventStream
        commandResult <-
          Store.runStoreIO storeHandle $
            runDomainCommand defaultRunCommandOptions multiCounterDomainHandler target (Add 4)
        case commandResult of
          Right (Right outcome@DomainCommandOutcome {decision = DomainAccepted events, result}) -> do
            events `shouldBe` (CounterAdded 4 :| [CounterAudited 4])
            result ^. #streamVersion `shouldBe` StreamVersion 2
            result ^. #eventsAppended `shouldBe` 2
            forgetDomainDecision outcome `shouldBe` result
          other -> expectationFailure ("expected typed accepted command, got " <> show other)
        Right recorded <-
          Store.runStoreIO storeHandle $
            Store.readStreamForward (StreamName "domain-command-accepted") (StreamVersion 0) 10
        traverse (decodeRecorded counterCodec) (Vector.toList recorded)
          `shouldBe` Right [CounterAdded 4, CounterAudited 4]

      it "attributes sibling silent edges and returns typed rejection and no-op" $ \storeHandle -> do
        let rejectionTarget = stream "domain-command-rejected" :: Stream SilentChoiceEventStream
            noOpTarget = stream "domain-command-no-op" :: Stream SilentChoiceEventStream
        rejectionResult <-
          Store.runStoreIO storeHandle $
            runDomainCommand defaultRunCommandOptions silentChoiceDomainHandler rejectionTarget RejectSilently
        case rejectionResult of
          Right (Right outcome@DomainCommandOutcome {decision = DomainRejected reason, result}) -> do
            reason `shouldBe` "edge-0: rejected"
            result ^. #eventsAppended `shouldBe` 0
            result ^. #streamVersion `shouldBe` StreamVersion 0
            result ^. #globalPosition `shouldBe` Nothing
            forgetDomainDecision outcome `shouldBe` result
          other -> expectationFailure ("expected typed domain rejection, got " <> show other)
        noOpResult <-
          Store.runStoreIO storeHandle $
            runDomainCommand defaultRunCommandOptions silentChoiceDomainHandler noOpTarget NoOpSilently
        case noOpResult of
          Right (Right outcome@DomainCommandOutcome {decision = DomainNoOp explanation, result}) -> do
            explanation `shouldBe` "edge-1: already complete"
            result ^. #eventsAppended `shouldBe` 0
            result ^. #streamVersion `shouldBe` StreamVersion 0
            result ^. #globalPosition `shouldBe` Nothing
            forgetDomainDecision outcome `shouldBe` result
          other -> expectationFailure ("expected typed domain no-op, got " <> show other)
        Right rejectedEvents <-
          Store.runStoreIO storeHandle $
            Store.readStreamForward (StreamName "domain-command-rejected") (StreamVersion 0) 10
        Right noOpEvents <-
          Store.runStoreIO storeHandle $
            Store.readStreamForward (StreamName "domain-command-no-op") (StreamVersion 0) 10
        rejectedEvents `shouldBe` Vector.empty
        noOpEvents `shouldBe` Vector.empty

      it "keeps unmatched and ambiguous selection failures as CommandError" $ \storeHandle -> do
        let unmatchedTarget = stream "domain-command-unmatched" :: Stream SilentChoiceEventStream
            ambiguousTarget = stream "domain-command-ambiguous" :: Stream CounterEventStream
        unmatched <-
          Store.runStoreIO storeHandle $
            runDomainCommand defaultRunCommandOptions silentChoiceDomainHandler unmatchedTarget UnmatchedSilently
        ambiguous <-
          Store.runStoreIO storeHandle $
            runDomainCommand defaultRunCommandOptions ambiguousCounterDomainHandler ambiguousTarget (Add 1)
        unmatched `shouldBe` Right (Left CommandRejected)
        ambiguous `shouldBe` Right (Left (CommandAmbiguous [0, 1]))

      it "retains validated rejection of state-changing silent edges" $ \_ -> do
        case mkEventStream "domain-state-changing-epsilon" stateChangingEpsilonEventStreamDef of
          Left warnings ->
            map eswReason warnings
              `shouldSatisfy` any (Text.isInfixOf "state-changing-epsilon")
          Right _ -> expectationFailure "expected validation to reject a state-changing silent edge"

      it "runs SQL once with the exact accepted event pairs" $ \_ ->
        withFreshResourceStore fixture $ \(_storeHandle, StoreRunner runner) -> do
          let target = stream "domain-command-sql-accepted" :: Stream CounterEventStream
          outcome <-
            runner $
              runDomainCommandWithSqlEvents
                defaultRunCommandOptions
                multiCounterDomainHandler
                target
                (Add 6)
                (\pairs _appendResult -> pure (Prelude.fst <$> pairs))
          case outcome of
            Right
              ( Right
                  ( DomainCommandOutcome {decision = DomainAccepted events, result},
                    Just callbackEvents
                    )
                ) -> do
                events `shouldBe` (CounterAdded 6 :| [CounterAudited 6])
                callbackEvents `shouldBe` NonEmpty.toList events
                result ^. #eventsAppended `shouldBe` 2
            other -> expectationFailure ("expected accepted SQL domain command, got " <> show other)

      it "skips SQL callbacks and inline projections for rejection and no-op" $ \_ ->
        withFreshResourceStore fixture $ \(_storeHandle, StoreRunner runner) -> do
          let rejectionTarget = stream "domain-command-sql-rejected" :: Stream SilentChoiceEventStream
              noOpTarget = stream "domain-command-projection-no-op" :: Stream SilentChoiceEventStream
              callback _ _ = error "silent domain decision invoked SQL callback" :: Tx.Transaction Text
              projection =
                InlineProjection
                  { name = "silent-domain-bomb",
                    apply = \_ _ -> error "silent domain decision invoked projection"
                  }
          rejected <-
            runner $
              runDomainCommandWithSqlEvents
                defaultRunCommandOptions
                silentChoiceDomainHandler
                rejectionTarget
                RejectSilently
                callback
          case rejected of
            Right (Right (DomainCommandOutcome {decision = DomainRejected reason}, Nothing)) ->
              reason `shouldBe` "edge-0: rejected"
            other -> expectationFailure ("expected silent SQL rejection, got " <> show other)
          noOp <-
            runner $
              runDomainCommandWithProjections
                defaultRunCommandOptions
                silentChoiceDomainHandler
                noOpTarget
                NoOpSilently
                [projection]
          case noOp of
            Right (Right DomainCommandOutcome {decision = DomainNoOp explanation, result}) -> do
              explanation `shouldBe` "edge-1: already complete"
              result ^. #eventsAppended `shouldBe` 0
            other -> expectationFailure ("expected silent projection no-op, got " <> show other)

      it "applies inline projections atomically for accepted domain events" $ \_ ->
        withFreshResourceStore fixture $ \(storeHandle, StoreRunner runner) -> do
          Right () <-
            Store.runStoreIO storeHandle $
              initializeRegisteredReadModel counterReadModel initializeCounterReadModelTable
          let target = stream "domain-command-projection-accepted" :: Stream CounterEventStream
          outcome <-
            runner $
              runDomainCommandWithProjections
                defaultRunCommandOptions
                multiCounterDomainHandler
                target
                (Add 7)
                [counterInlineProjection]
          case outcome of
            Right (Right DomainCommandOutcome {decision = DomainAccepted events}) ->
              events `shouldBe` (CounterAdded 7 :| [CounterAudited 7])
            other -> expectationFailure ("expected accepted projected domain command, got " <> show other)
          projected <-
            Store.runStoreIO storeHandle $
              runQuery Nothing counterReadModel "inline"
          projected `shouldBe` Right (Right 7)

      it "preserves catalog outcomes while skipping catalog SQL for silent decisions" $ \_ ->
        withFreshResourceStore fixture $ \(_storeHandle, StoreRunner runner) -> do
          validated <-
            case validateProjectionCatalog catalogInlineProjectionCatalog of
              Failure diagnostics ->
                expectationFailure ("catalog fixture failed validation: " <> show diagnostics)
                  >> error "unreachable"
              Success value -> pure value
          Right () <- runner $ Store.runTransaction (Tx.sql catalogInlineFixtureSql)
          Right (Right _) <- runner $ Rebuild.registerProjectionCatalog validated
          let target = stream "domain-command-catalog-rejected" :: Stream SilentChoiceEventStream
          outcome <-
            runner $
              runDomainCommandWithCatalogProjections
                defaultRunCommandOptions
                silentChoiceDomainHandler
                target
                RejectSilently
                validated
                catalogInlineProjectionSet
          case outcome of
            Right (Right (DomainProjectionCommandApplied DomainCommandOutcome {decision = DomainRejected reason})) ->
              reason `shouldBe` "edge-0: rejected"
            other -> expectationFailure ("expected applied silent catalog decision, got " <> show other)
          Right 0 <- runner $ Store.runTransaction (Tx.statement () catalogInlineCountStmt)
          let acceptedTarget = stream "domain-command-catalog-accepted" :: Stream CounterEventStream
          accepted <-
            runner $
              runDomainCommandWithCatalogProjections
                defaultRunCommandOptions
                multiCounterDomainHandler
                acceptedTarget
                (Add 5)
                validated
                catalogInlineProjectionSet
          case accepted of
            Right (Right (DomainProjectionCommandApplied DomainCommandOutcome {decision = DomainAccepted events})) ->
              events `shouldBe` (CounterAdded 5 :| [CounterAudited 5])
            other -> expectationFailure ("expected applied accepted catalog decision, got " <> show other)
          Right 2 <- runner $ Store.runTransaction (Tx.statement () catalogInlineCountStmt)
          Right (Right _) <-
            runner $
              Rebuild.beginGroupRebuild
                validated
                catalogInlineGroupId
                Rebuild.RebuildRequest
                  { rebuildRunId = catalogInlineRunId,
                    requestedBy = "keiro-test",
                    requestReason = "typed domain catalog fence proof",
                    replayFrom = GlobalPosition 0
                  }
          let fencedTarget = stream "domain-command-catalog-fenced" :: Stream CounterEventStream
          fenced <-
            runner $
              runDomainCommandWithCatalogProjections
                defaultRunCommandOptions
                multiCounterDomainHandler
                fencedTarget
                (Add 8)
                validated
                catalogInlineProjectionSet
          fenced
            `shouldBe` Right (Right (DomainProjectionCommandFenced catalogInlineGroupId catalogInlineRunId))
          Right recorded <-
            runner $
              Store.readStreamForward (StreamName "domain-command-catalog-fenced") (StreamVersion 0) 10
          recorded `shouldBe` Vector.empty
          pure ()

      it "discards an accepted conflict attempt and returns the rehydrated silent decision" $ \_ ->
        withFreshResourceStore fixture $ \(storeHandle, StoreRunner runner) -> do
          conflictInserted <- newIORef False
          let target = stream "domain-command-conflict-final-no-op" :: Stream RetryDecisionEventStream
              targetStreamName = StreamName "domain-command-conflict-final-no-op"
              insertConflict = do
                shouldInsert <- atomicModifyIORef' conflictInserted $ \inserted -> (True, not inserted)
                when shouldInsert $ do
                  encoded <- shouldBeRight (encodeForAppend counterCodec (CounterAdded 9))
                  appended <-
                    Store.runStoreIO storeHandle $
                      Store.appendToStream targetStreamName NoStream [encoded]
                  case appended of
                    Right _ -> pure ()
                    Left err -> expectationFailure ("failed to inject domain conflict: " <> show err)
              options =
                defaultRunCommandOptions
                  & #beforeAppend
                  .~ insertConflict
                  & #retryBackoffMicros
                  .~ 0
              callback _ _ = error "stale accepted decision invoked SQL callback" :: Tx.Transaction Text
          outcome <-
            runner $
              runDomainCommandWithSqlEvents
                options
                retryDecisionDomainHandler
                target
                (Add 1)
                callback
          case outcome of
            Right (Right (DomainCommandOutcome {decision = DomainNoOp explanation, result}, Nothing)) -> do
              explanation `shouldBe` "already drained"
              result ^. #streamVersion `shouldBe` StreamVersion 1
              result ^. #eventsAppended `shouldBe` 0
            other -> expectationFailure ("expected rehydrated no-op decision, got " <> show other)
          readIORef conflictInserted `shouldReturn` True
          Right recorded <-
            Store.runStoreIO storeHandle $
              Store.readStreamForward targetStreamName (StreamVersion 0) 10
          traverse (decodeRecorded counterCodec) (Vector.toList recorded)
            `shouldBe` Right [CounterAdded 9]

      it "records only bounded decision classes on successful spans and metrics" $ \storeHandle -> do
        (processor, spansRef) <- inMemoryListExporter
        tracerProvider <- createTracerProvider [processor] emptyTracerProviderOptions
        (metricExporter, metricsRef) <- inMemoryMetricExporter
        (meterProvider, _env) <-
          createMeterProvider
            emptyMaterializedResources
            defaultSdkMeterProviderOptions {metricExporter = Just metricExporter}
        meter <- getMeter meterProvider Telemetry.keiroInstrumentationLibrary
        keiroMetrics <- Telemetry.newKeiroMetrics meter
        let tracer = makeTracer tracerProvider "keiro-test" tracerOptions
            options =
              defaultRunCommandOptions
                & #tracer
                ?~ tracer
                & #metrics
                ?~ keiroMetrics
        Right (Right _) <-
          Store.runStoreIO storeHandle $
            runDomainCommand options multiCounterDomainHandler (stream "domain-telemetry-accepted") (Add 1)
        Right (Right _) <-
          Store.runStoreIO storeHandle $
            runDomainCommand options silentChoiceDomainHandler (stream "domain-telemetry-rejected") RejectSilently
        Right (Right _) <-
          Store.runStoreIO storeHandle $
            runDomainCommand options silentChoiceDomainHandler (stream "domain-telemetry-no-op") NoOpSilently
        _ <- shutdownTracerProvider tracerProvider Nothing
        _ <- forceFlushMeterProvider meterProvider Nothing
        spans <- traverse captureSpan =<< readIORef spansRef
        fmap (\sp -> textAttr (csAttributes sp) "keiro.command.decision") spans
          `shouldMatchList` [Just "accepted", Just "rejected", Just "no_op"]
        fmap csStatus spans `shouldSatisfy` all (== Unset)
        fmap (\sp -> textAttr (csAttributes sp) "error.type") spans
          `shouldSatisfy` all (== Nothing)
        exported <- readIORef metricsRef
        let decisionPoints =
              [ (textAttr attrs "keiro.command.decision", value)
              | (name, value, attrs) <- flattenScalarPointsWithAttributes exported,
                name == "keiro.command.decisions"
              ]
        decisionPoints
          `shouldMatchList` [ (Just "accepted", IntNumber 1),
                              (Just "rejected", IntNumber 1),
                              (Just "no_op", IntNumber 1)
                            ]

      it "keeps all five process-manager target outcomes distinguishable" $ \_ ->
        withFreshResourceStore fixture $ \(_storeHandle, StoreRunner runner) -> do
          let sourceEvent = recordedFromEventId (EventId sampleUuid) (CounterAdded 1)
              input =
                DomainDispatchInput
                  "five-outcomes"
                  [ CoordinatorAccept 3,
                    CoordinatorReject "private rejection",
                    CoordinatorNoOp "private no-op",
                    CoordinatorUnmatched
                  ]
          first <-
            runner $
              runDomainProcessManagerOnce
                defaultRunCommandOptions
                domainProcessManager
                sourceEvent
                input
          case first of
            Right (Right result) -> do
              result ^. #managerResult `shouldSatisfy` \case
                PMStateAppended {} -> True
                _ -> False
              case result ^. #commandResults of
                [ DomainPMCommandHandled DomainCommandOutcome {decision = DomainAccepted events},
                  DomainPMCommandHandled DomainCommandOutcome {decision = DomainRejected reason},
                  DomainPMCommandHandled DomainCommandOutcome {decision = DomainNoOp explanation},
                  DomainPMCommandFailed _ CommandRejected
                  ] -> do
                    events `shouldBe` (CounterAdded 3 :| [])
                    reason `shouldBe` "private rejection"
                    explanation `shouldBe` "private no-op"
                other -> expectationFailure ("expected four fresh domain PM outcomes, got " <> show other)
            other -> expectationFailure ("expected domain process-manager success, got " <> show other)
          second <-
            runner $
              runDomainProcessManagerOnce
                defaultRunCommandOptions
                domainProcessManager
                sourceEvent
                input
          case second of
            Right (Right result) -> do
              result ^. #managerResult `shouldSatisfy` \case
                PMStateDuplicate {} -> True
                _ -> False
              result ^. #commandResults `shouldSatisfy` \case
                [ DomainPMCommandDuplicate {},
                  DomainPMCommandHandled DomainCommandOutcome {decision = DomainRejected "private rejection"},
                  DomainPMCommandHandled DomainCommandOutcome {decision = DomainNoOp "private no-op"},
                  DomainPMCommandFailed _ CommandRejected
                  ] -> True
                _ -> False
            other -> expectationFailure ("expected domain process-manager redelivery, got " <> show other)

      it "keeps all five router target outcomes distinguishable" $ \_ ->
        withFreshResourceStore fixture $ \(_storeHandle, StoreRunner runner) -> do
          let sourceEvent = recordedFromEventId (EventId sampleUuid2) (CounterAdded 1)
              input =
                DomainDispatchInput
                  "five-outcomes"
                  [ CoordinatorAccept 4,
                    CoordinatorReject "router rejection",
                    CoordinatorNoOp "router no-op",
                    CoordinatorUnmatched
                  ]
          Right (DomainRouterResult first) <-
            runner $
              runDomainRouterOnce
                defaultRunCommandOptions
                domainRouter
                sourceEvent
                input
          case first of
            [ DomainPMCommandHandled DomainCommandOutcome {decision = DomainAccepted events},
              DomainPMCommandHandled DomainCommandOutcome {decision = DomainRejected reason},
              DomainPMCommandHandled DomainCommandOutcome {decision = DomainNoOp explanation},
              DomainPMCommandFailed _ CommandRejected
              ] -> do
                events `shouldBe` (CounterAdded 4 :| [])
                reason `shouldBe` "router rejection"
                explanation `shouldBe` "router no-op"
            other -> expectationFailure ("expected four fresh domain router outcomes, got " <> show other)
          Right (DomainRouterResult second) <-
            runner $
              runDomainRouterOnce
                defaultRunCommandOptions
                domainRouter
                sourceEvent
                input
          second `shouldSatisfy` \case
            [ DomainPMCommandDuplicate {},
              DomainPMCommandHandled DomainCommandOutcome {decision = DomainRejected "router rejection"},
              DomainPMCommandHandled DomainCommandOutcome {decision = DomainNoOp "router no-op"},
              DomainPMCommandFailed _ CommandRejected
              ] -> True
            _ -> False

      it "acks domain rejection and no-op in coordinator workers without leaking payloads" $ \_ ->
        withFreshResourceStore fixture $ \(_storeHandle, StoreRunner runner) -> do
          (exporter, metricsRef) <- inMemoryMetricExporter
          (provider, _env) <-
            createMeterProvider
              emptyMaterializedResources
              defaultSdkMeterProviderOptions {metricExporter = Just exporter}
          meter <- getMeter provider Telemetry.keiroInstrumentationLibrary
          keiroMetrics <- Telemetry.newKeiroMetrics meter
          processManagerDecisions <- newIORef []
          routerDecisions <- newIORef []
          let rejectionPayload = "pm-private-rejection-payload"
              noOpPayload = "router-private-no-op-payload"
              processManagerSource = recordedFromEventId (EventId sampleUuid3) (CounterAdded 1)
              routerSource = recordedFromEventId (EventId sampleUuid2) (CounterAdded 1)
              processManagerInput = DomainDispatchInput "worker-pm" [CoordinatorReject rejectionPayload, CoordinatorNoOp "pm no-op"]
              routerInput = DomainDispatchInput "worker-router" [CoordinatorReject "router rejection", CoordinatorNoOp noOpPayload]
              processManagerAdapter = inMemoryAdapter processManagerDecisions [(processManagerSource, processManagerInput)]
              routerAdapter = inMemoryAdapter routerDecisions [(routerSource, routerInput)]
              workerOptions = defaultWorkerOptions & #metrics ?~ keiroMetrics
              commandOptions = defaultRunCommandOptions & #metrics ?~ keiroMetrics
          Right () <-
            runner $
              runDomainProcessManagerWorkerWith
                workerOptions
                commandOptions
                domainProcessManager
                processManagerAdapter
                Just
          Right () <-
            runner $
              runDomainRouterWorkerWith
                workerOptions
                commandOptions
                domainRouter
                routerAdapter
                Just
          readIORef processManagerDecisions `shouldReturn` [AckOk]
          readIORef routerDecisions `shouldReturn` [AckOk]
          Right processManagerDeadLetters <- runner (listDispatchDeadLetters "domain-pm")
          Right routerDeadLetters <- runner (listDispatchDeadLetters "domain-router")
          processManagerDeadLetters `shouldBe` []
          routerDeadLetters `shouldBe` []
          _ <- forceFlushMeterProvider provider Nothing
          exported <- readIORef metricsRef
          lookup "keiro.dispatch.failed" (flattenScalarPoints exported) `shouldBe` Just (IntNumber 0)
          let rendered = Text.pack (show exported)
          Text.isInfixOf rejectionPayload rendered `shouldBe` False
          Text.isInfixOf noOpPayload rendered `shouldBe` False

    it "creates a stream and appends the first command event" $ \storeHandle -> do
      let target = stream "counter-command-create" :: Stream CounterEventStream
      result <-
        Store.runStoreIO storeHandle $
          runCommand defaultRunCommandOptions counterEventStream target (Add 2)
      case result of
        Right (Right commandResult) -> do
          commandResult ^. #streamVersion `shouldBe` StreamVersion 1
          commandResult ^. #eventsAppended `shouldBe` 1
          commandResult ^. #globalPosition `shouldSatisfy` isJust
        other -> expectationFailure ("expected successful command, got " <> show other)
      Right recorded <-
        Store.runStoreIO storeHandle $
          Store.readStreamForward (StreamName "counter-command-create") (StreamVersion 0) 10
      Vector.length recorded `shouldBe` 1
      traverse (decodeRecorded counterCodec) (Vector.toList recorded)
        `shouldBe` Right [CounterAdded 2]

    it "reports no global position for a no-op after prior events" $ \storeHandle -> do
      let target = stream "skip-command-no-op-position" :: Stream SkipEventStream
      Right (Right appended) <-
        Store.runStoreIO storeHandle $
          runCommand defaultRunCommandOptions skipEventStream target (SAdd 2)
      appended ^. #globalPosition `shouldSatisfy` isJust
      result <-
        Store.runStoreIO storeHandle $
          runCommand defaultRunCommandOptions skipEventStream target SSkip
      case result of
        Right (Right noOp) -> do
          noOp ^. #streamVersion `shouldBe` StreamVersion 1
          noOp ^. #eventsAppended `shouldBe` 0
          noOp ^. #globalPosition `shouldBe` Nothing
        other -> expectationFailure ("expected successful no-op command, got " <> show other)

    it "surfaces runtime edge ambiguity without appending" $ \storeHandle -> do
      (processor, spansRef) <- inMemoryListExporter
      provider <- createTracerProvider [processor] emptyTracerProviderOptions
      let tracer = makeTracer provider "keiro-test" tracerOptions
          target = stream "counter-command-ambiguous" :: Stream CounterEventStream
          options = defaultRunCommandOptions & #tracer ?~ tracer
      result <-
        Store.runStoreIO storeHandle $
          runCommand options ambiguousCounterEventStream target (Add 1)
      _ <- shutdownTracerProvider provider Nothing
      result `shouldBe` Right (Left (CommandAmbiguous [0, 1]))
      Right recorded <-
        Store.runStoreIO storeHandle $
          Store.readStreamForward (StreamName "counter-command-ambiguous") (StreamVersion 0) 10
      recorded `shouldBe` Vector.empty
      spans <- traverse captureSpan =<< readIORef spansRef
      case spans of
        [sp] -> textAttr (csAttributes sp) "error.type" `shouldBe` Just "command_ambiguous"
        other -> expectationFailure ("expected one span, got " <> show (length other))

    it "rehydrates prior events before appending a second command event" $ \storeHandle -> do
      let target = stream "counter-command-update" :: Stream CounterEventStream
      Right (Right _) <-
        Store.runStoreIO storeHandle $
          runCommand defaultRunCommandOptions counterEventStream target (Add 2)
      result <-
        Store.runStoreIO storeHandle $
          runCommand defaultRunCommandOptions counterEventStream target (Add 3)
      case result of
        Right (Right commandResult) ->
          commandResult ^. #streamVersion `shouldBe` StreamVersion 2
        other -> expectationFailure ("expected successful second command, got " <> show other)
      Right recorded <-
        Store.runStoreIO storeHandle $
          Store.readStreamForward (StreamName "counter-command-update") (StreamVersion 0) 10
      traverse (decodeRecorded counterCodec) (Vector.toList recorded)
        `shouldBe` Right [CounterAdded 2, CounterAdded 3]

    it "rejects hydration after truncation without a covering snapshot" $ \storeHandle -> do
      let target = stream "counter-truncated-uncovered" :: Stream CounterEventStream
          targetName = StreamName "counter-truncated-uncovered"
      Right (Right _) <-
        Store.runStoreIO storeHandle $
          runCommand defaultRunCommandOptions counterEventStream target (Add 1)
      Right (Right _) <-
        Store.runStoreIO storeHandle $
          runCommand defaultRunCommandOptions counterEventStream target (Add 2)
      Right (Right _) <-
        Store.runStoreIO storeHandle $
          runCommand defaultRunCommandOptions counterEventStream target (Add 3)
      Right (Just _) <-
        Store.runStoreIO storeHandle $
          Store.setStreamTruncateBefore targetName (StreamVersion 3)
      result <-
        Store.runStoreIO storeHandle $
          runCommand defaultRunCommandOptions counterEventStream target (Add 4)
      case result of
        Right (Left (HydrationGapDetected expected observed)) -> do
          expected `shouldBe` StreamVersion 1
          observed `shouldBe` StreamVersion 3
        other -> expectationFailure ("expected HydrationGapDetected, got " <> show other)

    it "rejects hydration when truncation lands inside a command batch" $ \storeHandle -> do
      let target = stream "counter-truncated-mid-batch" :: Stream CounterEventStream
          targetName = StreamName "counter-truncated-mid-batch"
      Right (Right _) <-
        Store.runStoreIO storeHandle $
          runCommand defaultRunCommandOptions multiCounterEventStream target (Add 1)
      Right (Just _) <-
        Store.runStoreIO storeHandle $
          Store.setStreamTruncateBefore targetName (StreamVersion 2)
      result <-
        Store.runStoreIO storeHandle $
          runCommand defaultRunCommandOptions multiCounterEventStream target (Add 2)
      case result of
        Right (Left (HydrationGapDetected expected observed)) -> do
          expected `shouldBe` StreamVersion 1
          observed `shouldBe` StreamVersion 2
        other -> expectationFailure ("expected HydrationGapDetected, got " <> show other)

    it "hydrates normally after truncation covered by a snapshot" $ \storeHandle -> do
      let target = stream "counter-truncated-covered" :: Stream SnapshotCounterEventStream
          targetName = StreamName "counter-truncated-covered"
      Right (Right _) <-
        Store.runStoreIO storeHandle $
          runCommand defaultRunCommandOptions snapshotCounterEventStream target (Add 1)
      Right (Right _) <-
        Store.runStoreIO storeHandle $
          runCommand defaultRunCommandOptions snapshotCounterEventStream target (Add 2)
      Right (Just _) <-
        Store.runStoreIO storeHandle $
          Store.setStreamTruncateBefore targetName (StreamVersion 2)
      result <-
        Store.runStoreIO storeHandle $
          runCommand defaultRunCommandOptions snapshotCounterEventStream target (Add 3)
      case result of
        Right (Right commandResult) ->
          commandResult ^. #streamVersion `shouldBe` StreamVersion 3
        other -> expectationFailure ("expected snapshot-covered command success, got " <> show other)

    it "uses caller-supplied event ids for idempotent command batches" $ \storeHandle -> do
      let target = stream "counter-command-event-id" :: Stream CounterEventStream
          supplied = EventId sampleUuid2
          options = defaultRunCommandOptions & #eventIds .~ [supplied]
      result <-
        Store.runStoreIO storeHandle $
          runCommand options counterEventStream target (Add 7)
      case result of
        Right (Right commandResult) ->
          commandResult ^. #streamVersion `shouldBe` StreamVersion 1
        other -> expectationFailure ("expected successful command, got " <> show other)
      Right recorded <-
        Store.runStoreIO storeHandle $
          Store.readStreamForward (StreamName "counter-command-event-id") (StreamVersion 0) 10
      fmap (^. #eventId) (Vector.toList recorded) `shouldBe` [supplied]

    it "retries an optimistic conflict after rehydrating the winning event" $ \storeHandle -> do
      (processor, spansRef) <- inMemoryListExporter
      provider <- createTracerProvider [processor] emptyTracerProviderOptions
      let tracer = makeTracer provider "keiro-test" tracerOptions
      conflictInserted <- newIORef False
      let target = stream "counter-command-conflict" :: Stream CounterEventStream
          conflictStreamName = StreamName "counter-command-conflict"
          insertConflict = do
            shouldInsert <- atomicModifyIORef' conflictInserted $ \alreadyInserted ->
              if alreadyInserted
                then (True, False)
                else (True, True)
            when shouldInsert $ do
              encoded <- shouldBeRight (encodeForAppend counterCodec (CounterAdded 10))
              outcome <-
                Store.runStoreIO storeHandle $
                  Store.appendToStream conflictStreamName NoStream [encoded]
              case outcome of
                Right _ -> pure ()
                Left err -> expectationFailure ("failed to insert conflict event: " <> show err)
          options = defaultRunCommandOptions & #beforeAppend .~ insertConflict & #tracer ?~ tracer
      result <-
        Store.runStoreIO storeHandle $
          runCommand options counterEventStream target (Add 2)
      case result of
        Right (Right commandResult) -> do
          commandResult ^. #streamVersion `shouldBe` StreamVersion 2
          commandResult ^. #eventsAppended `shouldBe` 1
        other -> expectationFailure ("expected retry to succeed, got " <> show other)
      Right recorded <-
        Store.runStoreIO storeHandle $
          Store.readStreamForward conflictStreamName (StreamVersion 0) 10
      traverse (decodeRecorded counterCodec) (Vector.toList recorded)
        `shouldBe` Right [CounterAdded 10, CounterAdded 2]

      captured <- traverse captureSpan =<< readIORef spansRef
      length captured `shouldBe` 1
      forM_ captured $ \span -> forM_ (drop 1 (Vector.toList recorded)) $ \event ->
        assertCreationContext (csContext span) (event ^. #metadata)
      void (shutdownTracerProvider provider Nothing)

    it "reports true retry attempts and command conflict metrics when the retry budget is exhausted" $ \storeHandle -> do
      (exporter, metricsRef) <- inMemoryMetricExporter
      (provider, _env) <-
        createMeterProvider
          emptyMaterializedResources
          defaultSdkMeterProviderOptions {metricExporter = Just exporter}
      meter <- getMeter provider Telemetry.keiroInstrumentationLibrary
      keiroMetrics <- Telemetry.newKeiroMetrics meter
      let target = stream "counter-command-exhausted-conflict" :: Stream CounterEventStream
          conflictStreamName = StreamName "counter-command-exhausted-conflict"
          insertConflict = do
            encoded <- shouldBeRight (encodeForAppend counterCodec (CounterAdded 10))
            outcome <-
              Store.runStoreIO storeHandle $
                Store.appendToStream conflictStreamName AnyVersion [encoded]
            case outcome of
              Right _ -> pure ()
              Left err -> expectationFailure ("failed to insert conflict event: " <> show err)
          options =
            defaultRunCommandOptions
              & #beforeAppend
              .~ insertConflict
              & #retryLimit
              .~ 2
              & #retryBackoffMicros
              .~ 0
              & #metrics
              ?~ keiroMetrics
      result <-
        Store.runStoreIO storeHandle $
          runCommand options counterEventStream target (Add 2)
      case result of
        Right (Left (RetryExhausted attempts _)) ->
          attempts `shouldBe` 3
        other -> expectationFailure ("expected exhausted retry budget, got " <> show other)
      _ <- forceFlushMeterProvider provider Nothing
      exported <- readIORef metricsRef
      let scalars = flattenScalarPoints exported
      lookup "keiro.command.conflicts" scalars `shouldBe` Just (IntNumber 3)
      lookup "keiro.command.retries" scalars `shouldBe` Just (IntNumber 2)

    it "records the successful retry attempt on the command span" $ \storeHandle -> do
      (processor, spansRef) <- inMemoryListExporter
      provider <- createTracerProvider [processor] emptyTracerProviderOptions
      conflictInserted <- newIORef False
      let tracer = makeTracer provider "keiro-test" tracerOptions
          target = stream "counter-command-retry-span" :: Stream CounterEventStream
          conflictStreamName = StreamName "counter-command-retry-span"
          insertConflict = do
            shouldInsert <- atomicModifyIORef' conflictInserted $ \alreadyInserted ->
              if alreadyInserted
                then (True, False)
                else (True, True)
            when shouldInsert $ do
              encoded <- shouldBeRight (encodeForAppend counterCodec (CounterAdded 10))
              outcome <-
                Store.runStoreIO storeHandle $
                  Store.appendToStream conflictStreamName NoStream [encoded]
              case outcome of
                Right _ -> pure ()
                Left err -> expectationFailure ("failed to insert conflict event: " <> show err)
          options =
            defaultRunCommandOptions
              & #beforeAppend
              .~ insertConflict
              & #retryBackoffMicros
              .~ 0
              & #tracer
              ?~ tracer
      Right (Right _) <-
        Store.runStoreIO storeHandle $
          runCommand options counterEventStream target (Add 2)
      _ <- shutdownTracerProvider provider Nothing
      spans <- traverse captureSpan =<< readIORef spansRef
      case spans of
        [sp] ->
          case lookupAttribute (csAttributes sp) "keiro.retry.attempt" of
            Just (AttributeValue (IntAttribute n)) -> n `shouldBe` 2
            other -> expectationFailure ("expected retry attempt attribute 2, got " <> show other)
        other -> expectationFailure ("expected one span, got " <> show (length other))

    it "counts duplicate deterministic command events" $ \storeHandle -> do
      (exporter, metricsRef) <- inMemoryMetricExporter
      (provider, _env) <-
        createMeterProvider
          emptyMaterializedResources
          defaultSdkMeterProviderOptions {metricExporter = Just exporter}
      meter <- getMeter provider Telemetry.keiroInstrumentationLibrary
      keiroMetrics <- Telemetry.newKeiroMetrics meter
      let supplied = EventId sampleUuid3
          first = stream "counter-command-duplicate-a" :: Stream CounterEventStream
          second = stream "counter-command-duplicate-b" :: Stream CounterEventStream
          options =
            defaultRunCommandOptions
              & #eventIds
              .~ [supplied]
              & #metrics
              ?~ keiroMetrics
      Right (Right _) <-
        Store.runStoreIO storeHandle $
          runCommand options counterEventStream first (Add 1)
      result <-
        Store.runStoreIO storeHandle $
          runCommand options counterEventStream second (Add 2)
      case result of
        Right (Left (StoreFailed Store.DuplicateEvent {})) -> pure ()
        other -> expectationFailure ("expected duplicate event failure, got " <> show other)
      _ <- forceFlushMeterProvider provider Nothing
      exported <- readIORef metricsRef
      lookup "keiro.command.duplicates" (flattenScalarPoints exported) `shouldBe` Just (IntNumber 1)

    it "fails fast when a soft-deleted stream causes a conflict fixpoint" $ \storeHandle -> do
      (exporter, metricsRef) <- inMemoryMetricExporter
      (provider, _env) <-
        createMeterProvider
          emptyMaterializedResources
          defaultSdkMeterProviderOptions {metricExporter = Just exporter}
      meter <- getMeter provider Telemetry.keiroInstrumentationLibrary
      keiroMetrics <- Telemetry.newKeiroMetrics meter
      let target = stream "counter-command-soft-deleted" :: Stream CounterEventStream
          options =
            defaultRunCommandOptions
              & #retryBackoffMicros
              .~ 0
              & #metrics
              ?~ keiroMetrics
      Right (Right _) <-
        Store.runStoreIO storeHandle $
          runCommand options counterEventStream target (Add 1)
      Right (Just _) <-
        Store.runStoreIO storeHandle $
          Store.softDeleteStream (StreamName "counter-command-soft-deleted")
      result <-
        Store.runStoreIO storeHandle $
          runCommand options counterEventStream target (Add 2)
      case result of
        Right (Left (ConflictFixpoint (StreamVersion 0) Store.StreamAlreadyExists {})) -> pure ()
        other -> expectationFailure ("expected conflict fixpoint, got " <> show other)
      _ <- forceFlushMeterProvider provider Nothing
      exported <- readIORef metricsRef
      lookup "keiro.command.conflicts" (flattenScalarPoints exported) `shouldBe` Just (IntNumber 1)

    it "surfaces decode failure during hydration" $ \storeHandle -> do
      Right _ <-
        Store.runStoreIO storeHandle $
          Store.appendToStream
            (StreamName "counter-command-decode-failure")
            NoStream
            [ EventData
                { eventId = Nothing,
                  eventType = EventType "OtherEvent",
                  payload = object [],
                  metadata = Just (metadataForOrDie 1 Nothing),
                  causationId = Nothing,
                  correlationId = Nothing
                }
            ]
      let target = stream "counter-command-decode-failure" :: Stream CounterEventStream
      result <-
        Store.runStoreIO storeHandle $
          runCommand defaultRunCommandOptions counterEventStream target (Add 1)
      result
        `shouldBe` Right
          (Left (HydrationDecodeFailed (UnknownEventType (EventType "OtherEvent") [EventType "CounterAdded", EventType "CounterAudited"])))

    it "surfaces a typed no-inverting-edge hydration failure" $ \storeHandle -> do
      let targetStreamName = StreamName "counter-command-no-inverting-edge"
          target = stream "counter-command-no-inverting-edge" :: Stream CounterEventStream
      appendCounterEvents storeHandle targetStreamName [CounterAudited 7]
      result <-
        Store.runStoreIO storeHandle $
          runCommand defaultRunCommandOptions counterEventStream target (Add 1)
      result
        `shouldBe` Right
          (Left (HydrationReplayFailed (StreamVersion 1) HydrationNoInvertingEdge))

    it "fails hydration after guard tightening without a replay-only twin (plan 143 reproduction)" $ \storeHandle -> do
      let target = stream "divert-black-acuity-bad" :: Stream DivertEventStream
      Right (Right appended) <-
        Store.runStoreIO storeHandle $
          runCommand defaultRunCommandOptions permissiveDivertEventStream target (ConfirmDivert True)
      appended ^. #streamVersion `shouldBe` StreamVersion 1
      result <-
        Store.runStoreIO storeHandle $
          runCommand defaultRunCommandOptions tightenedDivertEventStream target (ConfirmDivert False)
      result
        `shouldBe` Right
          (Left (HydrationReplayFailed (StreamVersion 1) HydrationNoInvertingEdge))

    it "replays black-acuity history through the replay-only twin and keeps serving the live rule" $ \storeHandle -> do
      let target = stream "divert-black-acuity-good" :: Stream DivertEventStream
      Right (Right appended) <-
        Store.runStoreIO storeHandle $
          runCommand defaultRunCommandOptions permissiveDivertEventStream target (ConfirmDivert True)
      appended ^. #streamVersion `shouldBe` StreamVersion 1
      result <-
        Store.runStoreIO storeHandle $
          runCommand defaultRunCommandOptions twinDivertEventStream target (ConfirmDivert False)
      case result of
        Right (Right commandResult) -> do
          commandResult ^. #streamVersion `shouldBe` StreamVersion 2
          commandResult ^. #eventsAppended `shouldBe` 1
        other ->
          expectationFailure ("expected hydration through the twin to succeed, got " <> show other)
      Right recorded <-
        Store.runStoreIO storeHandle $
          Store.readStreamForward (StreamName "divert-black-acuity-good") (StreamVersion 0) 10
      traverse (decodeRecorded divertCodec) (Vector.toList recorded)
        `shouldBe` Right [DivertConfirmed True, DivertConfirmed False]

    it "rejects a new command in the removed region under the twin-bearing machine" $ \storeHandle -> do
      let target = stream "divert-black-acuity-removed" :: Stream DivertEventStream
      Right (Right _) <-
        Store.runStoreIO storeHandle $
          runCommand defaultRunCommandOptions permissiveDivertEventStream target (ConfirmDivert True)
      result <-
        Store.runStoreIO storeHandle $
          runCommand defaultRunCommandOptions twinDivertEventStream target (ConfirmDivert True)
      result `shouldBe` Right (Left CommandRejected)
      Right recorded <-
        Store.runStoreIO storeHandle $
          Store.readStreamForward (StreamName "divert-black-acuity-removed") (StreamVersion 0) 10
      Vector.length recorded `shouldBe` 1

    it "surfaces a typed queue-mismatch hydration failure with the failing version" $ \storeHandle -> do
      let targetStreamName = StreamName "counter-command-queue-mismatch"
          target = stream "counter-command-queue-mismatch" :: Stream CounterEventStream
      appendCounterEvents storeHandle targetStreamName [CounterAdded 5, CounterAudited 6]
      result <-
        Store.runStoreIO storeHandle $
          runCommand defaultRunCommandOptions multiCounterEventStream target (Add 1)
      result
        `shouldBe` Right
          (Left (HydrationReplayFailed (StreamVersion 2) HydrationQueueMismatch))

    it "surfaces a truncated multi-event chain as HydrationTruncatedChain" $ \storeHandle -> do
      let targetStreamName = StreamName "counter-command-truncated-chain"
          target = stream "counter-command-truncated-chain" :: Stream CounterEventStream
      appendCounterEvents storeHandle targetStreamName [CounterAdded 5]
      result <-
        Store.runStoreIO storeHandle $
          runCommand defaultRunCommandOptions multiCounterEventStream target (Add 1)
      result
        `shouldBe` Right
          (Left (HydrationReplayFailed (StreamVersion 1) HydrationTruncatedChain))

    it "surfaces ambiguous inversion during hydration" $ \storeHandle -> do
      let targetStreamName = StreamName "counter-command-ambiguous-inversion"
          target = stream "counter-command-ambiguous-inversion" :: Stream CounterEventStream
      appendCounterEvents storeHandle targetStreamName [CounterAdded 3]
      result <-
        Store.runStoreIO storeHandle $
          runCommand defaultRunCommandOptions inversionAmbiguousEventStream target (Add 1)
      result
        `shouldBe` Right
          (Left (HydrationReplayFailed (StreamVersion 1) HydrationAmbiguousInversion))

    it "truncates command span error status descriptions" $ \storeHandle -> do
      (processor, spansRef) <- inMemoryListExporter
      provider <- createTracerProvider [processor] emptyTracerProviderOptions
      let tracer = makeTracer provider "keiro-test" tracerOptions
          longTag = Text.replicate 400 "x"
      Right _ <-
        Store.runStoreIO storeHandle $
          Store.appendToStream
            (StreamName "counter-command-long-decode-failure")
            NoStream
            [ EventData
                { eventId = Nothing,
                  eventType = EventType longTag,
                  payload = object [],
                  metadata = Just (metadataForOrDie 1 Nothing),
                  causationId = Nothing,
                  correlationId = Nothing
                }
            ]
      let target = stream "counter-command-long-decode-failure" :: Stream CounterEventStream
          options = defaultRunCommandOptions & #tracer ?~ tracer
      _ <-
        Store.runStoreIO storeHandle $
          runCommand options counterEventStream target (Add 1)
      _ <- shutdownTracerProvider provider Nothing
      spans <- traverse captureSpan =<< readIORef spansRef
      case spans of
        [sp] ->
          case csStatus sp of
            Error description -> Text.length description `shouldSatisfy` (<= 256)
            other -> expectationFailure ("expected error span status, got " <> show other)
        other -> expectationFailure ("expected one span, got " <> show (length other))

    it "rolls back the append when inline SQL condemns the transaction" $ \_ ->
      withFreshResourceStore fixture $ \(storeHandle, StoreRunner runner) -> do
        let target = stream "counter-command-rollback" :: Stream CounterEventStream
        result <-
          runner $
            runCommandWithSql
              defaultRunCommandOptions
              counterEventStream
              target
              (Add 1)
              (\_ -> Tx.condemn >> pure ("rolled-back" :: Text))
        case result of
          Right (Right (_, Just "rolled-back")) -> pure ()
          other -> expectationFailure ("expected condemned transaction result, got " <> show other)
        Right recorded <-
          Store.runStoreIO storeHandle $
            Store.readStreamForward (StreamName "counter-command-rollback") (StreamVersion 0) 10
        recorded `shouldBe` Vector.empty

    it "appends all events emitted by one accepted command" $ \storeHandle -> do
      let target = stream "counter-command-multi-create" :: Stream CounterEventStream
      result <-
        Store.runStoreIO storeHandle $
          runCommand defaultRunCommandOptions multiCounterEventStream target (Add 5)
      case result of
        Right (Right commandResult) -> do
          commandResult ^. #streamVersion `shouldBe` StreamVersion 2
          commandResult ^. #eventsAppended `shouldBe` 2
          commandResult ^. #globalPosition `shouldSatisfy` isJust
        other -> expectationFailure ("expected successful multi-event command, got " <> show other)
      Right recorded <-
        Store.runStoreIO storeHandle $
          Store.readStreamForward (StreamName "counter-command-multi-create") (StreamVersion 0) 10
      traverse (decodeRecorded counterCodec) (Vector.toList recorded)
        `shouldBe` Right [CounterAdded 5, CounterAudited 5]

    it "counts and traces a just-appended batch that cannot replay" $ \storeHandle -> do
      (exporter, metricsRef) <- inMemoryMetricExporter
      (metricProvider, _env) <-
        createMeterProvider
          emptyMaterializedResources
          defaultSdkMeterProviderOptions {metricExporter = Just exporter}
      meter <- getMeter metricProvider Telemetry.keiroInstrumentationLibrary
      keiroMetrics <- Telemetry.newKeiroMetrics meter
      (processor, spansRef) <- inMemoryListExporter
      tracerProvider <- createTracerProvider [processor] emptyTracerProviderOptions
      let tracer = makeTracer tracerProvider "keiro-test" tracerOptions
          target = stream "counter-command-replay-divergence" :: Stream CounterEventStream
          options =
            defaultRunCommandOptions
              & #metrics
              ?~ keiroMetrics
              & #tracer
              ?~ tracer
      Right (Right commandResult) <-
        Store.runStoreIO storeHandle $
          runCommand options headUnrecoverableEventStream target (Add 2)
      commandResult ^. #streamVersion `shouldBe` StreamVersion 2
      commandResult ^. #eventsAppended `shouldBe` 2
      _ <- forceFlushMeterProvider metricProvider Nothing
      exported <- readIORef metricsRef
      lookup "keiro.snapshot.apply.divergence" (flattenScalarPoints exported)
        `shouldBe` Just (IntNumber 1)
      next <-
        Store.runStoreIO storeHandle $
          runCommand defaultRunCommandOptions headUnrecoverableEventStream target (Add 3)
      case next of
        Right (Left HydrationReplayFailed {}) -> pure ()
        other -> expectationFailure ("expected the witnessed divergence to poison hydration, got " <> show other)
      _ <- shutdownTracerProvider tracerProvider Nothing
      spans <- traverse captureSpan =<< readIORef spansRef
      case spans of
        [sp] ->
          textAttr (csAttributes sp) "keiro.replay.divergence"
            `shouldBe` Just "event_index=0;reason=no_inverting_edge"
        other -> expectationFailure ("expected one divergence span, got " <> show (length other))

    it "skips replay verification for a snapshot-less stream when disabled" $ \storeHandle -> do
      (exporter, metricsRef) <- inMemoryMetricExporter
      (provider, _env) <-
        createMeterProvider
          emptyMaterializedResources
          defaultSdkMeterProviderOptions {metricExporter = Just exporter}
      meter <- getMeter provider Telemetry.keiroInstrumentationLibrary
      keiroMetrics <- Telemetry.newKeiroMetrics meter
      let target = stream "counter-command-replay-divergence-disabled" :: Stream CounterEventStream
          options =
            defaultRunCommandOptions
              & #metrics
              ?~ keiroMetrics
              & #verifyReplayOnAppend
              .~ False
      Right (Right commandResult) <-
        Store.runStoreIO storeHandle $
          runCommand options headUnrecoverableEventStream target (Add 2)
      commandResult ^. #eventsAppended `shouldBe` 2
      _ <- forceFlushMeterProvider provider Nothing
      exported <- readIORef metricsRef
      lookup "keiro.snapshot.apply.divergence" (flattenScalarPoints exported)
        `shouldBe` Nothing

    it "witnesses replay divergence on the transactional SQL append path" $ \_ ->
      withFreshResourceStore fixture $ \(_storeHandle, StoreRunner runner) -> do
        (exporter, metricsRef) <- inMemoryMetricExporter
        (provider, _env) <-
          createMeterProvider
            emptyMaterializedResources
            defaultSdkMeterProviderOptions {metricExporter = Just exporter}
        meter <- getMeter provider Telemetry.keiroInstrumentationLibrary
        keiroMetrics <- Telemetry.newKeiroMetrics meter
        let target = stream "counter-command-replay-divergence-sql" :: Stream CounterEventStream
            options = defaultRunCommandOptions & #metrics ?~ keiroMetrics
        Right (Right (commandResult, Just ())) <-
          runner $
            runCommandWithSqlEvents
              options
              headUnrecoverableEventStream
              target
              (Add 2)
              (\_ _ -> pure ())
        commandResult ^. #eventsAppended `shouldBe` 2
        _ <- forceFlushMeterProvider provider Nothing
        exported <- readIORef metricsRef
        lookup "keiro.snapshot.apply.divergence" (flattenScalarPoints exported)
          `shouldBe` Just (IntNumber 1)

    it "replays a prior multi-event command before appending the next batch" $ \storeHandle -> do
      let target = stream "counter-command-multi-replay" :: Stream CounterEventStream
      Right (Right _) <-
        Store.runStoreIO storeHandle $
          runCommand defaultRunCommandOptions multiCounterEventStream target (Add 2)
      result <-
        Store.runStoreIO storeHandle $
          runCommand defaultRunCommandOptions multiCounterEventStream target (Add 3)
      case result of
        Right (Right commandResult) -> do
          commandResult ^. #streamVersion `shouldBe` StreamVersion 4
          commandResult ^. #eventsAppended `shouldBe` 2
        other -> expectationFailure ("expected successful second multi-event command, got " <> show other)
      Right recorded <-
        Store.runStoreIO storeHandle $
          Store.readStreamForward (StreamName "counter-command-multi-replay") (StreamVersion 0) 10
      traverse (decodeRecorded counterCodec) (Vector.toList recorded)
        `shouldBe` Right [CounterAdded 2, CounterAudited 2, CounterAdded 3, CounterAudited 3]

    it "passes the complete multi-event batch to inline SQL in append order" $ \_ ->
      withFreshResourceStore fixture $ \(_storeHandle, StoreRunner runner) -> do
        let target = stream "counter-command-multi-sql-events" :: Stream CounterEventStream
        result <-
          runner $
            runCommandWithSqlEvents
              defaultRunCommandOptions
              multiCounterEventStream
              target
              (Add 8)
              (\pairs _ -> pure (Prelude.map Prelude.fst pairs))
        case result of
          Right (Right (commandResult, Just observed)) -> do
            commandResult ^. #streamVersion `shouldBe` StreamVersion 2
            commandResult ^. #eventsAppended `shouldBe` 2
            observed `shouldBe` [CounterAdded 8, CounterAudited 8]
          other -> expectationFailure ("expected successful SQL multi-event command, got " <> show other)

    it "command metadata is merged into stored event metadata" $ \storeHandle -> do
      let target = stream "counter-command-metadata" :: Stream CounterEventStream
          opts =
            defaultRunCommandOptions
              & #metadata
              ?~ object ["actor" Aeson..= ("agent-7" :: Text)]
      Right (Right _) <-
        Store.runStoreIO storeHandle $
          runCommand opts counterEventStream target (Add 4)
      Right recorded <-
        Store.runStoreIO storeHandle $
          Store.readStreamForward (StreamName "counter-command-metadata") (StreamVersion 0) 10
      case Vector.toList recorded of
        [event] ->
          event ^. #metadata
            `shouldBe` Just (object ["actor" Aeson..= ("agent-7" :: Text), "schemaVersion" Aeson..= (1 :: Int)])
        other -> expectationFailure ("expected a single recorded event, got " <> show other)

    it "reconstructed RecordedEvents match the stored batch" $ \_ ->
      withFreshResourceStore fixture $ \(storeHandle, StoreRunner runner) -> do
        let target = stream "counter-reconstruct-fidelity" :: Stream CounterEventStream
            opts =
              defaultRunCommandOptions
                & #metadata
                ?~ object ["actor" Aeson..= ("agent-7" :: Text)]
        Right (Right (_, Just pairs)) <-
          runner $
            runCommandWithSqlEvents opts multiCounterEventStream target (Add 8) (\ps _ -> pure ps)
        let reconstructed = Prelude.map Prelude.snd pairs
        -- Read the stored events back from their source stream.
        Right storedVec <-
          Store.runStoreIO storeHandle $
            Store.readStreamForward (StreamName "counter-reconstruct-fidelity") (StreamVersion 0) 10
        let stored = Vector.toList storedVec
        -- readStreamForward reports globalPosition 0 for stream reads, so take
        -- the true global positions from a category read (the DB is fresh per
        -- test, so category "counter" holds exactly this batch).
        Right catVec <-
          Store.runStoreIO storeHandle $
            Store.readCategory (CategoryName "counter") (GlobalPosition 0) 10
        let catList = Vector.toList catVec
        Prelude.length reconstructed `shouldBe` 2
        Prelude.length stored `shouldBe` 2
        fmap (^. #eventId) reconstructed `shouldBe` fmap (^. #eventId) stored
        fmap (^. #eventType) reconstructed `shouldBe` fmap (^. #eventType) stored
        fmap (^. #streamVersion) reconstructed `shouldBe` fmap (^. #streamVersion) stored
        fmap (^. #originalVersion) reconstructed `shouldBe` fmap (^. #originalVersion) stored
        fmap (^. #originalStreamId) reconstructed `shouldBe` fmap (^. #originalStreamId) stored
        fmap (^. #payload) reconstructed `shouldBe` fmap (^. #payload) stored
        fmap (^. #metadata) reconstructed `shouldBe` fmap (^. #metadata) stored
        fmap (^. #globalPosition) reconstructed `shouldBe` fmap (^. #globalPosition) catList

    it "runCommand emits a Command span with the stream name, db.system.name, and keiro.events.appended" $ \storeHandle -> do
      (processor, spansRef) <- inMemoryListExporter
      provider <- createTracerProvider [processor] emptyTracerProviderOptions
      let tracer = makeTracer provider "keiro-test" tracerOptions
          target = stream "counter-command-otel" :: Stream CounterEventStream
          options = defaultRunCommandOptions & #tracer ?~ tracer
      Right (Right commandResult) <-
        Store.runStoreIO storeHandle $
          runCommand options counterEventStream target (Add 9)
      commandResult ^. #streamVersion `shouldBe` StreamVersion 1
      _ <- shutdownTracerProvider provider Nothing
      spans <- traverse captureSpan =<< readIORef spansRef
      length spans `shouldBe` 1
      let sp = case spans of
            (s : _) -> s
            [] -> error "no command span captured"
      csName sp `shouldBe` "command counter"
      show (csKind sp) `shouldBe` "Internal"
      textAttr (csAttributes sp) "keiro.stream.name" `shouldBe` Just "counter-command-otel"
      textAttr (csAttributes sp) "db.system.name" `shouldBe` Just "postgresql"
      -- keiro.events.appended is an Int64 attribute, not Text.
      case lookupAttribute (csAttributes sp) "keiro.events.appended" of
        Just (AttributeValue (IntAttribute n)) -> n `shouldBe` 1
        other -> expectationFailure ("expected IntAttribute 1, got " <> show other)
      case csStatus sp of
        Unset -> pure ()
        Ok -> pure ()
        other -> expectationFailure ("expected Unset/Ok, got " <> show other)

  describe "Keiro.Command creation context" $ around (withFreshResourceStore fixture) $ do
    forM_ ["plain", "domain", "sql", "domain-sql"] $ \flavor ->
      it ("stamps every event of one batch in the " <> flavor <> " entry point") $ \(_storeHandle, StoreRunner runner) -> do
        (processor, spansRef) <- inMemoryListExporter
        provider <- createTracerProvider [processor] emptyTracerProviderOptions
        let tracer = makeTracer provider "keiro-test" tracerOptions
            target = stream ("creation-" <> Text.pack flavor) :: Stream CounterEventStream
            options = defaultRunCommandOptions & #tracer ?~ tracer & #metadata ?~ object ["audit" Aeson..= True]
        Right (Right ()) <- runner $ case flavor of
          "plain" -> void <$> runCommand options multiCounterEventStream target (Add 9)
          "domain" -> void <$> runDomainCommand options multiCounterDomainHandler target (Add 9)
          "sql" -> void <$> runCommandWithSqlEvents options multiCounterEventStream target (Add 9) (\_ _ -> pure ())
          _ -> void <$> runDomainCommandWithSqlEvents options multiCounterDomainHandler target (Add 9) (\_ _ -> pure ())
        Right recorded <- runner (Store.readStreamForward (streamName target) (StreamVersion 0) 10)
        Vector.length recorded `shouldBe` 2
        spans <- traverse captureSpan =<< readIORef spansRef
        length spans `shouldBe` 1
        forM_ spans $ \captured -> do
          csName captured `shouldBe` "command creation"
          forM_ recorded $ \event -> do
            assertCreationContext (csContext captured) (event ^. #metadata)
            case event ^. #metadata of
              Just (Aeson.Object fields) -> KeyMap.lookup "audit" fields `shouldBe` Just (Aeson.Bool True)
              other -> expectationFailure (show other)
        void (shutdownTracerProvider provider Nothing)

    it "does not capture an ambient span when the command tracer is absent" $ \(_storeHandle, StoreRunner runner) -> do
      (processor, _) <- inMemoryListExporter
      provider <- createTracerProvider [processor] emptyTracerProviderOptions
      let tracer = makeTracer provider "keiro-test" tracerOptions
          target = stream "creation-no-tracer" :: Stream CounterEventStream
      inSpan' tracer "ambient" defaultSpanArguments $ \_ -> do
        Right (Right _) <- runner (runCommand defaultRunCommandOptions counterEventStream target (Add 1))
        pure ()
      Right recorded <- runner (Store.readStreamForward (streamName target) (StreamVersion 0) 10)
      fmap (Telemetry.traceContextFromMetadata . (^. #metadata)) (Vector.toList recorded) `shouldBe` [Nothing]
      void (shutdownTracerProvider provider Nothing)

  describe "Keiro.Command enrichment parity" $ do
    let addMarker eventData = pure (eventData & #metadata %~ injectMarker)
        injectMarker = \case
          Just (Aeson.Object fields) ->
            Just (Aeson.Object (KeyMap.insert "enriched" (Aeson.Bool True) fields))
          _ -> Just (object ["enriched" Aeson..= True])
        installHook = #storeSettings . #enrichEvent ?~ addMarker
        hasMarker = \case
          Just (Aeson.Object fields) ->
            KeyMap.lookup "enriched" fields == Just (Aeson.Bool True)
          _ -> False
    around (withFreshResourceStoreWith fixture installHook) $
      it "applies the store enrichment hook to both command append paths" $ \(_storeHandle, StoreRunner runner) -> do
        let plainTarget = stream "enrich-plain" :: Stream CounterEventStream
            transactionalTarget = stream "enrich-transactional" :: Stream CounterEventStream
        Right (Right _) <-
          runner $
            runCommand defaultRunCommandOptions counterEventStream plainTarget (Add 1)
        Right (Right (_, Just callbackRecordeds)) <-
          runner $
            runCommandWithSqlEvents
              defaultRunCommandOptions
              counterEventStream
              transactionalTarget
              (Add 1)
              (\pairs _ -> pure (fmap snd pairs))
        Right plainEvents <-
          runner $
            Store.readStreamForward (StreamName "enrich-plain") (StreamVersion 0) 10
        Right transactionalEvents <-
          runner $
            Store.readStreamForward (StreamName "enrich-transactional") (StreamVersion 0) 10
        for_ (Vector.toList plainEvents <> Vector.toList transactionalEvents) $ \recorded ->
          recorded ^. #metadata `shouldSatisfy` hasMarker
        for_ callbackRecordeds $ \recorded ->
          recorded ^. #metadata `shouldSatisfy` hasMarker

  describe "Keiro.Inspection.Aggregate" $ around (withFreshStore fixture) $ do
    it "inspects the command fold and snapshot, while deleted streams have no folded state" $ \store -> do
      let codec = defaultStateCodec @SnapshotCounterRegs @CounterState 1
          inspector = Aggregate.aggregateInspector "counter" snapshotCounterEventStream (Stream.categoryUnsafe "inspectioncounter") (Aggregate.displayViaStateCodec codec)
          target = Stream.entityStream (Stream.categoryUnsafe "inspectioncounter") "one"
      prefixes <- forM [2, 3, 4] $ \amount -> do
        Right (Right _) <- Store.runStoreIO store (runCommand inspectionRunCommandOptions snapshotCounterEventStream target (Add amount))
        Right (Right prefix) <- Store.runStoreIO store (hydrateFull inspectionRunCommandOptions (unvalidated snapshotCounterEventStream) target)
        let encoded = (codec ^. #encode) (prefix ^. #state, prefix ^. #registers)
        encoded `shouldBe` (codec ^. #encode) (Counting, RCons (Proxy @"lastAmount") amount RNil)
        pure (prefix ^. #streamVersion, encoded)
      Right (Just infoBefore) <- Store.runStoreIO store (Store.getStream (StreamName "inspectioncounter-one"))
      Right (Just storedBefore) <- Store.runStoreIO store (SnapshotSchema.lookupSnapshotRow (infoBefore ^. #id))
      (storedBefore ^. #streamVersion) `shouldBe` StreamVersion 2
      (storedBefore ^. #state) `shouldBe` (codec ^. #encode) (Counting, RCons (Proxy @"lastAmount") (3 :: Int) RNil)
      Right (Right view) <- Store.runStoreIO store (Aggregate.inspectAggregate inspector "one")
      Right (Right full) <- Store.runStoreIO store (hydrateFull inspectionRunCommandOptions (unvalidated snapshotCounterEventStream) target)
      (view ^. #state) `shouldBe` Just ((codec ^. #encode) (full ^. #state, full ^. #registers))
      (view ^. #streamVersion) `shouldBe` (full ^. #streamVersion)
      (view ^. #streamVersion) `shouldBe` StreamVersion 3
      (view ^. #state) `shouldBe` Just ((codec ^. #encode) (Counting, RCons (Proxy @"lastAmount") (4 :: Int) RNil))
      case Aggregate.aggregateViewJson view of
        Aeson.Object fields -> KeyMap.lookup "state_version" fields `shouldBe` Just (Aeson.toJSON (3 :: Int))
        _ -> expectationFailure "expected aggregate JSON object"
      forM_ prefixes $ \(version@(StreamVersion n), expected) -> do
        Right (Right bounded) <- Store.runStoreIO store (Aggregate.inspectAggregateAt inspector "one" version)
        (bounded ^. #state) `shouldBe` Just expected
        (bounded ^. #history . #headVersion) `shouldBe` StreamVersion 3
        fmap (^. #streamVersion) (bounded ^. #snapshot . #stored) `shouldBe` Just (StreamVersion 2)
        (bounded ^. #hydration) `shouldBe` Just (if n == 1 then FullReplay (SnapshotAheadOfBound (StreamVersion 2)) else FromSnapshot (StreamVersion 2))
        when (n == 3) $ (bounded ^. #state) `shouldBe` (view ^. #state)
        Aeson.Object fields <- pure (Aggregate.aggregateViewJson bounded)
        forM_ ["at_version", "stream_version", "state_version"] $ \key ->
          KeyMap.lookup key fields `shouldBe` Just (Aeson.toJSON n)
      forM_ [StreamVersion 0, StreamVersion (-1)] $ \invalid ->
        Store.runStoreIO store (Aggregate.inspectAggregateAt inspector "missing" invalid)
          `shouldReturn` Right (Left (Aggregate.InvalidAggregateVersion invalid))
      Store.runStoreIO store (Aggregate.inspectAggregateAt inspector "one" (StreamVersion 4))
        `shouldReturn` Right (Left (Aggregate.AggregateVersionAboveHead (StreamVersion 4) (StreamVersion 3)))
      Store.runStoreIO store (Aggregate.inspectAggregateAt inspector "missing" (StreamVersion 1))
        `shouldReturn` Right (Left (Aggregate.AggregateNotFound (StreamName "inspectioncounter-missing")))
      Store.runStoreIO store (Aggregate.inspectAggregateAt inspector " " (StreamVersion 1))
        `shouldReturn` Right (Left (Aggregate.AggregateIdRejected " "))
      let mappedDefinition :: SnapshotCounterEventStream
          mappedDefinition = (unvalidated snapshotCounterEventStream) & #resolveStreamName .~ (\typed -> case Stream.streamName typed of StreamName raw -> StreamName ("inspectioncounter-" <> raw))
          mappedStream = mkEventStreamOrThrow "inspection-mapped-counter" mappedDefinition
          auditTarget = ReplayAudit.AuditTarget mappedStream "inspectioncounter" (\(StreamName physical) -> stream <$> Text.stripPrefix "inspectioncounter-" physical)
      Right mappedInspector <- pure (Aggregate.inspectorFromAuditTarget "counter" auditTarget (Aggregate.displayViaStateCodec codec))
      Right (Right mappedView) <- Store.runStoreIO store (Aggregate.inspectAggregate mappedInspector "one")
      Right (Right mappedPrefix) <- Store.runStoreIO store (Aggregate.inspectAggregateAt mappedInspector "one" (StreamVersion 2))
      (mappedPrefix ^. #hydration) `shouldBe` Just (FromSnapshot (StreamVersion 2))
      (mappedPrefix ^. #state) `shouldBe` Just (storedBefore ^. #state)
      (mappedView ^. #state) `shouldBe` (view ^. #state)
      (mappedView ^. #streamName) `shouldBe` StreamName "inspectioncounter-one"
      Aggregate.aggregateIdOf mappedInspector (StreamName "inspectioncounter-one") `shouldBe` Just "one"
      (view ^. #hydration) `shouldBe` Just (FromSnapshot (StreamVersion 2))
      fmap (^. #compatibility) (view ^. #snapshot . #stored) `shouldBe` Just Aggregate.Compatible
      Store.runStoreIO store (SnapshotSchema.lookupSnapshotRow (infoBefore ^. #id)) `shouldReturn` Right (Just storedBefore)
      Store.runStoreIO store (Store.getStream (StreamName "inspectioncounter-one")) `shouldReturn` Right (Just infoBefore)
      Right _ <- Store.runStoreIO store (Store.softDeleteStream (StreamName "inspectioncounter-one"))
      Right (Right deleted) <- Store.runStoreIO store (Aggregate.inspectAggregate inspector "one")
      (deleted ^. #state) `shouldBe` Nothing
      (deleted ^. #hydration) `shouldBe` Nothing
      (deleted ^. #streamVersion) `shouldBe` StreamVersion 3
      Right (Right metadata) <- Store.runStoreIO store (Aggregate.inspectAggregateAt inspector "one" (StreamVersion 4))
      (metadata ^. #atVersion) `shouldBe` Just (StreamVersion 4)
      (metadata ^. #streamVersion) `shouldBe` StreamVersion 3
      Aeson.Object fields <- pure (Aggregate.aggregateViewJson metadata)
      forM_ ["state", "state_label", "state_version", "hydration"] $ \key ->
        KeyMap.lookup key fields `shouldBe` Just Aeson.Null
      Store.runStoreIO store (SnapshotSchema.lookupSnapshotRow (infoBefore ^. #id)) `shouldReturn` Right (Just storedBefore)
      Aggregate.aggregateStream inspector " " `shouldBe` Left (Aggregate.AggregateIdRejected " ")
      missing <- Store.runStoreIO store (Aggregate.inspectAggregate inspector "missing")
      missing `shouldBe` Right (Left (Aggregate.AggregateNotFound (StreamName "inspectioncounter-missing")))

    it "reports incompatible snapshot identifiers independently while replaying current values" $ \store -> do
      let codec = defaultStateCodec @SnapshotCounterRegs @CounterState 1
          inspector = Aggregate.aggregateInspector "counter" snapshotCounterEventStream (Stream.categoryUnsafe "inspectioncounter") (Aggregate.displayViaStateCodec codec)
          target = Stream.entityStream (Stream.categoryUnsafe "inspectioncounter") "incompatible"
      forM_ [2, 3, 4] $ \amount -> do
        Right (Right _) <- Store.runStoreIO store (runCommand inspectionRunCommandOptions snapshotCounterEventStream target (Add amount))
        pure ()
      Right (Just info) <- Store.runStoreIO store (Store.getStream (StreamName "inspectioncounter-incompatible"))
      Right () <- Store.runStoreIO store $ Store.runTransaction $ Tx.statement ("inspectioncounter-incompatible", Aeson.String "bad") corruptSnapshotStateStmt
      Right (Right corrupt) <- Store.runStoreIO store (Aggregate.inspectAggregateAt inspector "incompatible" (StreamVersion 2))
      (corrupt ^. #hydration) `shouldSatisfy` (\case Just (FullReplay (SnapshotMissed (SnapshotDecodeFailed _))) -> True; _ -> False)
      (corrupt ^. #state) `shouldBe` Just ((codec ^. #encode) (Counting, RCons (Proxy @"lastAmount") (3 :: Int) RNil))
      let payload = object ["legacy" Aeson..= True]
      Right () <- Store.runStoreIO store (SnapshotSchema.writeSnapshotRow (SnapshotSchema.SnapshotWrite (info ^. #id) (StreamVersion 2) payload 999 "old-registers" "old-fold"))
      Right before <- Store.runStoreIO store (SnapshotSchema.lookupSnapshotRow (info ^. #id))
      Right (Right view) <- Store.runStoreIO store (Aggregate.inspectAggregate inspector "incompatible")
      Right (Right bounded) <- Store.runStoreIO store (Aggregate.inspectAggregateAt inspector "incompatible" (StreamVersion 2))
      (bounded ^. #hydration) `shouldBe` Just (FullReplay (SnapshotMissed SnapshotNotFound))
      (bounded ^. #state) `shouldBe` (corrupt ^. #state)
      (view ^. #streamVersion) `shouldBe` StreamVersion 3
      (view ^. #state) `shouldBe` Just ((codec ^. #encode) (Counting, RCons (Proxy @"lastAmount") (4 :: Int) RNil))
      fmap (^. #compatibility) (view ^. #snapshot . #stored) `shouldBe` Just (Aggregate.Incompatible ["state_codec_version", "regfile_shape_hash", "state_shape_hash"])
      Store.runStoreIO store (SnapshotSchema.lookupSnapshotRow (info ^. #id)) `shouldReturn` Right before
      Store.runStoreIO store (Store.getStream (StreamName "inspectioncounter-incompatible")) `shouldReturn` Right (Just info)

    it "distinguishes an unfinished prefix from a broken head and ignores corruption beyond the bound" $ \store -> do
      let cat = Stream.categoryUnsafe "chain"
          inspector = Aggregate.aggregateInspector "chain" multiCounterEventStream cat (\_ _ -> Aeson.Null)
          inspect key n = Store.runStoreIO store (Aggregate.inspectAggregateAt inspector key (StreamVersion n))
      Right (Right _) <- Store.runStoreIO store (runCommand inspectionRunCommandOptions multiCounterEventStream (Stream.entityStream cat "one") (Add 2))
      bad <- traverse (shouldBeRight . encodeForAppend counterCodec) [CounterAdded 3, CounterAudited 4]
      Right _ <- Store.runStoreIO store (Store.appendToStream (StreamName "chain-one") AnyVersion bad)
      inspect "one" 1 `shouldReturn` Right (Left (Aggregate.AggregateVersionInFlight (StreamVersion 1)))
      Right (Right settled) <- inspect "one" 2
      (settled ^. #hydration) `shouldBe` Just (FullReplay NoStateCodec)
      inspect "one" 4 `shouldReturn` Right (Left (Aggregate.AggregateHydrationFailed (StreamName "chain-one") (HydrationReplayFailed (StreamVersion 4) HydrationQueueMismatch)))
      appendCounterEvents store (StreamName "chain-broken") [CounterAdded 3]
      inspect "broken" 1 `shouldReturn` Right (Left (Aggregate.AggregateHydrationFailed (StreamName "chain-broken") (HydrationReplayFailed (StreamVersion 1) HydrationTruncatedChain)))

    it "refuses both empty and gapped truncated prefixes without a seed" $ \store -> do
      let name = StreamName "hidden-one"
          inspector = Aggregate.aggregateInspector "counter" counterEventStream (Stream.categoryUnsafe "hidden") (\_ _ -> Aeson.Null)
      appendCounterEvents store name (map CounterAdded [2, 3, 4])
      Right (Just original) <- Store.runStoreIO store (Store.getStream name)
      Right (Just _) <- Store.runStoreIO store (Store.setStreamTruncateBefore name (StreamVersion 3))
      forM_ [StreamVersion 1, StreamVersion 3] $ \version -> do
        -- Supply the observation from before truncation to force the read-time
        -- marker recheck for both an empty page and a gap.
        Right replay <- Store.runStoreIO store (hydrateThroughWithSource original version (unvalidated counterEventStream) (stream "hidden-one"))
        void replay `shouldBe` Left (PrefixHidden (StreamVersion 3))
        Store.runStoreIO store (Aggregate.inspectAggregateAt inspector "one" version)
          `shouldReturn` Right (Left (Aggregate.AggregatePrefixHidden version (StreamVersion 3)))

    it "retries a bad seed only through visible history and preserves its failure when truncated" $ \store -> do
      let cat = Stream.categoryUnsafe "retry"
          codec = defaultStateCodec @SnapshotCounterRegs @CounterState 1
          inspector = Aggregate.aggregateInspector "counter" guardedSnapshotCounterEventStream cat (Aggregate.displayViaStateCodec codec)
          target = Stream.entityStream cat "one"
          name = StreamName "retry-one"
          inspect = Store.runStoreIO store (Aggregate.inspectAggregateAt inspector "one" (StreamVersion 3))
          image amount = (codec ^. #encode) (Counting, RCons (Proxy @"lastAmount") amount RNil)
          failure = HydrationReplayFailed (StreamVersion 3) HydrationNoInvertingEdge
      -- Each Add must equal the preceding register. The substituted snapshot
      -- decodes, but makes the third event impossible from its register.
      replicateM_ 3 $ do
        Right (Right _) <- Store.runStoreIO store (runCommand inspectionRunCommandOptions guardedSnapshotCounterEventStream target (Add 0))
        pure ()
      Right () <- Store.runStoreIO store $ Store.runTransaction $ Tx.statement ("retry-one", image 5) corruptSnapshotStateStmt
      Right (Right recovered) <- inspect
      (recovered ^. #state) `shouldBe` Just (image 0)
      (recovered ^. #hydration) `shouldBe` Just (FullReplay (SeededReplayFailed failure))
      Right (Just _) <- Store.runStoreIO store (Store.setStreamTruncateBefore name (StreamVersion 3))
      inspect `shouldReturn` Right (Left (Aggregate.AggregateHydrationFailed name failure))

    it "requires a covering snapshot when the first visible version is three" $ \store -> do
      let cat = Stream.categoryUnsafe "covered"
          codec = defaultStateCodec @SnapshotCounterRegs @CounterState 1
          inspector = Aggregate.aggregateInspector "counter" snapshotCounterEventStream cat (Aggregate.displayViaStateCodec codec)
          name = StreamName "covered-one"
          inspect n = Store.runStoreIO store (Aggregate.inspectAggregateAt inspector "one" (StreamVersion n))
      forM_ [2, 3, 4] $ \amount -> do
        Right (Right _) <- Store.runStoreIO store (runCommand inspectionRunCommandOptions snapshotCounterEventStream (Stream.entityStream cat "one") (Add amount))
        pure ()
      Right (Just sid) <- Store.runStoreIO store (Store.setStreamTruncateBefore name (StreamVersion 3))
      before <- Store.runStoreIO store (Store.getStream name)
      row <- Store.runStoreIO store (SnapshotSchema.lookupSnapshotRow sid)
      inspect 1 `shouldReturn` Right (Left (Aggregate.AggregatePrefixHidden (StreamVersion 1) (StreamVersion 3)))
      forM_ [(2, 3 :: Int), (3, 4)] $ \(n, amount) -> do
        Right (Right bounded) <- inspect n
        (bounded ^. #hydration) `shouldBe` Just (FromSnapshot (StreamVersion 2))
        (bounded ^. #state) `shouldBe` Just ((codec ^. #encode) (Counting, RCons (Proxy @"lastAmount") amount RNil))
      Store.runStoreIO store (Store.getStream name) `shouldReturn` before
      Store.runStoreIO store (SnapshotSchema.lookupSnapshotRow sid) `shouldReturn` row

    it "advances one raw page through rejected rows without losing the look-ahead row" $ \store -> do
      let base = Aggregate.aggregateInspector "counter" counterEventStream (Stream.categoryUnsafe "inspectionpage") (\state _ -> Aeson.String (Text.pack (show state)))
          inspector = base & #mkStream .~ (\name@(StreamName raw) -> if Text.isSuffixOf "keep" raw then (base ^. #mkStream) name else Nothing)
      forM_ ["a-reject", "b-reject", "c-keep"] $ \suffix -> do
        Right (Right _) <- Store.runStoreIO store (runCommand inspectionRunCommandOptions counterEventStream (Stream.entityStream (Stream.categoryUnsafe "inspectionpage") suffix) (Add 1))
        pure ()
      Right (Right first) <- Store.runStoreIO store (Aggregate.listAggregates inspector (Aggregate.AggregateListRequest 2 Nothing))
      (first ^. #items) `shouldBe` []
      (first ^. #skipped) `shouldBe` 2
      (first ^. #next) `shouldSatisfy` isJust
      Right (Right second) <- Store.runStoreIO store (Aggregate.listAggregates inspector (Aggregate.AggregateListRequest 2 (first ^. #next)))
      map (^. #aggregateId) (second ^. #items) `shouldBe` ["c-keep"]
      (second ^. #next) `shouldBe` Nothing
      let other = inspector & #name .~ ("another-counter" :: Text)
      Right foreignPage <- Store.runStoreIO store (Aggregate.listAggregates other (Aggregate.AggregateListRequest 2 (first ^. #next)))
      foreignPage `shouldSatisfy` (\case Left (Aggregate.InvalidCursor _) -> True; _ -> False)
      Right malformed <- Store.runStoreIO store (Aggregate.listAggregates inspector (Aggregate.AggregateListRequest 2 (Just (Cursor.InspectionCursor "bad"))))
      malformed `shouldSatisfy` (\case Left (Aggregate.InvalidCursor _) -> True; _ -> False)

  describe "Keiro.Snapshot" $ around (withFreshStore fixture) $ do
    it "reports an ErrorCall when strict encoding reaches an empty register slot" $ \_storeHandle -> do
      result <-
        encodeSnapshotStrict
          (defaultStateCodec @SnapshotCounterRegs @CounterState 1)
          (Counting, emptyRegFile @SnapshotCounterRegs)
      case result of
        Left err -> displayException err `shouldSatisfy` isInfixOf "uninit: lastAmount"
        Right _ -> expectationFailure "expected strict snapshot encoding to fail on an empty register slot"

    it "writes a snapshot after policy threshold" $ \storeHandle -> do
      let target = stream "snapshot-write-threshold" :: Stream SnapshotCounterEventStream
      Right (Right _) <-
        Store.runStoreIO storeHandle $
          runCommand defaultRunCommandOptions snapshotCounterEventStream target (Add 2)
      Right (Right _) <-
        Store.runStoreIO storeHandle $
          runCommand defaultRunCommandOptions snapshotCounterEventStream target (Add 3)
      Right snapshotVersion <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $
            Tx.statement "snapshot-write-threshold" snapshotVersionForStreamStmt
      snapshotVersion `shouldBe` Just (StreamVersion 2)

    it "does not fail a committed command when the post-commit snapshot write fails" $ \storeHandle -> do
      (exporter, metricsRef) <- inMemoryMetricExporter
      (provider, _env) <-
        createMeterProvider
          emptyMaterializedResources
          defaultSdkMeterProviderOptions {metricExporter = Just exporter}
      meter <- getMeter provider Telemetry.keiroInstrumentationLibrary
      keiroMetrics <- Telemetry.newKeiroMetrics meter
      let target = stream "snapshot-write-failure-swallowed" :: Stream SnapshotCounterEventStream
          options = defaultRunCommandOptions & #metrics ?~ keiroMetrics
      Right (Right _) <-
        Store.runStoreIO storeHandle $
          runCommand options snapshotCounterEventStream target (Add 2)
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $
            Tx.sql "ALTER TABLE keiro.keiro_snapshots ADD CONSTRAINT keiro_snapshots_no_writes CHECK (false) NOT VALID"
      result <-
        Store.runStoreIO storeHandle $
          runCommand options snapshotCounterEventStream target (Add 3)
      case result of
        Right (Right commandResult) -> do
          commandResult ^. #streamVersion `shouldBe` StreamVersion 2
          commandResult ^. #eventsAppended `shouldBe` 1
        other -> expectationFailure ("expected committed command despite snapshot failure, got " <> show other)
      Right recorded <-
        Store.runStoreIO storeHandle $
          Store.readStreamForward (StreamName "snapshot-write-failure-swallowed") (StreamVersion 0) 10
      traverse (decodeRecorded counterCodec) (Vector.toList recorded)
        `shouldBe` Right [CounterAdded 2, CounterAdded 3]
      Right snapshotVersionDuringFailure <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $
            Tx.statement "snapshot-write-failure-swallowed" snapshotVersionForStreamStmt
      snapshotVersionDuringFailure `shouldBe` Nothing
      _ <- forceFlushMeterProvider provider Nothing
      exported <- readIORef metricsRef
      lookup "keiro.snapshot.write.failures" (flattenScalarPoints exported) `shouldBe` Just (IntNumber 1)
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $
            Tx.sql "ALTER TABLE keiro.keiro_snapshots DROP CONSTRAINT keiro_snapshots_no_writes"
      Right (Right _) <-
        Store.runStoreIO storeHandle $
          runCommand options snapshotCounterEventStream target (Add 4)
      Right (Right _) <-
        Store.runStoreIO storeHandle $
          runCommand options snapshotCounterEventStream target (Add 5)
      Right snapshotVersionAfterRecovery <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $
            Tx.statement "snapshot-write-failure-swallowed" snapshotVersionForStreamStmt
      snapshotVersionAfterRecovery `shouldBe` Just (StreamVersion 4)

    it "does not fail a committed command when strict snapshot encoding fails" $ \storeHandle -> do
      (exporter, metricsRef) <- inMemoryMetricExporter
      (provider, _env) <-
        createMeterProvider
          emptyMaterializedResources
          defaultSdkMeterProviderOptions {metricExporter = Just exporter}
      meter <- getMeter provider Telemetry.keiroInstrumentationLibrary
      keiroMetrics <- Telemetry.newKeiroMetrics meter
      let target = stream "snapshot-encode-failure-swallowed" :: Stream PartialSnapshotEventStream
          options = defaultRunCommandOptions & #metrics ?~ keiroMetrics
      result <-
        Store.runStoreIO storeHandle $
          runCommand options partialSnapshotEventStream target (Add 7)
      case result of
        Right (Right commandResult) -> do
          commandResult ^. #streamVersion `shouldBe` StreamVersion 1
          commandResult ^. #eventsAppended `shouldBe` 1
        other -> expectationFailure ("expected committed command despite snapshot encode failure, got " <> show other)
      Right recorded <-
        Store.runStoreIO storeHandle $
          Store.readStreamForward (StreamName "snapshot-encode-failure-swallowed") (StreamVersion 0) 10
      traverse (decodeRecorded counterCodec) (Vector.toList recorded)
        `shouldBe` Right [CounterAdded 7]
      Right snapshotVersion <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $
            Tx.statement "snapshot-encode-failure-swallowed" snapshotVersionForStreamStmt
      snapshotVersion `shouldBe` Nothing
      _ <- forceFlushMeterProvider provider Nothing
      exported <- readIORef metricsRef
      let scalars = flattenScalarPoints exported
      lookup "keiro.snapshot.encode.failures" scalars `shouldBe` Just (IntNumber 1)
      lookup "keiro.snapshot.write.failures" scalars `shouldBe` Nothing

    it "reports snapshot and corrupt-seed sources without changing the folded state" $ \storeHandle -> do
      let target = stream "inspection-hydration-source" :: Stream SnapshotCounterEventStream
          options = inspectionRunCommandOptions
          definition = unvalidated snapshotCounterEventStream
          codec = defaultStateCodec @SnapshotCounterRegs @CounterState 1
          image hydrated = (hydrated ^. #streamVersion, (codec ^. #encode) (hydrated ^. #state, hydrated ^. #registers))
      forM_ [2, 3, 4] $ \amount -> do
        Right (Right _) <- Store.runStoreIO storeHandle (runCommand options snapshotCounterEventStream target (Add amount))
        pure ()
      Right (Right (fromSeed, source)) <- Store.runStoreIO storeHandle (hydrateWithSource options definition target)
      Right (Right ordinary) <- Store.runStoreIO storeHandle (hydrate options definition target)
      Right (Right full) <- Store.runStoreIO storeHandle (hydrateFull options definition target)
      source `shouldBe` FromSnapshot (StreamVersion 2)
      image fromSeed `shouldBe` image full
      image ordinary `shouldBe` image full
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $
            Tx.statement ("inspection-hydration-source", Aeson.String "bad") corruptSnapshotStateStmt
      Right (Right (fallback, fallbackSource)) <- Store.runStoreIO storeHandle (hydrateWithSource options definition target)
      fallbackSource `shouldSatisfy` (\case FullReplay (SnapshotMissed (SnapshotDecodeFailed _)) -> True; _ -> False)
      image fallback `shouldBe` image full

    it "distinguishes absent snapshot streams and no codec during inspection hydration" $ \storeHandle -> do
      Right (Right (_, noCodec)) <-
        Store.runStoreIO storeHandle $
          hydrateWithSource inspectionRunCommandOptions (unvalidated counterEventStream) (stream "inspection-no-codec")
      noCodec `shouldBe` FullReplay NoStateCodec
      Right (Right (_, absent)) <-
        Store.runStoreIO storeHandle $
          hydrateWithSource inspectionRunCommandOptions (unvalidated snapshotCounterEventStream) (stream "inspection-absent-seed")
      absent `shouldBe` FullReplay (SnapshotMissed SnapshotNoStream)
      (inspectionRunCommandOptions ^. #seedVerifySampleRate) `shouldBe` 0
      (inspectionRunCommandOptions ^. #verifyReplayOnAppend) `shouldBe` False

    it "observes absent and present snapshots with a database clock" $ \storeHandle -> do
      let target = stream "inspection-snapshot-clock" :: Stream SnapshotCounterEventStream
      Right (Right _) <- Store.runStoreIO storeHandle (runCommand inspectionRunCommandOptions snapshotCounterEventStream target (Add 2))
      Right (Just sid) <- Store.runStoreIO storeHandle (Store.lookupStreamId (StreamName "inspection-snapshot-clock"))
      Right absent <- Store.runStoreIO storeHandle (observeSnapshotRow sid)
      (absent ^. #row) `shouldBe` Nothing
      Right (Right _) <- Store.runStoreIO storeHandle (runCommand inspectionRunCommandOptions snapshotCounterEventStream target (Add 3))
      Right observed <- Store.runStoreIO storeHandle (observeSnapshotRow sid)
      case (observed ^. #row) of
        Nothing -> expectationFailure "expected snapshot observation"
        Just row -> do
          (row ^. #streamVersion) `shouldBe` StreamVersion 2
          (observed ^. #observedAt) `shouldSatisfy` (>= (row ^. #updatedAt))

    it "hydrates from snapshot and replays only the tail" $ \storeHandle -> do
      (exporter, metricsRef) <- inMemoryMetricExporter
      (provider, _env) <-
        createMeterProvider
          emptyMaterializedResources
          defaultSdkMeterProviderOptions {metricExporter = Just exporter}
      meter <- getMeter provider Telemetry.keiroInstrumentationLibrary
      keiroMetrics <- Telemetry.newKeiroMetrics meter
      let target = stream "snapshot-tail-hydration" :: Stream SnapshotCounterEventStream
          options = defaultRunCommandOptions & #metrics ?~ keiroMetrics
      Right (Right _) <-
        Store.runStoreIO storeHandle $
          runCommand options snapshotCounterEventStream target (Add 2)
      Right (Right _) <-
        Store.runStoreIO storeHandle $
          runCommand options snapshotCounterEventStream target (Add 3)
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $
            Tx.statement
              ( "snapshot-tail-hydration",
                (defaultStateCodec @SnapshotCounterRegs @CounterState 1 ^. #encode)
                  (Counting, RCons (Proxy @"lastAmount") 4 RNil)
              )
              corruptSnapshotStateStmt
      result <-
        Store.runStoreIO storeHandle $
          runCommand options guardedSnapshotCounterEventStream target (Add 4)
      case result of
        Right (Right commandResult) ->
          commandResult ^. #streamVersion `shouldBe` StreamVersion 3
        other -> expectationFailure ("expected snapshot-assisted command, got " <> show other)
      _ <- forceFlushMeterProvider provider Nothing
      exported <- readIORef metricsRef
      lookup "keiro.snapshot.read.hits" (flattenScalarPoints exported) `shouldBe` Just (IntNumber 1)

    it "falls back when snapshot JSON is corrupt" $ \storeHandle -> do
      (exporter, metricsRef) <- inMemoryMetricExporter
      (provider, _env) <-
        createMeterProvider
          emptyMaterializedResources
          defaultSdkMeterProviderOptions {metricExporter = Just exporter}
      meter <- getMeter provider Telemetry.keiroInstrumentationLibrary
      keiroMetrics <- Telemetry.newKeiroMetrics meter
      let target = stream "snapshot-corrupt-json" :: Stream SnapshotCounterEventStream
          options = defaultRunCommandOptions & #metrics ?~ keiroMetrics
      Right (Right _) <-
        Store.runStoreIO storeHandle $
          runCommand options snapshotCounterEventStream target (Add 2)
      Right (Right _) <-
        Store.runStoreIO storeHandle $
          runCommand options snapshotCounterEventStream target (Add 3)
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $
            Tx.statement ("snapshot-corrupt-json", Aeson.String "bad") corruptSnapshotStateStmt
      result <-
        Store.runStoreIO storeHandle $
          runCommand options snapshotCounterEventStream target (Add 4)
      case result of
        Right (Right commandResult) ->
          commandResult ^. #streamVersion `shouldBe` StreamVersion 3
        other -> expectationFailure ("expected corrupt snapshot fallback, got " <> show other)
      _ <- forceFlushMeterProvider provider Nothing
      exported <- readIORef metricsRef
      let scalars = flattenScalarPoints exported
      lookup "keiro.snapshot.decode.failures" scalars `shouldBe` Just (IntNumber 1)
      lookup "keiro.snapshot.read.misses" scalars `shouldBe` Just (IntNumber 3)

    it "falls back when shape hash mismatches" $ \storeHandle -> do
      (exporter, metricsRef) <- inMemoryMetricExporter
      (provider, _env) <-
        createMeterProvider
          emptyMaterializedResources
          defaultSdkMeterProviderOptions {metricExporter = Just exporter}
      meter <- getMeter provider Telemetry.keiroInstrumentationLibrary
      keiroMetrics <- Telemetry.newKeiroMetrics meter
      let target = stream "snapshot-shape-mismatch" :: Stream SnapshotCounterEventStream
          options = defaultRunCommandOptions & #metrics ?~ keiroMetrics
      Right (Right _) <-
        Store.runStoreIO storeHandle $
          runCommand options snapshotCounterEventStream target (Add 2)
      Right (Right _) <-
        Store.runStoreIO storeHandle $
          runCommand options snapshotCounterEventStream target (Add 3)
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $
            Tx.statement ("snapshot-shape-mismatch", "stale-shape") corruptSnapshotShapeStmt
      result <-
        Store.runStoreIO storeHandle $
          runCommand options snapshotCounterEventStream target (Add 4)
      case result of
        Right (Right commandResult) ->
          commandResult ^. #streamVersion `shouldBe` StreamVersion 3
        other -> expectationFailure ("expected stale shape fallback, got " <> show other)
      _ <- forceFlushMeterProvider provider Nothing
      exported <- readIORef metricsRef
      let scalars = flattenScalarPoints exported
      lookup "keiro.snapshot.read.misses" scalars `shouldBe` Just (IntNumber 3)
      lookup "keiro.snapshot.decode.failures" scalars `shouldBe` Nothing

    it "invalidates a snapshot when the control-state shape changes" $ \storeHandle -> do
      let targetStreamName = StreamName "snapshot-state-shape-change"
          target = stream "snapshot-state-shape-change" :: Stream SnapshotCounterEventStream
      Right (Right _) <-
        Store.runStoreIO storeHandle $
          runCommand defaultRunCommandOptions snapshotCounterEventStream target (Add 2)
      Right (Right _) <-
        Store.runStoreIO storeHandle $
          runCommand defaultRunCommandOptions snapshotCounterEventStream target (Add 3)
      lookupResult <-
        Store.runStoreIO storeHandle $
          lookupSnapshotSeed
            targetStreamName
            (defaultStateCodec @SnapshotCounterRegs @CounterStateV2 1)
      case lookupResult of
        Right (SnapshotUnavailable SnapshotNotFound) -> pure ()
        _ -> expectationFailure "expected the changed control-state shape to miss the stored snapshot"

    it "uses the fold fingerprint as a snapshot discriminator" $ \storeHandle -> do
      let targetStreamName = StreamName "snapshot-fold-fingerprint-lookup"
          target = stream "snapshot-fold-fingerprint-lookup" :: Stream SnapshotCounterEventStream
          foldV1Codec =
            defaultStateCodecWithFold
              @SnapshotCounterRegs
              @CounterState
              (FoldVersion "fold-v1")
              1
          foldV2Codec =
            defaultStateCodecWithFold
              @SnapshotCounterRegs
              @CounterState
              (FoldVersion "fold-v2")
              1
      Right (Right _) <-
        Store.runStoreIO storeHandle $
          runCommand defaultRunCommandOptions foldV1SnapshotCounterEventStream target (Add 2)
      Right (Right _) <-
        Store.runStoreIO storeHandle $
          runCommand defaultRunCommandOptions foldV1SnapshotCounterEventStream target (Add 3)
      sameFingerprint <- Store.runStoreIO storeHandle $ lookupSnapshotSeed targetStreamName foldV1Codec
      case sameFingerprint of
        Right (SnapshotHit seed) -> seed ^. #streamVersion `shouldBe` StreamVersion 2
        _ -> expectationFailure "expected an equal fold fingerprint to reuse the snapshot"
      changedFingerprint <- Store.runStoreIO storeHandle $ lookupSnapshotSeed targetStreamName foldV2Codec
      case changedFingerprint of
        Right (SnapshotUnavailable SnapshotNotFound) -> pure ()
        _ -> expectationFailure "expected a changed fold fingerprint to miss the snapshot"

    it "composes the hand-owned fold version into the state discriminator" $ \_storeHandle -> do
      let plain = defaultStateCodec @SnapshotCounterRegs @CounterState 1
          withFold =
            defaultStateCodecWithFold
              @SnapshotCounterRegs
              @CounterState
              (FoldVersion "fold-v1")
              1
      withFold ^. #stateShapeHash `shouldBe` (plain ^. #stateShapeHash <> ";fold=fold-v1")
      withFold ^. #stateCodecVersion `shouldBe` plain ^. #stateCodecVersion
      withFold ^. #shapeHash `shouldBe` plain ^. #shapeHash

    it "full-replays under a changed fold and persists the new discriminator" $ \storeHandle -> do
      let targetStreamName = "snapshot-fold-fingerprint-e2e"
          target = stream targetStreamName :: Stream SnapshotCounterEventStream
          candidateCodec =
            defaultStateCodecWithFold
              @SnapshotCounterRegs
              @CounterState
              (FoldVersion "fold-v2")
              1
      Right (Right _) <-
        Store.runStoreIO storeHandle $
          runCommand defaultRunCommandOptions foldV1SnapshotCounterEventStream target (Add 2)
      Right (Right _) <-
        Store.runStoreIO storeHandle $
          runCommand defaultRunCommandOptions foldV1SnapshotCounterEventStream target (Add 3)
      case Keiki.applyEventsEither
        foldV2SnapshotCounterTransducer
        (Counting, RCons (Proxy @"lastAmount") 0 RNil)
        [CounterAdded 2, CounterAdded 3] of
        Right (_, RCons _ fullReplayLastAmount RNil) ->
          fullReplayLastAmount `shouldBe` 4
        Left failure ->
          expectationFailure ("expected full replay under fold v2, got " <> show failure)
      candidateResult <-
        Store.runStoreIO storeHandle $
          runCommand defaultRunCommandOptions foldV2SnapshotCounterEventStream target (Add 104)
      case candidateResult of
        Right (Right result) -> do
          result ^. #streamVersion `shouldBe` StreamVersion 3
          result ^. #eventsAppended `shouldBe` 1
        other -> expectationFailure ("expected changed-fold full replay to accept probe command, got " <> show other)
      Right storedStateShape <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $
            Tx.statement targetStreamName snapshotStateShapeForStreamStmt
      storedStateShape `shouldBe` Just (candidateCodec ^. #stateShapeHash)

    it "pins the manual-contract hazard when fold logic changes without a discriminator bump" $ \storeHandle -> do
      let targetStreamName = StreamName "snapshot-fold-manual-contract"
          target = stream "snapshot-fold-manual-contract" :: Stream SnapshotCounterEventStream
          unchangedCodec =
            defaultStateCodecWithFold
              @SnapshotCounterRegs
              @CounterState
              (FoldVersion "fold-v1")
              1
      Right (Right _) <-
        Store.runStoreIO storeHandle $
          runCommand defaultRunCommandOptions foldV1SnapshotCounterEventStream target (Add 2)
      Right (Right _) <-
        Store.runStoreIO storeHandle $
          runCommand defaultRunCommandOptions foldV1SnapshotCounterEventStream target (Add 3)
      staleSeed <- Store.runStoreIO storeHandle $ lookupSnapshotSeed targetStreamName unchangedCodec
      case staleSeed of
        Right (SnapshotHit seed) ->
          case seed ^. #registers of
            RCons _ staleLastAmount RNil -> staleLastAmount `shouldBe` 3
        _ -> expectationFailure "expected the unchanged discriminator to serve the stale seed"
      residualResult <-
        Store.runStoreIO storeHandle $
          runCommand defaultRunCommandOptions foldV2WithoutFingerprintBumpEventStream target (Add 104)
      residualResult `shouldBe` Right (Left CommandRejected)

    it "samples a stale accepted seed without failing the command or writing a snapshot" $ \storeHandle -> do
      (exporter, metricsRef) <- inMemoryMetricExporter
      (provider, _env) <-
        createMeterProvider
          emptyMaterializedResources
          defaultSdkMeterProviderOptions {metricExporter = Just exporter}
      meter <- getMeter provider Telemetry.keiroInstrumentationLibrary
      keiroMetrics <- Telemetry.newKeiroMetrics meter
      let targetName = "snapshot-seed-sampled-divergence"
          target = stream targetName :: Stream SnapshotCounterEventStream
          candidateStream :: ValidatedSnapshotCounterEventStream
          candidateStream =
            mkEventStreamOrThrow
              "snapshot-counter-fold-v2-sampled"
              (foldV2WithoutFingerprintBumpEventStreamDef & #snapshotPolicy .~ Never)
          options =
            defaultRunCommandOptions
              & #metrics
              ?~ keiroMetrics
              & #seedVerifySampleRate
              .~ 1
      Right (Right _) <-
        Store.runStoreIO storeHandle $
          runCommand defaultRunCommandOptions foldV1SnapshotCounterEventStream target (Add 2)
      Right (Right _) <-
        Store.runStoreIO storeHandle $
          runCommand defaultRunCommandOptions foldV1SnapshotCounterEventStream target (Add 3)
      result <-
        Store.runStoreIO storeHandle $
          runCommand options candidateStream target (Add 4)
      case result of
        Right (Right commandResult) -> do
          commandResult ^. #streamVersion `shouldBe` StreamVersion 3
          commandResult ^. #eventsAppended `shouldBe` 1
        other -> expectationFailure ("expected sampled verification to stay advisory, got " <> show other)
      observed <-
        timeout 5_000_000 $
          let awaitDivergence = do
                _ <- forceFlushMeterProvider provider Nothing
                exported <- readIORef metricsRef
                case lookup "keiro.snapshot.seed.divergence" (flattenScalarPoints exported) of
                  Just (IntNumber 1) -> pure ()
                  _ -> threadDelay 10_000 >> awaitDivergence
           in awaitDivergence
      observed `shouldBe` Just ()
      Right snapshotVersion <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $
            Tx.statement targetName snapshotVersionForStreamStmt
      snapshotVersion `shouldBe` Just (StreamVersion 2)

    it "bounds sampled full replays to one process-wide task and counts skipped samples" $ \storeHandle -> do
      (exporter, metricsRef) <- inMemoryMetricExporter
      (provider, _env) <-
        createMeterProvider emptyMaterializedResources defaultSdkMeterProviderOptions {metricExporter = Just exporter}
      meter <- getMeter provider Telemetry.keiroInstrumentationLibrary
      keiroMetrics <- Telemetry.newKeiroMetrics meter
      let targetName = "snapshot-seed-verification-bounded"
          target = stream targetName :: Stream SnapshotCounterEventStream
          candidateStream =
            mkEventStreamOrThrow
              "snapshot-counter-fold-v2-bounded"
              (foldV2WithoutFingerprintBumpEventStreamDef & #snapshotPolicy .~ Never)
          options =
            defaultRunCommandOptions
              & #metrics
              ?~ keiroMetrics
              & #seedVerifySampleRate
              .~ 1
              & #seedVerifyInFlightLimit
              .~ 1
      seedLongSnapshotCounter storeHandle target 10000
      baselineThreads <- length <$> listThreads
      threadCounts <- forM [1 .. 20 :: Int] $ \_ -> do
        result <- Store.runStoreIO storeHandle $ runCommand options candidateStream target (Add 1)
        case result of
          Right (Right commandResult) -> commandResult ^. #eventsAppended `shouldBe` 1
          other -> expectationFailure ("sampled command failed: " <> show other)
        length <$> listThreads
      maximum threadCounts `shouldSatisfy` (<= baselineThreads + 2)
      observed <- timeout 15_000_000 $ do
        let awaitCounts = do
              _ <- forceFlushMeterProvider provider Nothing
              exported <- readIORef metricsRef
              let points = reverse (flattenScalarPoints exported)
                  count name = case lookup name points of
                    Just (IntNumber n) -> n
                    _ -> 0
                  skipped = count "keiro.snapshot.seed.skipped"
                  diverged = count "keiro.snapshot.seed.divergence"
              if skipped + diverged == 20
                then pure (skipped, diverged)
                else threadDelay 10_000 >> awaitCounts
        awaitCounts
      case observed of
        Just (skipped, diverged) -> do
          skipped `shouldSatisfy` (> 0)
          diverged `shouldSatisfy` (> 0)
        Nothing -> expectationFailure "sampled verifications did not finish or account for all twenty commands"

    it "allows unbounded sampled verification when the limit is zero" $ \storeHandle -> do
      (exporter, metricsRef) <- inMemoryMetricExporter
      (provider, _env) <-
        createMeterProvider emptyMaterializedResources defaultSdkMeterProviderOptions {metricExporter = Just exporter}
      meter <- getMeter provider Telemetry.keiroInstrumentationLibrary
      keiroMetrics <- Telemetry.newKeiroMetrics meter
      let target = stream "snapshot-seed-verification-unbounded" :: Stream SnapshotCounterEventStream
          candidateStream =
            mkEventStreamOrThrow
              "snapshot-counter-fold-v2-unbounded"
              (foldV2WithoutFingerprintBumpEventStreamDef & #snapshotPolicy .~ Never)
          options =
            defaultRunCommandOptions
              & #metrics
              ?~ keiroMetrics
              & #seedVerifySampleRate
              .~ 1
              & #seedVerifyInFlightLimit
              .~ 0
      seedLongSnapshotCounter storeHandle target 1000
      forM_ [1 .. 4 :: Int] $ \_ -> do
        Right (Right result) <- Store.runStoreIO storeHandle $ runCommand options candidateStream target (Add 1)
        result ^. #eventsAppended `shouldBe` 1
      observed <- timeout 10_000_000 $ do
        let awaitCounts = do
              _ <- forceFlushMeterProvider provider Nothing
              exported <- readIORef metricsRef
              case lookup "keiro.snapshot.seed.divergence" (reverse (flattenScalarPoints exported)) of
                Just (IntNumber 4) -> pure ()
                _ -> threadDelay 10_000 >> awaitCounts
        awaitCounts
      observed `shouldBe` Just ()
      _ <- forceFlushMeterProvider provider Nothing
      exported <- readIORef metricsRef
      lookup "keiro.snapshot.seed.skipped" (flattenScalarPoints exported) `shouldBe` Nothing

    it "releases a verification slot after an unexpected replay exception" $ \storeHandle -> do
      (exporter, metricsRef) <- inMemoryMetricExporter
      (provider, _env) <-
        createMeterProvider emptyMaterializedResources defaultSdkMeterProviderOptions {metricExporter = Just exporter}
      meter <- getMeter provider Telemetry.keiroInstrumentationLibrary
      keiroMetrics <- Telemetry.newKeiroMetrics meter
      let target = stream "snapshot-seed-verification-failed" :: Stream SnapshotCounterEventStream
          candidateStream =
            mkEventStreamOrThrow
              "snapshot-counter-fold-v1-broken-replay"
              ( foldV1SnapshotCounterEventStreamDef
                  & #eventCodec
                  .~ ( counterCodec
                         & #decode
                         .~ ( \eventType value ->
                                case parseCounterEvent eventType value of
                                  Right (CounterAdded 2) -> error "intentional seed verification replay failure"
                                  decoded -> decoded
                            )
                     )
                  & #snapshotPolicy
                  .~ Never
              )
          options =
            defaultRunCommandOptions
              & #metrics
              ?~ keiroMetrics
              & #seedVerifySampleRate
              .~ 1
              & #seedVerifyInFlightLimit
              .~ 1
      Right (Right _) <- Store.runStoreIO storeHandle $ runCommand defaultRunCommandOptions foldV1SnapshotCounterEventStream target (Add 2)
      Right (Right _) <- Store.runStoreIO storeHandle $ runCommand defaultRunCommandOptions foldV1SnapshotCounterEventStream target (Add 3)
      forM_ [1 .. 2 :: Int] $ \expected -> do
        Right (Right _) <- Store.runStoreIO storeHandle $ runCommand options candidateStream target (Add 4)
        observed <- timeout 5_000_000 $ do
          let awaitFailure = do
                _ <- forceFlushMeterProvider provider Nothing
                exported <- readIORef metricsRef
                case lookup "keiro.snapshot.seed.verification.failed" (reverse (flattenScalarPoints exported)) of
                  Just (IntNumber count) | count == fromIntegral expected -> pure ()
                  _ -> threadDelay 10_000 >> awaitFailure
          awaitFailure
        observed `shouldBe` Just ()

    it "disables sampled seed verification at rate zero" $ \storeHandle -> do
      (exporter, metricsRef) <- inMemoryMetricExporter
      (provider, _env) <-
        createMeterProvider
          emptyMaterializedResources
          defaultSdkMeterProviderOptions {metricExporter = Just exporter}
      meter <- getMeter provider Telemetry.keiroInstrumentationLibrary
      keiroMetrics <- Telemetry.newKeiroMetrics meter
      let targetName = "snapshot-seed-sampling-disabled"
          target = stream targetName :: Stream SnapshotCounterEventStream
          candidateStream :: ValidatedSnapshotCounterEventStream
          candidateStream =
            mkEventStreamOrThrow
              "snapshot-counter-fold-v2-sampling-disabled"
              (foldV2WithoutFingerprintBumpEventStreamDef & #snapshotPolicy .~ Never)
          options =
            defaultRunCommandOptions
              & #metrics
              ?~ keiroMetrics
              & #seedVerifySampleRate
              .~ 0
      Right (Right _) <-
        Store.runStoreIO storeHandle $
          runCommand defaultRunCommandOptions foldV1SnapshotCounterEventStream target (Add 2)
      Right (Right _) <-
        Store.runStoreIO storeHandle $
          runCommand defaultRunCommandOptions foldV1SnapshotCounterEventStream target (Add 3)
      Right (Right commandResult) <-
        Store.runStoreIO storeHandle $
          runCommand options candidateStream target (Add 4)
      commandResult ^. #streamVersion `shouldBe` StreamVersion 3
      threadDelay 100_000
      _ <- forceFlushMeterProvider provider Nothing
      exported <- readIORef metricsRef
      lookup "keiro.snapshot.seed.divergence" (flattenScalarPoints exported) `shouldBe` Nothing
      Right snapshotVersion <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $
            Tx.statement targetName snapshotVersionForStreamStmt
      snapshotVersion `shouldBe` Just (StreamVersion 2)

    it "falls back after operator truncation" $ \storeHandle -> do
      (exporter, metricsRef) <- inMemoryMetricExporter
      (provider, _env) <-
        createMeterProvider
          emptyMaterializedResources
          defaultSdkMeterProviderOptions {metricExporter = Just exporter}
      meter <- getMeter provider Telemetry.keiroInstrumentationLibrary
      keiroMetrics <- Telemetry.newKeiroMetrics meter
      let target = stream "snapshot-operator-truncate" :: Stream SnapshotCounterEventStream
          options = defaultRunCommandOptions & #metrics ?~ keiroMetrics
      Right (Right _) <-
        Store.runStoreIO storeHandle $
          runCommand options snapshotCounterEventStream target (Add 2)
      Right (Right _) <-
        Store.runStoreIO storeHandle $
          runCommand options snapshotCounterEventStream target (Add 3)
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $
            Tx.sql "TRUNCATE keiro.keiro_snapshots"
      result <-
        Store.runStoreIO storeHandle $
          runCommand options snapshotCounterEventStream target (Add 4)
      case result of
        Right (Right commandResult) ->
          commandResult ^. #streamVersion `shouldBe` StreamVersion 3
        other -> expectationFailure ("expected truncation fallback, got " <> show other)
      _ <- forceFlushMeterProvider provider Nothing
      exported <- readIORef metricsRef
      let scalars = flattenScalarPoints exported
      lookup "keiro.snapshot.read.misses" scalars `shouldBe` Just (IntNumber 3)
      lookup "keiro.snapshot.decode.failures" scalars `shouldBe` Nothing

    it "writes snapshots after applying a complete multi-event command batch" $ \storeHandle -> do
      let target = stream "snapshot-multi-event-batch" :: Stream SnapshotCounterEventStream
      result <-
        Store.runStoreIO storeHandle $
          runCommand defaultRunCommandOptions multiSnapshotCounterEventStream target (Add 9)
      case result of
        Right (Right commandResult) -> do
          commandResult ^. #streamVersion `shouldBe` StreamVersion 2
          commandResult ^. #eventsAppended `shouldBe` 2
        other -> expectationFailure ("expected multi-event snapshot command, got " <> show other)
      Right snapshotVersion <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $
            Tx.statement "snapshot-multi-event-batch" snapshotVersionForStreamStmt
      snapshotVersion `shouldBe` Just (StreamVersion 2)

    it "writes a snapshot when a multi-event append crosses an Every boundary" $ \storeHandle -> do
      let target = stream "snapshot-multi-event-crosses-boundary" :: Stream SnapshotCounterEventStream
          boundaryEventStream :: SnapshotCounterEventStream
          boundaryEventStream =
            snapshotCounterEventStreamDef
              & #transducer
              .~ multiSnapshotCounterTransducer
              & #snapshotPolicy
              .~ Every 3
          validatedBoundaryEventStream = mkEventStreamOrThrow "snapshot-multi-event-crosses-boundary" boundaryEventStream
      Right (Right _) <-
        Store.runStoreIO storeHandle $
          runCommand defaultRunCommandOptions validatedBoundaryEventStream target (Add 2)
      Right firstSnapshotVersion <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $
            Tx.statement "snapshot-multi-event-crosses-boundary" snapshotVersionForStreamStmt
      firstSnapshotVersion `shouldBe` Nothing
      result <-
        Store.runStoreIO storeHandle $
          runCommand defaultRunCommandOptions validatedBoundaryEventStream target (Add 3)
      case result of
        Right (Right commandResult) ->
          commandResult ^. #streamVersion `shouldBe` StreamVersion 4
        other -> expectationFailure ("expected successful boundary-crossing command, got " <> show other)
      Right snapshotVersion <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $
            Tx.statement "snapshot-multi-event-crosses-boundary" snapshotVersionForStreamStmt
      snapshotVersion `shouldBe` Just (StreamVersion 4)

    it "allows an incompatible snapshot codec to replace a higher-version row" $ \storeHandle -> do
      let target = stream "snapshot-codec-rollback-overwrite" :: Stream SnapshotCounterEventStream
      Right (Right _) <-
        Store.runStoreIO storeHandle $
          runCommand defaultRunCommandOptions snapshotCounterEventStream target (Add 1)
      Right (Right _) <-
        Store.runStoreIO storeHandle $
          runCommand defaultRunCommandOptions snapshotCounterEventStream target (Add 2)
      Right (Right _) <-
        Store.runStoreIO storeHandle $
          runCommand defaultRunCommandOptions snapshotCounterEventStream target (Add 3)
      Right (Right _) <-
        Store.runStoreIO storeHandle $
          runCommand defaultRunCommandOptions snapshotCounterEventStream target (Add 4)
      Right snapshotVersionBefore <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $
            Tx.statement "snapshot-codec-rollback-overwrite" snapshotVersionForStreamStmt
      snapshotVersionBefore `shouldBe` Just (StreamVersion 4)
      let rollbackCodec = defaultStateCodec @SnapshotCounterRegs @CounterState 2
      streamId <-
        Store.runStoreIO storeHandle (Store.lookupStreamId (StreamName "snapshot-codec-rollback-overwrite")) >>= \case
          Right (Just sid) -> pure sid
          other -> expectationFailure ("expected stream id, got " <> show other) *> error "unreachable"
      Right () <-
        Store.runStoreIO storeHandle $
          writeSnapshotRow
            SnapshotWrite
              { streamId = streamId,
                streamVersion = StreamVersion 2,
                state = (rollbackCodec ^. #encode) (Counting, RCons (Proxy @"lastAmount") 2 RNil),
                stateCodecVersion = rollbackCodec ^. #stateCodecVersion,
                regfileShapeHash = rollbackCodec ^. #shapeHash,
                stateShapeHash = rollbackCodec ^. #stateShapeHash
              }
      Right snapshotVersionAfter <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $
            Tx.statement "snapshot-codec-rollback-overwrite" snapshotVersionForStreamStmt
      snapshotVersionAfter `shouldBe` Just (StreamVersion 2)

  describe "Keiro.ReplayAudit" $ around (withFreshStore fixture) $ do
    it "accepts only stream names in the configured category" $ \_ -> do
      ReplayAudit.streamInCategory "counter" (StreamName "counter-one")
        `shouldBe` (Just (Stream.Stream (StreamName "counter-one")) :: Maybe (Stream ()))
      ReplayAudit.streamInCategory "counter" (StreamName "other-one")
        `shouldBe` (Nothing :: Maybe (Stream ()))

    it "catches a removed inverting edge while skipping unaffected streams" $ \storeHandle -> do
      let affectedTarget =
            stream "auditremove-affected" :: Stream CounterEventStream
          unaffectedTarget =
            stream "auditremove-unaffected" :: Stream CounterEventStream
          affected =
            ReplayAudit.AffectedSet
              { affectedEventTypes = Set.singleton (EventType "CounterAdded"),
                includeSnapshotStreams = False
              }
          budget = ReplayAudit.defaultAuditBudget & #parallelism .~ 2
          candidateTarget =
            ReplayAudit.AuditTarget
              { eventStream = auditedCounterEventStream,
                category = "auditremove",
                mkStream = Just . Stream.Stream
              }
          deployedTarget =
            ReplayAudit.AuditTarget
              { eventStream = counterEventStream,
                category = "auditremove",
                mkStream = Just . Stream.Stream
              }
      Right (Right _) <-
        Store.runStoreIO storeHandle $
          runCommand defaultRunCommandOptions counterEventStream affectedTarget (Add 7)
      Right (Right _) <-
        Store.runStoreIO storeHandle $
          runCommand defaultRunCommandOptions auditedCounterEventStream unaffectedTarget (Add 9)

      Right candidateReport <-
        Store.runStoreIO storeHandle $
          ReplayAudit.auditStreams
            (ReplayAudit.AuditTargeted affected)
            budget
            candidateTarget
      candidateReport ^. #streamsSelected `shouldBe` 1
      candidateReport ^. #streamsSkipped `shouldBe` 1
      candidateReport ^. #failures `shouldBe` 1
      candidateReport ^. #divergences `shouldBe` 0
      candidateReport ^. #rejectedStreams `shouldBe` []
      case candidateReport ^. #results of
        [ ReplayAudit.StreamAuditResult
            _
            ( ReplayAudit.ReplayFailed
                (HydrationReplayFailed _ HydrationNoInvertingEdge)
              )
          ] -> pure ()
        other ->
          expectationFailure
            ("expected a no-inverting-edge audit failure, got " <> show other)

      Right deployedReport <-
        Store.runStoreIO storeHandle $
          ReplayAudit.auditStreams
            (ReplayAudit.AuditTargeted affected)
            budget
            deployedTarget
      ReplayAudit.auditExitCode [deployedReport] `shouldBe` 0

      Right eventsAfterAudit <-
        Store.runStoreIO storeHandle $
          Store.readStreamForward
            (StreamName "auditremove-affected")
            (StreamVersion 0)
            10
      Vector.length eventsAfterAudit `shouldBe` 1

    it "proves a replay-only twin preserves the stored guard-tightening history" $ \storeHandle -> do
      let target = stream "divert-audit-replay-only" :: Stream DivertEventStream
          affected =
            ReplayAudit.AffectedSet
              { affectedEventTypes = Set.singleton (EventType "DivertConfirmed"),
                includeSnapshotStreams = False
              }
          budget = ReplayAudit.defaultAuditBudget & #parallelism .~ 1
          auditWith candidate =
            ReplayAudit.auditStreams
              (ReplayAudit.AuditTargeted affected)
              budget
              ReplayAudit.AuditTarget
                { eventStream = candidate,
                  category = "divert",
                  mkStream = Just . Stream.Stream
                }
      Right (Right _) <-
        Store.runStoreIO storeHandle $
          runCommand defaultRunCommandOptions permissiveDivertEventStream target (ConfirmDivert True)

      Right withoutTwin <-
        Store.runStoreIO storeHandle $
          auditWith tightenedDivertEventStream
      withoutTwin ^. #results
        `shouldBe` [ ReplayAudit.StreamAuditResult
                       (StreamName "divert-audit-replay-only")
                       ( ReplayAudit.ReplayFailed
                           (HydrationReplayFailed (StreamVersion 1) HydrationNoInvertingEdge)
                       )
                   ]
      ReplayAudit.auditExitCode [withoutTwin] `shouldBe` 1

      Right withTwin <-
        Store.runStoreIO storeHandle $
          auditWith twinDivertEventStream
      withTwin ^. #results
        `shouldBe` [ ReplayAudit.StreamAuditResult
                       (StreamName "divert-audit-replay-only")
                       ReplayAudit.ReplayOk
                         { ReplayAudit.streamVersion = StreamVersion 1,
                           ReplayAudit.digest = Nothing
                         }
                   ]
      ReplayAudit.auditExitCode [withTwin] `shouldBe` 0

    it "reports a stale accepted snapshot seed as a divergence" $ \storeHandle -> do
      let target =
            stream "auditfold-stale" :: Stream SnapshotCounterEventStream
          auditTarget =
            ReplayAudit.AuditTarget
              { eventStream = foldV2WithoutFingerprintBumpEventStream,
                category = "auditfold",
                mkStream = Just . Stream.Stream
              }
      Right (Right _) <-
        Store.runStoreIO storeHandle $
          runCommand defaultRunCommandOptions foldV1SnapshotCounterEventStream target (Add 7)
      Right (Right _) <-
        Store.runStoreIO storeHandle $
          runCommand defaultRunCommandOptions foldV1SnapshotCounterEventStream target (Add 8)

      Right outcome <-
        Store.runStoreIO storeHandle $
          ReplayAudit.auditStream auditTarget target
      case outcome of
        ReplayAudit.SeedDivergence
          { seedVersion = StreamVersion 2,
            seededDigest,
            fullDigest
          } ->
            seededDigest `shouldNotBe` fullDigest
        other ->
          expectationFailure
            ("expected a stale-seed divergence, got " <> show other)

    it "keeps clean digests stable and resumes without re-auditing" $ \storeHandle -> do
      let targets =
            [ stream "auditclean-one" :: Stream SnapshotCounterEventStream,
              stream "auditclean-two" :: Stream SnapshotCounterEventStream
            ]
          affected =
            ReplayAudit.AffectedSet
              { affectedEventTypes = Set.singleton (EventType "CounterAdded"),
                includeSnapshotStreams = False
              }
          auditTarget =
            ReplayAudit.AuditTarget
              { eventStream = snapshotCounterEventStream,
                category = "auditclean",
                mkStream = Just . Stream.Stream
              }
          unbounded = ReplayAudit.defaultAuditBudget & #parallelism .~ 2
      for_ (zip targets [10, 20]) $ \(target, amount) -> do
        Right (Right _) <-
          Store.runStoreIO storeHandle $
            runCommand defaultRunCommandOptions snapshotCounterEventStream target (Add amount)
        Right (Right _) <-
          Store.runStoreIO storeHandle $
            runCommand defaultRunCommandOptions snapshotCounterEventStream target (Add (amount + 1))
        pure ()

      Right firstFull <-
        Store.runStoreIO storeHandle $
          ReplayAudit.auditStreams ReplayAudit.AuditFull unbounded auditTarget
      Right secondFull <-
        Store.runStoreIO storeHandle $
          ReplayAudit.auditStreams ReplayAudit.AuditFull unbounded auditTarget
      firstFull ^. #streamsSelected `shouldBe` 2
      firstFull ^. #streamsSkipped `shouldBe` 0
      firstFull ^. #results `shouldBe` secondFull ^. #results

      Right firstPage <-
        Store.runStoreIO storeHandle $
          ReplayAudit.auditStreams
            (ReplayAudit.AuditTargeted affected)
            (unbounded & #maxStreams ?~ 1)
            auditTarget
      firstPage ^. #streamsSelected `shouldBe` 1
      firstPage ^. #checkpoint `shouldSatisfy` isJust
      Right secondPage <-
        Store.runStoreIO storeHandle $
          ReplayAudit.auditStreams
            (ReplayAudit.AuditTargeted affected)
            ( unbounded
                & #maxStreams
                ?~ 1
                & #resumeFrom
                .~ (firstPage ^. #checkpoint)
            )
            auditTarget
      secondPage ^. #streamsSelected `shouldBe` 1
      let firstNames = Set.fromList ((^. #streamName) <$> firstPage ^. #results)
          secondNames = Set.fromList ((^. #streamName) <$> secondPage ^. #results)
      Set.disjoint firstNames secondNames `shouldBe` True
      firstNames <> secondNames
        `shouldBe` Set.fromList (Stream.streamName <$> targets)

      Right targeted <-
        Store.runStoreIO storeHandle $
          ReplayAudit.auditStreams
            (ReplayAudit.AuditTargeted affected)
            unbounded
            auditTarget
      targeted ^. #results `shouldBe` firstFull ^. #results

  describe "Keiro.Connection projection schema" $
    around (withFreshResourceStoreWith fixture (withProjectionSchema "app_reads")) $ do
      it "places a read-model table in a configured schema, separate from keiro metadata" $ \(storeHandle, StoreRunner runner) -> do
        -- qualifiedTableName builds the app's fully-qualified data table ref.
        qualifiedTableName placedReadModel `shouldBe` "\"app_reads\".\"placed_counter\""

        -- Create the app schema (opt-in) and the qualified read-model table.
        Right () <-
          Store.runStoreIO storeHandle $ do
            ensureProjectionSchema "app_reads"
            initializeRegisteredReadModel placedReadModel initializePlacedTable

        -- Drive a command with the inline projection that writes the app table.
        let target = stream "placed-in-app-reads" :: Stream CounterEventStream
        result <-
          runner $
            runCommandWithProjections
              defaultRunCommandOptions
              counterEventStream
              target
              (Add 7)
              [placedInlineProjection]
        case result of
          Right (Right _) -> pure ()
          other -> expectationFailure ("expected placed inline projection command, got " <> show other)

        -- Read it back through the configured-schema read model.
        queryResult <-
          Store.runStoreIO storeHandle $
            runQuery Nothing placedReadModel "placed"
        queryResult `shouldBe` Right (Right 7)

        -- Prove placement: the app table is in app_reads, NOT in kiroku, and
        -- Keiro's own metadata (keiro_read_models) is in the keiro schema.
        Right (inApp, inKiroku, keiroMeta) <-
          Store.runStoreIO storeHandle $
            Store.runTransaction $
              (,,)
                <$> Tx.statement ("app_reads", "placed_counter") pgTableCountStmt
                <*> Tx.statement ("kiroku", "placed_counter") pgTableCountStmt
                <*> Tx.statement ("keiro", "keiro_read_models") pgTableCountStmt
        inApp `shouldBe` (1 :: Int)
        inKiroku `shouldBe` (0 :: Int)
        keiroMeta `shouldBe` (1 :: Int)

  describe "Keiro.ReadModel" $ around (withFreshStore fixture) $ do
    it "refuses a retired unmanaged registration before reading the query table" $ \storeHandle -> do
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $
            Tx.sql
              """
              INSERT INTO keiro.keiro_projection_rebuild_groups(group_id,slice_fingerprint,status)
              VALUES ('$legacy-read-model:counter-read-model','$legacy-unmanaged','live');
              INSERT INTO keiro.keiro_read_models(name,version,shape_hash,status,rebuild_group_id)
              VALUES ('counter-read-model',1,'counter-read-model-v1','live','$legacy-read-model:counter-read-model');
              """
      Store.runStoreIO storeHandle (runQuery Nothing counterImmediateReadModel "missing-table")
        `shouldReturn` Right (Left (ReadModelRetiredRegistration "counter-read-model"))

    it "queries inline projection with Eventual consistency" $ \_ ->
      withFreshResourceStore fixture $ \(storeHandle, StoreRunner runner) -> do
        Right () <-
          Store.runStoreIO storeHandle $
            initializeRegisteredReadModel counterReadModel initializeCounterReadModelTable
        let target = stream "read-model-inline" :: Stream CounterEventStream
        result <-
          runner $
            runCommandWithProjections
              defaultRunCommandOptions
              counterEventStream
              target
              (Add 5)
              [counterInlineProjection]
        case result of
          Right (Right commandResult) ->
            commandResult ^. #globalPosition `shouldSatisfy` isJust
          other -> expectationFailure ("expected inline projection command, got " <> show other)
        queryResult <-
          Store.runStoreIO storeHandle $
            runQuery Nothing counterReadModel "inline"
        queryResult `shouldBe` Right (Right 5)
        truthfulResult <-
          Store.runStoreIO storeHandle $
            runQueryWithFreshness Nothing Immediate counterImmediateReadModel "inline"
        truthfulResult `shouldBe` queryResult

    it "reads the minimum checkpoint across consumer-group subscription members" $ \storeHandle -> do
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $ do
            Tx.statement ("counter-read-model-sub", 1, 7) upsertSubscriptionCursorMemberStmt
            Tx.statement ("counter-read-model-sub", 2, 3) upsertSubscriptionCursorMemberStmt
      position <-
        Store.runStoreIO storeHandle $
          readSubscriptionPosition "counter-read-model-sub"
      position `shouldBe` Right (Just (GlobalPosition 3))

    it "returns no subscription position for an empty durable inventory" $ \_ -> do
      let inventory =
            KirokuSub.SubscriptionCheckpointInventory
              (GlobalPosition 17)
              Vector.empty
      subscriptionPositionFromInventory (SubscriptionName "missing") inventory
        `shouldBe` Nothing

    it "returns the newest visible position after a stream is hard deleted" $ \storeHandle -> do
      let target = stream "read-model-captured-head" :: Stream CounterEventStream
      Right (Right commandResult) <-
        Store.runStoreIO storeHandle $
          runCommand defaultRunCommandOptions counterEventStream target (Add 1)
      capturedPosition <- case commandResult ^. #globalPosition of
        Just position -> pure position
        Nothing -> expectationFailure "expected command global position" *> error "unreachable"
      Right (Just _) <-
        Store.runStoreIO storeHandle $
          Store.hardDeleteStream (StreamName "read-model-captured-head")
      observedHead <- Store.runStoreIO storeHandle storeHeadPosition
      observedHead `shouldBe` Right (GlobalPosition 0)
      Right (KirokuSub.SubscriptionCheckpointInventory authoritativePosition _) <-
        Store.runStoreIO storeHandle Store.subscriptionCheckpointInventory
      authoritativePosition `shouldBe` capturedPosition

    it "WaitForHead returns immediately on an empty log" $ \storeHandle -> do
      Right () <-
        Store.runStoreIO storeHandle $
          initializeRegisteredReadModel counterReadModel initializeCounterReadModelTable
      queryResult <-
        Store.runStoreIO storeHandle $
          runQueryWithFreshness Nothing (WaitForHead EntireVisibleLog) counterReadModel "empty"
      queryResult `shouldBe` Right (Right 0)
      truthfulResult <-
        Store.runStoreIO storeHandle $
          runQueryWithFreshness
            Nothing
            (WaitForHead EntireVisibleLog)
            counterCursorReadModel
            "empty"
      truthfulResult `shouldBe` queryResult

    it "rejects truthful waits when an immediate inline model has no cursor" $ \storeHandle -> do
      Right () <-
        Store.runStoreIO storeHandle $
          initializeRegisteredReadModel counterImmediateReadModel initializeCounterReadModelTable
      queryResult <-
        Store.runStoreIO storeHandle $
          runQueryWithFreshness
            Nothing
            (WaitForHead EntireVisibleLog)
            counterImmediateReadModel
            "inline"
      queryResult
        `shouldBe` Right
          ( Left
              ( ReadModelMissingCursor
                  "counter-read-model"
                  (WaitForHead EntireVisibleLog)
              )
          )

    it "waitFor fails fast on a cursorless model instead of burning the timeout" $ \storeHandle -> do
      (exporter, metricsRef) <- inMemoryMetricExporter
      (provider, _env) <-
        createMeterProvider
          emptyMaterializedResources
          defaultSdkMeterProviderOptions {metricExporter = Just exporter}
      meter <- getMeter provider Telemetry.keiroInstrumentationLibrary
      keiroMetrics <- Telemetry.newKeiroMetrics meter
      startedAt <- getCurrentTime
      waitResult <-
        Store.runStoreIO storeHandle $
          waitFor (Just keiroMetrics) defaultHeadWaitOptions counterImmediateReadModel (GlobalPosition 5)
      finishedAt <- getCurrentTime
      waitResult
        `shouldBe` Right
          ( Left
              ( ReadModelMissingCursor
                  "counter-read-model"
                  (WaitForPosition (defaultHeadWaitOptions & #target ?~ GlobalPosition 5))
              )
          )
      diffUTCTime finishedAt startedAt `shouldSatisfy` (< 2)
      _ <- forceFlushMeterProvider provider Nothing
      exported <- readIORef metricsRef
      lookup "keiro.projection.wait.timeouts" (flattenScalarPoints exported) `shouldBe` Nothing

    it "head and position waits fail fast on a cursorless model" $ \storeHandle -> do
      (exporter, metricsRef) <- inMemoryMetricExporter
      (provider, _env) <-
        createMeterProvider
          emptyMaterializedResources
          defaultSdkMeterProviderOptions {metricExporter = Just exporter}
      meter <- getMeter provider Telemetry.keiroInstrumentationLibrary
      keiroMetrics <- Telemetry.newKeiroMetrics meter
      Right () <-
        Store.runStoreIO storeHandle $
          initializeRegisteredReadModel counterImmediateReadModel initializeCounterReadModelTable
      let target = stream "read-model-cursorless-strong" :: Stream CounterEventStream
      Right (Right _) <-
        Store.runStoreIO storeHandle $
          runCommand defaultRunCommandOptions counterEventStream target (Add 5)
      startedAt <- getCurrentTime
      strongResult <-
        Store.runStoreIO storeHandle $
          runQueryWithFreshness (Just keiroMetrics) (WaitForHead EntireVisibleLog) counterImmediateReadModel "inline"
      finishedAt <- getCurrentTime
      strongResult
        `shouldBe` Right
          (Left (ReadModelMissingCursor "counter-read-model" (WaitForHead EntireVisibleLog)))
      diffUTCTime finishedAt startedAt `shouldSatisfy` (< 2)
      truthfulResult <-
        Store.runStoreIO storeHandle $
          runQueryWithFreshness Nothing (WaitForHead EntireVisibleLog) counterImmediateReadModel "inline"
      truthfulResult `shouldBe` strongResult
      positionResult <-
        Store.runStoreIO storeHandle $
          runQueryWithFreshness
            (Just keiroMetrics)
            (WaitForPosition (fastWaitOptions & #target .~ Just (GlobalPosition 5)))
            counterImmediateReadModel
            "inline"
      positionResult
        `shouldBe` Right
          ( Left
              ( ReadModelMissingCursor
                  "counter-read-model"
                  (WaitForPosition (fastWaitOptions & #target .~ Just (GlobalPosition 5)))
              )
          )
      _ <- forceFlushMeterProvider provider Nothing
      exported <- readIORef metricsRef
      lookup "keiro.projection.wait.timeouts" (flattenScalarPoints exported) `shouldBe` Nothing

    it "WaitForHead returns immediately when the subscription is already at the store head" $ \_ ->
      withFreshResourceStore fixture $ \(storeHandle, StoreRunner runner) -> do
        Right () <-
          Store.runStoreIO storeHandle $
            initializeRegisteredReadModel counterReadModel initializeCounterReadModelTable
        let target = stream "read-model-strong-at-head" :: Stream CounterEventStream
        Right (Right commandResult) <-
          runner $
            runCommandWithProjections
              defaultRunCommandOptions
              counterEventStream
              target
              (Add 5)
              [counterInlineProjection]
        globalPosition <- case commandResult ^. #globalPosition of
          Just position -> pure position
          Nothing -> expectationFailure "expected command global position" *> error "unreachable"
        Right () <-
          Store.runStoreIO storeHandle $
            Store.runTransaction $
              Tx.statement ("counter-read-model-sub", globalPositionToInt globalPosition) upsertSubscriptionCursorStmt
        queryResult <-
          Store.runStoreIO storeHandle $
            runQueryWithFreshness Nothing (WaitForHead EntireVisibleLog) counterReadModel "inline"
        queryResult `shouldBe` Right (Right 5)

    it "WaitForHead blocks until the subscription reaches the store head captured at query start" $ \_ ->
      withFreshResourceStore fixture $ \(storeHandle, StoreRunner runner) -> do
        Right () <-
          Store.runStoreIO storeHandle $
            initializeRegisteredReadModel counterReadModel initializeCounterReadModelTable
        let target = stream "read-model-strong-blocking" :: Stream CounterEventStream
        Right (Right commandResult) <-
          runner $
            runCommandWithProjections
              defaultRunCommandOptions
              counterEventStream
              target
              (Add 6)
              [counterInlineProjection]
        globalPosition <- case commandResult ^. #globalPosition of
          Just position -> pure position
          Nothing -> expectationFailure "expected command global position" *> error "unreachable"
        _ <- forkIO $ do
          threadDelay 20000
          advanced <-
            Store.runStoreIO storeHandle $
              Store.runTransaction $
                Tx.statement ("counter-read-model-sub", globalPositionToInt globalPosition) upsertSubscriptionCursorStmt
          case advanced of
            Right () -> pure ()
            Left err -> expectationFailure ("failed to advance subscription cursor: " <> show err)
        queryResult <-
          Store.runStoreIO storeHandle $
            runQueryWithFreshness Nothing (WaitForHead EntireVisibleLog) counterReadModel "inline"
        queryResult `shouldBe` Right (Right 6)

    it "WaitForHead return promptly after workflow GC hard-deletes the newest events" $ \_ ->
      withFreshResourceStore fixture $ \(storeHandle, StoreRunner runner) -> do
        Right () <-
          Store.runStoreIO storeHandle $
            initializeRegisteredReadModel counterReadModel initializeCounterReadModelTable
        Right (Right commandResult) <-
          runner $
            runCommandWithProjections
              defaultRunCommandOptions
              counterEventStream
              (stream "read-model-gc-strong" :: Stream CounterEventStream)
              (Add 5)
              [counterInlineProjection]
        visiblePosition <- case commandResult ^. #globalPosition of
          Just position -> pure position
          Nothing -> expectationFailure "expected command global position" *> error "unreachable"
        Right () <-
          Store.runStoreIO storeHandle $
            Store.runTransaction $
              Tx.statement
                ("counter-read-model-sub", globalPositionToInt visiblePosition)
                upsertSubscriptionCursorStmt

        counter <- newIORef (0 :: Int)
        Right (Completed _) <-
          Store.runStoreIO storeHandle $
            runWorkflowWith
              (defaultWorkflowRunOptions & #snapshotPolicy .~ OnTerminal)
              (requireWorkflowName "gc-strong-wf")
              (requireWorkflowId "gsw-1")
              (demoWorkflow counter)
        now <- getCurrentTime
        Right summary <-
          Store.runStoreIO storeHandle $
            WorkflowGc.gcWorkflowsOnce
              (addUTCTime 1 now)
              WorkflowGc.WorkflowGcPolicy {retention = 0, batchSize = 10}
        summary `shouldBe` WorkflowGc.WorkflowGcSummary {scanned = 1, deleted = 1}

        observedHead <- Store.runStoreIO storeHandle storeHeadPosition
        observedHead `shouldBe` Right visiblePosition
        Right (KirokuSub.SubscriptionCheckpointInventory authoritativePosition _) <-
          Store.runStoreIO storeHandle Store.subscriptionCheckpointInventory
        authoritativePosition `shouldSatisfy` (> visiblePosition)

        startedAt <- getCurrentTime
        queryResult <-
          Store.runStoreIO storeHandle $
            runQueryWithFreshness Nothing (WaitForHead EntireVisibleLog) counterReadModel "inline"
        finishedAt <- getCurrentTime
        queryResult `shouldBe` Right (Right 5)
        diffUTCTime finishedAt startedAt `shouldSatisfy` (< 2)

        truthfulStartedAt <- getCurrentTime
        truthfulResult <-
          Store.runStoreIO storeHandle $
            runQueryWithFreshness
              Nothing
              (WaitForHead EntireVisibleLog)
              counterCursorReadModel
              "inline"
        truthfulFinishedAt <- getCurrentTime
        truthfulResult `shouldBe` queryResult
        diffUTCTime truthfulFinishedAt truthfulStartedAt `shouldSatisfy` (< 2)

    it "WaitForHead still time out when visible events outrun the subscription" $ \_ ->
      withFreshResourceStore fixture $ \(storeHandle, StoreRunner runner) -> do
        Right () <-
          Store.runStoreIO storeHandle $
            initializeRegisteredReadModel counterReadModel initializeCounterReadModelTable
        Right (Right commandResult) <-
          runner $
            runCommandWithProjections
              defaultRunCommandOptions
              counterEventStream
              (stream "read-model-strong-visible-behind" :: Stream CounterEventStream)
              (Add 5)
              [counterInlineProjection]
        visiblePosition <- case commandResult ^. #globalPosition of
          Just position -> pure position
          Nothing -> expectationFailure "expected command global position" *> error "unreachable"
        queryResult <-
          Store.runStoreIO storeHandle $
            runQueryWithFreshness Nothing (WaitForHead EntireVisibleLog) counterReadModel "inline"
        queryResult
          `shouldBe` Right
            ( Left
                ( ReadModelWaitTimeout
                    "counter-read-model"
                    visiblePosition
                    (GlobalPosition 0)
                )
            )
        truthfulResult <-
          Store.runStoreIO storeHandle $
            runQueryWithFreshness
              Nothing
              (WaitForHead EntireVisibleLog)
              counterCursorReadModel
              "inline"
        truthfulResult `shouldBe` queryResult

    it "WaitForHead return when their category is caught up despite another active category" $ \_ ->
      withFreshResourceStore fixture $ \(storeHandle, StoreRunner runner) -> do
        Right () <-
          Store.runStoreIO storeHandle $
            initializeRegisteredReadModel counterReadModel initializeCounterReadModelTable
        let counterTarget = stream "counter-strong-scope" :: Stream CounterEventStream
            otherTarget = stream "otherload-1" :: Stream CounterEventStream
        Right (Right counterResult) <-
          runner $
            runCommandWithProjections
              defaultRunCommandOptions
              counterEventStream
              counterTarget
              (Add 8)
              [counterInlineProjection]
        counterPosition <- case counterResult ^. #globalPosition of
          Just position -> pure position
          Nothing -> expectationFailure "expected counter global position" *> error "unreachable"
        Right () <-
          Store.runStoreIO storeHandle $
            Store.runTransaction $
              Tx.statement
                ("counter-read-model-sub", globalPositionToInt counterPosition)
                upsertSubscriptionCursorStmt
        Right (Right _) <-
          Store.runStoreIO storeHandle $
            runCommand defaultRunCommandOptions counterEventStream otherTarget (Add 1)
        queryResult <-
          Store.runStoreIO storeHandle $
            runQueryWithFreshness Nothing (WaitForHead (CategoryVisibleHead "counter")) counterCursorReadModel "inline"
        queryResult `shouldBe` Right (Right 8)
        truthfulResult <-
          Store.runStoreIO storeHandle $
            runQueryWithFreshness
              Nothing
              (WaitForHead (CategoryVisibleHead "counter"))
              counterCursorReadModel
              "inline"
        truthfulResult `shouldBe` queryResult

    it "inline projection populates actor and source_event_id from command metadata" $ \_ ->
      withFreshResourceStore fixture $ \(storeHandle, StoreRunner runner) -> do
        Right () <-
          Store.runStoreIO storeHandle $
            initializeRegisteredReadModel counterReadModel initializeCounterReadModelTable
        let target = stream "read-model-inline-metadata" :: Stream CounterEventStream
            opts =
              defaultRunCommandOptions
                & #metadata
                ?~ object ["actor" Aeson..= ("agent-7" :: Text)]
        Right (Right _) <-
          runner $
            runCommandWithProjections opts counterEventStream target (Add 5) [counterInlineProjection]
        Right row <-
          Store.runStoreIO storeHandle $
            Store.runTransaction (Tx.statement "inline" selectCounterMetaStmt)
        -- selectCounterMetaStmt returns (amount, actor, source_event_id).
        row `shouldSatisfy` \(amount, actor, srcId) ->
          amount == 5 && actor == Just "agent-7" && isJust srcId

    it "waits for async projection cursor with WaitForPosition" $ \_ ->
      withFreshResourceStore fixture $ \(storeHandle, StoreRunner runner) -> do
        Right () <-
          Store.runStoreIO storeHandle $
            initializeRegisteredReadModel counterReadModel initializeCounterReadModelTable
        let target = stream "read-model-position-wait" :: Stream CounterEventStream
        Right (Right commandResult) <-
          runner $
            runCommandWithProjections
              defaultRunCommandOptions
              counterEventStream
              target
              (Add 3)
              [counterInlineProjection]
        globalPosition <- case commandResult ^. #globalPosition of
          Just position -> pure position
          Nothing -> expectationFailure "expected command global position" *> error "unreachable"
        Right () <-
          Store.runStoreIO storeHandle $
            Store.runTransaction $
              Tx.statement ("counter-read-model-sub", globalPositionToInt globalPosition) upsertSubscriptionCursorStmt
        queryResult <-
          Store.runStoreIO storeHandle $
            runQueryWithFreshness
              Nothing
              (WaitForPosition (fastWaitOptions & #target .~ Just globalPosition))
              counterReadModel
              "inline"
        queryResult `shouldBe` Right (Right 3)
        truthfulResult <-
          Store.runStoreIO storeHandle $
            runQueryWithFreshness
              Nothing
              (WaitForPosition (fastWaitOptions & #target .~ Just globalPosition))
              counterCursorReadModel
              "inline"
        truthfulResult `shouldBe` queryResult

    it "times out when the position wait target is not reached" $ \storeHandle -> do
      Right () <-
        Store.runStoreIO storeHandle $
          initializeRegisteredReadModel counterReadModel initializeCounterReadModelTable
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $
            Tx.statement ("counter-read-model-sub", 1) upsertSubscriptionCursorStmt
      queryResult <-
        Store.runStoreIO storeHandle $
          runQueryWithFreshness
            Nothing
            (WaitForPosition (fastWaitOptions & #target .~ Just (GlobalPosition 5)))
            counterReadModel
            "timeout"
      queryResult
        `shouldBe` Right
          (Left (ReadModelWaitTimeout "counter-read-model" (GlobalPosition 5) (GlobalPosition 1)))
      truthfulResult <-
        Store.runStoreIO storeHandle $
          runQueryWithFreshness
            Nothing
            (WaitForPosition (fastWaitOptions & #target .~ Just (GlobalPosition 5)))
            counterCursorReadModel
            "timeout"
      truthfulResult `shouldBe` queryResult

    it "rejects a truthful position wait without a target" $ \storeHandle -> do
      Right () <-
        Store.runStoreIO storeHandle $
          initializeRegisteredReadModel counterCursorReadModel initializeCounterReadModelTable
      queryResult <-
        Store.runStoreIO storeHandle $
          runQueryWithFreshness
            Nothing
            (WaitForPosition fastWaitOptions)
            counterCursorReadModel
            "missing-target"
      queryResult
        `shouldBe` Right (Left (ReadModelMissingPosition "counter-read-model"))

    it "does not write the registry row on repeated read-model queries" $ \storeHandle -> do
      Right () <-
        Store.runStoreIO storeHandle $
          initializeRegisteredReadModel counterReadModel initializeCounterReadModelTable
      Right (Right 0) <-
        Store.runStoreIO storeHandle $
          runQuery Nothing counterReadModel "no-churn"
      Right xminBefore <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $
            Tx.statement "counter-read-model" readModelXminStmt
      Right (Right 0) <-
        Store.runStoreIO storeHandle $
          runQuery Nothing counterReadModel "no-churn"
      Right xminAfter <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $
            Tx.statement "counter-read-model" readModelXminStmt
      xminAfter `shouldBe` xminBefore

    it "rejects an unregistered model without creating a registry row" $ \storeHandle -> do
      let unregistered :: ReadModel Text Int
          unregistered = immediateReadModel (readModelBlueprint counterReadModel & #name .~ ("never-registered" :: Text))
      queryResult <-
        Store.runStoreIO storeHandle $
          runQuery Nothing unregistered "missing"
      queryResult `shouldBe` Right (Left (ReadModelUnregistered "never-registered"))
      found <-
        Store.runStoreIO storeHandle $
          lookupReadModel "never-registered"
      found `shouldBe` Right Nothing

    it "handles concurrent explicit read-model registration" $ \storeHandle -> do
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction initializeCounterReadModelTable
      resultA <- newEmptyMVar
      resultB <- newEmptyMVar
      _ <-
        forkIO $
          Store.runStoreIO storeHandle (registerReadModelDefinition counterReadModel)
            >>= putMVar resultA
      _ <-
        forkIO $
          Store.runStoreIO storeHandle (registerReadModelDefinition counterReadModel)
            >>= putMVar resultB
      first <- takeMVar resultA
      second <- takeMVar resultB
      first `shouldBe` Right ()
      second `shouldBe` Right ()
      queryResult <-
        Store.runStoreIO storeHandle $
          runQuery Nothing counterReadModel "concurrent"
      queryResult `shouldBe` Right (Right 0)

    it "rejects stale read-model schema" $ \storeHandle -> do
      Right () <-
        Store.runStoreIO storeHandle $
          initializeRegisteredReadModel counterReadModel initializeCounterReadModelTable
      Right (Right 0) <-
        Store.runStoreIO storeHandle $
          runQuery Nothing counterReadModel "stale"
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $
            Tx.statement ("counter-read-model", 99) updateReadModelVersionStmt
      queryResult <-
        Store.runStoreIO storeHandle $
          runQuery Nothing counterReadModel "stale"
      queryResult
        `shouldBe` Right
          (Left (ReadModelStaleSchema "counter-read-model" 1 99 "counter-read-model-v1" "counter-read-model-v1"))

    it "surfaces unknown read-model statuses with the raw status text" $ \storeHandle -> do
      Right () <-
        Store.runStoreIO storeHandle $
          initializeRegisteredReadModel counterReadModel initializeCounterReadModelTable
      Right (Right 0) <-
        Store.runStoreIO storeHandle $
          runQuery Nothing counterReadModel "unknown-status"
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $
            Tx.statement ("counter-read-model", "wedged") updateReadModelStatusStmt
      queryResult <-
        Store.runStoreIO storeHandle $
          runQuery Nothing counterReadModel "unknown-status"
      queryResult
        `shouldBe` Right
          (Left (ReadModelNotLive "counter-read-model" (UnknownStatus "wedged")))

    it "ignores duplicate async event by source_event_id" $ \storeHandle -> do
      Right () <-
        Store.runStoreIO storeHandle $
          initializeRegisteredReadModel counterReadModel initializeCounterReadModelTable
      let target = stream "read-model-async-idempotent" :: Stream CounterEventStream
      Right (Right _) <-
        Store.runStoreIO storeHandle $
          runCommand defaultRunCommandOptions counterEventStream target (Add 7)
      Right recorded <-
        Store.runStoreIO storeHandle $
          Store.readStreamForward (StreamName "read-model-async-idempotent") (StreamVersion 0) 10
      event <- case Vector.toList recorded of
        [onlyEvent] -> pure onlyEvent
        other -> expectationFailure ("expected one event, got " <> show other) *> error "unreachable"
      Right outcomes <- Store.runStoreIO storeHandle $
        Store.runTransaction $ do
          first <- applyAsyncProjection counterAsyncProjection event
          second <- applyAsyncProjection counterAsyncProjection event
          pure (first, second)
      outcomes `shouldBe` (AsyncApplied, AsyncDuplicate)
      queryResult <-
        Store.runStoreIO storeHandle $
          runQuery Nothing counterReadModel "async-idempotent"
      queryResult `shouldBe` Right (Right 7)

    it "deduplicates async projection application across transactions and reopens after pruning" $ \storeHandle -> do
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction initializeProjectionDedupCounterTable
      Right () <-
        Store.runStoreIO storeHandle $
          registerCatalogReadModel
            (QualifiedTable "kiroku" "projection_dedup_counter")
            ( immediateReadModel
                ( (counterReadModelBlueprint NoQueryCursor)
                    { name = "projection-dedup-counter-model",
                      tableName = "projection_dedup_counter",
                      schema = "kiroku",
                      shapeHash = "projection-dedup-counter-v1"
                    }
                )
            )
      let target = stream "read-model-async-dedup-window" :: Stream CounterEventStream
      Right (Right _) <-
        Store.runStoreIO storeHandle $
          runCommand defaultRunCommandOptions counterEventStream target (Add 7)
      Right recorded <-
        Store.runStoreIO storeHandle $
          Store.readStreamForward (StreamName "read-model-async-dedup-window") (StreamVersion 0) 10
      event <- case Vector.toList recorded of
        [onlyEvent] -> pure onlyEvent
        other -> expectationFailure ("expected one event, got " <> show other) *> error "unreachable"
      let incrementingProjection =
            AsyncProjection
              { name = "incrementing-async-projection",
                readModelName = "projection-dedup-counter-model",
                subscriptionName = "incrementing-async-projection-sub",
                applyRecorded = \_ -> Tx.statement () incrementProjectionDedupCounterStmt,
                idempotencyKey = \recordedEvent -> recordedEvent ^. #eventId
              }
      Right AsyncApplied <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $
            applyAsyncProjection incrementingProjection event
      Right AsyncDuplicate <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $
            applyAsyncProjection incrementingProjection event
      Right countAfterDuplicate <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $
            Tx.statement () selectProjectionDedupCounterStmt
      countAfterDuplicate `shouldBe` 1
      cutoff <- addUTCTime 1 <$> getCurrentTime
      pruned <- Store.runStoreIO storeHandle $ pruneAsyncProjectionDedupBefore cutoff
      pruned `shouldBe` Right 1
      Right AsyncApplied <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $
            applyAsyncProjection incrementingProjection event
      Right countAfterPrune <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $
            Tx.statement () selectProjectionDedupCounterStmt
      countAfterPrune `shouldBe` 2

    it "records the current global position distance gauge" $ \storeHandle -> do
      (exporter, metricsRef) <- inMemoryMetricExporter
      (provider, _env) <-
        createMeterProvider
          emptyMaterializedResources
          defaultSdkMeterProviderOptions {metricExporter = Just exporter}
      meter <- getMeter provider Telemetry.keiroInstrumentationLibrary
      keiroMetrics <- Telemetry.newKeiroMetrics meter
      Right () <-
        Store.runStoreIO storeHandle $
          initializeRegisteredReadModel counterReadModel initializeCounterReadModelTable
      let target = stream "read-model-lag" :: Stream CounterEventStream
      Right (Right _) <-
        Store.runStoreIO storeHandle $
          runCommand defaultRunCommandOptions counterEventStream target (Add 1)
      Right (Right _) <-
        Store.runStoreIO storeHandle $
          runCommand defaultRunCommandOptions counterEventStream target (Add 1)
      -- The unadvanced subscription cursor has a positive distance from the visible head.
      Right () <-
        Store.runStoreIO storeHandle $
          recordProjectionGlobalPositionDistance (Just keiroMetrics) counterAsyncProjection
      _ <- forceFlushMeterProvider provider Nothing
      exported <- readIORef metricsRef
      let scalars = flattenScalarPoints exported
          distance = lookup "keiro.projection.global_position_distance" scalars
      lookup "keiro.projection.lag" scalars `shouldBe` Nothing
      case distance of
        Just (IntNumber n) -> n `shouldSatisfy` (>= 1)
        other -> expectationFailure ("expected an integer global position distance, got " <> show other)

    it "reports zero global position distance after the newest events are hard deleted" $ \storeHandle -> do
      (exporter, metricsRef) <- inMemoryMetricExporter
      (provider, _env) <-
        createMeterProvider
          emptyMaterializedResources
          defaultSdkMeterProviderOptions {metricExporter = Just exporter}
      meter <- getMeter provider Telemetry.keiroInstrumentationLibrary
      keiroMetrics <- Telemetry.newKeiroMetrics meter
      Right (Right survivorResult) <-
        Store.runStoreIO storeHandle $
          runCommand
            defaultRunCommandOptions
            counterEventStream
            (stream "gauge-gc-survivor" :: Stream CounterEventStream)
            (Add 1)
      survivorPosition <- case survivorResult ^. #globalPosition of
        Just position -> pure position
        Nothing -> expectationFailure "expected survivor global position" *> error "unreachable"
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $
            Tx.statement
              ("counter-read-model-sub", globalPositionToInt survivorPosition)
              upsertSubscriptionCursorStmt
      Right (Right _) <-
        Store.runStoreIO storeHandle $
          runCommand
            defaultRunCommandOptions
            counterEventStream
            (stream "gauge-gc-victim" :: Stream CounterEventStream)
            (Add 1)
      Right (Just _) <-
        Store.runStoreIO storeHandle $
          Store.hardDeleteStream (StreamName "gauge-gc-victim")
      Right () <-
        Store.runStoreIO storeHandle $
          recordProjectionGlobalPositionDistance (Just keiroMetrics) counterAsyncProjection
      _ <- forceFlushMeterProvider provider Nothing
      exported <- readIORef metricsRef
      let scalars = flattenScalarPoints exported
      lookup "keiro.projection.global_position_distance" scalars
        `shouldBe` Just (IntNumber 0)
      lookup "keiro.projection.lag" scalars `shouldBe` Nothing

    it "counts a position-wait timeout in the timeout counter" $ \storeHandle -> do
      (exporter, metricsRef) <- inMemoryMetricExporter
      (provider, _env) <-
        createMeterProvider
          emptyMaterializedResources
          defaultSdkMeterProviderOptions {metricExporter = Just exporter}
      meter <- getMeter provider Telemetry.keiroInstrumentationLibrary
      keiroMetrics <- Telemetry.newKeiroMetrics meter
      Right () <-
        Store.runStoreIO storeHandle $
          initializeRegisteredReadModel counterReadModel initializeCounterReadModelTable
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $
            Tx.statement ("counter-read-model-sub", 1) upsertSubscriptionCursorStmt
      queryResult <-
        Store.runStoreIO storeHandle $
          runQueryWithFreshness
            (Just keiroMetrics)
            (WaitForPosition (fastWaitOptions & #target .~ Just (GlobalPosition 5)))
            counterReadModel
            "timeout"
      queryResult
        `shouldBe` Right
          (Left (ReadModelWaitTimeout "counter-read-model" (GlobalPosition 5) (GlobalPosition 1)))
      _ <- forceFlushMeterProvider provider Nothing
      exported <- readIORef metricsRef
      let scalars = flattenScalarPoints exported
      -- The single give-up bumped the counter exactly once.
      lookup "keiro.projection.wait.timeouts" scalars `shouldBe` Just (IntNumber 1)

  describe "process reaction API feasibility" $ do
    it "keeps the supplied witness on the first event of an accepted multi-event batch" $ \_ ->
      withFreshResourceStore fixture $ \(_storeHandle, StoreRunner runner) -> do
        let target = stream "reaction-feasibility-multi" :: Stream CounterEventStream
            targetName = StreamName "reaction-feasibility-multi"
            witnessId = EventId sampleUuid
            options = defaultRunCommandOptions & #eventIds .~ [witnessId]
        outcome <-
          runner $
            runDomainCommandWithSqlEvents
              options
              multiCounterDomainHandler
              target
              (Add 7)
              (\pairs _ -> pure (Prelude.snd <$> pairs))
        case outcome of
          Right (Right (DomainCommandOutcome {decision = DomainAccepted events}, Just persisted)) -> do
            events `shouldBe` (CounterAdded 7 :| [CounterAudited 7])
            fmap (^. #eventId) persisted `shouldSatisfy` \case
              firstId : secondId : [] -> firstId == witnessId && secondId /= witnessId
              _ -> False
          other -> expectationFailure ("expected accepted feasibility batch, got " <> show other)
        Right firstPage <- runner $ Store.readStreamForward targetName (StreamVersion 0) 1
        case Vector.toList firstPage of
          [witness] -> do
            witness ^. #eventId `shouldBe` witnessId
            decodeRecorded counterCodec witness `shouldBe` Right (CounterAdded 7)
          other -> expectationFailure ("expected one witness event, got " <> show other)

    it "runs no accepted callback from an optimistic attempt discarded by rehydration" $ \_ ->
      withFreshResourceStore fixture $ \(storeHandle, StoreRunner runner) -> do
        conflictInserted <- newIORef False
        let target = stream "reaction-feasibility-conflict" :: Stream RetryDecisionEventStream
            targetName = StreamName "reaction-feasibility-conflict"
            insertConflict = do
              shouldInsert <- atomicModifyIORef' conflictInserted $ \inserted -> (True, Prelude.not inserted)
              when shouldInsert $ appendCounterEventWithId storeHandle targetName (EventId sampleUuid2) (CounterAdded 9)
            options =
              defaultRunCommandOptions
                & #eventIds
                .~ [EventId sampleUuid]
                & #beforeAppend
                .~ insertConflict
                & #retryBackoffMicros
                .~ 0
            callback _ _ = error "discarded feasibility attempt ran its callback" :: Tx.Transaction ()
        outcome <- runner $ runDomainCommandWithSqlEvents options retryDecisionDomainHandler target (Add 1) callback
        case outcome of
          Right (Right (DomainCommandOutcome {decision = DomainNoOp explanation, result}, Nothing)) -> do
            explanation `shouldBe` "already drained"
            result ^. #streamVersion `shouldBe` StreamVersion 1
          other -> expectationFailure ("expected rehydrated silent feasibility decision, got " <> show other)

    it "exposes one accepted and one rehydrated-silent result when the same source races" $ \_ ->
      withFreshResourceStore fixture $ \(_storeHandle, StoreRunner runner) -> do
        arrivals <- newMVar (0 :: Int)
        release <- newEmptyMVar
        firstResult <- newEmptyMVar
        secondResult <- newEmptyMVar
        let target = stream "reaction-feasibility-same-source" :: Stream RetryDecisionEventStream
            witnessId = EventId sampleUuid
            awaitPeer = do
              arrived <- modifyMVar arrivals $ \count ->
                let next = count + 1
                 in pure (next, next)
              when (arrived == 2) (putMVar release ())
              readMVar release
            options =
              defaultRunCommandOptions
                & #eventIds
                .~ [witnessId]
                & #beforeAppend
                .~ awaitPeer
                & #retryBackoffMicros
                .~ 0
            runOne destination =
              runner
                ( runDomainCommandWithSqlEvents
                    options
                    retryDecisionDomainHandler
                    target
                    (Add 3)
                    (\_ _ -> pure ())
                )
                >>= putMVar destination
        _ <- forkIO (runOne firstResult)
        _ <- forkIO (runOne secondResult)
        outcomes <- traverse takeMVar [firstResult, secondResult]
        let accepted =
              Prelude.length
                [ ()
                | Right (Right (DomainCommandOutcome {decision = DomainAccepted {}}, Just ())) <- outcomes
                ]
            silent =
              Prelude.length
                [ ()
                | Right (Right (DomainCommandOutcome {decision = DomainNoOp "already drained"}, Nothing)) <- outcomes
                ]
        (accepted, silent) `shouldBe` (1, 1)

    it "allows a receipt-free silent delivery to accept after unrelated saga progress" $ \_ ->
      withFreshResourceStore fixture $ \(_storeHandle, StoreRunner runner) -> do
        let target = stream "reaction-feasibility-silent-redelivery" :: Stream FeasibilityGateEventStream
            witnessId = EventId sampleUuid
            sourceOptions = defaultRunCommandOptions & #eventIds .~ [witnessId]
        first <- runner $ runDomainCommand sourceOptions feasibilityGateDomainHandler target (TryAccept 5)
        case first of
          Right (Right DomainCommandOutcome {decision = DomainNoOp "gate closed", result}) ->
            result ^. #eventsAppended `shouldBe` 0
          other -> expectationFailure ("expected initial silent feasibility decision, got " <> show other)
        Right (Right DomainCommandOutcome {decision = DomainAccepted (GateOpened :| [])}) <-
          runner $ runDomainCommand defaultRunCommandOptions feasibilityGateDomainHandler target OpenGate
        redelivery <- runner $ runDomainCommand sourceOptions feasibilityGateDomainHandler target (TryAccept 5)
        case redelivery of
          Right (Right DomainCommandOutcome {decision = DomainAccepted (GateAccepted 5 :| [])}) -> pure ()
          other -> expectationFailure ("expected accepted silent redelivery, got " <> show other)

    it "shows that a negative silent probe cannot fence a later unconditional timer transaction" $ \_ ->
      withFreshResourceStore fixture $ \(_storeHandle, StoreRunner runner) -> do
        probeReady <- newEmptyMVar
        releaseTimer <- newEmptyMVar
        silentResult <- newEmptyMVar
        let target = stream "reaction-feasibility-silent-timer-race" :: Stream FeasibilityGateEventStream
            targetName = StreamName "reaction-feasibility-silent-timer-race"
            witnessId = EventId sampleUuid
            sourceOptions = defaultRunCommandOptions & #eventIds .~ [witnessId]
            request =
              counterTimerRequest
                & #timerId
                .~ TimerId sampleUuid2
                & #processManagerName
                .~ "reaction-feasibility"
            runSilentBranch = do
              silent <- runner $ runDomainCommand sourceOptions feasibilityGateDomainHandler target (TryAccept 9)
              probe <- runner $ eventAlreadyIn sourceOptions targetName witnessId
              putMVar probeReady (silent, probe)
              takeMVar releaseTimer
              scheduled <- runner $ Store.runTransaction (scheduleTimerOnceTx request)
              putMVar silentResult scheduled
        _ <- forkIO runSilentBranch
        (initial, negativeProbe) <- takeMVar probeReady
        case initial of
          Right (Right DomainCommandOutcome {decision = DomainNoOp "gate closed"}) -> pure ()
          other -> expectationFailure ("expected silent branch before probe, got " <> show other)
        negativeProbe `shouldBe` Right False
        Right (Right _) <- runner $ runDomainCommand defaultRunCommandOptions feasibilityGateDomainHandler target OpenGate
        Right (Right DomainCommandOutcome {decision = DomainAccepted (GateAccepted 9 :| [])}) <-
          runner $ runDomainCommand sourceOptions feasibilityGateDomainHandler target (TryAccept 9)
        putMVar releaseTimer ()
        takeMVar silentResult `shouldReturn` Right True
        timer <- runner $ lookupTimer (request ^. #timerId)
        timer `shouldSatisfy` \case
          Right (Just row) -> row ^. #status == Scheduled
          _ -> False

    it "cancels a timer in the same transaction as an accepted saga append" $ \_ ->
      withFreshResourceStore fixture $ \(_storeHandle, StoreRunner runner) -> do
        let target = stream "reaction-feasibility-cancel-accepted" :: Stream CounterEventStream
            request = counterTimerRequest & #timerId .~ TimerId sampleUuid2
        Right () <- runner $ Store.runTransaction (scheduleTimerTx request)
        outcome <-
          runner $
            runDomainCommandWithSqlEvents
              defaultRunCommandOptions
              multiCounterDomainHandler
              target
              (Add 2)
              (\_ _ -> cancelTimerTx (request ^. #timerId))
        case outcome of
          Right (Right (DomainCommandOutcome {decision = DomainAccepted {}}, Just True)) -> pure ()
          other -> expectationFailure ("expected accepted append and timer cancellation, got " <> show other)
        runner (claimDueTimer dueTimerTime) `shouldReturn` Right Nothing
        timer <- runner $ lookupTimer (request ^. #timerId)
        timer `shouldSatisfy` \case
          Right (Just row) -> row ^. #status == Timer.Cancelled
          _ -> False

    it "rolls back both an accepted saga append and transactional cancellation when condemned" $ \_ ->
      withFreshResourceStore fixture $ \(_storeHandle, StoreRunner runner) -> do
        let target = stream "reaction-feasibility-cancel-rollback" :: Stream CounterEventStream
            targetName = StreamName "reaction-feasibility-cancel-rollback"
            request = counterTimerRequest & #timerId .~ TimerId sampleUuid2
        Right () <- runner $ Store.runTransaction (scheduleTimerTx request)
        outcome <-
          runner $
            runDomainCommandWithSqlEventsControlled
              defaultRunCommandOptions
              multiCounterDomainHandler
              target
              (Add 4)
              ( \_ _ -> do
                  cancelled <- cancelTimerTx (request ^. #timerId)
                  pure (RollbackSqlTransaction cancelled)
              )
        outcome `shouldBe` Right (Right (DomainSqlCommandRolledBack True))
        Right recorded <- runner $ Store.readStreamForward targetName (StreamVersion 0) 10
        recorded `shouldBe` Vector.empty
        timer <- runner $ lookupTimer (request ^. #timerId)
        timer `shouldSatisfy` \case
          Right (Just row) -> row ^. #status == Scheduled
          _ -> False

    it "keeps transactional cancellation idempotent and protects terminal and foreground-owned rows" $ \_ ->
      withFreshResourceStore fixture $ \(_storeHandle, StoreRunner runner) -> do
        let request n = counterTimerRequest & #timerId .~ TimerId (UUID.fromWords 0 0 0 n)
            cancelledRequest = request 101
            firedRequest = request 102
            liveClaimRequest = request 103
            expiredClaimRequest = request 104
            absentRequest = request 105
            claimRequest timerRequest leaseSeconds =
              DeadTimerClaimRequest
                (timerRequest ^. #timerId)
                (timerRequest ^. #processManagerName)
                "reaction-feasibility"
                3
                leaseSeconds
            setupForeground timerRequest leaseSeconds = do
              Right () <- runner $ Store.runTransaction (scheduleTimerTx timerRequest)
              Right True <- runner $ deadLetterTimer (timerRequest ^. #timerId) "reaction-feasibility"
              Right (Right _) <- runner $ claimDeadTimer (claimRequest timerRequest leaseSeconds)
              pure ()
        Right () <- runner $ Store.runTransaction $ do
          scheduleTimerTx cancelledRequest
          scheduleTimerTx firedRequest
        runner (cancelTimer (cancelledRequest ^. #timerId)) `shouldReturn` Right True
        runner (Store.runTransaction (cancelTimerTx (cancelledRequest ^. #timerId))) `shouldReturn` Right False
        Right (Just _) <- runner $ claimDueTimer dueTimerTime
        runner (markTimerFired (firedRequest ^. #timerId) (EventId sampleUuid3)) `shouldReturn` Right True
        runner (Store.runTransaction (cancelTimerTx (firedRequest ^. #timerId))) `shouldReturn` Right False
        setupForeground liveClaimRequest 60
        runner (Store.runTransaction (cancelTimerTx (liveClaimRequest ^. #timerId))) `shouldReturn` Right False
        setupForeground expiredClaimRequest 1
        threadDelay 1_100_000
        runner (Store.runTransaction (cancelTimerTx (expiredClaimRequest ^. #timerId))) `shouldReturn` Right False
        runner (Store.runTransaction (cancelTimerTx (absentRequest ^. #timerId))) `shouldReturn` Right False
        runner (Store.runTransaction (scheduleTimerOnceTx absentRequest)) `shouldReturn` Right True
        timer <- runner $ lookupTimer (absentRequest ^. #timerId)
        timer `shouldSatisfy` \case
          Right (Just row) -> row ^. #status == Scheduled
          _ -> False

  describe "Keiro.ProcessManager.Reaction" $ around (withFreshResourceStore fixture) $ do
    it "commits accepted saga timers before ordered target fan-out and recovers duplicates" $ \(_storeHandle, StoreRunner runner) -> do
      let sourceEvent = recordedFromEventId (EventId sampleUuid) (CounterAdded 5)
          target = stream "reaction-target:accepted" :: Stream CounterCommand
          rearmRequest = counterTimerRequest & #timerId .~ TimerId sampleUuid2 & #payload .~ object ["mode" Aeson..= ("rearm" :: Text)]
          onceRequest = counterTimerRequest & #timerId .~ TimerId sampleUuid3 & #payload .~ object ["mode" Aeson..= ("once" :: Text)]
          plan =
            Reaction.AdvanceReaction
              (Add 5)
              [ Reaction.FollowSchedule Reaction.Rearm rearmRequest,
                Reaction.FollowDispatch (PMCommand target (Add 5))
              ]
              [ Reaction.FollowSchedule Reaction.Once onceRequest,
                Reaction.FollowDispatch (PMCommand target (Add 6))
              ]
          input = ("accepted", plan)
      first <- runner $ Reaction.runReactiveProcessManagerOnce defaultRunCommandOptions counterReactionManager sourceEvent input
      case first of
        Right (Right result) -> do
          result ^. #managerResult `shouldSatisfy` \case
            Reaction.ReactionEvaluated DomainCommandOutcome {decision = DomainAccepted (CounterAdded 5 :| [CounterAudited 5])} -> True
            _ -> False
          result ^. #commandResults `shouldSatisfy` \case
            [PMCommandAppended a, PMCommandAppended b] -> a ^. #eventsAppended == 1 && b ^. #eventsAppended == 1
            _ -> False
          result ^. #timerEffects `shouldBe` Reaction.ReactionTimerEffects 2 1 0
        other -> expectationFailure ("expected accepted reaction, got " <> show other)
      beforeRearm <- runner $ lookupTimer (rearmRequest ^. #timerId)
      beforeOnce <- runner $ lookupTimer (onceRequest ^. #timerId)
      duplicate <- runner $ Reaction.runReactiveProcessManagerOnce defaultRunCommandOptions counterReactionManager sourceEvent input
      case duplicate of
        Right (Right result) -> do
          result ^. #managerResult `shouldSatisfy` \case
            Reaction.ReactionDuplicate {} -> True
            _ -> False
          result ^. #commandResults `shouldSatisfy` \case
            [PMCommandDuplicate {}, PMCommandDuplicate {}] -> True
            _ -> False
          result ^. #timerEffects `shouldBe` Reaction.ReactionTimerEffects 0 0 0
        other -> expectationFailure ("expected duplicate reaction recovery, got " <> show other)
      runner (lookupTimer (rearmRequest ^. #timerId)) `shouldReturn` beforeRearm
      runner (lookupTimer (onceRequest ^. #timerId)) `shouldReturn` beforeOnce
      Right sagaEvents <- runner $ Store.readStreamForward (StreamName "reaction-saga:accepted") (StreamVersion 0) 10
      Right targetEvents <- runner $ Store.readStreamForward (StreamName "reaction-target:accepted") (StreamVersion 0) 10
      Vector.length sagaEvents `shouldBe` 2
      Vector.length targetEvents `shouldBe` 2

    it "runs no-advance and silent unconditional effects without accepted-only effects" $ \(_storeHandle, StoreRunner runner) -> do
      let noAdvanceSource = recordedFromEventId (EventId sampleUuid) (CounterAdded 1)
          silentSource = recordedFromEventId (EventId sampleUuid2) (CounterAdded 2)
          noAdvanceTimer = counterTimerRequest & #timerId .~ TimerId sampleUuid
          silentTimer = counterTimerRequest & #timerId .~ TimerId sampleUuid2
          acceptedOnlyTimer = counterTimerRequest & #timerId .~ TimerId sampleUuid3
          noAdvancePlan =
            Reaction.NoAdvance
              [ Reaction.FollowSchedule Reaction.Once noAdvanceTimer,
                Reaction.FollowDispatch (PMCommand (stream "reaction-target:no-advance") (Add 1))
              ]
          silentPlan =
            Reaction.AdvanceReaction
              NoOpSilently
              [ Reaction.FollowSchedule Reaction.Once silentTimer,
                Reaction.FollowDispatch (PMCommand (stream "reaction-target:silent") (Add 2))
              ]
              [ Reaction.FollowSchedule Reaction.Once acceptedOnlyTimer,
                Reaction.FollowDispatch (PMCommand (stream "reaction-target:accepted-only") (Add 3))
              ]
      Right (Right noAdvance) <-
        runner $ Reaction.runReactiveProcessManagerOnce defaultRunCommandOptions counterReactionManager noAdvanceSource ("no-advance", noAdvancePlan)
      noAdvance ^. #managerResult `shouldBe` Reaction.ReactionNotAdvanced
      noAdvance ^. #timerEffects `shouldBe` Reaction.ReactionTimerEffects 1 1 0
      Right noSaga <- runner $ Store.getStream (StreamName "reaction-saga:no-advance")
      noSaga `shouldBe` Nothing
      Right (Right silent) <-
        runner $ Reaction.runReactiveProcessManagerOnce defaultRunCommandOptions silentReactionManager silentSource ("silent", silentPlan)
      silent ^. #managerResult `shouldSatisfy` \case
        Reaction.ReactionEvaluated DomainCommandOutcome {decision = DomainNoOp "edge-1: already complete"} -> True
        _ -> False
      silent ^. #timerEffects `shouldBe` Reaction.ReactionTimerEffects 1 1 0
      runner (lookupTimer (acceptedOnlyTimer ^. #timerId)) `shouldReturn` Right Nothing
      Right acceptedOnlyEvents <- runner $ Store.readStreamForward (StreamName "reaction-target:accepted-only") (StreamVersion 0) 10
      acceptedOnlyEvents `shouldBe` Vector.empty

    it "retries missing same-target dispatches after a later command commits" $ \(_storeHandle, StoreRunner runner) -> do
      let sourceEvent = recordedFromEventId (EventId sampleUuid) (CounterAdded 1)
          target = stream "reaction-strict-target:order" :: Stream FeasibilityGateCommand
          committedTimer = counterTimerRequest & #timerId .~ TimerId sampleUuid2
          plan =
            Reaction.AdvanceReaction
              (Add 1)
              [ Reaction.FollowSchedule Reaction.Once committedTimer,
                Reaction.FollowDispatch (PMCommand target (TryAccept 7)),
                Reaction.FollowDispatch (PMCommand target OpenGate)
              ]
              []
          input = ("partial", plan)
      Right (Right first) <-
        runner $ Reaction.runReactiveProcessManagerOnce defaultRunCommandOptions strictTargetReactionManager sourceEvent input
      first ^. #commandResults `shouldSatisfy` \case
        [PMCommandFailed _ CommandRejected, PMCommandAppended {}] -> True
        _ -> False
      first ^. #timerEffects `shouldBe` Reaction.ReactionTimerEffects 1 1 0
      timerAfterTargetFailure <- runner (lookupTimer (committedTimer ^. #timerId))
      timerAfterTargetFailure `shouldSatisfy` \case
        Right (Just row) -> row ^. #status == Scheduled
        _ -> False
      Right (Right replayed) <-
        runner $ Reaction.runReactiveProcessManagerOnce defaultRunCommandOptions strictTargetReactionManager sourceEvent input
      replayed ^. #commandResults `shouldSatisfy` \case
        [PMCommandAppended {}, PMCommandDuplicate {}] -> True
        _ -> False
      replayed ^. #timerEffects `shouldBe` Reaction.ReactionTimerEffects 0 0 0
      Right events <- runner $ Store.readStreamForward (StreamName "reaction-strict-target:order") (StreamVersion 0) 10
      traverse (decodeRecorded feasibilityGateCodec) (Vector.toList events)
        `shouldBe` Right [GateOpened, GateAccepted 7]

    it "preserves current partial recovery traces and detects changed command meaning" $ \(_storeHandle, StoreRunner runner) -> do
      let sourceEvent = recordedFromEventId (EventId sampleUuid) (CounterAdded 1)
          runScenario correlation targetName timerId candidateAmount = do
            let target = stream targetName :: Stream FeasibilityGateCommand
                committedTimer = counterTimerRequest & #timerId .~ timerId
                plan acceptedAmount =
                  Reaction.AdvanceReaction
                    (Add 1)
                    [ Reaction.FollowSchedule Reaction.Once committedTimer,
                      Reaction.FollowDispatch (PMCommand target (TryAccept acceptedAmount)),
                      Reaction.FollowDispatch (PMCommand target OpenGate)
                    ]
                    []
            Right (Right first) <-
              runner $
                Reaction.runReactiveProcessManagerOnce
                  defaultRunCommandOptions
                  strictTargetReactionManager
                  sourceEvent
                  (correlation, plan 7)
            first ^. #commandResults `shouldSatisfy` \case
              [PMCommandFailed _ CommandRejected, PMCommandAppended {}] -> True
              _ -> False
            first ^. #timerEffects `shouldBe` Reaction.ReactionTimerEffects 1 1 0
            Right (Right recovered) <-
              runner $
                Reaction.runReactiveProcessManagerOnce
                  defaultRunCommandOptions
                  strictTargetReactionManager
                  sourceEvent
                  (correlation, plan candidateAmount)
            recovered ^. #managerResult `shouldSatisfy` \case
              Reaction.ReactionDuplicate {} -> True
              _ -> False
            recovered ^. #commandResults `shouldSatisfy` \case
              [PMCommandAppended {}, PMCommandDuplicate {}] -> True
              _ -> False
            recovered ^. #timerEffects `shouldBe` Reaction.ReactionTimerEffects 0 0 0
            Right sagaEvents <-
              runner $
                Store.readStreamForward
                  (StreamName ("reaction-strict-saga:" <> correlation))
                  (StreamVersion 0)
                  10
            Right targetEvents <-
              runner $
                Store.readStreamForward (StreamName targetName) (StreamVersion 0) 10
            Right decodedSaga <- pure (traverse (decodeRecorded counterCodec) (Vector.toList sagaEvents))
            Right decodedTarget <- pure (traverse (decodeRecorded feasibilityGateCodec) (Vector.toList targetEvents))
            Right timer <- runner (lookupTimer timerId)
            let timerTrace = case timer of
                  Just row -> Text.pack (show (row ^. #status, row ^. #payload))
                  Nothing -> "missing"
            pure (decodedSaga, decodedTarget, timerTrace)
      baseline <- runScenario "current-trace-baseline" "current-trace-target-baseline" (TimerId (UUID.fromWords 0 0 0 201)) 7
      refactored <- runScenario "current-trace-refactored" "current-trace-target-refactored" (TimerId (UUID.fromWords 0 0 0 202)) 7
      changed <- runScenario "current-trace-changed" "current-trace-target-changed" (TimerId (UUID.fromWords 0 0 0 203)) 8
      refactored `shouldBe` baseline
      changed `shouldNotBe` baseline

    it "reconciles a concurrent target loser that rehydrates to a silent result" $ \(_storeHandle, StoreRunner runner) -> do
      arrivals <- newMVar (0 :: Int)
      release <- newEmptyMVar
      firstResult <- newEmptyMVar
      secondResult <- newEmptyMVar
      let sourceEvent = recordedFromEventId (EventId sampleUuid) (CounterAdded 3)
          target = stream "reaction-race-target" :: Stream CounterCommand
          plan = Reaction.NoAdvance [Reaction.FollowDispatch (PMCommand target (Add 3))]
          input = ("race", plan)
          awaitPeer = do
            arrived <- modifyMVar arrivals $ \count ->
              let next = count + 1
               in pure (next, next)
            when (arrived == 2) (putMVar release ())
            readMVar release
          options = defaultRunCommandOptions & #beforeAppend .~ awaitPeer & #retryBackoffMicros .~ 0
          runOne destination =
            runner (Reaction.runReactiveProcessManagerOnce options retryTargetReactionManager sourceEvent input)
              >>= putMVar destination
      _ <- forkIO (runOne firstResult)
      _ <- forkIO (runOne secondResult)
      outcomes <- traverse takeMVar [firstResult, secondResult]
      let successful = [result | Right (Right result) <- outcomes]
          results = [commandResults | Reaction.ReactiveProcessManagerResult {commandResults} <- successful]
      Prelude.length results `shouldBe` 2
      map (^. #timerEffects) successful `shouldBe` Prelude.replicate 2 (Reaction.ReactionTimerEffects 0 0 0)
      results `shouldSatisfy` \observed ->
        Prelude.length [() | [PMCommandAppended {}] <- observed] == 1
          && Prelude.length [() | [PMCommandDuplicate {}] <- observed] == 1

    it "preserves timer statement order, Once payloads, and later-source Rearm updates" $ \(_storeHandle, StoreRunner runner) -> do
      let sourceA = recordedFromEventId (EventId sampleUuid) (CounterAdded 1)
          sourceB = recordedFromEventId (EventId sampleUuid2) (CounterAdded 2)
          orderedId = TimerId sampleUuid
          onceId = TimerId sampleUuid2
          rearmId = TimerId sampleUuid3
          reverseOrderId = TimerId (UUID.fromWords 0 0 0 104)
          original id = counterTimerRequest & #timerId .~ id & #fireAt .~ dueTimerTime & #payload .~ object ["version" Aeson..= (1 :: Int)]
          changed id = original id & #fireAt .~ addUTCTime 60 dueTimerTime & #payload .~ object ["version" Aeson..= (2 :: Int)]
          runPlan source correlation followUps =
            runner $
              Reaction.runReactiveProcessManagerOnce
                defaultRunCommandOptions
                counterReactionManager
                source
                (correlation, Reaction.NoAdvance followUps)
      Right () <- runner $ Store.runTransaction (scheduleTimerTx (original orderedId))
      Right (Right ordered) <-
        runPlan
          sourceA
          "ordered"
          [Reaction.FollowSchedule Reaction.Rearm (changed orderedId), Reaction.FollowCancel orderedId]
      ordered ^. #timerEffects `shouldBe` Reaction.ReactionTimerEffects 2 0 1
      orderedTimer <- runner (lookupTimer orderedId)
      orderedTimer `shouldSatisfy` \case
        Right (Just row) -> row ^. #status == Timer.Cancelled
        _ -> False
      Right () <- runner $ Store.runTransaction (scheduleTimerTx (original reverseOrderId))
      Right (Right reverseOrdered) <-
        runPlan
          sourceA
          "reverse-ordered"
          [Reaction.FollowCancel reverseOrderId, Reaction.FollowSchedule Reaction.Rearm (changed reverseOrderId)]
      reverseOrdered ^. #timerEffects `shouldBe` Reaction.ReactionTimerEffects 2 0 1
      reverseTimer <- runner (lookupTimer reverseOrderId)
      reverseTimer `shouldSatisfy` \case
        Right (Just row) -> row ^. #status == Timer.Cancelled && row ^. #payload == object ["version" Aeson..= (1 :: Int)]
        _ -> False
      Right (Right _) <- runPlan sourceA "once-a" [Reaction.FollowSchedule Reaction.Once (original onceId)]
      Right (Right _) <- runPlan sourceB "once-b" [Reaction.FollowSchedule Reaction.Once (changed onceId)]
      onceTimer <- runner (lookupTimer onceId)
      onceTimer `shouldSatisfy` \case
        Right (Just row) -> row ^. #fireAt == dueTimerTime && row ^. #payload == object ["version" Aeson..= (1 :: Int)]
        _ -> False
      Right (Right _) <- runPlan sourceA "rearm-a" [Reaction.FollowSchedule Reaction.Rearm (original rearmId)]
      Right (Right _) <- runPlan sourceB "rearm-b" [Reaction.FollowSchedule Reaction.Rearm (changed rearmId)]
      rearmedTimer <- runner (lookupTimer rearmId)
      rearmedTimer `shouldSatisfy` \case
        Right (Just row) -> row ^. #fireAt == addUTCTime 60 dueTimerTime && row ^. #payload == object ["version" Aeson..= (2 :: Int)]
        _ -> False

    it "rolls back saga and earlier timer writes when later timer SQL fails" $ \(_storeHandle, StoreRunner runner) -> do
      Right () <- runner $ Store.runTransaction (Tx.sql reactionTimerFailureTriggerSql)
      let sourceEvent = recordedFromEventId (EventId sampleUuid) (CounterAdded 4)
          firstTimer = counterTimerRequest & #timerId .~ TimerId sampleUuid2 & #processManagerName .~ "reaction-ok"
          failingTimer = counterTimerRequest & #timerId .~ TimerId sampleUuid3 & #processManagerName .~ "reaction-fail"
          plan =
            Reaction.AdvanceReaction
              (Add 4)
              [ Reaction.FollowSchedule Reaction.Rearm firstTimer,
                Reaction.FollowSchedule Reaction.Rearm failingTimer
              ]
              []
      outcome <-
        runner $ Reaction.runReactiveProcessManagerOnce defaultRunCommandOptions counterReactionManager sourceEvent ("timer-failure", plan)
      outcome `shouldSatisfy` \case
        Right (Left (Reaction.ReactionCommandFailed (StoreFailed _))) -> True
        _ -> False
      Right sagaEvents <- runner $ Store.readStreamForward (StreamName "reaction-saga:timer-failure") (StreamVersion 0) 10
      sagaEvents `shouldBe` Vector.empty
      runner (lookupTimer (firstTimer ^. #timerId)) `shouldReturn` Right Nothing
      runner (lookupTimer (failingTimer ^. #timerId)) `shouldReturn` Right Nothing

    it "rejects undecodable, foreign-stream, and wrong-target identity collisions" $ \(storeHandle, StoreRunner runner) -> do
      let sourceEvent = recordedFromEventId (EventId sampleUuid) (CounterAdded 1)
          correlationId = "collision"
          managerId = deterministicCommandId "counter-reaction" correlationId (sourceEvent ^. #eventId) (-1)
          sagaName = StreamName "reaction-saga:collision"
          simplePlan = Reaction.AdvanceReaction (Add 1) [] []
      foreignEvent <- shouldBeRight (encodeForAppend feasibilityGateCodec GateOpened)
      Right _ <- runner $ Store.appendToStream sagaName NoStream [foreignEvent & #eventId ?~ managerId]
      undecodable <- runner $ Reaction.runReactiveProcessManagerOnce defaultRunCommandOptions counterReactionManager sourceEvent (correlationId, simplePlan)
      undecodable `shouldBe` Right (Left (Reaction.ReactionWitnessUndecodable sagaName managerId))

      let otherSource = recordedFromEventId (EventId sampleUuid2) (CounterAdded 2)
          otherCorrelation = "wrong-stream"
          wrongManagerId = deterministicCommandId "counter-reaction" otherCorrelation (otherSource ^. #eventId) (-1)
      appendCounterEventWithId storeHandle (StreamName "other-saga") wrongManagerId (CounterAdded 2)
      wrongStream <- runner $ Reaction.runReactiveProcessManagerOnce defaultRunCommandOptions counterReactionManager otherSource (otherCorrelation, simplePlan)
      wrongStream `shouldSatisfy` \case
        Right (Left (Reaction.ReactionCommandFailed (StoreFailed _))) -> True
        _ -> False

      let targetSource = recordedFromEventId (EventId sampleUuid3) (CounterAdded 3)
          targetName = StreamName "reaction-target:collision"
          targetId = Reaction.deterministicReactionCommandId "counter-reaction" "target-collision" (targetSource ^. #eventId) targetName 0
          targetPlan = Reaction.NoAdvance [Reaction.FollowDispatch (PMCommand (stream "reaction-target:collision") (Add 3))]
      appendCounterEventWithId storeHandle (StreamName "other-target") targetId (CounterAdded 3)
      Right (Right targetCollision) <-
        runner $ Reaction.runReactiveProcessManagerOnce defaultRunCommandOptions counterReactionManager targetSource ("target-collision", targetPlan)
      targetCollision ^. #commandResults `shouldSatisfy` \case
        [PMCommandFailed observed (StoreFailed _)] -> observed == targetName
        _ -> False

    it "pages accepted witnesses at 256, 1024, and 4096 event history depths" $ \(_storeHandle, StoreRunner runner) ->
      forM_ [256, 1024, 4096] $ \depth -> do
        let sourceId = EventId (UUID.fromWords 0 0 279 (fromIntegral depth))
            sourceEvent = recordedFromEventId sourceId (CounterAdded depth)
            correlationId = "paged-witness-" <> Text.pack (show depth)
            sagaName = StreamName ("reaction-saga:" <> correlationId)
            managerId = deterministicCommandId "counter-reaction" correlationId sourceId (-1)
        encoded <- traverse (shouldBeRight . encodeForAppend counterCodec . CounterAdded) [1 .. depth]
        let withIds =
              Prelude.zipWith
                (\eventIndex event -> if eventIndex == depth - 1 then event & #eventId ?~ managerId else event)
                [0 ..]
                encoded
        Right _ <- runner $ Store.appendToStream sagaName NoStream withIds
        recovered <-
          runner $
            Reaction.runReactiveProcessManagerOnce
              defaultRunCommandOptions
              counterReactionManager
              sourceEvent
              (correlationId, Reaction.AdvanceReaction (Add 1) [] [])
        recovered `shouldSatisfy` \case
          Right (Right result) -> case result ^. #managerResult of
            Reaction.ReactionDuplicate duplicateId -> duplicateId == managerId
            _ -> False
          _ -> False

    it "runs the public-only handwritten reported and acknowledged example" $ \(_storeHandle, StoreRunner runner) -> do
      let manager = ReactionExample.exampleReactionManager dueTimerTime
          reportedSource = recordedFromEventId (EventId sampleUuid) (CounterAdded 1)
          acknowledgedSource = recordedFromEventId (EventId sampleUuid2) (CounterAdded 2)
          correlationId = "incident-279"
      Right (Right reported) <-
        runner $
          Reaction.runReactiveProcessManagerOnce
            defaultRunCommandOptions
            manager
            reportedSource
            (ReactionExample.IncidentReported correlationId ReactionExample.Urgent)
      reported ^. #timerEffects `shouldBe` Reaction.ReactionTimerEffects 2 2 0
      reported ^. #commandResults `shouldSatisfy` \case
        [PMCommandAppended result] -> result ^. #eventsAppended == 1
        _ -> False
      reminder <- runner (lookupTimer ReactionExample.exampleReminderTimerId)
      escalation <- runner (lookupTimer ReactionExample.exampleEscalationTimerId)
      reminder `shouldSatisfy` \case
        Right (Just row) -> row ^. #fireAt == addUTCTime 300 dueTimerTime
        _ -> False
      escalation `shouldSatisfy` \case
        Right (Just row) -> row ^. #fireAt == addUTCTime 900 dueTimerTime
        _ -> False
      Right (Right routine) <-
        runner $
          Reaction.runReactiveProcessManagerOnce
            defaultRunCommandOptions
            manager
            acknowledgedSource
            (ReactionExample.IncidentReported "routine-279" ReactionExample.Routine)
      routine ^. #managerResult `shouldBe` Reaction.ReactionNotAdvanced
      routine ^. #commandResults `shouldBe` []
      Right routineSaga <- runner $ Store.getStream (StreamName "incident-reaction-saga:routine-279")
      routineSaga `shouldBe` Nothing
      let target = stream ("incident-reaction-target:" <> correlationId)
      Right (Just firedReminder) <-
        runner $
          runTimerWorker Nothing (addUTCTime 300 dueTimerTime) $ \_ -> do
            late <-
              runCommand
                defaultRunCommandOptions
                ReactionExample.exampleTargetEventStream
                target
                ReactionExample.ApplyLateTimeout
            pure $ case late of
              Right result | result ^. #eventsAppended == 0 -> Just (EventId sampleUuid3)
              _ -> Nothing
      firedReminder ^. #timerId `shouldBe` ReactionExample.exampleReminderTimerId
      Right (Right acknowledged) <-
        runner $
          Reaction.runReactiveProcessManagerOnce
            defaultRunCommandOptions
            manager
            acknowledgedSource
            (ReactionExample.IncidentAcknowledged correlationId)
      acknowledged ^. #timerEffects `shouldBe` Reaction.ReactionTimerEffects 2 0 1
      runner (runTimerWorker Nothing (addUTCTime 300 dueTimerTime) (\_ -> error "fired reminder redelivered"))
        `shouldReturn` Right Nothing

    it "worker finalizes each success and duplicate exactly once" $ \(_storeHandle, StoreRunner runner) -> do
      decisions <- newIORef []
      let sourceEvent = recordedFromEventId (EventId sampleUuid) (CounterAdded 2)
          target = stream "reaction-worker-target:ok" :: Stream CounterCommand
          plan = Reaction.AdvanceReaction (Add 2) [] [Reaction.FollowDispatch (PMCommand target (Add 2))]
          message = (sourceEvent, ("worker-ok", plan))
      Right () <-
        runner $
          Reaction.runReactiveProcessManagerWorker
            defaultRunCommandOptions
            counterReactionManager
            (inMemoryAdapter decisions [message, message])
            Just
      readIORef decisions `shouldReturn` [AckOk, AckOk]
      Right targetEvents <- runner $ Store.readStreamForward (StreamName "reaction-worker-target:ok") (StreamVersion 0) 10
      Vector.length targetEvents `shouldBe` 1

    it "worker applies target rejection policy with the overall dispatch index" $ \(_storeHandle, StoreRunner runner) -> do
      decisions <- newIORef []
      let sourceEvent = recordedFromEventId (EventId sampleUuid) (CounterAdded 1)
          target = stream "reaction-worker-strict:rejected" :: Stream FeasibilityGateCommand
          plan = Reaction.AdvanceReaction (Add 1) [] [Reaction.FollowDispatch (PMCommand target (TryAccept 7))]
          message = (sourceEvent, ("worker-rejected", plan))
          workerOptions = defaultWorkerOptions & #rejectedCommandPolicy .~ RejectedDeadLetter
      Right () <-
        runner $
          Reaction.runReactiveProcessManagerWorkerWith
            workerOptions
            defaultRunCommandOptions
            strictTargetReactionManager
            (inMemoryAdapter decisions [message])
            Just
      readIORef decisions `shouldReturn` [AckOk]
      Right deadLetters <- runner (listDispatchDeadLetters "strict-target-reaction")
      deadLetters `shouldSatisfy` \case
        [row] -> row ^. #emitIndex == 0 && row ^. #targetStreamName == StreamName "reaction-worker-strict:rejected"
        _ -> False

    it "worker handles typed silence as a successful delivery" $ \(_storeHandle, StoreRunner runner) -> do
      silentDecisions <- newIORef []
      let silentSource = recordedFromEventId (EventId sampleUuid) (CounterAdded 1)
          silentPlan = Reaction.AdvanceReaction NoOpSilently [] []
      Right () <-
        runner $
          Reaction.runReactiveProcessManagerWorker
            defaultRunCommandOptions
            silentReactionManager
            (inMemoryAdapter silentDecisions [(silentSource, ("worker-silent", silentPlan))])
            Just
      readIORef silentDecisions `shouldReturn` [AckOk]

    it "worker records manager failures at index minus one" $ \(_storeHandle, StoreRunner runner) -> do
      managerFailureDecisions <- newIORef []
      let failedSource = recordedFromEventId (EventId sampleUuid2) (CounterAdded 2)
          failedPlan = Reaction.AdvanceReaction (Add 2) [] []
          rejectingHandler =
            DomainCommandHandler
              { eventStream = rejectingEventStream,
                classifySilent = \_ -> error "rejecting reaction handler selected a silent edge"
              }
          rejectingManager =
            Reaction.ReactiveProcessManager
              "counter-reaction"
              Prelude.fst
              rejectingHandler
              (\correlationId -> stream ("reaction-saga:" <> correlationId))
              counterEventStream
              (const [])
              Prelude.snd
          workerOptions = defaultWorkerOptions & #rejectedCommandPolicy .~ RejectedDeadLetter
      Right () <-
        runner $
          Reaction.runReactiveProcessManagerWorkerWith
            workerOptions
            defaultRunCommandOptions
            rejectingManager
            (inMemoryAdapter managerFailureDecisions [(failedSource, ("worker-manager-failure", failedPlan))])
            Just
      readIORef managerFailureDecisions `shouldReturn` [AckOk]
      Right deadLetters <- runner (listDispatchDeadLetters "counter-reaction")
      deadLetters `shouldSatisfy` \case
        [row] -> row ^. #emitIndex == (-1) && row ^. #targetStreamName == StreamName "reaction-saga:worker-manager-failure"
        _ -> False

    it "worker uses bounded witness reasons and poison callbacks" $ \(_storeHandle, StoreRunner runner) -> do
      witnessDecisions <- newIORef []
      poisonDecisions <- newIORef []
      poisoned <- newIORef []
      let sourceEvent = recordedFromEventId (EventId sampleUuid) (CounterAdded 1)
          correlationId = "worker-witness"
          managerId = deterministicCommandId "counter-reaction" correlationId (sourceEvent ^. #eventId) (-1)
          plan = Reaction.AdvanceReaction (Add 1) [] []
      foreignEvent <- shouldBeRight (encodeForAppend feasibilityGateCodec GateOpened)
      Right _ <- runner $ Store.appendToStream (StreamName "reaction-saga:worker-witness") NoStream [foreignEvent & #eventId ?~ managerId]
      Right () <-
        runner $
          Reaction.runReactiveProcessManagerWorker
            defaultRunCommandOptions
            counterReactionManager
            (inMemoryAdapter witnessDecisions [(sourceEvent, (correlationId, plan))])
            Just
      readIORef witnessDecisions
        `shouldReturn` [AckHalt (HaltFatal "process-reaction-witness-undecodable")]
      let poisonOptions =
            defaultWorkerOptions
              & #poisonPolicy
              .~ PoisonDeadLetter (\env -> liftIO (modifyIORef' poisoned (<> [env ^. #payload])))
      Right () <-
        runner $
          Reaction.runReactiveProcessManagerWorkerWith
            poisonOptions
            defaultRunCommandOptions
            counterReactionManager
            (inMemoryAdapter poisonDecisions ["not-a-reaction" :: Text])
            (const Nothing)
      readIORef poisonDecisions
        `shouldReturn` [AckDeadLetter (InvalidPayload "process-reaction-worker-decode-failed")]
      readIORef poisoned `shouldReturn` ["not-a-reaction"]

    it "worker lets asynchronous cancellation escape without acknowledging" $ \(_storeHandle, StoreRunner runner) -> do
      decisions <- newIORef []
      let workerOptions =
            defaultWorkerOptions
              & #poisonPolicy
              .~ PoisonSkip (\_ -> liftIO (throwIO ThreadKilled))
      cancelled <-
        try @AsyncException $
          runner $
            Reaction.runReactiveProcessManagerWorkerWith
              workerOptions
              defaultRunCommandOptions
              counterReactionManager
              (inMemoryAdapter decisions ["cancel" :: Text])
              (const Nothing)
      cancelled `shouldBe` Left ThreadKilled
      readIORef decisions `shouldReturn` []

    it "scales worker fan-out across 8, 32, and 128 same and distinct targets" $ \(_storeHandle, StoreRunner runner) ->
      forM_ [8, 32, 128] $ \fanOut ->
        forM_ [("same", True), ("distinct", False)] $ \(flavor, sameTarget) -> do
          decisions <- newIORef []
          let sourceId =
                EventId
                  ( UUID.fromWords
                      0
                      0
                      (if sameTarget then 279 else 280)
                      (fromIntegral fanOut)
                  )
              sourceEvent = recordedFromEventId sourceId (CounterAdded fanOut)
              correlationId = "fanout-" <> flavor <> "-" <> Text.pack (show fanOut)
              targetName targetIndex =
                if sameTarget
                  then "reaction-fanout:" <> flavor <> ":" <> Text.pack (show fanOut)
                  else "reaction-fanout:" <> flavor <> ":" <> Text.pack (show fanOut) <> ":" <> Text.pack (show targetIndex)
              commands =
                [ Reaction.FollowDispatch (PMCommand (stream (targetName targetIndex)) (Add targetIndex))
                | targetIndex <- [1 .. fanOut]
                ]
              plan = Reaction.AdvanceReaction (Add fanOut) [] commands
              message = (sourceEvent, (correlationId, plan))
          Right () <-
            runner $
              Reaction.runReactiveProcessManagerWorker
                defaultRunCommandOptions
                counterReactionManager
                (inMemoryAdapter decisions [message])
                Just
          readIORef decisions `shouldReturn` [AckOk]
          Right sagaEvents <-
            runner $
              Store.readStreamForward
                (StreamName ("reaction-saga:" <> correlationId))
                (StreamVersion 0)
                10
          Vector.length sagaEvents `shouldBe` 2
          persistedCounts <-
            if sameTarget
              then do
                Right events <- runner $ Store.readStreamForward (StreamName (targetName 1)) (StreamVersion 0) (fromIntegral fanOut + 1)
                pure [Vector.length events]
              else forM [1 .. fanOut] $ \targetIndex -> do
                Right events <- runner $ Store.readStreamForward (StreamName (targetName targetIndex)) (StreamVersion 0) 2
                pure (Vector.length events)
          Prelude.sum persistedCounts `shouldBe` fanOut

  describe "subscription processing spans" $ around (withFreshResourceStore fixture) $ do
    for_ [("pm", "counter-pm"), ("domain-pm", "domain-pm"), ("router", "failing-router"), ("domain-router", "domain-router"), ("declarative", "declarative-test-router"), ("reaction", "counter-reaction"), ("poison", "counter-pm"), ("no-context", "counter-pm")] $ \(scenario, workerName) ->
      it ("wraps and settles " <> scenario <> " with one processing span per delivery") $ \(_, StoreRunner runner) -> do
        (processor, exported) <- inMemoryListExporter
        provider <- createTracerProvider [processor] emptyTracerProviderOptions
        decisions <- newIORef []
        contract <- testSelectionContract EmptyAck FailureRetry 2
        let tracer = makeTracer provider "keiro-test" tracerOptions
            options = defaultRunCommandOptions & #tracer ?~ tracer
            recorded = recordedFromEventId (EventId sampleUuid) (CounterAdded 1)
            policy = if scenario == "router" then ParentAndLink else LinkOnly
            context = if scenario == "no-context" then Nothing else sampleIntegrationEnvelope ^. #traceContext
            adapter :: (IOE :> es) => [message] -> Adapter es message
            adapter messages = withAdapterCreation policy context (inMemoryAdapter decisions messages)
            domainInput = DomainDispatchInput "trace" [CoordinatorAccept 1]
            selection = selectionRouter contract (pure (Right [PMCommand (stream "selection-trace") (Add 1)]))
            reaction = Reaction.AdvanceReaction (Add 1) [] [Reaction.FollowDispatch (PMCommand (stream "reaction-trace") (Add 1))]
        Right () <- runner $ case scenario of
          "pm" -> runProcessManagerWorker options counterProcessManager (adapter [(recorded, CounterAdded 1), (recorded, CounterAdded 1)]) Just
          "domain-pm" -> runDomainProcessManagerWorkerWith defaultWorkerOptions options domainProcessManager (adapter [(recorded, domainInput)]) Just
          "router" -> runRouterWorker options failingRouter (adapter [(recorded, RouteGroup "trace")]) Just
          "domain-router" -> runDomainRouterWorkerWith defaultWorkerOptions options domainRouter (adapter [(recorded, domainInput)]) Just
          "declarative" -> runDeclarativeRouterWorkerWith defaultWorkerOptions options selection (adapter [(recorded, RouteGroup "trace")]) Just
          "reaction" -> Reaction.runReactiveProcessManagerWorker options counterReactionManager (adapter [(recorded, ("trace", reaction))]) Just
          "poison" -> runProcessManagerWorker options counterProcessManager (adapter [recorded]) (const Nothing)
          _ -> runProcessManagerWorker options counterProcessManager (adapter [(recorded, CounterAdded 1)]) Just
        _ <- shutdownTracerProvider provider Nothing
        spans <- traverse captureSpan =<< readIORef exported
        let processing = filter ((== "process " <> Text.pack workerName) . csName) spans
        length processing `shouldBe` (if scenario == "pm" then 2 else 1)
        for_ processing $ \span -> do
          textAttr (csAttributes span) "messaging.system" `shouldBe` Just "keiro"
          textAttr (csAttributes span) "messaging.operation.name" `shouldBe` Just "process"
          textAttr (csAttributes span) "messaging.message.id" `shouldBe` Just "router-test-message"
          case context >>= Telemetry.creationLinkFromTraceContext of
            Nothing -> csLinks span `shouldSatisfy` null
            Just expected -> do
              map (spanId . frozenLinkContext) (csLinks span) `shouldBe` [spanId (linkContext expected)]
              case policy of
                LinkOnly -> do
                  csParent span `shouldSatisfy` isNothing
                  traceId (csContext span) `shouldNotBe` traceId (linkContext expected)
                ParentAndLink -> do
                  parent <- traverse getSpanContext (csParent span)
                  fmap spanId parent `shouldBe` Just (spanId (linkContext expected))
          if scenario `elem` ["router", "poison"]
            then csStatus span `shouldBe` Error "ack_halt"
            else textAttr (csAttributes span) "error.type" `shouldBe` Nothing
        length <$> readIORef decisions `shouldReturn` length processing

    it "chain: command, event, Kiroku processing span, command, event is link-followable" $ \(storeHandle, StoreRunner runner) -> do
      (processor, exported) <- inMemoryListExporter
      provider <- createTracerProvider [processor] emptyTracerProviderOptions
      let tracer = makeTracer provider "keiro-test" tracerOptions
          options = defaultRunCommandOptions & #tracer ?~ tracer
          source = stream "traceorigin-1" :: Stream CounterEventStream
          decode event = case decodeRecorded counterCodec event of
            Right input -> Just (event, input)
            Left _ -> Nothing
      Right (Right _) <- runner (runCommand options counterEventStream source (Add 4))
      Right () <- runner $ do
        adapter@Adapter {source = incoming, shutdown = stop} <- kirokuAdapter storeHandle (defaultKirokuAdapterConfig (SubscriptionName "trace-chain") (Category (CategoryName "traceorigin")))
        runProcessManagerWorker options counterProcessManager (adapter {source = Streamly.take 1 incoming}) decode `EffException.finally` stop
      Right origin <- runner $ Store.readStreamForward (StreamName "traceorigin-1") (StreamVersion 0) 10
      Right target <- runner $ Store.readStreamForward (StreamName "counter-target-order-1") (StreamVersion 0) 10
      _ <- shutdownTracerProvider provider Nothing
      spans <- traverse captureSpan =<< readIORef exported
      let [created] = filter ((== Just "traceorigin-1") . (\sp -> textAttr (csAttributes sp) "keiro.stream.name")) spans
          [processing] = filter ((== "process counter-pm") . csName) spans
          [dispatched] = filter ((== Just "counter-target-order-1") . (\sp -> textAttr (csAttributes sp) "keiro.stream.name")) spans
      assertCreationContext (csContext created) (Vector.head origin ^. #metadata)
      map (spanId . frozenLinkContext) (csLinks processing) `shouldBe` [spanId (csContext created)]
      csParent processing `shouldSatisfy` isNothing
      traceId (csContext processing) `shouldNotBe` traceId (csContext created)
      parent <- traverse getSpanContext (csParent dispatched)
      fmap spanId parent `shouldBe` Just (spanId (csContext processing))
      assertCreationContext (csContext dispatched) (Vector.head target ^. #metadata)

  describe "Keiro.ProcessManager" $ around (withFreshResourceStore fixture) $ do
    it "discovers sorted lookup names without evaluating instance callbacks" $ \_ -> do
      let unused = error "discovery invoked an instance callback"
          legacy =
            (PMInspection.processManagerInspector pmSnapshotProcessManager (categoryUnsafe "pm:counter") (\_ _ -> unused))
              { PMInspection.streamFor = \_ -> unused,
                PMInspection.correlationOf = \_ -> unused,
                PMInspection.stateLabel = \_ -> unused,
                PMInspection.enabledInputs = \_ -> unused
              }
          definition :: SnapshotPolicy (CounterState, RegFile SnapshotCounterRegs) -> ValidatedSnapshotCounterEventStream
          definition policy = mkEventStreamOrThrow "discovery" (pmSnapshotCounterEventStreamDef {EventStream.snapshotPolicy = policy, EventStream.resolveStreamName = \_ -> unused})
          domain = PMInspection.domainProcessManagerInspector domainProcessManager (categoryUnsafe "domain") (\_ _ -> unused)
          reactive = PMInspection.reactiveProcessManagerInspector counterReactionManager (categoryUnsafe "reactive") (\_ _ -> unused)
          catalog =
            Map.fromList
              [ ("z-alias", PMInspection.SomeProcessManagerInspector legacy),
                ("a-custom", PMInspection.SomeProcessManagerInspector (legacy {PMInspection.eventStream = definition (Custom (\_ _ _ -> unused))})),
                ("b-never", PMInspection.SomeProcessManagerInspector (legacy {PMInspection.eventStream = definition Never})),
                ("c-terminal", PMInspection.SomeProcessManagerInspector (legacy {PMInspection.eventStream = definition OnTerminal})),
                ("domain", PMInspection.SomeProcessManagerInspector domain),
                ("reactive", PMInspection.SomeProcessManagerInspector reactive)
              ]
          summaries = PMInspection.listProcessManagerTypes catalog
      PMInspection.listProcessManagerTypes Map.empty `shouldBe` []
      map (^. #name) summaries `shouldBe` ["a-custom", "b-never", "c-terminal", "domain", "reactive", "z-alias"]
      map (^. #snapshotPolicy) summaries `shouldBe` ["custom", "never", "on_terminal", "never", "never", "every:2"]
      map (^. #snapshotsConfigured) summaries `shouldBe` [True, True, True, False, False, True]
      map (^. #timersConfigured) summaries `shouldBe` replicate 6 Nothing
      map (^. #category) summaries `shouldBe` ["pm:counter", "pm:counter", "pm:counter", "domain", "reactive", "pm:counter"]
      encoded <- evaluate (LazyByteString.length (Aeson.encode (map PMInspection.processManagerTypeJson summaries)))
      encoded `shouldSatisfy` (> 0)
      forM_ (summaries <> [PMInspection.ProcessManagerTypeSummary "known-timers" "timer-metadata" False "never" (Just True), PMInspection.ProcessManagerTypeSummary "no-timers" "timer-metadata" False "never" (Just False), PMInspection.ProcessManagerTypeSummary "escaped-\"\\\n界" "category-界" True "custom" Nothing]) $ \summary ->
        Aeson.eitherDecode (Aeson.encode summary) `shouldBe` Right (PMInspection.processManagerTypeJson summary)
      Aeson.eitherDecode (Aeson.encode summaries) `shouldBe` Right (Aeson.toJSON (map PMInspection.processManagerTypeJson summaries))
    it "instance view equals the runtime's own rebuild" $ \(storeHandle, StoreRunner runner) -> do
      let options = defaultRunCommandOptions & #inspectionProvenance .~ CaptureInspectionProvenance
          definition = unvalidated pmSnapshotCounterEventStream
          Just codec = definition ^. #stateCodec
          display state registers = codec ^. #encode $ (state, registers)
          inspector = PMInspection.processManagerInspector pmSnapshotProcessManager (categoryUnsafe "pm:counter") display
          inspect value correlation = runner (PMInspection.inspectProcessManagerInstance value (PMInspection.InstanceViewRequest 20) correlation)
      forM_ [1 .. 3] $ \n -> do
        let source = recordedFromEventId (EventId (UUID.fromWords 0 0 0 n)) (CounterAdded (fromIntegral n))
        Right (Right _) <- runner (runProcessManagerOnce options pmSnapshotProcessManager source (CounterAdded (fromIntegral n)))
        pure ()
      Right (Right rebuilt) <- runner (hydrateFull inspectionRunCommandOptions definition ((pmSnapshotProcessManager ^. #streamFor) "order-1"))
      Right (Right (Just view)) <- inspect inspector "order-1"
      view ^. #state `shouldBe` Just (display (rebuilt ^. #state) (rebuilt ^. #registers))
      view ^. #streamVersion `shouldBe` rebuilt ^. #streamVersion
      view ^. #hydration `shouldBe` Just (FromSnapshot (StreamVersion 2))
      view ^. #waitingFor `shouldSatisfy` (not . null)
      let noCodec = inspector & #eventStream .~ mkEventStreamOrThrow "inspection-no-codec" definition {stateCodec = Nothing, snapshotPolicy = Never}
      Right (Right (Just replayed)) <- inspect noCodec "order-1"
      replayed ^. #state `shouldBe` view ^. #state
      replayed ^. #hydration `shouldBe` Just (FullReplay NoStateCodec)
      Right absent <- inspect inspector "missing"
      absent `shouldBe` Right Nothing
      Right _ <- Store.runStoreIO storeHandle (Store.softDeleteStream (StreamName "pm:counter-snap-order-1"))
      Right (Right (Just deleted)) <- inspect inspector "order-1"
      deleted ^. #state `shouldBe` Nothing
      deleted ^. #hydration `shouldBe` Nothing
      deleted ^. #deletedAt `shouldSatisfy` isJust

    it "advances manager listings across rejected raw rows" $ \(_, StoreRunner runner) -> do
      let inspector =
            (PMInspection.processManagerInspector counterProcessManager (categoryUnsafe "pm:counter") (\state _ -> Aeson.toJSON (show state)))
              & #correlationOf
              .~ (\(StreamName raw) -> if raw == "pm:counter-c" then Just ("c" :: Text) else Nothing)
          readPage after = runner (PMInspection.listProcessManagerInstances inspector (PMInspection.InstanceListRequest 2 after))
      forM_ ["a", "b", "c"] $ \key -> do
        Right (Right _) <- runner (runCommand defaultRunCommandOptions counterEventStream (stream ("pm:counter-" <> key)) (Add 1))
        pure ()
      Right (Right first) <- readPage Nothing
      first ^. #items `shouldBe` []
      first ^. #skipped `shouldBe` 2
      first ^. #next `shouldSatisfy` isJust
      Right (Right second) <- readPage (first ^. #next)
      map (^. #correlationId) (second ^. #items) `shouldBe` ["c"]
      second ^. #next `shouldBe` Nothing

    it "inspects modern reaction state without inventing input-dependent dispatch provenance" $ \(storeHandle, StoreRunner runner) -> do
      let manager = counterReactionManager {Reaction.name = "inspection-reaction", Reaction.streamFor = \cid -> stream ("inspectionreaction-" <> cid)}
          inspector = PMInspection.reactiveProcessManagerInspector manager (categoryUnsafe "inspectionreaction") (\state _ -> Aeson.toJSON (show state))
          source = recordedFromEventId (EventId sampleUuid) (CounterAdded 5)
          target = stream "inspection-target-dependent" :: Stream CounterCommand
          timer = counterTimerRequest & #processManagerName .~ "inspection-reaction" & #correlationId .~ "one"
          legacy = PMInspection.ReactionProvenance (source ^. #eventId) (source ^. #globalPosition) (source ^. #originalStreamId) [(0, StreamName "fictional-target")] [] "legacy-positional-v1" False
          options = defaultRunCommandOptions & #metadata ?~ object ["keiro.pm" Aeson..= PMInspection.encodeReactionProvenance legacy]
          plan = Reaction.AdvanceReaction (Add 5) [] [Reaction.FollowDispatch (PMCommand target (Add 2)), Reaction.FollowDispatch (PMCommand target (Add 3)), Reaction.FollowSchedule Reaction.Once timer]
          inspect cid = runner (PMInspection.inspectProcessManagerInstance inspector (PMInspection.InstanceViewRequest 20) cid)
      Right (Right _) <- runner (Reaction.runReactiveProcessManagerOnce options manager source ("one", plan))
      Right targetEvents <- runner (Store.readStreamForward (StreamName "inspection-target-dependent") (StreamVersion 0) 10)
      Vector.length targetEvents `shouldBe` 2
      Right (Right rebuilt) <- runner (hydrateFull inspectionRunCommandOptions (unvalidated multiCounterEventStream) ((manager ^. #streamFor) "one"))
      Right (Right (Just view)) <- inspect "one"
      view ^. #state `shouldBe` Just (Aeson.toJSON (show (rebuilt ^. #state)))
      view ^. #streamVersion `shouldBe` StreamVersion 2
      view ^. #waitingFor `shouldSatisfy` (not . null)
      length (view ^. #pendingTimers . #timers) `shouldBe` 1
      Just last <- pure (view ^. #lastReaction)
      last ^. #streamVersion `shouldBe` StreamVersion 2
      last ^. #provenance `shouldBe` Nothing
      last ^. #sourceStreamName `shouldBe` Nothing
      last ^. #dispatchedCommands `shouldBe` []
      -- Even a valid legacy-looking frame on the latest persisted event is ignored.
      Right events <- runner (Store.readStreamForward (StreamName "inspectionreaction-one") (StreamVersion 0) 10)
      (Vector.last events ^. #metadata) `shouldSatisfy` isJust
      let json = PMInspection.processManagerViewJson view
      case json of
        Aeson.Object fields -> case KeyMap.lookup "last_reaction" fields of
          Just (Aeson.Object reaction) -> do
            KeyMap.lookup "provenance_status" reaction `shouldBe` Just (Aeson.String "unavailable")
            KeyMap.lookup "provenance" reaction `shouldBe` Just Aeson.Null
          other -> expectationFailure (show other)
        other -> expectationFailure (show other)
      Right (Right _) <- runner (Reaction.runReactiveProcessManagerOnce defaultRunCommandOptions manager (recordedFromEventId (EventId sampleUuid2) (CounterAdded 1)) ("one", Reaction.NoAdvance []))
      Right (Right (Just unchanged)) <- inspect "one"
      unchanged ^. #lastReaction `shouldBe` view ^. #lastReaction
      Right (Right _) <- runner (Reaction.runReactiveProcessManagerOnce defaultRunCommandOptions manager (recordedFromEventId (EventId sampleUuid3) (CounterAdded 1)) ("two", Reaction.AdvanceReaction (Add 1) [] []))
      Right (Right page) <- runner (PMInspection.listProcessManagerInstances inspector (PMInspection.InstanceListRequest 1 Nothing))
      map (^. #correlationId) (page ^. #items) `shouldBe` ["one"]
      Right (Right next) <- runner (PMInspection.listProcessManagerInstances inspector (PMInspection.InstanceListRequest 1 (page ^. #next)))
      map (^. #correlationId) (next ^. #items) `shouldBe` ["two"]
      let silentManager = silentReactionManager {Reaction.name = "inspection-silent", Reaction.streamFor = \cid -> stream ("inspectionsilent-" <> cid)}
          silentInspector = PMInspection.reactiveProcessManagerInspector silentManager (categoryUnsafe "inspectionsilent") (\state _ -> Aeson.toJSON (show state))
      Right (Right _) <- runner (Reaction.runReactiveProcessManagerOnce defaultRunCommandOptions silentManager source ("one", Reaction.AdvanceReaction NoOpSilently [] []))
      Right silent <- runner (PMInspection.inspectProcessManagerInstance silentInspector (PMInspection.InstanceViewRequest 20) "one")
      silent `shouldBe` Right Nothing
      Right absent <- inspect "missing"
      absent `shouldBe` Right Nothing
      Right _ <- Store.runStoreIO storeHandle (Store.softDeleteStream (StreamName "inspectionreaction-one"))
      Right (Right (Just deleted)) <- inspect "one"
      deleted ^. #state `shouldBe` Nothing
      deleted ^. #lastReaction `shouldBe` Nothing

    it "records source provenance for explicit inspection capture" $ \(_, StoreRunner runner) -> do
      let source = recordedFromEventId (EventId sampleUuid) (CounterAdded 9)
      let options = defaultRunCommandOptions & #inspectionProvenance .~ CaptureInspectionProvenance & #metadata ?~ Aeson.object ["actor" Aeson..= ("ops" :: Text)]
      Right (Right _) <- runner (runProcessManagerOnce options counterProcessManager source (CounterAdded 9))
      Right events <- runner (Store.readStreamForward (StreamName "pm:counter-order-1") (StreamVersion 0) 1)
      Vector.length events `shouldBe` 1
      case Vector.head events ^. #metadata of
        Just (Aeson.Object fields) -> do
          KeyMap.lookup "actor" fields `shouldBe` Just (Aeson.String "ops")
          Just frame <- pure (KeyMap.lookup "keiro.pm" fields)
          Just provenance <- pure (PMInspection.decodeReactionProvenance frame)
          (provenance ^. #sourceEventId) `shouldBe` (source ^. #eventId)
          (provenance ^. #sourceGlobalPosition) `shouldBe` (source ^. #globalPosition)
          (provenance ^. #sourceStreamId) `shouldBe` (source ^. #originalStreamId)
          (provenance ^. #dispatched) `shouldBe` [(0, StreamName "counter-target-order-1")]
          (provenance ^. #truncated) `shouldBe` False
          -- Plan 361 M4: the binding was renamed (positionalProvenanceFamily);
          -- the stored family string is frozen.
          (provenance ^. #family) `shouldBe` "legacy-positional-v1"
          (KeyMap.lookup "family" =<< (case frame of Aeson.Object frameFields -> Just frameFields; _ -> Nothing))
            `shouldBe` Just (Aeson.String "legacy-positional-v1")
          LazyByteString.length (Aeson.encode frame) `shouldSatisfy` (<= 16384)
          let many = provenance & #dispatched .~ [(i, StreamName ("target-" <> Text.pack (show i))) | i <- [0 .. 99]] & #timerIds .~ replicate 100 (TimerId sampleUuid)
          Just prefix <- pure (PMInspection.decodeReactionProvenance (PMInspection.encodeReactionProvenance many))
          length (prefix ^. #dispatched) `shouldBe` 64
          length (prefix ^. #timerIds) `shouldBe` 64
          (prefix ^. #truncated) `shouldBe` True
          let escaped = many & #dispatched .~ [(i, StreamName (Text.replicate 400 "\"")) | i <- [0 .. 63]]
              limited = PMInspection.encodeReactionProvenance escaped
          Just sourceOnly <- pure (PMInspection.decodeReactionProvenance limited)
          (sourceOnly ^. #dispatched) `shouldBe` []
          (sourceOnly ^. #truncated) `shouldBe` True
          LazyByteString.length (Aeson.encode limited) `shouldSatisfy` (<= 16384)
          case frame of
            Aeson.Object body -> do
              PMInspection.decodeReactionProvenance (Aeson.Object (KeyMap.insert "family" (Aeson.String "other-family") body)) `shouldBe` Nothing
              let tooLarge = Aeson.toJSON [Aeson.object ["i" Aeson..= (0 :: Int), "target" Aeson..= Text.replicate 20000 "x"]]
              PMInspection.decodeReactionProvenance (Aeson.Object (KeyMap.insert "dispatched" tooLarge body)) `shouldBe` Nothing
            _ -> expectationFailure "expected provenance object"
        _ -> expectationFailure "expected source provenance metadata"
      (Vector.head events ^. #eventId) `shouldBe` deterministicCommandId "counter-pm" "order-1" (source ^. #eventId) (-1)
      let inspector = PMInspection.processManagerInspector counterProcessManager (categoryUnsafe "pm:counter") (\state _ -> Aeson.toJSON (show state))
      Right (Right (Just observed)) <- runner (PMInspection.inspectProcessManagerInstance inspector (PMInspection.InstanceViewRequest 20) "order-1")
      Just last <- pure (observed ^. #lastReaction)
      map (^. #witness) (last ^. #dispatchedCommands) `shouldBe` [PMInspection.EventPresent]
      map (^. #eventId) (last ^. #dispatchedCommands) `shouldBe` [deterministicCommandId "counter-pm" "order-1" (source ^. #eventId) 0]
      Right _ <- runner (Store.softDeleteStream (StreamName "counter-target-order-1"))
      Right (Right (Just afterDelete)) <- runner (PMInspection.inspectProcessManagerInstance inspector (PMInspection.InstanceViewRequest 20) "order-1")
      Just missingTarget <- pure (afterDelete ^. #lastReaction)
      map (^. #witness) (missingTarget ^. #dispatchedCommands) `shouldBe` [PMInspection.NotObserved]
      let another = recordedFromEventId (EventId sampleUuid2) (CounterAdded 9)
      Right invalid <- runner (runProcessManagerOnce (options & #metadata ?~ Aeson.String "invalid") counterProcessManager another (CounterAdded 9))
      invalid `shouldSatisfy` (\case Left (EncodeFailed (NonObjectCallerMetadata _)) -> True; _ -> False)
      Right (Right _) <- runner (runDomainProcessManagerOnce options domainProcessManager source (DomainDispatchInput "capture" [CoordinatorAccept 9]))
      Right domainEvents <- runner (Store.readStreamForward (StreamName "domain-pm:capture") (StreamVersion 0) 1)
      case Vector.head domainEvents ^. #metadata of
        Just (Aeson.Object fields) -> do
          Just domainFrame <- pure (KeyMap.lookup "keiro.pm" fields)
          Just provenance <- pure (PMInspection.decodeReactionProvenance domainFrame)
          (provenance ^. #dispatched) `shouldBe` [(0, StreamName "domain-pm-target:capture:0")]
        _ -> expectationFailure "expected domain manager provenance"

    it "advances manager state, emits a deterministic target command once, and schedules a timer" $ \(_storeHandle, StoreRunner _runner) -> do
      let sourceEvent = recordedFromEventId (EventId sampleUuid) (CounterAdded 9)
      result <-
        _runner $
          runProcessManagerOnce defaultRunCommandOptions counterProcessManager sourceEvent (CounterAdded 9)
      case result of
        Right (Right pmResult) -> do
          case pmResult ^. #managerResult of
            PMStateAppended managerResult ->
              managerResult ^. #streamVersion `shouldBe` StreamVersion 1
            other -> expectationFailure ("expected appended manager state, got " <> show other)
          case pmResult ^. #commandResults of
            [PMCommandAppended commandResult] ->
              commandResult ^. #eventsAppended `shouldBe` 1
            other -> expectationFailure ("expected one emitted command, got " <> show other)
          pmResult ^. #timersScheduled `shouldBe` 1
        other -> expectationFailure ("expected process-manager success, got " <> show other)
      Right managerEvents <-
        _runner $
          Store.readStreamForward (StreamName "pm:counter-order-1") (StreamVersion 0) 10
      Right targetEvents <-
        _runner $
          Store.readStreamForward (StreamName "counter-target-order-1") (StreamVersion 0) 10
      Vector.length managerEvents `shouldBe` 1
      (Vector.head managerEvents ^. #metadata) `shouldBe` Just (Aeson.object ["schemaVersion" Aeson..= (1 :: Int)])
      Vector.length targetEvents `shouldBe` 1
      timer <-
        _runner $
          claimDueTimer dueTimerTime
      case timer of
        Right (Just row) -> do
          row ^. #processManagerName `shouldBe` "counter-pm"
          row ^. #correlationId `shouldBe` "order-1"
        other -> expectationFailure ("expected scheduled timer row, got " <> show other)

    it "schedules timers when the manager command emits no events" $ \(_storeHandle, StoreRunner _runner) -> do
      let sourceEvent = recordedFromEventId (EventId sampleUuid) (CounterAdded 9)
      result <-
        _runner $
          runProcessManagerOnce defaultRunCommandOptions timerOnlyProcessManager sourceEvent (CounterAdded 9)
      case result of
        Right (Right pmResult) -> do
          case pmResult ^. #managerResult of
            PMStateAppended managerResult -> do
              managerResult ^. #streamVersion `shouldBe` StreamVersion 0
              managerResult ^. #eventsAppended `shouldBe` 0
            other -> expectationFailure ("expected no-op manager state, got " <> show other)
          pmResult ^. #commandResults `shouldBe` []
          pmResult ^. #timersScheduled `shouldBe` 1
        other -> expectationFailure ("expected process-manager success, got " <> show other)
      dueCount <-
        _runner $
          countDueTimers dueTimerTime
      dueCount `shouldBe` Right 1
      timer <-
        _runner $
          claimDueTimer dueTimerTime
      case timer of
        Right (Just row) -> do
          row ^. #processManagerName `shouldBe` "timer-only-pm"
          row ^. #correlationId `shouldBe` "order-1"
        other -> expectationFailure ("expected scheduled timer row, got " <> show other)

    it "treats duplicate input delivery as idempotent state and command dispatch" $ \(_storeHandle, StoreRunner _runner) -> do
      let sourceEvent = recordedFromEventId (EventId sampleUuid2) (CounterAdded 4)
      Right (Right _) <-
        _runner $
          runProcessManagerOnce defaultRunCommandOptions counterProcessManager sourceEvent (CounterAdded 4)
      duplicate <-
        _runner $
          runProcessManagerOnce defaultRunCommandOptions counterProcessManager sourceEvent (CounterAdded 4)
      case duplicate of
        Right (Right pmResult) -> do
          pmResult ^. #managerResult `shouldSatisfy` \case
            PMStateDuplicate {} -> True
            _ -> False
          pmResult ^. #commandResults `shouldSatisfy` \case
            [PMCommandDuplicate {}] -> True
            _ -> False
        other -> expectationFailure ("expected idempotent duplicate handling, got " <> show other)
      Right managerEvents <-
        _runner $
          Store.readStreamForward (StreamName "pm:counter-order-1") (StreamVersion 0) 10
      Right targetEvents <-
        _runner $
          Store.readStreamForward (StreamName "counter-target-order-1") (StreamVersion 0) 10
      Vector.length managerEvents `shouldBe` 1
      Vector.length targetEvents `shouldBe` 1

    it "deduplicates current UTF-8 process-manager state and command redelivery" $ \(storeHandle, StoreRunner _runner) -> do
      let sourceEvent = recordedFromEventId (EventId sampleUuid) (CounterAdded 9)
          correlationId = "\x4E2D\x6587-42"
          managerStreamName = StreamName "pm:counter-unicode"
          targetStreamName = StreamName "counter-target-unicode"
          managerId = deterministicCommandId "unicode-pm" correlationId (sourceEvent ^. #eventId) (-1)
          commandId = deterministicCommandId "unicode-pm" correlationId (sourceEvent ^. #eventId) 0
      appendCounterEventWithId storeHandle managerStreamName managerId (CounterAdded 9)
      appendCounterEventWithId storeHandle targetStreamName commandId (CounterAdded 9)
      Right (Right pmResult) <-
        _runner $
          runProcessManagerOnce defaultRunCommandOptions unicodeCounterProcessManager sourceEvent (CounterAdded 9)
      Right managerEvents <- _runner $ Store.readStreamForward managerStreamName (StreamVersion 0) 10
      Right targetEvents <- _runner $ Store.readStreamForward targetStreamName (StreamVersion 0) 10
      ( pmResult ^. #managerResult,
        pmResult ^. #commandResults,
        Vector.length managerEvents,
        Vector.length targetEvents
        )
        `shouldBe` ( PMStateDuplicate managerId,
                     [PMCommandDuplicate commandId],
                     1,
                     1
                   )

    it "deduplicates current UTF-8 domain process-manager state and command redelivery" $ \(storeHandle, StoreRunner _runner) -> do
      let sourceEvent = recordedFromEventId (EventId sampleUuid) (CounterAdded 9)
          correlationId = "\x4E2D\x6587-9"
          managerStreamName = StreamName ("domain-pm:" <> correlationId)
          targetStreamName = StreamName ("domain-pm-target:" <> correlationId <> ":0")
          managerId = deterministicCommandId "domain-pm" correlationId (sourceEvent ^. #eventId) (-1)
          commandId = deterministicCommandId "domain-pm" correlationId (sourceEvent ^. #eventId) 0
          input = DomainDispatchInput correlationId [CoordinatorAccept 9]
      appendCounterEventWithId storeHandle managerStreamName managerId (CounterAdded 1)
      appendCounterEventWithId storeHandle targetStreamName commandId (CounterAdded 9)
      Right (Right pmResult) <-
        _runner $
          runDomainProcessManagerOnce defaultRunCommandOptions domainProcessManager sourceEvent input
      Right managerEvents <- _runner $ Store.readStreamForward managerStreamName (StreamVersion 0) 10
      Right targetEvents <- _runner $ Store.readStreamForward targetStreamName (StreamVersion 0) 10
      ( pmResult ^. #managerResult,
        pmResult ^. #commandResults,
        Vector.length managerEvents,
        Vector.length targetEvents
        )
        `shouldBe` ( PMStateDuplicate managerId,
                     [DomainPMCommandDuplicate commandId],
                     1,
                     1
                   )

    it "replays a Kiroku dead letter freshly and deduplicates a second replay" $ \(_storeHandle, StoreRunner _runner) -> do
      let subName = SubscriptionName "counter-pm-replay-fresh"
          replayHandler recorded =
            case decodeRecorded counterCodec recorded of
              Left err -> pure (Left (Text.pack (show err)))
              Right input -> do
                outcome <-
                  runProcessManagerOnce
                    defaultRunCommandOptions
                    counterProcessManager
                    recorded
                    input
                pure $
                  case outcome of
                    Left err -> Left (Text.pack (show err))
                    Right result -> Right (classifyProcessManagerReplay result)
      source <- deadLetterCounterSource _storeHandle subName (CounterAdded 7)
      Right listed <- _runner (listSubscriptionDeadLetters subName 0)
      Vector.length listed `shouldBe` 1

      Right firstPass <-
        _runner $
          replaySubscriptionDeadLetters subName 0 replayHandler
      firstPass
        `shouldBe` [ ReplayOutcome
                       { replayGlobalPosition = source ^. #globalPosition,
                         replayEventId = source ^. #eventId,
                         replayResult = ReplayedFresh
                       }
                   ]
      processManagerReplayCounts _storeHandle `shouldReturn` (1, 1)

      Right secondPass <-
        _runner $
          replaySubscriptionDeadLetters subName 0 replayHandler
      secondPass
        `shouldBe` [ ReplayOutcome
                       { replayGlobalPosition = source ^. #globalPosition,
                         replayEventId = source ^. #eventId,
                         replayResult = ReplayedDuplicate
                       }
                   ]
      processManagerReplayCounts _storeHandle `shouldReturn` (1, 1)
      Right retained <- _runner (listSubscriptionDeadLetters subName 0)
      Vector.length retained `shouldBe` 1

    it "reports an already-processed Kiroku dead letter without appending" $ \(_storeHandle, StoreRunner _runner) -> do
      let subName = SubscriptionName "counter-pm-replay-duplicate"
          replayHandler recorded =
            case decodeRecorded counterCodec recorded of
              Left err -> pure (Left (Text.pack (show err)))
              Right input -> do
                outcome <-
                  runProcessManagerOnce
                    defaultRunCommandOptions
                    counterProcessManager
                    recorded
                    input
                pure $
                  case outcome of
                    Left err -> Left (Text.pack (show err))
                    Right result -> Right (classifyProcessManagerReplay result)
      source <- deadLetterCounterSource _storeHandle subName (CounterAdded 8)
      Right (Right _) <-
        _runner $
          runProcessManagerOnce
            defaultRunCommandOptions
            counterProcessManager
            source
            (CounterAdded 8)
      countsBefore <- processManagerReplayCounts _storeHandle

      Right outcomes <-
        _runner $
          replaySubscriptionDeadLetters subName 0 replayHandler
      outcomes
        `shouldBe` [ ReplayOutcome
                       { replayGlobalPosition = source ^. #globalPosition,
                         replayEventId = source ^. #eventId,
                         replayResult = ReplayedDuplicate
                       }
                   ]
      processManagerReplayCounts _storeHandle `shouldReturn` countsBefore

    it "keeps multiple workflow process managers isolated by configured streams and categories" $ \(_storeHandle, StoreRunner _runner) -> do
      let sourceEvent = recordedFromEventId (EventId sampleUuid) (CounterAdded 6)
          fulfillmentManager =
            workflowProcessManager
              "fulfillment-pm"
              "pm:fulfillment"
              "fulfillment-target-order-1"
          billingManager =
            workflowProcessManager
              "billing-pm"
              "pm:billing"
              "billing-target-order-1"
      fulfillmentResult <-
        _runner $
          runProcessManagerOnce defaultRunCommandOptions fulfillmentManager sourceEvent (CounterAdded 6)
      billingResult <-
        _runner $
          runProcessManagerOnce defaultRunCommandOptions billingManager sourceEvent (CounterAdded 6)
      assertWorkflowProcessManagerAppended fulfillmentResult
      assertWorkflowProcessManagerAppended billingResult

      Right fulfillmentManagerEvents <-
        _runner $
          Store.readStreamForward (StreamName "pm:fulfillment-order-1") (StreamVersion 0) 10
      Right billingManagerEvents <-
        _runner $
          Store.readStreamForward (StreamName "pm:billing-order-1") (StreamVersion 0) 10
      Right fulfillmentTargetEvents <-
        _runner $
          Store.readStreamForward (StreamName "fulfillment-target-order-1") (StreamVersion 0) 10
      Right billingTargetEvents <-
        _runner $
          Store.readStreamForward (StreamName "billing-target-order-1") (StreamVersion 0) 10
      Vector.length fulfillmentManagerEvents `shouldBe` 1
      Vector.length billingManagerEvents `shouldBe` 1
      Vector.length fulfillmentTargetEvents `shouldBe` 1
      Vector.length billingTargetEvents `shouldBe` 1

      Right fulfillmentCategoryEvents <-
        _runner $
          Store.readCategory (CategoryName "pm:fulfillment") (GlobalPosition 0) 10
      Right billingCategoryEvents <-
        _runner $
          Store.readCategory (CategoryName "pm:billing") (GlobalPosition 0) 10
      Right sharedPmCategoryEvents <-
        _runner $
          Store.readCategory (CategoryName "pm") (GlobalPosition 0) 10
      Right sharedPmNamespaceEvents <-
        _runner $
          Store.readCategory (CategoryName "pm:") (GlobalPosition 0) 10
      Vector.length fulfillmentCategoryEvents `shouldBe` 1
      Vector.length billingCategoryEvents `shouldBe` 1
      sharedPmCategoryEvents `shouldBe` Vector.empty
      sharedPmNamespaceEvents `shouldBe` Vector.empty

    it "worker finalizes AckOk through the ack handle on success" $ \(_storeHandle, StoreRunner _runner) -> do
      decisionsRef <- newIORef []
      let sourceEvent = recordedFromEventId (EventId sampleUuid) (CounterAdded 9)
          messages = [(sourceEvent, CounterAdded 9)]
          adapter = inMemoryAdapter decisionsRef messages
      Right () <-
        _runner $
          runProcessManagerWorker defaultRunCommandOptions counterProcessManager adapter Just
      decisions <- readIORef decisionsRef
      decisions `shouldBe` [AckOk]

    it "worker halts instead of acking when a target dispatch is rejected" $ \(_storeHandle, StoreRunner _runner) -> do
      decisionsRef <- newIORef []
      let sourceEvent = recordedFromEventId (EventId sampleUuid) (CounterAdded 9)
          messages = [(sourceEvent, CounterAdded 9)]
          adapter = inMemoryAdapter decisionsRef messages
          rejectingPm =
            (counterProcessManager :: ProcessManager CounterEvent (HsPred '[] CounterCommand) '[] CounterState CounterCommand CounterEvent (HsPred '[] CounterCommand) '[] CounterState CounterCommand CounterEvent)
              { targetEventStream = rejectingEventStream
              }
      Right () <-
        _runner $
          runProcessManagerWorker defaultRunCommandOptions rejectingPm adapter Just
      decisions <- readIORef decisionsRef
      decisions `shouldSatisfy` \case
        [AckHalt (HaltFatal _)] -> True
        _ -> False
      Right targetEvents <-
        _runner $
          Store.readStreamForward (StreamName "counter-target-order-1") (StreamVersion 0) 10
      Right managerEvents <-
        _runner $
          Store.readStreamForward (StreamName "pm:counter-order-1") (StreamVersion 0) 10
      Vector.length targetEvents `shouldBe` 0
      Vector.length managerEvents `shouldBe` 1

    it "dead-letters a rejected dispatch and continues to the next event" $ \(_storeHandle, StoreRunner _runner) -> do
      (exporter, metricsRef) <- inMemoryMetricExporter
      (provider, _env) <-
        createMeterProvider
          emptyMaterializedResources
          defaultSdkMeterProviderOptions {metricExporter = Just exporter}
      meter <- getMeter provider Telemetry.keiroInstrumentationLibrary
      keiroMetrics <- Telemetry.newKeiroMetrics meter
      decisionsRef <- newIORef []
      let first = recordedFromEventId (EventId sampleUuid) (CounterAdded 9)
          second = recordedFromEventId (EventId sampleUuid2) (CounterAdded 1)
          messages = [(first, CounterAdded 9), (second, CounterAdded 1)]
          adapter = inMemoryAdapter decisionsRef messages
          policyPm =
            (counterProcessManager :: ProcessManager CounterEvent (HsPred '[] CounterCommand) '[] CounterState CounterCommand CounterEvent (HsPred '[] CounterCommand) '[] CounterState CounterCommand CounterEvent)
              { targetEventStream = rejectNineEventStream
              }
          workerOptions =
            defaultWorkerOptions
              & #rejectedCommandPolicy
              .~ RejectedDeadLetter
              & #metrics
              ?~ keiroMetrics
      Right () <-
        _runner $
          runProcessManagerWorkerWith workerOptions defaultRunCommandOptions policyPm adapter Just
      readIORef decisionsRef `shouldReturn` [AckOk, AckOk]
      Right deadLetters <- _runner (listDispatchDeadLetters "counter-pm")
      case deadLetters of
        [row] -> do
          row ^. #dispatcherKind `shouldBe` DispatcherProcessManager
          row ^. #correlationId `shouldBe` "order-1"
          row ^. #sourceEventId `shouldBe` EventId sampleUuid
          row ^. #emitIndex `shouldBe` 0
          row ^. #targetStreamName `shouldBe` StreamName "counter-target-order-1"
          row ^. #errorClass `shouldBe` "command_rejected"
          row ^. #attemptCount `shouldBe` 1
        other -> expectationFailure ("expected one rejected dispatch dead letter, got " <> show other)
      Right targetEvents <-
        _runner $
          Store.readStreamForward (StreamName "counter-target-order-1") (StreamVersion 0) 10
      Right managerEvents <-
        _runner $
          Store.readStreamForward (StreamName "pm:counter-order-1") (StreamVersion 0) 10
      Vector.length targetEvents `shouldBe` 1
      Vector.length managerEvents `shouldBe` 2
      _ <- forceFlushMeterProvider provider Nothing
      exported <- readIORef metricsRef
      lookup "keiro.dispatch.deadlettered" (flattenScalarPoints exported) `shouldBe` Just (IntNumber 1)

    it "skips a rejected dispatch without writing a dead-letter row" $ \(_storeHandle, StoreRunner _runner) -> do
      (exporter, metricsRef) <- inMemoryMetricExporter
      (provider, _env) <-
        createMeterProvider
          emptyMaterializedResources
          defaultSdkMeterProviderOptions {metricExporter = Just exporter}
      meter <- getMeter provider Telemetry.keiroInstrumentationLibrary
      keiroMetrics <- Telemetry.newKeiroMetrics meter
      decisionsRef <- newIORef []
      let sourceEvent = recordedFromEventId (EventId sampleUuid) (CounterAdded 9)
          adapter = inMemoryAdapter decisionsRef [(sourceEvent, CounterAdded 9)]
          rejectingPm =
            (counterProcessManager :: ProcessManager CounterEvent (HsPred '[] CounterCommand) '[] CounterState CounterCommand CounterEvent (HsPred '[] CounterCommand) '[] CounterState CounterCommand CounterEvent)
              { targetEventStream = rejectingEventStream
              }
          workerOptions =
            defaultWorkerOptions
              & #rejectedCommandPolicy
              .~ RejectedSkip
              & #metrics
              ?~ keiroMetrics
      Right () <-
        _runner $
          runProcessManagerWorkerWith workerOptions defaultRunCommandOptions rejectingPm adapter Just
      readIORef decisionsRef `shouldReturn` [AckOk]
      Right deadLetters <- _runner (listDispatchDeadLetters "counter-pm")
      deadLetters `shouldBe` []
      _ <- forceFlushMeterProvider provider Nothing
      exported <- readIORef metricsRef
      lookup "keiro.dispatch.deadlettered" (flattenScalarPoints exported) `shouldBe` Just (IntNumber 1)

    it "dead-letters a manager-state rejection at emit index minus one" $ \(_storeHandle, StoreRunner _runner) -> do
      decisionsRef <- newIORef []
      let sourceEvent = recordedFromEventId (EventId sampleUuid) (CounterAdded 9)
          adapter = inMemoryAdapter decisionsRef [(sourceEvent, CounterAdded 9)]
          rejectingManager =
            (counterProcessManager :: ProcessManager CounterEvent (HsPred '[] CounterCommand) '[] CounterState CounterCommand CounterEvent (HsPred '[] CounterCommand) '[] CounterState CounterCommand CounterEvent)
              { eventStream = rejectingEventStream
              }
          workerOptions = defaultWorkerOptions & #rejectedCommandPolicy .~ RejectedDeadLetter
      Right () <-
        _runner $
          runProcessManagerWorkerWith workerOptions defaultRunCommandOptions rejectingManager adapter Just
      readIORef decisionsRef `shouldReturn` [AckOk]
      Right deadLetters <- _runner (listDispatchDeadLetters "counter-pm")
      case deadLetters of
        [row] -> do
          row ^. #emitIndex `shouldBe` (-1)
          row ^. #targetStreamName `shouldBe` StreamName "pm:counter-order-1"
          row ^. #errorClass `shouldBe` "command_rejected"
        other -> expectationFailure ("expected one manager-state dead letter, got " <> show other)
      Right managerEvents <-
        _runner $
          Store.readStreamForward (StreamName "pm:counter-order-1") (StreamVersion 0) 10
      managerEvents `shouldBe` Vector.empty

    it "keeps rejected-dispatch dead letters idempotent on source redelivery" $ \(_storeHandle, StoreRunner _runner) -> do
      decisionsRef <- newIORef []
      let sourceEvent = recordedFromEventId (EventId sampleUuid) (CounterAdded 9)
          adapter = inMemoryAdapter decisionsRef [(sourceEvent, CounterAdded 9), (sourceEvent, CounterAdded 9)]
          rejectingPm =
            (counterProcessManager :: ProcessManager CounterEvent (HsPred '[] CounterCommand) '[] CounterState CounterCommand CounterEvent (HsPred '[] CounterCommand) '[] CounterState CounterCommand CounterEvent)
              { targetEventStream = rejectingEventStream
              }
          workerOptions = defaultWorkerOptions & #rejectedCommandPolicy .~ RejectedDeadLetter
      Right () <-
        _runner $
          runProcessManagerWorkerWith workerOptions defaultRunCommandOptions rejectingPm adapter Just
      readIORef decisionsRef `shouldReturn` [AckOk, AckOk]
      Right deadLetters <- _runner (listDispatchDeadLetters "counter-pm")
      Prelude.length deadLetters `shouldBe` 1

    it "records dispatch failures through worker metrics" $ \(_storeHandle, StoreRunner _runner) -> do
      (exporter, metricsRef) <- inMemoryMetricExporter
      (provider, _env) <-
        createMeterProvider
          emptyMaterializedResources
          defaultSdkMeterProviderOptions {metricExporter = Just exporter}
      meter <- getMeter provider Telemetry.keiroInstrumentationLibrary
      keiroMetrics <- Telemetry.newKeiroMetrics meter
      decisionsRef <- newIORef []
      let sourceEvent = recordedFromEventId (EventId sampleUuid) (CounterAdded 9)
          messages = [(sourceEvent, CounterAdded 9)]
          adapter = inMemoryAdapter decisionsRef messages
          rejectingPm =
            (counterProcessManager :: ProcessManager CounterEvent (HsPred '[] CounterCommand) '[] CounterState CounterCommand CounterEvent (HsPred '[] CounterCommand) '[] CounterState CounterCommand CounterEvent)
              { targetEventStream = rejectingEventStream
              }
          workerOptions = defaultWorkerOptions & #metrics ?~ keiroMetrics
      Right () <-
        _runner $
          runProcessManagerWorkerWith workerOptions defaultRunCommandOptions rejectingPm adapter Just
      _ <- forceFlushMeterProvider provider Nothing
      exported <- readIORef metricsRef
      lookup "keiro.dispatch.failed" (flattenScalarPoints exported) `shouldBe` Just (IntNumber 1)

    it "classifies transient store failures as retry and deterministic command failures as halt" $ \(_storeHandle, StoreRunner _runner) -> do
      isRejectionClass CommandRejected `shouldBe` True
      isRejectionClass (CommandAmbiguous [0, 1]) `shouldBe` True
      isRejectionClass (EncodeFailed (NonObjectCallerMetadata Aeson.Null)) `shouldBe` False
      ackForCommandError (RetryDelay 5) (StoreFailed (Store.ConnectionLost "boom"))
        `shouldBe` AckRetry (RetryDelay 5)
      -- kiroku-store 0.8.0.0 types class-40 rollbacks separately from
      -- UnexpectedServerError. The transaction rolled back completely and
      -- nothing was committed, so the source event retries rather than halting
      -- the subscription; every other server code still halts.
      ackForCommandError
        (RetryDelay 5)
        (StoreFailed (Store.TransientTransactionFailure "40001" "could not serialize access"))
        `shouldBe` AckRetry (RetryDelay 5)
      ackForCommandError
        (RetryDelay 5)
        (StoreFailed (Store.TransientTransactionFailure "40P01" "deadlock detected"))
        `shouldBe` AckRetry (RetryDelay 5)
      digest <- maybe (fail "invalid test compaction digest") pure (mkCompactionDigest (ByteString.replicate 32 0))
      ackForCommandError
        (RetryDelay 5)
        (StoreFailed (Store.CompactionConcurrentMutation digest "concurrent reference"))
        `shouldBe` AckRetry (RetryDelay 5)
      ackForCommandError (RetryDelay 5) (StoreFailed (Store.EventDecodeFailed (Store.DecodeFailure (EventId sampleUuid) "bad payload")))
        `shouldSatisfy` \case
          AckHalt (HaltFatal _) -> True
          _ -> False
      ackForCommandError (RetryDelay 5) (StoreFailed (Store.UnexpectedServerError "XX000" "boom"))
        `shouldSatisfy` \case
          AckHalt (HaltFatal _) -> True
          _ -> False
      ackForCommandError (RetryDelay 5) CommandRejected `shouldSatisfy` \case
        AckHalt (HaltFatal _) -> True
        _ -> False
      ackForCommandError (RetryDelay 5) (CommandAmbiguous [0, 1]) `shouldSatisfy` \case
        AckHalt (HaltFatal _) -> True
        _ -> False

    it "worker applies poison-message policy on decode failure" $ \(_storeHandle, StoreRunner _runner) -> do
      let badMessages = ["not-decodable" :: Text]
      defaultDecisions <- newIORef []
      Right () <-
        _runner $
          runProcessManagerWorker
            defaultRunCommandOptions
            counterProcessManager
            (inMemoryAdapter defaultDecisions badMessages)
            (const Nothing)
      defaultObserved <- readIORef defaultDecisions
      defaultObserved `shouldSatisfy` \case
        [AckHalt (HaltFatal _)] -> True
        _ -> False

      skippedRef <- newIORef []
      skipDecisions <- newIORef []
      let skipOptions =
            defaultWorkerOptions
              & #poisonPolicy
              .~ PoisonSkip (\env -> liftIO (modifyIORef' skippedRef (<> [env ^. #payload])))
      Right () <-
        _runner $
          runProcessManagerWorkerWith
            skipOptions
            defaultRunCommandOptions
            counterProcessManager
            (inMemoryAdapter skipDecisions badMessages)
            (const Nothing)
      readIORef skipDecisions `shouldReturn` [AckOk]
      readIORef skippedRef `shouldReturn` badMessages

      deadLetterDecisions <- newIORef []
      deadLetterRef <- newIORef []
      let deadLetterOptions =
            defaultWorkerOptions
              & #poisonPolicy
              .~ PoisonDeadLetter (\env -> liftIO (modifyIORef' deadLetterRef (<> [env ^. #payload])))
      Right () <-
        _runner $
          runProcessManagerWorkerWith
            deadLetterOptions
            defaultRunCommandOptions
            counterProcessManager
            (inMemoryAdapter deadLetterDecisions badMessages)
            (const Nothing)
      deadLetterObserved <- readIORef deadLetterDecisions
      deadLetterObserved `shouldSatisfy` \case
        [AckDeadLetter (InvalidPayload _)] -> True
        _ -> False
      readIORef deadLetterRef `shouldReturn` badMessages

    it "folds a concurrent duplicate target dispatch to PMCommandDuplicate" $ \(_storeHandle, StoreRunner _runner) -> do
      insertCount <- newIORef (0 :: Int)
      let sourceEvent = recordedFromEventId (EventId sampleUuid) (CounterAdded 9)
          commandId = deterministicCommandId "counter-pm" "order-1" (sourceEvent ^. #eventId) 0
          targetStreamName = StreamName "counter-target-order-1"
          insertConcurrentTarget = do
            callNo <- atomicModifyIORef' insertCount (\n -> (n + 1, n))
            when (callNo == 1) $ appendCounterEventWithId _storeHandle targetStreamName commandId (CounterAdded 9)
          options =
            defaultRunCommandOptions
              & #beforeAppend
              .~ insertConcurrentTarget
              & #retryBackoffMicros
              .~ 0
      result <-
        _runner $
          runProcessManagerOnce options counterProcessManager sourceEvent (CounterAdded 9)
      case result of
        Right (Right pmResult) ->
          pmResult ^. #commandResults `shouldSatisfy` \case
            [PMCommandDuplicate duplicateId] -> duplicateId == commandId
            _ -> False
        other -> expectationFailure ("expected duplicate target dispatch fold, got " <> show other)
      Right targetEvents <-
        _runner $
          Store.readStreamForward targetStreamName (StreamVersion 0) 10
      Vector.length targetEvents `shouldBe` 1

    it "folds a concurrent duplicate manager-state append to PMStateDuplicate" $ \(_storeHandle, StoreRunner _runner) -> do
      insertCount <- newIORef (0 :: Int)
      let sourceEvent = recordedFromEventId (EventId sampleUuid) (CounterAdded 9)
          managerId = deterministicCommandId "counter-pm" "order-1" (sourceEvent ^. #eventId) (-1)
          managerStreamName = StreamName "pm:counter-order-1"
          insertConcurrentManager = do
            callNo <- atomicModifyIORef' insertCount (\n -> (n + 1, n))
            when (callNo == 0) $ appendCounterEventWithId _storeHandle managerStreamName managerId (CounterAdded 9)
          options =
            defaultRunCommandOptions
              & #beforeAppend
              .~ insertConcurrentManager
              & #retryBackoffMicros
              .~ 0
      result <-
        _runner $
          runProcessManagerOnce options counterProcessManager sourceEvent (CounterAdded 9)
      case result of
        Right (Right pmResult) -> do
          pmResult ^. #managerResult `shouldSatisfy` \case
            PMStateDuplicate duplicateId -> duplicateId == managerId
            _ -> False
          pmResult ^. #commandResults `shouldSatisfy` \case
            [PMCommandAppended {}] -> True
            _ -> False
        other -> expectationFailure ("expected duplicate manager-state fold, got " <> show other)

  describe "Keiro.ProcessManager duplicate confirmation" $ around (withFreshResourceStore fixture) $ do
    it "rejects a duplicate report carrying a different id" $ \(_storeHandle, StoreRunner _runner) -> do
      let targetStreamName = StreamName "duplicate-confirmation-mismatch"
          ourId = EventId sampleUuid
          otherId = EventId sampleUuid2
      appendCounterEventWithId _storeHandle targetStreamName otherId (CounterAdded 1)
      outcome <-
        _runner $
          confirmBenignDuplicate
            targetStreamName
            ourId
            (StoreFailed (Store.DuplicateEvent (Just otherId)))
      outcome `shouldBe` Right False

    it "rejects a matching id that exists only in another stream" $ \(_storeHandle, StoreRunner _runner) -> do
      let targetStreamName = StreamName "duplicate-confirmation-target"
          otherStreamName = StreamName "duplicate-confirmation-other"
          ourId = EventId sampleUuid
          targetEventId = EventId sampleUuid2
      appendCounterEventWithId _storeHandle targetStreamName targetEventId (CounterAdded 1)
      appendCounterEventWithId _storeHandle otherStreamName ourId (CounterAdded 1)
      outcome <-
        _runner $
          confirmBenignDuplicate
            targetStreamName
            ourId
            (StoreFailed (Store.DuplicateEvent (Just ourId)))
      outcome `shouldBe` Right False

    it "confirms matching and id-less duplicate reports when the id is in the target stream" $ \(_storeHandle, StoreRunner _runner) -> do
      let targetStreamName = StreamName "duplicate-confirmation-present"
          ourId = EventId sampleUuid
      appendCounterEventWithId _storeHandle targetStreamName ourId (CounterAdded 1)
      matchingOutcome <-
        _runner $
          confirmBenignDuplicate
            targetStreamName
            ourId
            (StoreFailed (Store.DuplicateEvent (Just ourId)))
      missingDetailOutcome <-
        _runner $
          confirmBenignDuplicate
            targetStreamName
            ourId
            (StoreFailed (Store.DuplicateEvent Nothing))
      matchingOutcome `shouldBe` Right True
      missingDetailOutcome `shouldBe` Right True

    it "rejects non-duplicate command failures" $ \(_storeHandle, StoreRunner _runner) -> do
      let targetStreamName = StreamName "duplicate-confirmation-non-duplicate"
          ourId = EventId sampleUuid
      appendCounterEventWithId _storeHandle targetStreamName ourId (CounterAdded 1)
      outcome <-
        _runner $
          confirmBenignDuplicate
            targetStreamName
            ourId
            (StoreFailed (Store.ConnectionLost "boom"))
      outcome `shouldBe` Right False

  describe "Keiro.ProcessManager snapshots" $ around (withFreshResourceStore fixture) $ do
    it "writes a snapshot of the manager state stream after the policy threshold" $ \(_storeHandle, StoreRunner _runner) -> do
      -- Two distinct source events, both correlating to "order-1", drive the one
      -- manager instance to manager-stream version 2, which Every 2 snapshots.
      let sourceA = recordedFromEventId (EventId sampleUuid) (CounterAdded 2)
          sourceB = recordedFromEventId (EventId sampleUuid2) (CounterAdded 3)
      Right (Right _) <-
        _runner $
          runProcessManagerOnce defaultRunCommandOptions pmSnapshotProcessManager sourceA (CounterAdded 2)
      Right (Right _) <-
        _runner $
          runProcessManagerOnce defaultRunCommandOptions pmSnapshotProcessManager sourceB (CounterAdded 3)
      Right managerEvents <-
        _runner $
          Store.readStreamForward (StreamName "pm:counter-snap-order-1") (StreamVersion 0) 10
      Vector.length managerEvents `shouldBe` 2
      Right snapshotVersion <-
        _runner $
          Store.runTransaction $
            Tx.statement "pm:counter-snap-order-1" snapshotVersionForStreamStmt
      snapshotVersion `shouldBe` Just (StreamVersion 2)

    it "hydrates the manager from its snapshot and replays only the tail" $ \(_storeHandle, StoreRunner _runner) -> do
      -- After the threshold snapshot exists, a third reaction should land on top of
      -- the snapshot at version 3 rather than replaying from version 0.
      let sourceA = recordedFromEventId (EventId sampleUuid) (CounterAdded 2)
          sourceB = recordedFromEventId (EventId sampleUuid2) (CounterAdded 3)
          sourceC = recordedFromEventId (EventId sampleUuid3) (CounterAdded 4)
      Right (Right _) <-
        _runner $
          runProcessManagerOnce defaultRunCommandOptions pmSnapshotProcessManager sourceA (CounterAdded 2)
      Right (Right _) <-
        _runner $
          runProcessManagerOnce defaultRunCommandOptions pmSnapshotProcessManager sourceB (CounterAdded 3)
      -- Confirm the snapshot is present before the tail-replay reaction.
      Right snapshotVersion <-
        _runner $
          Store.runTransaction $
            Tx.statement "pm:counter-snap-order-1" snapshotVersionForStreamStmt
      snapshotVersion `shouldBe` Just (StreamVersion 2)
      result <-
        _runner $
          runProcessManagerOnce defaultRunCommandOptions pmSnapshotProcessManager sourceC (CounterAdded 4)
      case result of
        Right (Right pmResult) ->
          case pmResult ^. #managerResult of
            PMStateAppended managerResult ->
              managerResult ^. #streamVersion `shouldBe` StreamVersion 3
            other -> expectationFailure ("expected appended manager state, got " <> show other)
        other -> expectationFailure ("expected snapshot-assisted PM reaction, got " <> show other)

  describe "Keiro.Router" $ around (withFreshResourceStore fixture) $ do
    -- Plan 361 M4: frozen literals. Each was confirmed independently as the
    -- version 5 UUID in the URL namespace over the fields keiro, router, name,
    -- key, source id, target and occurrence, each encoded <utf8 byte length>:<bytes>.
    it "pins deterministicRouterCommandId to frozen literals" $ \_ -> do
      deterministicRouterCommandId "router" "key" (EventId sampleUuid) (StreamName "target") 0
        `shouldBe` EventId (uuidLiteral "77e38827-1875-59d7-91aa-b4db1cf844e7")
      deterministicRouterCommandId "経路" "キー:ü" (EventId sampleUuid) (StreamName "目標-流れ") 2
        `shouldBe` EventId (uuidLiteral "2b78886a-80bb-5b23-a230-f34ed7c972ee")

    it "RouterSelection validates positive runtime invariants" $ \(_storeHandle, StoreRunner _runner) -> do
      mkRecipientLimit 0 `shouldSatisfy` \case Left _ -> True; Right _ -> False
      mkSelectionVersion 0 `shouldSatisfy` \case Left _ -> True; Right _ -> False
      limit <- shouldBeRight (mkRecipientLimit 2)
      selectionVersion <- shouldBeRight (mkSelectionVersion 3)
      recipientLimitValue limit `shouldBe` 2
      selectionVersionValue selectionVersion `shouldBe` 3

    it "RouterSelection sorts, deduplicates, caps, and rejects conflicts before dispatch" $ \(_storeHandle, StoreRunner _runner) -> do
      limit <- shouldBeRight (mkRecipientLimit 2)
      one <- shouldBeRight (mkRecipientLimit 1)
      let targetA = PMCommand {target = stream "selection-a", command = Add 1}
          targetB = PMCommand {target = stream "selection-b", command = Add 1}
          targetBConflict = PMCommand {target = stream "selection-b", command = Add 2}
      normalizeRecipients limit [targetB, targetA, targetB]
        `shouldBe` Right [targetA, targetB]
      normalizeRecipients limit [targetB, targetBConflict, targetA]
        `shouldBe` Left (SelectionConflictingCommands (StreamName "selection-b"))
      normalizeRecipients one [targetB, targetA, targetB]
        `shouldBe` Left (SelectionRecipientOverflow one 2)
      normalizeRecipients limit [targetB, targetA]
        `shouldBe` Right [targetA, targetB]

    it "RouterSelection exposes stable public dead-letter code, detail, and rendering" $ \(_storeHandle, StoreRunner _runner) -> do
      contract <- testSelectionContract EmptyDeadLetter FailureDeadLetter 4
      recipientLimit <- shouldBeRight (mkRecipientLimit 4)
      let failures =
            [ (SelectionQueryFailed "secret backend detail", "keiro.router.selection.query_failed"),
              (SelectionEvaluationFailed "secret payload", "keiro.router.selection.evaluation_failed"),
              (SelectionConflictingCommands (StreamName "hospital-1"), "keiro.router.selection.target_conflict"),
              (SelectionRecipientOverflow recipientLimit 5, "keiro.router.selection.recipient_overflow")
            ]
          assertReason expectedCode reason = do
            deadLetterCodeText (deadLetterReasonCode reason) `shouldBe` expectedCode
            deadLetterReasonDetail reason `shouldSatisfy` maybe False (not . Text.null)
            renderDeadLetterReason reason `shouldSatisfy` Text.isPrefixOf (expectedCode <> ": ")
      assertReason "keiro.router.selection.empty" (emptySelectionDeadLetterReason contract)
      for_ failures $ \(failure, expectedCode) -> do
        let reason = selectionFailureDeadLetterReason contract failure
        assertReason expectedCode reason
        renderDeadLetterReason reason `shouldNotSatisfy` Text.isInfixOf "secret"

    it "RouterSelection performs no target callback on conflict or overflow and dispatches exactly at the cap" $ \(_storeHandle, StoreRunner _runner) -> do
      twoRecipientContract <- testSelectionContract EmptyAck FailureRetry 2
      oneRecipientContract <- testSelectionContract EmptyAck FailureRetry 1
      callbacks <- newIORef (0 :: Int)
      let options = defaultRunCommandOptions & #beforeAppend .~ modifyIORef' callbacks (+ 1)
          sourceEvent = recordedFromEventId (EventId sampleUuid) (CounterAdded 1)
          targetA = PMCommand {target = stream "bounded-a", command = Add 1}
          targetB = PMCommand {target = stream "bounded-b", command = Add 1}
          targetBConflict = PMCommand {target = stream "bounded-b", command = Add 2}
      Right conflict <-
        _runner $
          runDeclarativeRouterOnce
            options
            (selectionRouter twoRecipientContract (pure (Right [targetB, targetBConflict, targetA])))
            sourceEvent
            (RouteGroup "g1")
      conflict `shouldBe` DeclarativeSelectionFailed (SelectionConflictingCommands (StreamName "bounded-b"))
      readIORef callbacks `shouldReturn` 0
      Right overflow <-
        _runner $
          runDeclarativeRouterOnce
            options
            (selectionRouter oneRecipientContract (pure (Right [targetB, targetA, targetB])))
            sourceEvent
            (RouteGroup "g1")
      overflow `shouldBe` DeclarativeSelectionFailed (SelectionRecipientOverflow (oneRecipientContract ^. #limit) 2)
      readIORef callbacks `shouldReturn` 0
      Right atCap <-
        _runner $
          runDeclarativeRouterOnce
            options
            (selectionRouter twoRecipientContract (pure (Right [targetB, targetA, targetB])))
            sourceEvent
            (RouteGroup "g1")
      atCap `shouldSatisfy` \case
        DeclarativeSelectionDispatched (RouterResult results) -> length results == 2 && all isAppended results
        _ -> False
      readIORef callbacks `shouldReturn` 2

    it "RouterSelection retains successful targets after a later target dispatch fails" $ \(_storeHandle, StoreRunner _runner) -> do
      contract <- testSelectionContract EmptyAck FailureRetry 2
      let sourceEvent = recordedFromEventId (EventId sampleUuid) (CounterAdded 1)
          router =
            selectionRouter contract (pure (Right [PMCommand {target = stream "partial-a", command = Add 1}, PMCommand {target = stream "partial-b", command = Add 9}]))
              & #targetEventStream
              .~ rejectNineEventStream
      Right result <- _runner (runDeclarativeRouterOnce defaultRunCommandOptions router sourceEvent (RouteGroup "g1"))
      result `shouldSatisfy` \case
        DeclarativeSelectionDispatched (RouterResult [first, second]) -> isAppended first && isFailed second
        _ -> False
      Right partialA <- _runner (Store.readStreamForward (StreamName "partial-a") (StreamVersion 0) 10)
      Right partialB <- _runner (Store.readStreamForward (StreamName "partial-b") (StreamVersion 0) 10)
      Vector.length partialA `shouldBe` 1
      Vector.length partialB `shouldBe` 0

    it "RouterSelection preserves target-keyed stable union across result drift" $ \(_storeHandle, StoreRunner _runner) -> do
      contract <- testSelectionContract EmptyAck FailureRetry 2
      attempts <- newIORef (0 :: Int)
      let sourceEvent = recordedFromEventId (EventId sampleUuid) (CounterAdded 1)
          selectAttempt _ = do
            attempt <- liftIO (atomicModifyIORef' attempts (\value -> (value + 1, value)))
            pure $ Right $ case attempt of
              0 -> commandsFor ["union-b", "union-a"]
              _ -> commandsFor ["union-c", "union-a"]
          commandsFor targetNames = [PMCommand {target = stream targetName, command = Add 1} | targetName <- targetNames]
          router = (selectionRouter contract (pure (Right []))) {select = selectAttempt}
      Right first <- _runner (runDeclarativeRouterOnce defaultRunCommandOptions router sourceEvent (RouteGroup "g1"))
      Right second <- _runner (runDeclarativeRouterOnce defaultRunCommandOptions router sourceEvent (RouteGroup "g1"))
      first `shouldSatisfy` \case
        DeclarativeSelectionDispatched (RouterResult results) -> all isAppended results
        _ -> False
      second `shouldSatisfy` \case
        DeclarativeSelectionDispatched (RouterResult [unionA, unionC]) -> isDuplicate unionA && isAppended unionC
        _ -> False
      for_ ["union-a", "union-b", "union-c"] $ \targetName -> do
        Right events <- _runner (Store.readStreamForward (StreamName targetName) (StreamVersion 0) 10)
        Vector.length events `shouldBe` 1

    it "RouterSelection worker lowers the complete empty and failure policy matrices" $ \(_storeHandle, StoreRunner _runner) -> do
      let sourceEvent = recordedFromEventId (EventId sampleUuid) (CounterAdded 1)
          message = (sourceEvent, RouteGroup "g1")
          runCase emptySelectionPolicy failureSelectionPolicy selected = do
            contract <- testSelectionContract emptySelectionPolicy failureSelectionPolicy 2
            decisions <- newIORef []
            Right () <-
              _runner $
                runDeclarativeRouterWorker
                  defaultRunCommandOptions
                  (selectionRouter contract (pure selected))
                  (inMemoryAdapter decisions [message])
                  Just
            readIORef decisions
      runCase EmptyAck FailureRetry (Right []) `shouldReturn` [AckOk]
      runCase EmptyRetry FailureRetry (Right []) `shouldReturn` [AckRetry (RetryDelay 5)]
      emptyDeadLetter <- runCase EmptyDeadLetter FailureRetry (Right [])
      emptyDeadLetter `shouldSatisfy` \case
        [AckDeadLetter reason] -> deadLetterCodeText (deadLetterReasonCode reason) == "keiro.router.selection.empty"
        _ -> False
      emptyHalt <- runCase EmptyHalt FailureRetry (Right [])
      emptyHalt `shouldSatisfy` \case [AckHalt {}] -> True; _ -> False
      runCase EmptyAck FailureRetry (Left (SelectionQueryFailed "private")) `shouldReturn` [AckRetry (RetryDelay 5)]
      failureDeadLetter <- runCase EmptyAck FailureDeadLetter (Left (SelectionEvaluationFailed "private"))
      failureDeadLetter `shouldSatisfy` \case
        [AckDeadLetter reason] -> deadLetterCodeText (deadLetterReasonCode reason) == "keiro.router.selection.evaluation_failed"
        _ -> False
      failureHalt <- runCase EmptyAck FailureHalt (Left (SelectionQueryFailed "private"))
      failureHalt `shouldSatisfy` \case [AckHalt {}] -> True; _ -> False

    it "encodes colon-bearing and non-ASCII id components without collisions" $ \(_storeHandle, StoreRunner _runner) -> do
      let sourceEventId = EventId sampleUuid
          colonLeft =
            deterministicRouterCommandId
              "router:a"
              "key"
              sourceEventId
              (StreamName "target")
              0
          colonRight =
            deterministicRouterCommandId
              "router"
              "a:key"
              sourceEventId
              (StreamName "target")
              0
          unicodeLeft =
            deterministicRouterCommandId
              "router"
              "key"
              sourceEventId
              (StreamName ("target-" <> Text.singleton '\x101'))
              0
          unicodeRight =
            deterministicRouterCommandId
              "router"
              "key"
              sourceEventId
              (StreamName ("target-" <> Text.singleton '\x201'))
              0
      colonLeft `shouldNotBe` colonRight
      unicodeLeft `shouldNotBe` unicodeRight

    it "resolves targets effectfully and fans out one command per target" $ \(_storeHandle, StoreRunner _runner) -> do
      Right () <-
        _runner $
          initializeRegisteredReadModel routerTargetsReadModel initializeRouterTargetsTable
      Right () <- _runner $
        Store.runTransaction $ do
          Tx.statement ("g1", "router-target-a") insertRouterTargetStmt
          Tx.statement ("g1", "router-target-b") insertRouterTargetStmt
          Tx.statement ("g1", "router-target-c") insertRouterTargetStmt
      let sourceEvent = recordedFromEventId (EventId sampleUuid) (CounterAdded 1)
      Right (RouterResult rs1) <-
        _runner $
          runRouterOnce defaultRunCommandOptions demoRouter sourceEvent (RouteGroup "g1")
      length rs1 `shouldBe` 3
      rs1 `shouldSatisfy` all isAppended
      -- Data-dependence is load-bearing: an unseeded group resolves to no
      -- targets, so the count tracks the read model, not a fixed list.
      Right (RouterResult rsEmpty) <-
        _runner $
          runRouterOnce defaultRunCommandOptions demoRouter sourceEvent (RouteGroup "no-such-group")
      length rsEmpty `shouldBe` 0
      -- Each resolved target stream received exactly one command.
      Right targetA <-
        _runner $
          Store.readStreamForward (StreamName "router-target-a") (StreamVersion 0) 10
      Right targetB <-
        _runner $
          Store.readStreamForward (StreamName "router-target-b") (StreamVersion 0) 10
      Right targetC <-
        _runner $
          Store.readStreamForward (StreamName "router-target-c") (StreamVersion 0) 10
      Vector.length targetA `shouldBe` 1
      Vector.length targetB `shouldBe` 1
      Vector.length targetC `shouldBe` 1

    it "reports every dispatch as a duplicate on replay, writing no new events" $ \(_storeHandle, StoreRunner _runner) -> do
      Right () <-
        _runner $
          initializeRegisteredReadModel routerTargetsReadModel initializeRouterTargetsTable
      Right () <- _runner $
        Store.runTransaction $ do
          Tx.statement ("g1", "router-target-a") insertRouterTargetStmt
          Tx.statement ("g1", "router-target-b") insertRouterTargetStmt
          Tx.statement ("g1", "router-target-c") insertRouterTargetStmt
      let sourceEvent = recordedFromEventId (EventId sampleUuid) (CounterAdded 1)
      Right (RouterResult rs1) <-
        _runner $
          runRouterOnce defaultRunCommandOptions demoRouter sourceEvent (RouteGroup "g1")
      rs1 `shouldSatisfy` all isAppended
      Right (RouterResult rs2) <-
        _runner $
          runRouterOnce defaultRunCommandOptions demoRouter sourceEvent (RouteGroup "g1")
      length rs2 `shouldBe` 3
      rs2 `shouldSatisfy` all isDuplicate
      -- Replay added nothing: each target stream still holds exactly one event.
      Right targetA <-
        _runner $
          Store.readStreamForward (StreamName "router-target-a") (StreamVersion 0) 10
      Right targetB <-
        _runner $
          Store.readStreamForward (StreamName "router-target-b") (StreamVersion 0) 10
      Right targetC <-
        _runner $
          Store.readStreamForward (StreamName "router-target-c") (StreamVersion 0) 10
      Vector.length targetA `shouldBe` 1
      Vector.length targetB `shouldBe` 1
      Vector.length targetC `shouldBe` 1

    it "dedups by target identity when a redelivered resolve reorders targets after a partial dispatch" $ \(_storeHandle, StoreRunner _runner) -> do
      attemptsRef <- newIORef (0 :: Int)
      let sourceEvent = recordedFromEventId (EventId sampleUuid) (CounterAdded 1)
          router = unstableRouter attemptsRef $ \case
            0 -> ["swap-a"]
            _ -> ["swap-b", "swap-a"]
      Right (RouterResult firstAttempt) <-
        _runner $
          runRouterOnce defaultRunCommandOptions router sourceEvent (RouteGroup "g1")
      firstAttempt `shouldSatisfy` all isAppended
      Right (RouterResult secondAttempt) <-
        _runner $
          runRouterOnce defaultRunCommandOptions router sourceEvent (RouteGroup "g1")
      secondAttempt `shouldSatisfy` \case
        [swapB, swapA] -> isAppended swapB && isDuplicate swapA
        _ -> False
      Right swapAEvents <-
        _runner $
          Store.readStreamForward (StreamName "swap-a") (StreamVersion 0) 10
      Right swapBEvents <-
        _runner $
          Store.readStreamForward (StreamName "swap-b") (StreamVersion 0) 10
      Vector.length swapAEvents `shouldBe` 1
      Vector.length swapBEvents `shouldBe` 1

    it "dispatches a target added by resolve drift instead of misreading it as a duplicate" $ \(_storeHandle, StoreRunner _runner) -> do
      attemptsRef <- newIORef (0 :: Int)
      let sourceEvent = recordedFromEventId (EventId sampleUuid) (CounterAdded 1)
          router = unstableRouter attemptsRef $ \case
            0 -> ["growth-a", "growth-b"]
            _ -> ["growth-a", "growth-c"]
      Right (RouterResult firstAttempt) <-
        _runner $
          runRouterOnce defaultRunCommandOptions router sourceEvent (RouteGroup "g1")
      firstAttempt `shouldSatisfy` all isAppended
      Right (RouterResult secondAttempt) <-
        _runner $
          runRouterOnce defaultRunCommandOptions router sourceEvent (RouteGroup "g1")
      secondAttempt `shouldSatisfy` \case
        [growthA, growthC] -> isDuplicate growthA && isAppended growthC
        _ -> False
      Right growthAEvents <-
        _runner $
          Store.readStreamForward (StreamName "growth-a") (StreamVersion 0) 10
      Right growthBEvents <-
        _runner $
          Store.readStreamForward (StreamName "growth-b") (StreamVersion 0) 10
      Right growthCEvents <-
        _runner $
          Store.readStreamForward (StreamName "growth-c") (StreamVersion 0) 10
      Vector.length growthAEvents `shouldBe` 1
      Vector.length growthBEvents `shouldBe` 1
      Vector.length growthCEvents `shouldBe` 1

    it "keeps full-completion order swaps idempotent" $ \(_storeHandle, StoreRunner _runner) -> do
      attemptsRef <- newIORef (0 :: Int)
      let sourceEvent = recordedFromEventId (EventId sampleUuid) (CounterAdded 1)
          router = unstableRouter attemptsRef $ \case
            0 -> ["order-a", "order-b"]
            _ -> ["order-b", "order-a"]
      Right (RouterResult firstAttempt) <-
        _runner $
          runRouterOnce defaultRunCommandOptions router sourceEvent (RouteGroup "g1")
      firstAttempt `shouldSatisfy` all isAppended
      Right (RouterResult secondAttempt) <-
        _runner $
          runRouterOnce defaultRunCommandOptions router sourceEvent (RouteGroup "g1")
      secondAttempt `shouldSatisfy` all isDuplicate
      Right orderAEvents <-
        _runner $
          Store.readStreamForward (StreamName "order-a") (StreamVersion 0) 10
      Right orderBEvents <-
        _runner $
          Store.readStreamForward (StreamName "order-b") (StreamVersion 0) 10
      Vector.length orderAEvents `shouldBe` 1
      Vector.length orderBEvents `shouldBe` 1

    it "keeps dispatches to targets dropped by a later resolve attempt" $ \(_storeHandle, StoreRunner _runner) -> do
      attemptsRef <- newIORef (0 :: Int)
      let sourceEvent = recordedFromEventId (EventId sampleUuid) (CounterAdded 1)
          router = unstableRouter attemptsRef $ \case
            0 -> ["drop-a", "drop-b"]
            _ -> ["drop-b"]
      Right (RouterResult firstAttempt) <-
        _runner $
          runRouterOnce defaultRunCommandOptions router sourceEvent (RouteGroup "g1")
      firstAttempt `shouldSatisfy` all isAppended
      Right (RouterResult secondAttempt) <-
        _runner $
          runRouterOnce defaultRunCommandOptions router sourceEvent (RouteGroup "g1")
      secondAttempt `shouldSatisfy` \case
        [dropB] -> isDuplicate dropB
        _ -> False
      -- Resolve is authoritative per attempt. Across redeliveries, the
      -- dispatched set is the union of each attempt's resolved targets.
      Right dropAEvents <-
        _runner $
          Store.readStreamForward (StreamName "drop-a") (StreamVersion 0) 10
      Right dropBEvents <-
        _runner $
          Store.readStreamForward (StreamName "drop-b") (StreamVersion 0) 10
      Vector.length dropAEvents `shouldBe` 1
      Vector.length dropBEvents `shouldBe` 1

    it "keeps repeated commands to one target distinct within a resolve batch" $ \(_storeHandle, StoreRunner _runner) -> do
      attemptsRef <- newIORef (0 :: Int)
      let sourceEvent = recordedFromEventId (EventId sampleUuid) (CounterAdded 1)
          router = unstableRouter attemptsRef (const ["twin", "twin"])
      Right (RouterResult firstAttempt) <-
        _runner $
          runRouterOnce defaultRunCommandOptions router sourceEvent (RouteGroup "g1")
      firstAttempt `shouldSatisfy` all isAppended
      Right twinEventsAfterFirstAttempt <-
        _runner $
          Store.readStreamForward (StreamName "twin") (StreamVersion 0) 10
      Vector.length twinEventsAfterFirstAttempt `shouldBe` 2
      Right (RouterResult secondAttempt) <-
        _runner $
          runRouterOnce defaultRunCommandOptions router sourceEvent (RouteGroup "g1")
      secondAttempt `shouldSatisfy` all isDuplicate
      Right twinEventsAfterSecondAttempt <-
        _runner $
          Store.readStreamForward (StreamName "twin") (StreamVersion 0) 10
      Vector.length twinEventsAfterSecondAttempt `shouldBe` 2

    it "drains an adapter, dispatching one command per resolved target for every message" $ \(_storeHandle, StoreRunner _runner) -> do
      Right () <-
        _runner $
          initializeRegisteredReadModel routerTargetsReadModel initializeRouterTargetsTable
      Right () <- _runner $
        Store.runTransaction $ do
          Tx.statement ("g1", "worker-a") insertRouterTargetStmt
          Tx.statement ("g1", "worker-b") insertRouterTargetStmt
          Tx.statement ("g2", "worker-c") insertRouterTargetStmt
      decisionsRef <- newIORef []
      let sourceEvent1 = recordedFromEventId (EventId sampleUuid) (CounterAdded 1)
          sourceEvent2 = recordedFromEventId (EventId sampleUuid2) (CounterAdded 1)
          messages =
            [ (sourceEvent1, RouteGroup "g1"),
              (sourceEvent2, RouteGroup "g2")
            ]
          adapter = inMemoryAdapter decisionsRef messages
      Right () <-
        _runner $
          runRouterWorker defaultRunCommandOptions demoRouter adapter Just
      decisions <- readIORef decisionsRef
      decisions `shouldBe` [AckOk, AckOk]
      Right wa <-
        _runner $
          Store.readStreamForward (StreamName "worker-a") (StreamVersion 0) 10
      Right wb <-
        _runner $
          Store.readStreamForward (StreamName "worker-b") (StreamVersion 0) 10
      Right wc <-
        _runner $
          Store.readStreamForward (StreamName "worker-c") (StreamVersion 0) 10
      Vector.length wa `shouldBe` 1
      Vector.length wb `shouldBe` 1
      Vector.length wc `shouldBe` 1

    it "finalizes AckHalt rather than AckOk when a dispatched command fails" $ \(_storeHandle, StoreRunner _runner) -> do
      decisionsRef <- newIORef []
      let sourceEvent = recordedFromEventId (EventId sampleUuid) (CounterAdded 1)
          messages = [(sourceEvent, RouteGroup "g1")]
          adapter = inMemoryAdapter decisionsRef messages
      Right () <-
        _runner $
          runRouterWorker defaultRunCommandOptions failingRouter adapter Just
      decisions <- readIORef decisionsRef
      decisions `shouldSatisfy` \case
        [AckHalt (HaltFatal _)] -> True
        _ -> False

    it "dead-letters a rejected router dispatch and acknowledges the source event" $ \(_storeHandle, StoreRunner _runner) -> do
      decisionsRef <- newIORef []
      let sourceEvent = recordedFromEventId (EventId sampleUuid) (CounterAdded 1)
          adapter = inMemoryAdapter decisionsRef [(sourceEvent, RouteGroup "g1")]
          workerOptions = defaultWorkerOptions & #rejectedCommandPolicy .~ RejectedDeadLetter
      Right () <-
        _runner $
          runRouterWorkerWith workerOptions defaultRunCommandOptions failingRouter adapter Just
      readIORef decisionsRef `shouldReturn` [AckOk]
      Right deadLetters <- _runner (listDispatchDeadLetters "failing-router")
      case deadLetters of
        [row] -> do
          row ^. #dispatcherKind `shouldBe` DispatcherRouter
          row ^. #correlationId `shouldBe` "g1"
          row ^. #targetStreamName `shouldBe` StreamName "failing-target"
          row ^. #errorClass `shouldBe` "command_rejected"
        other -> expectationFailure ("expected one router dead letter, got " <> show other)

    it "finalizes AckRetry for a transient thrown resolver error and continues" $ \(_storeHandle, StoreRunner _runner) -> do
      Right () <-
        _runner $
          initializeRegisteredReadModel routerTargetsReadModel initializeRouterTargetsTable
      Right () <-
        _runner $
          Store.runTransaction (Tx.statement ("g2", "worker-after-retry") insertRouterTargetStmt)
      decisionsRef <- newIORef []
      attemptsRef <- newIORef (0 :: Int)
      let sourceEvent1 = recordedFromEventId (EventId sampleUuid) (CounterAdded 1)
          sourceEvent2 = recordedFromEventId (EventId sampleUuid2) (CounterAdded 1)
          messages = [(sourceEvent1, RouteGroup "g1"), (sourceEvent2, RouteGroup "g2")]
          adapter = inMemoryAdapter decisionsRef messages
          flakyRouter ::
            (IOE :> es, Store :> es, Error Store.StoreError :> es) =>
            Router RouteGroup (HsPred '[] CounterCommand) '[] CounterState CounterCommand CounterEvent es
          flakyRouter =
            Router
              { name = "flaky-router",
                key = \(RouteGroup g) -> g,
                resolve = \(RouteGroup g) -> do
                  attempt <- liftIO (atomicModifyIORef' attemptsRef (\n -> (n + 1, n)))
                  if attempt == 0
                    then throwError (Store.ConnectionLost "injected")
                    else do
                      result <- runQuery Nothing routerTargetsReadModel g
                      pure $ case result of
                        Right targetIds ->
                          [ PMCommand {target = stream targetId, command = Add 1}
                          | targetId <- targetIds
                          ]
                        Left _ -> [],
                targetEventStream = counterEventStream,
                targetProjections = const []
              }
      Right () <-
        _runner $
          runRouterWorker defaultRunCommandOptions flakyRouter adapter Just
      decisions <- readIORef decisionsRef
      decisions `shouldSatisfy` \case
        [AckRetry {}, AckOk] -> True
        _ -> False

    it "finalizes AckHalt for a deterministic thrown resolver error" $ \(_storeHandle, StoreRunner _runner) -> do
      decisionsRef <- newIORef []
      let sourceEvent = recordedFromEventId (EventId sampleUuid) (CounterAdded 1)
          messages = [(sourceEvent, RouteGroup "g1")]
          adapter = inMemoryAdapter decisionsRef messages
          failingResolveRouter ::
            (Error Store.StoreError :> es) =>
            Router RouteGroup (HsPred '[] CounterCommand) '[] CounterState CounterCommand CounterEvent es
          failingResolveRouter =
            Router
              { name = "failing-resolve-router",
                key = \(RouteGroup g) -> g,
                resolve = \_ -> throwError (Store.UnexpectedServerError "XX000" "boom"),
                targetEventStream = counterEventStream,
                targetProjections = const []
              }
      Right () <-
        _runner $
          runRouterWorker defaultRunCommandOptions failingResolveRouter adapter Just
      decisions <- readIORef decisionsRef
      decisions `shouldSatisfy` \case
        [AckHalt (HaltFatal _)] -> True
        _ -> False

    it "folds a concurrent duplicate router dispatch to PMCommandDuplicate" $ \(_storeHandle, StoreRunner _runner) -> do
      Right () <-
        _runner $
          initializeRegisteredReadModel routerTargetsReadModel initializeRouterTargetsTable
      Right () <-
        _runner $
          Store.runTransaction (Tx.statement ("g1", "router-duplicate-target") insertRouterTargetStmt)
      insertCount <- newIORef (0 :: Int)
      let sourceEvent = recordedFromEventId (EventId sampleUuid) (CounterAdded 1)
          targetStreamName = StreamName "router-duplicate-target"
          commandId =
            deterministicRouterCommandId
              "demo-router"
              "g1"
              (sourceEvent ^. #eventId)
              targetStreamName
              0
          insertConcurrentTarget = do
            callNo <- atomicModifyIORef' insertCount (\n -> (n + 1, n))
            when (callNo == 0) $ appendCounterEventWithId _storeHandle targetStreamName commandId (CounterAdded 1)
          options =
            defaultRunCommandOptions
              & #beforeAppend
              .~ insertConcurrentTarget
              & #retryBackoffMicros
              .~ 0
      result <-
        _runner $
          runRouterOnce options demoRouter sourceEvent (RouteGroup "g1")
      case result of
        Right (RouterResult [PMCommandDuplicate duplicateId]) ->
          duplicateId `shouldBe` commandId
        other -> expectationFailure ("expected duplicate router dispatch fold, got " <> show other)
      Right targetEvents <-
        _runner $
          Store.readStreamForward targetStreamName (StreamVersion 0) 10
      Vector.length targetEvents `shouldBe` 1

  describe "Keiro.Timer foreground consumer"
    $ around
      ( \action ->
          withFreshDatabase fixture $ \connection ->
            Store.withStore (Store.defaultConnectionSettings connection) $ \firstStore ->
              Store.withStore (Store.defaultConnectionSettings connection) $ \secondStore ->
                action (firstStore, secondStore)
      )
    $ do
      it "preflights original work and invokes one callback for competing authorized resumes" $ \(firstStore, secondStore) -> do
        let original = counterTimerRequest & #payload .~ object ["memorySpace" Aeson..= ("space-a" :: Text)]
            tid = original ^. #timerId
            owner = original ^. #processManagerName
            reason = "deferred: interactive session required"
        callbacks <- newIORef (0 :: Int)
        let foreground store allowed available = do
              Right _ <- Store.runStoreIO store recoverExpiredTimerResumes
              Right inspected <- Store.runStoreIO store $ lookupTimerInspection tid
              case inspected of
                Just inspection
                  | inspection ^. #lastError == Just reason,
                    inspection ^. #timer . #payload == object ["memorySpace" Aeson..= ("space-a" :: Text)],
                    allowed,
                    available -> do
                      Right (Right claimed) <- Store.runStoreIO store $ claimDeadTimer (DeadTimerClaimRequest tid owner reason 3 60)
                      forM_ claimed $ \_ -> atomicModifyIORef' callbacks (\n -> (n + 1, ()))
                      pure claimed
                _ -> pure Nothing
        Right () <- Store.runStoreIO firstStore $ Store.runTransaction $ scheduleTimerTx original
        Right True <- Store.runStoreIO firstStore $ deadLetterTimer tid reason
        Right before <- Store.runStoreIO firstStore $ Store.runTransaction $ Tx.statement () timerReadSnapshotStmt
        -- Revocation after listing and repeated unavailable-session preflights.
        Right (Right _) <- Store.runStoreIO firstStore $ findDeadTimers (DeadTimerFilter (Just owner) (ReasonExact reason)) (DeadTimerPageRequest 10 Nothing)
        denied <- foreground firstStore False True
        isNothing denied `shouldBe` True
        forM_ [1 .. 3 :: Int] $ \_ -> do
          unavailable <- foreground firstStore True False
          isNothing unavailable `shouldBe` True
        Store.runStoreIO firstStore (Store.runTransaction (Tx.statement () timerReadSnapshotStmt)) `shouldReturn` Right before
        (a, b) <- timerRaceIO (foreground firstStore True True) (foreground secondStore True True)
        length (catMaybes [a, b]) `shouldBe` 1
        readIORef callbacks `shouldReturn` 1
        -- Crash, deterministic expiry, and recovery keep interactive work parked.
        Right () <- Store.runStoreIO firstStore $ Store.runTransaction expireTimerResumesTx
        Store.runStoreIO secondStore recoverExpiredTimerResumes `shouldReturn` Right 1
        Store.runStoreIO firstStore (runTimerWorker Nothing dueTimerTime (\_ -> error "interactive work dispatched in background")) `shouldReturn` Right Nothing
        unavailable <- foreground firstStore True False
        isNothing unavailable `shouldBe` True
        Just next <- foreground secondStore True True
        resumeClaimTimer next ^. #timerId `shouldBe` tid
        resumeClaimTimer next ^. #attempts `shouldBe` 2
        -- A transient post-claim failure consumes the attempt and retains reason.
        Store.runStoreIO secondStore (parkTimerResume next) `shouldReturn` Right True
        Right (Just parked) <- Store.runStoreIO firstStore $ lookupTimerInspection tid
        parked ^. #lastError `shouldBe` Just reason
        parked ^. #timer . #attempts `shouldBe` 2
        -- Malformed work and ordinary dead letters are application refusals.
        Right () <- Store.runStoreIO firstStore $ Store.runTransaction $ Tx.sql "UPDATE keiro.keiro_timers SET payload = '{}'::jsonb"
        malformed <- foreground firstStore True True
        isNothing malformed `shouldBe` True
        Right () <- Store.runStoreIO firstStore $ Store.runTransaction $ Tx.sql "UPDATE keiro.keiro_timers SET last_error = 'ordinary dead letter'"
        ordinary <- foreground firstStore True True
        isNothing ordinary `shouldBe` True
        readIORef callbacks `shouldReturn` 2

      it "orders renewal and completion against recovery on independent stores" $ \(firstStore, secondStore) -> do
        let tid = counterTimerRequest ^. #timerId
            request = DeadTimerClaimRequest tid (counterTimerRequest ^. #processManagerName) "deferred" 3 60
        Right () <- Store.runStoreIO firstStore $ Store.runTransaction $ scheduleTimerTx counterTimerRequest
        Right True <- Store.runStoreIO firstStore $ deadLetterTimer tid "deferred"
        Right (Right (Just claim)) <- Store.runStoreIO firstStore $ claimDeadTimer request
        (renewed, recovered) <-
          timerRaceIO
            (Store.runStoreIO firstStore $ renewTimerResume claim 60)
            (Store.runStoreIO secondStore recoverExpiredTimerResumes)
        renewed `shouldBe` Right (Right True)
        recovered `shouldBe` Right 0
        Right () <- Store.runStoreIO firstStore $ Store.runTransaction expireTimerResumesTx
        (expiredRenewal, expiredRecovery) <-
          timerRaceIO
            (Store.runStoreIO firstStore $ renewTimerResume claim 60)
            (Store.runStoreIO secondStore recoverExpiredTimerResumes)
        expiredRenewal `shouldBe` Right (Right False)
        expiredRecovery `shouldBe` Right 1
        Right (Right (Just replacement)) <- Store.runStoreIO firstStore $ claimDeadTimer request
        Right before <- Store.runStoreIO firstStore $ Store.runTransaction $ Tx.statement () timerReadSnapshotStmt
        forM_ [parkTimerResume claim, cancelTimerResume claim, completeTimerResume claim (EventId sampleUuid2)] $ \operation ->
          Store.runStoreIO firstStore operation `shouldReturn` Right False
        Store.runStoreIO firstStore (Store.runTransaction (Tx.statement () timerReadSnapshotStmt)) `shouldReturn` Right before
        Right () <- Store.runStoreIO firstStore $ Store.runTransaction expireTimerResumesTx
        (expiredCompletion, completionRecovery) <-
          timerRaceIO
            (Store.runStoreIO firstStore $ completeTimerResume replacement (EventId sampleUuid2))
            (Store.runStoreIO secondStore recoverExpiredTimerResumes)
        expiredCompletion `shouldBe` Right False
        completionRecovery `shouldBe` Right 1
        Right (Right (Just finalClaim)) <- Store.runStoreIO firstStore $ claimDeadTimer request
        (completed, noRecovery) <-
          timerRaceIO
            (Store.runStoreIO firstStore $ completeTimerResume finalClaim (EventId sampleUuid2))
            (Store.runStoreIO secondStore recoverExpiredTimerResumes)
        completed `shouldBe` Right True
        noRecovery `shouldBe` Right 0

  describe "Keiro.Timer" $ around (withFreshStore fixture) $ do
    it "pages pending timers in due order without mutating rows" $ \storeHandle -> do
      let requests =
            [ counterTimerRequest
                & #timerId
                .~ TimerId (UUID.fromWords 0 0 0 n)
                & #processManagerName
                .~ manager
                & #correlationId
                .~ correlation
            | (n, manager, correlation) <- [(1, "a", "x"), (2, "b", "x"), (3, "a", "y"), (4, "b", "y")]
            ]
          readPage timerFilter size after = Store.runStoreIO storeHandle (Timer.findPendingTimers timerFilter (Timer.PendingTimerPageRequest size after))
          ids page = map (^. #timer . #timerId) (page ^. #timers)
          snapshot = Store.runStoreIO storeHandle (Store.runTransaction (Tx.statement () timerReadSnapshotStmt))
      Right () <- Store.runStoreIO storeHandle $ Store.runTransaction $ traverse_ scheduleTimerTx requests
      Right before <- snapshot
      Right (Right first) <- readPage Timer.anyPendingTimer 2 Nothing
      ids first `shouldBe` map (^. #timerId) (take 2 requests)
      Right (Right second) <- readPage Timer.anyPendingTimer 2 (first ^. #next)
      ids second `shouldBe` map (^. #timerId) (drop 2 requests)
      second ^. #next `shouldBe` Nothing
      forM_ [(Timer.PendingTimerFilter (Just "a") Nothing, [0, 2]), (Timer.PendingTimerFilter Nothing (Just "y"), [2, 3]), (Timer.PendingTimerFilter (Just "b") (Just "x"), [1])] $ \(timerFilter, indices) -> do
        Right (Right page) <- readPage timerFilter 10 Nothing
        ids page `shouldBe` [requests !! index ^. #timerId | index <- indices]
      snapshot `shouldReturn` Right before
      Right (Left foreignFilter) <- readPage (Timer.PendingTimerFilter (Just "a") Nothing) 2 (first ^. #next)
      foreignFilter `shouldSatisfy` (\case Timer.InvalidPendingTimerCursor _ -> True; _ -> False)
      Right (Just claimed) <- Store.runStoreIO storeHandle (claimDueTimer dueTimerTime)
      Right True <- Store.runStoreIO storeHandle (markTimerFired (claimed ^. #timerId) (EventId sampleUuid2))
      Right True <- Store.runStoreIO storeHandle (deadLetterTimer (requests !! 1 ^. #timerId) "excluded")
      Right (Right remaining) <- readPage Timer.anyPendingTimer 10 Nothing
      ids remaining `shouldBe` map (^. #timerId) (drop 2 requests)

    it "rejects invalid pending timer requests before database work" $ \_ -> do
      forM_ [0, -1, 501] $ \size ->
        Timer.validatePendingTimerRequest Timer.anyPendingTimer (Timer.PendingTimerPageRequest size Nothing)
          `shouldBe` Left (Timer.InvalidPendingTimerPageSize size)
      forM_ [Cursor.InspectionCursor "not-a-cursor", Cursor.encodeCursor "wf-key" ("key" :: Text)] $ \cursor ->
        Timer.validatePendingTimerRequest Timer.anyPendingTimer (Timer.PendingTimerPageRequest 1 (Just cursor))
          `shouldSatisfy` (\case Left (Timer.InvalidPendingTimerCursor _) -> True; _ -> False)

    it "guards dead resume ownership and retains attempts when parked" $ \storeHandle -> do
      let tid = counterTimerRequest ^. #timerId
          request = DeadTimerClaimRequest tid (counterTimerRequest ^. #processManagerName) "deferred" 2 60
      Right () <- Store.runStoreIO storeHandle $ Store.runTransaction $ scheduleTimerTx counterTimerRequest
      Right True <- Store.runStoreIO storeHandle $ deadLetterTimer tid "deferred"
      Right (Right (Just claim)) <- Store.runStoreIO storeHandle $ claimDeadTimer request
      resumeClaimTimer claim ^. #attempts `shouldBe` 1
      Store.runStoreIO storeHandle (claimDueTimer dueTimerTime) `shouldReturn` Right Nothing
      Store.runStoreIO storeHandle (markTimerFired tid (EventId sampleUuid2)) `shouldReturn` Right False
      Store.runStoreIO storeHandle (cancelTimer tid) `shouldReturn` Right False
      Store.runStoreIO storeHandle (deadLetterTimer tid "wrong") `shouldReturn` Right False
      Store.runStoreIO storeHandle (requeueStuckTimer tid) `shouldReturn` Right False
      Store.runStoreIO storeHandle (requeueStuckTimers 0 (resumeClaimLeaseUntil claim)) `shouldReturn` Right 0
      Store.runStoreIO storeHandle (renewTimerResume claim 60) `shouldReturn` Right (Right True)
      Store.runStoreIO storeHandle (parkTimerResume claim) `shouldReturn` Right True
      Right (Right (Just replacement)) <- Store.runStoreIO storeHandle $ claimDeadTimer request
      resumeClaimTimer replacement ^. #attempts `shouldBe` 2
      Store.runStoreIO storeHandle (completeTimerResume claim (EventId sampleUuid2)) `shouldReturn` Right False
      Store.runStoreIO storeHandle (parkTimerResume claim) `shouldReturn` Right False
      Store.runStoreIO storeHandle (cancelTimerResume claim) `shouldReturn` Right False
      Store.runStoreIO storeHandle (renewTimerResume claim 60) `shouldReturn` Right (Right False)
      Store.runStoreIO storeHandle (parkTimerResume replacement) `shouldReturn` Right True
      Right (Right refused) <- Store.runStoreIO storeHandle $ claimDeadTimer request
      isNothing refused `shouldBe` True
      Right (Just observed) <- Store.runStoreIO storeHandle $ lookupTimerInspection tid
      observed ^. #lastError `shouldBe` Just "deferred"
      observed ^. #timer . #attempts `shouldBe` 2

    it "refuses every ineligible claim without changing any persisted column" $ \storeHandle -> do
      let tid = counterTimerRequest ^. #timerId
          request = DeadTimerClaimRequest tid (counterTimerRequest ^. #processManagerName) "deferred" 1 60
          snapshot = Store.runStoreIO storeHandle $ Store.runTransaction $ Tx.statement () timerReadSnapshotStmt
          refused req = do
            before <- snapshot
            Right (Right result) <- Store.runStoreIO storeHandle $ claimDeadTimer req
            isNothing result `shouldBe` True
            snapshot `shouldReturn` before
      refused request
      Right () <- Store.runStoreIO storeHandle $ Store.runTransaction $ scheduleTimerTx counterTimerRequest
      refused request
      Right (Just _) <- Store.runStoreIO storeHandle $ claimDueTimer dueTimerTime
      refused request
      Right True <- Store.runStoreIO storeHandle $ deadLetterTimer tid "deferred"
      refused (request & #processManagerName .~ "COUNTER")
      refused (request & #expectedReason .~ "Deferred")
      refused (request & #maxAttempts .~ 0)
      refused request -- ordinary claim already consumed the ceiling
      before <- snapshot
      Right (Left badMax) <- Store.runStoreIO storeHandle $ claimDeadTimer (request & #maxAttempts .~ (-1))
      badMax `shouldBe` InvalidTimerResumeMaxAttempts (-1)
      forM_ [0, -1, maxBound] $ \seconds -> do
        Right (Left badLease) <- Store.runStoreIO storeHandle $ claimDeadTimer (request & #leaseSeconds .~ seconds)
        badLease `shouldBe` InvalidTimerResumeLeaseSeconds seconds
      snapshot `shouldReturn` before
      Right () <- Store.runStoreIO storeHandle $ Store.runTransaction $ Tx.statement (case tid of TimerId uuid -> uuid) legacyDeadTimerReasonStmt
      refused (request & #maxAttempts .~ 2)

    it "claims literal empty and Unicode reasons and preserves original work" $ \storeHandle -> do
      forM_ (zip [1 ..] ["", "延期: café 日本語 🌱", "a%_\\'雪"]) $ \(n, reason) -> do
        let original = counterTimerRequest & #timerId .~ TimerId (UUID.fromWords 0 0 0 n)
            tid = original ^. #timerId
            request = DeadTimerClaimRequest tid (original ^. #processManagerName) reason 1 60
        Right () <- Store.runStoreIO storeHandle $ Store.runTransaction $ scheduleTimerTx original
        Right True <- Store.runStoreIO storeHandle $ deadLetterTimer tid reason
        Right (Just before) <- Store.runStoreIO storeHandle $ lookupTimer tid
        Right (Right (Just claim)) <- Store.runStoreIO storeHandle $ claimDeadTimer request
        resumeClaimTimer claim `shouldBe` (before & #status .~ Firing & #attempts .~ 1)
        Right (Right repeated) <- Store.runStoreIO storeHandle $ claimDeadTimer request
        isNothing repeated `shouldBe` True
        Store.runStoreIO storeHandle (completeTimerResume claim (EventId sampleUuid2)) `shouldReturn` Right True
        Right (Just inspection) <- Store.runStoreIO storeHandle $ lookupTimerInspection tid
        inspection ^. #lastError `shouldBe` Just reason
        inspection ^. #timer . #firedEventId `shouldBe` Just (EventId sampleUuid2)
        Right (Right terminal) <- Store.runStoreIO storeHandle $ claimDeadTimer (request & #maxAttempts .~ 2)
        isNothing terminal `shouldBe` True

    it "expires without revival and re-parks independently of ordinary recovery" $ \storeHandle -> do
      let tid = counterTimerRequest ^. #timerId
          request = DeadTimerClaimRequest tid (counterTimerRequest ^. #processManagerName) "deferred" 3 60
      Right () <- Store.runStoreIO storeHandle $ Store.runTransaction $ scheduleTimerTx counterTimerRequest
      Right True <- Store.runStoreIO storeHandle $ deadLetterTimer tid "deferred"
      Right (Right (Just old)) <- Store.runStoreIO storeHandle $ claimDeadTimer request
      Right () <- Store.runStoreIO storeHandle $ Store.runTransaction expireTimerResumesTx
      Right before <- Store.runStoreIO storeHandle $ Store.runTransaction $ Tx.statement () timerReadSnapshotStmt
      Store.runStoreIO storeHandle (renewTimerResume old 60) `shouldReturn` Right (Right False)
      Store.runStoreIO storeHandle (completeTimerResume old (EventId sampleUuid2)) `shouldReturn` Right False
      Store.runStoreIO storeHandle (parkTimerResume old) `shouldReturn` Right False
      Store.runStoreIO storeHandle (cancelTimerResume old) `shouldReturn` Right False
      Store.runStoreIO storeHandle (Store.runTransaction (Tx.statement () timerReadSnapshotStmt)) `shouldReturn` Right before
      let options = defaultTimerWorkerOptions & #requeueStuckAfter .~ Nothing
      Store.runStoreIO storeHandle (runTimerWorkerWith Nothing options dueTimerTime (\_ -> error "foreground work reached background")) `shouldReturn` Right Nothing
      Store.runStoreIO storeHandle recoverExpiredTimerResumes `shouldReturn` Right 0
      Right (Just parked) <- Store.runStoreIO storeHandle $ lookupTimerInspection tid
      parked ^. #timer . #status `shouldBe` Dead
      parked ^. #timer . #attempts `shouldBe` 1
      parked ^. #lastError `shouldBe` Just "deferred"
      Right (Right (Just replacement)) <- Store.runStoreIO storeHandle $ claimDeadTimer request
      Store.runStoreIO storeHandle (completeTimerResume old (EventId sampleUuid2)) `shouldReturn` Right False
      Store.runStoreIO storeHandle (renewTimerResume old 60) `shouldReturn` Right (Right False)
      Store.runStoreIO storeHandle (cancelTimerResume replacement) `shouldReturn` Right True
      Right (Right cancelled) <- Store.runStoreIO storeHandle $ claimDeadTimer request
      isNothing cancelled `shouldBe` True

    it "inspects absent timers and preserves legacy metadata through every lifecycle" $ \storeHandle -> do
      let tid = counterTimerRequest ^. #timerId
          inspect reason = do
            Right old <- Store.runStoreIO storeHandle $ lookupTimer tid
            Right observed <- Store.runStoreIO storeHandle $ lookupTimerInspection tid
            fmap (^. #timer) observed `shouldBe` old
            fmap (^. #lastError) observed `shouldBe` Just reason
      Store.runStoreIO storeHandle (lookupTimerInspection tid) `shouldReturn` Right Nothing
      Right () <- Store.runStoreIO storeHandle $ Store.runTransaction $ scheduleTimerTx counterTimerRequest
      inspect Nothing
      Right (Just _) <- Store.runStoreIO storeHandle $ claimDueTimer dueTimerTime
      inspect Nothing
      Right True <- Store.runStoreIO storeHandle $ markTimerFired tid (EventId sampleUuid2)
      inspect Nothing
      Right (Just observed) <- Store.runStoreIO storeHandle $ lookupTimerInspection tid
      observed ^. #timer . #firedEventId `shouldBe` Just (EventId sampleUuid2)
      observed ^. #timer . #attempts `shouldBe` 1

    it "preserves empty, populated, and Unicode dead reasons verbatim" $ \storeHandle -> do
      forM_ (zip [1 ..] ["", " retry exhausted ", "延期: café 日本語 🌱"]) $ \(n, reason) -> do
        let request = counterTimerRequest & #timerId .~ TimerId (UUID.fromWords 0 0 0 n)
        Right () <- Store.runStoreIO storeHandle $ Store.runTransaction $ scheduleTimerTx request
        Right True <- Store.runStoreIO storeHandle $ deadLetterTimer (request ^. #timerId) reason
        Right old <- Store.runStoreIO storeHandle $ lookupTimer (request ^. #timerId)
        Right (Just observed) <- Store.runStoreIO storeHandle $ lookupTimerInspection (request ^. #timerId)
        Just (observed ^. #timer) `shouldBe` old
        observed ^. #lastError `shouldBe` Just reason

    it "filters dead timers by exact owner and literal reason, preserving NULL" $ \storeHandle -> do
      let fixtures =
            [ (1, "A", Just "deferred: one"),
              (2, "A", Just "deferred: 二"),
              (3, "B", Just "deferred: three"),
              (4, "A", Just "ordinary"),
              (5, "A", Nothing),
              (6, "A", Just ""),
              (7, "A", Just "a%_\\'雪 tail"),
              (8, "A", Just "aXX雪 tail"),
              (9, "a", Just "Deferred: one")
            ]
          tid n = TimerId (UUID.fromWords 0 0 0 n)
          check owner reason expected = do
            Right (Right page) <-
              Store.runStoreIO storeHandle $
                findDeadTimers (DeadTimerFilter owner reason) (DeadTimerPageRequest 100 Nothing)
            fmap (^. #timer . #timerId) (page ^. #timers) `shouldBe` fmap tid expected
            page ^. #nextAfterTimerId `shouldBe` Nothing
      forM_ fixtures $ \(n, owner, reason) -> do
        let request = counterTimerRequest & #timerId .~ tid n & #processManagerName .~ owner
        Right () <- Store.runStoreIO storeHandle $ Store.runTransaction $ scheduleTimerTx request
        Right True <- Store.runStoreIO storeHandle $ deadLetterTimer (tid n) (fromMaybe "legacy" reason)
        when (isNothing reason) $ do
          Right () <-
            Store.runStoreIO storeHandle $
              Store.runTransaction $
                Tx.statement (UUID.fromWords 0 0 0 n) legacyDeadTimerReasonStmt
          Right (Just inspection) <- Store.runStoreIO storeHandle $ lookupTimerInspection (tid n)
          inspection ^. #lastError `shouldBe` Nothing
      -- Include every non-dead lifecycle in the same manager/reason search space.
      forM_ [10 .. 13] $ \n -> do
        Right () <-
          Store.runStoreIO storeHandle $
            Store.runTransaction $
              scheduleTimerTx (counterTimerRequest & #timerId .~ tid n & #processManagerName .~ "A")
        pure ()
      Right (Just _) <- Store.runStoreIO storeHandle $ claimDueTimer dueTimerTime
      Right True <- Store.runStoreIO storeHandle $ markTimerFired (tid 10) (EventId sampleUuid2)
      Right (Just _) <- Store.runStoreIO storeHandle $ claimDueTimer dueTimerTime
      Right True <- Store.runStoreIO storeHandle $ cancelTimer (tid 12)
      Right (Just cancelled) <- Store.runStoreIO storeHandle $ lookupTimerInspection (tid 12)
      cancelled ^. #timer . #status `shouldBe` Timer.Cancelled
      check Nothing AnyTimerReason [1 .. 9]
      check (Just "A") (ReasonPrefix "deferred:") [1, 2]
      check Nothing (ReasonPrefix "deferred:") [1, 2, 3]
      check (Just "a") AnyTimerReason [9]
      check Nothing ReasonAbsent [5]
      check Nothing (ReasonExact "") [6]
      check Nothing (ReasonPrefix "") [1, 2, 3, 4, 6, 7, 8, 9]
      check Nothing (ReasonExact "deferred: 二") [2]
      check Nothing (ReasonPrefix "a%_\\'雪") [7]
      check Nothing (ReasonExact "a%_\\'雪 tail") [7]
      check Nothing (ReasonExact "DEFERRED: one") []
      check (Just "A' OR TRUE --") AnyTimerReason []

    it "bounds pages, traverses UUID order, and leaves every stored column unchanged" $ \storeHandle -> do
      forM_ [1 .. 101] $ \n -> do
        let request = plainTimerRequest n
        Right () <- Store.runStoreIO storeHandle $ Store.runTransaction $ scheduleTimerTx request
        Right True <- Store.runStoreIO storeHandle $ deadLetterTimer (request ^. #timerId) "deferred"
        pure ()
      let snapshot = Store.runStoreIO storeHandle $ Store.runTransaction $ Tx.statement () timerReadSnapshotStmt
          readPage size cursor = Store.runStoreIO storeHandle $ findDeadTimers anyDeadTimer (DeadTimerPageRequest size cursor)
      storedBefore <- snapshot
      forM_ [-1, 0, 101, maxBound] $ \size ->
        readPage size Nothing `shouldReturn` Right (Left (InvalidDeadTimerPageSize size))
      Right (Right first) <- readPage 100 Nothing
      length (first ^. #timers) `shouldBe` 100
      first ^. #nextAfterTimerId `shouldBe` Just (plainTimerRequest 100 ^. #timerId)
      readPage 100 Nothing `shouldReturn` Right (Right first)
      Right (Right finalPage) <- readPage 100 (first ^. #nextAfterTimerId)
      fmap (^. #timer . #timerId) (finalPage ^. #timers) `shouldBe` [plainTimerRequest 101 ^. #timerId]
      finalPage ^. #nextAfterTimerId `shouldBe` Nothing
      readPage 1 (Just (plainTimerRequest 101 ^. #timerId)) `shouldReturn` Right (Right (DeadTimerPage [] Nothing))
      let walk cursor = do
            Right (Right page) <- readPage 1 cursor
            let ids = fmap (^. #timer . #timerId) (page ^. #timers)
            case page ^. #nextAfterTimerId of
              Nothing -> pure ids
              next -> (ids <>) <$> walk next
      walk Nothing `shouldReturn` fmap ((^. #timerId) . plainTimerRequest) [1 .. 101]
      Right (Just _) <- Store.runStoreIO storeHandle $ lookupTimerInspection (plainTimerRequest 1 ^. #timerId)
      snapshot `shouldReturn` storedBefore
      Store.runStoreIO storeHandle (runTimerWorker Nothing dueTimerTime (\_ -> pure (Just (EventId sampleUuid2))))
        `shouldReturn` Right Nothing
      snapshot `shouldReturn` storedBefore

    it "continues after a deleted cursor and observes new eligibility only above it" $ \storeHandle -> do
      let add n = do
            Right () <- Store.runStoreIO storeHandle $ Store.runTransaction $ scheduleTimerTx (plainTimerRequest n)
            Right True <- Store.runStoreIO storeHandle $ deadLetterTimer (plainTimerRequest n ^. #timerId) "deferred"
            pure ()
          readPage cursor = Store.runStoreIO storeHandle $ findDeadTimers anyDeadTimer (DeadTimerPageRequest 1 cursor)
      mapM_ add [20, 40, 60]
      Right (Right first) <- readPage Nothing
      first ^. #nextAfterTimerId `shouldBe` Just (plainTimerRequest 20 ^. #timerId)
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $
            Tx.sql
              "DELETE FROM keiro.keiro_timers WHERE correlation_id = 'drain-20'; UPDATE keiro.keiro_timers SET status = 'cancelled' WHERE correlation_id = 'drain-40'"
      mapM_ add [10, 30]
      Right (Right second) <- readPage (first ^. #nextAfterTimerId)
      fmap (^. #timer . #timerId) (second ^. #timers) `shouldBe` [plainTimerRequest 30 ^. #timerId]
      Right (Right third) <- readPage (second ^. #nextAfterTimerId)
      fmap (^. #timer . #timerId) (third ^. #timers) `shouldBe` [plainTimerRequest 60 ^. #timerId]
      third ^. #nextAfterTimerId `shouldBe` Nothing

    it "renders authorized original work beyond empty pages and rechecks revoked permissions" $ \storeHandle -> do
      let reason = "kioku:deferred:interactive-unavailable feature=summary details=保持"
          deadFilter = DeadTimerFilter (Just "drain-pm") (ReasonPrefix "kioku:deferred:interactive-unavailable feature=")
          entries =
            [ (1, object ["space" Aeson..= ("hidden" :: Text), "work" Aeson..= ("secret" :: Text)]),
              (2, object ["invalid" Aeson..= ("never render" :: Text)]),
              (3, object ["space" Aeson..= ("allowed" :: Text), "work" Aeson..= ("original work" :: Text)]),
              (4, object ["space" Aeson..= ("allowed" :: Text), "work" Aeson..= ("revoked work" :: Text)])
            ]
      forM_ entries $ \(n, payload) -> do
        Right () <- Store.runStoreIO storeHandle $ Store.runTransaction $ scheduleTimerTx (plainTimerRequest n & #payload .~ payload)
        Right True <- Store.runStoreIO storeHandle $ deadLetterTimer (plainTimerRequest n ^. #timerId) reason
        pure ()
      permissions <- newIORef (Set.singleton ("allowed" :: Text))
      let renderPage cursor = do
            Right (Right page) <- Store.runStoreIO storeHandle $ findDeadTimers deadFilter (DeadTimerPageRequest 1 cursor)
            fresh <- readIORef permissions
            rendered <- fmap catMaybes $ forM (page ^. #timers) $ \listed -> do
              Right inspected <- Store.runStoreIO storeHandle $ lookupTimerInspection (listed ^. #timer . #timerId)
              pure $ do
                inspection <- inspected
                (space, work) <-
                  either (const Nothing) Just $
                    parseEither (withObject "work" (\o -> (,) <$> o .: "space" <*> o .: "work")) (inspection ^. #timer . #payload)
                if Set.member space fresh then Just (work :: Text, inspection ^. #lastError) else Nothing
            pure (rendered, page ^. #nextAfterTimerId)
      (hidden, next1) <- renderPage Nothing
      hidden `shouldBe` []
      next1 `shouldSatisfy` isJust
      (malformed, next2) <- renderPage next1
      malformed `shouldBe` []
      next2 `shouldSatisfy` isJust
      (allowed, next3) <- renderPage next2
      allowed `shouldBe` [("original work", Just reason)]
      writeIORef permissions Set.empty
      renderPage next3 `shouldReturn` ([], Nothing)

    it "validates worker options before startup" $ \_storeHandle -> do
      shouldBeRight_ (mkTimerWorkerOptions defaultTimerWorkerOptions)
      mkTimerWorkerOptions (defaultTimerWorkerOptions & #maxAttempts ?~ (-1))
        `shouldBeLeft` InvalidTimerMaxAttempts (-1)
      mkTimerWorkerOptions (defaultTimerWorkerOptions & #requeueStuckAfter ?~ 0)
        `shouldBeLeft` InvalidTimerRequeueStuckAfter 0

    it "claims a due timer, fires a command, and marks it complete once" $ \storeHandle -> do
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $
            scheduleTimerTx counterTimerRequest
      let firedEventId = EventId sampleUuid2
      workerResult <- Store.runStoreIO storeHandle $
        runTimerWorker Nothing dueTimerTime $ \_ -> do
          fired <-
            runCommand
              (defaultRunCommandOptions & #eventIds .~ [firedEventId])
              counterEventStream
              (stream "timer-target")
              (Add 11)
          case fired of
            Right _ -> pure (Just firedEventId)
            Left err -> liftIO (expectationFailure ("expected timer command to fire, got " <> show err)) *> pure Nothing
      case workerResult of
        Right (Just timer) ->
          timer ^. #status `shouldBe` Firing
        other -> expectationFailure ("expected fired timer, got " <> show other)
      secondWorkerResult <-
        Store.runStoreIO storeHandle $
          runTimerWorker Nothing dueTimerTime (\_ -> pure (Just firedEventId))
      secondWorkerResult `shouldBe` Right Nothing
      Right targetEvents <-
        Store.runStoreIO storeHandle $
          Store.readStreamForward (StreamName "timer-target") (StreamVersion 0) 10
      fmap (^. #eventId) (Vector.toList targetEvents) `shouldBe` [firedEventId]

    it "links a timer scheduled inside a command and parents the fired command" $ \storeHandle -> do
      (processor, exported) <- inMemoryListExporter
      provider <- createTracerProvider [processor] emptyTracerProviderOptions
      let tracer = makeTracer provider "timer-chain" tracerOptions
          options = defaultRunCommandOptions & #tracer ?~ tracer
          schedule = do
            request <- captureTimerTraceContext (Just tracer) counterTimerRequest
            Store.runStoreIO storeHandle (Store.runTransaction (scheduleTimerTx request)) `shouldReturn` Right ()
      Right (Right _) <-
        Store.runStoreIO storeHandle $
          runCommand (options & #beforeAppend .~ schedule) counterEventStream (stream "schedule-source") (Add 1)
      Right (Just _) <- Store.runStoreIO storeHandle $
        runTimerWorkerWith Nothing (defaultTimerWorkerOptions & #tracer ?~ tracer) dueTimerTime $ \_ -> do
          result <- runCommand (options & #eventIds .~ [EventId sampleUuid2]) counterEventStream (stream "timer-child") (Add 2)
          liftIO (shouldBeRight_ result)
          pure (Just (EventId sampleUuid2))
      spans <- traverse captureSpan =<< readIORef exported
      let [source] = filter ((== "command schedule") . csName) spans
          [fire] = filter ((== "timer fire counter-pm") . csName) spans
          [child] = filter ((== "command timer") . csName) spans
      fmap (spanId . frozenLinkContext) (csLinks fire) `shouldBe` [spanId (csContext source)]
      case csParent fire of
        Nothing -> pure ()
        _ -> expectationFailure "timer fire must be a root"
      case csParent child of
        Just parent -> (spanId <$> getSpanContext parent) `shouldReturn` spanId (csContext fire)
        _ -> expectationFailure "fired command must be a child of the fire span"
      Right events <- Store.runStoreIO storeHandle $ Store.readStreamForward (StreamName "timer-child") (StreamVersion 0) 10
      forM_ events (assertCreationContext (csContext child) . (^. #metadata))
      void (shutdownTracerProvider provider Nothing)

    it "records timer backlog, fire lag, attempts, and stuck count" $ \storeHandle -> do
      (exporter, metricsRef) <- inMemoryMetricExporter
      (provider, _env) <-
        createMeterProvider
          emptyMaterializedResources
          defaultSdkMeterProviderOptions {metricExporter = Just exporter}
      meter <- getMeter provider Telemetry.keiroInstrumentationLibrary
      keiroMetrics <- Telemetry.newKeiroMetrics meter
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $
            scheduleTimerTx counterTimerRequest
      let firedEventId = EventId sampleUuid2
      workerResult <-
        Store.runStoreIO storeHandle $
          runTimerWorker (Just keiroMetrics) dueTimerTime (\_ -> pure (Just firedEventId))
      case workerResult of
        Right (Just _) -> pure ()
        other -> expectationFailure ("expected a fired timer, got " <> show other)
      _ <- forceFlushMeterProvider provider Nothing
      exported <- readIORef metricsRef
      let scalars = flattenScalarPoints exported
          hists = flattenHistogramPoints exported
      -- One scheduled+due row at the start of the pass: backlog gauge holds 1.
      lookup "keiro.timer.backlog" scalars `shouldBe` Just (IntNumber 1)
      -- Nothing was stranded in 'firing' before this pass: stuck gauge holds 0.
      lookup "keiro.timer.stuck" scalars `shouldBe` Just (IntNumber 0)
      -- The claimed timer was due exactly at 'now' and is on its first attempt:
      -- one fire.lag observation of 0 ms and one attempts observation of 1.
      [(c, s) | (n, c, s) <- hists, n == "keiro.timer.fire.lag"] `shouldBe` [(1, 0.0)]
      [(c, s) | (n, c, s) <- hists, n == "keiro.timer.attempts"] `shouldBe` [(1, 1.0)]

    it "finds a firing timer with findStuckTimers and requeues it for re-firing" $ \storeHandle -> do
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $
            scheduleTimerTx counterTimerRequest
      -- Strand it in Firing by claiming without firing.
      claimed <- Store.runStoreIO storeHandle $ claimDueTimer dueTimerTime
      case claimed of
        Right (Just timer) -> timer ^. #status `shouldBe` Firing
        other -> expectationFailure ("expected a claimed timer, got " <> show other)
      Right lookedUp <-
        Store.runStoreIO storeHandle $
          lookupTimer (counterTimerRequest ^. #timerId)
      fmap (^. #status) lookedUp `shouldBe` Just Firing
      -- It surfaces as stuck under the permissive filter.
      Right stuck <-
        Store.runStoreIO storeHandle $
          findStuckTimers dueTimerTime anyStuckTimer
      fmap (^. #timerId) stuck `shouldBe` [counterTimerRequest ^. #timerId]
      -- A bound it does not meet (only one attempt) excludes it.
      Right unmatched <-
        Store.runStoreIO storeHandle $
          findStuckTimers dueTimerTime (StuckTimerFilter Nothing (Just 5))
      unmatched `shouldBe` []
      -- Requeue is idempotent: True the first time, False once it is scheduled.
      requeued <-
        Store.runStoreIO storeHandle $
          requeueStuckTimer (counterTimerRequest ^. #timerId)
      requeued `shouldBe` Right True
      requeuedAgain <-
        Store.runStoreIO storeHandle $
          requeueStuckTimer (counterTimerRequest ^. #timerId)
      requeuedAgain `shouldBe` Right False
      -- The ordinary loop re-claims and fires it exactly once.
      let firedEventId = EventId sampleUuid2
      workerResult <- Store.runStoreIO storeHandle $
        runTimerWorker Nothing dueTimerTime $ \_ -> do
          fired <-
            runCommand
              (defaultRunCommandOptions & #eventIds .~ [firedEventId])
              counterEventStream
              (stream "timer-target")
              (Add 7)
          case fired of
            Right _ -> pure (Just firedEventId)
            Left err -> liftIO (expectationFailure ("expected timer command to fire, got " <> show err)) *> pure Nothing
      case workerResult of
        Right (Just timer) ->
          timer ^. #status `shouldBe` Firing
        other -> expectationFailure ("expected re-fired timer, got " <> show other)
      secondWorkerResult <-
        Store.runStoreIO storeHandle $
          runTimerWorker Nothing dueTimerTime (\_ -> pure (Just firedEventId))
      secondWorkerResult `shouldBe` Right Nothing
      Right targetEvents <-
        Store.runStoreIO storeHandle $
          Store.readStreamForward (StreamName "timer-target") (StreamVersion 0) 10
      fmap (^. #eventId) (Vector.toList targetEvents) `shouldBe` [firedEventId]

    it "re-fires a timer stranded by a crashed worker" $ \storeHandle -> do
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $
            scheduleTimerTx counterTimerRequest
      Right (Just claimed) <- Store.runStoreIO storeHandle $ claimDueTimer dueTimerTime
      claimed ^. #status `shouldBe` Firing
      realNow <- getCurrentTime
      firedRef <- newIORef []
      let futureNow = addUTCTime 400 realNow
          firedEventId = EventId sampleUuid2
      workerResult <-
        Store.runStoreIO storeHandle $
          runTimerWorker Nothing futureNow $ \timer -> do
            liftIO (modifyIORef' firedRef (<> [timer ^. #timerId]))
            pure (Just firedEventId)
      case workerResult of
        Right (Just timer) -> timer ^. #timerId `shouldBe` counterTimerRequest ^. #timerId
        other -> expectationFailure ("expected stale timer to be requeued and claimed, got " <> show other)
      firedTimers <- readIORef firedRef
      firedTimers `shouldBe` [counterTimerRequest ^. #timerId]
      Right statusRow <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $
            Tx.statement sampleUuid timerStatusAndErrorStmt
      statusRow `shouldBe` Just ("fired", Nothing)
      secondWorkerResult <-
        Store.runStoreIO storeHandle $
          runTimerWorker Nothing futureNow (\_ -> pure (Just firedEventId))
      secondWorkerResult `shouldBe` Right Nothing

    it "does not requeue a fresh firing row" $ \storeHandle -> do
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $
            scheduleTimerTx counterTimerRequest
      Right (Just _) <- Store.runStoreIO storeHandle $ claimDueTimer dueTimerTime
      realNow <- getCurrentTime
      firedRef <- newIORef False
      workerResult <-
        Store.runStoreIO storeHandle $
          runTimerWorker Nothing realNow $ \_ -> do
            liftIO (writeIORef firedRef True)
            pure (Just (EventId sampleUuid2))
      workerResult `shouldBe` Right Nothing
      didFire <- readIORef firedRef
      didFire `shouldBe` False
      Right statusRow <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $
            Tx.statement sampleUuid timerStatusAndErrorStmt
      statusRow `shouldBe` Just ("firing", Nothing)

    it "requeueStuckAfter = Nothing preserves a stranded firing row" $ \storeHandle -> do
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $
            scheduleTimerTx counterTimerRequest
      Right (Just _) <- Store.runStoreIO storeHandle $ claimDueTimer dueTimerTime
      realNow <- getCurrentTime
      firedRef <- newIORef False
      let opts = defaultTimerWorkerOptions & #requeueStuckAfter .~ Nothing
      workerResult <-
        Store.runStoreIO storeHandle $
          runTimerWorkerWith Nothing opts (addUTCTime 400 realNow) $ \_ -> do
            liftIO (writeIORef firedRef True)
            pure (Just (EventId sampleUuid2))
      workerResult `shouldBe` Right Nothing
      didFire <- readIORef firedRef
      didFire `shouldBe` False
      Right statusRow <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $
            Tx.statement sampleUuid timerStatusAndErrorStmt
      statusRow `shouldBe` Just ("firing", Nothing)

    it "does not claim a cancelled timer" $ \storeHandle -> do
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $
            scheduleTimerTx counterTimerRequest
      cancelled <-
        Store.runStoreIO storeHandle $
          cancelTimer (counterTimerRequest ^. #timerId)
      cancelled `shouldBe` Right True
      claimed <- Store.runStoreIO storeHandle $ claimDueTimer dueTimerTime
      claimed `shouldBe` Right Nothing
      cancelledAgain <-
        Store.runStoreIO storeHandle $
          cancelTimer (counterTimerRequest ^. #timerId)
      cancelledAgain `shouldBe` Right False

    it "dead-letters a timer that exceeds the attempt ceiling and never reclaims it" $ \storeHandle -> do
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $
            scheduleTimerTx counterTimerRequest
      firedRef <- newIORef False
      let firedEventId = EventId sampleUuid2
      -- maxAttempts = Just 0: the first claim sets attempts = 1 > 0, so the
      -- worker dead-letters instead of firing.
      result <- Store.runStoreIO storeHandle $
        runTimerWorkerWith Nothing (defaultTimerWorkerOptions & #maxAttempts .~ Just 0) dueTimerTime $ \_ -> do
          liftIO (writeIORef firedRef True)
          pure (Just firedEventId)
      case result of
        Right (Just timer) ->
          timer ^. #status `shouldBe` Firing
        other -> expectationFailure ("expected a claimed timer, got " <> show other)
      -- The fire action never ran.
      didFire <- readIORef firedRef
      didFire `shouldBe` False
      -- The row landed in 'dead' with the expected reason in last_error.
      Right statusRow <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $
            Tx.statement sampleUuid timerStatusAndErrorStmt
      statusRow `shouldBe` Just ("dead", Just "timer exceeded attempt ceiling of 0")
      -- A dead row is never re-claimed.
      secondWorkerResult <-
        Store.runStoreIO storeHandle $
          runTimerWorker Nothing dueTimerTime (\_ -> pure (Just firedEventId))
      secondWorkerResult `shouldBe` Right Nothing

    it "markTimerFired does not resurrect a dead timer" $ \storeHandle -> do
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $
            scheduleTimerTx counterTimerRequest
      Right (Just _) <- Store.runStoreIO storeHandle $ claimDueTimer dueTimerTime
      deadened <-
        Store.runStoreIO storeHandle $
          deadLetterTimer (counterTimerRequest ^. #timerId) "operator dead-letter"
      deadened `shouldBe` Right True
      marked <-
        Store.runStoreIO storeHandle $
          markTimerFired (counterTimerRequest ^. #timerId) (EventId sampleUuid2)
      marked `shouldBe` Right False
      Right statusRow <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $
            Tx.statement sampleUuid timerStatusAndErrorStmt
      statusRow `shouldBe` Just ("dead", Just "operator dead-letter")

    it "records a row stranded in Firing in the stuck gauge" $ \storeHandle -> do
      (exporter, metricsRef) <- inMemoryMetricExporter
      (provider, _env) <-
        createMeterProvider
          emptyMaterializedResources
          defaultSdkMeterProviderOptions {metricExporter = Just exporter}
      meter <- getMeter provider Telemetry.keiroInstrumentationLibrary
      keiroMetrics <- Telemetry.newKeiroMetrics meter
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $
            scheduleTimerTx counterTimerRequest
      -- Strand it in Firing by claiming without firing (a crashed worker).
      Right (Just _) <- Store.runStoreIO storeHandle $ claimDueTimer dueTimerTime
      -- A later pass finds nothing scheduled and due, but sees the stranded row.
      workerResult <-
        Store.runStoreIO storeHandle $
          runTimerWorker (Just keiroMetrics) dueTimerTime (\_ -> pure Nothing)
      workerResult `shouldBe` Right Nothing
      _ <- forceFlushMeterProvider provider Nothing
      exported <- readIORef metricsRef
      let scalars = flattenScalarPoints exported
      -- The one firing row is counted as stuck.
      lookup "keiro.timer.stuck" scalars `shouldBe` Just (IntNumber 1)
      -- It is not 'scheduled', so it does not show up as backlog.
      lookup "keiro.timer.backlog" scalars `shouldBe` Just (IntNumber 0)

  describe "Keiro.Outbox.Kafka" $ do
    it "converts an outbox row to a Kafka producer record" $ do
      let envelope = sampleIntegrationEnvelope
          row = sampleOutboxRow envelope
          record = OutboxKafka.outboxRowToKafkaRecord row
      record ^. #topic `shouldBe` envelope ^. #destination
      record ^. #key `shouldBe` Just "order-123"
      record ^. #payload `shouldBe` envelope ^. #payloadBytes
      -- Headers include identity fields and content type.
      let headers = record ^. #headers
          messageIdHeader = Prelude.lookup "keiro-message-id" headers
      messageIdHeader `shouldBe` Just "018f0f18-17aa-7000-8000-0000000000aa"

    it "drops the partition key when the envelope has no key" $ do
      let envelope = sampleIntegrationEnvelope & #key .~ Nothing
          record = OutboxKafka.integrationEventToKafkaRecord envelope
      record ^. #key `shouldBe` Nothing

  describe "Keiro.Outbox producer-identity" $ do
    let sourceId = EventId (UUID.fromWords 0 0 0 1)
        recorded = recordedFromEventId sourceId (CounterAdded 1)
        identity = ProducerOutbox.deriveProducerIdentity sampleProducer (ProducerOutbox.ProducerEventKey sourceId 0)
        enqueue producer event index draft storeHandle = Store.runStoreIO storeHandle (Store.runTransaction (ProducerOutbox.enqueueProducerEventTx producer event index draft))
        runDraft = enqueue sampleProducer recorded 0
        rows storeHandle = Store.runStoreIO storeHandle (ProducerOutbox.listOutbox "ordering")
    it "pins the version-1 SHA-256/UUIDv8 vector" $ do
      identity ^. #outboxId `shouldBe` OutboxId (UUID.fromWords 0x61dd62b4 0xbbfe81ce 0x96346ce6 0xafd48517)
      identity ^. #messageId `shouldBe` "msg_v1_61dd62b4bbfef1ce56346ce6afd485172774bc060102e5cf455e39bd0edfa84b"
      identity ^. #derivationVersion `shouldBe` 1
    it "pins canonical content digest independently of storage lifecycle" $ do
      ProducerOutbox.producerContentDigest (draftToEvent "ordering" "vector" sampleDraft)
        `shouldBe` "8b2eb3af1146c43d592f0ec19519609d4316ba4c83133eeb059a115a0517e323"
    it "separates source, name, event, index, tuple boundaries and UTF-8" $ do
      let key = ProducerOutbox.ProducerEventKey sourceId 0
          derive s n k = ProducerOutbox.deriveIdentity s n "msg" k
          values =
            [ derive "a" "bc" key,
              derive "ab" "c" key,
              derive "a" "b" key,
              derive "a" "b" (key & #emissionIndex .~ 1),
              derive "a" "b" (key & #sourceEventId .~ EventId sampleUuid),
              derive "a" "\x0101" key,
              derive "a" "\SOH" key
            ]
      Set.size (Set.fromList (fmap (^. #outboxId) values)) `shouldBe` length values
    it "rejects an empty namespace before subscription startup" $ do
      case mkIntegrationProducer (sampleProducer & #messageIdPrefix .~ "") of
        Left InvalidMessageIdPrefix {} -> pure ()
        _ -> expectationFailure "empty namespace was accepted"
    it "replays after closing and reopening the store with one unchanged row" $
      withFreshDatabase fixture $ \conn -> do
        before <- Store.withStore (Store.defaultConnectionSettings conn) $ \storeHandle -> do
          runDraft sampleDraft storeHandle `shouldReturn` Right (ProducerOutbox.ProducerInserted identity)
          Right [row] <- rows storeHandle
          pure row
        Store.withStore (Store.defaultConnectionSettings conn) $ \storeHandle -> do
          runDraft sampleDraft storeHandle `shouldReturn` Right (ProducerOutbox.ProducerDuplicateIdentical identity)
          rows storeHandle `shouldReturn` Right [before]
    for_ [9, 10, 11] $ \position ->
      it ("preserves immutable trace cutover across restart, rollback and GC at " <> show position) $
        withFreshDatabase fixture $ \conn -> do
          let context = TraceContext "00-0af7651916cd43dd8448eb211c80319c-b7ad6b7169203331-01" Nothing
              event = recorded & #globalPosition .~ GlobalPosition position & #metadata ?~ object ["traceparent" Aeson..= (context ^. #traceparent)]
              policy = sampleProducer & #tracePolicy .~ ProducerOutbox.DeriveTraceAfter (GlobalPosition 10)
              firstPolicy = if position <= 10 then sampleProducer else policy
              -- Overridden provenance must not determine policy eligibility.
              draft = sampleDraft & #sourceGlobalPosition ?~ GlobalPosition 999
              expected = if position > 10 then Just context else Nothing
          Store.withStore (Store.defaultConnectionSettings conn) $ \storeHandle -> do
            enqueue firstPolicy event 0 draft storeHandle `shouldReturn` Right (ProducerOutbox.ProducerInserted identity)
          Store.withStore (Store.defaultConnectionSettings conn) $ \storeHandle -> do
            -- Restart and supported rollback both retain the same policy.
            replicateM_ 2 $ enqueue policy event 0 draft storeHandle `shouldReturn` Right (ProducerOutbox.ProducerDuplicateIdentical identity)
            Right [row] <- rows storeHandle
            (row ^. #event) ^. #traceContext `shouldBe` expected
            Prelude.lookup headerTraceParent (integrationHeaders (row ^. #event)) `shouldBe` fmap (^. #traceparent) expected
            let explicit = TraceContext "explicit" Nothing
            enqueue policy event 0 (draft & #traceContext ?~ explicit) storeHandle
              `shouldReturn` Right (ProducerOutbox.ProducerIdentityConflict identity (ProducerOutbox.TraceField NonEmpty.:| []))
            Right _ <- Store.runStoreIO storeHandle $ publishClaimedOutbox (perRow (const (pure PublishSucceeded))) defaultPublishOptions Nothing
            now <- getCurrentTime
            Store.runStoreIO storeHandle (garbageCollectSent 0 (addUTCTime 1 now)) `shouldReturn` Right 1
            enqueue policy event 0 draft storeHandle `shouldReturn` Right (ProducerOutbox.ProducerInserted identity)
            Right [after] <- rows storeHandle
            after ^. #event `shouldBe` row ^. #event
    around (withFreshStore fixture) $ do
      it "keeps explicit context and absent source metadata under derived policy" $ \storeHandle -> do
        let policy = sampleProducer & #tracePolicy .~ ProducerOutbox.DeriveTraceAfter (GlobalPosition 0)
            explicit = TraceContext "explicit" Nothing
        enqueue policy recorded 0 sampleDraft storeHandle `shouldReturn` Right (ProducerOutbox.ProducerInserted identity)
        Right [plain] <- rows storeHandle
        (plain ^. #event) ^. #traceContext `shouldBe` Nothing
        let event = recorded & #metadata ?~ object ["traceparent" Aeson..= ("source" :: Text)]
            draft = sampleDraft & #traceContext ?~ explicit
        result <- enqueue policy event 1 draft storeHandle
        shouldBeRight_ result
        Right allRows <- rows storeHandle
        map ((^. #traceContext) . (^. #event)) allRows `shouldContain` [Just explicit]
    around (withFreshStore fixture) $ do
      it "returns inserted, identical retry, and defaults recorded provenance" $ \storeHandle -> do
        runDraft sampleDraft storeHandle `shouldReturn` Right (ProducerOutbox.ProducerInserted identity)
        Right [before] <- rows storeHandle
        (before ^. #event) ^. #sourceEventId `shouldBe` Just sourceId
        (before ^. #event) ^. #sourceGlobalPosition `shouldBe` Just (recorded ^. #globalPosition)
        runDraft sampleDraft storeHandle `shouldReturn` Right (ProducerOutbox.ProducerDuplicateIdentical identity)
        rows storeHandle `shouldReturn` Right [before]
      it "rolls back enqueue with a failed checkpoint and reuses both IDs on redelivery" $ \storeHandle -> do
        Right () <-
          Store.runStoreIO storeHandle $
            Store.runTransaction $
              Tx.sql "CREATE TABLE producer_checkpoint (position bigint NOT NULL); INSERT INTO producer_checkpoint VALUES (0)"
        let checkpoint =
              Store.runStoreIO storeHandle $
                Store.runTransaction $
                  Tx.statement () (preparable "SELECT position FROM producer_checkpoint" E.noParams (D.singleRow (D.column (D.nonNullable D.int8))))
        result <- Store.runStoreIO storeHandle $ Store.runTransaction $ do
          outcome <- ProducerOutbox.enqueueProducerEventTx sampleProducer recorded 0 sampleDraft
          Tx.sql "UPDATE producer_checkpoint SET position = 1"
          Tx.condemn
          pure outcome
        result `shouldBe` Right (ProducerOutbox.ProducerInserted identity)
        rows storeHandle `shouldReturn` Right []
        checkpoint `shouldReturn` Right 0
        retried <- Store.runStoreIO storeHandle $ Store.runTransaction $ do
          outcome <- ProducerOutbox.enqueueProducerEventTx sampleProducer recorded 0 sampleDraft
          Tx.sql "UPDATE producer_checkpoint SET position = 1"
          pure outcome
        retried `shouldBe` Right (ProducerOutbox.ProducerInserted identity)
        checkpoint `shouldReturn` Right 1
        runDraft sampleDraft storeHandle `shouldReturn` Right (ProducerOutbox.ProducerDuplicateIdentical identity)
        Right retained <- rows storeHandle
        length retained `shouldBe` 1
      it "concurrent identical attempts converge to one inserted and one duplicate" $ \storeHandle -> do
        a <- newEmptyMVar
        b <- newEmptyMVar
        _ <- forkIO (runDraft sampleDraft storeHandle >>= putMVar a)
        _ <- forkIO (runDraft sampleDraft storeHandle >>= putMVar b)
        outcomes <- sequence [takeMVar a, takeMVar b]
        length (filter (== Right (ProducerOutbox.ProducerInserted identity)) outcomes) `shouldBe` 1
        length (filter (== Right (ProducerOutbox.ProducerDuplicateIdentical identity)) outcomes) `shouldBe` 1
        Right retained <- rows storeHandle
        length retained `shouldBe` 1
      it "concurrent changed content selects one winner and reports one conflict" $ \storeHandle -> do
        a <- newEmptyMVar
        b <- newEmptyMVar
        _ <- forkIO (runDraft sampleDraft storeHandle >>= putMVar a)
        _ <- forkIO (runDraft (sampleDraft & #payloadBytes .~ "changed-secret") storeHandle >>= putMVar b)
        outcomes <- sequence [takeMVar a, takeMVar b]
        length (filter (== Right (ProducerOutbox.ProducerInserted identity)) outcomes) `shouldBe` 1
        length (filter (== Right (ProducerOutbox.ProducerIdentityConflict identity (ProducerOutbox.PayloadField NonEmpty.:| []))) outcomes) `shouldBe` 1
        Right retained <- rows storeHandle
        length retained `shouldBe` 1
      it "detects drift in every envelope field class without changing the original row" $ \storeHandle -> do
        runDraft sampleDraft storeHandle `shouldReturn` Right (ProducerOutbox.ProducerInserted identity)
        Right [before] <- rows storeHandle
        let cases =
              [ (ProducerOutbox.RoutingField, sampleDraft & #destination .~ "elsewhere"),
                (ProducerOutbox.RoutingField, sampleDraft & #key .~ Nothing),
                (ProducerOutbox.SchemaField, sampleDraft & #eventType .~ "Renamed"),
                (ProducerOutbox.SchemaField, sampleDraft & #schemaVersion .~ 2),
                (ProducerOutbox.SchemaField, sampleDraft & #schemaReference ?~ SchemaReference (Just "r") (Just "s") (Just 2) (Just 3) (Just "f")),
                (ProducerOutbox.SchemaField, sampleDraft & #contentType .~ OtherContentType "application/json; charset=utf-8"),
                (ProducerOutbox.PayloadField, sampleDraft & #payloadBytes .~ "private-payload"),
                (ProducerOutbox.OccurredAtField, sampleDraft & #occurredAt %~ addUTCTime 1),
                (ProducerOutbox.CausalField, sampleDraft & #causationId ?~ sourceId),
                (ProducerOutbox.CausalField, sampleDraft & #correlationId ?~ sourceId),
                (ProducerOutbox.TraceField, sampleDraft & #traceContext ?~ TraceContext "parent" (Just "state")),
                (ProducerOutbox.AttributesField, sampleDraft & #attributes ?~ object ["private" Aeson..= True]),
                (ProducerOutbox.ProvenanceField, sampleDraft & #sourceEventId ?~ EventId sampleUuid),
                (ProducerOutbox.ProvenanceField, sampleDraft & #sourceGlobalPosition ?~ GlobalPosition 99)
              ]
        forM_ cases $ \(field, draft) -> do
          result <- runDraft draft storeHandle
          result `shouldBe` Right (ProducerOutbox.ProducerIdentityConflict identity (field NonEmpty.:| []))
          show result `shouldSatisfy` (not . isInfixOf "private-payload")
          rows storeHandle `shouldReturn` Right [before]
      it "normalizes sub-microsecond time and JSON object order across storage" $ \storeHandle -> do
        let draft =
              sampleDraft
                & #occurredAt
                %~ addUTCTime 0.123456789
                & #attributes
                ?~ object ["b" Aeson..= (2 :: Int), "a" Aeson..= (1 :: Int)]
        runDraft draft storeHandle `shouldReturn` Right (ProducerOutbox.ProducerInserted identity)
        runDraft (draft & #attributes ?~ object ["a" Aeson..= (1 :: Int), "b" Aeson..= (2 :: Int)]) storeHandle
          `shouldReturn` Right (ProducerOutbox.ProducerDuplicateIdentical identity)
      it "distinguishes absent attributes from JSON null and preserves raw MIME text" $ \storeHandle -> do
        let draft = sampleDraft & #attributes .~ Nothing & #contentType .~ OtherContentType "Application/JSON; charset=utf-8"
        runDraft draft storeHandle `shouldReturn` Right (ProducerOutbox.ProducerInserted identity)
        runDraft draft storeHandle `shouldReturn` Right (ProducerOutbox.ProducerDuplicateIdentical identity)
        runDraft (draft & #attributes ?~ Aeson.Null) storeHandle `shouldReturn` Right (ProducerOutbox.ProducerIdentityConflict identity (ProducerOutbox.AttributesField NonEmpty.:| []))
      it "keeps wire identity after successful-row retention expires" $ \storeHandle -> do
        _ <- runDraft sampleDraft storeHandle
        Right summary <- Store.runStoreIO storeHandle $ publishClaimedOutbox (perRow (\_ -> pure PublishSucceeded)) defaultPublishOptions Nothing
        summary ^. #published `shouldBe` 1
        Right [sent] <- rows storeHandle
        runDraft sampleDraft storeHandle `shouldReturn` Right (ProducerOutbox.ProducerDuplicateIdentical identity)
        rows storeHandle `shouldReturn` Right [sent]
        now <- getCurrentTime
        Store.runStoreIO storeHandle (garbageCollectSent 0 (addUTCTime 1 now)) `shouldReturn` Right 1
        runDraft sampleDraft storeHandle `shouldReturn` Right (ProducerOutbox.ProducerInserted identity)
      it "different producer names and source events insert distinct identities" $ \storeHandle -> do
        let producer2 = sampleProducer & #name .~ ("second-producer" :: Text)
            recorded2 = recorded & #eventId .~ EventId sampleUuid
        _ <- runDraft sampleDraft storeHandle
        _ <- enqueue producer2 recorded 0 sampleDraft storeHandle
        _ <- enqueue sampleProducer recorded2 0 sampleDraft storeHandle
        Right retained <- rows storeHandle
        length retained `shouldBe` 3
        Set.size (Set.fromList (fmap (^. #outboxId) retained)) `shouldBe` 3
        runDraft sampleDraft storeHandle `shouldReturn` Right (ProducerOutbox.ProducerDuplicateIdentical identity)
        rows storeHandle `shouldReturn` Right retained
      it "preserves a rejected publication and its audit data on replay" $ \storeHandle -> do
        _ <- runDraft sampleDraft storeHandle
        rejection <- shouldBeRight (mkPublishRejection "refused" (Just "audit"))
        Right summary <-
          Store.runStoreIO storeHandle $
            publishClaimedOutbox (perRow (\_ -> pure (PublishRejected rejection))) defaultPublishOptions Nothing
        summary ^. #rejected `shouldBe` 1
        Right [before] <- rows storeHandle
        runDraft sampleDraft storeHandle `shouldReturn` Right (ProducerOutbox.ProducerDuplicateIdentical identity)
        rows storeHandle `shouldReturn` Right [before]
      it "reports both unique-identity collision routes and keeps explicit envelopes usable" $ \storeHandle -> do
        let event =
              draftToEvent "ordering" (identity ^. #messageId) sampleDraft
                & #sourceEventId
                ?~ sourceId
                & #sourceGlobalPosition
                ?~ GlobalPosition 1
        Store.runStoreIO storeHandle (Store.runTransaction (enqueueIntegrationEventTx (OutboxId outboxUuid1) event)) `shouldReturn` Right ()
        Store.runStoreIO storeHandle (Store.runTransaction (enqueueIntegrationEventTx (OutboxId outboxUuid1) event)) `shouldReturn` Right ()
        runDraft sampleDraft storeHandle `shouldReturn` Right (ProducerOutbox.ProducerIdentityConflict identity (ProducerOutbox.IdentityField NonEmpty.:| []))
        Right retained <- rows storeHandle
        length retained `shouldBe` 1
      it "treats namespace drift as an identity conflict on the outbox primary key" $ \storeHandle -> do
        _ <- runDraft sampleDraft storeHandle
        let changed = sampleProducer & #messageIdPrefix .~ ("event" :: Text)
            changedId = ProducerOutbox.deriveProducerIdentity changed (ProducerOutbox.ProducerEventKey sourceId 0)
        enqueue changed recorded 0 sampleDraft storeHandle `shouldReturn` Right (ProducerOutbox.ProducerIdentityConflict changedId (ProducerOutbox.IdentityField NonEmpty.:| []))
      it "records a distinct conflict metric after a checkpoint rollback" $ \storeHandle -> do
        (exporter, metricsRef) <- inMemoryMetricExporter
        (provider, _) <- createMeterProvider emptyMaterializedResources defaultSdkMeterProviderOptions {metricExporter = Just exporter}
        meter <- getMeter provider Telemetry.keiroInstrumentationLibrary
        metrics <- Telemetry.newKeiroMetrics meter
        Right first <- runDraft sampleDraft storeHandle
        ProducerOutbox.recordProducerEnqueueOutcome (Just metrics) first
        Right outcome <- Store.runStoreIO storeHandle $ Store.runTransaction $ do
          result <- ProducerOutbox.enqueueProducerEventTx sampleProducer recorded 0 (sampleDraft & #payloadBytes .~ "secret")
          Tx.condemn
          pure result
        ProducerOutbox.recordProducerEnqueueOutcome (Just metrics) outcome
        _ <- forceFlushMeterProvider provider Nothing
        exported <- readIORef metricsRef
        lookup "keiro.outbox.identity.conflict" (flattenScalarPoints exported) `shouldBe` Just (IntNumber 1)

  describe "Keiro.Outbox stale publisher" $ around (withFreshStore fixture) $ do
    let oid = OutboxId outboxUuid1
        run storeHandle = Store.runStoreIO storeHandle
        sql storeHandle statement = do
          Right () <- run storeHandle (Store.runTransaction (Tx.sql statement))
          pure ()
        claimOne storeHandle = do
          at <- getCurrentTime
          Right [claimed] <- run storeHandle (claimOutboxBatch PerKeyHeadOfLine 10 at)
          pure claimed
        -- P1 claims, outlives the publishing timeout, is reclaimed, and P2
        -- claims the same row again.
        reclaimFrom storeHandle = do
          Right () <- run storeHandle (Store.runTransaction (enqueueIntegrationEventTx oid sampleIntegrationEnvelope))
          first <- claimOne storeHandle
          sql storeHandle "UPDATE keiro.keiro_outbox SET updated_at = now() - interval '1 hour'"
          now <- getCurrentTime
          Right (1, 0) <- run storeHandle (requeueStuckOutbox 5 60 now)
          second <- claimOne storeHandle
          pure (first, second)
        stillInFlight storeHandle attempt = do
          Right (Just row) <- run storeHandle (lookupOutbox oid)
          (row ^. #status, row ^. #attemptCount) `shouldBe` (OutboxPublishing, attempt)
        staleFinalizationsChangeNothing storeHandle stale attempt maxAttempts = do
          now <- getCurrentTime
          rejection <- shouldBeRight (mkPublishRejection "authorization.denied" Nothing)
          run storeHandle (Store.runTransaction (markOutboxFailedTx (outboxClaim stale) "late failure" maxAttempts 0 now)) `shouldReturn` Right Nothing
          stillInFlight storeHandle attempt
          run storeHandle (markOutboxSent (outboxClaim stale) now) `shouldReturn` Right False
          stillInFlight storeHandle attempt
          run storeHandle (Store.runTransaction (markOutboxRejectedTx (outboxClaim stale) rejection now)) `shouldReturn` Right False
          stillInFlight storeHandle attempt
          run storeHandle (Store.runTransaction (markOutboxSkippedTx (outboxClaim stale) "late skip" now)) `shouldReturn` Right False
          stillInFlight storeHandle attempt
          run storeHandle (markOutboxSentBatch [outboxClaim stale] now) `shouldReturn` Right 0
          stillInFlight storeHandle attempt

    it "refuses every finalization from a reclaimed claim and accepts the current one" $ \storeHandle -> do
      (p1, p2) <- reclaimFrom storeHandle
      (p1 ^. #attemptCount, p2 ^. #attemptCount) `shouldBe` (1, 2)
      staleFinalizationsChangeNothing storeHandle p1 2 5
      now <- getCurrentTime
      run storeHandle (markOutboxSent (outboxClaim p2) now) `shouldReturn` Right True
      Right (Just row) <- run storeHandle (lookupOutbox oid)
      row ^. #status `shouldBe` OutboxSent

    it "refuses a stale dead-letter mark and dead-letters the current claim" $ \storeHandle -> do
      (p1, p2) <- reclaimFrom storeHandle
      staleFinalizationsChangeNothing storeHandle p1 2 1
      now <- getCurrentTime
      run storeHandle (Store.runTransaction (markOutboxFailedTx (outboxClaim p2) "exhausted" 1 0 now)) `shouldReturn` Right (Just OutboxDead)
      Right (Just row) <- run storeHandle (lookupOutbox oid)
      row ^. #status `shouldBe` OutboxDead

    it "keeps the fence when a later claim's skip undoes its own increment" $ \storeHandle -> do
      (p1, p2) <- reclaimFrom storeHandle
      skippedAt <- getCurrentTime
      run storeHandle (Store.runTransaction (markOutboxSkippedTx (outboxClaim p2) "skipped" skippedAt)) `shouldReturn` Right True
      p3 <- claimOne storeHandle
      p3 ^. #attemptCount `shouldBe` 2
      staleFinalizationsChangeNothing storeHandle p1 2 5
      now <- getCurrentTime
      run storeHandle (markOutboxSent (outboxClaim p3) now) `shouldReturn` Right True

  describe "Keiro.Outbox" $ around (withFreshStore fixture) $ do
    it "Page: listOutboxPage pages in enqueue order and equals the Haskell filter over listOutbox" $ \storeHandle -> do
      -- Thirty rows of one source cycle through every status and two
      -- destinations; a second source must never appear.
      Right () <-
        Store.runStoreIO storeHandle . Store.runTransaction . Tx.sql $
          """
          INSERT INTO keiro.keiro_outbox
            (outbox_id, message_id, source, destination, event_type, schema_version,
             content_type, payload_bytes, occurred_at, status, published_at,
             rejected_at, rejection_code)
          SELECT gen_random_uuid(), 'page-' || i, source,
                 CASE WHEN i % 2 = 0 THEN 'even' ELSE 'odd' END, 'test', 1,
                 'application/json', '\\x7b7d'::bytea, now(), state,
                 CASE WHEN state = 'sent' THEN now() END,
                 CASE WHEN state = 'rejected' THEN now() END,
                 CASE WHEN state = 'rejected' THEN 'test.rejected' END
          FROM generate_series(1, 32) AS i,
               LATERAL (SELECT (ARRAY['pending', 'publishing', 'sent', 'rejected', 'failed', 'dead'])[1 + i % 6] AS state,
                               CASE WHEN i > 30 THEN 'paging-other' ELSE 'paging' END AS source) AS shape
          ORDER BY i
          """
      Right everything <- Store.runStoreIO storeHandle (ProducerOutbox.listOutbox "paging")
      length everything `shouldBe` 30
      let sequences = map (unEnqueueSeq . (^. #enqueueSeq))
          expected cursor status destination limit =
            take limit
              . filter (\row -> maybe True (\expectedDestination -> row ^. #event . #destination == expectedDestination) destination)
              . filter (\row -> maybe True (\expectedStatus -> row ^. #status == expectedStatus) status)
              . filter (\row -> maybe True (\lastSeen -> row ^. #enqueueSeq > lastSeen) cursor)
              $ everything
          middle = Just ((everything !! 9) ^. #enqueueSeq)
      forM_ [Nothing, middle] $ \cursor ->
        forM_ (Nothing : map Just [OutboxPending, OutboxPublishing, OutboxSent, OutboxRejected, OutboxFailed, OutboxDead]) $ \status ->
          forM_ [Nothing, Just "even", Just "odd", Just "absent"] $ \destination ->
            forM_ [1, 3, 100] $ \limit -> do
              Right page <- Store.runStoreIO storeHandle (ProducerOutbox.listOutboxPage (ProducerOutbox.OutboxPage "paging" cursor status destination limit))
              sequences page `shouldBe` sequences (expected cursor status destination limit)
      Right none <- Store.runStoreIO storeHandle (ProducerOutbox.listOutboxPage (ProducerOutbox.OutboxPage "paging" Nothing Nothing Nothing 0))
      none `shouldBe` []
      -- Walking with the last row's sequence visits every row exactly once.
      let walk cursor seen = do
            Right page <- Store.runStoreIO storeHandle (ProducerOutbox.listOutboxPage (ProducerOutbox.OutboxPage "paging" cursor Nothing Nothing 7))
            case reverse page of
              [] -> pure (reverse seen)
              lastRow : _ -> walk (Just (lastRow ^. #enqueueSeq)) (reverse page <> seen)
      walked <- walk Nothing []
      sequences walked `shouldBe` sequences everything

    it "validates terminal publication rejection data at its public boundary" $ \_storeHandle -> do
      let validCode64 = "a" <> Text.replicate 63 "z"
          validDetail1024 = Text.replicate 1024 "x"
          validUtf8Detail = Text.replicate 512 "é"
      valid <- shouldBeRight (mkPublishRejection validCode64 (Just validDetail1024))
      publishRejectionCode valid `shouldBe` validCode64
      publishRejectionDetail valid `shouldBe` Just validDetail1024
      shouldBeRight_ (mkPublishRejection "authorization.denied_v2" Nothing)
      shouldBeRight_ (mkPublishRejection "invalid-destination" (Just validUtf8Detail))
      mkPublishRejection "" Nothing
        `shouldBeLeft` InvalidPublishRejectionCode ""
      mkPublishRejection "Uppercase" Nothing
        `shouldBeLeft` InvalidPublishRejectionCode "Uppercase"
      mkPublishRejection "1leading-digit" Nothing
        `shouldBeLeft` InvalidPublishRejectionCode "1leading-digit"
      mkPublishRejection "contains/slash" Nothing
        `shouldBeLeft` InvalidPublishRejectionCode "contains/slash"
      mkPublishRejection ("a" <> Text.replicate 64 "z") Nothing
        `shouldBeLeft` InvalidPublishRejectionCode ("a" <> Text.replicate 64 "z")
      mkPublishRejection "invalid-destination" (Just "")
        `shouldBeLeft` PublishRejectionDetailEmpty
      mkPublishRejection "invalid-destination" (Just (Text.replicate 513 "é"))
        `shouldBeLeft` PublishRejectionDetailTooLong 1026

    it "validates publisher options before startup" $ \_storeHandle -> do
      shouldBeRight_ (mkOutboxPublishOptions defaultPublishOptions)
      mkOutboxPublishOptions (defaultPublishOptions & #batchSize .~ 0)
        `shouldBeLeft` InvalidOutboxBatchSize 0
      mkOutboxPublishOptions (defaultPublishOptions & #maxAttempts .~ 0)
        `shouldBeLeft` InvalidOutboxMaxAttempts 0
      mkOutboxPublishOptions (defaultPublishOptions & #publishingTimeout .~ 0)
        `shouldBeLeft` InvalidOutboxPublishingTimeout 0
      mkOutboxPublishOptions (defaultPublishOptions & #backoff .~ ConstantBackoff (-1))
        `shouldBeLeft` InvalidConstantBackoff (-1)
      mkOutboxPublishOptions
        ( defaultPublishOptions
            & #backoff
            .~ ExponentialBackoff
              ExponentialBackoffOptions
                { initial = 0,
                  maxDelay = 1,
                  multiplier = 2
                }
        )
        `shouldBeLeft` InvalidExponentialBackoffInitial 0
      mkOutboxPublishOptions
        ( defaultPublishOptions
            & #backoff
            .~ ExponentialBackoff
              ExponentialBackoffOptions
                { initial = 1,
                  maxDelay = 10,
                  multiplier = 0.5
                }
        )
        `shouldBeLeft` InvalidExponentialBackoffMultiplier 0.5
      mkOutboxPublishOptions
        ( defaultPublishOptions
            & #backoff
            .~ ExponentialBackoff
              ExponentialBackoffOptions
                { initial = 5,
                  maxDelay = 4,
                  multiplier = 2
                }
        )
        `shouldBeLeft` InvalidExponentialBackoffMaxDelay 5 4

    it "enqueues and looks up an outbox row" $ \storeHandle -> do
      let envelope = sampleIntegrationEnvelope
          oid = OutboxId outboxUuid1
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction (enqueueIntegrationEventTx oid envelope)
      lookedUp <- Store.runStoreIO storeHandle (lookupOutbox oid)
      case lookedUp of
        Right (Just row) -> do
          row ^. #outboxId `shouldBe` oid
          row ^. #status `shouldBe` OutboxPending
          row ^. #attemptCount `shouldBe` 0
          row ^. #event . #messageId `shouldBe` envelope ^. #messageId
          row ^. #event . #destination `shouldBe` envelope ^. #destination
          row ^. #event . #payloadBytes `shouldBe` envelope ^. #payloadBytes
        other -> expectationFailure ("expected enqueued row, got " <> show other)

    it "claims a pending row, transitions it to publishing, and increments attempt count" $ \storeHandle -> do
      let oid = OutboxId outboxUuid1
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction (enqueueIntegrationEventTx oid sampleIntegrationEnvelope)
      now <- getCurrentTime
      Right rows <- Store.runStoreIO storeHandle (claimOutboxBatch PerKeyHeadOfLine 10 now)
      case rows of
        [row] -> do
          row ^. #outboxId `shouldBe` oid
          row ^. #status `shouldBe` OutboxPublishing
          row ^. #attemptCount `shouldBe` 1
        other -> expectationFailure ("expected one claimed row, got " <> show other)

    it "publishes a retained backlog in chronological order after migration 0034" $ \storeHandle -> do
      -- The suite clones a migrated database for each example. Recreate the
      -- pre-0034 outbox column layout there and apply the shipped migration.
      let transaction = Store.runStoreIO storeHandle . Store.runTransaction
      Just migration <- pure (lookup "0034.sql" (NonEmpty.toList Migrations.embeddedMigrationEntries))
      Right () <- transaction $ do
        Tx.sql "ALTER TABLE keiro.keiro_outbox DROP COLUMN enqueue_seq"
        Tx.sql
          """
          INSERT INTO keiro.keiro_outbox
            (outbox_id, message_id, source, message_key, destination, event_type,
             schema_version, content_type, payload_bytes, occurred_at, created_at)
          SELECT md5(id)::uuid, id, 'ordering', 'shared', 'dest', 'event',
                 1, 'text/plain', '', now(), ts::timestamptz
          FROM (VALUES ('last','2026-01-03'), ('first','2026-01-01'),
                       ('middle','2026-01-02')) AS fixture(id, ts)
          """
      Right () <- transaction (Tx.sql migration)
      seen <- newIORef []
      let publish row = do
            liftIO (modifyIORef' seen (<> [(row ^. #event) ^. #messageId]))
            pure PublishSucceeded
      Right pass <- Store.runStoreIO storeHandle (publishClaimedOutbox (perRow publish) defaultPublishOptions Nothing)
      pass ^. #published `shouldBe` 3
      readIORef seen `shouldReturn` ["first", "middle", "last"]

    forM_ [PerKeyHeadOfLine, PerSourceStream] $ \policy -> do
      let keyFor n = Just (if policy == PerKeyHeadOfLine then "shared" else Text.pack (show n))
          options = defaultPublishOptions & #orderingPolicy .~ policy & #batchSize .~ 3 & #backoff .~ ConstantBackoff 3600
          ordinals = [1 .. 8]
          descending n = outboxIdFromOrdinal (9 - n)
          message :: Word64 -> Text
          message n = "enqueue-" <> Text.pack (show n)
          insertInline n = enqueueIntegrationEventTx (descending n) (sampleIntegrationEnvelope & #messageId .~ message n & #key .~ keyFor n)
          insertProducer n =
            ProducerOutbox.enqueueProducerEventTx
              sampleProducer
              (recordedFromEventId (EventId (unOutboxId (descending n))) (CounterAdded 1))
              0
              (sampleDraft & #key .~ keyFor n)
          seedInline storeHandle = do
            Right () <- Store.runStoreIO storeHandle (Store.runTransaction (traverse_ insertInline ordinals))
            pure (map message ordinals)
          seedProducer storeHandle = do
            Right outcomes <- Store.runStoreIO storeHandle (Store.runTransaction (traverse insertProducer ordinals))
            forM outcomes $ \case
              ProducerOutbox.ProducerInserted identity -> pure (identity ^. #messageId)
              other -> fail ("expected insertion, got " <> show other)
      forM_ [("inline", seedInline), ("producer", seedProducer)] $ \(path, seedRows) ->
        it ("publishes in enqueue order across batches for " <> path <> " under " <> show policy) $ \storeHandle -> do
          expected <- seedRows storeHandle
          seen <- newIORef []
          let publish row = do
                liftIO (modifyIORef' seen (<> [row]))
                pure PublishSucceeded
          forM_ [3, 3, 2, 0] $ \count -> do
            Right pass <- Store.runStoreIO storeHandle (publishClaimedOutbox (perRow publish) options Nothing)
            pass ^. #published `shouldBe` count
          publishedRows <- readIORef seen
          map ((^. #messageId) . (^. #event)) publishedRows `shouldBe` expected
          let positions = map (^. #enqueueSeq) publishedRows
          and (zipWith (<) positions (drop 1 positions)) `shouldBe` True
          Right listed <- Store.runStoreIO storeHandle (ProducerOutbox.listOutbox "ordering")
          map ((^. #messageId) . (^. #event)) listed `shouldBe` expected

      it ("blocks successors during backoff and resumes in enqueue order under " <> show policy) $ \storeHandle -> do
        Right () <- Store.runStoreIO storeHandle (Store.runTransaction (traverse_ insertInline ordinals))
        seen <- newIORef []
        let runPass failThird =
              Store.runStoreIO storeHandle $
                publishClaimedOutbox (perRow (publish failThird)) options Nothing
            publish failThird row = do
              let mid = (row ^. #event) ^. #messageId
              liftIO (modifyIORef' seen (<> [mid]))
              pure (if failThird && mid == message 3 then PublishFailed "retry" else PublishSucceeded)
        Right first <- runPass True
        first ^. #published `shouldBe` 2
        first ^. #retried `shouldBe` 1
        Right blocked <- runPass False
        blocked ^. #claimed `shouldBe` 0
        readIORef seen `shouldReturn` map message [1, 2, 3]
        Right () <-
          Store.runStoreIO storeHandle $
            Store.runTransaction $
              Tx.sql "UPDATE keiro.keiro_outbox SET next_attempt_at = now() WHERE message_id = 'enqueue-3' AND status = 'failed'"
        forM_ [3, 3, 0] $ \count -> do
          Right pass <- runPass False
          pass ^. #published `shouldBe` count
        readIORef seen `shouldReturn` map message ([1, 2, 3] <> [3 .. 8])

    it "claims contiguous per-key runs in one pass" $ \storeHandle -> do
      let keyedRows =
            [ (outboxIdFromOrdinal 1, sampleIntegrationEnvelope & #messageId .~ "run-a1" & #key .~ Just "A"),
              (outboxIdFromOrdinal 2, sampleIntegrationEnvelope & #messageId .~ "run-a2" & #key .~ Just "A"),
              (outboxIdFromOrdinal 3, sampleIntegrationEnvelope & #messageId .~ "run-a3" & #key .~ Just "A"),
              (outboxIdFromOrdinal 4, sampleIntegrationEnvelope & #messageId .~ "run-a4" & #key .~ Just "A"),
              (outboxIdFromOrdinal 5, sampleIntegrationEnvelope & #messageId .~ "run-a5" & #key .~ Just "A"),
              (outboxIdFromOrdinal 6, sampleIntegrationEnvelope & #messageId .~ "run-b1" & #key .~ Just "B"),
              (outboxIdFromOrdinal 7, sampleIntegrationEnvelope & #messageId .~ "run-b2" & #key .~ Just "B"),
              (outboxIdFromOrdinal 8, sampleIntegrationEnvelope & #messageId .~ "run-b3" & #key .~ Just "B")
            ]
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $
            traverse_ (uncurry enqueueIntegrationEventTx) keyedRows
      now <- getCurrentTime
      Right rows <- Store.runStoreIO storeHandle (claimOutboxBatch PerKeyHeadOfLine 10 now)
      fmap (^. #outboxId) rows `shouldBe` fmap fst keyedRows
      fmap (^. #attemptCount) rows `shouldBe` replicate 8 1

    it "does not let a backoff head starve other keys" $ \storeHandle -> do
      let a1Id = outboxIdFromOrdinal 1
          a2Id = outboxIdFromOrdinal 2
          b1Id = outboxIdFromOrdinal 3
          b2Id = outboxIdFromOrdinal 4
          rows =
            [ (a1Id, sampleIntegrationEnvelope & #messageId .~ "backoff-a1" & #key .~ Just "A"),
              (a2Id, sampleIntegrationEnvelope & #messageId .~ "backoff-a2" & #key .~ Just "A"),
              (b1Id, sampleIntegrationEnvelope & #messageId .~ "backoff-b1" & #key .~ Just "B"),
              (b2Id, sampleIntegrationEnvelope & #messageId .~ "backoff-b2" & #key .~ Just "B")
            ]
          failA1 row
            | row ^. #outboxId == a1Id = pure (PublishFailed "wait")
            | otherwise = pure PublishSucceeded
          opts =
            defaultPublishOptions
              & #batchSize
              .~ 1
              & #backoff
              .~ ConstantBackoff 3600
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $
            traverse_ (uncurry enqueueIntegrationEventTx) rows
      Right failedPass <- Store.runStoreIO storeHandle (publishClaimedOutbox (perRow failA1) opts Nothing)
      failedPass ^. #retried `shouldBe` 1
      now <- getCurrentTime
      Right claimed <- Store.runStoreIO storeHandle (claimOutboxBatch PerKeyHeadOfLine 10 now)
      fmap (^. #outboxId) claimed `shouldBe` [b1Id, b2Id]
      Right (Just a2Row) <- Store.runStoreIO storeHandle (lookupOutbox a2Id)
      a2Row ^. #status `shouldBe` OutboxPending

    it "claims contiguous per-source runs in one pass" $ \storeHandle -> do
      let rows =
            [ (outboxIdFromOrdinal 1, sampleIntegrationEnvelope & #messageId .~ "source-a1" & #key .~ Just "A"),
              (outboxIdFromOrdinal 2, sampleIntegrationEnvelope & #messageId .~ "source-b1" & #key .~ Just "B"),
              (outboxIdFromOrdinal 3, sampleIntegrationEnvelope & #messageId .~ "source-a2" & #key .~ Just "A"),
              (outboxIdFromOrdinal 4, sampleIntegrationEnvelope & #messageId .~ "source-b2" & #key .~ Just "B")
            ]
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $
            traverse_ (uncurry enqueueIntegrationEventTx) rows
      now <- getCurrentTime
      Right claimed <- Store.runStoreIO storeHandle (claimOutboxBatch PerSourceStream 10 now)
      fmap (^. #outboxId) claimed `shouldBe` fmap fst rows

    it "claims null-keyed rows freely alongside keyed runs" $ \storeHandle -> do
      let rows =
            [ (outboxIdFromOrdinal 1, sampleIntegrationEnvelope & #messageId .~ "null-1" & #key .~ Nothing),
              (outboxIdFromOrdinal 2, sampleIntegrationEnvelope & #messageId .~ "keyed-1" & #key .~ Just "A"),
              (outboxIdFromOrdinal 3, sampleIntegrationEnvelope & #messageId .~ "null-2" & #key .~ Nothing),
              (outboxIdFromOrdinal 4, sampleIntegrationEnvelope & #messageId .~ "keyed-2" & #key .~ Just "A")
            ]
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $
            traverse_ (uncurry enqueueIntegrationEventTx) rows
      now <- getCurrentTime
      Right claimed <- Store.runStoreIO storeHandle (claimOutboxBatch PerKeyHeadOfLine 10 now)
      fmap (^. #outboxId) claimed `shouldBe` fmap fst rows

    it "does not claim a tail while the previous run is still publishing" $ \storeHandle -> do
      let rows =
            [ (outboxIdFromOrdinal 1, sampleIntegrationEnvelope & #messageId .~ "publishing-a1" & #key .~ Just "A"),
              (outboxIdFromOrdinal 2, sampleIntegrationEnvelope & #messageId .~ "publishing-a2" & #key .~ Just "A"),
              (outboxIdFromOrdinal 3, sampleIntegrationEnvelope & #messageId .~ "publishing-a3" & #key .~ Just "A")
            ]
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $
            traverse_ (uncurry enqueueIntegrationEventTx) rows
      now <- getCurrentTime
      Right firstClaim <- Store.runStoreIO storeHandle (claimOutboxBatch PerKeyHeadOfLine 10 now)
      fmap (^. #outboxId) firstClaim `shouldBe` fmap fst rows
      Right secondClaim <- Store.runStoreIO storeHandle (claimOutboxBatch PerKeyHeadOfLine 10 now)
      secondClaim `shouldBe` []

    it "marks a claimed row as sent with published_at set" $ \storeHandle -> do
      let oid = OutboxId outboxUuid1
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction (enqueueIntegrationEventTx oid sampleIntegrationEnvelope)
      now <- getCurrentTime
      Right [claimed] <- Store.runStoreIO storeHandle (claimOutboxBatch PerKeyHeadOfLine 10 now)
      Right True <- Store.runStoreIO storeHandle (markOutboxSent (outboxClaim claimed) now)
      Right (Just row) <- Store.runStoreIO storeHandle (lookupOutbox oid)
      row ^. #status `shouldBe` OutboxSent
      row ^. #publishedAt `shouldSatisfy` isJust
      row ^. #lastError `shouldBe` Nothing

    it "finalizes rejection exactly once with durable typed audit data" $ \storeHandle -> do
      let oid = OutboxId outboxUuid1
      rejection <- shouldBeRight (mkPublishRejection "authorization.denied" (Just "sink policy refused this message"))
      replacement <- shouldBeRight (mkPublishRejection "invalid.destination" Nothing)
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction (enqueueIntegrationEventTx oid sampleIntegrationEnvelope)
      firstClaimAt <- getCurrentTime
      Right [firstClaimed] <- Store.runStoreIO storeHandle (claimOutboxBatch PerKeyHeadOfLine 10 firstClaimAt)
      Right (Just OutboxFailed) <-
        Store.runStoreIO storeHandle $
          Store.runTransaction (markOutboxFailedTx (outboxClaim firstClaimed) "transient predecessor" 5 0 firstClaimAt)
      secondClaimAt <- getCurrentTime
      Right [claimed] <- Store.runStoreIO storeHandle (claimOutboxBatch PerKeyHeadOfLine 10 secondClaimAt)
      rejectedAt <- getCurrentTime
      Right True <-
        Store.runStoreIO storeHandle $
          Store.runTransaction (markOutboxRejectedTx (outboxClaim claimed) rejection rejectedAt)
      Right False <-
        Store.runStoreIO storeHandle $
          Store.runTransaction (markOutboxRejectedTx (outboxClaim claimed) replacement (addUTCTime 60 rejectedAt))
      Right (Just row) <- Store.runStoreIO storeHandle (lookupOutbox oid)
      row ^. #status `shouldBe` OutboxRejected
      row ^. #attemptCount `shouldBe` 2
      row ^. #nextAttemptAt `shouldBe` claimed ^. #nextAttemptAt
      row ^. #lastError `shouldBe` Nothing
      row ^. #publishedAt `shouldBe` Nothing
      row ^. #rejectedAt `shouldBe` Just rejectedAt
      row ^. #rejection `shouldBe` Just rejection

    it "reclaims a row stranded in publishing by a crashed worker through maintenance" $ \storeHandle -> do
      let oid = OutboxId outboxUuid1
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction (enqueueIntegrationEventTx oid sampleIntegrationEnvelope)
      now <- getCurrentTime
      let pastNow = addUTCTime (-3600) now
      Right [_] <- Store.runStoreIO storeHandle (claimOutboxBatch PerKeyHeadOfLine 10 now)
      Right () <- Store.runStoreIO storeHandle (backdateOutboxUpdatedAt oid pastNow)
      Right (Just stranded) <- Store.runStoreIO storeHandle (lookupOutbox oid)
      stranded ^. #status `shouldBe` OutboxPublishing
      publishedRef <- newIORef (0 :: Int)
      let publish _ = do
            liftIO (modifyIORef' publishedRef (+ 1))
            pure PublishSucceeded
      Right noPublish <- Store.runStoreIO storeHandle (publishClaimedOutbox (perRow publish) defaultPublishOptions Nothing)
      noPublish ^. #claimed `shouldBe` 0
      Right (Just stillStranded) <- Store.runStoreIO storeHandle (lookupOutbox oid)
      stillStranded ^. #status `shouldBe` OutboxPublishing
      Right maintenance <- Store.runStoreIO storeHandle (outboxMaintenancePass defaultMaintenanceOptions Nothing)
      maintenance ^. #requeued `shouldBe` 1
      maintenance ^. #deadLettered `shouldBe` 0
      Right summary <- Store.runStoreIO storeHandle (publishClaimedOutbox (perRow publish) defaultPublishOptions Nothing)
      summary ^. #published `shouldBe` 1
      published <- readIORef publishedRef
      published `shouldBe` 1
      Right (Just row) <- Store.runStoreIO storeHandle (lookupOutbox oid)
      row ^. #status `shouldBe` OutboxSent

    it "head-of-line traffic unwedges after reclaim" $ \storeHandle -> do
      let firstId = OutboxId outboxUuid1
          secondId = OutboxId outboxUuid2
          first = sampleIntegrationEnvelope & #messageId .~ "stuck-first" & #key .~ Just "same-key"
          second = sampleIntegrationEnvelope & #messageId .~ "stuck-second" & #key .~ Just "same-key"
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction (enqueueIntegrationEventTx firstId first)
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction (enqueueIntegrationEventTx secondId second)
      now <- getCurrentTime
      let pastNow = addUTCTime (-3600) now
      Right [claimedFirst] <- Store.runStoreIO storeHandle (claimOutboxBatch PerKeyHeadOfLine 1 now)
      claimedFirst ^. #outboxId `shouldBe` firstId
      Right () <- Store.runStoreIO storeHandle (backdateOutboxUpdatedAt firstId pastNow)
      publishedRef <- newIORef []
      let publish row = do
            liftIO (modifyIORef' publishedRef (<> [row ^. #outboxId]))
            pure PublishSucceeded
      Right maintenance <- Store.runStoreIO storeHandle (outboxMaintenancePass defaultMaintenanceOptions Nothing)
      maintenance ^. #requeued `shouldBe` 1
      Right firstPass <- Store.runStoreIO storeHandle (publishClaimedOutbox (perRow publish) defaultPublishOptions Nothing)
      firstPass ^. #published `shouldBe` 2
      Right secondPass <- Store.runStoreIO storeHandle (publishClaimedOutbox (perRow publish) defaultPublishOptions Nothing)
      secondPass ^. #published `shouldBe` 0
      published <- readIORef publishedRef
      published `shouldBe` [firstId, secondId]
      Right (Just secondRow) <- Store.runStoreIO storeHandle (lookupOutbox secondId)
      secondRow ^. #status `shouldBe` OutboxSent

    it "does not reclaim a recently claimed row" $ \storeHandle -> do
      let oid = OutboxId outboxUuid1
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction (enqueueIntegrationEventTx oid sampleIntegrationEnvelope)
      now <- getCurrentTime
      Right [_] <- Store.runStoreIO storeHandle (claimOutboxBatch PerKeyHeadOfLine 10 now)
      publishedRef <- newIORef (0 :: Int)
      let publish _ = do
            liftIO (modifyIORef' publishedRef (+ 1))
            pure PublishSucceeded
      Right summary <- Store.runStoreIO storeHandle (publishClaimedOutbox (perRow publish) defaultPublishOptions Nothing)
      summary ^. #claimed `shouldBe` 0
      published <- readIORef publishedRef
      published `shouldBe` 0
      Right (Just row) <- Store.runStoreIO storeHandle (lookupOutbox oid)
      row ^. #status `shouldBe` OutboxPublishing

    it "a throwing batch publish callback fails every row in that publish call" $ \storeHandle -> do
      let throwId = OutboxId outboxUuid1
          okId = OutboxId outboxUuid2
          throwEvent = sampleIntegrationEnvelope & #messageId .~ "throwing-publish" & #key .~ Just "throw-key"
          okEvent = sampleIntegrationEnvelope & #messageId .~ "ok-after-throw" & #key .~ Just "ok-key"
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction (enqueueIntegrationEventTx throwId throwEvent)
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction (enqueueIntegrationEventTx okId okEvent)
      let publish row
            | row ^. #outboxId == throwId = liftIO (throwIO (userError "kafka exploded"))
            | otherwise = pure PublishSucceeded
      Right summary <-
        Store.runStoreIO storeHandle $
          publishClaimedOutbox (perRow publish) (defaultPublishOptions & #backoff .~ ConstantBackoff 0) Nothing
      summary ^. #retried `shouldBe` 2
      summary ^. #published `shouldBe` 0
      Right (Just throwRow) <- Store.runStoreIO storeHandle (lookupOutbox throwId)
      throwRow ^. #status `shouldBe` OutboxFailed
      throwRow ^. #lastError `shouldSatisfy` maybe False (Text.isInfixOf "kafka exploded")
      Right (Just okRow) <- Store.runStoreIO storeHandle (lookupOutbox okId)
      okRow ^. #status `shouldBe` OutboxFailed
      okRow ^. #lastError `shouldSatisfy` maybe False (Text.isInfixOf "kafka exploded")

    it "a row that exhausts attempts while crash-looping is dead-lettered by maintenance" $ \storeHandle -> do
      let oid = OutboxId outboxUuid1
          opts = defaultMaintenanceOptions & #maxAttempts .~ 1
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction (enqueueIntegrationEventTx oid sampleIntegrationEnvelope)
      now <- getCurrentTime
      let pastNow = addUTCTime (-3600) now
      Right [_] <- Store.runStoreIO storeHandle (claimOutboxBatch PerKeyHeadOfLine 10 now)
      Right () <- Store.runStoreIO storeHandle (backdateOutboxUpdatedAt oid pastNow)
      Right summary <- Store.runStoreIO storeHandle (outboxMaintenancePass opts Nothing)
      summary ^. #requeued `shouldBe` 0
      summary ^. #deadLettered `shouldBe` 1
      Right (Just row) <- Store.runStoreIO storeHandle (lookupOutbox oid)
      row ^. #status `shouldBe` OutboxDead

    it "markOutboxSent does not resurrect a dead row" $ \storeHandle -> do
      let oid = OutboxId outboxUuid1
          opts = defaultPublishOptions & #maxAttempts .~ 1 & #backoff .~ ConstantBackoff 0
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction (enqueueIntegrationEventTx oid sampleIntegrationEnvelope)
      let publish _ = pure (PublishFailed "boom")
      Right _ <- Store.runStoreIO storeHandle (publishClaimedOutbox (perRow publish) opts Nothing)
      now <- getCurrentTime
      -- The dead row's own last claim, attempt 1, cannot resurrect it.
      Right marked <- Store.runStoreIO storeHandle (markOutboxSent (OutboxClaim oid 1) now)
      marked `shouldBe` False
      Right (Just row) <- Store.runStoreIO storeHandle (lookupOutbox oid)
      row ^. #status `shouldBe` OutboxDead

    it "publishClaimedOutbox marks success and records failures with last_error" $ \storeHandle -> do
      let okId = OutboxId outboxUuid1
          failId = OutboxId outboxUuid2
          okEvent = sampleIntegrationEnvelope
          failEvent =
            sampleIntegrationEnvelope
              & #messageId
              .~ "msg-fail-1"
              & #key
              .~ Just "order-789"
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction (enqueueIntegrationEventTx okId okEvent)
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction (enqueueIntegrationEventTx failId failEvent)
      let publish row
            | row ^. #outboxId == okId = pure PublishSucceeded
            | otherwise = pure (PublishFailed "broker unreachable")
      Right summary <-
        Store.runStoreIO storeHandle (publishClaimedOutbox (perRow publish) defaultPublishOptions Nothing)
      summary ^. #claimed `shouldBe` 2
      summary ^. #published `shouldBe` 1
      summary ^. #retried `shouldBe` 1
      summary ^. #dead `shouldBe` 0
      Right (Just okRow) <- Store.runStoreIO storeHandle (lookupOutbox okId)
      okRow ^. #status `shouldBe` OutboxSent
      Right (Just failRow) <- Store.runStoreIO storeHandle (lookupOutbox failId)
      failRow ^. #status `shouldBe` OutboxFailed
      failRow ^. #lastError `shouldBe` Just "broker unreachable"

    it "publishClaimedOutbox hands a same-key run to one batch publish call" $ \storeHandle -> do
      let rows =
            [ (outboxIdFromOrdinal (fromIntegral i), sampleIntegrationEnvelope & #messageId .~ ("batch-ok-" <> Text.pack (show i)) & #key .~ Just "batch-key")
            | i <- [1 .. 10 :: Int]
            ]
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $
            traverse_ (uncurry enqueueIntegrationEventTx) rows
      invocationRef <- newIORef (0 :: Int)
      let publish claimed = do
            liftIO (modifyIORef' invocationRef (+ 1))
            pure [(row ^. #outboxId, PublishSucceeded) | row <- claimed]
      Right summary <- Store.runStoreIO storeHandle (publishClaimedOutbox publish defaultPublishOptions Nothing)
      summary ^. #claimed `shouldBe` 10
      summary ^. #published `shouldBe` 10
      invocations <- readIORef invocationRef
      invocations `shouldBe` 1
      for_ (fmap fst rows) $ \oid -> do
        Right (Just row) <- Store.runStoreIO storeHandle (lookupOutbox oid)
        row ^. #status `shouldBe` OutboxSent

    it "finalizes a mid-run rejection and continues the same-key suffix" $ \storeHandle -> do
      let row1Id = outboxIdFromOrdinal 1
          row2Id = outboxIdFromOrdinal 2
          row3Id = outboxIdFromOrdinal 3
          rows =
            [ (row1Id, sampleIntegrationEnvelope & #messageId .~ "reject-run-1" & #key .~ Just "reject-run-key"),
              (row2Id, sampleIntegrationEnvelope & #messageId .~ "reject-run-2" & #key .~ Just "reject-run-key"),
              (row3Id, sampleIntegrationEnvelope & #messageId .~ "reject-run-3" & #key .~ Just "reject-run-key")
            ]
      rejection <- shouldBeRight (mkPublishRejection "unsupported.sink" (Just "the configured sink cannot accept this event type"))
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $
            traverse_ (uncurry enqueueIntegrationEventTx) rows
      let publish claimed =
            pure
              [ ( row ^. #outboxId,
                  if row ^. #outboxId == row2Id
                    then PublishRejected rejection
                    else PublishSucceeded
                )
              | row <- claimed
              ]
      Right summary <- Store.runStoreIO storeHandle (publishClaimedOutbox publish defaultPublishOptions Nothing)
      summary ^. #claimed `shouldBe` 3
      summary ^. #published `shouldBe` 2
      summary ^. #rejected `shouldBe` 1
      summary ^. #retried `shouldBe` 0
      Right (Just row1) <- Store.runStoreIO storeHandle (lookupOutbox row1Id)
      Right (Just row2) <- Store.runStoreIO storeHandle (lookupOutbox row2Id)
      Right (Just row3) <- Store.runStoreIO storeHandle (lookupOutbox row3Id)
      row1 ^. #status `shouldBe` OutboxSent
      row2 ^. #status `shouldBe` OutboxRejected
      row2 ^. #rejection `shouldBe` Just rejection
      row3 ^. #status `shouldBe` OutboxSent

    it "redelivers callbacks after a pre-commit finalization failure" $ \storeHandle -> do
      let sentId = outboxIdFromOrdinal 1
          rejectedId = outboxIdFromOrdinal 2
          rows =
            [ (sentId, sampleIntegrationEnvelope & #messageId .~ "precommit-sent" & #key .~ Just "precommit-key"),
              (rejectedId, sampleIntegrationEnvelope & #messageId .~ "precommit-rejected" & #key .~ Just "precommit-key")
            ]
      rejection <- shouldBeRight (mkPublishRejection "invalid.destination" Nothing)
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $
            traverse_ (uncurry enqueueIntegrationEventTx) rows
      callbackInvocations <- newIORef []
      let publish claimed = do
            liftIO (modifyIORef' callbackInvocations (fmap (^. #outboxId) claimed :))
            pure
              [ (row ^. #outboxId, if row ^. #outboxId == rejectedId then PublishRejected rejection else PublishSucceeded)
              | row <- claimed
              ]
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $
            Tx.sql
              "ALTER TABLE keiro.keiro_outbox ADD CONSTRAINT keiro_outbox_test_rejection_block CHECK (status <> 'rejected')"
      first <- Store.runStoreIO storeHandle (publishClaimedOutbox publish defaultPublishOptions Nothing)
      first `shouldSatisfy` \case
        Left _ -> True
        Right _ -> False
      Right (Just stillPublishingSent) <- Store.runStoreIO storeHandle (lookupOutbox sentId)
      Right (Just stillPublishingRejected) <- Store.runStoreIO storeHandle (lookupOutbox rejectedId)
      stillPublishingSent ^. #status `shouldBe` OutboxPublishing
      stillPublishingRejected ^. #status `shouldBe` OutboxPublishing
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $
            Tx.sql "ALTER TABLE keiro.keiro_outbox DROP CONSTRAINT keiro_outbox_test_rejection_block"
      now <- getCurrentTime
      let strandedAt = addUTCTime (-3600) now
          maintenanceOptions = defaultMaintenanceOptions & #publishingTimeout .~ 1
      Right () <- Store.runStoreIO storeHandle (backdateOutboxUpdatedAt sentId strandedAt)
      Right () <- Store.runStoreIO storeHandle (backdateOutboxUpdatedAt rejectedId strandedAt)
      Right maintenance <- Store.runStoreIO storeHandle (outboxMaintenancePass maintenanceOptions Nothing)
      maintenance ^. #requeued `shouldBe` 2
      Right summary <- Store.runStoreIO storeHandle (publishClaimedOutbox publish defaultPublishOptions Nothing)
      summary ^. #published `shouldBe` 1
      summary ^. #rejected `shouldBe` 1
      Right (Just sentRow) <- Store.runStoreIO storeHandle (lookupOutbox sentId)
      Right (Just rejectedRow) <- Store.runStoreIO storeHandle (lookupOutbox rejectedId)
      sentRow ^. #status `shouldBe` OutboxSent
      rejectedRow ^. #status `shouldBe` OutboxRejected
      invocations <- readIORef callbackInvocations
      invocations `shouldBe` replicate 2 [sentId, rejectedId]

    it "treats rejection as terminal for per-source ordering" $ \storeHandle -> do
      let row1Id = outboxIdFromOrdinal 1
          row2Id = outboxIdFromOrdinal 2
          row3Id = outboxIdFromOrdinal 3
          sourceEvent oid messageId =
            (oid, sampleIntegrationEnvelope & #messageId .~ messageId & #source .~ "reject-source" & #key .~ Nothing)
          rows =
            [ sourceEvent row1Id "reject-source-1",
              sourceEvent row2Id "reject-source-2",
              sourceEvent row3Id "reject-source-3"
            ]
      rejection <- shouldBeRight (mkPublishRejection "authorization.denied" Nothing)
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $
            traverse_ (uncurry enqueueIntegrationEventTx) rows
      let publish claimed =
            pure
              [ (row ^. #outboxId, if row ^. #outboxId == row2Id then PublishRejected rejection else PublishSucceeded)
              | row <- claimed
              ]
          opts = defaultPublishOptions & #orderingPolicy .~ PerSourceStream
      Right summary <- Store.runStoreIO storeHandle (publishClaimedOutbox publish opts Nothing)
      summary ^. #published `shouldBe` 2
      summary ^. #rejected `shouldBe` 1
      Right (Just successor) <- Store.runStoreIO storeHandle (lookupOutbox row3Id)
      successor ^. #status `shouldBe` OutboxSent

    it "counts only a rejection finalization that wins the publishing-state race" $ \storeHandle -> do
      let oid = OutboxId outboxUuid1
      rejection <- shouldBeRight (mkPublishRejection "authorization.denied" Nothing)
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction (enqueueIntegrationEventTx oid sampleIntegrationEnvelope)
      now <- getCurrentTime
      let strandedAt = addUTCTime (-3600) now
          maintenanceOptions = defaultMaintenanceOptions & #publishingTimeout .~ 1
          publish _ = do
            backdateOutboxUpdatedAt oid strandedAt
            _ <- outboxMaintenancePass maintenanceOptions Nothing
            pure (PublishRejected rejection)
      Right summary <-
        Store.runStoreIO storeHandle $
          publishClaimedOutbox (perRow publish) defaultPublishOptions Nothing
      summary ^. #claimed `shouldBe` 1
      summary ^. #published `shouldBe` 0
      summary ^. #rejected `shouldBe` 0
      summary ^. #retried `shouldBe` 0
      summary ^. #dead `shouldBe` 0
      Right (Just row) <- Store.runStoreIO storeHandle (lookupOutbox oid)
      row ^. #status `shouldBe` OutboxFailed
      row ^. #rejection `shouldBe` Nothing

    it "excludes rejected rows from claims, maintenance, backlog, and sent garbage collection" $ \storeHandle -> do
      let oid = OutboxId outboxUuid1
      rejection <- shouldBeRight (mkPublishRejection "invalid.destination" (Just "destination was removed"))
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction (enqueueIntegrationEventTx oid sampleIntegrationEnvelope)
      Right summary <-
        Store.runStoreIO storeHandle $
          publishClaimedOutbox (perRow (const (pure (PublishRejected rejection)))) defaultPublishOptions Nothing
      summary ^. #rejected `shouldBe` 1
      now <- getCurrentTime
      Right () <- Store.runStoreIO storeHandle (backdateOutboxUpdatedAt oid (addUTCTime (-3600) now))
      Right claimed <- Store.runStoreIO storeHandle (claimOutboxBatch BestEffort 10 now)
      claimed `shouldBe` []
      Right maintenance <- Store.runStoreIO storeHandle (outboxMaintenancePass defaultMaintenanceOptions Nothing)
      maintenance ^. #requeued `shouldBe` 0
      maintenance ^. #deadLettered `shouldBe` 0
      maintenance ^. #backlog `shouldBe` 0
      Right deleted <- Store.runStoreIO storeHandle (garbageCollectSent 0 now)
      deleted `shouldBe` 0
      Right (Just retained) <- Store.runStoreIO storeHandle (lookupOutbox oid)
      retained ^. #status `shouldBe` OutboxRejected

    it "publishClaimedOutbox skips the same-key suffix after a mid-run failure" $ \storeHandle -> do
      let row1Id = outboxIdFromOrdinal 1
          row2Id = outboxIdFromOrdinal 2
          row3Id = outboxIdFromOrdinal 3
          row4Id = outboxIdFromOrdinal 4
          row5Id = outboxIdFromOrdinal 5
          ids = [row1Id, row2Id, row3Id, row4Id, row5Id]
          rows =
            [ (oid, sampleIntegrationEnvelope & #messageId .~ ("batch-fail-" <> Text.pack (show i)) & #key .~ Just "batch-fail-key")
            | (i, oid) <- zip [1 .. 5 :: Int] ids
            ]
          publish claimed =
            pure
              [ ( row ^. #outboxId,
                  if row ^. #outboxId == row3Id
                    then PublishFailed "pivot failed"
                    else PublishSucceeded
                )
              | row <- claimed
              ]
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $
            traverse_ (uncurry enqueueIntegrationEventTx) rows
      Right summary <-
        Store.runStoreIO storeHandle $
          publishClaimedOutbox publish (defaultPublishOptions & #backoff .~ ConstantBackoff 0) Nothing
      summary ^. #published `shouldBe` 2
      summary ^. #retried `shouldBe` 3
      Right (Just row1) <- Store.runStoreIO storeHandle (lookupOutbox row1Id)
      Right (Just row2) <- Store.runStoreIO storeHandle (lookupOutbox row2Id)
      Right (Just row3) <- Store.runStoreIO storeHandle (lookupOutbox row3Id)
      Right (Just row4) <- Store.runStoreIO storeHandle (lookupOutbox row4Id)
      Right (Just row5) <- Store.runStoreIO storeHandle (lookupOutbox row5Id)
      row1 ^. #status `shouldBe` OutboxSent
      row2 ^. #status `shouldBe` OutboxSent
      row3 ^. #status `shouldBe` OutboxFailed
      row3 ^. #attemptCount `shouldBe` 1
      row3 ^. #lastError `shouldBe` Just "pivot failed"
      row4 ^. #status `shouldBe` OutboxFailed
      row4 ^. #attemptCount `shouldBe` 0
      row4 ^. #lastError `shouldBe` Just "skipped: earlier record for the same key failed"
      row5 ^. #status `shouldBe` OutboxFailed
      row5 ^. #attemptCount `shouldBe` 0

    it "PerSourceStream keeps one source's failure from skipping another source's rows" $ \storeHandle -> do
      let rowA1 = outboxIdFromOrdinal 1
          rowB1 = outboxIdFromOrdinal 2
          rowA2 = outboxIdFromOrdinal 3
          rowB2 = outboxIdFromOrdinal 4
          mkRow oid src msgId =
            (oid, sampleIntegrationEnvelope & #messageId .~ msgId & #source .~ src & #key .~ Nothing)
          rows =
            [ mkRow rowA1 "per-source-a" "ps-a1",
              mkRow rowB1 "per-source-b" "ps-b1",
              mkRow rowA2 "per-source-a" "ps-a2",
              mkRow rowB2 "per-source-b" "ps-b2"
            ]
          publish claimed =
            pure
              [ ( row ^. #outboxId,
                  if row ^. #outboxId == rowA2
                    then PublishFailed "source-a pivot failed"
                    else PublishSucceeded
                )
              | row <- claimed
              ]
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $
            traverse_ (uncurry enqueueIntegrationEventTx) rows
      Right summary <-
        Store.runStoreIO storeHandle $
          publishClaimedOutbox publish (defaultPublishOptions & #orderingPolicy .~ PerSourceStream & #backoff .~ ConstantBackoff 0) Nothing
      summary ^. #claimed `shouldBe` 4
      summary ^. #published `shouldBe` 3
      summary ^. #retried `shouldBe` 1
      Right (Just a1) <- Store.runStoreIO storeHandle (lookupOutbox rowA1)
      Right (Just a2) <- Store.runStoreIO storeHandle (lookupOutbox rowA2)
      Right (Just b1) <- Store.runStoreIO storeHandle (lookupOutbox rowB1)
      Right (Just b2) <- Store.runStoreIO storeHandle (lookupOutbox rowB2)
      a1 ^. #status `shouldBe` OutboxSent
      a2 ^. #status `shouldBe` OutboxFailed
      a2 ^. #attemptCount `shouldBe` 1
      a2 ^. #lastError `shouldBe` Just "source-a pivot failed"
      b1 ^. #status `shouldBe` OutboxSent
      b2 ^. #status `shouldBe` OutboxSent

    it "a late failure mark does not clobber a row that already reached a terminal state" $ \storeHandle -> do
      let oid = OutboxId outboxUuid1
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction (enqueueIntegrationEventTx oid sampleIntegrationEnvelope)
      now <- getCurrentTime
      Right [claimed] <- Store.runStoreIO storeHandle (claimOutboxBatch PerKeyHeadOfLine 10 now)
      Right True <- Store.runStoreIO storeHandle (markOutboxSent (outboxClaim claimed) now)
      Right lateResult <-
        Store.runStoreIO storeHandle $
          Store.runTransaction (markOutboxFailedTx (outboxClaim claimed) "late failure from a timed-out worker" 5 60 now)
      lateResult `shouldBe` Nothing
      Right (Just row) <- Store.runStoreIO storeHandle (lookupOutbox oid)
      row ^. #status `shouldBe` OutboxSent
      row ^. #lastError `shouldBe` Nothing

    it "claims nothing while another transaction holds an uncommitted claim on a key's head" $ \storeHandle -> do
      let headId = outboxIdFromOrdinal 1
          tailId = outboxIdFromOrdinal 2
          rows =
            [ (headId, sampleIntegrationEnvelope & #messageId .~ "claim-race-1" & #key .~ Just "claim-race-key"),
              (tailId, sampleIntegrationEnvelope & #messageId .~ "claim-race-2" & #key .~ Just "claim-race-key")
            ]
          OutboxId headUuid = headId
          holdClaimSql =
            TE.encodeUtf8 $
              "UPDATE keiro.keiro_outbox SET status = 'publishing', attempt_count = attempt_count + 1, updated_at = now() WHERE outbox_id = '"
                <> UUID.toText headUuid
                <> "'"
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $
            traverse_ (uncurry enqueueIntegrationEventTx) rows
      holderDone <- newEmptyMVar
      _ <- forkIO $ do
        holder <-
          Store.runStoreIO storeHandle $
            Store.runTransaction $ do
              Tx.sql holdClaimSql
              Tx.sql "SELECT pg_sleep(2)"
        putMVar holderDone holder
      -- Let the holder acquire its uncommitted row lock, then race a claim.
      threadDelay 500000
      now <- getCurrentTime
      Right claimed <- Store.runStoreIO storeHandle (claimOutboxBatch PerKeyHeadOfLine 10 now)
      fmap (^. #outboxId) claimed `shouldBe` []
      Right () <- takeMVar holderDone
      pure ()

    it "StopTheLine publishes singleton batches and skips the unattempted suffix" $ \storeHandle -> do
      let row1Id = outboxIdFromOrdinal 1
          row2Id = outboxIdFromOrdinal 2
          row3Id = outboxIdFromOrdinal 3
          row4Id = outboxIdFromOrdinal 4
          ids = [row1Id, row2Id, row3Id, row4Id]
          rows =
            [ (oid, sampleIntegrationEnvelope & #messageId .~ ("stop-line-" <> Text.pack (show i)) & #key .~ Just "stop-key")
            | (i, oid) <- zip [1 .. 4 :: Int] ids
            ]
          publishRef = fmap (^. #outboxId)
          publish claimed =
            pure
              [ ( row ^. #outboxId,
                  if row ^. #outboxId == row2Id
                    then PublishFailed "stop here"
                    else PublishSucceeded
                )
              | row <- claimed
              ]
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $
            traverse_ (uncurry enqueueIntegrationEventTx) rows
      seenRef <- newIORef []
      let trackedPublish claimed = do
            liftIO (modifyIORef' seenRef (<> publishRef claimed))
            publish claimed
          opts = defaultPublishOptions & #orderingPolicy .~ StopTheLine & #backoff .~ ConstantBackoff 0
      Right summary <- Store.runStoreIO storeHandle (publishClaimedOutbox trackedPublish opts Nothing)
      summary ^. #published `shouldBe` 1
      summary ^. #retried `shouldBe` 3
      summary ^. #haltedOn `shouldBe` Just row2Id
      seen <- readIORef seenRef
      seen `shouldBe` take 2 ids
      Right (Just row3) <- Store.runStoreIO storeHandle (lookupOutbox row3Id)
      Right (Just row4) <- Store.runStoreIO storeHandle (lookupOutbox row4Id)
      row3 ^. #status `shouldBe` OutboxFailed
      row3 ^. #attemptCount `shouldBe` 0
      row4 ^. #status `shouldBe` OutboxFailed
      row4 ^. #attemptCount `shouldBe` 0

    it "StopTheLine continues after rejection and halts only on transient failure" $ \storeHandle -> do
      let row1Id = outboxIdFromOrdinal 1
          row2Id = outboxIdFromOrdinal 2
          row3Id = outboxIdFromOrdinal 3
          row4Id = outboxIdFromOrdinal 4
          ids = [row1Id, row2Id, row3Id, row4Id]
          rows =
            [ (oid, sampleIntegrationEnvelope & #messageId .~ ("stop-reject-" <> Text.pack (show i)) & #key .~ Just "stop-reject-key")
            | (i, oid) <- zip [1 .. 4 :: Int] ids
            ]
      rejection <- shouldBeRight (mkPublishRejection "unsupported.sink" Nothing)
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $
            traverse_ (uncurry enqueueIntegrationEventTx) rows
      seenRef <- newIORef []
      let publish claimed = do
            liftIO (modifyIORef' seenRef (<> fmap (^. #outboxId) claimed))
            pure
              [ ( row ^. #outboxId,
                  if row ^. #outboxId == row1Id
                    then PublishRejected rejection
                    else
                      if row ^. #outboxId == row3Id
                        then PublishFailed "stop after rejection"
                        else PublishSucceeded
                )
              | row <- claimed
              ]
          opts = defaultPublishOptions & #orderingPolicy .~ StopTheLine & #backoff .~ ConstantBackoff 0
      Right summary <- Store.runStoreIO storeHandle (publishClaimedOutbox publish opts Nothing)
      summary ^. #published `shouldBe` 1
      summary ^. #rejected `shouldBe` 1
      summary ^. #retried `shouldBe` 2
      summary ^. #haltedOn `shouldBe` Just row3Id
      readIORef seenRef `shouldReturn` take 3 ids
      Right (Just row4) <- Store.runStoreIO storeHandle (lookupOutbox row4Id)
      row4 ^. #status `shouldBe` OutboxFailed
      row4 ^. #attemptCount `shouldBe` 0

    it "publishClaimedOutbox treats a missing batch outcome as a failed row" $ \storeHandle -> do
      let okId = outboxIdFromOrdinal 1
          missingId = outboxIdFromOrdinal 2
          okEvent = sampleIntegrationEnvelope & #messageId .~ "missing-outcome-ok" & #key .~ Just "ok-key"
          missingEvent = sampleIntegrationEnvelope & #messageId .~ "missing-outcome-fail" & #key .~ Just "missing-key"
          publish claimed =
            pure
              [ (row ^. #outboxId, PublishSucceeded)
              | row <- claimed,
                row ^. #outboxId == okId
              ]
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $ do
            enqueueIntegrationEventTx okId okEvent
            enqueueIntegrationEventTx missingId missingEvent
      Right summary <- Store.runStoreIO storeHandle (publishClaimedOutbox publish defaultPublishOptions Nothing)
      summary ^. #published `shouldBe` 1
      summary ^. #retried `shouldBe` 1
      Right (Just missingRow) <- Store.runStoreIO storeHandle (lookupOutbox missingId)
      missingRow ^. #status `shouldBe` OutboxFailed
      missingRow ^. #lastError `shouldBe` Just "publisher returned no outcome"

    it "auto-dead-letters a row after maxAttempts consecutive failures" $ \storeHandle -> do
      let oid = OutboxId outboxUuid1
          event = sampleIntegrationEnvelope & #key .~ Nothing
          opts =
            defaultPublishOptions
              & #batchSize
              .~ 10
              & #maxAttempts
              .~ 3
              & #backoff
              .~ ConstantBackoff 0
              & #orderingPolicy
              .~ BestEffort
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction (enqueueIntegrationEventTx oid event)
      let publish _ = pure (PublishFailed "broker exploded")
      -- First two failures retain Failed status.
      Right s1 <- Store.runStoreIO storeHandle (publishClaimedOutbox (perRow publish) opts Nothing)
      s1 ^. #retried `shouldBe` 1
      s1 ^. #dead `shouldBe` 0
      Right s2 <- Store.runStoreIO storeHandle (publishClaimedOutbox (perRow publish) opts Nothing)
      s2 ^. #retried `shouldBe` 1
      s2 ^. #dead `shouldBe` 0
      -- Third failure crosses the threshold.
      Right s3 <- Store.runStoreIO storeHandle (publishClaimedOutbox (perRow publish) opts Nothing)
      s3 ^. #dead `shouldBe` 1
      Right (Just row) <- Store.runStoreIO storeHandle (lookupOutbox oid)
      row ^. #status `shouldBe` OutboxDead
      -- A dead row is not claimable.
      now <- getCurrentTime
      Right reclaimed <- Store.runStoreIO storeHandle (claimOutboxBatch BestEffort 10 now)
      reclaimed `shouldBe` []

    it "garbageCollectSent deletes only old sent rows" $ \storeHandle -> do
      let oldSentId = OutboxId outboxUuid1
          recentSentId = OutboxId outboxUuid2
          failedId = OutboxId outboxUuid3
          deadId = OutboxId outboxUuid4
          base = sampleIntegrationEnvelope & #key .~ Nothing
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction (enqueueIntegrationEventTx oldSentId (base & #messageId .~ "gc-old-sent"))
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction (enqueueIntegrationEventTx recentSentId (base & #messageId .~ "gc-recent-sent"))
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction (enqueueIntegrationEventTx failedId (base & #messageId .~ "gc-failed"))
      let firstPass row
            | row ^. #outboxId == failedId = pure (PublishFailed "keep failed")
            | otherwise = pure PublishSucceeded
          firstPassOpts =
            defaultPublishOptions
              & #batchSize
              .~ 10
              & #orderingPolicy
              .~ BestEffort
              & #backoff
              .~ ConstantBackoff 3600
      Right _ <- Store.runStoreIO storeHandle (publishClaimedOutbox (perRow firstPass) firstPassOpts Nothing)
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction (enqueueIntegrationEventTx deadId (base & #messageId .~ "gc-dead"))
      let deadPass row
            | row ^. #outboxId == deadId = pure (PublishFailed "keep dead")
            | otherwise = pure PublishSucceeded
          deadPassOpts =
            defaultPublishOptions
              & #batchSize
              .~ 10
              & #maxAttempts
              .~ 1
              & #orderingPolicy
              .~ BestEffort
      Right _ <- Store.runStoreIO storeHandle (publishClaimedOutbox (perRow deadPass) deadPassOpts Nothing)
      now <- getCurrentTime
      Right () <- Store.runStoreIO storeHandle (backdateOutboxPublishedAt oldSentId (addUTCTime (-3600) now))
      Right deleted <- Store.runStoreIO storeHandle (garbageCollectSent 300 now)
      deleted `shouldBe` 1
      Right oldRow <- Store.runStoreIO storeHandle (lookupOutbox oldSentId)
      oldRow `shouldBe` Nothing
      Right (Just recentRow) <- Store.runStoreIO storeHandle (lookupOutbox recentSentId)
      recentRow ^. #status `shouldBe` OutboxSent
      Right (Just failedRow) <- Store.runStoreIO storeHandle (lookupOutbox failedId)
      failedRow ^. #status `shouldBe` OutboxFailed
      Right (Just deadRow) <- Store.runStoreIO storeHandle (lookupOutbox deadId)
      deadRow ^. #status `shouldBe` OutboxDead

    it "enforces per-key head-of-line blocking and unblocks once the predecessor reaches a terminal state" $ \storeHandle -> do
      let a1Id = OutboxId outboxUuid1
          a2Id = OutboxId outboxUuid2
          b1Id = OutboxId outboxUuid3
          a1 = sampleIntegrationEnvelope & #messageId .~ "a1" & #key .~ Just "k1"
          a2 = sampleIntegrationEnvelope & #messageId .~ "a2" & #key .~ Just "k1"
          b1 = sampleIntegrationEnvelope & #messageId .~ "b1" & #key .~ Just "k2"
      -- Enqueue in group order (a1 first, then a2, then b1).
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction (enqueueIntegrationEventTx a1Id a1)
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction (enqueueIntegrationEventTx a2Id a2)
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction (enqueueIntegrationEventTx b1Id b1)
      claimed <- newIORef []
      let publish row = do
            liftIO (atomicModifyIORef' claimed (\xs -> ((row ^. #outboxId) : xs, ())))
            if row ^. #outboxId == a1Id
              then pure (PublishFailed "broker hiccup")
              else pure PublishSucceeded
      -- First pass: with a one-row batch, a1 fails and both later rows remain pending.
      let firstPassOpts =
            defaultPublishOptions
              & #batchSize
              .~ 1
              & #backoff
              .~ ConstantBackoff 0
      Right summary1 <-
        Store.runStoreIO storeHandle (publishClaimedOutbox (perRow publish) firstPassOpts Nothing)
      summary1 ^. #claimed `shouldBe` 1
      claimedIds <- readIORef claimed
      claimedIds `shouldSatisfy` (a2Id `notElem`)
      claimedIds `shouldSatisfy` (a1Id `elem`)
      claimedIds `shouldSatisfy` (b1Id `notElem`)
      Right (Just a1Row) <- Store.runStoreIO storeHandle (lookupOutbox a1Id)
      a1Row ^. #status `shouldBe` OutboxFailed
      Right (Just b1Row) <- Store.runStoreIO storeHandle (lookupOutbox b1Id)
      b1Row ^. #status `shouldBe` OutboxPending
      Right (Just a2Row) <- Store.runStoreIO storeHandle (lookupOutbox a2Id)
      a2Row ^. #status `shouldBe` OutboxPending
      -- Drive a1 to terminal sent state so a2 can move. One pass claims a1
      -- (now that next_attempt_at has passed). A second pass claims a2,
      -- which becomes head-of-line once a1 reaches `sent`.
      writeIORef claimed []
      let publishOk row = do
            liftIO (atomicModifyIORef' claimed (\xs -> ((row ^. #outboxId) : xs, ())))
            pure PublishSucceeded
          retryOpts =
            defaultPublishOptions
              & #batchSize
              .~ 1
              & #backoff
              .~ ConstantBackoff 0
      Right _ <- Store.runStoreIO storeHandle (publishClaimedOutbox (perRow publishOk) retryOpts Nothing)
      Right _ <- Store.runStoreIO storeHandle (publishClaimedOutbox (perRow publishOk) retryOpts Nothing)
      Right _ <- Store.runStoreIO storeHandle (publishClaimedOutbox (perRow publishOk) retryOpts Nothing)
      claimedIds2 <- readIORef claimed
      claimedIds2 `shouldSatisfy` (a1Id `elem`)
      claimedIds2 `shouldSatisfy` (a2Id `elem`)
      claimedIds2 `shouldSatisfy` (b1Id `elem`)
      Right (Just a2Row') <- Store.runStoreIO storeHandle (lookupOutbox a2Id)
      a2Row' ^. #status `shouldBe` OutboxSent

    it "allows null-keyed rows to publish independently" $ \storeHandle -> do
      let n1 = OutboxId outboxUuid1
          n2 = OutboxId outboxUuid2
          e = sampleIntegrationEnvelope & #key .~ Nothing
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction (enqueueIntegrationEventTx n1 (e & #messageId .~ "n1"))
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction (enqueueIntegrationEventTx n2 (e & #messageId .~ "n2"))
      let publish row
            | row ^. #outboxId == n1 = pure (PublishFailed "transient")
            | otherwise = pure PublishSucceeded
      Right summary <-
        Store.runStoreIO storeHandle $
          publishClaimedOutbox (perRow publish) (defaultPublishOptions & #backoff .~ ConstantBackoff 0) Nothing
      summary ^. #claimed `shouldBe` 2
      summary ^. #published `shouldBe` 1
      summary ^. #retried `shouldBe` 1

    it "mints message ids with the configured TypeID prefix" $ \storeHandle -> do
      Right minted <-
        Store.runStoreIO storeHandle (freshIntegrationEvent sampleProducer sampleDraft)
      minted ^. #source `shouldBe` "ordering"
      minted ^. #destination `shouldBe` "billing.orders.v1"
      Text.isPrefixOf "msg_" (minted ^. #messageId) `shouldBe` True

    it "validates integration producer message id prefixes before startup" $ \_storeHandle -> do
      shouldBeRight_ (mkIntegrationProducer sampleProducer)
      case mkIntegrationProducer (sampleProducer & #messageIdPrefix .~ "Bad-Prefix") of
        Left (InvalidMessageIdPrefix prefix reason) -> do
          prefix `shouldBe` "Bad-Prefix"
          reason `shouldSatisfy` (not . Text.null)
        other -> expectationFailure ("expected invalid prefix, got " <> show (void other))

    it "draftToEvent stamps source and messageId without minting" $ \_storeHandle -> do
      let event = draftToEvent "ordering" "msg-fixed-1" sampleDraft
      event ^. #messageId `shouldBe` "msg-fixed-1"
      event ^. #source `shouldBe` "ordering"
      event ^. #destination `shouldBe` "billing.orders.v1"

    it "freshOutboxId returns distinct UUIDv7 ids" $ \storeHandle -> do
      Right ids <-
        Store.runStoreIO storeHandle (traverse (\_ -> freshOutboxId) [1 .. 4 :: Int])
      length ids `shouldBe` 4
      length (uniqueIds ids) `shouldBe` 4

    it "publishClaimedOutbox emits a Producer span with messaging semconv attributes" $ \storeHandle -> do
      (processor, spansRef) <- inMemoryListExporter
      provider <- createTracerProvider [processor] emptyTracerProviderOptions
      let tracer = makeTracer provider "keiro-test" tracerOptions
          okId = OutboxId outboxUuid1
          failId = OutboxId outboxUuid2
          okEvent = sampleIntegrationEnvelope
          failEvent =
            sampleIntegrationEnvelope
              & #messageId
              .~ "msg-fail-otel-1"
              & #key
              .~ Just "order-otel-fail"
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction (enqueueIntegrationEventTx okId okEvent)
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction (enqueueIntegrationEventTx failId failEvent)
      let publish row
            | row ^. #outboxId == okId = pure PublishSucceeded
            | otherwise = pure (PublishFailed "broker unreachable")
          opts = defaultPublishOptions & #tracer ?~ tracer
      Right _ <- Store.runStoreIO storeHandle (publishClaimedOutbox (perRow publish) opts Nothing)
      _ <- shutdownTracerProvider provider Nothing
      spans <- traverse captureSpan =<< readIORef spansRef
      length spans `shouldBe` 1
      case spans of
        [batchSpan] -> do
          csName batchSpan `shouldBe` ("send " <> (okEvent ^. #destination))
          show (csKind batchSpan) `shouldBe` "Producer"
          textAttr (csAttributes batchSpan) "messaging.system" `shouldBe` Just "kafka"
          textAttr (csAttributes batchSpan) "messaging.operation.type" `shouldBe` Just "publish"
          textAttr (csAttributes batchSpan) "messaging.operation.name" `shouldBe` Just "send"
          textAttr (csAttributes batchSpan) "messaging.destination.name"
            `shouldBe` Just (okEvent ^. #destination)
          textAttr (csAttributes batchSpan) "messaging.kafka.message.key"
            `shouldBe` Nothing
          intAttr (csAttributes batchSpan) "keiro.outbox.batch.size" `shouldBe` Just 2
          textAttr (csAttributes batchSpan) "error.type" `shouldBe` Just "publish_failed"
          case csStatus batchSpan of
            Error msg -> msg `shouldBe` "broker unreachable"
            other -> expectationFailure ("expected Error \"broker unreachable\", got " <> show other)
        other -> expectationFailure ("expected one batch span, got " <> show (length other))

    it "does not mark a terminal rejection span as an error" $ \storeHandle -> do
      (processor, spansRef) <- inMemoryListExporter
      provider <- createTracerProvider [processor] emptyTracerProviderOptions
      rejection <- shouldBeRight (mkPublishRejection "authorization.denied" (Just "operator policy"))
      let tracer = makeTracer provider "keiro-test" tracerOptions
          oid = OutboxId outboxUuid1
          opts = defaultPublishOptions & #tracer ?~ tracer
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction (enqueueIntegrationEventTx oid sampleIntegrationEnvelope)
      Right summary <-
        Store.runStoreIO storeHandle $
          publishClaimedOutbox (perRow (const (pure (PublishRejected rejection)))) opts Nothing
      summary ^. #rejected `shouldBe` 1
      _ <- shutdownTracerProvider provider Nothing
      spans <- traverse captureSpan =<< readIORef spansRef
      case spans of
        [batchSpan] -> do
          textAttr (csAttributes batchSpan) "error.type" `shouldBe` Nothing
          case csStatus batchSpan of
            Unset -> pure ()
            Ok -> pure ()
            other -> expectationFailure ("expected rejection span to be Unset/Ok, got " <> show other)
        other -> expectationFailure ("expected one rejection span, got " <> show (length other))

    it "publishClaimedOutbox records counters and sampleOutboxBacklog records the gauge" $ \storeHandle -> do
      (exporter, metricsRef) <- inMemoryMetricExporter
      (provider, _env) <-
        createMeterProvider
          emptyMaterializedResources
          defaultSdkMeterProviderOptions {metricExporter = Just exporter}
      meter <- getMeter provider Telemetry.keiroInstrumentationLibrary
      keiroMetrics <- Telemetry.newKeiroMetrics meter
      let okId = OutboxId outboxUuid1
          failId = OutboxId outboxUuid2
          rejectId = OutboxId outboxUuid3
          okEvent = sampleIntegrationEnvelope & #messageId .~ "metrics-ok" & #key .~ Nothing
          failEvent = sampleIntegrationEnvelope & #messageId .~ "metrics-fail" & #key .~ Nothing
          rejectEvent = sampleIntegrationEnvelope & #messageId .~ "metrics-reject" & #key .~ Nothing
      rejection <- shouldBeRight (mkPublishRejection "unsupported.sink" (Just "not routed"))
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction (enqueueIntegrationEventTx okId okEvent)
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction (enqueueIntegrationEventTx failId failEvent)
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction (enqueueIntegrationEventTx rejectId rejectEvent)
      let publish row
            | row ^. #outboxId == okId = pure PublishSucceeded
            | row ^. #outboxId == rejectId = pure (PublishRejected rejection)
            | otherwise = pure (PublishFailed "broker down")
          retryPassOpts =
            defaultPublishOptions
              & #batchSize
              .~ 10
              & #maxAttempts
              .~ 5
              & #backoff
              .~ ConstantBackoff 0
              & #orderingPolicy
              .~ BestEffort
          deadPassOpts = retryPassOpts & #maxAttempts .~ 1
      -- Pass 1 (maxAttempts = 5): ok publishes, the fail row retries.
      Right summary1 <-
        Store.runStoreIO storeHandle (publishClaimedOutbox (perRow publish) retryPassOpts (Just keiroMetrics))
      summary1 ^. #published `shouldBe` 1
      summary1 ^. #rejected `shouldBe` 1
      summary1 ^. #retried `shouldBe` 1
      -- Pass 2 (maxAttempts = 1): the failed row crosses the ceiling and dies.
      Right summary2 <-
        Store.runStoreIO storeHandle (publishClaimedOutbox (perRow publish) deadPassOpts (Just keiroMetrics))
      summary2 ^. #dead `shouldBe` 1
      -- Flush so the in-memory exporter receives the aggregates.
      _ <- forceFlushMeterProvider provider Nothing
      exported <- readIORef metricsRef
      let scalars = flattenScalarPoints exported
      -- Counters are cumulative across both passes.
      lookup "keiro.outbox.published" scalars `shouldBe` Just (IntNumber 1)
      lookup "keiro.outbox.rejected" scalars `shouldBe` Just (IntNumber 1)
      lookup "keiro.outbox.retried" scalars `shouldBe` Just (IntNumber 1)
      lookup "keiro.outbox.deadlettered" scalars `shouldBe` Just (IntNumber 1)
      -- Publish passes no longer run the backlog COUNT(*) on the hot path.
      lookup "keiro.outbox.backlog" scalars `shouldBe` Nothing

      Store.runStoreIO storeHandle (sampleOutboxBacklog (Just keiroMetrics)) `shouldReturn` Right ()
      _ <- forceFlushMeterProvider provider Nothing
      sampled <- readIORef metricsRef
      let sampledScalars = flattenScalarPoints sampled
      lookup "keiro.outbox.backlog" sampledScalars `shouldBe` Just (IntNumber 0)

  describe "Keiro.Inbox delegated contracts" $ do
    it "computes the existing dedupe key and runs without a Store interpreter" $ do
      observed <- newIORef Nothing
      let event = sampleIntegrationEnvelope & #messageId .~ "delegated-no-store" & #source .~ "ordering"
      result <-
        runEff $
          runInboxDelegated Nothing PreferIntegrationMessageId event Nothing $ \dedupe delivered -> do
            liftIO (writeIORef observed (Just (dedupe, delivered ^. #source)))
            pure (DelegatedFresh (42 :: Int))
      result `shouldBe` Right (InboxProcessed 42)
      readIORef observed `shouldReturn` Just ("delegated-no-store", "ordering")

    it "rejects an invalid policy before invoking the delegated handler" $ do
      invoked <- newIORef False
      let event = sampleIntegrationEnvelope
      result <-
        runEff $
          runInboxDelegated Nothing (CustomDedupeKey "") event Nothing $ \_ _ -> do
            liftIO (writeIORef invoked True)
            pure (DelegatedFresh ())
      result `shouldBe` Left (DedupePolicyUnsatisfied (CustomDedupeKey ""))
      readIORef invoked `shouldReturn` False

    it "validates retry contexts and stops after the caller-owned ceiling" $ do
      mkDelegatedRetryContext 0 1 `shouldBe` Left "delegated retry ceiling must be positive"
      mkDelegatedRetryContext 3 0 `shouldBe` Left "delegated retry attempt must be positive"
      context3 <- shouldBeRight (mkDelegatedRetryContext 3 3)
      context4 <- shouldBeRight (mkDelegatedRetryContext 3 4)
      invoked <- newIORef (0 :: Int)
      let event = sampleIntegrationEnvelope & #messageId .~ "delegated-retry"
          handler _ _ = do
            liftIO (modifyIORef' invoked (+ 1))
            pure (DelegatedFresh ("ok" :: Text))
      atCeiling <- runEff (runInboxDelegatedWithRetries Nothing context3 PreferIntegrationMessageId event Nothing handler)
      aboveCeiling <- runEff (runInboxDelegatedWithRetries Nothing context4 PreferIntegrationMessageId event Nothing handler)
      atCeiling `shouldBe` Right (InboxProcessed "ok")
      aboveCeiling `shouldBe` Right (InboxPreviouslyFailed Nothing)
      readIORef invoked `shouldReturn` 1

    it "reports the current retry attempt when a synchronous handler exception occurs" $ do
      retryContext <- shouldBeRight (mkDelegatedRetryContext 3 2)
      let event = sampleIntegrationEnvelope & #messageId .~ "delegated-retry-failure"
          handler _ _ = liftIO (throwIO (userError "delegated exploded"))
      result <- runEff (runInboxDelegatedWithRetries Nothing retryContext PreferIntegrationMessageId event Nothing handler)
      case result of
        Right (InboxHandlerFailed reason 2) -> Text.isInfixOf "delegated exploded" reason `shouldBe` True
        other -> expectationFailure ("expected delegated attempt failure, got " <> show (void other))

    it "applies attempts 1 through 4 exactly at a ceiling of 3" $ do
      contexts <- traverse (shouldBeRight . mkDelegatedRetryContext 3) [1, 2, 3, 4]
      invocations <- newIORef (0 :: Int)
      let event = sampleIntegrationEnvelope & #messageId .~ "delegated-retry-ladder"
          failing _ _ = do
            liftIO (modifyIORef' invocations (+ 1))
            liftIO (throwIO (userError "retry ladder failure"))
            pure (DelegatedFresh ())
          succeeding _ _ = do
            liftIO (modifyIORef' invocations (+ 1))
            pure (DelegatedFresh ())
          forbidden _ _ = do
            liftIO (modifyIORef' invocations (+ 1))
            pure (DelegatedFresh ())
      case contexts of
        [attempt1, attempt2, attempt3, attempt4] -> do
          first <- runEff (runInboxDelegatedWithRetries Nothing attempt1 PreferIntegrationMessageId event Nothing failing)
          second <- runEff (runInboxDelegatedWithRetries Nothing attempt2 PreferIntegrationMessageId event Nothing failing)
          third <- runEff (runInboxDelegatedWithRetries Nothing attempt3 PreferIntegrationMessageId event Nothing succeeding)
          fourth <- runEff (runInboxDelegatedWithRetries Nothing attempt4 PreferIntegrationMessageId event Nothing forbidden)
          first `shouldSatisfy` \case Right (InboxHandlerFailed _ 1) -> True; _ -> False
          second `shouldSatisfy` \case Right (InboxHandlerFailed _ 2) -> True; _ -> False
          third `shouldBe` Right (InboxProcessed ())
          fourth `shouldBe` Right (InboxPreviouslyFailed Nothing)
          readIORef invocations `shouldReturn` 3
        other -> expectationFailure ("unexpected retry contexts: " <> show other)

    it "records failed and poisoned metrics on a failing ceiling attempt" $ do
      (exporter, metricsRef) <- inMemoryMetricExporter
      (provider, _env) <-
        createMeterProvider
          emptyMaterializedResources
          defaultSdkMeterProviderOptions {metricExporter = Just exporter}
      meter <- getMeter provider Telemetry.keiroInstrumentationLibrary
      metrics <- Telemetry.newKeiroMetrics meter
      retryContext <- shouldBeRight (mkDelegatedRetryContext 3 3)
      let event = sampleIntegrationEnvelope & #messageId .~ "delegated-poison-metrics"
          handler _ _ = do
            liftIO (throwIO (userError "terminal delegated failure"))
            pure (DelegatedFresh ())
      result <- runEff (runInboxDelegatedWithRetries (Just metrics) retryContext PreferIntegrationMessageId event Nothing handler)
      result `shouldSatisfy` \case Right (InboxHandlerFailed _ 3) -> True; _ -> False
      _ <- forceFlushMeterProvider provider Nothing
      exported <- readIORef metricsRef
      let scalars = flattenScalarPoints exported
      lookup "keiro.inbox.failed" scalars `shouldBe` Just (IntNumber 1)
      lookup "keiro.inbox.poisoned" scalars `shouldBe` Just (IntNumber 1)

    it "retries a batch identity after failure and suppresses it only after success" $ do
      invocations <- newIORef (0 :: Int)
      let event = sampleIntegrationEnvelope & #messageId .~ "delegated-batch-retry" & #source .~ "source-a"
          handler _ _ = do
            current <- liftIO (atomicModifyIORef' invocations (\n -> (n + 1, n)))
            when (current == 0) (liftIO (throwIO (userError "first attempt failed")))
            pure (DelegatedFresh ())
      results <-
        runEff $
          runInboxDelegatedBatch
            Nothing
            PreferIntegrationMessageId
            [(event, Nothing), (event, Nothing), (event, Nothing)]
            handler
      case results of
        [Right (InboxHandlerFailed reason 1), Right (InboxProcessed ()), Right InboxDuplicate] ->
          Text.isInfixOf "first attempt failed" reason `shouldBe` True
        other -> expectationFailure ("unexpected delegated batch results: " <> show other)
      readIORef invocations `shouldReturn` 2

    it "scopes in-batch suppression by integration source" $ do
      invocations <- newIORef ([] :: [Text])
      let first = sampleIntegrationEnvelope & #messageId .~ "shared" & #source .~ "source-a"
          second = sampleIntegrationEnvelope & #messageId .~ "shared" & #source .~ "source-b"
          handler _ event = do
            liftIO (modifyIORef' invocations (<> [event ^. #source]))
            pure (DelegatedFresh ())
      results <-
        runEff $
          runInboxDelegatedBatch Nothing PreferIntegrationMessageId [(first, Nothing), (second, Nothing)] handler
      results `shouldBe` [Right (InboxProcessed ()), Right (InboxProcessed ())]
      readIORef invocations `shouldReturn` ["source-a", "source-b"]

    it "keeps invalid and poison deliveries isolated from later batch items" $ do
      invoked <- newIORef ([] :: [Text])
      let invalid = sampleIntegrationEnvelope & #messageId .~ "" & #source .~ "invalid-source"
          poison = sampleIntegrationEnvelope & #messageId .~ "poison" & #source .~ "poison-source"
          healthy = sampleIntegrationEnvelope & #messageId .~ "healthy" & #source .~ "healthy-source"
          handler _ event = do
            liftIO (modifyIORef' invoked (<> [event ^. #source]))
            when (event ^. #source == "poison-source") (liftIO (throwIO (userError "poison item")))
            pure (DelegatedFresh ())
      results <-
        runEff $
          runInboxDelegatedBatch
            Nothing
            PreferIntegrationMessageId
            [(invalid, Nothing), (poison, Nothing), (healthy, Nothing)]
            handler
      case results of
        [ Left (DedupePolicyUnsatisfied PreferIntegrationMessageId),
          Right (InboxHandlerFailed reason 1),
          Right (InboxProcessed ())
          ] -> Text.isInfixOf "poison item" reason `shouldBe` True
        other -> expectationFailure ("unexpected isolated batch results: " <> show other)
      readIORef invoked `shouldReturn` ["poison-source", "healthy-source"]

    it "propagates async cancellation from a synchronized delegated batch handler" $ do
      entered <- newEmptyMVar
      release <- newEmptyMVar
      completed <- newEmptyMVar
      let event = sampleIntegrationEnvelope & #messageId .~ "delegated-cancel"
          handler _ _ = liftIO (putMVar entered () >> takeMVar release) >> pure (DelegatedFresh ())
      worker <-
        forkIO $ do
          outcome <-
            try @AsyncException $
              runEff (runInboxDelegatedBatch Nothing PreferIntegrationMessageId [(event, Nothing)] handler)
          putMVar completed outcome
      takeMVar entered
      killThread worker
      takeMVar completed `shouldReturn` Left ThreadKilled

  describe "Keiro.Inbox.Delegated pure adapters" $ do
    it "pins ASCII, Unicode, empty-field, and delimiter identity vectors" $ do
      let base = delegatedEventId "consumer" "source" "message" (StreamName "counter-1") "apply"
      base `shouldBe` EventId (uuidLiteral "8c9d74d0-1b27-5ef8-aa0c-3b37ed8ce8a8")
      delegatedEventId "消費者" "源" "鍵" (StreamName "対象-1") "適用"
        `shouldBe` EventId (uuidLiteral "e63f2f93-c519-5e9b-95e7-a233a1c32ae6")
      delegatedEventId "" "a:b" "c" (StreamName "") ":"
        `shouldBe` EventId (uuidLiteral "9ffa9002-be85-5713-8705-38c47a9731b4")
      base `shouldNotBe` delegatedEventId "consumer:" "source" "message" (StreamName "counter-1") "apply"
      base `shouldNotBe` delegatedEventId "consumer" ":source" "message" (StreamName "counter-1") "apply"
      base `shouldNotBe` delegatedEventId "consumer" "source" "message" (StreamName "counter-2") "apply"

    it "pins the typed no-op receipt key vector" $ do
      let base = delegatedEventId "consumer" "source" "message" (StreamName "counter-1") "apply"
      delegatedNoOpReceiptKey base
        `shouldBe` "keiro/inbox-delegated-noop/1:8c9d74d0-1b27-5ef8-aa0c-3b37ed8ce8a8"
      delegatedNoOpReceiptKey (EventId (uuidLiteral "e63f2f93-c519-5e9b-95e7-a233a1c32ae6"))
        `shouldBe` "keiro/inbox-delegated-noop/1:e63f2f93-c519-5e9b-95e7-a233a1c32ae6"
      let keyFor consumer target operation =
            delegatedNoOpReceiptKey (delegatedEventId consumer "source" "message" (StreamName target) operation)
          variants =
            [ keyFor "consumer" "counter-1" "apply",
              keyFor "consumer-2" "counter-1" "apply",
              keyFor "consumer" "counter-2" "apply",
              keyFor "consumer" "counter-1" "apply-2"
            ]
      Set.size (Set.fromList variants) `shouldBe` Prelude.length variants

    it "maps every process-manager command result without acknowledging failures or no-ops" $ do
      let targetName = StreamName "counter-delegated-pm"
          target = stream "counter-delegated-pm" :: Stream CounterEventStream
          appended n =
            CommandResult
              { target,
                streamVersion = StreamVersion (fromIntegral n),
                globalPosition = if n > 0 then Just (GlobalPosition (fromIntegral n)) else Nothing,
                eventsAppended = n
              }
          marker = EventId sampleUuid
      delegatedFromPMCommand targetName (PMCommandAppended (appended 2))
        `shouldBe` Right (DelegatedFresh (appended 2))
      delegatedFromPMCommand targetName (PMCommandDuplicate marker)
        `shouldBe` Right DelegatedDuplicate
      delegatedFromPMCommand targetName (PMCommandAppended (appended 0))
        `shouldBe` Left (DelegatedCommandWithoutReceipt targetName)
      delegatedFromPMCommand targetName (PMCommandFailed targetName CommandRejected)
        `shouldBe` Left (DelegatedCommandFailed targetName CommandRejected)

  describe "Keiro.Inbox delegated" $ around (withFreshResourceStore fixture) $ do
    it "bypasses the inbox and preflights a one-shot command before invalid dispatch" $ \(storeHandle, StoreRunner runner) -> do
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction (Tx.sql "CREATE TABLE IF NOT EXISTS inbox_test_counter (message_id TEXT PRIMARY KEY)")
      callbackInvocations <- newIORef (0 :: Int)
      let event = sampleIntegrationEnvelope & #messageId .~ "delegated-command-once" & #source .~ "delegated-source"
          targetName = StreamName "delegated-once-1"
          target = stream "delegated-once-1" :: Stream DelegatedOneShotEventStream
          marker = delegatedEventId "billing-consumer" (event ^. #source) (event ^. #messageId) targetName "apply-order"
          handler dedupe _ = do
            outcome <- delegatedCommand defaultRunCommandOptions targetName marker $ \prepared -> do
              liftIO (modifyIORef' callbackInvocations (+ 1))
              fmap (fmap Prelude.fst) $
                runCommandWithSql
                  prepared
                  delegatedOneShotEventStream
                  target
                  (Add 1)
                  (\_ -> Tx.statement dedupe inboxTestCounterInsertStmt)
            case outcome of
              Left err -> liftIO (throwIO (userError (show err)))
              Right delegated -> pure delegated
      first <- runner (runInboxDelegated Nothing PreferIntegrationMessageId event Nothing handler)
      case first of
        Right (Right (InboxProcessed commandResult)) -> commandResult ^. #eventsAppended `shouldBe` 1
        other -> expectationFailure ("expected a fresh delegated command, got " <> show other)

      -- Hydrating and dispatching the command now would reject in the terminal
      -- state. Delegated replay must find the marker before reaching that path.
      directReplay <- runner (runCommand defaultRunCommandOptions delegatedOneShotEventStream target (Add 1))
      directReplay `shouldBe` Right (Left CommandRejected)
      second <- runner (runInboxDelegated Nothing PreferIntegrationMessageId event Nothing handler)
      second `shouldBe` Right (Right InboxDuplicate)
      readIORef callbackInvocations `shouldReturn` 1

      Right stored <- Store.runStoreIO storeHandle (Store.readStreamForward targetName (StreamVersion 0) 10)
      Vector.length stored `shouldBe` 1
      stored Vector.! 0 ^. #eventId `shouldBe` marker
      Right counterRows <- Store.runStoreIO storeHandle (Store.runTransaction (Tx.statement () inboxTestCounterCountStmt))
      counterRows `shouldBe` 1
      Right inboxRows <- Store.runStoreIO storeHandle (listInbox "delegated-source")
      inboxRows `shouldBe` []

    it "recovers a lost acknowledgement for an atomic multi-event command" $ \(storeHandle, StoreRunner runner) -> do
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction (Tx.sql "CREATE TABLE IF NOT EXISTS inbox_test_counter (message_id TEXT PRIMARY KEY)")
      let event = sampleIntegrationEnvelope & #messageId .~ "delegated-command-multi" & #source .~ "delegated-multi-source"
          targetName = StreamName "counter-delegated-multi"
          target = stream "counter-delegated-multi" :: Stream CounterEventStream
          marker = delegatedEventId "billing-consumer" (event ^. #source) (event ^. #messageId) targetName "apply-multi"
          handler dedupe _ = do
            outcome <- delegatedCommand defaultRunCommandOptions targetName marker $ \prepared ->
              fmap (fmap Prelude.fst) $
                runCommandWithSql
                  prepared
                  multiCounterEventStream
                  target
                  (Add 2)
                  (\_ -> Tx.statement dedupe inboxTestCounterInsertStmt)
            case outcome of
              Left err -> liftIO (throwIO (userError (show err)))
              Right delegated -> pure delegated
      -- Discard the first successful return to simulate a crash before source
      -- acknowledgement, then redeliver the same envelope.
      _ <- runner (runInboxDelegated Nothing PreferIntegrationMessageId event Nothing handler)
      redelivery <- runner (runInboxDelegated Nothing PreferIntegrationMessageId event Nothing handler)
      redelivery `shouldBe` Right (Right InboxDuplicate)
      Right stored <- Store.runStoreIO storeHandle (Store.readStreamForward targetName (StreamVersion 0) 10)
      Vector.length stored `shouldBe` 2
      stored Vector.! 0 ^. #eventId `shouldBe` marker
      Right counterRows <- Store.runStoreIO storeHandle (Store.runTransaction (Tx.statement () inboxTestCounterCountStmt))
      counterRows `shouldBe` 1
      Right inboxRows <- Store.runStoreIO storeHandle (listInbox "delegated-multi-source")
      inboxRows `shouldBe` []

    it "rejects zero-event commands and unconfirmed duplicate errors" $ \(_storeHandle, StoreRunner runner) -> do
      let targetName = StreamName "counter-delegated-errors"
          target = stream "counter-delegated-errors" :: Stream CounterEventStream
          marker = EventId sampleUuid
          other = EventId sampleUuid2
          noOp prepared = runCommand prepared noOpCounterEventStream target (Add 1)
      zero <- runner (delegatedCommand defaultRunCommandOptions targetName marker noOp)
      zero `shouldBe` Right (Left (DelegatedCommandWithoutReceipt targetName))
      mismatched <-
        runner $
          delegatedCommand defaultRunCommandOptions targetName marker $ \_ ->
            pure (Left (StoreFailed (Store.DuplicateEvent (Just other))))
      mismatched `shouldBe` Right (Left (DelegatedCommandFailed targetName (StoreFailed (Store.DuplicateEvent (Just other)))))
      missing <-
        runner $
          delegatedCommand defaultRunCommandOptions targetName marker $ \_ ->
            pure (Left (StoreFailed (Store.DuplicateEvent Nothing)))
      missing `shouldBe` Right (Left (DelegatedCommandFailed targetName (StoreFailed (Store.DuplicateEvent Nothing))))

    it "converges a concurrent delivery race to one event batch and SQL effect" $ \(storeHandle, StoreRunner runner) -> do
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction (Tx.sql "CREATE TABLE IF NOT EXISTS inbox_test_counter (message_id TEXT PRIMARY KEY)")
      arrivals <- newMVar (0 :: Int)
      release <- newEmptyMVar
      firstDone <- newEmptyMVar
      secondDone <- newEmptyMVar
      retryContext <- shouldBeRight (mkDelegatedRetryContext 3 1)
      let event = sampleIntegrationEnvelope & #messageId .~ "delegated-race" & #source .~ "delegated-race-source"
          targetName = StreamName "counter-delegated-race"
          target = stream "counter-delegated-race" :: Stream CounterEventStream
          marker = delegatedEventId "billing-consumer" (event ^. #source) (event ^. #messageId) targetName "apply-race"
          awaitPeer = do
            arrived <- modifyMVar arrivals $ \count ->
              let next = count + 1
               in pure (next, next)
            when (arrived == 2) (putMVar release ())
            readMVar release
          options =
            defaultRunCommandOptions
              & #retryLimit
              .~ 0
              & #beforeAppend
              .~ awaitPeer
          handler dedupe _ = do
            outcome <- delegatedCommand options targetName marker $ \prepared ->
              fmap (fmap Prelude.fst) $
                runCommandWithSql
                  prepared
                  counterEventStream
                  target
                  (Add 1)
                  (\_ -> Tx.statement dedupe inboxTestCounterInsertStmt)
            case outcome of
              Left err -> liftIO (throwIO (userError (show err)))
              Right delegated -> pure delegated
          runOne destination =
            runner
              (runInboxDelegatedWithRetries Nothing retryContext PreferIntegrationMessageId event Nothing handler)
              >>= putMVar destination
      _ <- forkIO (runOne firstDone)
      _ <- forkIO (runOne secondDone)
      outcomes <- traverse takeMVar [firstDone, secondDone]
      let processed =
            Prelude.length
              [ ()
              | Right (Right (InboxProcessed {})) <- outcomes
              ]
          safeLosers =
            Prelude.length
              [ ()
              | Right (Right InboxDuplicate) <- outcomes
              ]
              + Prelude.length
                [ ()
                | Right (Right (InboxHandlerFailed {})) <- outcomes
                ]
      (processed, safeLosers) `shouldBe` (1, 1)

      -- A retry after either allowed loser classification observes the winner.
      replay <-
        runner $
          runInboxDelegated Nothing PreferIntegrationMessageId event Nothing $ \_ _ -> do
            outcome <- delegatedCommand defaultRunCommandOptions targetName marker (\_ -> error "race replay dispatched")
            case outcome of
              Left err -> liftIO (throwIO (userError (show err)))
              Right delegated -> pure delegated
      replay `shouldBe` Right (Right InboxDuplicate)
      Right stored <- Store.runStoreIO storeHandle (Store.readStreamForward targetName (StreamVersion 0) 10)
      Vector.length stored `shouldBe` 1
      Right counterRows <- Store.runStoreIO storeHandle (Store.runTransaction (Tx.statement () inboxTestCounterCountStmt))
      counterRows `shouldBe` 1
      Right inboxRows <- Store.runStoreIO storeHandle (listInbox "delegated-race-source")
      inboxRows `shouldBe` []

    it "does not acknowledge a globally colliding marker from another stream" $ \(storeHandle, StoreRunner runner) -> do
      let marker = EventId sampleUuid3
          foreignName = StreamName "counter-delegated-foreign"
          targetName = StreamName "counter-delegated-collision"
          target = stream "counter-delegated-collision" :: Stream CounterEventStream
      appendCounterEventWithId storeHandle foreignName marker (CounterAdded 9)
      outcome <-
        runner $
          delegatedCommand defaultRunCommandOptions targetName marker $ \prepared ->
            runCommand prepared counterEventStream target (Add 1)
      case outcome of
        Right (Left (DelegatedCommandFailed failedTarget (StoreFailed Store.DuplicateEvent {}))) ->
          failedTarget `shouldBe` targetName
        other -> expectationFailure ("expected an unconfirmed foreign collision, got " <> show other)
      Right targetEvents <- Store.runStoreIO storeHandle (Store.readStreamForward targetName (StreamVersion 0) 10)
      Right foreignEvents <- Store.runStoreIO storeHandle (Store.readStreamForward foreignName (StreamVersion 0) 10)
      Vector.length targetEvents `shouldBe` 0
      Vector.length foreignEvents `shouldBe` 1

  describe "Keiro.Inbox delegated access control"
    $ around
      ( withFreshResourceStorePrepared
          fixture
          prepareDelegatedDeniedInboxRole
          (\settings -> settings & #connString %~ (<> " user=delegated_inbox_denied"))
      )
    $ do
      it "runs with downstream privileges while the inbox table is denied" $ \(storeHandle, StoreRunner runner) -> do
        denied <- Store.runStoreIO storeHandle (listInbox "delegated-denied-source")
        denied `shouldSatisfy` \case
          Left _ -> True
          Right _ -> False
        let event = sampleIntegrationEnvelope & #messageId .~ "delegated-denied" & #source .~ "delegated-denied-source"
            targetName = StreamName "counter-delegated-denied"
            target = stream "counter-delegated-denied" :: Stream CounterEventStream
            marker = delegatedEventId "billing-consumer" (event ^. #source) (event ^. #messageId) targetName "apply-denied"
            handler dedupe _ = do
              outcome <- delegatedCommand defaultRunCommandOptions targetName marker $ \prepared ->
                fmap (fmap Prelude.fst) $
                  runCommandWithSql
                    prepared
                    counterEventStream
                    target
                    (Add 1)
                    (\_ -> Tx.statement dedupe inboxTestCounterInsertStmt)
              case outcome of
                Left err -> liftIO (throwIO (userError (show err)))
                Right delegated -> pure delegated
        first <- runner (runInboxDelegated Nothing PreferIntegrationMessageId event Nothing handler)
        first `shouldSatisfy` \case
          Right (Right (InboxProcessed commandResult)) -> commandResult ^. #eventsAppended == 1
          _ -> False
        replay <- runner (runInboxDelegated Nothing PreferIntegrationMessageId event Nothing handler)
        replay `shouldBe` Right (Right InboxDuplicate)
        Right stored <- Store.runStoreIO storeHandle (Store.readStreamForward targetName (StreamVersion 0) 10)
        Vector.length stored `shouldBe` 1
        Right counterRows <- Store.runStoreIO storeHandle (Store.runTransaction (Tx.statement () inboxTestCounterCountStmt))
        counterRows `shouldBe` 1

  describe "Keiro.Inbox delegated typed no-op" $ do
    let deliver runner target =
          runner (runDomainCommand defaultRunCommandOptions deliveryNoOpDomainHandler (stream target) (RecordDelivered 1))
            >>= \case
              Right (Right DomainCommandOutcome {decision = DomainAccepted _}) -> pure ()
              other -> expectationFailure ("expected the delivery setup to be accepted, got " <> show other)
        countCalls ref = modifyIORef' ref (+ 1)
        streamLength storeHandle target = do
          Right stored <- Store.runStoreIO storeHandle (Store.readStreamForward (StreamName target) (StreamVersion 0) 10)
          pure (Vector.length stored)

    around (withFreshResourceStore fixture) $ do
      it "acknowledges a typed no-op with one completed inbox row and replays it as a duplicate" $ \(storeHandle, StoreRunner runner) -> do
        calls <- newIORef (0 :: Int)
        let target = "delivery-noop-1"
            event = sampleIntegrationEnvelope & #messageId .~ "late-failure-1" & #source .~ "delivery-noop-source"
            handler = deliveryIntake deliveryNoOpDomainHandler (countCalls calls) "reputation" target (RecordDelivered 2)
            marker = deliveryMarker "reputation" event target
        deliver runner target
        first <- runner (runInboxDelegated Nothing PreferIntegrationMessageId event Nothing handler)
        first `shouldSatisfy` isNoOpProcessed
        streamLength storeHandle target `shouldReturn` 1
        Right rows <- Store.runStoreIO storeHandle (listInbox "delivery-noop-source")
        fmap (\row -> (row ^. #dedupeKey, row ^. #status)) rows
          `shouldBe` [(delegatedNoOpReceiptKey marker, InboxCompleted)]
        fmap (\row -> row ^. #event . #payloadBytes) rows `shouldBe` [event ^. #payloadBytes]

        second <- runner (runInboxDelegated Nothing PreferIntegrationMessageId event Nothing handler)
        second `shouldBe` Right (Right InboxDuplicate)
        readIORef calls `shouldReturn` 1

        -- A later legal state change keeps the no-op; the receipt still wins.
        Right (Right DomainCommandOutcome {decision = DomainAccepted _}) <-
          runner (runDomainCommand defaultRunCommandOptions deliveryNoOpDomainHandler (stream target) (AnnotateDelivery 5))
        third <- runner (runInboxDelegated Nothing PreferIntegrationMessageId event Nothing handler)
        third `shouldBe` Right (Right InboxDuplicate)
        readIORef calls `shouldReturn` 1

        -- After retention removes the receipt, replay runs the real command,
        -- classifies the same no-op, commits a new row, and appends nothing.
        later <- addUTCTime 3600 <$> getCurrentTime
        Right deleted <- Store.runStoreIO storeHandle (garbageCollectCompleted 0 later)
        deleted `shouldBe` 1
        afterGc <- runner (runInboxDelegated Nothing PreferIntegrationMessageId event Nothing handler)
        afterGc `shouldSatisfy` isNoOpProcessed
        readIORef calls `shouldReturn` 2
        streamLength storeHandle target `shouldReturn` 2
        Right rowsAfterGc <- Store.runStoreIO storeHandle (listInbox "delivery-noop-source")
        fmap (^. #dedupeKey) rowsAfterGc `shouldBe` [delegatedNoOpReceiptKey marker]

      it "acknowledges an accepted command by its marker event without an inbox row" $ \(storeHandle, StoreRunner runner) -> do
        calls <- newIORef (0 :: Int)
        let target = "delivery-accepted-1"
            event = sampleIntegrationEnvelope & #messageId .~ "delivered-1" & #source .~ "delivery-accepted-source"
            handler = deliveryIntake deliveryNoOpDomainHandler (countCalls calls) "reputation" target (RecordDelivered 1)
        first <- runner (runInboxDelegated Nothing PreferIntegrationMessageId event Nothing handler)
        first `shouldSatisfy` isAcceptedProcessed
        Right stored <- Store.runStoreIO storeHandle (Store.readStreamForward (StreamName target) (StreamVersion 0) 10)
        Vector.length stored `shouldBe` 1
        stored Vector.! 0 ^. #eventId `shouldBe` deliveryMarker "reputation" event target
        Right rows <- Store.runStoreIO storeHandle (listInbox "delivery-accepted-source")
        rows `shouldBe` []
        replay <- runner (runInboxDelegated Nothing PreferIntegrationMessageId event Nothing handler)
        replay `shouldBe` Right (Right InboxDuplicate)
        readIORef calls `shouldReturn` 1

      it "returns a typed rejection without a receipt and dispatches it again on retry" $ \(storeHandle, StoreRunner runner) -> do
        calls <- newIORef (0 :: Int)
        let target = "delivery-rejected-1"
            event = sampleIntegrationEnvelope & #messageId .~ "late-failure-rejected" & #source .~ "delivery-rejected-source"
            attempt =
              runDeliveryAdapter deliveryRejectingDomainHandler PersistFullEnvelope (countCalls calls) "reputation" (event ^. #messageId) event target (RecordDelivered 2)
        deliver runner target
        first <- runner attempt
        first `shouldBe` Right (Left (DelegatedDomainRejected (StreamName target) "already delivered"))
        second <- runner attempt
        second `shouldBe` Right (Left (DelegatedDomainRejected (StreamName target) "already delivered"))
        readIORef calls `shouldReturn` 2
        Right rows <- Store.runStoreIO storeHandle (listInbox "delivery-rejected-source")
        rows `shouldBe` []
        streamLength storeHandle target `shouldReturn` 1

      it "refuses a delivery whose receipt key holds a failed row without dispatching" $ \(storeHandle, StoreRunner runner) -> do
        calls <- newIORef (0 :: Int)
        now <- getCurrentTime
        let target = "delivery-failed-row-1"
            event = sampleIntegrationEnvelope & #messageId .~ "late-failure-failed-row" & #source .~ "delivery-failed-row-source"
            key = delegatedNoOpReceiptKey (deliveryMarker "reputation" event target)
        deliver runner target
        Right _ <-
          Store.runStoreIO storeHandle $
            Store.runTransaction (recordFailedAttemptTx (event ^. #source) key event Nothing "operator hold" now)
        outcome <-
          runner $
            runDeliveryAdapter deliveryNoOpDomainHandler PersistFullEnvelope (countCalls calls) "reputation" (event ^. #messageId) event target (RecordDelivered 2)
        outcome `shouldBe` Right (Left (DelegatedNoOpReceiptUnavailable (StreamName target) InboxFailed))
        readIORef calls `shouldReturn` 0

      it "stores a dedupe-only no-op receipt without the payload" $ \(storeHandle, StoreRunner runner) -> do
        let target = "delivery-dedupe-only-1"
            event = sampleIntegrationEnvelope & #messageId .~ "late-failure-dedupe-only" & #source .~ "delivery-dedupe-only-source"
        deliver runner target
        outcome <-
          runner $
            runDeliveryAdapter deliveryNoOpDomainHandler PersistDedupeOnly (pure ()) "reputation" (event ^. #messageId) event target (RecordDelivered 2)
        outcome `shouldSatisfy` \case
          Right (Right (DelegatedFresh (DelegatedDomainNoOp {}))) -> True
          _ -> False
        Right rows <- Store.runStoreIO storeHandle (listInbox "delivery-dedupe-only-source")
        fmap (\row -> (row ^. #status, row ^. #event . #payloadBytes)) rows `shouldBe` [(InboxCompleted, mempty)]

      it "scopes receipts by consumer and operation and ignores the raw table-intake key" $ \(storeHandle, StoreRunner runner) -> do
        calls <- newIORef (0 :: Int)
        let target = "delivery-scoped-1"
            event = sampleIntegrationEnvelope & #messageId .~ "late-failure-shared" & #source .~ "delivery-scoped-source"
            intakeFor consumer = deliveryIntake deliveryNoOpDomainHandler (countCalls calls) consumer target (RecordDelivered 2)
        deliver runner target
        -- An ordinary table-intake receipt for the raw (source, message id).
        Right (Right (InboxProcessed ())) <-
          Store.runStoreIO storeHandle (runInboxTransaction Nothing PreferIntegrationMessageId event Nothing (\_ -> pure ()))
        first <- runner (runInboxDelegated Nothing PreferIntegrationMessageId event Nothing (intakeFor "reputation"))
        second <- runner (runInboxDelegated Nothing PreferIntegrationMessageId event Nothing (intakeFor "audit"))
        first `shouldSatisfy` isNoOpProcessed
        second `shouldSatisfy` isNoOpProcessed
        readIORef calls `shouldReturn` 2
        firstReplay <- runner (runInboxDelegated Nothing PreferIntegrationMessageId event Nothing (intakeFor "reputation"))
        secondReplay <- runner (runInboxDelegated Nothing PreferIntegrationMessageId event Nothing (intakeFor "audit"))
        (firstReplay, secondReplay) `shouldBe` (Right (Right InboxDuplicate), Right (Right InboxDuplicate))
        readIORef calls `shouldReturn` 2
        Right rows <- Store.runStoreIO storeHandle (listInbox "delivery-scoped-source")
        Set.fromList (fmap (^. #dedupeKey) rows)
          `shouldBe` Set.fromList
            [ event ^. #messageId,
              delegatedNoOpReceiptKey (deliveryMarker "reputation" event target),
              delegatedNoOpReceiptKey (deliveryMarker "audit" event target)
            ]

      it "reports a receipt lost to a vanished conflict and keeps the table mapping" $ \(storeHandle, StoreRunner runner) -> do
        now <- getCurrentTime
        let target = "delivery-vanished-1"
            event = sampleIntegrationEnvelope & #messageId .~ "late-failure-vanished" & #source .~ "delivery-vanished-source"
            key = delegatedNoOpReceiptKey (deliveryMarker "reputation" event target)
            attempt =
              runDeliveryAdapter deliveryNoOpDomainHandler PersistFullEnvelope (pure ()) "reputation" (event ^. #messageId) event target (RecordDelivered 2)
            sql = Store.runStoreIO storeHandle . Store.runTransaction . Tx.sql . TE.encodeUtf8
        deliver runner target
        -- A BEFORE INSERT trigger returning NULL makes the insert report no row
        -- and the following lookup find none: the two observations of a
        -- conflict whose row a concurrent retention pass deleted.
        Right () <-
          sql $
            Text.unlines
              [ "CREATE FUNCTION keiro_test_drop_inbox_insert() RETURNS trigger LANGUAGE plpgsql AS $fn$ BEGIN RETURN NULL; END $fn$;",
                "CREATE TRIGGER keiro_test_drop_inbox_insert BEFORE INSERT ON keiro.keiro_inbox FOR EACH ROW",
                "  WHEN (NEW.dedupe_key = '" <> key <> "') EXECUTE FUNCTION keiro_test_drop_inbox_insert();"
              ]
        lost <- runner attempt
        lost `shouldBe` Right (Left (DelegatedNoOpReceiptLost (StreamName target)))
        Right historical <-
          Store.runStoreIO storeHandle $
            Store.runTransaction (tryInsertCompletedTx PersistFullEnvelope (event ^. #source) key event Nothing now)
        historical `shouldBe` Right ()
        Right noRows <- Store.runStoreIO storeHandle (listInbox "delivery-vanished-source")
        noRows `shouldBe` []
        Right () <- sql "DROP TRIGGER keiro_test_drop_inbox_insert ON keiro.keiro_inbox;"
        replay <- runner attempt
        replay `shouldSatisfy` \case
          Right (Right (DelegatedFresh (DelegatedDomainNoOp {}))) -> True
          _ -> False
        Right rows <- Store.runStoreIO storeHandle (listInbox "delivery-vanished-source")
        fmap (^. #dedupeKey) rows `shouldBe` [key]

      it "wraps a zero-event accepted callback and an unconfirmed command error without a receipt" $ \(storeHandle, StoreRunner runner) -> do
        let targetName = StreamName "delivery-errors-1"
            target = stream "delivery-errors-1" :: Stream DeliveryEventStream
            event = sampleIntegrationEnvelope & #messageId .~ "delivery-errors" & #source .~ "delivery-errors-source"
            receipt = deliveryReceipt PersistFullEnvelope "reputation" (event ^. #messageId) event
            zeroResult = CommandResult {target, streamVersion = StreamVersion 0, globalPosition = Nothing, eventsAppended = 0}
            foreignId = EventId sampleUuid2
        zero <-
          runner $
            delegatedDomainCommand receipt defaultRunCommandOptions targetName $ \_ ->
              pure (Right (DomainCommandOutcome {decision = DomainAccepted (CounterAdded 1 :| []), result = zeroResult} :: DomainCommandOutcome DeliveryEventStream CounterEvent Text Text))
        zero `shouldBe` Right (Left (DelegatedDomainCommandError (DelegatedCommandWithoutReceipt targetName)))
        failed <-
          runner $
            delegatedDomainCommand receipt defaultRunCommandOptions targetName $ \_ ->
              pure (Left (StoreFailed (Store.DuplicateEvent (Just foreignId))) :: Either CommandError (DomainCommandOutcome DeliveryEventStream CounterEvent Text Text))
        failed
          `shouldBe` Right (Left (DelegatedDomainCommandError (DelegatedCommandFailed targetName (StoreFailed (Store.DuplicateEvent (Just foreignId))))))
        Right rows <- Store.runStoreIO storeHandle (listInbox "delivery-errors-source")
        rows `shouldBe` []

    around (withFreshResourceStoresSameDatabase fixture) $ do
      let raceEvent name = sampleIntegrationEnvelope & #messageId .~ name & #source .~ "delivery-race-source"
          runIntake runner handler event = runner (runInboxDelegated Nothing PreferIntegrationMessageId event Nothing handler)
          competingMarker classify = \((storeA, StoreRunner runnerA), (_, StoreRunner runnerB)) -> do
            inside <- newEmptyMVar
            go <- newEmptyMVar
            doneA <- newEmptyMVar
            let target = "delivery-race-marker"
                event = raceEvent "race-marker"
                pauseA = putMVar inside () >> takeMVar go
            _ <-
              forkIO $
                try @SomeException (runIntake runnerA (deliveryIntake classify pauseA "reputation" target (RecordDelivered 1)) event)
                  >>= putMVar doneA
            -- A has passed preflight and the receipt lookup and is paused in
            -- its callback. B handles the same delivery and appends the marker.
            awaitMVar "A inside its callback" inside
            b <- runIntake runnerB (deliveryIntake classify (pure ()) "reputation" target (RecordDelivered 1)) event
            b `shouldSatisfy` isAcceptedProcessed
            putMVar go ()
            a <- awaitMVar "A to finish" doneA
            case a of
              Right result -> result `shouldBe` Right (Right InboxDuplicate)
              Left err -> expectationFailure ("A failed: " <> show err)
            streamLength storeA target `shouldReturn` 1
            Right rows <- Store.runStoreIO storeA (listInbox "delivery-race-source")
            rows `shouldBe` []

      it "lets a competing marker win over the no-op its append caused" $
        competingMarker deliveryNoOpDomainHandler

      it "lets a competing marker win over the rejection its append caused" $
        competingMarker deliveryRejectingDomainHandler

      it "converges two concurrent no-op deliveries past preflight to one receipt" $ \((storeA, StoreRunner runnerA), (_, StoreRunner runnerB)) -> do
        arrivals <- newMVar (0 :: Int)
        release <- newEmptyMVar
        doneA <- newEmptyMVar
        doneB <- newEmptyMVar
        let target = "delivery-race-noop"
            event = raceEvent "race-noop"
            awaitPeer = do
              arrived <- modifyMVar arrivals (\count -> pure (count + 1, count + 1))
              when (arrived == 2) (putMVar release ())
              readMVar release
            runOne runner done =
              try @SomeException (runIntake runner (deliveryIntake deliveryNoOpDomainHandler awaitPeer "reputation" target (RecordDelivered 2)) event)
                >>= putMVar done
        deliver runnerA target
        _ <- forkIO (runOne runnerA doneA)
        _ <- forkIO (runOne runnerB doneB)
        outcomes <- traverse (awaitMVar "a no-op delivery") [doneA, doneB]
        let fresh = Prelude.length [() | Right result <- outcomes, isNoOpProcessed result]
            duplicates = Prelude.length [() | Right (Right (Right InboxDuplicate)) <- outcomes]
        (fresh, duplicates) `shouldBe` (1, 1)
        streamLength storeA target `shouldReturn` 1
        Right rows <- Store.runStoreIO storeA (listInbox "delivery-race-source")
        fmap (\row -> (row ^. #dedupeKey, row ^. #status)) rows
          `shouldBe` [(delegatedNoOpReceiptKey (deliveryMarker "reputation" event target), InboxCompleted)]

    it "needs SELECT for marker misses and INSERT for no-op receipts" $
      withFreshDatabase fixture $ \connStr -> do
        let settings = Store.defaultConnectionSettings connStr
            restrictedSettings = settings & #connString %~ (<> " user=delegated_inbox_select_only")
            target = "delivery-access-1"
            event = sampleIntegrationEnvelope & #messageId .~ "late-failure-access" & #source .~ "delivery-access-source"
            intake =
              runInboxDelegated Nothing PreferIntegrationMessageId event Nothing $
                deliveryIntake deliveryNoOpDomainHandler (pure ()) "reputation" target (RecordDelivered 2)
        Store.withStore settings $ \admin -> do
          prepareDelegatedSelectOnlyInboxRole admin
          Right (Right DomainCommandOutcome {decision = DomainAccepted _}) <-
            Store.runStoreIO admin (runDomainCommand defaultRunCommandOptions deliveryNoOpDomainHandler (stream target) (RecordDelivered 1))
          Store.withStore restrictedSettings $ \restricted -> do
            denied <- Store.runStoreIO restricted intake
            denied `shouldSatisfy` \case
              Left _ -> True
              Right _ -> False
            Right noRows <- Store.runStoreIO admin (listInbox "delivery-access-source")
            noRows `shouldBe` []
            Right () <-
              Store.runStoreIO admin (Store.runTransaction (Tx.sql "GRANT INSERT ON TABLE keiro.keiro_inbox TO delegated_inbox_select_only;"))
            granted <- Store.runStoreIO restricted intake
            granted `shouldSatisfy` isNoOpProcessed
            Right rows <- Store.runStoreIO admin (listInbox "delivery-access-source")
            fmap (^. #status) rows `shouldBe` [InboxCompleted]

  describe "Keiro.Inbox" $ around (withFreshStore fixture) $ do
    it "Page: listInboxPage pages in dedupe-key order and equals the Haskell filter over listInbox" $ \storeHandle -> do
      Right () <-
        Store.runStoreIO storeHandle . Store.runTransaction . Tx.sql $
          """
          INSERT INTO keiro.keiro_inbox (source, dedupe_key, content_type, payload_bytes, status, received_at)
          SELECT source, 'key-' || lpad(((i * 7) % 31)::text, 2, '0'), 'application/json', '\\x7b7d'::bytea,
                 (ARRAY['processing', 'completed', 'failed'])[1 + i % 3],
                 now() - make_interval(secs => i)
          FROM generate_series(1, 32) AS i,
               LATERAL (SELECT CASE WHEN i > 30 THEN 'paging-other' ELSE 'paging' END AS source) AS shape
          """
      Right received <- Store.runStoreIO storeHandle (listInbox "paging")
      length received `shouldBe` 30
      let keys :: [InboxRow] -> [Text]
          keys = map (^. #dedupeKey)
          everything = sortOn (^. #dedupeKey) received
          expected cursor status limit =
            take limit
              . filter (\row -> maybe True (\expectedStatus -> row ^. #status == expectedStatus) status)
              . filter (\row -> maybe True (\lastSeen -> row ^. #dedupeKey > lastSeen) cursor)
              $ everything
      forM_ [Nothing, Just "key-10", Just "key-99"] $ \cursor ->
        forM_ [Nothing, Just InboxProcessing, Just InboxCompleted, Just InboxFailed] $ \status ->
          forM_ [1, 4, 100] $ \limit -> do
            Right page <- Store.runStoreIO storeHandle (listInboxPage (InboxPage "paging" cursor status limit))
            keys page `shouldBe` keys (expected cursor status limit)
      let walk cursor seen = do
            Right page <- Store.runStoreIO storeHandle (listInboxPage (InboxPage "paging" cursor Nothing 4))
            case reverse page of
              [] -> pure (reverse seen)
              lastRow : _ -> walk (Just (lastRow ^. #dedupeKey)) (reverse page <> seen)
      walked <- walk Nothing []
      keys walked `shouldBe` keys everything

    it "runs the handler once and records the row as completed" $ \storeHandle -> do
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction (Tx.sql "CREATE TABLE IF NOT EXISTS inbox_test_counter (message_id TEXT PRIMARY KEY)")
      let event =
            sampleIntegrationEnvelope
              & #messageId
              .~ "inbox-msg-1"
              & #source
              .~ "ordering"
          handler ev =
            Tx.statement (ev ^. #messageId) inboxTestCounterInsertStmt
      Right result1 <-
        Store.runStoreIO storeHandle $
          runInboxTransaction Nothing PreferIntegrationMessageId event Nothing handler
      case result1 of
        Right (InboxProcessed ()) -> pure ()
        other -> expectationFailure ("expected InboxProcessed, got " <> show other)
      Right rowCount1 <-
        Store.runStoreIO storeHandle $
          Store.runTransaction (Tx.statement () inboxTestCounterCountStmt)
      rowCount1 `shouldBe` 1
      Right (Just inboxRow) <- Store.runStoreIO storeHandle (lookupInbox "ordering" "inbox-msg-1")
      inboxRow ^. #status `shouldBe` InboxCompleted
      inboxRow ^. #completedAt `shouldSatisfy` isJust

    it "treats a redelivery with the same messageId as a duplicate" $ \storeHandle -> do
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction (Tx.sql "CREATE TABLE IF NOT EXISTS inbox_test_counter (message_id TEXT PRIMARY KEY)")
      let event =
            sampleIntegrationEnvelope
              & #messageId
              .~ "inbox-msg-dup"
              & #source
              .~ "ordering"
          handler ev = Tx.statement (ev ^. #messageId) inboxTestCounterInsertStmt
      Right (Right (InboxProcessed ())) <-
        Store.runStoreIO storeHandle $
          runInboxTransaction Nothing PreferIntegrationMessageId event Nothing handler
      Right result2 <-
        Store.runStoreIO storeHandle $
          runInboxTransaction Nothing PreferIntegrationMessageId event Nothing handler
      result2 `shouldBe` Right InboxDuplicate
      Right rowCount <-
        Store.runStoreIO storeHandle $
          Store.runTransaction (Tx.statement () inboxTestCounterCountStmt)
      rowCount `shouldBe` 1

    it "records inbox counters and samples backlog separately under the in-memory exporter" $ \storeHandle -> do
      (exporter, metricsRef) <- inMemoryMetricExporter
      (provider, _env) <-
        createMeterProvider
          emptyMaterializedResources
          defaultSdkMeterProviderOptions {metricExporter = Just exporter}
      meter <- getMeter provider Telemetry.keiroInstrumentationLibrary
      keiroMetrics <- Telemetry.newKeiroMetrics meter
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction (Tx.sql "CREATE TABLE IF NOT EXISTS inbox_test_counter (message_id TEXT PRIMARY KEY)")
      let event = sampleIntegrationEnvelope & #messageId .~ "inbox-metrics-dup" & #source .~ "ordering"
          handler ev = Tx.statement (ev ^. #messageId) inboxTestCounterInsertStmt
      -- First delivery runs the handler: processed.
      Right (Right (InboxProcessed ())) <-
        Store.runStoreIO storeHandle $
          runInboxTransaction (Just keiroMetrics) PreferIntegrationMessageId event Nothing handler
      -- Second delivery of the same (source, message_id): duplicate.
      Right result2 <-
        Store.runStoreIO storeHandle $
          runInboxTransaction (Just keiroMetrics) PreferIntegrationMessageId event Nothing handler
      result2 `shouldBe` Right InboxDuplicate
      _ <- forceFlushMeterProvider provider Nothing
      exported <- readIORef metricsRef
      let scalars = flattenScalarPoints exported
      lookup "keiro.inbox.processed" scalars `shouldBe` Just (IntNumber 1)
      lookup "keiro.inbox.duplicates" scalars `shouldBe` Just (IntNumber 1)
      lookup "keiro.inbox.backlog" scalars `shouldBe` Nothing
      Store.runStoreIO storeHandle (sampleInboxBacklog (Just keiroMetrics)) `shouldReturn` Right ()
      _ <- forceFlushMeterProvider provider Nothing
      sampled <- readIORef metricsRef
      let sampledScalars = flattenScalarPoints sampled
      lookup "keiro.inbox.backlog" sampledScalars `shouldBe` Just (IntNumber 0)
      -- The handler ran exactly once (the duplicate path does not re-run it).
      Right rowCount <-
        Store.runStoreIO storeHandle $
          Store.runTransaction (Tx.statement () inboxTestCounterCountStmt)
      rowCount `shouldBe` 1

    it "deduplicates via PreferSourceEventIdentity even when messageId differs" $ \storeHandle -> do
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction (Tx.sql "CREATE TABLE IF NOT EXISTS inbox_test_counter (message_id TEXT PRIMARY KEY)")
      let shared = sampleIntegrationEnvelope & #source .~ "ordering"
          first = shared & #messageId .~ "republish-1"
          second = shared & #messageId .~ "republish-2"
          handler ev = Tx.statement (ev ^. #messageId) inboxTestCounterInsertStmt
      Right (Right (InboxProcessed ())) <-
        Store.runStoreIO storeHandle $
          runInboxTransaction Nothing PreferSourceEventIdentity first Nothing handler
      Right result2 <-
        Store.runStoreIO storeHandle $
          runInboxTransaction Nothing PreferSourceEventIdentity second Nothing handler
      result2 `shouldBe` Right InboxDuplicate

    it "uses KafkaDeliveryIdentity when supplied" $ \storeHandle -> do
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction (Tx.sql "CREATE TABLE IF NOT EXISTS inbox_test_counter (message_id TEXT PRIMARY KEY)")
      let event = sampleIntegrationEnvelope & #source .~ "ordering"
          kafka = KafkaDeliveryRef "billing.orders.v1" 0 17
          handler ev = Tx.statement (ev ^. #messageId) inboxTestCounterInsertStmt
      Right (Right (InboxProcessed ())) <-
        Store.runStoreIO storeHandle $
          runInboxTransaction Nothing KafkaDeliveryIdentity event (Just kafka) handler
      Right (Right InboxDuplicate) <-
        Store.runStoreIO storeHandle $
          runInboxTransaction Nothing KafkaDeliveryIdentity event (Just kafka) handler
      Right (Just row) <-
        Store.runStoreIO storeHandle $
          lookupInbox "ordering" "billing.orders.v1:0:17"
      row ^. #status `shouldBe` InboxCompleted

    it "reports DedupePolicyUnsatisfied when the envelope lacks the required field" $ \storeHandle -> do
      let event =
            sampleIntegrationEnvelope
              & #source
              .~ "ordering"
              & #sourceEventId
              .~ Nothing
              & #sourceGlobalPosition
              .~ Nothing
      Right result <-
        Store.runStoreIO storeHandle $
          runInboxTransaction Nothing PreferSourceEventIdentity event Nothing (\_ -> pure ())
      result `shouldBe` Left (DedupePolicyUnsatisfied PreferSourceEventIdentity)

    it "leaves no inbox row when the handler condemns the transaction" $ \storeHandle -> do
      let event =
            sampleIntegrationEnvelope
              & #messageId
              .~ "inbox-msg-rollback"
              & #source
              .~ "ordering"
          handler _ = do
            Tx.condemn
            pure ()
      _ <-
        Store.runStoreIO storeHandle $
          runInboxTransaction Nothing PreferIntegrationMessageId event Nothing handler
      Right row <- Store.runStoreIO storeHandle (lookupInbox "ordering" "inbox-msg-rollback")
      row `shouldBe` Nothing

    it "leaves no inbox row when the plain handler throws" $ \storeHandle -> do
      let event =
            sampleIntegrationEnvelope
              & #messageId
              .~ "inbox-msg-throw-plain"
              & #source
              .~ "ordering"
          handler _ = (pure $! error "plain inbox handler failed") :: Tx.Transaction ()
      thrown <-
        try $
          Store.runStoreIO storeHandle $
            runInboxTransaction Nothing PreferIntegrationMessageId event Nothing handler
      case thrown of
        Left (_ :: SomeException) -> pure ()
        Right other -> expectationFailure ("expected handler exception, got " <> show (void other))
      Right row <- Store.runStoreIO storeHandle (lookupInbox "ordering" "inbox-msg-throw-plain")
      row `shouldBe` Nothing

    it "exports markFailedTx from the public inbox module and preserves explicit failure marks" $ \storeHandle -> do
      let event =
            sampleIntegrationEnvelope
              & #messageId
              .~ "inbox-msg-public-failed"
              & #source
              .~ "ordering"
          handler _ = do
            markFailedTx "ordering" "inbox-msg-public-failed" "operator failed" (event ^. #occurredAt)
            pure ()
      Right (Right (InboxProcessed ())) <-
        Store.runStoreIO storeHandle $
          runInboxTransaction Nothing PreferIntegrationMessageId event Nothing handler
      Right (Just row) <- Store.runStoreIO storeHandle (lookupInbox "ordering" "inbox-msg-public-failed")
      row ^. #status `shouldBe` InboxFailed
      row ^. #lastError `shouldBe` Just "operator failed"

    it "a throwing handler records a failed attempt instead of looping" $ \storeHandle -> do
      let event =
            sampleIntegrationEnvelope
              & #messageId
              .~ "inbox-msg-poison-1"
              & #source
              .~ "ordering"
          handler _ = (pure $! error "inbox exploded") :: Tx.Transaction ()
      Right result <-
        Store.runStoreIO storeHandle $
          runInboxTransactionWithRetries Nothing 3 PreferIntegrationMessageId event Nothing handler
      case result of
        Right (InboxHandlerFailed err attempts) -> do
          Text.isInfixOf "inbox exploded" err `shouldBe` True
          attempts `shouldBe` 1
        other -> expectationFailure ("expected InboxHandlerFailed, got " <> show other)
      Right (Just row) <- Store.runStoreIO storeHandle (lookupInbox "ordering" "inbox-msg-poison-1")
      row ^. #status `shouldBe` InboxFailed
      row ^. #attemptCount `shouldBe` 1
      row ^. #lastError `shouldSatisfy` maybe False (Text.isInfixOf "inbox exploded")

    it "a transient poison message succeeds on retry" $ \storeHandle -> do
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction (Tx.sql "CREATE TABLE IF NOT EXISTS inbox_test_counter (message_id TEXT PRIMARY KEY)")
      let event =
            sampleIntegrationEnvelope
              & #messageId
              .~ "inbox-msg-poison-transient"
              & #source
              .~ "ordering"
          failOnce _ = (pure $! error "temporary inbox failure") :: Tx.Transaction ()
          succeeding ev = Tx.statement (ev ^. #messageId) inboxTestCounterInsertStmt
      Right result1 <-
        Store.runStoreIO storeHandle $
          runInboxTransactionWithRetries Nothing 3 PreferIntegrationMessageId event Nothing failOnce
      case result1 of
        Right (InboxHandlerFailed _ 1) -> pure ()
        other -> expectationFailure ("expected first failed attempt, got " <> show other)
      Right result2 <-
        Store.runStoreIO storeHandle $
          runInboxTransactionWithRetries Nothing 3 PreferIntegrationMessageId event Nothing succeeding
      result2 `shouldBe` Right (InboxProcessed ())
      Right (Just row) <- Store.runStoreIO storeHandle (lookupInbox "ordering" "inbox-msg-poison-transient")
      row ^. #status `shouldBe` InboxCompleted
      row ^. #attemptCount `shouldBe` 1
      Right rowCount <-
        Store.runStoreIO storeHandle $
          Store.runTransaction (Tx.statement () inboxTestCounterCountStmt)
      rowCount `shouldBe` 1

    it "an unrecoverable message dead-letters at the ceiling" $ \storeHandle -> do
      let event =
            sampleIntegrationEnvelope
              & #messageId
              .~ "inbox-msg-poison-dead"
              & #source
              .~ "ordering"
          handler _ = (pure $! error "always broken") :: Tx.Transaction ()
      Right result1 <-
        Store.runStoreIO storeHandle $
          runInboxTransactionWithRetries Nothing 2 PreferIntegrationMessageId event Nothing handler
      Right result2 <-
        Store.runStoreIO storeHandle $
          runInboxTransactionWithRetries Nothing 2 PreferIntegrationMessageId event Nothing handler
      Right result3 <-
        Store.runStoreIO storeHandle $
          runInboxTransactionWithRetries Nothing 2 PreferIntegrationMessageId event Nothing handler
      case (result1, result2, result3) of
        ( Right (InboxHandlerFailed _ 1),
          Right (InboxHandlerFailed _ 2),
          Right (InboxPreviouslyFailed _)
          ) -> pure ()
        other -> expectationFailure ("unexpected poison lifecycle: " <> show other)
      Right (Just row) <- Store.runStoreIO storeHandle (lookupInbox "ordering" "inbox-msg-poison-dead")
      row ^. #status `shouldBe` InboxFailed
      row ^. #attemptCount `shouldBe` 2

    it "processes a batch of distinct messages in one transaction" $ \storeHandle -> do
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction (Tx.sql "CREATE TABLE IF NOT EXISTS inbox_test_counter (message_id TEXT PRIMARY KEY)")
      let events =
            [ sampleIntegrationEnvelope
                & #messageId
                .~ ("inbox-batch-msg-" <> Text.pack (show n))
                & #source
                .~ "batch-ordering"
            | n <- [1 .. 50 :: Int]
            ]
          handler ev = Tx.statement (ev ^. #messageId) inboxTestCounterInsertStmt
      Right results <-
        Store.runStoreIO storeHandle $
          runInboxTransactionBatch Nothing 3 PreferIntegrationMessageId PersistFullEnvelope ((,Nothing) <$> events) handler
      results `shouldBe` replicate 50 (Right (InboxProcessed ()))
      Right rowCount <-
        Store.runStoreIO storeHandle $
          Store.runTransaction (Tx.statement () inboxTestCounterCountStmt)
      rowCount `shouldBe` 50
      Right inboxRows <- Store.runStoreIO storeHandle (listInbox "batch-ordering")
      length inboxRows `shouldBe` 50
      all ((== InboxCompleted) . (^. #status)) inboxRows `shouldBe` True

    it "deduplicates repeated messages within one batch" $ \storeHandle -> do
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction (Tx.sql "CREATE TABLE IF NOT EXISTS inbox_test_counter (message_id TEXT PRIMARY KEY)")
      let event =
            sampleIntegrationEnvelope
              & #messageId
              .~ "inbox-batch-dup"
              & #source
              .~ "batch-ordering"
          handler ev = Tx.statement (ev ^. #messageId) inboxTestCounterInsertStmt
      Right results <-
        Store.runStoreIO storeHandle $
          runInboxTransactionBatch Nothing 3 PreferIntegrationMessageId PersistFullEnvelope [(event, Nothing), (event, Nothing)] handler
      results `shouldBe` [Right (InboxProcessed ()), Right InboxDuplicate]
      Right rowCount <-
        Store.runStoreIO storeHandle $
          Store.runTransaction (Tx.statement () inboxTestCounterCountStmt)
      rowCount `shouldBe` 1

    it "falls back per message when one batch handler throws" $ \storeHandle -> do
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction (Tx.sql "CREATE TABLE IF NOT EXISTS inbox_test_counter (message_id TEXT PRIMARY KEY)")
      let events =
            [ sampleIntegrationEnvelope
                & #messageId
                .~ ("inbox-batch-poison-" <> Text.pack (show n))
                & #source
                .~ "batch-ordering"
            | n <- [1 .. 5 :: Int]
            ]
          handler ev
            | ev ^. #messageId == "inbox-batch-poison-3" =
                (pure $! error "batch poison") :: Tx.Transaction ()
            | otherwise =
                Tx.statement (ev ^. #messageId) inboxTestCounterInsertStmt
      Right results <-
        Store.runStoreIO storeHandle $
          runInboxTransactionBatch Nothing 3 PreferIntegrationMessageId PersistFullEnvelope ((,Nothing) <$> events) handler
      case results of
        [ Right (InboxProcessed ()),
          Right (InboxProcessed ()),
          Right (InboxHandlerFailed err 1),
          Right (InboxProcessed ()),
          Right (InboxProcessed ())
          ] ->
            Text.isInfixOf "batch poison" err `shouldBe` True
        other -> expectationFailure ("unexpected batch fallback results: " <> show other)
      Right rowCount <-
        Store.runStoreIO storeHandle $
          Store.runTransaction (Tx.statement () inboxTestCounterCountStmt)
      rowCount `shouldBe` 4
      Right (Just row) <- Store.runStoreIO storeHandle (lookupInbox "batch-ordering" "inbox-batch-poison-3")
      row ^. #status `shouldBe` InboxFailed
      row ^. #attemptCount `shouldBe` 1
      row ^. #lastError `shouldSatisfy` maybe False (Text.isInfixOf "batch poison")

    it "reports duplicates across batch calls" $ \storeHandle -> do
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction (Tx.sql "CREATE TABLE IF NOT EXISTS inbox_test_counter (message_id TEXT PRIMARY KEY)")
      let event =
            sampleIntegrationEnvelope
              & #messageId
              .~ "inbox-batch-existing-dup"
              & #source
              .~ "batch-ordering"
          handler ev = Tx.statement (ev ^. #messageId) inboxTestCounterInsertStmt
      Right first <-
        Store.runStoreIO storeHandle $
          runInboxTransactionBatch Nothing 3 PreferIntegrationMessageId PersistFullEnvelope [(event, Nothing)] handler
      first `shouldBe` [Right (InboxProcessed ())]
      Right second <-
        Store.runStoreIO storeHandle $
          runInboxTransactionBatch Nothing 3 PreferIntegrationMessageId PersistFullEnvelope [(event, Nothing)] handler
      second `shouldBe` [Right InboxDuplicate]
      Right rowCount <-
        Store.runStoreIO storeHandle $
          Store.runTransaction (Tx.statement () inboxTestCounterCountStmt)
      rowCount `shouldBe` 1

    it "falls back per message when one batch handler condemns the transaction" $ \storeHandle -> do
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction (Tx.sql "CREATE TABLE IF NOT EXISTS inbox_test_counter (message_id TEXT PRIMARY KEY)")
      let events =
            [ sampleIntegrationEnvelope
                & #messageId
                .~ ("inbox-batch-condemn-" <> Text.pack (show n))
                & #source
                .~ "batch-ordering"
            | n <- [1 .. 3 :: Int]
            ]
          handler ev
            | ev ^. #messageId == "inbox-batch-condemn-2" = Tx.condemn
            | otherwise = Tx.statement (ev ^. #messageId) inboxTestCounterInsertStmt
      Right results <-
        Store.runStoreIO storeHandle $
          runInboxTransactionBatch Nothing 3 PreferIntegrationMessageId PersistFullEnvelope ((,Nothing) <$> events) handler
      -- The condemned single-message retry reports processed by the
      -- documented single-path contract; what matters is that the
      -- innocent batch mates actually committed.
      results `shouldBe` replicate 3 (Right (InboxProcessed ()))
      Right rowCount <-
        Store.runStoreIO storeHandle $
          Store.runTransaction (Tx.statement () inboxTestCounterCountStmt)
      rowCount `shouldBe` 2
      Right (Just mate1) <- Store.runStoreIO storeHandle (lookupInbox "batch-ordering" "inbox-batch-condemn-1")
      Right (Just mate3) <- Store.runStoreIO storeHandle (lookupInbox "batch-ordering" "inbox-batch-condemn-3")
      mate1 ^. #status `shouldBe` InboxCompleted
      mate3 ^. #status `shouldBe` InboxCompleted
      Right condemned <- Store.runStoreIO storeHandle (lookupInbox "batch-ordering" "inbox-batch-condemn-2")
      condemned `shouldBe` Nothing

    it "classifies a legacy processing row as InboxInProgress without running the handler" $ \storeHandle -> do
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction (Tx.sql "CREATE TABLE IF NOT EXISTS inbox_test_counter (message_id TEXT PRIMARY KEY)")
      let event =
            sampleIntegrationEnvelope
              & #messageId
              .~ "inbox-legacy-processing"
              & #source
              .~ "ordering"
          handler ev = Tx.statement (ev ^. #messageId) inboxTestCounterInsertStmt
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $
            Tx.sql "INSERT INTO keiro.keiro_inbox (source, dedupe_key, content_type, payload_bytes, status) VALUES ('ordering', 'inbox-legacy-processing', 'application/json', ''::bytea, 'processing')"
      Right result <-
        Store.runStoreIO storeHandle $
          runInboxTransaction Nothing PreferIntegrationMessageId event Nothing handler
      result `shouldBe` Right InboxInProgress
      Right rowCount <-
        Store.runStoreIO storeHandle $
          Store.runTransaction (Tx.statement () inboxTestCounterCountStmt)
      rowCount `shouldBe` 0
      Right (Just row) <- Store.runStoreIO storeHandle (lookupInbox "ordering" "inbox-legacy-processing")
      row ^. #status `shouldBe` InboxProcessing

    it "runs the handler once when two workers race the same dedupe key" $ \storeHandle -> do
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction (Tx.sql "CREATE TABLE IF NOT EXISTS inbox_test_counter (message_id TEXT PRIMARY KEY)")
      let event =
            sampleIntegrationEnvelope
              & #messageId
              .~ "inbox-race-dup"
              & #source
              .~ "ordering"
          slowHandler ev = do
            Tx.statement (ev ^. #messageId) inboxTestCounterInsertStmt
            Tx.sql "SELECT pg_sleep(1.5)"
          fastHandler ev = Tx.statement (ev ^. #messageId) inboxTestCounterInsertStmt
      firstDone <- newEmptyMVar
      _ <- forkIO $ do
        first <-
          Store.runStoreIO storeHandle $
            runInboxTransaction Nothing PreferIntegrationMessageId event Nothing slowHandler
        putMVar firstDone first
      -- Let the slow worker insert its uncommitted row, then race the
      -- same dedupe key: the second insert must block on the unique
      -- constraint until the first commits, then classify as duplicate.
      threadDelay 400000
      Right second <-
        Store.runStoreIO storeHandle $
          runInboxTransaction Nothing PreferIntegrationMessageId event Nothing fastHandler
      Right first <- takeMVar firstDone
      first `shouldBe` Right (InboxProcessed ())
      second `shouldBe` Right InboxDuplicate
      Right rowCount <-
        Store.runStoreIO storeHandle $
          Store.runTransaction (Tx.statement () inboxTestCounterCountStmt)
      rowCount `shouldBe` 1

    it "can persist only dedupe columns for successful rows" $ \storeHandle -> do
      let kafka = KafkaDeliveryRef "billing.orders.v1" 1 42
          event =
            sampleIntegrationEnvelope
              & #messageId
              .~ "inbox-slim-success"
              & #source
              .~ "ordering"
              & #payloadBytes
              .~ "full success payload"
              & #attributes
              ?~ object ["source" Aeson..= ("slim-test" :: Text)]
          handler _ = pure ()
      Right (Right (InboxProcessed ())) <-
        Store.runStoreIO storeHandle $
          runInboxTransactionWith Nothing PersistDedupeOnly PreferIntegrationMessageId event (Just kafka) handler
      Right (Just row) <- Store.runStoreIO storeHandle (lookupInbox "ordering" "inbox-slim-success")
      row ^. #event . #payloadBytes `shouldBe` ""
      row ^. #event . #attributes `shouldBe` Nothing
      row ^. #event . #traceContext `shouldBe` Nothing
      row ^. #event . #schemaReference `shouldBe` Nothing
      row ^. #event . #messageId `shouldBe` "inbox-slim-success"
      row ^. #event . #sourceEventId `shouldBe` event ^. #sourceEventId
      row ^. #event . #sourceGlobalPosition `shouldBe` event ^. #sourceGlobalPosition
      row ^. #event . #causationId `shouldBe` event ^. #causationId
      row ^. #event . #correlationId `shouldBe` event ^. #correlationId
      row ^. #event . #occurredAt `shouldBe` event ^. #occurredAt
      row ^. #kafka `shouldBe` Just kafka
      Right redelivery <-
        Store.runStoreIO storeHandle $
          runInboxTransactionWith Nothing PersistDedupeOnly PreferIntegrationMessageId event (Just kafka) handler
      redelivery `shouldBe` Right InboxDuplicate

    it "keeps full failed rows even when successful rows are dedupe-only" $ \storeHandle -> do
      let event =
            sampleIntegrationEnvelope
              & #messageId
              .~ "inbox-slim-failed"
              & #source
              .~ "ordering"
              & #payloadBytes
              .~ "full failed payload"
              & #attributes
              ?~ object ["source" Aeson..= ("failed-slim-test" :: Text)]
          handler _ = (pure $! error "slim failure") :: Tx.Transaction ()
      Right result <-
        Store.runStoreIO storeHandle $
          runInboxTransactionWithRetriesWith Nothing 3 PersistDedupeOnly PreferIntegrationMessageId event Nothing handler
      case result of
        Right (InboxHandlerFailed err 1) ->
          Text.isInfixOf "slim failure" err `shouldBe` True
        other -> expectationFailure ("expected InboxHandlerFailed, got " <> show other)
      Right (Just row) <- Store.runStoreIO storeHandle (lookupInbox "ordering" "inbox-slim-failed")
      row ^. #status `shouldBe` InboxFailed
      row ^. #event . #payloadBytes `shouldBe` event ^. #payloadBytes
      row ^. #event . #attributes `shouldBe` event ^. #attributes
      row ^. #event . #traceContext `shouldBe` event ^. #traceContext
      row ^. #event . #schemaReference `shouldBe` event ^. #schemaReference

    it "garbage-collects completed rows older than the retention window" $ \storeHandle -> do
      let event =
            sampleIntegrationEnvelope
              & #messageId
              .~ "inbox-msg-gc"
              & #source
              .~ "ordering"
          handler _ = pure ()
      Right (Right (InboxProcessed ())) <-
        Store.runStoreIO storeHandle $
          runInboxTransaction Nothing PreferIntegrationMessageId event Nothing handler
      -- Backdate the row so it falls outside the retention window.
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $
            Tx.sql
              "UPDATE keiro.keiro_inbox SET completed_at = now() - interval '40 days' WHERE message_id = 'inbox-msg-gc'"
      now <- getCurrentTime
      Right deleted <- Store.runStoreIO storeHandle (garbageCollectCompleted (nominalDays 30) now)
      deleted `shouldBe` 1
      Right rows <- Store.runStoreIO storeHandle (listInbox "ordering")
      rows `shouldBe` []

  describe "Keiro.Inbox.Kafka" $ do
    it "reconstructs an integration event from headers and payload" $ do
      let envelope = sampleIntegrationEnvelope
          headers = integrationHeaders envelope
          receivedAt = addUTCTime 60 (envelope ^. #occurredAt)
          record =
            InboxKafka.KafkaInboundRecord
              { topic = "billing.orders.v1",
                partition = 2,
                offset = 113,
                key = Just "order-123",
                payload = envelope ^. #payloadBytes,
                headers,
                receivedAt
              }
      case InboxKafka.integrationEventFromKafka record of
        Right (rebuilt, kafkaRef) -> do
          rebuilt ^. #messageId `shouldBe` envelope ^. #messageId
          rebuilt ^. #source `shouldBe` envelope ^. #source
          rebuilt ^. #destination `shouldBe` envelope ^. #destination
          rebuilt ^. #eventType `shouldBe` envelope ^. #eventType
          rebuilt ^. #schemaVersion `shouldBe` envelope ^. #schemaVersion
          rebuilt ^. #sourceEventId `shouldBe` envelope ^. #sourceEventId
          rebuilt ^. #sourceGlobalPosition `shouldBe` envelope ^. #sourceGlobalPosition
          rebuilt ^. #payloadBytes `shouldBe` envelope ^. #payloadBytes
          rebuilt ^. #occurredAt `shouldBe` envelope ^. #occurredAt
          rebuilt ^. #attributes `shouldBe` envelope ^. #attributes
          kafkaRef ^. #topic `shouldBe` "billing.orders.v1"
          kafkaRef ^. #partition `shouldBe` 2
          kafkaRef ^. #offset `shouldBe` 113
        Left err -> expectationFailure ("expected Right, got Left " <> show err)

    it "falls back to receivedAt when the occurredAt header is absent" $ do
      let envelope = sampleIntegrationEnvelope
          receivedAt = addUTCTime 60 (envelope ^. #occurredAt)
          headers = filter ((/= "keiro-occurred-at") . Prelude.fst) (integrationHeaders envelope)
          record =
            InboxKafka.KafkaInboundRecord
              { topic = "billing.orders.v1",
                partition = 2,
                offset = 113,
                key = Just "order-123",
                payload = envelope ^. #payloadBytes,
                headers,
                receivedAt
              }
      case InboxKafka.integrationEventFromKafka record of
        Right (rebuilt, _) -> rebuilt ^. #occurredAt `shouldBe` receivedAt
        Left err -> expectationFailure ("expected Right, got Left " <> show err)

    it "rejects malformed occurredAt headers" $ do
      let envelope = sampleIntegrationEnvelope
          headers = ("keiro-occurred-at", "not-a-time") : filter ((/= "keiro-occurred-at") . Prelude.fst) (integrationHeaders envelope)
          record =
            InboxKafka.KafkaInboundRecord
              { topic = "billing.orders.v1",
                partition = 2,
                offset = 113,
                key = Just "order-123",
                payload = envelope ^. #payloadBytes,
                headers,
                receivedAt = envelope ^. #occurredAt
              }
      InboxKafka.integrationEventFromKafka record
        `shouldBe` Left (InboxKafka.InvalidTimeHeader "keiro-occurred-at" "not-a-time")

    it "reports MissingHeader for an essential header" $ do
      let envelope = sampleIntegrationEnvelope
          headers = filter ((/= "keiro-message-id") . Prelude.fst) (integrationHeaders envelope)
          record =
            InboxKafka.KafkaInboundRecord
              { topic = "billing.orders.v1",
                partition = 0,
                offset = 0,
                key = Nothing,
                payload = envelope ^. #payloadBytes,
                headers,
                receivedAt = envelope ^. #occurredAt
              }
      InboxKafka.integrationEventFromKafka record
        `shouldBe` Left (InboxKafka.MissingHeader "keiro-message-id")

    it "withConsumerSpan parents and links the consumer to the W3C creation context" $ do
      (processor, spansRef) <- inMemoryListExporter
      provider <- createTracerProvider [processor] emptyTracerProviderOptions
      let tracer = makeTracer provider "keiro-test" tracerOptions
          -- Clear the baked-in TraceContext on the sample so the only
          -- `traceparent` on the wire comes from the active producer
          -- span (via `injectTraceContext`).
          envelope = sampleIntegrationEnvelope & #traceContext .~ Nothing
          producerRecord = OutboxKafka.integrationEventToKafkaRecord envelope
      producerHeadersText <-
        Telemetry.withProducerSpan (Just tracer) envelope producerRecord $ \_ -> do
          let baseHeaders =
                [(TE.decodeUtf8 n, TE.decodeUtf8 v) | (n, v) <- producerRecord ^. #headers]
          Telemetry.injectTraceContext baseHeaders
      -- Build the inbound record the consumer would receive and open the
      -- consumer span around a no-op body.
      now <- getCurrentTime
      let inbound =
            InboxKafka.KafkaInboundRecord
              { topic = envelope ^. #destination,
                partition = 7,
                offset = 42,
                key = envelope ^. #key,
                payload = envelope ^. #payloadBytes,
                headers = producerHeadersText,
                receivedAt = now
              }
      Telemetry.withConsumerSpan (Just tracer) (Just "billing-cg") inbound (Just envelope) $ \_ ->
        pure ()
      _ <- shutdownTracerProvider provider Nothing
      spans <- traverse captureSpan =<< readIORef spansRef
      length spans `shouldBe` 2
      let findByName needle = case [s | s <- spans, csName s == needle] of
            (s : _) -> s
            [] -> error ("no span captured with name=" <> Text.unpack needle)
          producerSp = findByName ("send " <> envelope ^. #destination)
          consumerSp = findByName ("process " <> envelope ^. #destination)
      -- Same trace id end-to-end (cross-process parenting).
      traceId (csContext producerSp) `shouldBe` traceId (csContext consumerSp)
      -- Consumer's parent is the producer span.
      case csParent consumerSp of
        Nothing -> expectationFailure "consumer span has no parent"
        Just parent -> do
          parentCtx <- getSpanContext parent
          spanId parentCtx `shouldBe` spanId (csContext producerSp)
      map (spanId . frozenLinkContext) (csLinks consumerSp) `shouldBe` [spanId (csContext producerSp)]
      -- Consumer span carries the expected attributes.
      show (csKind consumerSp) `shouldBe` "Consumer"
      textAttr (csAttributes consumerSp) "messaging.system" `shouldBe` Just "kafka"
      textAttr (csAttributes consumerSp) "messaging.operation.type" `shouldBe` Just "process"
      textAttr (csAttributes consumerSp) "messaging.destination.name"
        `shouldBe` Just (envelope ^. #destination)
      textAttr (csAttributes consumerSp) "messaging.destination.partition.id"
        `shouldBe` Just "7"
      textAttr (csAttributes consumerSp) "messaging.consumer.group.name"
        `shouldBe` Just "billing-cg"
      textAttr (csAttributes consumerSp) "messaging.message.id"
        `shouldBe` Just (envelope ^. #messageId)

  describe "Keiro cross-context Kafka integration" $ around (withFreshStores2 fixture) $ do
    it "publishes an Ordering integration event and runs the Billing handler exactly once across duplicate deliveries" $ \(ordering, billing) -> do
      Right () <-
        Store.runStoreIO billing $
          Store.runTransaction (Tx.sql "CREATE TABLE IF NOT EXISTS billing_received_orders (order_id TEXT PRIMARY KEY, quantity BIGINT NOT NULL)")
      topic <- newKafkaTopic
      -- Ordering side: enqueue an outbox row representing a published event.
      let orderingEvent = orderSubmittedEnvelope "order-aaa" 7 "msg-aaa"
          oid = OutboxId outboxUuid1
      Right () <-
        Store.runStoreIO ordering $
          Store.runTransaction (enqueueIntegrationEventTx oid orderingEvent)
      -- Run the publisher worker: push records to the in-process topic.
      Right pubSummary1 <-
        Store.runStoreIO ordering $
          publishClaimedOutbox (perRow (kafkaTopicPublish topic)) defaultPublishOptions Nothing
      pubSummary1 ^. #published `shouldBe` 1
      -- Billing side: consume from the topic.
      records1 <- drainKafkaTopic topic
      record1 <- case records1 of
        [r] -> pure r
        other -> expectationFailure ("expected 1 record, got " <> show (length other)) *> error "unreachable"
      Right consumed1 <-
        Store.runStoreIO billing $
          consumeAndApply record1 billingReactionHandler
      consumed1 `shouldBe` ConsumeApplied (InboxProcessed ())
      Right rowCount1 <-
        Store.runStoreIO billing $
          Store.runTransaction (Tx.statement () billingReceivedOrdersCountStmt)
      rowCount1 `shouldBe` 1

      -- Simulate Kafka redelivery: pretend the same Kafka record was
      -- delivered again at a different offset. The producer also retries
      -- (the outbox flips back to pending and the worker republishes).
      let redelivered = redeliverWithDifferentOffset record1
      Right consumed2 <-
        Store.runStoreIO billing $
          consumeAndApply redelivered billingReactionHandler
      consumed2 `shouldBe` ConsumeApplied InboxDuplicate
      Right rowCount2 <-
        Store.runStoreIO billing $
          Store.runTransaction (Tx.statement () billingReceivedOrdersCountStmt)
      rowCount2 `shouldBe` 1

    it "preserves per-partition ordering for two events sharing a Kafka key" $ \(ordering, billing) -> do
      Right () <-
        Store.runStoreIO billing $
          Store.runTransaction (Tx.sql "CREATE TABLE IF NOT EXISTS billing_received_orders (order_id TEXT PRIMARY KEY, quantity BIGINT NOT NULL)")
      Right () <-
        Store.runStoreIO billing $
          Store.runTransaction (Tx.sql "CREATE TABLE IF NOT EXISTS billing_event_log (seq BIGSERIAL PRIMARY KEY, source TEXT NOT NULL, event_type TEXT NOT NULL, order_id TEXT NOT NULL)")
      topic <- newKafkaTopic
      -- Two events for the same order key.
      let submittedEnv = orderSubmittedEnvelope "order-bbb" 4 "msg-bbb-1"
          cancelledEnv = orderCancelledEnvelope "order-bbb" "msg-bbb-2"
          submittedId = OutboxId outboxUuid1
          cancelledId = OutboxId outboxUuid2
      Right () <-
        Store.runStoreIO ordering $
          Store.runTransaction (enqueueIntegrationEventTx submittedId submittedEnv)
      Right () <-
        Store.runStoreIO ordering $
          Store.runTransaction (enqueueIntegrationEventTx cancelledId cancelledEnv)
      -- Run-claiming lets a same-key contiguous run drain in one pass.
      let drainOnce =
            publishClaimedOutbox
              (perRow (kafkaTopicPublish topic))
              (defaultPublishOptions & #backoff .~ ConstantBackoff 0)
              Nothing
      Right s1 <- Store.runStoreIO ordering drainOnce
      Right s2 <- Store.runStoreIO ordering drainOnce
      (s1 ^. #published) + (s2 ^. #published) `shouldBe` 2
      records <- drainKafkaTopic topic
      length records `shouldBe` 2
      -- Apply both records to billing in delivery order.
      for_ records $ \record -> do
        Right consumed <-
          Store.runStoreIO billing $
            consumeAndApply record (loggingReactionHandler "billing")
        case consumed of
          ConsumeApplied (InboxProcessed ()) -> pure ()
          other -> expectationFailure ("expected processed, got " <> show other)
      Right events <-
        Store.runStoreIO billing $
          Store.runTransaction (Tx.statement () billingEventLogStmt)
      events `shouldBe` [("OrderSubmitted", "order-bbb"), ("OrderCancelled", "order-bbb")]

    it "head-of-line blocks a same-key successor when the first send fails repeatedly until the first row reaches dead status" $ \(ordering, billing) -> do
      Right () <-
        Store.runStoreIO billing $
          Store.runTransaction (Tx.sql "CREATE TABLE IF NOT EXISTS billing_received_orders (order_id TEXT PRIMARY KEY, quantity BIGINT NOT NULL)")
      topic <- newKafkaTopic
      let submittedEnv = orderSubmittedEnvelope "order-ccc" 1 "msg-ccc-1"
          cancelledEnv = orderCancelledEnvelope "order-ccc" "msg-ccc-2"
          firstId = OutboxId outboxUuid1
          secondId = OutboxId outboxUuid2
      Right () <-
        Store.runStoreIO ordering $
          Store.runTransaction (enqueueIntegrationEventTx firstId submittedEnv)
      Right () <-
        Store.runStoreIO ordering $
          Store.runTransaction (enqueueIntegrationEventTx secondId cancelledEnv)
      -- Failing publish for the first row, success for any other.
      let publish row
            | row ^. #outboxId == firstId =
                pure (PublishFailed "simulated broker reject")
            | otherwise = do
                kafkaTopicAccept topic row
                pure PublishSucceeded
          deadOpts =
            defaultPublishOptions
              & #batchSize
              .~ 1
              & #backoff
              .~ ConstantBackoff 0
              & #maxAttempts
              .~ 2
      -- This test drives the pre-M3 sequential failure/dead-letter path
      -- with one-row batches. M3 adds suffix skipping for larger claimed
      -- same-key runs.
      -- First pass: the first row attempts once and fails; the second is
      -- outside the one-row claim window.
      Right pass1 <- Store.runStoreIO ordering (publishClaimedOutbox (perRow publish) deadOpts Nothing)
      pass1 ^. #retried `shouldBe` 1
      pass1 ^. #published `shouldBe` 0
      -- Second pass crosses maxAttempts and dead-letters the first row.
      Right pass2 <- Store.runStoreIO ordering (publishClaimedOutbox (perRow publish) deadOpts Nothing)
      pass2 ^. #dead `shouldBe` 1
      Right (Just firstRow) <- Store.runStoreIO ordering (lookupOutbox firstId)
      firstRow ^. #status `shouldBe` OutboxDead
      -- With the first row dead, the second becomes claimable and publishes.
      Right pass3 <- Store.runStoreIO ordering (publishClaimedOutbox (perRow publish) deadOpts Nothing)
      pass3 ^. #published `shouldBe` 1
      Right (Just secondRow) <- Store.runStoreIO ordering (lookupOutbox secondId)
      secondRow ^. #status `shouldBe` OutboxSent
      -- Billing only sees the second event.
      records <- drainKafkaTopic topic
      record <- case records of
        [r] -> pure r
        other -> expectationFailure ("expected 1 record, got " <> show (length other)) *> error "unreachable"
      Right consumed <-
        Store.runStoreIO billing $
          consumeAndApply record billingReactionHandler
      consumed `shouldBe` ConsumeApplied (InboxProcessed ())

  describe "Keiro.Integration.Event" $ do
    it "round-trips a JSON envelope through encode and decode" $ do
      let envelope = sampleIntegrationEnvelope
          payload = OrderSubmittedPayload "order-123" 5
          encoded = encodeJsonIntegrationEvent envelope payload
      decodeJsonIntegrationEvent encoded `shouldBe` Right payload

    it "preserves identity and routing through encode" $ do
      let envelope = sampleIntegrationEnvelope
          encoded = encodeJsonIntegrationEvent envelope (OrderSubmittedPayload "order-123" 5)
      encoded ^. #messageId `shouldBe` envelope ^. #messageId
      encoded ^. #source `shouldBe` "ordering"
      encoded ^. #destination `shouldBe` "billing.orders.v1"
      encoded ^. #key `shouldBe` Just "order-123"
      encoded ^. #eventType `shouldBe` "OrderSubmitted"
      encoded ^. #schemaVersion `shouldBe` 1
      encoded ^. #contentType `shouldBe` ApplicationJson

    it "emits the canonical wire headers" $ do
      let envelope = sampleIntegrationEnvelope
          headers = integrationHeaders envelope
      Prelude.lookup headerMessageId headers `shouldBe` Just (envelope ^. #messageId)
      Prelude.lookup headerSchemaVersion headers `shouldBe` Just "1"
      Prelude.lookup headerContentType headers `shouldBe` Just "application/json"
      Prelude.lookup headerSchemaSubject headers `shouldBe` Just "billing.orders.v1.OrderSubmitted"
      Prelude.lookup headerSourceEventId headers `shouldBe` Just "018f0f18-17aa-7000-8000-000000000003"
      Prelude.lookup headerSourceGlobalPosition headers `shouldBe` Just "42"
      Prelude.lookup headerTraceParent headers
        `shouldBe` Just "00-0af7651916cd43dd8448eb211c80319c-b7ad6b7169203331-01"

    it "preserves a different content type without claiming JSON" $ do
      let envelope =
            sampleIntegrationEnvelope
              & #contentType
              .~ OtherContentType "application/vnd.apache.avro.binary"
              & #payloadBytes
              .~ "\x00\x01\x02"
          headers = integrationHeaders envelope
      Prelude.lookup headerContentType headers
        `shouldBe` Just "application/vnd.apache.avro.binary"
      decodeJsonIntegrationEvent envelope
        `shouldBe` ( Left (IntegrationEvent.UnsupportedContentType "application/vnd.apache.avro.binary") ::
                       Either IntegrationEvent.IntegrationEventError OrderSubmittedPayload
                   )

    it "reports malformed JSON payloads as decode errors instead of throwing" $ do
      let envelope =
            sampleIntegrationEnvelope
              & #payloadBytes
              .~ "{not-json"
      case decodeJsonIntegrationEvent envelope :: Either IntegrationEvent.IntegrationEventError OrderSubmittedPayload of
        Left (IntegrationEvent.MalformedPayload _) -> pure ()
        other -> expectationFailure ("expected MalformedPayload, got " <> show other)

    it "reports a JSON value that does not satisfy the target type as DecodeFailed" $ do
      let envelope =
            sampleIntegrationEnvelope
              & #payloadBytes
              .~ "{\"orderId\":\"order-123\"}"
      case decodeJsonIntegrationEvent envelope :: Either IntegrationEvent.IntegrationEventError OrderSubmittedPayload of
        Left (IntegrationEvent.DecodeFailed _) -> pure ()
        other -> expectationFailure ("expected DecodeFailed, got " <> show other)

    it "parses content-type headers back to the canonical type" $ do
      parseContentType "application/json" `shouldBe` ApplicationJson
      parseContentType "Application/JSON" `shouldBe` ApplicationJson
      parseContentType "application/json; charset=utf-8" `shouldBe` ApplicationJson
      parseContentType "APPLICATION/JSON ; CHARSET=UTF-8" `shouldBe` ApplicationJson
      parseContentType "application/vnd.apache.avro.binary"
        `shouldBe` OtherContentType "application/vnd.apache.avro.binary"

    it "preserves the payload bytes through integrationPayload" $ do
      let envelope = sampleIntegrationEnvelope
          encoded = encodeJsonIntegrationEvent envelope (OrderSubmittedPayload "order-123" 5)
      integrationPayload encoded `shouldBe` (encoded ^. #payloadBytes)

  describe "Keiro.Telemetry" $ do
    it "is a pass-through under a noop (Nothing) tracer" $ do
      counter <- newIORef (0 :: Int)
      let envelope = sampleIntegrationEnvelope
          record = OutboxKafka.integrationEventToKafkaRecord envelope
      result <-
        Telemetry.withProducerSpan Nothing envelope record $ \mSpan -> do
          atomicModifyIORef' counter (\n -> (n + 1, ()))
          pure (mSpan, "ok" :: Text)
      callsAfter <- readIORef counter
      callsAfter `shouldBe` (1 :: Int)
      snd result `shouldBe` "ok"
      fst result `shouldSatisfy` isNothing

    it "does not inspect batch rows without a tracer" $ do
      Telemetry.withProducerBatchSpan Nothing (error "batch inspected") (const (pure (7 :: Int))) `shouldReturn` 7

    for_ [2, 200] $ \count ->
      it ("opens a root mixed send span with bounded creation links for " <> show count <> " rows") $ do
        (processor, spansRef) <- inMemoryListExporter
        provider <- createTracerProvider [processor] emptyTracerProviderOptions
        let tracer = makeTracer provider "keiro-test" tracerOptions
        inSpan' tracer "ambient" defaultSpanArguments $ \outer -> do
          contexts <- forM [1 .. count] $ \_ -> inSpan' tracer "creation" defaultSpanArguments $ \_ ->
            maybe (fail "missing creation context") pure =<< Telemetry.traceContextFromCurrentSpan
          let rows = zipWith (\index context -> telemetryOutboxRow (sampleIntegrationEnvelope & #messageId .~ Text.pack (show index) & #destination .~ (if even index then "even" else "odd") & #traceContext ?~ context)) [1 :: Int ..] contexts
          Telemetry.withProducerBatchSpan (Just tracer) rows $ \_ -> pure ()
          restored <- Telemetry.traceContextFromCurrentSpan
          outerContext <- getSpanContext outer
          restoredLink <- maybe (fail "missing restored parent") pure (restored >>= Telemetry.creationLinkFromTraceContext)
          spanId (linkContext restoredLink) `shouldBe` spanId outerContext
          exported <- readIORef spansRef
          captured <- traverse captureSpan exported
          let [batch] = filter ((== "send") . csName) captured
          csParent batch `shouldSatisfy` isNothing
          intAttr (csAttributes batch) "messaging.batch.message_count" `shouldBe` Just (fromIntegral count)
          textAttr (csAttributes batch) "messaging.destination.name" `shouldBe` Nothing
          textAttr (csAttributes batch) "messaging.message.id" `shouldBe` Nothing
          intAttr (csAttributes batch) "keiro.outbox.links.dropped" `shouldBe` (if count > 128 then Just 72 else Nothing)
          length (csLinks batch) `shouldBe` min 128 count
          for_ (zip [1 :: Int ..] (csLinks batch)) $ \(index, link) -> do
            textAttr (frozenLinkAttributes link) "messaging.message.id" `shouldBe` Just (Text.pack (show index))
            textAttr (frozenLinkAttributes link) "messaging.destination.name" `shouldBe` Just (if even index then "even" else "odd")
            let Just expected = Telemetry.creationLinkFromTraceContext (contexts Prelude.!! (index - 1))
            spanId (frozenLinkContext link) `shouldBe` spanId (linkContext expected)
        _ <- shutdownTracerProvider provider Nothing
        pure ()

    it "does not inspect subscription name, policy or envelope without a tracer" $ do
      Telemetry.withSubscriptionProcessSpan Nothing (error "policy inspected") (error "name inspected") (error "envelope inspected") (const (pure (7 :: Int))) `shouldReturn` 7

    it "keeps unstamped, non-object and caller-parent metadata unchanged" $ do
      let caller = Just (object ["traceparent" Aeson..= ("caller" :: Text), "audit" Aeson..= True])
          ordinary = Just (object ["audit" Aeson..= True])
      Telemetry.stampTraceContext Nothing `shouldReturn` Nothing
      Telemetry.stampTraceContext ordinary `shouldReturn` ordinary
      Telemetry.stampTraceContext (Just (Aeson.String "invalid metadata")) `shouldReturn` Just (Aeson.String "invalid metadata")
      Telemetry.stampTraceContext caller `shouldReturn` caller
      Telemetry.traceContextFromMetadata (Just (object ["traceparent" Aeson..= (7 :: Int)])) `shouldBe` Nothing
      Telemetry.creationLinkFromTraceContext (TraceContext "malformed" Nothing) `shouldSatisfy` isNothing

    it "round-trips the current creation context and preserves an explicit caller parent" $ do
      (processor, _) <- inMemoryListExporter
      provider <- createTracerProvider [processor] emptyTracerProviderOptions
      let tracer = makeTracer provider "keiro-test" tracerOptions
          caller = Just (object ["traceparent" Aeson..= ("caller" :: Text)])
      inSpan' tracer "metadata" defaultSpanArguments $ \span -> do
        expected <- getSpanContext span
        stamped <- Telemetry.stampTraceContext (Just (object ["tracestate" Aeson..= ("orphan=value" :: Text)]))
        assertCreationContext expected stamped
        Telemetry.traceContextFromMetadata stamped `shouldSatisfy` maybe False (isNothing . (^. #tracestate))
        Telemetry.stampTraceContext caller `shouldReturn` caller
      void (shutdownTracerProvider provider Nothing)

    it "re-exports AttributeKeys whose textual payload matches the spec name" $ do
      attrKeyText Telemetry.messaging_operation_type `shouldBe` "messaging.operation.type"
      attrKeyText Telemetry.messaging_operation_name `shouldBe` "messaging.operation.name"
      attrKeyText Telemetry.messaging_destination_partition_id `shouldBe` "messaging.destination.partition.id"
      attrKeyText Telemetry.messaging_consumer_group_name `shouldBe` "messaging.consumer.group.name"
      attrKeyText Telemetry.messaging_client_id `shouldBe` "messaging.client.id"
      attrKeyTextInt64 Telemetry.messaging_kafka_offset `shouldBe` "messaging.kafka.offset"
      attrKeyText Telemetry.db_system_name `shouldBe` "db.system.name"
      attrKeyText Telemetry.db_namespace `shouldBe` "db.namespace"
      attrKeyText Telemetry.db_collection_name `shouldBe` "db.collection.name"
      attrKeyText Telemetry.db_operation_name `shouldBe` "db.operation.name"
      attrKeyText Telemetry.keiro_stream_name `shouldBe` "keiro.stream.name"
      attrKeyTextInt64 Telemetry.keiro_retry_attempt `shouldBe` "keiro.retry.attempt"
      attrKeyTextInt64 Telemetry.keiro_events_appended `shouldBe` "keiro.events.appended"
      attrKeyText Telemetry.keiro_replay_divergence `shouldBe` "keiro.replay.divergence"

    it "extracts a TraceContext from a W3C traceparent header pair" $ do
      let traceparent = "00-0af7651916cd43dd8448eb211c80319c-b7ad6b7169203331-01"
          tracestate = "vendor1=value1"
          hs = [(headerTraceParent, traceparent), ("tracestate", tracestate)]
      Telemetry.traceContextFromHeaders hs
        `shouldBe` Just (TraceContext traceparent (Just tracestate))

    it "returns Nothing when the traceparent header is missing" $ do
      Telemetry.traceContextFromHeaders [("content-type", "application/json")]
        `shouldBe` Nothing

    it "injectTraceContext is a no-op when no span is active on the thread" $ do
      let baseline = [("content-type", "application/json")]
      injected <- Telemetry.injectTraceContext baseline
      injected `shouldBe` baseline

    it "traceContextFromCurrentSpan returns Nothing outside any span" $ do
      tc <- Telemetry.traceContextFromCurrentSpan
      tc `shouldBe` Nothing

  describe "Keiro.Workflow" $ around (withFreshStore fixture) $ do
    it "journals each step once, returns Completed, and runs each side effect once" $ \storeHandle -> do
      counter <- newIORef (0 :: Int)
      let name = requireWorkflowName "demo"
          wid = requireWorkflowId "demo-1"
      result <- Store.runStoreIO storeHandle $ runWorkflow name wid (demoWorkflow counter)
      result `shouldBe` Right (Completed (1, 2))
      sideEffects <- readIORef counter
      sideEffects `shouldBe` 2
      Right recorded <-
        Store.runStoreIO storeHandle $
          Store.readStreamForward (StreamName "wf:demo-demo-1") (StreamVersion 0) 10
      Vector.length recorded `shouldBe` 3
      traverse (decodeRecorded workflowJournalCodec) (Vector.toList recorded)
        `shouldSatisfy` \case
          Right [StepRecorded "first" _ _, StepRecorded "second" _ _, WorkflowCompleted _] -> True
          _ -> False

    it "replays recorded steps without re-running their side effects" $ \storeHandle -> do
      counter <- newIORef (0 :: Int)
      let name = requireWorkflowName "replay"
          wid = requireWorkflowId "r-1"
      first <- Store.runStoreIO storeHandle $ runWorkflow name wid (demoWorkflow counter)
      first `shouldBe` Right (Completed (1, 2))
      afterFirst <- readIORef counter
      afterFirst `shouldBe` 2
      -- A second run with the same id is exactly the crash-restart scenario.
      second <- Store.runStoreIO storeHandle $ runWorkflow name wid (demoWorkflow counter)
      second `shouldBe` Right (Completed (1, 2))
      afterSecond <- readIORef counter
      afterSecond `shouldBe` 2
      -- The deterministic ids and pre-load gating leave the journal at 3 events.
      Right recorded <-
        Store.runStoreIO storeHandle $
          Store.readStreamForward (StreamName "wf:replay-r-1") (StreamVersion 0) 10
      Vector.length recorded `shouldBe` 3

    it "reuses the recorded result for a repeated step name in one run" $ \storeHandle -> do
      counter <- newIORef (0 :: Int)
      let name = requireWorkflowName "samename"
          wid = requireWorkflowId "s-1"
          duplicateStepWorkflow = do
            a <- step (StepName "dup") (liftIO (incrementAndRead counter))
            b <- step (StepName "dup") (liftIO (incrementAndRead counter))
            pure (a, b)
      result <- Store.runStoreIO storeHandle $ runWorkflow name wid duplicateStepWorkflow
      result `shouldBe` Right (Completed (1, 1))
      sideEffects <- readIORef counter
      sideEffects `shouldBe` 1

    it "suspends on an unresolved awaitStep, journaling no completion" $ \storeHandle -> do
      let name = requireWorkflowName "awaiter"
          wid = requireWorkflowId "a-1"
      result <- Store.runStoreIO storeHandle $ runWorkflow name wid neverArmingWorkflow
      result `shouldBe` Right Suspended
      Right recorded <-
        Store.runStoreIO storeHandle $
          Store.readStreamForward (StreamName "wf:awaiter-a-1") (StreamVersion 0) 10
      Vector.length recorded `shouldBe` 0

    it "resumes and completes once an awaited step is externally completed" $ \storeHandle -> do
      let name = requireWorkflowName "awaiter2"
          wid = requireWorkflowId "a-2"
      suspended <- Store.runStoreIO storeHandle $ runWorkflow name wid neverArmingWorkflow
      suspended `shouldBe` Right Suspended
      -- Simulate a wake source recording the awaited step's resolution.
      Right () <- Store.runStoreIO storeHandle $ do
        now <- liftIO getCurrentTime
        appendJournalEntry name wid (StepRecorded "awk:test" (toJSON (42 :: Int)) now)
      resumed <- Store.runStoreIO storeHandle $ runWorkflow name wid neverArmingWorkflow
      resumed `shouldBe` Right (Completed 42)
      Right recorded <-
        Store.runStoreIO storeHandle $
          Store.readStreamForward (StreamName "wf:awaiter2-a-2") (StreamVersion 0) 10
      traverse (decodeRecorded workflowJournalCodec) (Vector.toList recorded)
        `shouldSatisfy` \case
          Right [StepRecorded "awk:test" _ _, WorkflowCompleted _] -> True
          _ -> False

    it "treats a duplicate external journal append as idempotent" $ \storeHandle -> do
      let name = requireWorkflowName "duplicate-append"
          wid = requireWorkflowId "da-1"
          stepKey = "awk:test"
          eventAt t = StepRecorded stepKey (toJSON (42 :: Int)) t
      now <- getCurrentTime
      Right firstId <-
        Store.runStoreIO storeHandle $
          appendJournalEntryReturningId name wid (eventAt now)
      secondResult <-
        Store.runStoreIO storeHandle $
          appendJournalEntryReturningId name wid (eventAt now)
      secondId <- case secondResult of
        Right value -> pure value
        Left err -> expectationFailure ("expected idempotent duplicate append, got " <> show err) *> error "unreachable"
      secondId `shouldBe` firstId
      Right indexed <- Store.runStoreIO storeHandle $ loadStepIndex name wid 0
      Map.lookup stepKey indexed `shouldBe` Just (toJSON (42 :: Int))
      Right recorded <-
        Store.runStoreIO storeHandle $
          Store.readStreamForward (StreamName "wf:duplicate-append-da-1") (StreamVersion 0) 10
      Vector.length recorded `shouldBe` 1

    it "returns the journaled value when another writer records the same step mid-flight" $ \storeHandle -> do
      let name = requireWorkflowName "journal-race"
          wid = requireWorkflowId "jr-1"
          body =
            step (StepName "raced") $ do
              now <- liftIO getCurrentTime
              appendJournalEntry name wid (StepRecorded "raced" (toJSON ("winner" :: Text)) now)
              pure ("loser" :: Text)
      outcome <- Store.runStoreIO storeHandle $ runWorkflow name wid body
      outcome `shouldBe` Right (Completed "winner")
      Right recorded <-
        Store.runStoreIO storeHandle $
          Store.readStreamForward (StreamName "wf:journal-race-jr-1") (StreamVersion 0) 10
      traverse (decodeRecorded workflowJournalCodec) (Vector.toList recorded)
        `shouldSatisfy` \case
          Right [StepRecorded "raced" value _, WorkflowCompleted _] -> value == toJSON ("winner" :: Text)
          _ -> False

    it "returns the JSON round-trip of a fresh step result" $ \storeHandle -> do
      let name = requireWorkflowName "roundtrip-step"
          wid = requireWorkflowId "rs-1"
          body = step (StepName "approx") (pure (Approx 1.7))
      first <- Store.runStoreIO storeHandle $ runWorkflow name wid body
      first `shouldBe` Right (Completed (Approx 2.0))
      replay <- Store.runStoreIO storeHandle $ runWorkflow name wid body
      replay `shouldBe` Right (Completed (Approx 2.0))

    it "throws WorkflowStepDecodeError on the first run when the recorded result cannot decode" $ \storeHandle -> do
      let name = requireWorkflowName "bad-roundtrip"
          wid = requireWorkflowId "br-1"
          body = step (StepName "bad") (pure RejectingRoundTrip)
      Store.runStoreIO storeHandle (runWorkflow name wid body)
        `shouldThrow` \case
          WorkflowStepDecodeError key _ -> key == "bad"
          _ -> False
      Store.runStoreIO storeHandle (stepExists name wid 0 "bad")
        `shouldReturn` Right True

    -- Discovery is exact. A completed workflow is finished, and a workflow
    -- parked on an unresolved await has nothing to do until its wake source
    -- resolves — the wake's own append is what makes it discoverable again.
    it "discovers a parked workflow only once its awaited step is journaled" $ \storeHandle -> do
      counter <- newIORef (0 :: Int)
      Right (Completed _) <-
        Store.runStoreIO storeHandle $
          runWorkflow (requireWorkflowName "done") (requireWorkflowId "d-1") (demoWorkflow counter)
      Right Suspended <-
        Store.runStoreIO storeHandle $
          runWorkflow (requireWorkflowName "pending") (requireWorkflowId "p-1") (stepThenAwaitWorkflow counter)
      parkedAt <- getCurrentTime
      Right whileParked <- Store.runStoreIO storeHandle (findUnfinishedWorkflowIds parkedAt)
      whileParked `shouldBe` []
      Right () <- Store.runStoreIO storeHandle $ do
        now <- liftIO getCurrentTime
        appendJournalEntry
          (requireWorkflowName "pending")
          (requireWorkflowId "p-1")
          (StepRecorded "awk:wait" (toJSON (7 :: Int)) now)
      wokenAt <- getCurrentTime
      Right unfinished <- Store.runStoreIO storeHandle (findUnfinishedWorkflowIds wokenAt)
      unfinished `shouldBe` [("p-1", "pending")]

  describe "Keiro.Workflow instance table" $ around (withFreshStore fixture) $ do
    it "lists workflow instances with filters and stable keyset pages" $ \storeHandle -> do
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $ do
            Instance.upsertInstanceTx "b-2" "beta" 0 Instance.WfFailed (Just "boom")
            Instance.upsertInstanceTx "a-2" "alpha" 0 Instance.WfCompleted Nothing
            Instance.upsertInstanceTx "b-1" "beta" 0 Instance.WfRunning Nothing
            Instance.upsertInstanceTx "a-1" "alpha" 0 Instance.WfFailed (Just "bad")

      let firstPageFilter =
            Instance.defaultWorkflowInstanceFilter
              { Instance.pageSize = 2
              }
      Right firstPage <- Store.runStoreIO storeHandle $ Instance.listWorkflowInstances firstPageFilter
      fmap (\row -> (row ^. #workflowName, row ^. #workflowId)) firstPage
        `shouldBe` [("alpha", "a-1"), ("alpha", "a-2")]

      let secondPageFilter =
            firstPageFilter
              { Instance.afterKey = Just ("alpha", "a-2")
              }
      Right secondPage <- Store.runStoreIO storeHandle $ Instance.listWorkflowInstances secondPageFilter
      fmap (\row -> (row ^. #workflowName, row ^. #workflowId)) secondPage
        `shouldBe` [("beta", "b-1"), ("beta", "b-2")]

      let failedBetaFilter =
            Instance.defaultWorkflowInstanceFilter
              { Instance.statuses = Just (Instance.WfFailed :| []),
                Instance.workflowName = Just "beta"
              }
      Right failedBeta <- Store.runStoreIO storeHandle $ Instance.listWorkflowInstances failedBetaFilter
      fmap (\row -> (row ^. #workflowName, row ^. #workflowId, row ^. #status)) failedBeta
        `shouldBe` [("beta", "b-2", Instance.WfFailed)]

    it "cancels active workflows idempotently without minting unknown state" $ \storeHandle -> do
      counter <- newIORef (0 :: Int)
      let name = requireWorkflowName "operator-cancel"
          wid = requireWorkflowId "operator-cancel-1"
          completedName = requireWorkflowName "operator-completed"
          completedId = requireWorkflowId "operator-completed-1"
      Left (_ :: SimulatedCrash) <-
        try $
          Store.runStoreIO storeHandle $
            runWorkflow name wid (crashAfterStep1 counter)

      Right Instance.WorkflowCancelRecorded <-
        Store.runStoreIO storeHandle $
          Instance.cancelWorkflow name wid
      Right Keiro.Workflow.Cancelled <-
        Store.runStoreIO storeHandle $
          runWorkflow name wid (threeStep counter)
      readIORef counter `shouldReturn` 1
      Right (Instance.WorkflowAlreadyTerminal Instance.WfCancelled) <-
        Store.runStoreIO storeHandle $
          Instance.cancelWorkflow name wid

      Right (Completed _) <-
        Store.runStoreIO storeHandle $
          runWorkflow completedName completedId (demoWorkflow counter)
      Right (Instance.WorkflowAlreadyTerminal Instance.WfCompleted) <-
        Store.runStoreIO storeHandle $
          Instance.cancelWorkflow completedName completedId

      Right Instance.WorkflowCancelUnknown <-
        Store.runStoreIO storeHandle $
          Instance.cancelWorkflow (requireWorkflowName "missing") (requireWorkflowId "missing-1")
      Right Nothing <-
        Store.runStoreIO storeHandle $
          Instance.lookupInstance (requireWorkflowName "missing") (requireWorkflowId "missing-1")
      pure ()

    it "cancels suspended and linked-child workflows through supported paths" $ \storeHandle -> do
      let suspendedName = requireWorkflowName "operator-suspended"
          suspendedId = requireWorkflowId "operator-suspended-1"
          parentName = requireWorkflowName "operator-parent"
          parentId = requireWorkflowId "operator-parent-1"
          childName = requireWorkflowName "ship"
          childId = requireWorkflowId "operator-child-1"
      Right Suspended <-
        Store.runStoreIO storeHandle $
          runWorkflow suspendedName suspendedId neverArmingWorkflow
      Right Instance.WorkflowCancelRecorded <-
        Store.runStoreIO storeHandle $
          Instance.cancelWorkflow suspendedName suspendedId
      now <- getCurrentTime
      Right discovered <- Store.runStoreIO storeHandle (findUnfinishedWorkflowIds now)
      discovered `shouldNotContain` [("operator-suspended-1", "operator-suspended")]

      Right Suspended <-
        Store.runStoreIO storeHandle $
          runWorkflow parentName parentId (parentWorkflow childId)
      Right Instance.WorkflowCancelRecorded <-
        Store.runStoreIO storeHandle $
          Instance.cancelWorkflow childName childId
      Store.runStoreIO storeHandle (runWorkflow parentName parentId (parentWorkflow childId))
        `shouldThrow` (== WorkflowChildCancelled childName childId)

    it "serializes cancellation against completion so exactly one marker wins" $ \storeHandle -> do
      let name = requireWorkflowName "operator-terminal-race"
          wid = requireWorkflowId "operator-terminal-race-1"
      seededAt <- getCurrentTime
      Right () <-
        Store.runStoreIO storeHandle $
          appendJournalEntry name wid (StepRecorded "seed" (toJSON True) seededAt)
      start <- newEmptyMVar
      cancelDone <- newEmptyMVar
      completeDone <- newEmptyMVar
      _ <- forkIO $ do
        takeMVar start
        result <- Store.runStoreIO storeHandle $ Instance.cancelWorkflow name wid
        putMVar cancelDone result
      _ <- forkIO $ do
        takeMVar start
        completedAt <- getCurrentTime
        result <- Store.runStoreIO storeHandle $ appendJournalEntry name wid (WorkflowCompleted completedAt)
        putMVar completeDone result
      putMVar start ()
      putMVar start ()
      _ <- takeMVar cancelDone
      _ <- takeMVar completeDone
      Right hasCancelled <- Store.runStoreIO storeHandle $ stepExists name wid 0 cancelledStepName
      Right hasCompleted <- Store.runStoreIO storeHandle $ stepExists name wid 0 completedStepName
      (hasCancelled, hasCompleted) `shouldSatisfy` \case
        (True, False) -> True
        (False, True) -> True
        _ -> False

    it "force-releases leases and makes the old owner stop at its next boundary" $ \storeHandle -> do
      firstEffect <- newIORef (0 :: Int)
      secondEffect <- newIORef (0 :: Int)
      let name = requireWorkflowName "operator-force-release"
          wid = requireWorkflowId "operator-force-release-1"
          options owner =
            defaultWorkflowRunOptions
              & #leaseHeartbeat
              .~ Just LeaseHeartbeat {owner, ttl = 60}
          body = do
            first <-
              step (StepName "first") $ do
                value <- liftIO (incrementAndRead firstEffect)
                released <- Instance.forceReleaseInstanceLease name wid
                liftIO (released `shouldBe` True)
                pure value
            second <- step (StepName "second") (liftIO (incrementAndRead secondEffect))
            pure (first, second)
      Right claimedA <- Store.runStoreIO storeHandle $ Instance.claimInstance "owner-a" 60 name wid
      claimedA `shouldBe` Instance.ClaimAcquired
      lost <-
        try
          ( Store.runStoreIO storeHandle $
              runWorkflowWith (options "owner-a") name wid body
          ) ::
          IO
            ( Either
                WorkflowLeaseLost
                (Either Store.StoreError (WorkflowOutcome (Int, Int)))
            )
      lost `shouldBe` Left WorkflowLeaseLost
      readIORef firstEffect `shouldReturn` 1
      readIORef secondEffect `shouldReturn` 0
      Right releasedAgain <- Store.runStoreIO storeHandle $ Instance.forceReleaseInstanceLease name wid
      releasedAgain `shouldBe` False

      Right claimedB <- Store.runStoreIO storeHandle $ Instance.claimInstance "owner-b" 60 name wid
      claimedB `shouldBe` Instance.ClaimAcquired
      Right (Completed (1, 1)) <-
        Store.runStoreIO storeHandle $
          runWorkflowWith (options "owner-b") name wid body
      readIORef firstEffect `shouldReturn` 1
      readIORef secondEffect `shouldReturn` 1

    it "creates and completes a workflow instance row transactionally with the journal" $ \storeHandle -> do
      counter <- newIORef (0 :: Int)
      let name = requireWorkflowName "inst-complete"
          wid = requireWorkflowId "ic-1"
      Right (Completed _) <- Store.runStoreIO storeHandle $ runWorkflow name wid (demoWorkflow counter)
      Right (Just row) <- Store.runStoreIO storeHandle $ Instance.lookupInstance name wid
      row ^. #workflowId `shouldBe` "ic-1"
      row ^. #workflowName `shouldBe` "inst-complete"
      row ^. #generation `shouldBe` 0
      row ^. #status `shouldBe` Instance.WfCompleted
      row ^. #completedAt `shouldSatisfy` isJust

    it "records suspended status for workflows that park before journaling" $ \storeHandle -> do
      let name = requireWorkflowName "inst-suspended"
          wid = requireWorkflowId "is-1"
      Right Suspended <- Store.runStoreIO storeHandle $ runWorkflow name wid neverArmingWorkflow
      Right (Just row) <- Store.runStoreIO storeHandle $ Instance.lookupInstance name wid
      row ^. #status `shouldBe` Instance.WfSuspended
      row ^. #generation `shouldBe` 0
      row ^. #completedAt `shouldBe` Nothing

    it "creates child instance rows at spawn time and flips them to cancelled" $ \storeHandle -> do
      let childWid = requireWorkflowId "inst-child"
          childName = requireWorkflowName "ship"
      Right Suspended <-
        Store.runStoreIO storeHandle $
          runWorkflow (requireWorkflowName "inst-parent") (requireWorkflowId "ip-1") (parentWorkflow childWid)
      Right (Just spawned) <- Store.runStoreIO storeHandle $ Instance.lookupInstance childName childWid
      spawned ^. #status `shouldBe` Instance.WfRunning
      Right True <- Store.runStoreIO storeHandle $ cancelChild (ChildHandle childName childWid)
      Right (Just cancelledRow) <- Store.runStoreIO storeHandle $ Instance.lookupInstance childName childWid
      cancelledRow ^. #status `shouldBe` Instance.WfCancelled
      cancelledRow ^. #completedAt `shouldSatisfy` isJust

    it "bumps the instance generation when continueAsNew rotates" $ \storeHandle -> do
      counter <- newIORef (0 :: Int)
      let name = requireWorkflowName "inst-rotate"
          wid = requireWorkflowId "ir-1"
      Right ContinuedAsNew <-
        Store.runStoreIO storeHandle $
          runWorkflow name wid (rollingTotal counter 1 2)
      Right (Just row) <- Store.runStoreIO storeHandle $ Instance.lookupInstance name wid
      row ^. #generation `shouldBe` 1
      row ^. #status `shouldBe` Instance.WfRunning

    it "does not let a late append resurrect a terminal instance row" $ \storeHandle -> do
      counter <- newIORef (0 :: Int)
      let name = requireWorkflowName "inst-terminal"
          wid = requireWorkflowId "it-1"
      Right (Completed _) <- Store.runStoreIO storeHandle $ runWorkflow name wid (demoWorkflow counter)
      now <- getCurrentTime
      Right () <-
        Store.runStoreIO storeHandle $
          appendJournalEntry name wid (StepRecorded "late" (toJSON True) now)
      Right (Just row) <- Store.runStoreIO storeHandle $ Instance.lookupInstance name wid
      row ^. #status `shouldBe` Instance.WfCompleted

    it "discovers unfinished workflows from the instance table" $ \storeHandle -> do
      counter <- newIORef (0 :: Int)
      let completedName = requireWorkflowName "discover-completed"
          cancelledName = requireWorkflowName "discover-cancelled"
          crashedName = requireWorkflowName "discover-crashed"
          rotatedName = requireWorkflowName "discover-rotated"
      Right (Completed _) <-
        Store.runStoreIO storeHandle $
          runWorkflow completedName (requireWorkflowId "done") (demoWorkflow counter)
      cancelledAt <- getCurrentTime
      Right () <-
        Store.runStoreIO storeHandle $
          appendJournalEntry cancelledName (requireWorkflowId "cancelled") (WorkflowCancelled cancelledAt)
      Left (_ :: SimulatedCrash) <-
        try $
          Store.runStoreIO storeHandle $
            runWorkflow crashedName (requireWorkflowId "crashed") (crashAfterStep1 counter)
      Right ContinuedAsNew <-
        Store.runStoreIO storeHandle $
          runWorkflow rotatedName (requireWorkflowId "rotated") (rollingTotal counter 1 2)
      now <- getCurrentTime
      Right unfinished <- Store.runStoreIO storeHandle (findUnfinishedWorkflowIds now)
      unfinished
        `shouldBe` [ ("crashed", "discover-crashed"),
                     ("rotated", "discover-rotated")
                   ]

  describe "Keiro.Workflow discovery index" $ around (withFreshStore fixture) $ do
    -- The discovery predicate must be stated as the positive active set
    -- (status IN ('running','suspended')) rather than as the complement of the
    -- terminal trio: Postgres proves partial-index applicability from the query
    -- predicate alone and never consults the table's CHECK constraint, so the
    -- complement form cannot use keiro_workflows_active_idx and seq-scans
    -- keiro_workflows on every resume pass. With seq scans discouraged, a plan
    -- that names the index is proof the planner can match it.
    it "plans the discovery predicate through keiro_workflows_active_idx" $ \storeHandle -> do
      now <- getCurrentTime
      Right () <- Store.runStoreIO storeHandle $
        Store.runTransaction $
          for_ (discoveryFixtureRows now) $ \row ->
            Tx.statement row insertWorkflowInstanceStmt
      Right planLines <- Store.runStoreIO storeHandle $
        Store.runTransaction $ do
          Tx.sql "SET LOCAL enable_seqscan = off"
          Tx.statement () explainDiscoveryStmt
      Text.unpack (Text.intercalate "\n" planLines)
        `shouldSatisfy` isInfixOf "keiro_workflows_active_idx"

    -- Exact discovery: 'running' always, 'suspended' only with a due wake hint.
    -- A suspended instance with no hint is parked on a wake source that will
    -- flip the row itself, so returning it would be pure waste.
    it "returns exactly the runnable and wake-due instances" $ \storeHandle -> do
      now <- getCurrentTime
      Right () <- Store.runStoreIO storeHandle $
        Store.runTransaction $
          for_ (discoveryFixtureRows now) $ \row ->
            Tx.statement row insertWorkflowInstanceStmt
      Right unfinished <- Store.runStoreIO storeHandle (findUnfinishedWorkflowIds now)
      unfinished
        `shouldBe` [ ("a-running", "discovery-index"),
                     ("c-due-sleep", "discovery-index")
                   ]

  describe "Keiro.Workflow snapshots" $ around (withFreshStore fixture) $ do
    it "does not fail committed workflow steps when snapshot writes fail" $ \storeHandle -> do
      (exporter, metricsRef) <- inMemoryMetricExporter
      (provider, _env) <-
        createMeterProvider
          emptyMaterializedResources
          defaultSdkMeterProviderOptions {metricExporter = Just exporter}
      meter <- getMeter provider Telemetry.keiroInstrumentationLibrary
      keiroMetrics <- Telemetry.newKeiroMetrics meter
      let opts =
            defaultWorkflowRunOptions
              & #snapshotPolicy
              .~ Every 2
              & #metrics
              ?~ keiroMetrics
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $
            Tx.sql "ALTER TABLE keiro.keiro_snapshots ADD CONSTRAINT keiro_snapshots_no_writes CHECK (false) NOT VALID"
      counter <- newIORef (0 :: Int)
      result <-
        Store.runStoreIO storeHandle $
          runWorkflowWith opts (requireWorkflowName "snap-write-failure") (requireWorkflowId "wf1") (countingSixSteps counter)
      result `shouldBe` Right (Completed [1, 2, 3, 4, 5, 6])
      Right journal <-
        Store.runStoreIO storeHandle $
          Store.readStreamForward (StreamName "wf:snap-write-failure-wf1") (StreamVersion 0) 100
      Vector.length journal `shouldBe` 7
      Right snapshotVersionDuringFailure <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $
            Tx.statement "wf:snap-write-failure-wf1" snapshotVersionForStreamStmt
      snapshotVersionDuringFailure `shouldBe` Nothing
      _ <- forceFlushMeterProvider provider Nothing
      exported <- readIORef metricsRef
      lookup "keiro.snapshot.write.failures" (flattenScalarPoints exported) `shouldBe` Just (IntNumber 3)
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $
            Tx.sql "ALTER TABLE keiro.keiro_snapshots DROP CONSTRAINT keiro_snapshots_no_writes"
      recoveryCounter <- newIORef (0 :: Int)
      recovery <-
        Store.runStoreIO storeHandle $
          runWorkflowWith opts (requireWorkflowName "snap-write-recovery") (requireWorkflowId "wf2") (countingSixSteps recoveryCounter)
      recovery `shouldBe` Right (Completed [1, 2, 3, 4, 5, 6])
      Right snapshotVersionAfterRecovery <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $
            Tx.statement "wf:snap-write-recovery-wf2" snapshotVersionForStreamStmt
      snapshotVersionAfterRecovery `shouldBe` Just (StreamVersion 6)

    -- Validation (a): a snapshot row appears at the expected version and
    -- decodes to the full accumulated step map.
    it "writes a snapshot of the accumulated step map after Every 2 fires" $ \storeHandle -> do
      counter <- newIORef (0 :: Int)
      let name = requireWorkflowName "snap"
          wid = requireWorkflowId "w1"
      result <-
        Store.runStoreIO storeHandle $
          runWorkflowWith
            (defaultWorkflowRunOptions & #snapshotPolicy .~ Every 2)
            name
            wid
            (countingSixSteps counter)
      result `shouldBe` Right (Completed [1, 2, 3, 4, 5, 6])
      -- Every 2 fired at versions 2, 4, 6; the upsert keeps the highest (6).
      Right snapVersion <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $
            Tx.statement "wf:snap-w1" snapshotVersionForStreamStmt
      snapVersion `shouldBe` Just (StreamVersion 6)
      -- and the row decodes to the six-entry accumulated map.
      Right mSeed <- Store.runStoreIO storeHandle $ loadWorkflowSnapshot (StreamName "wf:snap-w1")
      case mSeed of
        Just (m, v) -> do
          v `shouldBe` StreamVersion 6
          Map.keys m `shouldBe` ["s1", "s2", "s3", "s4", "s5", "s6"]
        Nothing -> expectationFailure "expected a workflow snapshot row"

    -- The OnTerminal completion-site wiring: only the final WorkflowCompleted
    -- append (version 7) triggers the snapshot.
    it "writes a terminal snapshot under OnTerminal at the completion version" $ \storeHandle -> do
      counter <- newIORef (0 :: Int)
      let name = requireWorkflowName "term"
          wid = requireWorkflowId "tm1"
      result <-
        Store.runStoreIO storeHandle $
          runWorkflowWith
            (defaultWorkflowRunOptions & #snapshotPolicy .~ OnTerminal)
            name
            wid
            (countingSixSteps counter)
      result `shouldBe` Right (Completed [1, 2, 3, 4, 5, 6])
      Right snapVersion <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $
            Tx.statement "wf:term-tm1" snapshotVersionForStreamStmt
      snapVersion `shouldBe` Just (StreamVersion 7)

    -- Validation (b): re-hydration reads only the tail after the snapshot
    -- version, and the journaled steps short-circuit (the counter stays put).
    it "reads only the tail after the snapshot version on re-hydration" $ \storeHandle -> do
      counter <- newIORef (0 :: Int)
      let name = requireWorkflowName "tail"
          wid = requireWorkflowId "t1"
          opts = defaultWorkflowRunOptions & #snapshotPolicy .~ Every 2
      first <- Store.runStoreIO storeHandle $ runWorkflowWith opts name wid (countingSixSteps counter)
      first `shouldBe` Right (Completed [1, 2, 3, 4, 5, 6])
      afterFirst <- readIORef counter
      afterFirst `shouldBe` 6
      -- A full version-0 replay would read every journal event...
      Right full <-
        Store.runStoreIO storeHandle $
          Store.readStreamForward (StreamName "wf:tail-t1") (StreamVersion 0) 100
      Vector.length full `shouldBe` 7 -- six StepRecorded + one WorkflowCompleted
      -- ...whereas the runtime seeds from the snapshot and reads only the tail.
      Right (Just (seedMap, StreamVersion sv)) <-
        Store.runStoreIO storeHandle $ loadWorkflowSnapshot (StreamName "wf:tail-t1")
      Map.size seedMap `shouldBe` 6
      Right tailEvents <-
        Store.runStoreIO storeHandle $
          Store.readStreamForward (StreamName "wf:tail-t1") (StreamVersion sv) 100
      Vector.length tailEvents `shouldSatisfy` (< Vector.length full)
      Vector.length tailEvents `shouldBe` 1 -- only the WorkflowCompleted at v7
      -- Re-hydration completes from the seed without re-running any step.
      second <- Store.runStoreIO storeHandle $ runWorkflowWith opts name wid (countingSixSteps counter)
      second `shouldBe` Right (Completed [1, 2, 3, 4, 5, 6])
      afterSecond <- readIORef counter
      afterSecond `shouldBe` 6

    -- Validation (c): a Never run and an Every 2 run produce identical results
    -- and identical journals, and the snapshot seed equals a full replay.
    it "produces identical results and journals under Never and Every 2" $ \storeHandle -> do
      counterN <- newIORef (0 :: Int)
      counterE <- newIORef (0 :: Int)
      neverRes <-
        Store.runStoreIO storeHandle $
          runWorkflowWith
            (defaultWorkflowRunOptions & #snapshotPolicy .~ Never)
            (requireWorkflowName "corr-never")
            (requireWorkflowId "c1")
            (countingSixSteps counterN)
      everyRes <-
        Store.runStoreIO storeHandle $
          runWorkflowWith
            (defaultWorkflowRunOptions & #snapshotPolicy .~ Every 2)
            (requireWorkflowName "corr-every")
            (requireWorkflowId "c1")
            (countingSixSteps counterE)
      neverRes `shouldBe` Right (Completed [1, 2, 3, 4, 5, 6])
      everyRes `shouldBe` Right (Completed [1, 2, 3, 4, 5, 6])
      Right neverEvents <-
        Store.runStoreIO storeHandle $
          Store.readStreamForward (StreamName "wf:corr-never-c1") (StreamVersion 0) 100
      Right everyEvents <-
        Store.runStoreIO storeHandle $
          Store.readStreamForward (StreamName "wf:corr-every-c1") (StreamVersion 0) 100
      let stepResults evs =
            [ (k, v)
            | Right (StepRecorded k v _) <- decodeRecorded workflowJournalCodec <$> Vector.toList evs
            ]
      stepResults neverEvents `shouldBe` stepResults everyEvents
      -- The snapshot seed equals the map a full version-0 replay would fold.
      Right (Just (seedMap, _)) <-
        Store.runStoreIO storeHandle $ loadWorkflowSnapshot (StreamName "wf:corr-every-c1")
      seedMap `shouldBe` Map.fromList (stepResults everyEvents)

    -- Validation (d): an advisory snapshot whose discriminant no longer matches
    -- is ignored and the workflow hydrates via full replay.
    it "hydrates via full replay when the snapshot discriminant mismatches" $ \storeHandle -> do
      counter <- newIORef (0 :: Int)
      let name = requireWorkflowName "dmiss"
          wid = requireWorkflowId "d1"
          opts = defaultWorkflowRunOptions & #snapshotPolicy .~ Every 2
      _ <- Store.runStoreIO storeHandle $ runWorkflowWith opts name wid (countingSixSteps counter)
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $
            Tx.statement ("wf:dmiss-d1", "stale-shape") corruptSnapshotShapeStmt
      Right mSeed <- Store.runStoreIO storeHandle $ loadWorkflowSnapshot (StreamName "wf:dmiss-d1")
      mSeed `shouldBe` Nothing
      resumed <- Store.runStoreIO storeHandle $ runWorkflowWith opts name wid (countingSixSteps counter)
      resumed `shouldBe` Right (Completed [1, 2, 3, 4, 5, 6])

    -- Validation (d), second arm: corrupt snapshot JSON is treated as a miss.
    it "hydrates via full replay when the snapshot JSON is corrupt" $ \storeHandle -> do
      (exporter, metricsRef) <- inMemoryMetricExporter
      (provider, _env) <-
        createMeterProvider
          emptyMaterializedResources
          defaultSdkMeterProviderOptions {metricExporter = Just exporter}
      meter <- getMeter provider Telemetry.keiroInstrumentationLibrary
      keiroMetrics <- Telemetry.newKeiroMetrics meter
      counter <- newIORef (0 :: Int)
      let name = requireWorkflowName "cjson"
          wid = requireWorkflowId "d2"
          opts =
            defaultWorkflowRunOptions
              & #snapshotPolicy
              .~ Every 2
              & #metrics
              ?~ keiroMetrics
      _ <- Store.runStoreIO storeHandle $ runWorkflowWith opts name wid (countingSixSteps counter)
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $
            Tx.statement ("wf:cjson-d2", Aeson.String "bad") corruptSnapshotStateStmt
      Right mSeed <- Store.runStoreIO storeHandle $ loadWorkflowSnapshot (StreamName "wf:cjson-d2")
      mSeed `shouldBe` Nothing
      resumed <- Store.runStoreIO storeHandle $ runWorkflowWith opts name wid (countingSixSteps counter)
      resumed `shouldBe` Right (Completed [1, 2, 3, 4, 5, 6])
      _ <- forceFlushMeterProvider provider Nothing
      exported <- readIORef metricsRef
      let scalars = flattenScalarPoints exported
      lookup "keiro.snapshot.decode.failures" scalars `shouldBe` Just (IntNumber 1)
      lookup "keiro.snapshot.read.misses" scalars `shouldBe` Just (IntNumber 2)

  describe "Keiro.Workflow snapshot wake-safety" $ around (withFreshStore fixture) $ do
    it "keeps a genuinely unresolved awakeable pending under Every 1" $ \storeHandle -> do
      aidRef <- newIORef Nothing
      let name = requireWorkflowName "snapshot-unsignalled"
          wid = requireWorkflowId "wf1"
          opts = defaultWorkflowRunOptions & #snapshotPolicy .~ Every 1
          run = Store.runStoreIO storeHandle $ runWorkflowWith opts name wid (snapshotUnsignalledAwakeable aidRef)
      first <- run
      first `shouldBe` Right Suspended
      aid <- readRequiredAwakeableId aidRef
      Right (Just rowAfterFirst) <- Store.runStoreIO storeHandle $ Awk.lookupAwakeable (awakeableIdToUuid aid)
      rowAfterFirst ^. #status `shouldBe` Awk.Pending
      rowAfterFirst ^. #payload `shouldBe` Nothing
      second <- run
      second `shouldBe` Right Suspended
      Right (Just rowAfterSecond) <- Store.runStoreIO storeHandle $ Awk.lookupAwakeable (awakeableIdToUuid aid)
      rowAfterSecond ^. #status `shouldBe` Awk.Pending
      rowAfterSecond ^. #payload `shouldBe` Nothing

    it "delivers an awakeable signalled mid-run despite the stale in-memory map" $ \storeHandle -> do
      aidRef <- newIORef Nothing
      let name = requireWorkflowName "snapshot-midrun-awakeable"
          wid = requireWorkflowId "wf1"
          opts = defaultWorkflowRunOptions & #snapshotPolicy .~ Every 1
          run = Store.runStoreIO storeHandle $ runWorkflowWith opts name wid snapshotShadowedAwakeable
      armed <-
        Store.runStoreIO storeHandle $
          runWorkflowWith opts name wid (snapshotUnsignalledAwakeable aidRef)
      armed `shouldBe` Right Suspended
      first <- run
      first `shouldBe` Right (Completed "payload")
      second <- run
      second `shouldBe` Right (Completed "payload")

    it "delivers an awakeable shadowed by a snapshot on a later run" $ \storeHandle -> do
      aidRef <- newIORef Nothing
      let name = requireWorkflowName "snapshot-stale-awakeable"
          wid = requireWorkflowId "wf1"
          opts = defaultWorkflowRunOptions & #snapshotPolicy .~ Every 1
      armed <-
        Store.runStoreIO storeHandle $
          runWorkflowWith opts name wid (snapshotUnsignalledAwakeable aidRef)
      armed `shouldBe` Right Suspended
      first <-
        Store.runStoreIO storeHandle $
          runWorkflowWith opts name wid (snapshotStaleAwakeablePhaseOne aidRef)
      first `shouldBe` Right Suspended
      aid <- readRequiredAwakeableId aidRef
      Right (Just (staleSeed, _)) <-
        Store.runStoreIO storeHandle $
          loadWorkflowSnapshot (workflowGenerationStreamName name wid 0)
      staleSeed `shouldSatisfy` Map.notMember ("awk:" <> awakeableIdText aid)
      second <-
        Store.runStoreIO storeHandle $
          runWorkflowWith opts name wid snapshotStaleAwakeablePhaseTwo
      second `shouldBe` Right (Completed "payload")

    it "delivers a child completion shadowed by a snapshot on a later run" $ \storeHandle -> do
      let name = requireWorkflowName "snapshot-stale-child-parent"
          wid = requireWorkflowId "wf1"
          childWid = requireWorkflowId "child1"
          opts = defaultWorkflowRunOptions & #snapshotPolicy .~ Every 1
      first <-
        Store.runStoreIO storeHandle $
          runWorkflowWith opts name wid (snapshotStaleChildPhaseOne childWid)
      first `shouldBe` Right Suspended
      Right (Just (staleSeed, _)) <-
        Store.runStoreIO storeHandle $
          loadWorkflowSnapshot (workflowGenerationStreamName name wid 0)
      staleSeed `shouldSatisfy` Map.notMember (childResultStepName childWid)
      second <-
        Store.runStoreIO storeHandle $
          runWorkflowWith opts name wid (snapshotStaleChildPhaseTwo childWid)
      second `shouldBe` Right (Completed "packed+labelled")

  describe "Keiro.Workflow.Resume" $ around (withFreshStore fixture) $ do
    -- M2: crash mid-run, then a resume pass drives the workflow to Completed
    -- without re-running the already-journaled step.
    it "resumes a crashed mid-run workflow, running only the un-journaled tail" $ \storeHandle -> do
      counter <- newIORef (0 :: Int)
      let name = requireWorkflowName "crash-demo"
          wid = requireWorkflowId "cd-1"
      -- Simulate a crash after step 1's append has committed.
      crashed <-
        try
          ( Store.runStoreIO storeHandle $
              runWorkflow name wid (crashAfterStep1 counter)
          ) ::
          IO (Either SomeException (Either Store.StoreError (WorkflowOutcome (Int, Int, Int))))
      case crashed of
        Left _ -> pure () -- the SimulatedCrash unwound the run, as intended
        Right other -> expectationFailure ("expected a simulated crash, got " <> show other)
      readIORef counter >>= \c -> c `shouldBe` 1
      -- Resume with a registry mapping the name to the FULL definition.
      let registry = Map.singleton name (WorkflowDef (\_wid -> threeStep counter))
      Right summary <-
        Store.runStoreIO storeHandle $ resumeWorkflowsOnce defaultWorkflowResumeOptions registry
      summary
        `shouldBe` ResumeSummary
          { discovered = 1,
            advanced = 1,
            resumed = 1,
            completed = 1,
            stillSuspended = 0,
            unknownName = 0,
            failed = 0,
            transientErrors = 0,
            leaseSkipped = 0,
            paced = 0,
            sleepDue = 0,
            parked = 0,
            unregisteredNames = Set.empty
          }
      -- Step 1 short-circuited; steps 2 and 3 ran exactly once.
      readIORef counter >>= \c -> c `shouldBe` 3
      -- The journal now holds s1, s2, s3, WorkflowCompleted.
      Right recorded <-
        Store.runStoreIO storeHandle $
          Store.readStreamForward (StreamName "wf:crash-demo-cd-1") (StreamVersion 0) 10
      traverse (decodeRecorded workflowJournalCodec) (Vector.toList recorded)
        `shouldSatisfy` \case
          Right [StepRecorded "s1" _ _, StepRecorded "s2" _ _, StepRecorded "s3" _ _, WorkflowCompleted _] -> True
          _ -> False
      -- A second pass discovers nothing — the workflow is finished.
      Right summary2 <-
        Store.runStoreIO storeHandle $ resumeWorkflowsOnce defaultWorkflowResumeOptions registry
      summary2 `shouldBe` emptyResumeSummary

    -- M3: a workflow suspended on an awaited step is driven to Completed once
    -- that step is journaled (here simulated; an EP-39/EP-40 wake source would
    -- journal the same StepRecorded end to end).
    it "resumes a suspended workflow once its awaited step is journaled" $ \storeHandle -> do
      counter <- newIORef (0 :: Int)
      let name = requireWorkflowName "await-demo"
          wid = requireWorkflowId "ad-1"
      suspended <-
        Store.runStoreIO storeHandle $ runWorkflow name wid (awaitingThenStep counter)
      suspended `shouldBe` Right Suspended
      -- Simulate the wake source resolving the await.
      Right () <- Store.runStoreIO storeHandle $ do
        now <- liftIO getCurrentTime
        appendJournalEntry name wid (StepRecorded "awk:approval" (toJSON ("ok" :: Text)) now)
      let registry = Map.singleton name (WorkflowDef (\_wid -> awaitingThenStep counter))
      Right summary <-
        Store.runStoreIO storeHandle $ resumeWorkflowsOnce defaultWorkflowResumeOptions registry
      summary
        `shouldBe` ResumeSummary
          { discovered = 1,
            advanced = 1,
            resumed = 1,
            completed = 1,
            stillSuspended = 0,
            unknownName = 0,
            failed = 0,
            transientErrors = 0,
            leaseSkipped = 0,
            paced = 0,
            sleepDue = 0,
            parked = 0,
            unregisteredNames = Set.empty
          }
      readIORef counter >>= \c -> c `shouldBe` 1
      Right recorded <-
        Store.runStoreIO storeHandle $
          Store.readStreamForward (StreamName "wf:await-demo-ad-1") (StreamVersion 0) 10
      traverse (decodeRecorded workflowJournalCodec) (Vector.toList recorded)
        `shouldSatisfy` \case
          Right [StepRecorded "awk:approval" _ _, StepRecorded "use" _ _, WorkflowCompleted _] -> True
          _ -> False

    -- M4: a discovered workflow whose name is absent from the registry is
    -- skipped and counted, never silently dropped or fatal.
    it "skips and counts a workflow whose name is absent from the registry" $ \storeHandle -> do
      counter <- newIORef (0 :: Int)
      let name = requireWorkflowName "orphan"
          wid = requireWorkflowId "or-1"
      crashed <-
        try
          ( Store.runStoreIO storeHandle $
              runWorkflow name wid (crashAfterStep1 counter)
          ) ::
          IO (Either SomeException (Either Store.StoreError (WorkflowOutcome (Int, Int, Int))))
      case crashed of
        Left _ -> pure ()
        Right other -> expectationFailure ("expected a simulated crash, got " <> show other)
      -- Empty registry: the orphan is surfaced via unknownName, not completed.
      Right summary <-
        Store.runStoreIO storeHandle $ resumeWorkflowsOnce defaultWorkflowResumeOptions Map.empty
      summary
        `shouldBe` ResumeSummary
          { discovered = 1,
            advanced = 0,
            resumed = 0,
            completed = 0,
            stillSuspended = 0,
            unknownName = 1,
            failed = 0,
            transientErrors = 0,
            leaseSkipped = 0,
            paced = 0,
            sleepDue = 0,
            parked = 0,
            unregisteredNames = Set.singleton "orphan"
          }
      -- The journal is unchanged: still one step, no completion.
      Right recorded <-
        Store.runStoreIO storeHandle $
          Store.readStreamForward (StreamName "wf:orphan-or-1") (StreamVersion 0) 10
      Vector.length recorded `shouldBe` 1

    it "isolates a poison workflow so a healthy workflow still completes" $ \storeHandle -> do
      healthyCounter <- newIORef (0 :: Int)
      let poisonName = requireWorkflowName "poison"
          poisonId = requireWorkflowId "poison-1"
          healthyName = requireWorkflowName "healthy"
          healthyId = requireWorkflowId "healthy-1"
          opts =
            defaultWorkflowResumeOptions
              & #maxAttempts
              .~ 1
              & #logEvent
              .~ const (pure ())
          registry =
            Map.fromList
              [ (poisonName, WorkflowDef (\_ -> liftIO (throwIO SimulatedCrash) *> pure (0 :: Int))),
                (healthyName, WorkflowDef (\_ -> threeStep healthyCounter))
              ]
      now <- getCurrentTime
      Right () <-
        Store.runStoreIO storeHandle $
          appendJournalEntry poisonName poisonId (StepRecorded "seed" (toJSON True) now)
      crashed <-
        try
          ( Store.runStoreIO storeHandle $
              runWorkflow healthyName healthyId (crashAfterStep1 healthyCounter)
          ) ::
          IO (Either SomeException (Either Store.StoreError (WorkflowOutcome (Int, Int, Int))))
      case crashed of
        Left _ -> pure ()
        Right other -> expectationFailure ("expected a simulated crash, got " <> show other)
      Right summary <- Store.runStoreIO storeHandle $ resumeWorkflowsOnce opts registry
      summary
        `shouldBe` emptyResumeSummary
          { discovered = 2,
            advanced = 2,
            resumed = 2,
            completed = 1,
            failed = 1
          }
      readIORef healthyCounter >>= \c -> c `shouldBe` 3
      Right (Just poisonRow) <- Store.runStoreIO storeHandle $ Instance.lookupInstance poisonName poisonId
      poisonRow ^. #status `shouldBe` Instance.WfFailed

    -- Concurrency is opt-in and observable. Two workflows whose step actions
    -- take ~300 ms run in overlapping windows under `maxConcurrentAdvances = 2`
    -- and in disjoint windows under the default, so one slow step body no
    -- longer delays every other workflow in the pass.
    it "advances candidates concurrently only when the option allows it" $ \storeHandle -> do
      let slowStep windows label = do
            start <- liftIO getCurrentTime
            liftIO (threadDelay 300_000)
            end <- liftIO getCurrentTime
            liftIO (modifyMVar windows (\ws -> pure ((label, start, end) : ws, ())))
            pure (1 :: Int)
          runPass concurrency prefix = do
            windows <- newMVar []
            let nameA = requireWorkflowName (prefix <> "-a")
                nameB = requireWorkflowName (prefix <> "-b")
                widA = requireWorkflowId (prefix <> "-1")
                widB = requireWorkflowId (prefix <> "-2")
                opts =
                  defaultWorkflowResumeOptions
                    & #maxConcurrentAdvances
                    .~ concurrency
                    & #logEvent
                    .~ const (pure ())
                registry =
                  Map.fromList
                    [ (nameA, WorkflowDef (\_ -> step (StepName "slow") (slowStep windows ("a" :: Text)))),
                      (nameB, WorkflowDef (\_ -> step (StepName "slow") (slowStep windows "b")))
                    ]
            now <- getCurrentTime
            Right () <-
              Store.runStoreIO storeHandle $
                appendJournalEntry nameA widA (StepRecorded "seed" (toJSON True) now)
            Right () <-
              Store.runStoreIO storeHandle $
                appendJournalEntry nameB widB (StepRecorded "seed" (toJSON True) now)
            Right summary <- Store.runStoreIO storeHandle $ resumeWorkflowsOnce opts registry
            completed summary `shouldBe` 2
            readMVar windows
      concurrentWindows <- runPass 2 "overlap"
      windowsOverlap concurrentWindows `shouldBe` True
      serialWindows <- runPass 1 "serial"
      windowsOverlap serialWindows `shouldBe` False

    -- Concurrency must not change what a pass reports or how it isolates a bad
    -- candidate: the deltas are added at the end, so the summary cannot depend
    -- on the order candidates finish in. Each phase runs against its own fresh
    -- store, because an unknown-name candidate stays discoverable and would
    -- otherwise carry into the next phase's counts.
    it "reports a mixed pass the same way when advancing sequentially" $ \storeHandle -> do
      summary <- runMixedResumePass storeHandle 1
      summary `shouldBe` expectedMixedResumeSummary

    it "reports a mixed pass the same way when advancing concurrently" $ \storeHandle -> do
      summary <- runMixedResumePass storeHandle 3
      summary `shouldBe` expectedMixedResumeSummary

    it "records no crash attempt against a workflow that already went terminal" $ \storeHandle -> do
      let name = requireWorkflowName "crash-race"
          wid = requireWorkflowId "cr-1"
      now <- getCurrentTime
      Right () <-
        Store.runStoreIO storeHandle $
          appendJournalEntry name wid (StepRecorded "seed" (toJSON True) now)
      -- A live instance paces normally.
      Right live <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $
            Instance.recordCrashTx "cr-1" "crash-race" "boom"
      live `shouldBe` Just 1
      -- Once terminal, the UPDATE's status guard matches no row. That is the
      -- answer, not an error: there is no live instance left to pace.
      cancelledAt <- getCurrentTime
      Right () <-
        Store.runStoreIO storeHandle $
          appendJournalEntry name wid (WorkflowCancelled cancelledAt)
      Right afterTerminal <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $
            Instance.recordCrashTx "cr-1" "crash-race" "boom"
      afterTerminal `shouldBe` Nothing

    -- The race the arm above exists for. Workflow A goes terminal inside its own
    -- run and then crashes, so the pass records its crash against a cancelled
    -- instance. The zero-row result used to fail a single-row decoder, and
    -- because the crash record sits outside the per-advance catches, the store
    -- error escaped the whole pass: `resumeWorkflowsOnce` returned Left and
    -- every remaining candidate was skipped until the next tick.
    it "survives a crash recorded against a just-cancelled workflow" $ \storeHandle -> do
      healthyCounter <- newIORef (0 :: Int)
      events <- newIORef ([] :: [ResumeLogEvent])
      let raceName = requireWorkflowName "crash-race-pass"
          raceId = requireWorkflowId "crp-1"
          healthyName = requireWorkflowName "crash-race-healthy"
          healthyId = requireWorkflowId "crh-1"
          opts =
            defaultWorkflowResumeOptions
              & #maxAttempts
              .~ 1
              & #logEvent
              .~ (\event -> modifyIORef' events (event :))
          registry =
            Map.fromList
              [ ( raceName,
                  WorkflowDef
                    ( \_ -> do
                        cancelledAt <- liftIO getCurrentTime
                        appendJournalEntry raceName raceId (WorkflowCancelled cancelledAt)
                        liftIO (throwIO SimulatedCrash) *> pure (0 :: Int)
                    )
                ),
                (healthyName, WorkflowDef (\_ -> threeStep healthyCounter))
              ]
      now <- getCurrentTime
      Right () <-
        Store.runStoreIO storeHandle $
          appendJournalEntry raceName raceId (StepRecorded "seed" (toJSON True) now)
      Right () <-
        Store.runStoreIO storeHandle $
          appendJournalEntry healthyName healthyId (StepRecorded "seed" (toJSON True) now)
      Right summary <- Store.runStoreIO storeHandle $ resumeWorkflowsOnce opts registry
      summary
        `shouldBe` emptyResumeSummary
          { discovered = 2,
            advanced = 1,
            resumed = 2,
            completed = 1,
            transientErrors = 1
          }
      -- The healthy workflow ran to completion regardless of which candidate
      -- discovery returned first, and nothing was marked failed: a workflow that
      -- is already cancelled must not also be condemned.
      readIORef healthyCounter `shouldReturn` 3
      logged <- readIORef events
      logged `shouldContain` [ResumeCrashRecordSkipped "crash-race-pass" "crp-1"]
      Right (Just raceRow) <- Store.runStoreIO storeHandle $ Instance.lookupInstance raceName raceId
      raceRow ^. #status `shouldBe` Instance.WfCancelled
      raceRow ^. #attempts `shouldBe` 0

    it "marks a crashing workflow failed and short-circuits later direct runs" $ \storeHandle -> do
      let name = requireWorkflowName "terminal-poison"
          wid = requireWorkflowId "tp-1"
          opts =
            defaultWorkflowResumeOptions
              & #maxAttempts
              .~ 1
              & #logEvent
              .~ const (pure ())
          registry = Map.singleton name (WorkflowDef (\_ -> liftIO (throwIO SimulatedCrash) *> pure (0 :: Int)))
      now <- getCurrentTime
      Right () <-
        Store.runStoreIO storeHandle $
          appendJournalEntry name wid (StepRecorded "seed" (toJSON True) now)
      Right summary <- Store.runStoreIO storeHandle $ resumeWorkflowsOnce opts registry
      failed summary `shouldBe` 1
      Right (Just row) <- Store.runStoreIO storeHandle $ Instance.lookupInstance name wid
      row ^. #status `shouldBe` Instance.WfFailed
      row ^. #attempts `shouldBe` 1
      direct <- Store.runStoreIO storeHandle $ runWorkflow name wid (step (StepName "never") (pure (1 :: Int)))
      direct `shouldBe` Right Failed
      Right recordedFailed <-
        Store.runStoreIO storeHandle $
          Store.readStreamForward (StreamName "wf:terminal-poison-tp-1") (StreamVersion 0) 10
      traverse (decodeRecorded workflowJournalCodec) (Vector.toList recordedFailed)
        `shouldSatisfy` \case
          Right events -> any (\case WorkflowFailed {} -> True; _ -> False) events
          _ -> False

    it "resurrects a failed workflow and completes without rerunning its journaled prefix" $ \storeHandle -> do
      shouldCrash <- newIORef True
      counter <- newIORef (0 :: Int)
      let name = requireWorkflowName "resurrect-complete"
          wid = requireWorkflowId "rc-1"
          opts =
            defaultWorkflowResumeOptions
              & #maxAttempts
              .~ 1
              & #logEvent
              .~ const (pure ())
          registry = Map.singleton name (WorkflowDef (\_ -> recoverableWorkflow shouldCrash counter))
      crashed <-
        try
          ( Store.runStoreIO storeHandle $
              runWorkflow name wid (recoverableWorkflow shouldCrash counter)
          ) ::
          IO (Either SomeException (Either Store.StoreError (WorkflowOutcome Int)))
      case crashed of
        Left _ -> pure ()
        Right other -> expectationFailure ("expected a simulated crash, got " <> show other)
      readIORef counter `shouldReturn` 1

      Right failedPass <- Store.runStoreIO storeHandle $ resumeWorkflowsOnce opts registry
      failed failedPass `shouldBe` 1
      Right (Just failedRow) <- Store.runStoreIO storeHandle $ Instance.lookupInstance name wid
      failedRow ^. #status `shouldBe` Instance.WfFailed

      writeIORef shouldCrash False
      resurrected <- Store.runStoreIO storeHandle $ Instance.resurrectFailedWorkflow name wid
      resurrected `shouldBe` Right Instance.WorkflowResurrected
      Right (Just revivedRow) <- Store.runStoreIO storeHandle $ Instance.lookupInstance name wid
      revivedRow ^. #status `shouldBe` Instance.WfRunning
      revivedRow ^. #attempts `shouldBe` 0
      revivedRow ^. #lastError `shouldBe` Nothing
      revivedRow ^. #nextAttemptAt `shouldBe` Nothing

      Right completedPass <- Store.runStoreIO storeHandle $ resumeWorkflowsOnce opts registry
      completed completedPass `shouldBe` 1
      readIORef counter `shouldReturn` 2
      Right (Just completedRow) <- Store.runStoreIO storeHandle $ Instance.lookupInstance name wid
      completedRow ^. #status `shouldBe` Instance.WfCompleted

    it "can fail again in the same generation after resurrection" $ \storeHandle -> do
      shouldCrash <- newIORef True
      counter <- newIORef (0 :: Int)
      let name = requireWorkflowName "resurrect-refail"
          wid = requireWorkflowId "rr-1"
          opts =
            defaultWorkflowResumeOptions
              & #maxAttempts
              .~ 1
              & #logEvent
              .~ const (pure ())
          registry = Map.singleton name (WorkflowDef (\_ -> recoverableWorkflow shouldCrash counter))
      crashed <-
        try
          ( Store.runStoreIO storeHandle $
              runWorkflow name wid (recoverableWorkflow shouldCrash counter)
          ) ::
          IO (Either SomeException (Either Store.StoreError (WorkflowOutcome Int)))
      case crashed of
        Left _ -> pure ()
        Right other -> expectationFailure ("expected a simulated crash, got " <> show other)

      Right firstFailedPass <- Store.runStoreIO storeHandle $ resumeWorkflowsOnce opts registry
      failed firstFailedPass `shouldBe` 1
      firstRevival <- Store.runStoreIO storeHandle $ Instance.resurrectFailedWorkflow name wid
      firstRevival `shouldBe` Right Instance.WorkflowResurrected
      Right secondFailedPass <- Store.runStoreIO storeHandle $ resumeWorkflowsOnce opts registry
      failed secondFailedPass `shouldBe` 1
      Right (Just refailedRow) <- Store.runStoreIO storeHandle $ Instance.lookupInstance name wid
      refailedRow ^. #status `shouldBe` Instance.WfFailed

      Right recorded <-
        Store.runStoreIO storeHandle $
          Store.readStreamForward
            (workflowGenerationStreamName name wid 0)
            (StreamVersion 0)
            10
      let failureIds =
            [ event ^. #eventId
            | event <- Vector.toList recorded,
              Right decoded <- [decodeRecorded workflowJournalCodec event],
              WorkflowFailed {} <- [decoded]
            ]
      case failureIds of
        [firstFailureId, secondFailureId] ->
          firstFailureId `shouldNotBe` secondFailureId
        other ->
          expectationFailure ("expected two failure events, got " <> show other)

      secondRevival <- Store.runStoreIO storeHandle $ Instance.resurrectFailedWorkflow name wid
      secondRevival `shouldBe` Right Instance.WorkflowResurrected

    it "guards resurrection and revives a failed child link transactionally" $ \storeHandle -> do
      let runningName = requireWorkflowName "resurrect-running"
          runningId = requireWorkflowId "running-1"
          missingName = requireWorkflowName "resurrect-missing"
          missingId = requireWorkflowId "missing-1"
          childName = requireWorkflowName "resurrect-child"
          childId = requireWorkflowId "child-1"
      now <- getCurrentTime
      Right () <-
        Store.runStoreIO storeHandle $
          appendJournalEntry runningName runningId (StepRecorded "seed" (toJSON True) now)
      runningOutcome <- Store.runStoreIO storeHandle $ Instance.resurrectFailedWorkflow runningName runningId
      runningOutcome `shouldBe` Right Instance.WorkflowNotFailed
      missingOutcome <- Store.runStoreIO storeHandle $ Instance.resurrectFailedWorkflow missingName missingId
      missingOutcome `shouldBe` Right Instance.WorkflowNotFound

      Right childMarkedFailed <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $ do
            Child.registerChildTx
              "child-1"
              "resurrect-child"
              "parent-1"
              "resurrect-parent"
              "child:child-1:result"
            Child.markChildFailedTx "child-1" "resurrect-child" "simulated terminal failure"
      childMarkedFailed `shouldBe` True
      Right () <-
        Store.runStoreIO storeHandle $
          appendJournalEntry childName childId (WorkflowFailed "simulated terminal failure" now)

      childOutcome <- Store.runStoreIO storeHandle $ Instance.resurrectFailedWorkflow childName childId
      childOutcome `shouldBe` Right Instance.WorkflowResurrected
      Right (Just childRow) <- Store.runStoreIO storeHandle $ Child.lookupChild "child-1" "resurrect-child"
      childRow ^. #status `shouldBe` Child.Running
      childRow ^. #result `shouldBe` Nothing
      childRow ^. #failureReason `shouldBe` Nothing
      childRow ^. #completedAt `shouldBe` Nothing

    it "classifies thrown store errors as transient without consuming attempts" $ \storeHandle -> do
      let name = requireWorkflowName "transient"
          wid = requireWorkflowId "tr-1"
          opts = defaultWorkflowResumeOptions & #logEvent .~ const (pure ())
          registry =
            Map.singleton name $
              WorkflowDef
                ( \_ -> do
                    _ <- throwError (Store.ConnectionLost "boom")
                    pure (0 :: Int)
                )
      now <- getCurrentTime
      Right () <-
        Store.runStoreIO storeHandle $
          appendJournalEntry name wid (StepRecorded "seed" (toJSON True) now)
      Right summary <- Store.runStoreIO storeHandle $ resumeWorkflowsOnce opts registry
      transientErrors summary `shouldBe` 1
      failed summary `shouldBe` 0
      Right (Just row) <- Store.runStoreIO storeHandle $ Instance.lookupInstance name wid
      row ^. #attempts `shouldBe` 0
      row ^. #status `shouldBe` Instance.WfRunning

    it "keeps the fixed-poll loop alive when one pass contains a poison workflow" $ \storeHandle -> do
      done <- newEmptyMVar
      healthyCounter <- newIORef (0 :: Int)
      let poisonName = requireWorkflowName "fixed-loop-poison"
          poisonId = requireWorkflowId "flp-1"
          healthyName = requireWorkflowName "fixed-loop-healthy"
          healthyId = requireWorkflowId "flh-1"
          opts =
            defaultWorkflowResumeOptions
              & #pollInterval
              .~ 50_000
              & #maxAttempts
              .~ 1
              & #logEvent
              .~ const (pure ())
          healthyBody = threeStepThenSignal healthyCounter done
          registry =
            Map.fromList
              [ (poisonName, WorkflowDef (\_ -> liftIO (throwIO SimulatedCrash) *> pure (0 :: Int))),
                (healthyName, WorkflowDef (\_ -> healthyBody))
              ]
      now <- getCurrentTime
      Right () <-
        Store.runStoreIO storeHandle $
          appendJournalEntry poisonName poisonId (StepRecorded "seed" (toJSON True) now)
      crashed <-
        try
          ( Store.runStoreIO storeHandle $
              runWorkflow healthyName healthyId (crashAfterStep1 healthyCounter)
          ) ::
          IO (Either SomeException (Either Store.StoreError (WorkflowOutcome (Int, Int, Int))))
      case crashed of
        Left _ -> pure ()
        Right other -> expectationFailure ("expected a simulated crash, got " <> show other)
      worker <- forkIO (void (Store.runStoreIO storeHandle (runWorkflowResumeWorkerWith opts registry)))
      completed <- timeout 5_000_000 (takeMVar done)
      status <- threadStatus worker
      killThread worker
      completed `shouldBe` Just ()
      status `shouldSatisfy` \case
        ThreadFinished -> False
        ThreadDied -> False
        _ -> True

    it "claims one workflow instance for a single live owner and releases it" $ \storeHandle -> do
      let name = requireWorkflowName "lease-claim"
          wid = requireWorkflowId "lc-1"
      Right claimedA <- Store.runStoreIO storeHandle $ Instance.claimInstance "owner-a" 30 name wid
      claimedA `shouldBe` Instance.ClaimAcquired
      Right claimedB <- Store.runStoreIO storeHandle $ Instance.claimInstance "owner-b" 30 name wid
      claimedB `shouldBe` Instance.ClaimLeaseHeld
      Right () <- Store.runStoreIO storeHandle $ Instance.releaseInstance "owner-a" False name wid
      Right claimedBAfterRelease <- Store.runStoreIO storeHandle $ Instance.claimInstance "owner-b" 30 name wid
      claimedBAfterRelease `shouldBe` Instance.ClaimAcquired

    it "lets an expired workflow lease be taken and resets attempts on progressed release" $ \storeHandle -> do
      let name = requireWorkflowName "lease-expire"
          wid = requireWorkflowId "le-1"
      Right claimedA <- Store.runStoreIO storeHandle $ Instance.claimInstance "owner-a" 30 name wid
      claimedA `shouldBe` Instance.ClaimAcquired
      Right attempt <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $
            Instance.recordCrashTx "le-1" "lease-expire" "boom"
      attempt `shouldBe` Just 1
      Right () <- Store.runStoreIO storeHandle $ Instance.releaseInstance "owner-a" False name wid
      Right pacedClaim <- Store.runStoreIO storeHandle $ Instance.claimInstance "owner-b" 30 name wid
      pacedClaim `shouldBe` Instance.ClaimPaced
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $
            Tx.sql "UPDATE keiro.keiro_workflows SET lease_expires_at = now() - interval '1 second', next_attempt_at = now() - interval '1 second' WHERE workflow_id = 'le-1' AND workflow_name = 'lease-expire'"
      Right claimedB <- Store.runStoreIO storeHandle $ Instance.claimInstance "owner-b" 30 name wid
      claimedB `shouldBe` Instance.ClaimAcquired
      Right () <- Store.runStoreIO storeHandle $ Instance.releaseInstance "owner-b" True name wid
      Right (Just row) <- Store.runStoreIO storeHandle $ Instance.lookupInstance name wid
      row ^. #attempts `shouldBe` 0
      row ^. #lastError `shouldBe` Nothing
      row ^. #nextAttemptAt `shouldBe` Nothing
      row ^. #leasedBy `shouldBe` Nothing

    it "skips a resume candidate held by another live lease owner" $ \storeHandle -> do
      ran <- newIORef False
      let name = requireWorkflowName "lease-skip"
          wid = requireWorkflowId "ls-1"
          registry =
            Map.singleton name $
              WorkflowDef
                ( \_ -> do
                    liftIO (writeIORef ran True)
                    pure (0 :: Int)
                )
      now <- getCurrentTime
      Right () <-
        Store.runStoreIO storeHandle $
          appendJournalEntry name wid (StepRecorded "seed" (toJSON True) now)
      Right foreignClaim <- Store.runStoreIO storeHandle $ Instance.claimInstance "foreign-owner" 30 name wid
      foreignClaim `shouldBe` Instance.ClaimAcquired
      Right summary <- Store.runStoreIO storeHandle $ resumeWorkflowsOnce defaultWorkflowResumeOptions registry
      summary
        `shouldBe` emptyResumeSummary
          { discovered = 1,
            leaseSkipped = 1
          }
      readIORef ran `shouldReturn` False

    -- M4: resume on an already-completed workflow is a genuine no-op.
    it "discovers nothing for an already-completed workflow and is stable" $ \storeHandle -> do
      counter <- newIORef (0 :: Int)
      let name = requireWorkflowName "done-demo"
          wid = requireWorkflowId "dd-1"
      done <- Store.runStoreIO storeHandle $ runWorkflow name wid (threeStep counter)
      done `shouldBe` Right (Completed (1, 2, 3))
      readIORef counter >>= \c -> c `shouldBe` 3
      let registry = Map.singleton name (WorkflowDef (\_wid -> threeStep counter))
      Right summary1 <-
        Store.runStoreIO storeHandle $ resumeWorkflowsOnce defaultWorkflowResumeOptions registry
      summary1 `shouldBe` emptyResumeSummary
      Right summary2 <-
        Store.runStoreIO storeHandle $ resumeWorkflowsOnce defaultWorkflowResumeOptions registry
      summary2 `shouldBe` emptyResumeSummary
      readIORef counter >>= \c -> c `shouldBe` 3

  describe "Keiro.Workflow lease renewal" $ around (withFreshStore fixture) $ do
    it "renews before a slow fresh step so the original lease cannot be stolen" $ \storeHandle -> do
      attemptedClaim <- newIORef Nothing
      let name = requireWorkflowName "lease-heartbeat"
          wid = requireWorkflowId "heartbeat-1"
          runOpts =
            defaultWorkflowRunOptions
              & #leaseHeartbeat
              .~ Just LeaseHeartbeat {owner = "owner-a", ttl = 60}
          body =
            step (StepName "slow-boundary") $ do
              liftIO (threadDelay 300_000)
              claimed <-
                Instance.claimInstance
                  "owner-b"
                  60
                  name
                  wid
              liftIO (writeIORef attemptedClaim (Just claimed))
              pure (claimed == Instance.ClaimAcquired)
      Right claimedA <- Store.runStoreIO storeHandle $ Instance.claimInstance "owner-a" 0.2 name wid
      claimedA `shouldBe` Instance.ClaimAcquired
      outcome <- Store.runStoreIO storeHandle $ runWorkflowWith runOpts name wid body
      outcome `shouldBe` Right (Completed False)
      readIORef attemptedClaim `shouldReturn` Just Instance.ClaimLeaseHeld
      Right (Just row) <- Store.runStoreIO storeHandle $ Instance.lookupInstance name wid
      row ^. #leasedBy `shouldBe` Just "owner-a"

    it "stops at a lost lease boundary and the resume worker records no crash" $ \storeHandle -> do
      let directName = requireWorkflowName "lease-lost-direct"
          directId = requireWorkflowId "lost-direct-1"
          directOpts =
            defaultWorkflowRunOptions
              & #leaseHeartbeat
              .~ Just LeaseHeartbeat {owner = "owner-a", ttl = 60}
      now <- getCurrentTime
      Right () <-
        Store.runStoreIO storeHandle $
          appendJournalEntry directName directId (StepRecorded "seed" (toJSON True) now)
      Right claimedA <- Store.runStoreIO storeHandle $ Instance.claimInstance "owner-a" 60 directName directId
      claimedA `shouldBe` Instance.ClaimAcquired
      leaseUntil <- addUTCTime 60 <$> getCurrentTime
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $
            Tx.statement
              ("lost-direct-1", "lease-lost-direct", "owner-b", leaseUntil)
              forceWorkflowLeaseStmt
      firstDirectEffect <- newIORef (0 :: Int)
      secondDirectEffect <- newIORef (0 :: Int)
      direct <-
        try
          ( Store.runStoreIO storeHandle $
              runWorkflowWith directOpts directName directId $ do
                _ <- step (StepName "first") (liftIO (incrementAndRead firstDirectEffect))
                step (StepName "second") (liftIO (incrementAndRead secondDirectEffect))
          ) ::
          IO
            ( Either
                WorkflowLeaseLost
                (Either Store.StoreError (WorkflowOutcome Int))
            )
      direct `shouldBe` Left WorkflowLeaseLost
      readIORef firstDirectEffect `shouldReturn` 0
      readIORef secondDirectEffect `shouldReturn` 0
      directFinishedAt <- getCurrentTime
      Right () <-
        Store.runStoreIO storeHandle $
          appendJournalEntry directName directId (WorkflowCompleted directFinishedAt)

      firstWorkerEffect <- newIORef (0 :: Int)
      secondWorkerEffect <- newIORef (0 :: Int)
      let workerName = requireWorkflowName "lease-lost-worker"
          workerId = requireWorkflowId "lost-worker-1"
          workerOpts =
            defaultWorkflowResumeOptions
              & #logEvent
              .~ const (pure ())
          registry =
            Map.singleton workerName $
              WorkflowDef $ \_ -> do
                _ <-
                  step (StepName "first") $ do
                    value <- liftIO (incrementAndRead firstWorkerEffect)
                    expires <- liftIO (addUTCTime 60 <$> getCurrentTime)
                    Store.runTransaction $
                      Tx.statement
                        ("lost-worker-1", "lease-lost-worker", "owner-b", expires)
                        forceWorkflowLeaseStmt
                    pure value
                step (StepName "second") (liftIO (incrementAndRead secondWorkerEffect))
      Right () <-
        Store.runStoreIO storeHandle $
          appendJournalEntry workerName workerId (StepRecorded "seed" (toJSON True) now)
      Right summary <- Store.runStoreIO storeHandle $ resumeWorkflowsOnce workerOpts registry
      summary
        `shouldBe` emptyResumeSummary
          { discovered = 1,
            leaseSkipped = 1
          }
      readIORef firstWorkerEffect `shouldReturn` 1
      readIORef secondWorkerEffect `shouldReturn` 0
      Right (Just row) <- Store.runStoreIO storeHandle $ Instance.lookupInstance workerName workerId
      row ^. #attempts `shouldBe` 0
      row ^. #leasedBy `shouldBe` Just "owner-b"

  describe "Keiro.Workflow continue-as-new" $ around (withFreshStore fixture) $ do
    -- EP-48 headline proof (Checks 1 & 2): a 300-step rolling-total workflow that
    -- rotates every 50 steps keeps each physical generation journal bounded by
    -- K = rotateEvery + 2 (at most rotateEvery work steps + the one seed step that
    -- opened the generation + the one terminal marker), yet returns the correct
    -- final total. A single non-rotating run would put all 300 steps on one
    -- journal and the per-generation `<= K` bound would fail.
    it "rotates a long workflow, bounds each generation, and returns the correct total" $ \storeHandle -> do
      counter <- newIORef (0 :: Int)
      let name = requireWorkflowName "roller"
          wid = requireWorkflowId "r-1"
          rotateEvery = 50 :: Int
          total = 300 :: Int
          k = rotateEvery + 2
          body = rollingTotal counter rotateEvery total
          -- Re-invoke runWorkflow until it Completes; each call resolves and
          -- advances the current generation, exactly as the resume worker does.
          drive :: Int -> IO Int
          drive budget
            | budget <= 0 =
                expectationFailure "workflow did not complete within the rotation budget" >> pure (-1)
            | otherwise = do
                outcome <- Store.runStoreIO storeHandle (runWorkflow name wid body)
                case outcome of
                  Right ContinuedAsNew -> drive (budget - 1)
                  Right (Completed t) -> pure t
                  other -> expectationFailure ("unexpected outcome: " <> show other) >> pure (-1)
      -- The first invocation rotates (generation 0 did rotateEvery steps).
      firstOutcome <- Store.runStoreIO storeHandle (runWorkflow name wid body)
      firstOutcome `shouldBe` Right ContinuedAsNew
      -- Drive the remaining generations to completion (bounded passes).
      finalTotal <- drive (total `div` rotateEvery + 3)
      -- Check 2: correct result, and each side effect ran exactly once.
      finalTotal `shouldBe` total
      readIORef counter >>= (`shouldBe` total)
      -- The workflow rotated to its final generation (300/50 = 6 generations: 0..5).
      Right gen <- Store.runStoreIO storeHandle (currentGeneration name wid)
      gen `shouldBe` (total `div` rotateEvery - 1)
      -- Check 1: every generation's physical journal is bounded by K, and the
      -- total is split ACROSS generations (bounded per generation, not in
      -- aggregate). Each generation holds exactly 1 seed + rotateEvery work + 1
      -- marker = K events, so the sum is total + 2 per generation.
      lengths <-
        traverse
          ( \g -> do
              let streamName = workflowGenerationStreamName name wid g
              Right evs <- Store.runStoreIO storeHandle (Store.readStreamForward streamName (StreamVersion 0) 1000)
              pure (Vector.length evs)
          )
          [0 .. gen]
      for_ lengths (`shouldSatisfy` (<= k))
      sum lengths `shouldBe` (total + 2 * (gen + 1))
      -- The first generation ends with a rotation marker; the last with a
      -- completion marker.
      Right gen0evs <- Store.runStoreIO storeHandle (Store.readStreamForward (workflowGenerationStreamName name wid 0) (StreamVersion 0) 1000)
      (decodeRecorded workflowJournalCodec <$> Vector.toList gen0evs)
        `shouldSatisfy` any
          ( \case
              Right (WorkflowContinuedAsNew 1 _) -> True
              _ -> False
          )
      Right lastEvs <- Store.runStoreIO storeHandle (Store.readStreamForward (workflowGenerationStreamName name wid gen) (StreamVersion 0) 1000)
      (decodeRecorded workflowJournalCodec <$> Vector.toList lastEvs)
        `shouldSatisfy` any
          ( \case
              Right (WorkflowCompleted _) -> True
              _ -> False
          )

    -- EP-48 Check 3: discovery and resume follow the CURRENT generation. After a
    -- rotation the rotated (newer) generation is unfinished and discoverable —
    -- the older generation's WorkflowContinuedAsNew marker does NOT mask it — and
    -- the resume worker drives the rotated generation forward to completion.
    it "rediscovers and resumes a rotated workflow on its current generation" $ \storeHandle -> do
      counter <- newIORef (0 :: Int)
      let name = requireWorkflowName "roller2"
          wid = requireWorkflowId "r-2"
          rotateEvery = 50 :: Int
          total = 150 :: Int
          registry = Map.singleton name (WorkflowDef (\_ -> rollingTotal counter rotateEvery total))
          resumeUntilDone :: Int -> IO ()
          resumeUntilDone budget
            | budget <= 0 = expectationFailure "resume did not complete the rotated workflow"
            | otherwise = do
                Right summary <-
                  Store.runStoreIO storeHandle (resumeWorkflowsOnce defaultWorkflowResumeOptions registry)
                if completed summary == 1 then pure () else resumeUntilDone (budget - 1)
      -- First run rotates onto generation 1.
      firstOutcome <- Store.runStoreIO storeHandle (runWorkflow name wid (rollingTotal counter rotateEvery total))
      firstOutcome `shouldBe` Right ContinuedAsNew
      -- The rotated current generation (1) is unfinished and discoverable.
      now <- getCurrentTime
      Right unfinished <- Store.runStoreIO storeHandle (findUnfinishedWorkflowIds now)
      unfinished `shouldBe` [("r-2", "roller2")]
      -- The resume worker drives the rotated generation(s) to completion.
      resumeUntilDone (total `div` rotateEvery + 3)
      readIORef counter >>= (`shouldBe` total)
      -- Finished: discovery now reports nothing for it.
      finalNow <- getCurrentTime
      Right finalUnfinished <- Store.runStoreIO storeHandle (findUnfinishedWorkflowIds finalNow)
      finalUnfinished `shouldBe` []

  describe "Keiro.Workflow patch API" $ around (withFreshStore fixture) $ do
    it "an in-flight instance observes the OLD branch; a fresh instance the NEW branch; the decision is journaled once and stable" $ \storeHandle -> do
      counter <- newIORef (0 :: Int)
      let name = requireWorkflowName "patchwf"
          inflight = requireWorkflowId "inflight-1"
          fresh = requireWorkflowId "fresh-1"
          patchOptions = defaultWorkflowRunOptions & #activePatches .~ Set.singleton fraudPatchId

      -- 1. Run the in-flight instance to a suspension under the PRE-patch code.
      pre <- Store.runStoreIO storeHandle $ runWorkflow name inflight (prePatchWorkflow counter)
      pre `shouldBe` Right Suspended

      -- 2. Redeploy: re-run the SAME instance id under the POST-patch code. It
      --    already journaled reserve-inventory, so it is in flight -> False.
      r1 <- Store.runStoreIO storeHandle $ runWorkflowWith patchOptions name inflight (postPatchWorkflow counter)
      r1 `shouldBe` Right (Completed "old-branch")

      -- 3. Replay the in-flight instance again: same OLD branch, every time.
      r2 <- Store.runStoreIO storeHandle $ runWorkflowWith patchOptions name inflight (postPatchWorkflow counter)
      r2 `shouldBe` Right (Completed "old-branch")

      -- 4. A fresh instance under the POST-patch code takes the NEW branch.
      f1 <- Store.runStoreIO storeHandle $ runWorkflowWith patchOptions name fresh (postPatchWorkflow counter)
      f1 `shouldBe` Right (Completed "new-branch")
      -- and stays on the new branch on replay.
      f2 <- Store.runStoreIO storeHandle $ runWorkflowWith patchOptions name fresh (postPatchWorkflow counter)
      f2 `shouldBe` Right (Completed "new-branch")

      -- 5. The patch decision is journaled exactly once per instance, with the
      --    expected Bool, on the patch:<id> key.
      Right inflightJournal <-
        Store.runStoreIO storeHandle $
          Store.readStreamForward (StreamName "wf:patchwf-inflight-1") (StreamVersion 0) 20
      let inflightDecisions =
            [ v
            | Right ev <- map (decodeRecorded workflowJournalCodec) (Vector.toList inflightJournal),
              StepRecorded k v _ <- [ev],
              k == patchStepName fraudPatchId
            ]
      inflightDecisions `shouldBe` [toJSON False]

      Right freshJournal <-
        Store.runStoreIO storeHandle $
          Store.readStreamForward (StreamName "wf:patchwf-fresh-1") (StreamVersion 0) 20
      let freshDecisions =
            [ v
            | Right ev <- map (decodeRecorded workflowJournalCodec) (Vector.toList freshJournal),
              StepRecorded k v _ <- [ev],
              k == patchStepName fraudPatchId
            ]
      freshDecisions `shouldBe` [toJSON True]
      let freshPatchSets =
            [ v
            | Right ev <- map (decodeRecorded workflowJournalCodec) (Vector.toList freshJournal),
              StepRecorded k v _ <- [ev],
              k == patchSetStepName
            ]
      freshPatchSets `shouldBe` [toJSON [unPatchId fraudPatchId]]

    it "a fresh instance suspended before its patch call still takes the NEW branch" $ \storeHandle -> do
      counter <- newIORef (0 :: Int)
      let name = requireWorkflowName "patch-after-suspend"
          wid = requireWorkflowId "pas-1"
          patchOptions = defaultWorkflowRunOptions & #activePatches .~ Set.singleton fraudPatchId
      Right Suspended <-
        Store.runStoreIO storeHandle $
          runWorkflowWith patchOptions name wid (postPatchAfterSuspendWorkflow counter)
      now <- getCurrentTime
      Right () <-
        Store.runStoreIO storeHandle $
          appendJournalEntry name wid (StepRecorded "awk:gate" Aeson.Null now)
      resumed <-
        Store.runStoreIO storeHandle $
          runWorkflowWith patchOptions name wid (postPatchAfterSuspendWorkflow counter)
      resumed `shouldBe` Right (Completed "new-branch")

    it "an in-flight instance with only wake-source completions stays on the OLD branch" $ \storeHandle -> do
      let name = requireWorkflowName "patch-wake-only"
          wid = requireWorkflowId "pwo-1"
          patchOptions = defaultWorkflowRunOptions & #activePatches .~ Set.singleton fraudPatchId
      Right Suspended <- Store.runStoreIO storeHandle $ runWorkflow name wid prePatchWakeOnlyWorkflow
      now <- getCurrentTime
      Right () <-
        Store.runStoreIO storeHandle $
          appendJournalEntry name wid (StepRecorded "awk:gate" Aeson.Null now)
      resumed <-
        Store.runStoreIO storeHandle $
          runWorkflowWith patchOptions name wid postPatchWakeOnlyWorkflow
      resumed `shouldBe` Right (Completed "old-branch")

    it "records the active patch set again for a fresh rotated generation" $ \storeHandle -> do
      let name = requireWorkflowName "patch-rotating"
          wid = requireWorkflowId "pr-1"
          patchOptions = defaultWorkflowRunOptions & #activePatches .~ Set.singleton fraudPatchId
      first <- Store.runStoreIO storeHandle $ runWorkflowWith patchOptions name wid rotatingPatchWorkflow
      first `shouldBe` Right ContinuedAsNew
      second <- Store.runStoreIO storeHandle $ runWorkflowWith patchOptions name wid rotatingPatchWorkflow
      second `shouldBe` Right (Completed "new-branch")
      Right gen1Journal <-
        Store.runStoreIO storeHandle $
          Store.readStreamForward (workflowGenerationStreamName name wid 1) (StreamVersion 0) 20
      let gen1PatchSets =
            [ v
            | Right ev <- map (decodeRecorded workflowJournalCodec) (Vector.toList gen1Journal),
              StepRecorded k v _ <- [ev],
              k == patchSetStepName
            ]
      gen1PatchSets `shouldBe` [toJSON [unPatchId fraudPatchId]]

  describe "Keiro.Workflow patch recording at rotation" $ around (withFreshStore fixture) $ do
    it "keeps the active patch after a wake append lands before the first rotated run" $ \storeHandle -> do
      let name = requireWorkflowName "patch-rotation-race"
          wid = requireWorkflowId "prr-1"
          patchOptions =
            defaultWorkflowRunOptions
              & #activePatches
              .~ Set.singleton fraudPatchId
          generationOneStream = workflowGenerationStreamName name wid 1

      first <-
        Store.runStoreIO storeHandle $
          runWorkflowWith patchOptions name wid rotatingPatchWorkflow
      first `shouldBe` Right ContinuedAsNew
      Right patchSetRecorded <-
        Store.runStoreIO storeHandle $
          stepExists name wid 1 patchSetStepName
      patchSetRecorded `shouldBe` True

      now <- getCurrentTime
      Right () <-
        Store.runStoreIO storeHandle $
          appendJournalEntry
            name
            wid
            ( StepRecorded
                "awk:11111111-1111-1111-1111-111111111111"
                (toJSON True)
                now
            )

      second <-
        Store.runStoreIO storeHandle $
          runWorkflowWith patchOptions name wid rotatingPatchWorkflow
      second `shouldBe` Right (Completed "new-branch")
      replayed <-
        Store.runStoreIO storeHandle $
          runWorkflowWith patchOptions name wid rotatingPatchWorkflow
      replayed `shouldBe` Right (Completed "new-branch")

      Right generationOneJournal <-
        Store.runStoreIO storeHandle $
          Store.readStreamForward generationOneStream (StreamVersion 0) 20
      let decoded =
            map (decodeRecorded workflowJournalCodec) (Vector.toList generationOneJournal)
          patchSets =
            [ value
            | Right (StepRecorded key value _) <- decoded,
              key == patchSetStepName
            ]
          decisions =
            [ value
            | Right (StepRecorded key value _) <- decoded,
              key == patchStepName fraudPatchId
            ]
      patchSets `shouldBe` [toJSON [unPatchId fraudPatchId]]
      decisions `shouldBe` [toJSON True]

  describe "Keiro.Wake" $ around (withFreshStore fixture) $ do
    -- EP-50: the wake primitive over kiroku's existing per-store notifier.
    it "returns WokenByTimeout when idle (no append)" $ \store -> do
      wake <- wakeSignalFromStore store
      reason <- waitForWake wake 200000 -- 200 ms
      reason `shouldBe` WokenByTimeout

    it "returns WokenByNotify promptly after a real append" $ \store -> do
      wake <- wakeSignalFromStore store
      -- A real append bumps the streams row and fires kiroku's NOTIFY on
      -- kiroku.events; the store's notifier ticks the broadcast channel.
      now <- getCurrentTime
      Right () <-
        Store.runStoreIO store $
          appendJournalEntry (requireWorkflowName "wakedemo") (requireWorkflowId "w1") (StepRecorded "s" (toJSON True) now)
      reason <- waitForWake wake 5000000 -- generous 5 s ceiling; the round-trip is milliseconds
      reason `shouldBe` WokenByNotify

    it "neverWake always returns WokenByTimeout" $ \_store -> do
      reason <- waitForWake neverWake 100000
      reason `shouldBe` WokenByTimeout

  describe "Keiro.Workflow push latency (EP-50)" $ around (withFreshStore fixture) $ do
    -- The user-visible win: a gated workflow resumes within sub-second of the
    -- gate append, under a deliberately large (10 s) fallback — so a pass that
    -- resumes it sub-second can only have been woken by the NOTIFY, not the poll.
    it "resumes a gated workflow sub-second after the gate append (10s fallback)" $ \store -> do
      done <- newEmptyMVar
      let name = requireWorkflowName "pushwf"
          wid = requireWorkflowId "p-1"
          registry = Map.singleton name (WorkflowDef (\_ -> gateThenSignal done))
          opts = defaultWorkflowResumeOptions & #pollInterval .~ 10000000 -- 10 s fallback
      first <- Store.runStoreIO store (runWorkflow name wid (gateThenSignal done))
      first `shouldBe` Right Suspended
      worker <- forkIO (runWorkflowResumeWorkerPush store opts registry)
      -- Let the worker start, duplicate the tick channel, and park in its wait
      -- before we append, so the gate's NOTIFY cannot be missed.
      threadDelay 250000
      now <- getCurrentTime
      Right () <-
        Store.runStoreIO store $
          appendJournalEntry name wid (StepRecorded "awk:gate" (toJSON ()) now)
      resumed <- timeout 5000000 (takeMVar done)
      t1 <- getCurrentTime
      killThread worker
      resumed `shouldBe` Just ()
      let latency = realToFrac (diffUTCTime t1 now) :: Double
      latency `shouldSatisfy` (< 1.0)

    it "logs a failed push pass and keeps draining after the store recovers" $ \store -> do
      done <- newEmptyMVar
      logs <- newIORef []
      let name = requireWorkflowName "push-recover"
          wid = requireWorkflowId "pr-1"
          registry = Map.singleton name (WorkflowDef (\_ -> gateThenSignal done))
          opts =
            defaultWorkflowResumeOptions
              & #pollInterval
              .~ 100_000
              & #logEvent
              .~ \event -> modifyIORef' logs (<> [event])
          waitForPassFailure = timeout 5_000_000 $ do
            let go = do
                  seen <- readIORef logs
                  if any isPassFailure seen
                    then pure ()
                    else threadDelay 20_000 >> go
            go
          isPassFailure = \case
            ResumePassFailed {} -> True
            _ -> False
      first <- Store.runStoreIO store (runWorkflow name wid (gateThenSignal done))
      first `shouldBe` Right Suspended
      -- Break the table discovery itself reads, so every pass fails outright.
      -- (Hiding keiro_workflow_steps no longer suffices: under exact discovery
      -- the parked workflow is not returned, so a pass never reaches it.)
      Right () <-
        Store.runStoreIO store $
          Store.runTransaction $
            Tx.sql "ALTER TABLE keiro.keiro_workflows RENAME TO keiro_workflows_hidden"
      worker <- forkIO (runWorkflowResumeWorkerPush store opts registry)
      logged <- waitForPassFailure
      logged `shouldBe` Just ()
      Right () <-
        Store.runStoreIO store $
          Store.runTransaction $
            Tx.sql "ALTER TABLE keiro.keiro_workflows_hidden RENAME TO keiro_workflows"
      now <- getCurrentTime
      Right () <-
        Store.runStoreIO store $
          appendJournalEntry name wid (StepRecorded "awk:gate" (toJSON ()) now)
      resumed <- timeout 5_000_000 (takeMVar done)
      status <- threadStatus worker
      killThread worker
      resumed `shouldBe` Just ()
      status `shouldSatisfy` \case
        ThreadFinished -> False
        ThreadDied -> False
        _ -> True

  describe "Keiro.Workflow push fallback (EP-50)" $ around (withFreshStore fixture) $ do
    -- Push is strictly an optimization: with the worker on 'neverWake' (every
    -- NOTIFY dropped) and a small fallback, the gated workflow still drains on
    -- the durable poll.
    it "still drains on the fallback timeout when no notification is delivered" $ \store -> do
      done <- newEmptyMVar
      let name = requireWorkflowName "fallbackwf"
          wid = requireWorkflowId "f-1"
          registry = Map.singleton name (WorkflowDef (\_ -> gateThenSignal done))
          onePass = void (Store.runStoreIO store (resumeWorkflowsOnce defaultWorkflowResumeOptions registry))
      first <- Store.runStoreIO store (runWorkflow name wid (gateThenSignal done))
      first `shouldBe` Right Suspended
      worker <- forkIO (runPollLoopWith neverWake 200000 onePass) -- 200 ms fallback, no notifications
      now <- getCurrentTime
      Right () <-
        Store.runStoreIO store $
          appendJournalEntry name wid (StepRecorded "awk:gate" (toJSON ()) now)
      resumed <- timeout 5000000 (takeMVar done)
      killThread worker
      resumed `shouldBe` Just ()

  describe "Shard lease" $ around (withFreshStore fixture) $ do
    -- EP-51 M2: claim / renew / release / expiry at the SQL layer, with explicit
    -- `now` timestamps standing in for the passage of time (no workers yet). The
    -- exclusion guarantee is the FOR UPDATE SKIP LOCKED claim; disjointness and
    -- failover are both observable purely from the lease table.
    let subName = SubscriptionName "orders-shard"
        wA = WorkerId sampleUuid
        wB = WorkerId sampleUuid2
        ttl = 30 :: NominalDiffTime
        t0 = UTCTime (ModifiedJulianDay 60000) (secondsToDiffTime 0)
        tExpired = addUTCTime 60 t0 -- past A's 30 s lease
        shardOpts = defaultShardedWorkerOptions (Category (CategoryName "orders")) 4
    it "observes ownership failover and lease ages without changing workers" $ \store -> do
      now <- getCurrentTime
      Right _ <- Store.runStoreIO store $ Store.runTransaction $ do
        ensureShardRows subName 4
        ensureShardRows (SubscriptionName "other-shard") 2
        claimShardsTx subName wA 4 now ttl
      Right first <- Store.runStoreIO store (shardOwnershipView subName)
      map (^. #owner) (first ^. #buckets) `shouldBe` replicate 4 (Just wA)
      map (leaseStateAt (first ^. #observedAt)) (first ^. #buckets) `shouldBe` replicate 4 LeaseLive
      map (leaseAgeAt (first ^. #observedAt)) (first ^. #buckets) `shouldBe` replicate 4 (Just (diffUTCTime (first ^. #observedAt) now))
      Right _ <- Store.runStoreIO store $ Store.runTransaction $ claimShardsTx subName wB 4 (addUTCTime 60 now) ttl
      Right second <- Store.runStoreIO store (shardOwnershipView subName)
      map (^. #owner) (second ^. #buckets) `shouldBe` replicate 4 (Just wB)
      Right listing <- Store.runStoreIO store listShardedSubscriptions
      let summaries = listing ^. #subscriptions
      map (^. #bucketsTotal) summaries `shouldBe` [4, 2]
      map (^. #bucketsLive) summaries `shouldBe` [4, 0]
      map (^. #liveOwners) summaries `shouldBe` [1, 0]
      Right () <- Store.runStoreIO store $ Store.runTransaction $ releaseShardsTx subName wB [0]
      Right released <- Store.runStoreIO store (shardOwnershipView subName)
      map (leaseAgeAt (released ^. #observedAt)) (take 1 (released ^. #buckets)) `shouldBe` [Nothing]

    it "validates sharded worker options before startup" $ \_store -> do
      shouldBeRight_ (mkShardedWorkerOptions shardOpts)
      mkShardedWorkerOptions (shardOpts & #shardCount .~ (fromIntegral (maxBound :: Int32) + 1))
        `shouldBeLeft` InvalidShardCount (fromIntegral (maxBound :: Int32) + 1)
      mkShardedWorkerOptions (shardOpts & #shardCount .~ 0)
        `shouldBeLeft` InvalidShardCount 0
      mkShardedWorkerOptions (shardOpts & #leaseTtl .~ 0)
        `shouldBeLeft` InvalidShardLeaseTtl 0
      mkShardedWorkerOptions (shardOpts & #renewInterval .~ 0)
        `shouldBeLeft` InvalidShardRenewInterval 0
      mkShardedWorkerOptions (shardOpts & #leaseTtl .~ 10 & #renewInterval .~ 10)
        `shouldBeLeft` InvalidShardLeaseRenewInterval 10 10
      mkShardedWorkerOptions (shardOpts & #batchSize .~ 0)
        `shouldBeLeft` InvalidShardBatchSize 0
      mkShardedWorkerOptions (shardOpts & #bufferSize .~ 0)
        `shouldBeLeft` InvalidShardBufferSize 0
      mkShardedWorkerOptions (shardOpts & #handlerRetryDelay .~ KirokuSub.RetryDelay (-1))
        `shouldBeLeft` InvalidShardHandlerRetryDelay (KirokuSub.RetryDelay (-1))
      mkShardedWorkerOptions (shardOpts & #retryPolicy .~ KirokuSub.RetryPolicy 0)
        `shouldBeLeft` InvalidShardRetryMaxAttempts 0

    it "ensureShardRows populates N rows once (idempotent on re-run)" $ \store -> do
      Right () <- Store.runStoreIO store $ Store.runTransaction $ do
        ensureShardRows subName 4
        ensureShardRows subName 4
      Right rows <- Store.runStoreIO store $ Store.runTransaction (listShardOwnership subName)
      map (\(b, _, _) -> b) rows `shouldBe` [0, 1, 2, 3]
      all (\(_, o, _) -> isNothing o) rows `shouldBe` True

    it "worker A claims all N when free; B claims 0 while A holds valid leases" $ \store -> do
      Right claimedA <- Store.runStoreIO store $ Store.runTransaction $ do
        ensureShardRows subName 4
        claimShardsTx subName wA 4 t0 ttl
      claimedA `shouldBe` [0, 1, 2, 3]
      Right claimedB <- Store.runStoreIO store $ Store.runTransaction (claimShardsTx subName wB 4 t0 ttl)
      claimedB `shouldBe` []

    it "B claims A's buckets after A's lease expires; A then renews nothing" $ \store -> do
      Right _ <- Store.runStoreIO store $ Store.runTransaction $ do
        ensureShardRows subName 4
        claimShardsTx subName wA 4 t0 ttl
      Right claimedB <- Store.runStoreIO store $ Store.runTransaction (claimShardsTx subName wB 4 tExpired ttl)
      claimedB `shouldBe` [0, 1, 2, 3]
      -- A lost every bucket to B, so its renew returns the empty set: this is how
      -- a worker learns it no longer owns a bucket and stops reading it.
      Right heldA <- Store.runStoreIO store $ Store.runTransaction (renewLeaseTx subName wA tExpired ttl)
      heldA `shouldBe` []

    it "renewLease returns only still-held buckets" $ \store -> do
      Right held <- Store.runStoreIO store $ Store.runTransaction $ do
        ensureShardRows subName 4
        _ <- claimShardsTx subName wA 4 t0 ttl
        renewLeaseTx subName wA t0 ttl
      held `shouldBe` [0, 1, 2, 3]

    it "releaseShards: relinquished buckets are immediately claimable" $ \store -> do
      Right _ <- Store.runStoreIO store $ Store.runTransaction $ do
        ensureShardRows subName 4
        _ <- claimShardsTx subName wA 4 t0 ttl
        releaseShardsTx subName wA [0, 1]
      -- Even while A's lease over 2,3 is still valid, the released 0,1 are claimable.
      Right claimedB <- Store.runStoreIO store $ Store.runTransaction (claimShardsTx subName wB 4 t0 ttl)
      claimedB `shouldBe` [0, 1]

    it "fairShareTarget divides buckets evenly (ceil)" $ \_store -> do
      fairShareTarget 6 3 `shouldBe` 2
      fairShareTarget 6 4 `shouldBe` 2
      fairShareTarget 7 3 `shouldBe` 3
      fairShareTarget 4 0 `shouldBe` 4 -- a non-positive estimate claims everything
    it "acquireOutcome keeps previous ownership on acquire failure" $ \_store -> do
      let previous = Set.fromList [0, 2]
      acquireOutcome previous (Left "database unavailable")
        `shouldBe` (previous, Just (ShardAcquireFailed "database unavailable"))
      acquireOutcome previous (Right (Set.fromList [1, 3]))
        `shouldBe` (Set.fromList [1, 3], Nothing)

    it "ensureShards rejects a shardCount mismatch" $ \store -> do
      let lease4 =
            ShardLease
              { subscriptionName = subName,
                workerId = wA,
                shardCount = 4,
                leaseTtl = ttl
              }
          lease6 =
            ShardLease
              { subscriptionName = subName,
                workerId = wA,
                shardCount = 6,
                leaseTtl = ttl
              }
      Right () <- Store.runStoreIO store (ensureShards lease4)
      Store.runStoreIO store (ensureShards lease6)
        `shouldThrow` \case
          ShardCountMismatch name configured found ->
            name == "orders-shard" && configured == 6 && found == [4]
      Right counts <- Store.runStoreIO store (Store.runTransaction (listShardCounts subName))
      counts `shouldBe` [(4, 4)]
      Store.runStoreIO store (ensureShards lease6)
        `shouldThrow` (\(_ :: KirokuSub.SomeSubscriptionStartupFailure) -> True)

  describe "Shard count resize" $ around (withFreshStore fixture) $ do
    let name = SubscriptionName "resize-orders"
        size n = either (error . show) id (KirokuSub.mkConsumerGroupSize n)
        positions store = do
          Right inventory <- Store.runStoreIO store Store.subscriptionCheckpointInventory
          pure [row ^. #checkpointPosition | row <- Vector.toList (inventory ^. #checkpoints), row ^. #subscriptionName == name]
        ownership store = do
          Right rows <- Store.runStoreIO store (Store.runTransaction (listShardOwnership name))
          pure rows
        seedSkewed store = do
          Right () <- Store.runStoreIO store (Store.runTransaction (Tx.sql createShardSinkSql >> ensureShardRows name 3))
          _ <- seedOrders store 24 5
          for_ [0 .. 2] $ \member -> do
            calls <- newIORef (0 :: Int)
            let group = either (error . show) id (KirokuSub.mkConsumerGroup member (size 3))
                config =
                  ( KirokuSub.defaultSubscriptionConfig
                      name
                      (Category (CategoryName "orders"))
                      ( \event -> do
                          count <- atomicModifyIORef' calls (\n -> (n + 1, n + 1))
                          sinkHandler store member event
                          pure $ if count > fromIntegral member + 1 then KirokuSub.Stop else KirokuSub.Continue
                      )
                  )
                    { KirokuSub.consumerGroup = Just group,
                      KirokuSub.batchSize = either (error . show) id (KirokuSub.mkBatchSize 1)
                    }
            handle <- Store.subscribe store config
            finished <- timeout 10000000 (KirokuSub.wait handle) `finally` (KirokuSub.cancel handle)
            case finished of
              Just (Right ()) -> pure ()
              other -> expectationFailure ("seed worker failed: " <> show other)
          before <- positions store
          length before `shouldBe` 3
          length (Set.fromList before) `shouldSatisfy` (> 1)
          pure before
        resize store count = do
          Right report <- Store.runStoreIO store (resizeShardCount name (size count))
          pure report

    it "refuses recorded owners, including expired leases, without changing either table" $ \store -> do
      before <- seedSkewed store
      let oldTime = UTCTime (ModifiedJulianDay 60000) 0
      Right claimed <- Store.runStoreIO store (Store.runTransaction (claimShardsTx name (WorkerId sampleUuid) 1 oldTime 1))
      leases <- ownership store
      Store.runStoreIO store (resizeShardCount name (size 2))
        `shouldThrow` (\(ShardResizeActiveLeases actual buckets) -> actual == name && buckets == claimed)
      positions store `shouldReturn` before
      ownership store `shouldReturn` leases

    it "shrinks and grows stopped groups at the old minimum without obsolete members" $ \store -> do
      before <- seedSkewed store
      report <- resize store 2
      report ^. #previousShardCounts `shouldBe` [(3, 3)]
      report ^. #checkpointResize . #resumePosition `shouldBe` minimum before
      positions store `shouldReturn` replicate 2 (minimum before)
      map (\(bucket, _, _) -> bucket) <$> ownership store `shouldReturn` [0, 1]
      _ <- resize store 5
      positions store `shouldReturn` replicate 5 (minimum before)
      map (\(bucket, _, _) -> bucket) <$> ownership store `shouldReturn` [0 .. 4]

    it "equalizes same-size assignments and is idempotent on repeat" $ \store -> do
      before <- seedSkewed store
      _ <- resize store 3
      first <- positions store
      first `shouldBe` replicate 3 (minimum before)
      _ <- resize store 3
      positions store `shouldReturn` first

    it "rolls back checkpoint and lease changes when surrounding SQL fails" $ \store -> do
      before <- seedSkewed store
      leases <- ownership store
      outcome <- Store.runStoreIO store $ Store.runTransaction $ do
        resized <- resizeShardCountTx name (size 2)
        case resized of
          Left refusal -> error (show refusal)
          Right _ -> Tx.sql "SELECT 1 / 0"
      outcome `shouldSatisfy` \case Left _ -> True; Right _ -> False
      positions store `shouldReturn` before
      ownership store `shouldReturn` leases

    it "delivers every seeded event after a changed hash assignment" $ \store -> do
      _ <- seedSkewed store
      _ <- resize store 2
      let options =
            defaultShardedWorkerOptions (Category (CategoryName "orders")) 2
              & #renewInterval
              .~ 0.1
              & #leaseTtl
              .~ 3
              & #batchSize
              .~ 1
      worker <- forkIO (runShardedSubscriptionGroup store name options (sinkHandler store 9))
      complete <- waitUntilSinkCount store 120 15000000 `finally` killThread worker
      complete `shouldBe` True
      shardSinkCount store `shouldReturn` 120

  describe "Sharded subscription single worker" $ around (withFreshStore fixture) $ do
    -- EP-51 M3: one process owning all N buckets drains a seeded category exactly
    -- once. The sink is idempotent on event_id, so "count == total" proves every
    -- event was delivered with none missing and none surviving as a duplicate row.
    it "one worker with N=4 buckets drains a seeded category exactly once" $ \store -> do
      Right () <- Store.runStoreIO store $ Store.runTransaction (Tx.sql createShardSinkSql)
      total <- seedOrders store 8 5 -- 40 events across 8 streams
      let opts =
            (defaultShardedWorkerOptions (Category (CategoryName "orders")) 4)
              { leaseTtl = 3,
                renewInterval = 0.3
              }
      w <- forkIO (runShardedSubscriptionGroup store (SubscriptionName "orders-sub") opts (sinkHandler store 1))
      drained <- waitUntilSinkCount store total 20_000_000
      killThread w
      drained `shouldBe` True
      count <- shardSinkCount store
      count `shouldBe` total
      maxW <- maxWorkersPerStream store
      maxW `shouldBe` 1

  describe "Sharded subscription drain and failover" $ around (withFreshStore fixture) $ do
    -- EP-51 M5: the behavioural acceptance. Three worker processes cooperatively
    -- partition a category; we let ownership converge on the *empty* category
    -- first (so the churn of cold-start rebalancing touches no events), then seed
    -- and drain under stable membership — so each stream is owned by exactly one
    -- worker throughout the drain. Then we kill a worker and prove its buckets are
    -- re-homed and the new events drain (failover via lease expiry).
    let sub = SubscriptionName "orders-failover"
        mkOpts = (defaultShardedWorkerOptions (Category (CategoryName "orders")) 6) {leaseTtl = 3, renewInterval = 0.3}
    it "three workers drain disjointly, then re-home a killed worker's buckets" $ \store -> do
      Right () <- Store.runStoreIO store $ Store.runTransaction (Tx.sql createShardSinkSql)
      w1 <- forkIO (runShardedSubscriptionGroup store sub mkOpts (sinkHandler store 1))
      w2 <- forkIO (runShardedSubscriptionGroup store sub mkOpts (sinkHandler store 2))
      w3 <- forkIO (runShardedSubscriptionGroup store sub mkOpts (sinkHandler store 3))
      -- Wait for cooperative balance on the empty category: all 6 buckets owned,
      -- spread across >= 2 workers, none holding more than its fair share.
      balanced <- waitShardsBalanced store sub 6 2 15_000_000
      balanced `shouldBe` True
      -- Now seed and drain under stable membership.
      total1 <- seedOrders store 12 5 -- 60 events
      ok1 <- waitUntilSinkCount store total1 25_000_000
      ok1 `shouldBe` True
      -- Disjoint: no stream key was processed by two workers (stable membership,
      -- so no re-homing split any stream).
      maxW <- maxWorkersPerStream store
      maxW `shouldBe` 1
      -- The work genuinely spread (not a monopoly): at least two workers participated.
      spread <- distinctWorkers store
      spread `shouldSatisfy` (>= 2)
      -- Counts sum to total with no duplicate event id (PK on event_id + count).
      c1 <- shardSinkCount store
      c1 `shouldBe` total1
      -- Kill worker 1 (its readers stop; it stops renewing, so its leases expire).
      killThread w1
      -- Seed more across all streams; some hash to worker 1's now-orphaned buckets.
      total2 <- seedOrders store 12 5 -- another 60
      -- Failover: a surviving worker re-claims the expired buckets and drains the
      -- new events. If re-homing did not happen, events on worker 1's buckets would
      -- never drain and this would time out.
      ok2 <- waitUntilSinkCount store (total1 + total2) 30_000_000
      killThread w2
      killThread w3
      ok2 `shouldBe` True
      c2 <- shardSinkCount store
      c2 `shouldBe` (total1 + total2)

    it "a killed worker relinquishes its leases immediately" $ \store -> do
      let subImmediate = SubscriptionName "orders-immediate-release"
          longTtlOpts =
            (defaultShardedWorkerOptions (Category (CategoryName "orders")) 4)
              { leaseTtl = 30,
                renewInterval = 0.2
              }
      w <- forkIO (runShardedSubscriptionGroup store subImmediate longTtlOpts (sinkHandler store 1))
      owned <- waitShardsBalanced store subImmediate 4 1 10_000_000
      owned `shouldBe` True
      killThread w
      released <- waitShardsUnowned store subImmediate 4 3_000_000
      released `shouldBe` True

    it "a handler exception is retried in place and drains" $ \store -> do
      Right () <- Store.runStoreIO store $ Store.runTransaction (Tx.sql createShardSinkSql)
      thrown <- newIORef False
      errors <- newIORef []
      let subRestart = SubscriptionName "orders-reader-restart"
          opts =
            (defaultShardedWorkerOptions (Category (CategoryName "orders")) 2)
              { leaseTtl = 3,
                renewInterval = 0.2,
                handlerRetryDelay = KirokuSub.RetryDelay 0.05,
                onShardError = Just (\err -> modifyIORef' errors (err :))
              }
          handler ev = do
            firstTime <-
              atomicModifyIORef'
                thrown
                ( \seen ->
                    if seen
                      then (seen, False)
                      else (True, True)
                )
            when firstTime (throwIO (userError "reader boom"))
            sinkHandler store 1 ev
      w <- forkIO (runShardedSubscriptionGroup store subRestart opts handler)
      balanced <- waitShardsBalanced store subRestart 2 1 10_000_000
      balanced `shouldBe` True
      total <- seedOrders store 4 2
      drained <- waitUntilSinkCount store total 20_000_000
      killThread w
      drained `shouldBe` True
      seenErrors <- readIORef errors
      seenErrors `shouldSatisfy` all (\case ShardReaderDied _ _ -> False; _ -> True)

  describe "Sharded subscription ack coupling" $ around (withFreshStore fixture) $ do
    it "redelivers a batch-tail event whose handler was killed mid-flight" $ \store -> do
      Right () <- Store.runStoreIO store $ Store.runTransaction (Tx.sql createShardSinkSql)
      total <- seedOrders store 1 5
      enteredTail <- newEmptyMVar
      holdTail <- newEmptyMVar
      let sub = SubscriptionName "orders-ack-tail"
          opts =
            (defaultShardedWorkerOptions (Category (CategoryName "orders")) 1)
              { leaseTtl = 3,
                renewInterval = 0.3
              }
          blockingHandler ev = do
            let orderNumber = parseEither (withObject "OrderPlaced" (.: "n")) (ev ^. #payload)
            when (orderNumber == Right (4 :: Int)) $ do
              putMVar enteredTail ()
              takeMVar holdTail
            sinkHandler store 1 ev
      first <- forkIO (runShardedSubscriptionGroup store sub opts blockingHandler)
      entered <- timeout 10_000_000 (takeMVar enteredTail)
      entered `shouldBe` Just ()
      -- The old pull bridge replies Continue before invoking the handler;
      -- leave enough time for its batch-tail checkpoint to commit while the
      -- handler remains blocked. The ack-coupled bridge introduced by EP-96
      -- remains blocked on the unfilled reply instead.
      threadDelay 200_000
      killThread first
      second <- forkIO (runShardedSubscriptionGroup store sub opts (sinkHandler store 2))
      drained <- waitUntilSinkCount store total 20_000_000
      killThread second
      drained `shouldBe` True
      shardSinkCount store `shouldReturn` total

    it "loses no events when a bucket is shed mid-drain during rebalance" $ \store -> do
      Right () <- Store.runStoreIO store $ Store.runTransaction (Tx.sql createShardSinkSql)
      total <- seedOrders store 24 5
      let sub = SubscriptionName "orders-ack-rebalance"
          opts =
            (defaultShardedWorkerOptions (Category (CategoryName "orders")) 4)
              { leaseTtl = 3,
                renewInterval = 0.3,
                batchSize = 1
              }
          slowHandler tag ev = do
            threadDelay 100_000
            sinkHandler store tag ev
      first <- forkIO (runShardedSubscriptionGroup store sub opts (slowHandler 1))
      -- acquireOwnedBuckets claims one bucket per pass. Starting the joiner
      -- while A owns three leaves one claimable bucket for B, making B visible;
      -- A's next pass then sheds its excess third bucket while its handler is
      -- deliberately slow and in flight.
      ownsThree <- waitUntilOwnedShardCount store sub 3 10_000_000
      ownsThree `shouldBe` True
      second <- forkIO (runShardedSubscriptionGroup store sub opts (slowHandler 2))
      drained <- waitUntilSinkCount store total 30_000_000
      killThread first
      killThread second
      drained `shouldBe` True
      shardSinkCount store `shouldReturn` total

    it "allows zombie overlap duplicates without losing an event" $ \store -> do
      Right () <- Store.runStoreIO store $ Store.runTransaction (Tx.sql createShardSinkSql)
      total <- seedOrders store 1 5
      entered <- newEmptyMVar
      release <- newEmptyMVar
      deliveries <- newIORef ([] :: [EventId])
      successor <- newIORef Nothing
      readersA <- newIORef Map.empty
      let sub = SubscriptionName "orders-ack-zombie"
          opts =
            (defaultShardedWorkerOptions (Category (CategoryName "orders")) 1)
              { leaseTtl = 2,
                renewInterval = 0.2
              }
          leaseA =
            ShardLease
              { subscriptionName = sub,
                workerId = WorkerId sampleUuid,
                shardCount = 1,
                leaseTtl = 2
              }
          handlerA delivery = do
            let ev = delivery ^. #event
            modifyIORef' deliveries ((ev ^. #eventId) :)
            putMVar entered ()
            takeMVar release
            sinkHandler store 1 ev
            pure ShardAckOk
          handlerB delivery = do
            let ev = delivery ^. #event
            modifyIORef' deliveries ((ev ^. #eventId) :)
            sinkHandler store 2 ev
            pure ShardAckOk
          cleanup = do
            void (tryPutMVar release ())
            mSuccessor <- readIORef successor
            for_ mSuccessor killThread
            now <- getCurrentTime
            let cleanupWorker = WorkerId sampleUuid2
            _ <- Store.runStoreIO store $ Store.runTransaction $ do
              releaseShardsTx sub (WorkerId sampleUuid) [0]
              claimShardsTx sub cleanupWorker 1 now 30
            void (reconcileShardsOnce store leaseA opts readersA handlerA)
      ( do
          Right () <- Store.runStoreIO store (ensureShards leaseA)
          void (reconcileShardsOnce store leaseA opts readersA handlerA)
          timeout 10_000_000 (takeMVar entered) `shouldReturn` Just ()
          -- A no longer renews, but its reader remains alive and blocked
          -- with one unacknowledged event. B can claim after expiry and
          -- must therefore receive that event again from the checkpoint.
          threadDelay 2_500_000
          workerB <- forkIO (runShardedSubscriptionGroupAck store sub opts handlerB)
          writeIORef successor (Just workerB)
          drained <- waitUntilSinkCount store total 20_000_000
          drained `shouldBe` True
          raw <- readIORef deliveries
          length raw `shouldSatisfy` (> total)
          shardSinkCount store `shouldReturn` total
        )
        `finally` cleanup

    it "dead-letters a poison event after bounded retries and keeps draining" $ \store -> do
      Right () <- Store.runStoreIO store $ Store.runTransaction (Tx.sql createShardSinkSql)
      total <- seedOrders store 1 4
      poisonDeliveries <- newIORef (0 :: Int)
      errors <- newIORef []
      let sub = SubscriptionName "orders-ack-poison"
          opts =
            (defaultShardedWorkerOptions (Category (CategoryName "orders")) 1)
              { leaseTtl = 3,
                renewInterval = 0.2,
                handlerRetryDelay = KirokuSub.RetryDelay 0.05,
                retryPolicy = KirokuSub.RetryPolicy 3,
                onShardError = Just (\err -> modifyIORef' errors (err :))
              }
          handler ev = do
            let orderNumber = parseEither (withObject "OrderPlaced" (.: "n")) (ev ^. #payload)
            if orderNumber == Right (1 :: Int)
              then do
                modifyIORef' poisonDeliveries (+ 1)
                throwIO (userError "poison order")
              else sinkHandler store 1 ev
      worker <- forkIO (runShardedSubscriptionGroup store sub opts handler)
      drained <- waitUntilSinkCount store (total - 1) 20_000_000
      details <- shardDeadLetterDetails store "orders-ack-poison"
      attempts <- readIORef poisonDeliveries
      seenErrors <- readIORef errors
      killThread worker
      drained `shouldBe` True
      attempts `shouldBe` 3
      details `shouldBe` (1, Just "max retry attempts exceeded (3)", Just 3)
      seenErrors `shouldSatisfy` all (\case ShardReaderDied _ _ -> False; _ -> True)

  describe "Keiro.Workflow observability" $ around (withFreshStore fixture) $ do
    -- The headline operability signal: executed (real work) vs replayed
    -- (recorded history), recorded by the runtime through an SDK meter and read
    -- back from the in-memory exporter — plus the active gauge and the
    -- journal-length histogram.
    it "records workflow instruments through an SDK meter" $ \storeHandle -> do
      (exporter, ref) <- inMemoryMetricExporter
      (provider, _env) <-
        createMeterProvider
          emptyMaterializedResources
          defaultSdkMeterProviderOptions {metricExporter = Just exporter}
      meter <- getMeter provider Telemetry.keiroInstrumentationLibrary
      metrics <- Telemetry.newKeiroMetrics meter
      counter <- newIORef (0 :: Int)
      let name = requireWorkflowName "obs"
          wid = requireWorkflowId "obs-1"
          opts = defaultWorkflowRunOptions & #metrics .~ Just metrics
      -- First run: both steps miss → two executions.
      first <- Store.runStoreIO storeHandle $ runWorkflowWith opts name wid (demoWorkflow counter)
      first `shouldBe` Right (Completed (1, 2))
      -- Second run, same id: both steps hit → two replays.
      second <- Store.runStoreIO storeHandle $ runWorkflowWith opts name wid (demoWorkflow counter)
      second `shouldBe` Right (Completed (1, 2))
      -- The side effects ran exactly twice across both runs (the replay run
      -- short-circuited every step).
      readIORef counter >>= \c -> c `shouldBe` 2
      _ <- forceFlushMeterProvider provider Nothing
      exported <- readIORef ref
      let scalars = flattenScalarPoints exported
          hists = flattenHistogramPoints exported
      lookup "keiro.workflow.steps.executed" scalars `shouldBe` Just (IntNumber 2)
      lookup "keiro.workflow.steps.replayed" scalars `shouldBe` Just (IntNumber 2)
      -- One journal-length observation per completed run (two completions).
      [c | (n, c, _) <- hists, n == "keiro.workflow.journal.length"] `shouldBe` [2]
      -- Both runs finished, so the live-run count returned to zero.
      lookup "keiro.workflow.active" scalars `shouldBe` Just (IntNumber 0)

    -- The resume worker increments keiro.workflow.resumed per re-invocation and
    -- samples keiro.workflow.awakeables.pending each pass.
    it "records a resume and the pending-awakeable count when the worker re-invokes" $ \storeHandle -> do
      (exporter, ref) <- inMemoryMetricExporter
      (provider, _env) <-
        createMeterProvider
          emptyMaterializedResources
          defaultSdkMeterProviderOptions {metricExporter = Just exporter}
      meter <- getMeter provider Telemetry.keiroInstrumentationLibrary
      metrics <- Telemetry.newKeiroMetrics meter
      counter <- newIORef (0 :: Int)
      let name = requireWorkflowName "obs-resume"
          wid = requireWorkflowId "obs-r-1"
      -- Park a workflow on the first of two gates, then journal that gate's
      -- result. The append flips the instance row to running, which is what
      -- makes exact discovery return it; the re-invocation then parks on the
      -- second gate and stays Suspended, which still counts as a re-invocation.
      suspended <- Store.runStoreIO storeHandle $ runWorkflow name wid (twoGateWorkflow counter)
      suspended `shouldBe` Right Suspended
      gateAt <- getCurrentTime
      Right () <-
        Store.runStoreIO storeHandle $
          appendJournalEntry name wid (StepRecorded "awk:first" (toJSON ()) gateAt)
      -- Register one pending awakeable (independent of the suspended workflow's
      -- own await) so the pending gauge has something to count.
      let aid = sampleUuid
      Right () <-
        Store.runStoreIO storeHandle $ Store.runTransaction $ Awk.registerAwakeableTx aid "ext" "1"
      -- One resume pass with metrics threaded through the run options.
      let registry = Map.singleton name (WorkflowDef (\_wid -> twoGateWorkflow counter))
          resumeOpts =
            defaultWorkflowResumeOptions
              & #runOptions
              .~ (defaultWorkflowRunOptions & #metrics .~ Just metrics)
      Right summary <- Store.runStoreIO storeHandle $ resumeWorkflowsOnce resumeOpts registry
      (discovered summary, resumed summary, stillSuspended summary) `shouldBe` (1, 1, 1)
      _ <- forceFlushMeterProvider provider Nothing
      exported <- readIORef ref
      let scalars = flattenScalarPoints exported
      lookup "keiro.workflow.resumed" scalars `shouldBe` Just (IntNumber 1)
      lookup "keiro.workflow.awakeables.pending" scalars `shouldBe` Just (IntNumber 1)

    -- The no-op idiom end to end: defaultWorkflowRunOptions carries metrics =
    -- Nothing, so a run on a dedicated provider exports no points at all.
    it "records nothing through a Nothing handle" $ \storeHandle -> do
      (exporter, ref) <- inMemoryMetricExporter
      (provider, _env) <-
        createMeterProvider
          emptyMaterializedResources
          defaultSdkMeterProviderOptions {metricExporter = Just exporter}
      counter <- newIORef (0 :: Int)
      result <-
        Store.runStoreIO storeHandle $
          runWorkflow (requireWorkflowName "obs-noop") (requireWorkflowId "obs-n-1") (demoWorkflow counter)
      result `shouldBe` Right (Completed (1, 2))
      _ <- forceFlushMeterProvider provider Nothing
      exported <- readIORef ref
      flattenScalarPoints exported `shouldBe` []
      flattenHistogramPoints exported `shouldBe` []

  describe "Keiro.Workflow.Snapshot codec" $ do
    -- Pure (no-DB) round-trip of the workflow state codec.
    it "round-trips a non-trivial accumulated step map and carries the sentinel shape hash" $ do
      let m =
            Map.fromList
              [ ("first", toJSON (1 :: Int)),
                ("second", toJSON ["a", "b" :: Text]),
                ("sleep:42", Aeson.Null)
              ]
      (workflowStateCodec ^. #decode) ((workflowStateCodec ^. #encode) m) `shouldBe` Right m
      (workflowStateCodec ^. #shapeHash) `shouldBe` "keiro.workflow.stepmap.v1"
      (workflowStateCodec ^. #stateShapeHash) `shouldBe` "keiro.workflow.stepmap.v1"
      (workflowStateCodec ^. #stateCodecVersion) `shouldBe` 1

  describe "Keiro.Workflow.Types journal codec" $ do
    -- Pure (no-DB) round-trip of the EP-48 rotation marker, proving the
    -- additive WorkflowContinuedAsNew constructor encodes and decodes
    -- self-describingly within schemaVersion 1.
    it "round-trips a WorkflowContinuedAsNew rotation marker" $ do
      let t = UTCTime (ModifiedJulianDay 60000) (secondsToDiffTime 3600)
          marker = WorkflowContinuedAsNew 3 t
      (workflowJournalCodec ^. #decode) ((workflowJournalCodec ^. #eventType) marker) ((workflowJournalCodec ^. #encode) marker)
        `shouldBe` Right marker
      (workflowJournalCodec ^. #schemaVersion) `shouldBe` 1
      EventType "WorkflowContinuedAsNew" `elem` (workflowJournalCodec ^. #eventTypes) `shouldBe` True

    it "validates workflow identity smart constructors" $ do
      mkWorkflowName "orderFulfillment" `shouldBe` Right (requireWorkflowName "orderFulfillment")
      mkWorkflowName "" `shouldBe` Left WorkflowNameEmpty
      mkWorkflowName "order-fulfillment" `shouldBe` Left (WorkflowNameInvalidChar '-' "order-fulfillment")
      mkWorkflowName "order:fulfillment" `shouldBe` Left (WorkflowNameInvalidChar ':' "order:fulfillment")
      mkWorkflowName "order#1" `shouldBe` Left (WorkflowNameInvalidChar '#' "order#1")
      mkWorkflowId "550e8400-e29b-41d4-a716-446655440000"
        `shouldBe` Right (requireWorkflowId "550e8400-e29b-41d4-a716-446655440000")
      mkWorkflowId "" `shouldBe` Left WorkflowIdEmpty
      mkWorkflowId "customer:42" `shouldBe` Left (WorkflowIdInvalidChar ':' "customer:42")
      mkWorkflowId "customer#42" `shouldBe` Left (WorkflowIdInvalidChar '#' "customer#42")

    it "preserves the journal streams of checked workflow declaration names" $ do
      let identifier = requireWorkflowId "case-1"
          hospital = requireWorkflowName "hospital#transfer"
          order = requireWorkflowName "order-fulfillment"
      Identity.unWorkflowName hospital `shouldBe` "hospital#transfer"
      Identity.unWorkflowId identifier `shouldBe` "case-1"
      workflowGenerationStreamName hospital identifier 0 `shouldBe` StreamName "wf:hospital#transfer-case-1"
      workflowGenerationStreamName hospital identifier 2 `shouldBe` StreamName "wf:hospital#transfer-case-1#2"
      workflowGenerationStreamName order identifier 0 `shouldBe` StreamName "wf:order-fulfillment-case-1"
      Identity.mkWorkflowDefinitionName "$all" `shouldBe` Left (WorkflowNameReserved "$all")
      Right (handWritten, _) <- pure (Identity.mkWorkflowIdentity "order fulfillment" "case-1")
      workflowGenerationStreamName handWritten identifier 2 `shouldBe` StreamName "wf:order fulfillment-case-1#2"
      Right (reservedInDsl, _) <- pure (Identity.mkWorkflowIdentity "$all" "case-1")
      workflowGenerationStreamName reservedInDsl identifier 0 `shouldBe` StreamName "wf:$all-case-1"

  describe "Keiro deterministic id derivation" $ do
    -- Deterministic ids are replay identity: the same seed must yield the same
    -- id on every deploy, forever (ADR 24). Every literal below was captured
    -- from the *previous* derivation — which hashed each character's codepoint
    -- modulo 256 — before it was replaced by UTF-8 seed bytes. For ASCII seeds
    -- the two encodings agree byte for byte, so a failure here means a
    -- deployed id moved. Regenerate a literal only alongside a versioned
    -- derivation and a migration story, never to make the suite green.
    let name = requireWorkflowName "orderFulfillment"
        wid = requireWorkflowId "wf-1"
        sourceEventId = EventId (uuidLiteral "3f2504e0-4f89-51d3-9a0c-0305e82c3301")

    it "freezes the ASCII journal-event ids, reserved step names included" $ do
      deterministicJournalId name wid 0 "charge-card"
        `shouldBe` EventId (uuidLiteral "1618b21a-5321-536f-998b-99f88f078148")
      deterministicJournalId name wid 1 "charge-card"
        `shouldBe` EventId (uuidLiteral "ddbf5d19-df0d-50f7-9aa2-9c8214bfde00")
      deterministicJournalId name wid 0 completedStepName
        `shouldBe` EventId (uuidLiteral "5ac985e8-4168-5705-91bc-5523833d3f60")
      deterministicJournalId name wid 0 cancelledStepName
        `shouldBe` EventId (uuidLiteral "52493d94-d35a-5a7e-8ce9-40e1111c45f9")
      deterministicJournalId name wid 0 failedStepName
        `shouldBe` EventId (uuidLiteral "b7ed900d-0fac-54dd-87b1-a01f6782a298")
      deterministicJournalId name wid 0 continuedAsNewStepName
        `shouldBe` EventId (uuidLiteral "338f8962-ef47-5992-a4e0-c314358a2f05")
      deterministicJournalId name wid 0 continueSeedStepName
        `shouldBe` EventId (uuidLiteral "268c2031-b026-564a-be24-85cab59c3ce7")
      deterministicJournalId name wid 0 patchSetStepName
        `shouldBe` EventId (uuidLiteral "c188a7f9-617d-59e5-8e09-4498d7daf477")
      deterministicJournalId name wid 0 (patchStepName (PatchId "new-tax"))
        `shouldBe` EventId (uuidLiteral "64de4580-0a2d-522b-b397-e25c6ee3eacc")
      deterministicJournalId name wid 0 (sleepStepName (StepName "cool"))
        `shouldBe` EventId (uuidLiteral "e3a009bd-f287-5331-9f72-8e273f0040cf")

    it "freezes the ASCII sleep and process-manager ids" $ do
      sleepTimerId name wid 0 "sleep:cool"
        `shouldBe` TimerId (uuidLiteral "cfebe58e-b34c-5031-af98-18e71e6f4cfa")
      sleepTimerId name wid 1 "sleep:cool"
        `shouldBe` TimerId (uuidLiteral "e9696450-3993-59da-902e-4e5ebcfd1ab0")
      sleepTimerId name wid 2 "sleep:cool"
        `shouldBe` TimerId (uuidLiteral "6affc998-5cf2-51d0-9bbb-22e792581433")
      deterministicCommandId "counter-pm" "order-1" sourceEventId 0
        `shouldBe` EventId (uuidLiteral "ff20892c-6665-5e92-8c99-d1569d2ce629")
      deterministicCommandId "counter-pm" "order-1" sourceEventId (-1)
        `shouldBe` EventId (uuidLiteral "4f3aa6bc-b12c-5dae-8eb5-81f6364f41ef")

    it "freezes UTF-8 positional process-manager identities" $ do
      deterministicCommandId "counter-pm" "\x4E2D\x6587" sourceEventId 0
        `shouldBe` EventId (uuidLiteral "637ed2e5-eb57-5e63-83de-9d5fb5b881ca")
      deterministicCommandId "counter-pm" "\x4E2D\x6587" sourceEventId (-1)
        `shouldBe` EventId (uuidLiteral "9e5481be-a1d6-501b-aa16-f053a918da6f")

    it "freezes target-keyed process-reaction ids and their byte preimage" $ do
      let asciiId =
            Reaction.deterministicReactionCommandId
              "billing"
              "order:1"
              sourceEventId
              (StreamName "account:42")
              0
          explicitPreimage =
            "5:keiro16:process-reaction7:billing7:order:136:3f2504e0-4f89-51d3-9a0c-0305e82c330110:account:421:0"
          independentlyHashed =
            EventId
              ( UUID.V5.generateNamed
                  UUID.V5.namespaceURL
                  (ByteString.unpack (TE.encodeUtf8 explicitPreimage))
              )
      asciiId `shouldBe` EventId (uuidLiteral "5a89007a-a634-58bf-8002-5ea7843155f2")
      asciiId `shouldBe` independentlyHashed
      Reaction.deterministicReactionCommandId
        "\x4E2D\x6587"
        "corr:\x0101"
        sourceEventId
        (StreamName "target:\x1F600")
        0
        `shouldBe` EventId (uuidLiteral "ca7f7bd8-2b54-508f-a542-1e24da394d95")

    it "separates reaction fields, targets, occurrences, and the router family" $ do
      let reaction manager correlation target occurrence =
            Reaction.deterministicReactionCommandId manager correlation sourceEventId (StreamName target) occurrence
          baseline = reaction "a:b" "c" "target" 0
      baseline `shouldNotBe` reaction "a" "b:c" "target" 0
      baseline `shouldNotBe` reaction "a:b" "c" "target:other" 0
      baseline `shouldNotBe` reaction "a:b" "c" "target" 1
      baseline
        `shouldNotBe` deterministicRouterCommandId "a:b" "c" sourceEventId (StreamName "target") 0

    -- Each pair below produced one shared id under the old derivation, because
    -- U+0101 and U+0001 (and U+4E2D/U+2E2D, U+6587/U+2587) agree modulo 256.
    it "separates seeds the codepoint-truncating derivation collapsed" $ do
      deterministicJournalId name wid 0 "\x0101"
        `shouldNotBe` deterministicJournalId name wid 0 "\SOH"
      deterministicJournalId name wid 0 "\x4E2D\x6587"
        `shouldNotBe` deterministicJournalId name wid 0 "\x2E2D\x2587"
      sleepTimerId name wid 0 "\x0101"
        `shouldNotBe` sleepTimerId name wid 0 "\SOH"
      deterministicCommandId "counter-pm" "\x0101" sourceEventId 0
        `shouldNotBe` deterministicCommandId "counter-pm" "\SOH" sourceEventId 0

    it "keeps the seed components positional" $ do
      deterministicJournalId (requireWorkflowName "a") (requireWorkflowId "b") 0 "s"
        `shouldNotBe` deterministicJournalId (requireWorkflowName "b") (requireWorkflowId "a") 0 "s"
      deterministicCommandId "a" "b" sourceEventId 0
        `shouldNotBe` deterministicCommandId "b" "a" sourceEventId 0

    around (withFreshStore fixture) $
      -- End to end: under the old derivation both step names hashed to one
      -- event id, so the second append lost to the store's global event-id
      -- uniqueness and this example returned @Left (DuplicateEvent Nothing)@ —
      -- deterministically, on every retry, until the resume worker's
      -- crash-backoff ladder marked the workflow failed. Now both steps
      -- journal and the workflow completes.
      it "runs a workflow whose step names collided under the old derivation" $ \storeHandle -> do
        counter <- newIORef (0 :: Int)
        let wfName = requireWorkflowName "unicodeSteps"
            wfId = requireWorkflowId "us-1"
        outcome <-
          Store.runStoreIO storeHandle $
            runWorkflow wfName wfId (collidingStepWorkflow counter)
        outcome `shouldBe` Right (Completed (1, 2))
        readIORef counter `shouldReturn` 2
        Right firstRecorded <- Store.runStoreIO storeHandle $ stepExists wfName wfId 0 "\x0101"
        firstRecorded `shouldBe` True
        Right secondRecorded <- Store.runStoreIO storeHandle $ stepExists wfName wfId 0 "\SOH"
        secondRecorded `shouldBe` True

  describe "Keiro.Workflow.Sleep" $ do
    -- Pure (no-DB) checks of the id/payload/step-name helpers.
    it "derives a deterministic, distinct timer id" $ do
      let name = requireWorkflowName "wf"
          wid = requireWorkflowId "w-1"
          sleepGolden = uuidLiteral "a95d5e7f-a43d-5ee2-9243-8206f0d8734a"
      sleepTimerId name wid 0 "sleep:cool" `shouldBe` sleepTimerId name wid 0 "sleep:cool"
      (sleepTimerId name wid 0 "sleep:cool" == sleepTimerId name wid 0 "sleep:other")
        `shouldBe` False
      sleepTimerId name wid 0 "sleep:cool"
        `shouldBe` TimerId sleepGolden
      sleepTimerId name wid 1 "sleep:cool" `shouldNotBe` sleepTimerId name wid 0 "sleep:cool"
      sleepTimerId name wid 2 "sleep:cool" `shouldNotBe` sleepTimerId name wid 1 "sleep:cool"

    it "round-trips and recognises its timer payload" $ do
      parseSleepPayload (sleepTimerPayload 2 "sleep:cool")
        `shouldBe` Right (Just ("sleep:cool", 2))
      parseSleepPayload
        ( object
            [ "kind" Aeson..= ("keiro.workflow.sleep" :: Text),
              "step" Aeson..= ("sleep:legacy" :: Text)
            ]
        )
        `shouldSatisfy` either (Text.isInfixOf "gen") (const False)
      parseSleepPayload (object ["kind" Aeson..= ("counter-timeout" :: Text)])
        `shouldBe` Right Nothing

    it "prefixes the journal step name with the reserved sleep prefix" $
      sleepStepName (StepName "cool") `shouldBe` "sleep:cool"

    around (withFreshStore fixture) $ do
      it "dead-letters a retired workflow sleep payload without journaling or routing to the process worker" $ \storeHandle -> do
        let name = requireWorkflowName "sleepdemo"
            wid = requireWorkflowId "retired"
            stepKey = "sleep:cool"
            timerId = sleepTimerId name wid 0 stepKey
        now <- getCurrentTime
        let request =
              TimerRequest
                { traceContext = Nothing,
                  timerId,
                  processManagerName = "sleepdemo",
                  correlationId = "retired",
                  fireAt = now,
                  payload = object ["kind" Aeson..= ("keiro.workflow.sleep" :: Text), "step" Aeson..= (stepKey :: Text)]
                }
        Right () <- Store.runStoreIO storeHandle $ Store.runTransaction (scheduleTimerTx request)
        fallbackCalled <- newIORef False
        -- Plan 361 M2: a retired sleep is settled (dead, with the parser's
        -- reason) instead of thrown, so the timers behind it still fire.
        Right (Just _) <-
          Store.runStoreIO
            storeHandle
            (runWorkflowTimerWorker Nothing now (\_ -> liftIO (writeIORef fallbackCalled True) *> pure Nothing))
        Right (Just inspected) <- Store.runStoreIO storeHandle (lookupTimerInspection timerId)
        inspected ^. #timer . #status `shouldBe` Dead
        inspected ^. #lastError `shouldSatisfy` maybe False ("gen" `Text.isInfixOf`)
        readIORef fallbackCalled `shouldReturn` False
        Store.runStoreIO storeHandle (stepExists name wid 0 stepKey) `shouldReturn` Right False

      it "arms a timer and suspends, then a fired timer resumes the workflow" $ \storeHandle -> do
        counter <- newIORef (0 :: Int)
        let name = requireWorkflowName "sleepdemo"
            wid = requireWorkflowId "sd-1"
            journalStream = StreamName "wf:sleepdemo-sd-1"
            TimerId timerUuid = sleepTimerId name wid 0 "sleep:cool"
        -- First run: 'a' runs, the sleep arms a timer, and the run suspends.
        outcome1 <-
          Store.runStoreIO storeHandle $
            runWorkflow name wid (sleepDemoNamed counter (StepName "cool") 0)
        outcome1 `shouldBe` Right Suspended
        afterFirst <- readIORef counter
        afterFirst `shouldBe` 1
        -- The journal holds only 'a' (no completion, no sleep:cool yet).
        Right recorded1 <-
          Store.runStoreIO storeHandle $
            Store.readStreamForward journalStream (StreamVersion 0) 100
        traverse (decodeRecorded workflowJournalCodec) (Vector.toList recorded1)
          `shouldSatisfy` \case
            Right [StepRecorded "a" _ _] -> True
            _ -> False
        -- The durable wait is a single Scheduled timer row carrying the
        -- workflow-sleep payload.
        Right timerRow <-
          Store.runStoreIO storeHandle $
            Store.runTransaction $
              Tx.statement timerUuid sleepTimerStatusStmt
        timerRow `shouldSatisfy` \case
          Just (status, payload) ->
            status == "scheduled"
              && parseSleepPayload payload == Right (Just ("sleep:cool", 0))
          Nothing -> False
        -- Fire the timer through the routing worker (no PM fallback needed).
        fireTime <- getCurrentTime
        fireResult <-
          Store.runStoreIO storeHandle $
            runWorkflowTimerWorker Nothing fireTime (\_ -> pure Nothing)
        case fireResult of
          Right (Just timer) -> timer ^. #status `shouldBe` Firing
          other -> expectationFailure ("expected a fired sleep timer, got " <> show other)
        -- The row is now Fired and the journal gained sleep:cool.
        Right afterFire <-
          Store.runStoreIO storeHandle $
            Store.runTransaction $
              Tx.statement timerUuid sleepTimerStatusStmt
        fmap fst afterFire `shouldBe` Just "fired"
        Right recorded2 <-
          Store.runStoreIO storeHandle $
            Store.readStreamForward journalStream (StreamVersion 0) 100
        traverse (decodeRecorded workflowJournalCodec) (Vector.toList recorded2)
          `shouldSatisfy` \case
            Right [StepRecorded "a" _ _, StepRecorded "sleep:cool" _ _] -> True
            _ -> False
        -- Second run completes: 'a' and the sleep short-circuit, only 'b' runs.
        outcome2 <-
          Store.runStoreIO storeHandle $
            runWorkflow name wid (sleepDemoNamed counter (StepName "cool") 0)
        outcome2 `shouldBe` Right (Completed (1, 2))
        afterSecond <- readIORef counter
        afterSecond `shouldBe` 2
        Right recorded3 <-
          Store.runStoreIO storeHandle $
            Store.readStreamForward journalStream (StreamVersion 0) 100
        traverse (decodeRecorded workflowJournalCodec) (Vector.toList recorded3)
          `shouldSatisfy` \case
            Right [StepRecorded "a" _ _, StepRecorded "sleep:cool" _ _, StepRecorded "b" _ _, WorkflowCompleted _] -> True
            _ -> False

      it "respects a positive delay: not due before fire_at, fires after" $ \storeHandle -> do
        counter <- newIORef (0 :: Int)
        let name = requireWorkflowName "sleepwait"
            wid = requireWorkflowId "rt-1"
            journalStream = StreamName "wf:sleepwait-rt-1"
        clockBeforeFire <- getCurrentTime
        outcome1 <-
          Store.runStoreIO storeHandle $
            runWorkflow name wid (sleepDemoNamed counter (StepName "wait") 1)
        outcome1 `shouldBe` Right Suspended
        afterFirst <- readIORef counter
        afterFirst `shouldBe` 1
        -- A worker whose clock is before fire_at claims nothing.
        notDue <-
          Store.runStoreIO storeHandle $
            runTimerWorker Nothing clockBeforeFire workflowSleepFireAction
        notDue `shouldBe` Right Nothing
        Right recordedMid <-
          Store.runStoreIO storeHandle $
            Store.readStreamForward journalStream (StreamVersion 0) 100
        traverse (decodeRecorded workflowJournalCodec) (Vector.toList recordedMid)
          `shouldSatisfy` \case
            Right [StepRecorded "a" _ _] -> True
            _ -> False
        -- Wait out the one-second delay, then the worker fires it.
        threadDelay 1_200_000
        afterDelay <- getCurrentTime
        fired <-
          Store.runStoreIO storeHandle $
            runTimerWorker Nothing afterDelay workflowSleepFireAction
        fired `shouldSatisfy` \case
          Right (Just _) -> True
          _ -> False
        Right recordedWoken <-
          Store.runStoreIO storeHandle $
            Store.readStreamForward journalStream (StreamVersion 0) 100
        traverse (decodeRecorded workflowJournalCodec) (Vector.toList recordedWoken)
          `shouldSatisfy` \case
            Right [StepRecorded "a" _ _, StepRecorded "sleep:wait" _ _] -> True
            _ -> False
        outcome2 <-
          Store.runStoreIO storeHandle $
            runWorkflow name wid (sleepDemoNamed counter (StepName "wait") 1)
        outcome2 `shouldBe` Right (Completed (1, 2))
        afterSecond <- readIORef counter
        afterSecond `shouldBe` 2

      it "does not postpone fire_at when a resume pass re-arms the sleep" $ \storeHandle -> do
        counter <- newIORef (0 :: Int)
        let name = requireWorkflowName "sleeponce"
            wid = requireWorkflowId "so-1"
            TimerId timerUuid = sleepTimerId name wid 0 "sleep:cool"
            registry = Map.singleton name (WorkflowDef (\_ -> sleepDemoNamed counter (StepName "cool") 300))
        Right Suspended <-
          Store.runStoreIO storeHandle $
            runWorkflow name wid (sleepDemoNamed counter (StepName "cool") 300)
        Right (Just firstFireAt) <-
          Store.runStoreIO storeHandle $
            Store.runTransaction $
              Tx.statement timerUuid sleepTimerFireAtStmt
        Right summary <-
          Store.runStoreIO storeHandle $
            resumeWorkflowsOnce defaultWorkflowResumeOptions registry
        discovered summary `shouldBe` 0
        Right (Just secondFireAt) <-
          Store.runStoreIO storeHandle $
            Store.runTransaction $
              Tx.statement timerUuid sleepTimerFireAtStmt
        secondFireAt `shouldBe` firstFireAt
        readIORef counter >>= (`shouldBe` 1)

      it "keeps a due wake_after stable on re-arm and clears it on fire" $ \storeHandle -> do
        counter <- newIORef (0 :: Int)
        let name = requireWorkflowName "sleep-wake-stable"
            wid = requireWorkflowId "sws-1"
            registry = Map.singleton name (WorkflowDef (\_ -> sleepDemoNamed counter (StepName "wait") 0))
        Right Suspended <-
          Store.runStoreIO storeHandle $
            runWorkflow name wid (sleepDemoNamed counter (StepName "wait") 0)
        Right (Just firstWakeAfter) <-
          Store.runStoreIO storeHandle $
            workflowWakeAfter name wid

        Right rearmed <-
          Store.runStoreIO storeHandle $
            resumeWorkflowsOnce defaultWorkflowResumeOptions registry
        discovered rearmed `shouldBe` 1
        Right (Just secondWakeAfter) <-
          Store.runStoreIO storeHandle $
            workflowWakeAfter name wid
        secondWakeAfter `shouldBe` firstWakeAfter

        fireTime <- getCurrentTime
        Right (Just _) <-
          Store.runStoreIO storeHandle $
            runWorkflowTimerWorker Nothing fireTime (\_ -> pure Nothing)
        Right clearedWakeAfter <-
          Store.runStoreIO storeHandle $
            workflowWakeAfter name wid
        clearedWakeAfter `shouldBe` Nothing

        Right resumed <-
          Store.runStoreIO storeHandle $
            resumeWorkflowsOnce defaultWorkflowResumeOptions registry
        discovered resumed `shouldBe` 1
        completed resumed `shouldBe` 1
        readIORef counter >>= (`shouldBe` 2)

      it "skips a sleeping workflow until wake_after expires" $ \storeHandle -> do
        counter <- newIORef (0 :: Int)
        let name = requireWorkflowName "sleepwakeafter"
            wid = requireWorkflowId "swa-1"
        Right Suspended <-
          Store.runStoreIO storeHandle $
            runWorkflow name wid (sleepDemoNamed counter (StepName "wait") 60)
        now <- getCurrentTime
        Right mWakeAfter <- Store.runStoreIO storeHandle $ workflowWakeAfter name wid
        case mWakeAfter of
          Nothing -> expectationFailure "expected wake_after"
          Just wakeAfter -> wakeAfter `shouldSatisfy` (> now)
        Right early <- Store.runStoreIO storeHandle $ findUnfinishedWorkflowIds now
        early `shouldBe` []
        Right due <- Store.runStoreIO storeHandle $ findUnfinishedWorkflowIds (addUTCTime 61 now)
        due `shouldBe` [("swa-1", "sleepwakeafter")]

      it "does not re-invoke a parked sleeper before wake_after" $ \storeHandle -> do
        counter <- newIORef (0 :: Int)
        let name = requireWorkflowName "sleepquiet"
            wid = requireWorkflowId "sq-1"
            registry = Map.singleton name (WorkflowDef (\_ -> sleepDemoNamed counter (StepName "wait") 60))
            pass = Store.runStoreIO storeHandle (resumeWorkflowsOnce defaultWorkflowResumeOptions registry)
        Right Suspended <-
          Store.runStoreIO storeHandle $
            runWorkflow name wid (sleepDemoNamed counter (StepName "wait") 60)
        Right s1 <- pass
        Right s2 <- pass
        Right s3 <- pass
        map discovered [s1, s2, s3] `shouldBe` [0, 0, 0]
        readIORef counter >>= (`shouldBe` 1)

      it "treats a missing instance row during sleep arm as a no-op wake hint update" $ \storeHandle -> do
        let name = requireWorkflowName "sleepmissingrow"
            wid = requireWorkflowId "smr-1"
            body = sleepNamed (StepName "wait") 60 >> pure ()
        Right Suspended <- Store.runStoreIO storeHandle $ runWorkflow name wid body
        Right () <-
          Store.runStoreIO storeHandle $
            Store.runTransaction $
              Tx.statement ("smr-1", "sleepmissingrow") deleteWorkflowInstanceStmt
        Store.runStoreIO storeHandle (runWorkflow name wid body)
          `shouldReturn` Right Suspended

      it "fires a sleep whose instance row is missing after an arm crash" $ \storeHandle -> do
        let name = requireWorkflowName "sleep-missing-fire"
            wid = requireWorkflowId "smf-1"
            body = sleepNamed (StepName "wait") 0
        Right Suspended <- Store.runStoreIO storeHandle $ runWorkflow name wid body
        Right () <-
          Store.runStoreIO storeHandle $
            Store.runTransaction $
              Tx.statement ("smf-1", "sleep-missing-fire") deleteWorkflowInstanceStmt
        fireTime <- getCurrentTime
        Right (Just _) <-
          Store.runStoreIO storeHandle $
            runWorkflowTimerWorker Nothing fireTime (\_ -> pure Nothing)
        Right resolved <-
          Store.runStoreIO storeHandle $
            stepExists name wid 0 "sleep:wait"
        resolved `shouldBe` True
        Right (Just recovered) <-
          Store.runStoreIO storeHandle $
            Instance.lookupInstance name wid
        recovered ^. #status `shouldBe` Instance.WfRunning
        Store.runStoreIO storeHandle (runWorkflow name wid body)
          `shouldReturn` Right (Completed ())

      it "fires a sleep longer than the resume cadence under an active resume worker" $ \storeHandle -> do
        counter <- newIORef (0 :: Int)
        let name = requireWorkflowName "sleepactive"
            wid = requireWorkflowId "sa-1"
            registry = Map.singleton name (WorkflowDef (\_ -> sleepDemoNamed counter (StepName "wait") 1))
        Right Suspended <-
          Store.runStoreIO storeHandle $
            runWorkflow name wid (sleepDemoNamed counter (StepName "wait") 1)
        threadDelay 1_200_000
        Right boundaryPass <-
          Store.runStoreIO storeHandle $
            resumeWorkflowsOnce defaultWorkflowResumeOptions registry
        discovered boundaryPass `shouldBe` 1
        fireTime <- getCurrentTime
        Right (Just _) <-
          Store.runStoreIO storeHandle $
            runWorkflowTimerWorker Nothing fireTime (\_ -> pure Nothing)
        Right completionPass <-
          Store.runStoreIO storeHandle $
            resumeWorkflowsOnce defaultWorkflowResumeOptions registry
        discovered completionPass `shouldBe` 1
        completed completionPass `shouldBe` 1
        readIORef counter >>= (`shouldBe` 2)

      it "uses generation-namespaced timer ids after continueAsNew" $ \storeHandle -> do
        counter <- newIORef (0 :: Int)
        let name = requireWorkflowName "sleeproll"
            wid = requireWorkflowId "sr-1"
            registry = Map.singleton name (WorkflowDef (\_ -> rollingSleepWorkflow counter))
            drive 0 = expectationFailure "rolling sleep did not complete"
            drive n = do
              Right summary <-
                Store.runStoreIO storeHandle $
                  resumeWorkflowsOnce defaultWorkflowResumeOptions registry
              now <- getCurrentTime
              _ <-
                Store.runStoreIO storeHandle $
                  runWorkflowTimerWorker Nothing now (\_ -> pure Nothing)
              if completed summary == 1
                then pure ()
                else drive (n - 1)
        Right Suspended <- Store.runStoreIO storeHandle $ runWorkflow name wid (rollingSleepWorkflow counter)
        drive (12 :: Int)
        readIORef counter >>= (`shouldBe` 3)

  describe "Keiro.Timer batched drain" $ around (withFreshStore fixture) $ do
    -- The single-claim worker drains a backlog at one timer per invocation, so
    -- ten due sleeps take ten poll ticks and the last workflow wakes ticks late.
    -- One drain pass wakes them all, with one requeue-and-gauge preamble instead
    -- of ten.
    it "drains a mixed backlog of sleeps and process-manager timers in one pass" $ \storeHandle -> do
      firedPm <- newIORef ([] :: [Text])
      let sleepers = [1 .. 4 :: Int]
          sleeperName = requireWorkflowName "drain-sleeper"
          sleeperId i = requireWorkflowId ("ds-" <> Text.pack (show i))
      for_ sleepers $ \i -> do
        outcome <-
          Store.runStoreIO storeHandle $
            runWorkflow sleeperName (sleeperId i) (sleepNamed (StepName "wait") 0)
        outcome `shouldBe` Right Suspended
      for_ [1 .. 6 :: Int] $ \i ->
        Store.runStoreIO storeHandle (Store.runTransaction (scheduleTimerTx (plainTimerRequest i)))
          `shouldReturn` Right ()
      now <- addUTCTime 1 <$> getCurrentTime
      Right drained <-
        Store.runStoreIO storeHandle $
          drainWorkflowSleepTimers Nothing now 20 $ \row -> do
            liftIO (modifyIORef' firedPm (row ^. #correlationId :))
            pure (Just (EventId sampleUuid2))
      drained `shouldBe` 10
      -- Every sleep actually woke: the completion is journaled, not merely
      -- claimed.
      for_ sleepers $ \i -> do
        Right woke <- Store.runStoreIO storeHandle $ stepExists sleeperName (sleeperId i) 0 "sleep:wait"
        woke `shouldBe` True
      readIORef firedPm >>= \fired -> length fired `shouldBe` 6
      -- Nothing is left claimable.
      Right leftovers <- Store.runStoreIO storeHandle $ drainDueTimers Nothing now 20 (\_ -> pure Nothing)
      leftovers `shouldBe` 0

    it "stops at the batch limit and leaves the rest claimable" $ \storeHandle -> do
      for_ [1 .. 10 :: Int] $ \i ->
        Store.runStoreIO storeHandle (Store.runTransaction (scheduleTimerTx (plainTimerRequest i)))
          `shouldReturn` Right ()
      now <- addUTCTime 1 <$> getCurrentTime
      let fireOne _ = pure (Just (EventId sampleUuid2))
      Right firstBatch <- Store.runStoreIO storeHandle $ drainDueTimers Nothing now 3 fireOne
      firstBatch `shouldBe` 3
      Right restBatch <- Store.runStoreIO storeHandle $ drainDueTimers Nothing now 20 fireOne
      restBatch `shouldBe` 7
      -- A limit of zero still runs the preamble but claims nothing, and an
      -- empty backlog costs exactly what a single-claim pass costs.
      Right noneLeft <- Store.runStoreIO storeHandle $ drainDueTimers Nothing now 20 fireOne
      noneLeft `shouldBe` 0

  describe "Keiro.Workflow sleep generation pinning" $ around (withFreshStore fixture) $ do
    it "keeps a stale re-fire on the generation that armed the sleep" $ \storeHandle -> do
      counter <- newIORef (0 :: Int)
      let name = requireWorkflowName "sleep-generation-pin"
          wid = requireWorkflowId "sgp-1"
          full = "sleep:cool"
          TimerId generationZeroTimerId = sleepTimerId name wid 0 full
          TimerId generationOneTimerId = sleepTimerId name wid 1 full
          body = do
            seed <- restoreSeed (0 :: Int)
            _ <- step (StepName "work") (liftIO (incrementAndRead counter))
            if seed == 0
              then sleepNamed (StepName "cool") 0 >> continueAsNew (1 :: Int)
              else sleepNamed (StepName "cool") 3600 >> pure seed

      Right Suspended <- Store.runStoreIO storeHandle $ runWorkflow name wid body
      claimTime <- getCurrentTime
      Right (Just claimed) <- Store.runStoreIO storeHandle $ claimDueTimer claimTime
      claimed ^. #timerId `shouldBe` TimerId generationZeroTimerId
      Right (Just _) <-
        Store.runStoreIO storeHandle $
          workflowSleepFireAction claimed

      Right ContinuedAsNew <- Store.runStoreIO storeHandle $ runWorkflow name wid body
      Right Suspended <- Store.runStoreIO storeHandle $ runWorkflow name wid body
      Right (Just generationOneFireAt) <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $
            Tx.statement generationOneTimerId sleepTimerFireAtStmt

      requeueTime <- getCurrentTime
      Right requeued <-
        Store.runStoreIO storeHandle $
          requeueStuckTimers 0 (addUTCTime 1 requeueTime)
      requeued `shouldBe` 1
      Right (Just staleFire) <-
        Store.runStoreIO storeHandle $
          runWorkflowTimerWorker Nothing (addUTCTime 2 requeueTime) (\_ -> pure Nothing)
      staleFire ^. #timerId `shouldBe` TimerId generationZeroTimerId

      Right generationOneResolved <-
        Store.runStoreIO storeHandle $
          stepExists name wid 1 full
      generationOneResolved `shouldBe` False
      Right (Just instanceRow) <-
        Store.runStoreIO storeHandle $
          Instance.lookupInstance name wid
      instanceRow ^. #status `shouldBe` Instance.WfSuspended
      Right generationZeroStatus <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $
            Tx.statement generationZeroTimerId sleepTimerStatusStmt
      fmap fst generationZeroStatus `shouldBe` Just "fired"
      Right generationOneStatus <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $
            Tx.statement generationOneTimerId sleepTimerStatusStmt
      fmap fst generationOneStatus `shouldBe` Just "scheduled"
      Right (Just generationOneFireAtAfter) <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $
            Tx.statement generationOneTimerId sleepTimerFireAtStmt
      generationOneFireAtAfter `shouldBe` generationOneFireAt
      readIORef counter >>= (`shouldBe` 2)

  describe "Keiro.Workflow wake-lifecycle visibility" $ around (withFreshStore fixture) $ do
    -- Cancelling an awakeable writes no journal entry, so it is the one
    -- wake-source lifecycle transition that would otherwise leave the owning
    -- instance row untouched. It must still leave the workflow discoverable, or
    -- the workflow can never reach its await arm to observe the cancellation.
    it "flips the owner instance to running when its awakeable is cancelled" $ \storeHandle -> do
      aidRef <- newIORef Nothing
      let name = requireWorkflowName "cancel-visible"
          wid = requireWorkflowId "cv-1"
          opts = defaultWorkflowResumeOptions & #logEvent .~ const (pure ())
          registry = Map.singleton name (WorkflowDef (\_ -> approvalFlowWithId aidRef))
      Right Suspended <-
        Store.runStoreIO storeHandle $ runWorkflow name wid (approvalFlowWithId aidRef)
      aid <- readRequiredAwakeableId aidRef
      Right (Just parked) <- Store.runStoreIO storeHandle $ Instance.lookupInstance name wid
      parked ^. #status `shouldBe` Instance.WfSuspended
      Right cancelled <- Store.runStoreIO storeHandle $ cancelAwakeable aid
      cancelled `shouldBe` True
      Right (Just woken) <- Store.runStoreIO storeHandle $ Instance.lookupInstance name wid
      woken ^. #status `shouldBe` Instance.WfRunning
      woken ^. #generation `shouldBe` 0
      now <- getCurrentTime
      Right unfinished <- Store.runStoreIO storeHandle (findUnfinishedWorkflowIds now)
      unfinished `shouldBe` [("cv-1", "cancel-visible")]
      -- The pass re-invokes the workflow; its await arm sees the cancelled row
      -- and throws, which the worker records as a crash attempt.
      Right summary <- Store.runStoreIO storeHandle $ resumeWorkflowsOnce opts registry
      (discovered summary, resumed summary, completed summary) `shouldBe` (1, 1, 0)
      Right (Just crashed) <- Store.runStoreIO storeHandle $ Instance.lookupInstance name wid
      crashed ^. #attempts `shouldBe` 1
      fmap Text.unpack (crashed ^. #lastError)
        `shouldSatisfy` maybe False (isInfixOf "WorkflowAwakeableCancelled")

    -- Only the first arm writes wake_after, so a stale re-fire that clears it
    -- erases a hint nothing will rewrite. Only a fresh append is a successful
    -- fire in ADR 7's sense.
    it "leaves a newer sleep's wake hint intact when a stale timer re-fires" $ \storeHandle -> do
      counter <- newIORef (0 :: Int)
      let name = requireWorkflowName "sleep-refire"
          wid = requireWorkflowId "sr-2"
      Right Suspended <-
        Store.runStoreIO storeHandle $ runWorkflow name wid (twoSleepWorkflow counter)
      claimTime <- getCurrentTime
      Right (Just claimed) <- Store.runStoreIO storeHandle $ claimDueTimer claimTime
      claimed ^. #timerId `shouldBe` sleepTimerId name wid 0 (sleepStepName (StepName "first"))
      -- Fire the first sleep, then "crash" before the worker marks the timer
      -- fired: the row stays in `firing` and is requeued below.
      Right firstFire <- Store.runStoreIO storeHandle $ workflowSleepFireAction claimed
      firstFire `shouldSatisfy` isJust
      Right cleared <- Store.runStoreIO storeHandle $ workflowWakeAfter name wid
      cleared `shouldBe` Nothing
      -- The next run replays past the first sleep and arms the second one,
      -- whose insert writes the live wake hint.
      Right Suspended <-
        Store.runStoreIO storeHandle $ runWorkflow name wid (twoSleepWorkflow counter)
      Right (Just liveHint) <- Store.runStoreIO storeHandle $ workflowWakeAfter name wid
      liveHint `shouldSatisfy` (> claimTime)
      requeueTime <- getCurrentTime
      Right requeued <-
        Store.runStoreIO storeHandle $ requeueStuckTimers 0 (addUTCTime 1 requeueTime)
      requeued `shouldBe` 1
      Right (Just stale) <-
        Store.runStoreIO storeHandle $ claimDueTimer (addUTCTime 2 requeueTime)
      (stale ^. #timerId) `shouldBe` (claimed ^. #timerId)
      Right staleFire <- Store.runStoreIO storeHandle $ workflowSleepFireAction stale
      -- Still idempotent: the re-fire reports the same deterministic event id.
      staleFire `shouldBe` firstFire
      Right hintAfter <- Store.runStoreIO storeHandle $ workflowWakeAfter name wid
      hintAfter `shouldBe` Just liveHint
      readIORef counter >>= (`shouldBe` 1)

  describe "Keiro.Workflow exact discovery" $ around (withFreshStore fixture) $ do
    it "hides a workflow parked on an awakeable until it is signalled" $ \storeHandle -> do
      aidRef <- newIORef Nothing
      let name = requireWorkflowName "quiet-awk"
          wid = requireWorkflowId "qa-1"
          registry = Map.singleton name (WorkflowDef (\_ -> approvalFlowWithId aidRef))
          pass = Store.runStoreIO storeHandle (resumeWorkflowsOnce defaultWorkflowResumeOptions registry)
      Right Suspended <-
        Store.runStoreIO storeHandle $ runWorkflow name wid (approvalFlowWithId aidRef)
      aid <- readRequiredAwakeableId aidRef
      parkedAt <- getCurrentTime
      Right parked <- Store.runStoreIO storeHandle (findUnfinishedWorkflowIds parkedAt)
      parked `shouldBe` []
      -- The whole point: a parked workflow costs a pass nothing at all.
      Right idle <- pass
      idle `shouldBe` emptyResumeSummary
      Right signalled <- Store.runStoreIO storeHandle $ signalAwakeable aid ("ok" :: Text)
      signalled `shouldBe` True
      wokenAt <- getCurrentTime
      Right woken <- Store.runStoreIO storeHandle (findUnfinishedWorkflowIds wokenAt)
      woken `shouldBe` [("qa-1", "quiet-awk")]
      Right finish <- pass
      (discovered finish, completed finish) `shouldBe` (1, 1)
      doneAt <- getCurrentTime
      Right afterCompletion <- Store.runStoreIO storeHandle (findUnfinishedWorkflowIds doneAt)
      afterCompletion `shouldBe` []

    -- The parent is invisible while it waits, but the freshly spawned child is
    -- discovered from the instance row spawnChild writes in the spawn step's
    -- transaction — which is why the resume worker no longer needs a separate
    -- findRunningChildIds seed.
    it "hides a parent parked on a child while still discovering the zero-step child" $ \storeHandle -> do
      let parentName = requireWorkflowName "quiet-parent"
          parentWid = requireWorkflowId "qp-1"
          childName = requireWorkflowName "ship"
          childWid = requireWorkflowId "ship-quiet"
          registry = Map.singleton parentName (WorkflowDef (\_ -> parentWorkflow childWid))
      Right Suspended <-
        Store.runStoreIO storeHandle $
          runWorkflow parentName parentWid (parentWorkflow childWid)
      parkedAt <- getCurrentTime
      Right parked <- Store.runStoreIO storeHandle (findUnfinishedWorkflowIds parkedAt)
      parked `shouldBe` [("ship-quiet", "ship")]
      Right (Completed _) <-
        Store.runStoreIO storeHandle $
          runChildWorkflow defaultWorkflowRunOptions childName childWid shipWorkflow
      wokenAt <- getCurrentTime
      Right woken <- Store.runStoreIO storeHandle (findUnfinishedWorkflowIds wokenAt)
      woken `shouldBe` [("qp-1", "quiet-parent")]
      Right finish <-
        Store.runStoreIO storeHandle (resumeWorkflowsOnce defaultWorkflowResumeOptions registry)
      (discovered finish, completed finish) `shouldBe` (1, 1)

    -- Wake-wins ordering. markInstanceSuspendedAwaiting is exactly the write a
    -- run performs after its (now stale) index miss, so calling it directly
    -- after a signal reproduces the race deterministically.
    it "writes running when the wake landed before the suspend write" $ \storeHandle -> do
      aidRef <- newIORef Nothing
      let name = requireWorkflowName "race-wake-first"
          wid = requireWorkflowId "rwf-1"
          registry = Map.singleton name (WorkflowDef (\_ -> approvalFlowWithId aidRef))
      Right Suspended <-
        Store.runStoreIO storeHandle $ runWorkflow name wid (approvalFlowWithId aidRef)
      aid <- readRequiredAwakeableId aidRef
      Right True <- Store.runStoreIO storeHandle $ signalAwakeable aid ("ok" :: Text)
      Right () <-
        Store.runStoreIO storeHandle $
          Instance.markInstanceSuspendedAwaiting name wid 0 (awakeableStepPrefix <> awakeableIdText aid)
      Right (Just arbitrated) <- Store.runStoreIO storeHandle $ Instance.lookupInstance name wid
      arbitrated ^. #status `shouldBe` Instance.WfRunning
      wokenAt <- getCurrentTime
      Right woken <- Store.runStoreIO storeHandle (findUnfinishedWorkflowIds wokenAt)
      woken `shouldBe` [("rwf-1", "race-wake-first")]
      Right finish <-
        Store.runStoreIO storeHandle (resumeWorkflowsOnce defaultWorkflowResumeOptions registry)
      completed finish `shouldBe` 1

    -- Suspend-wins ordering: the wake, queued behind the suspend write on the
    -- same per-step lock, flips the instance itself.
    it "flips a suspended instance to running when the wake lands after the suspend write" $ \storeHandle -> do
      aidRef <- newIORef Nothing
      let name = requireWorkflowName "race-suspend-first"
          wid = requireWorkflowId "rsf-1"
          registry = Map.singleton name (WorkflowDef (\_ -> approvalFlowWithId aidRef))
      Right Suspended <-
        Store.runStoreIO storeHandle $ runWorkflow name wid (approvalFlowWithId aidRef)
      aid <- readRequiredAwakeableId aidRef
      Right () <-
        Store.runStoreIO storeHandle $
          Instance.markInstanceSuspendedAwaiting name wid 0 (awakeableStepPrefix <> awakeableIdText aid)
      Right (Just parkedRow) <- Store.runStoreIO storeHandle $ Instance.lookupInstance name wid
      parkedRow ^. #status `shouldBe` Instance.WfSuspended
      parkedAt <- getCurrentTime
      Right invisible <- Store.runStoreIO storeHandle (findUnfinishedWorkflowIds parkedAt)
      invisible `shouldBe` []
      Right True <- Store.runStoreIO storeHandle $ signalAwakeable aid ("ok" :: Text)
      Right (Just wokenRow) <- Store.runStoreIO storeHandle $ Instance.lookupInstance name wid
      wokenRow ^. #status `shouldBe` Instance.WfRunning
      Right finish <-
        Store.runStoreIO storeHandle (resumeWorkflowsOnce defaultWorkflowResumeOptions registry)
      completed finish `shouldBe` 1

    it "stays discoverable when a cancel lands before the stale suspend write" $ \storeHandle -> do
      aidRef <- newIORef Nothing
      let name = requireWorkflowName "race-cancel-first"
          wid = requireWorkflowId "rcf-1"
          opts = defaultWorkflowResumeOptions & #logEvent .~ const (pure ())
          registry = Map.singleton name (WorkflowDef (\_ -> approvalFlowWithId aidRef))
      Right Suspended <-
        Store.runStoreIO storeHandle $ runWorkflow name wid (approvalFlowWithId aidRef)
      aid <- readRequiredAwakeableId aidRef
      Right True <- Store.runStoreIO storeHandle $ cancelAwakeable aid
      Right () <-
        Store.runStoreIO storeHandle $
          Instance.markInstanceSuspendedAwaiting name wid 0 (awakeableStepPrefix <> awakeableIdText aid)
      Right (Just arbitrated) <- Store.runStoreIO storeHandle $ Instance.lookupInstance name wid
      arbitrated ^. #status `shouldBe` Instance.WfRunning
      wokenAt <- getCurrentTime
      Right woken <- Store.runStoreIO storeHandle (findUnfinishedWorkflowIds wokenAt)
      woken `shouldBe` [("rcf-1", "race-cancel-first")]
      Right summary <- Store.runStoreIO storeHandle $ resumeWorkflowsOnce opts registry
      (discovered summary, resumed summary, completed summary) `shouldBe` (1, 1, 0)
      Right (Just crashed) <- Store.runStoreIO storeHandle $ Instance.lookupInstance name wid
      crashed ^. #attempts `shouldBe` 1
      fmap Text.unpack (crashed ^. #lastError)
        `shouldSatisfy` maybe False (isInfixOf "WorkflowAwakeableCancelled")

    it "flips a suspended instance to running when the cancel lands after the suspend write" $ \storeHandle -> do
      aidRef <- newIORef Nothing
      let name = requireWorkflowName "race-cancel-second"
          wid = requireWorkflowId "rcs-1"
          opts = defaultWorkflowResumeOptions & #logEvent .~ const (pure ())
          registry = Map.singleton name (WorkflowDef (\_ -> approvalFlowWithId aidRef))
      Right Suspended <-
        Store.runStoreIO storeHandle $ runWorkflow name wid (approvalFlowWithId aidRef)
      aid <- readRequiredAwakeableId aidRef
      Right () <-
        Store.runStoreIO storeHandle $
          Instance.markInstanceSuspendedAwaiting name wid 0 (awakeableStepPrefix <> awakeableIdText aid)
      Right (Just parked) <- Store.runStoreIO storeHandle $ Instance.lookupInstance name wid
      parked ^. #status `shouldBe` Instance.WfSuspended
      parkedAt <- getCurrentTime
      Right invisible <- Store.runStoreIO storeHandle (findUnfinishedWorkflowIds parkedAt)
      invisible `shouldBe` []
      Right True <- Store.runStoreIO storeHandle $ cancelAwakeable aid
      Right (Just woken) <- Store.runStoreIO storeHandle $ Instance.lookupInstance name wid
      woken ^. #status `shouldBe` Instance.WfRunning
      wokenAt <- getCurrentTime
      Right discoveredNow <- Store.runStoreIO storeHandle (findUnfinishedWorkflowIds wokenAt)
      discoveredNow `shouldBe` [("rcs-1", "race-cancel-second")]
      Right summary <- Store.runStoreIO storeHandle $ resumeWorkflowsOnce opts registry
      (discovered summary, resumed summary, completed summary) `shouldBe` (1, 1, 0)
      Right (Just crashed) <- Store.runStoreIO storeHandle $ Instance.lookupInstance name wid
      crashed ^. #attempts `shouldBe` 1
      fmap Text.unpack (crashed ^. #lastError)
        `shouldSatisfy` maybe False (isInfixOf "WorkflowAwakeableCancelled")

    it "surfaces a due sleep through the wake hint and a fired sleep through running" $ \storeHandle -> do
      counter <- newIORef (0 :: Int)
      let name = requireWorkflowName "quiet-sleep"
          wid = requireWorkflowId "qs-1"
      Right Suspended <-
        Store.runStoreIO storeHandle $
          runWorkflow name wid (sleepDemoNamed counter (StepName "wait") 60)
      now <- getCurrentTime
      Right early <- Store.runStoreIO storeHandle (findUnfinishedWorkflowIds now)
      early `shouldBe` []
      -- Due, but the timer worker has not fired it yet: the suspended arm.
      let dueAt = addUTCTime 61 now
      Right due <- Store.runStoreIO storeHandle (findUnfinishedWorkflowIds dueAt)
      due `shouldBe` [("qs-1", "quiet-sleep")]
      Right (Just _) <-
        Store.runStoreIO storeHandle $
          runWorkflowTimerWorker Nothing dueAt (\_ -> pure Nothing)
      Right (Just fired) <- Store.runStoreIO storeHandle $ Instance.lookupInstance name wid
      fired ^. #status `shouldBe` Instance.WfRunning
      Right hint <- Store.runStoreIO storeHandle $ workflowWakeAfter name wid
      hint `shouldBe` Nothing
      -- Now discovered through the running arm, with no hint left to expire.
      firedAt <- getCurrentTime
      Right visible <- Store.runStoreIO storeHandle (findUnfinishedWorkflowIds firedAt)
      visible `shouldBe` [("qs-1", "quiet-sleep")]

    -- A crashed workflow stays 'running', so exact discovery keeps returning it;
    -- what paces the retry is claimInstance's next_attempt_at gate, which is
    -- reported distinctly from a live foreign lease.
    it "keeps a crashed workflow discovered while its backoff gate paces retries" $ \storeHandle -> do
      let name = requireWorkflowName "crash-visible"
          wid = requireWorkflowId "cvz-1"
          opts =
            defaultWorkflowResumeOptions
              & #maxAttempts
              .~ 3
              & #logEvent
              .~ const (pure ())
          registry = Map.singleton name (WorkflowDef (\_ -> liftIO (throwIO SimulatedCrash) *> pure (0 :: Int)))
          pass = Store.runStoreIO storeHandle (resumeWorkflowsOnce opts registry)
      seededAt <- getCurrentTime
      Right () <-
        Store.runStoreIO storeHandle $
          appendJournalEntry name wid (StepRecorded "seed" (toJSON True) seededAt)
      Right first <- pass
      (discovered first, resumed first, failed first) `shouldBe` (1, 1, 0)
      Right (Just crashed) <- Store.runStoreIO storeHandle $ Instance.lookupInstance name wid
      crashed ^. #status `shouldBe` Instance.WfRunning
      crashed ^. #attempts `shouldBe` 1
      Right second <- pass
      (discovered second, paced second, leaseSkipped second) `shouldBe` (1, 1, 0)

    it "a bounded drain loop terminates over a pool that cannot advance" $ \storeHandle -> do
      let crashName = requireWorkflowName "drain-crash"
          crashWid = requireWorkflowId "drain-crash-1"
          ghostName = requireWorkflowName "drain-ghost"
          ghostWid = requireWorkflowId "drain-ghost-1"
          opts =
            defaultWorkflowResumeOptions
              & #maxAttempts
              .~ 3
              & #logEvent
              .~ const (pure ())
          registry =
            Map.singleton
              crashName
              (WorkflowDef (\_ -> liftIO (throwIO SimulatedCrash) *> pure (0 :: Int)))
          pass = Store.runStoreIO storeHandle (resumeWorkflowsOnce opts registry)
          drain 0 acc = pure acc
          drain n acc = do
            Right summary <- pass
            if advanced summary > 0
              then drain (n - 1 :: Int) (acc <> [summary])
              else pure (acc <> [summary])
      seededAt <- getCurrentTime
      for_ [(crashName, crashWid), (ghostName, ghostWid)] $ \(name, wid) -> do
        Right () <-
          Store.runStoreIO storeHandle $
            appendJournalEntry name wid (StepRecorded "seed" (toJSON True) seededAt)
        pure ()
      passes <- drain 10 []
      length passes `shouldBe` 1
      case passes of
        [summary] -> do
          (discovered summary, resumed summary, unknownName summary, advanced summary)
            `shouldBe` (2, 1, 1, 0)
          unregisteredNames summary `shouldBe` Set.singleton "drain-ghost"
        other -> expectationFailure ("expected one drain pass, got " <> show other)
      Right blocked <- pass
      (discovered blocked, paced blocked, unknownName blocked, advanced blocked)
        `shouldBe` (2, 1, 1, 0)
      unregisteredNames blocked `shouldBe` Set.singleton "drain-ghost"

    it "a bounded drain loop terminates over a due sleep with no timer worker" $ \storeHandle -> do
      counter <- newIORef (0 :: Int)
      let name = requireWorkflowName "drain-due-sleep"
          wid = requireWorkflowId "dds-1"
          opts = defaultWorkflowResumeOptions & #logEvent .~ const (pure ())
          registry =
            Map.singleton name (WorkflowDef (\_ -> sleepDemoNamed counter (StepName "wait") (-1)))
          pass = Store.runStoreIO storeHandle (resumeWorkflowsOnce opts registry)
          drain 0 acc = pure acc
          drain n acc = do
            Right summary <- pass
            if advanced summary > 0
              then drain (n - 1 :: Int) (acc <> [summary])
              else pure (acc <> [summary])
      -- Arm the sleep with an already-due fire time. No timer worker ever fires it.
      Right Suspended <-
        Store.runStoreIO storeHandle $
          runWorkflow name wid (sleepDemoNamed counter (StepName "wait") (-1))
      readIORef counter `shouldReturn` 1
      passes <- drain 5 []
      length passes `shouldBe` 1
      case passes of
        [summary] ->
          (discovered summary, resumed summary, stillSuspended summary, advanced summary, sleepDue summary)
            `shouldBe` (1, 1, 1, 0, 1)
        other -> expectationFailure ("expected one drain pass, got " <> show other)
      Right blocked <- pass
      (discovered blocked, stillSuspended blocked, advanced blocked, sleepDue blocked)
        `shouldBe` (1, 1, 0, 1)
      -- Replay-only: neither step body re-ran.
      readIORef counter `shouldReturn` 1
      -- The candidate is still discoverable, blocked on the timer worker rather than lost.
      Right (Just row) <- Store.runStoreIO storeHandle $ Instance.lookupInstance name wid
      row ^. #status `shouldBe` Instance.WfSuspended
      Right hint <- Store.runStoreIO storeHandle $ workflowWakeAfter name wid
      hint `shouldSatisfy` isJust

  describe "Keiro.Workflow terminal boundaries" $ around (withFreshStore fixture) $ do
    -- The asymmetry this closes: cancellation stopped a run at the next step
    -- boundary, terminal failure did not. Before the append transaction checked
    -- both markers, this workflow ran step "two" and reported Completed.
    it "stops at the next step boundary when a workflow is failed mid-run" $ \storeHandle -> do
      counter <- newIORef (0 :: Int)
      let name = requireWorkflowName "self-fail"
          wid = requireWorkflowId "sf-1"
      outcome <-
        Store.runStoreIO storeHandle $
          runWorkflow name wid (selfFailingWorkflow name wid counter)
      outcome `shouldBe` Right Keiro.Workflow.Failed
      -- Step one's action ran (its side effect is at-least-once at boundaries);
      -- step two's never did.
      readIORef counter `shouldReturn` 1
      -- Step one's own append is the one the in-transaction check has to refuse:
      -- the marker landed *inside* that action, after the pre-action probe had
      -- already passed. Nothing more is journaled into a terminal workflow.
      Right recordedOne <- Store.runStoreIO storeHandle $ stepExists name wid 0 "one"
      recordedOne `shouldBe` False
      Right recordedTwo <- Store.runStoreIO storeHandle $ stepExists name wid 0 "two"
      recordedTwo `shouldBe` False
      Right recorded <-
        Store.runStoreIO storeHandle $
          Store.readStreamForward (StreamName "wf:self-fail-sf-1") (StreamVersion 0) 10
      Right decoded <- pure (traverse (decodeRecorded workflowJournalCodec) (Vector.toList recorded))
      any (\case WorkflowFailed {} -> True; _ -> False) decoded `shouldBe` True
      any (\case StepRecorded "two" _ _ -> True; _ -> False) decoded `shouldBe` False

    it "declines an ordinary append into a cancelled workflow without erroring" $ \storeHandle -> do
      let name = requireWorkflowName "refuse-cancelled"
          wid = requireWorkflowId "rc-1"
      now <- getCurrentTime
      Right () <-
        Store.runStoreIO storeHandle $ appendJournalEntry name wid (WorkflowCancelled now)
      Right () <-
        Store.runStoreIO storeHandle $
          appendJournalEntry name wid (StepRecorded "late" (toJSON True) now)
      Right present <- Store.runStoreIO storeHandle $ stepExists name wid 0 "late"
      present `shouldBe` False

    -- A wake source settles its own durable row even when it cannot deliver:
    -- the promise is resolved, the journal entry is not written.
    it "completes an awakeable owned by a failed workflow but journals nothing" $ \storeHandle -> do
      aidRef <- newIORef Nothing
      let name = requireWorkflowName "refuse-signal"
          wid = requireWorkflowId "rs-1"
      Right Suspended <-
        Store.runStoreIO storeHandle $ runWorkflow name wid (approvalFlowWithId aidRef)
      aid <- readRequiredAwakeableId aidRef
      failedAt <- getCurrentTime
      Right () <-
        Store.runStoreIO storeHandle $
          appendJournalEntry name wid (WorkflowFailed "ceiling reached" failedAt)
      Right signalled <- Store.runStoreIO storeHandle $ signalAwakeable aid ("ok" :: Text)
      signalled `shouldBe` True
      Right (Just row) <- Store.runStoreIO storeHandle $ Awk.lookupAwakeable (awakeableIdToUuid aid)
      row ^. #status `shouldBe` Awk.Completed
      Right delivered <-
        Store.runStoreIO storeHandle $
          stepExists name wid 0 (awakeableStepPrefix <> awakeableIdText aid)
      delivered `shouldBe` False

    -- The refusal reads the derived failure-marker index row, which
    -- resurrection deletes, so a revived workflow accepts deliveries again by
    -- construction (ADR 8: failure history is immutable, derived state is
    -- revivable).
    it "accepts a wake append again after the workflow is resurrected" $ \storeHandle -> do
      aidRef <- newIORef Nothing
      let name = requireWorkflowName "revive-delivery"
          wid = requireWorkflowId "rd-1"
      Right Suspended <-
        Store.runStoreIO storeHandle $ runWorkflow name wid (approvalFlowWithId aidRef)
      aid <- readRequiredAwakeableId aidRef
      failedAt <- getCurrentTime
      Right () <-
        Store.runStoreIO storeHandle $
          appendJournalEntry name wid (WorkflowFailed "ceiling reached" failedAt)
      Right Instance.WorkflowResurrected <-
        Store.runStoreIO storeHandle $ Instance.resurrectFailedWorkflow name wid
      Right signalled <- Store.runStoreIO storeHandle $ signalAwakeable aid ("ok" :: Text)
      signalled `shouldBe` True
      Right delivered <-
        Store.runStoreIO storeHandle $
          stepExists name wid 0 (awakeableStepPrefix <> awakeableIdText aid)
      delivered `shouldBe` True
      Store.runStoreIO storeHandle (runWorkflow name wid (approvalFlowWithId aidRef))
        `shouldReturn` Right (Completed "ok!")

    -- Defense in depth for the sleep fire: its instance-status guard cannot see
    -- a cancellation whose instance row was already collected, but the append
    -- transaction still refuses. The timer is marked fired regardless, so it is
    -- not requeued forever against a workflow that will never accept it.
    it "marks a sleep timer fired without delivering into a cancelled workflow" $ \storeHandle -> do
      counter <- newIORef (0 :: Int)
      let name = requireWorkflowName "refuse-sleep"
          wid = requireWorkflowId "rsl-1"
      Right Suspended <-
        Store.runStoreIO storeHandle $
          runWorkflow name wid (sleepDemoNamed counter (StepName "wait") 0)
      cancelledAt <- getCurrentTime
      Right () <-
        Store.runStoreIO storeHandle $ appendJournalEntry name wid (WorkflowCancelled cancelledAt)
      -- Partial GC: the instance row is gone, so the fire action's terminal
      -- guard finds nothing and proceeds to the append.
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $
            Tx.statement ("rsl-1", "refuse-sleep") deleteWorkflowInstanceStmt
      claimTime <- getCurrentTime
      Right (Just claimed) <- Store.runStoreIO storeHandle $ claimDueTimer claimTime
      Right fired <- Store.runStoreIO storeHandle $ workflowSleepFireAction claimed
      fired `shouldSatisfy` isJust
      Right delivered <- Store.runStoreIO storeHandle $ stepExists name wid 0 "sleep:wait"
      delivered `shouldBe` False

  describe "Keiro.Workflow.Awakeable" $ do
    around (withFreshStore fixture) $ do
      it "schema: registers, completes once (idempotent), cancels, and counts pending rows" $ \storeHandle -> do
        let aidA = sampleUuid
            aidB = sampleUuid2
        now <- getCurrentTime
        Right () <- Store.runStoreIO storeHandle $ Store.runTransaction $ do
          Awk.registerAwakeableTx aidA "sch" "1"
          Awk.registerAwakeableTx aidB "sch" "1"
        Right pendingCount <- Store.runStoreIO storeHandle Awk.countPendingAwakeables
        pendingCount `shouldBe` 2
        Right (Just rowA) <- Store.runStoreIO storeHandle $ Awk.lookupAwakeable aidA
        rowA ^. #status `shouldBe` Awk.Pending
        rowA ^. #payload `shouldBe` Nothing
        -- Complete A once; the status-guarded UPDATE makes a re-complete a no-op.
        Right firstComplete <-
          Store.runStoreIO storeHandle $
            Store.runTransaction $
              Awk.completeAwakeableTx aidA (toJSON ("done" :: Text)) now
        firstComplete `shouldBe` True
        Right secondComplete <-
          Store.runStoreIO storeHandle $
            Store.runTransaction $
              Awk.completeAwakeableTx aidA (toJSON ("again" :: Text)) now
        secondComplete `shouldBe` False
        Right (Just rowA') <- Store.runStoreIO storeHandle $ Awk.lookupAwakeable aidA
        rowA' ^. #status `shouldBe` Awk.Completed
        rowA' ^. #payload `shouldBe` Just (toJSON ("done" :: Text))
        -- Cancel the still-pending B; both rows are now resolved. The guarded
        -- UPDATE returns the owner coordinates so the caller can flip the
        -- owning instance row in the same transaction.
        Right cancelled <-
          Store.runStoreIO storeHandle $
            Store.runTransaction $
              Awk.cancelAwakeableTx aidB
        cancelled `shouldBe` Just ("sch", "1")
        Right reCancelled <-
          Store.runStoreIO storeHandle $
            Store.runTransaction $
              Awk.cancelAwakeableTx aidB
        reCancelled `shouldBe` Nothing
        Right pendingAfter <- Store.runStoreIO storeHandle Awk.countPendingAwakeables
        pendingAfter `shouldBe` 0

      it "suspends on an unsignalled awakeable, recording a pending row and no completion" $ \storeHandle -> do
        aidRef <- newIORef Nothing
        let name = requireWorkflowName "approval"
            wid = requireWorkflowId "wf1"
        outcome1 <- Store.runStoreIO storeHandle $ runWorkflow name wid (approvalFlowWithId aidRef)
        outcome1 `shouldBe` Right Suspended
        aid <- readRequiredAwakeableId aidRef
        Right (Just row) <- Store.runStoreIO storeHandle $ Awk.lookupAwakeable (awakeableIdToUuid aid)
        row ^. #status `shouldBe` Awk.Pending
        row ^. #payload `shouldBe` Nothing
        Right pendingNow <- Store.runStoreIO storeHandle Awk.countPendingAwakeables
        pendingNow `shouldBe` 1
        Right recorded <-
          Store.runStoreIO storeHandle $
            Store.readStreamForward (StreamName "wf:approval-wf1") (StreamVersion 0) 100
        traverse (decodeRecorded workflowJournalCodec) (Vector.toList recorded)
          `shouldSatisfy` \case
            Right [StepRecorded stepName value _] ->
              stepName == awakeableAllocStepPrefix <> "approval" && value == toJSON aid
            _ -> False

      it "resumes with the signalled payload after signalAwakeable" $ \storeHandle -> do
        aidRef <- newIORef Nothing
        let name = requireWorkflowName "approval"
            wid = requireWorkflowId "wf1"
        Right Suspended <- Store.runStoreIO storeHandle $ runWorkflow name wid (approvalFlowWithId aidRef)
        aid <- readRequiredAwakeableId aidRef
        let awkStep = "awk:" <> awakeableIdText aid
        Right signalled <- Store.runStoreIO storeHandle $ signalAwakeable aid ("ok" :: Text)
        signalled `shouldBe` True
        Right (Just row) <- Store.runStoreIO storeHandle $ Awk.lookupAwakeable (awakeableIdToUuid aid)
        row ^. #status `shouldBe` Awk.Completed
        row ^. #payload `shouldBe` Just (toJSON ("ok" :: Text))
        Right afterSignal <-
          Store.runStoreIO storeHandle $
            Store.readStreamForward (StreamName "wf:approval-wf1") (StreamVersion 0) 100
        traverse (decodeRecorded workflowJournalCodec) (Vector.toList afterSignal)
          `shouldSatisfy` \case
            Right [StepRecorded allocStep _ _, StepRecorded s r _] ->
              allocStep == awakeableAllocStepPrefix <> "approval" && s == awkStep && r == toJSON ("ok" :: Text)
            _ -> False
        outcome2 <- Store.runStoreIO storeHandle $ runWorkflow name wid (approvalFlowWithId aidRef)
        outcome2 `shouldBe` Right (Completed "ok!")
        Right afterResume <-
          Store.runStoreIO storeHandle $
            Store.readStreamForward (StreamName "wf:approval-wf1") (StreamVersion 0) 100
        traverse (decodeRecorded workflowJournalCodec) (Vector.toList afterResume)
          `shouldSatisfy` \case
            Right [StepRecorded allocStep _ _, StepRecorded s1 _ _, StepRecorded "use" _ _, WorkflowCompleted _] ->
              allocStep == awakeableAllocStepPrefix <> "approval" && s1 == awkStep
            _ -> False

      it "is idempotent: a second signal returns False and does not change the value" $ \storeHandle -> do
        aidRef <- newIORef Nothing
        let name = requireWorkflowName "idem"
            wid = requireWorkflowId "wf-i"
        Right Suspended <- Store.runStoreIO storeHandle $ runWorkflow name wid (approvalFlowWithId aidRef)
        aid <- readRequiredAwakeableId aidRef
        let awkStep = "awk:" <> awakeableIdText aid
        Right True <- Store.runStoreIO storeHandle $ signalAwakeable aid ("ok" :: Text)
        Right again <- Store.runStoreIO storeHandle $ signalAwakeable aid ("later" :: Text)
        again `shouldBe` False
        Right (Just row) <- Store.runStoreIO storeHandle $ Awk.lookupAwakeable (awakeableIdToUuid aid)
        row ^. #payload `shouldBe` Just (toJSON ("ok" :: Text))
        Right recorded <-
          Store.runStoreIO storeHandle $
            Store.readStreamForward (StreamName "wf:idem-wf-i") (StreamVersion 0) 100
        Right decoded <- pure (traverse (decodeRecorded workflowJournalCodec) (Vector.toList recorded))
        [r | StepRecorded s r _ <- decoded, s == awkStep] `shouldBe` [toJSON ("ok" :: Text)]

      it "throws WorkflowAwakeableCancelled after cancelAwakeable" $ \storeHandle -> do
        aidRef <- newIORef Nothing
        let name = requireWorkflowName "cancelwf"
            wid = requireWorkflowId "wf2"
        Right Suspended <- Store.runStoreIO storeHandle $ runWorkflow name wid (approvalFlowWithId aidRef)
        aid <- readRequiredAwakeableId aidRef
        Right cancelled <- Store.runStoreIO storeHandle $ cancelAwakeable aid
        cancelled `shouldBe` True
        Right (Just row) <- Store.runStoreIO storeHandle $ Awk.lookupAwakeable (awakeableIdToUuid aid)
        row ^. #status `shouldBe` Awk.Cancelled
        Store.runStoreIO storeHandle (runWorkflow name wid (approvalFlowWithId aidRef))
          `shouldThrow` (== WorkflowAwakeableCancelled aid)
        Right recorded <-
          Store.runStoreIO storeHandle $
            Store.readStreamForward (StreamName "wf:cancelwf-wf2") (StreamVersion 0) 100
        Right decoded <- pure (traverse (decodeRecorded workflowJournalCodec) (Vector.toList recorded))
        any (\case WorkflowCompleted {} -> True; _ -> False) decoded `shouldBe` False

      it "re-appends a missing journal entry when re-signalled (crash-safe)" $ \storeHandle -> do
        aidRef <- newIORef Nothing
        let name = requireWorkflowName "crash"
            wid = requireWorkflowId "wf3"
        Right Suspended <- Store.runStoreIO storeHandle $ runWorkflow name wid (approvalFlowWithId aidRef)
        aid <- readRequiredAwakeableId aidRef
        let awkStep = "awk:" <> awakeableIdText aid
        -- Simulate "row completed but the journal append did not happen" by
        -- completing the row directly, bypassing signalAwakeable's journal write.
        now <- getCurrentTime
        Right completedRow <-
          Store.runStoreIO storeHandle $
            Store.runTransaction $
              Awk.completeAwakeableTx (awakeableIdToUuid aid) (toJSON ("ok" :: Text)) now
        completedRow `shouldBe` True
        Right beforeRepair <-
          Store.runStoreIO storeHandle $
            Store.readStreamForward (StreamName "wf:crash-wf3") (StreamVersion 0) 100
        Right beforeDecoded <- pure (traverse (decodeRecorded workflowJournalCodec) (Vector.toList beforeRepair))
        [() | StepRecorded s _ _ <- beforeDecoded, s == awkStep] `shouldBe` []
        -- A re-signal with the same payload returns False (already completed) but
        -- repairs the missing journal entry from the stored payload.
        Right repaired <- Store.runStoreIO storeHandle $ signalAwakeable aid ("ok" :: Text)
        repaired `shouldBe` False
        Right afterRepair <-
          Store.runStoreIO storeHandle $
            Store.readStreamForward (StreamName "wf:crash-wf3") (StreamVersion 0) 100
        Right afterDecoded <- pure (traverse (decodeRecorded workflowJournalCodec) (Vector.toList afterRepair))
        [r | StepRecorded s r _ <- afterDecoded, s == awkStep] `shouldBe` [toJSON ("ok" :: Text)]

      it "repairs a completed awakeable row from the await arm without a second signal" $ \storeHandle -> do
        aidRef <- newIORef Nothing
        let name = requireWorkflowName "crash-arm"
            wid = requireWorkflowId "wf4"
        Right Suspended <- Store.runStoreIO storeHandle $ runWorkflow name wid (approvalFlowWithId aidRef)
        aid <- readRequiredAwakeableId aidRef
        let awkStep = "awk:" <> awakeableIdText aid
        now <- getCurrentTime
        Right True <-
          Store.runStoreIO storeHandle $
            Store.runTransaction $
              Awk.completeAwakeableTx (awakeableIdToUuid aid) (toJSON ("ok" :: Text)) now
        repairedRun <- Store.runStoreIO storeHandle $ runWorkflow name wid (approvalFlowWithId aidRef)
        repairedRun `shouldBe` Right Suspended
        Right repairedJournal <-
          Store.runStoreIO storeHandle $
            Store.readStreamForward (StreamName "wf:crash-arm-wf4") (StreamVersion 0) 100
        Right repairedDecoded <- pure (traverse (decodeRecorded workflowJournalCodec) (Vector.toList repairedJournal))
        [r | StepRecorded s r _ <- repairedDecoded, s == awkStep] `shouldBe` [toJSON ("ok" :: Text)]
        completed <- Store.runStoreIO storeHandle $ runWorkflow name wid (approvalFlowWithId aidRef)
        completed `shouldBe` Right (Completed "ok!")

      it "refuses a forged coordinate-derived id for a fresh awakeable" $ \storeHandle -> do
        aidRef <- newIORef Nothing
        let name = requireWorkflowName "fresh-awake"
            wid = requireWorkflowId "fa-1"
            forged = AwakeableId (uuidLiteral "5ef005d1-ca52-5ba4-b14e-12a113fcacaa")
        Right Suspended <- Store.runStoreIO storeHandle $ runWorkflow name wid (approvalFlowWithId aidRef)
        real <- readRequiredAwakeableId aidRef
        real `shouldNotBe` forged
        Right forgedSignal <- Store.runStoreIO storeHandle $ signalAwakeable forged ("bad" :: Text)
        forgedSignal `shouldBe` False
        Right stillSuspended <- Store.runStoreIO storeHandle $ runWorkflow name wid (approvalFlowWithId aidRef)
        stillSuspended `shouldBe` Suspended
        Right realSignal <- Store.runStoreIO storeHandle $ signalAwakeable real ("ok" :: Text)
        realSignal `shouldBe` True
        completed <- Store.runStoreIO storeHandle $ runWorkflow name wid (approvalFlowWithId aidRef)
        completed `shouldBe` Right (Completed "ok!")

      it "allocates a fresh id despite a seeded generation-0 deterministic row" $ \storeHandle -> do
        aidRef <- newIORef Nothing
        let name = requireWorkflowName "legacy-awake"
            wid = requireWorkflowId "la-1"
            legacy = AwakeableId (uuidLiteral "0bc7bfd8-365e-59ba-8f57-023bb0e4c101")
        Right () <-
          Store.runStoreIO storeHandle $
            Store.runTransaction $
              Awk.registerAwakeableTx (awakeableIdToUuid legacy) (Identity.unWorkflowName name) (Identity.unWorkflowId wid)
        Right Suspended <- Store.runStoreIO storeHandle $ runWorkflow name wid (approvalFlowWithId aidRef)
        allocated <- readRequiredAwakeableId aidRef
        allocated `shouldNotBe` legacy
        Right True <- Store.runStoreIO storeHandle $ signalAwakeable allocated ("ok" :: Text)
        completed <- Store.runStoreIO storeHandle $ runWorkflow name wid (approvalFlowWithId aidRef)
        completed `shouldBe` Right (Completed "ok!")

      it "allocates a fresh id despite a seeded pre-UTF-8 row" $ \storeHandle -> do
        aidRef <- newIORef Nothing
        let name = requireWorkflowName "legacy-awake"
            wid = requireWorkflowId "la-1"
            legacy = AwakeableId (uuidLiteral "c4eb4dfa-4108-577d-8e92-84edb337a48b")
        Right () <-
          Store.runStoreIO storeHandle $
            Store.runTransaction $
              Awk.registerAwakeableTx (awakeableIdToUuid legacy) (Identity.unWorkflowName name) (Identity.unWorkflowId wid)
        Right Suspended <- Store.runStoreIO storeHandle $ runWorkflow name wid (unicodeApprovalFlowWithId aidRef)
        allocated <- readRequiredAwakeableId aidRef
        allocated `shouldNotBe` legacy
        Right True <- Store.runStoreIO storeHandle $ signalAwakeable allocated ("ok" :: Text)
        completed <- Store.runStoreIO storeHandle $ runWorkflow name wid (unicodeApprovalFlowWithId aidRef)
        completed `shouldBe` Right (Completed "ok!")

      it "allocates a fresh awakeable for the same label after continueAsNew" $ \storeHandle -> do
        idsRef <- newIORef []
        let name = requireWorkflowName "awake-roll"
            wid = requireWorkflowId "ar-1"
            body = rollingAwakeableWorkflow idsRef
        Right Suspended <- Store.runStoreIO storeHandle $ runWorkflow name wid body
        ids1 <- readIORef idsRef
        [firstAid] <- pure ids1
        Right True <- Store.runStoreIO storeHandle $ signalAwakeable firstAid ("first" :: Text)
        Right ContinuedAsNew <- Store.runStoreIO storeHandle $ runWorkflow name wid body
        Right Suspended <- Store.runStoreIO storeHandle $ runWorkflow name wid body
        ids2 <- readIORef idsRef
        case ids2 of
          [firstAgain, secondAid] -> do
            firstAgain `shouldBe` firstAid
            secondAid `shouldNotBe` firstAid
            Right staleSignal <- Store.runStoreIO storeHandle $ signalAwakeable firstAid ("stale" :: Text)
            staleSignal `shouldBe` False
            Right stillSuspended <- Store.runStoreIO storeHandle $ runWorkflow name wid body
            stillSuspended `shouldBe` Suspended
            Right True <- Store.runStoreIO storeHandle $ signalAwakeable secondAid ("second" :: Text)
            completed <- Store.runStoreIO storeHandle $ runWorkflow name wid body
            completed `shouldBe` Right (Completed "second")
          other -> expectationFailure ("expected two awakeable ids, got " <> show other)

  describe "Keiro.Workflow awakeable registration" $ around (withFreshStore fixture) $ do
    it "registers the row before a journaled hand-off can expose the id" $ \storeHandle -> do
      aidRef <- newIORef Nothing
      let name = requireWorkflowName "awakeable-signal-gap"
          wid = requireWorkflowId "asg-1"
      Right Suspended <-
        Store.runStoreIO storeHandle $
          runWorkflow name wid (publishAwakeableBeforeAwait aidRef)
      aid <- readRequiredAwakeableId aidRef
      Right (Just pendingRow) <-
        Store.runStoreIO storeHandle $
          Awk.lookupAwakeable (awakeableIdToUuid aid)
      pendingRow ^. #status `shouldBe` Awk.Pending

      Right signalled <-
        Store.runStoreIO storeHandle $
          signalAwakeable aid ("ok" :: Text)
      signalled `shouldBe` True
      Right (Just completedRow) <-
        Store.runStoreIO storeHandle $
          Awk.lookupAwakeable (awakeableIdToUuid aid)
      completedRow ^. #status `shouldBe` Awk.Completed

      let unknown =
            AwakeableId
              (uuidLiteral "00000000-0000-0000-0000-0000000002f2")
      Right unknownSignal <-
        Store.runStoreIO storeHandle $
          signalAwakeable unknown ("forged" :: Text)
      unknownSignal `shouldBe` False

      completed <-
        Store.runStoreIO storeHandle $
          runWorkflow name wid (awaitPublishedAwakeable aidRef)
      completed `shouldBe` Right (Completed "ok")

  describe "Keiro.Workflow awakeable signal race" $ around (withFreshStore fixture) $ do
    it "does not append a value when cancellation wins after the signal pre-read" $ \storeHandle -> do
      aidRef <- newIORef Nothing
      let name = requireWorkflowName "awakeable-cancel-race"
          wid = requireWorkflowId "acr-1"
      Right Suspended <-
        Store.runStoreIO storeHandle $
          runWorkflow name wid (approvalFlowWithId aidRef)
      aid <- readRequiredAwakeableId aidRef
      Right (Just stalePendingRow) <-
        Store.runStoreIO storeHandle $
          Awk.lookupAwakeable (awakeableIdToUuid aid)
      Right cancelled <- Store.runStoreIO storeHandle $ cancelAwakeable aid
      cancelled `shouldBe` True
      Right signalled <-
        Store.runStoreIO storeHandle $
          signalAwakeableFrom stalePendingRow ("late" :: Text)
      signalled `shouldBe` False
      Right recorded <-
        Store.runStoreIO storeHandle $
          stepExists
            name
            wid
            0
            (awakeableStepPrefix <> awakeableIdText aid)
      recorded `shouldBe` False
      Store.runStoreIO storeHandle (runWorkflow name wid (approvalFlowWithId aidRef))
        `shouldThrow` (== WorkflowAwakeableCancelled aid)

  describe "Keiro.Workflow.Child" $ do
    -- M2: the reserved spawn/result step-name derivations are stable.
    it "derives the child spawn and result step names" $ do
      childSpawnStepName (requireWorkflowId "c1") `shouldBe` "child:c1"
      childResultStepName (requireWorkflowId "c1") `shouldBe` "child:c1:result"

    -- M3(a): the new terminal journal constructors round-trip through the codec.
    it "round-trips WorkflowCancelled and WorkflowFailed through the journal codec" $ do
      let t = UTCTime (ModifiedJulianDay 0) 0
          rt ev = (workflowJournalCodec ^. #decode) ((workflowJournalCodec ^. #eventType) ev) ((workflowJournalCodec ^. #encode) ev)
      rt (WorkflowCancelled t) `shouldBe` Right (WorkflowCancelled t)
      rt (WorkflowFailed "boom" t) `shouldBe` Right (WorkflowFailed "boom" t)

    around (withFreshStore fixture) $ do
      -- M1: the keiro_workflow_children table and its schema helpers.
      it "schema: registers, completes, cancels, and counts child links" $ \storeHandle -> do
        Right () <-
          Store.runStoreIO storeHandle $
            Store.runTransaction $
              Child.registerChildTx "c-1" "ship" "p-1" "parent" "child:c-1:result"
        Right (Just row) <- Store.runStoreIO storeHandle $ Child.lookupChild "c-1" "ship"
        row ^. #status `shouldBe` Child.Running
        row ^. #parentId `shouldBe` "p-1"
        row ^. #parentName `shouldBe` "parent"
        row ^. #awaitStep `shouldBe` "child:c-1:result"
        now <- getCurrentTime
        Right firstComplete <-
          Store.runStoreIO storeHandle $
            Store.runTransaction $
              Child.markChildResultTx "c-1" "ship" (toJSON ("packed+labelled" :: Text)) now
        firstComplete `shouldBe` True
        Right secondComplete <-
          Store.runStoreIO storeHandle $
            Store.runTransaction $
              Child.markChildResultTx "c-1" "ship" (toJSON ("again" :: Text)) now
        secondComplete `shouldBe` False
        Right () <-
          Store.runStoreIO storeHandle $
            Store.runTransaction $
              Child.registerChildTx "c-2" "ship" "p-1" "parent" "child:c-2:result"
        Right cancelled <-
          Store.runStoreIO storeHandle $
            Store.runTransaction $
              Child.markChildCancelledTx "c-2" "ship"
        cancelled `shouldBe` True
        Right kids <- Store.runStoreIO storeHandle $ Child.lookupChildrenOfParent "p-1" "parent"
        map (^. #childId) kids `shouldBe` ["c-1", "c-2"]
        Right active <- Store.runStoreIO storeHandle Child.countActiveChildren
        active `shouldBe` (0 :: Int)
        Right st <- Store.runStoreIO storeHandle $ Child.childStatus "c-1" "ship"
        st `shouldBe` Just Child.ChildCompleted

      -- M4: spawn -> drive the child (with the completion hook) -> resume parent.
      it "spawns a child, drives it, propagates its result, and resumes the parent to Completed" $ \storeHandle -> do
        let childWid = requireWorkflowId "ship-1"
        suspended <-
          Store.runStoreIO storeHandle $
            runWorkflow (requireWorkflowName "parent") (requireWorkflowId "p1") (parentWorkflow childWid)
        suspended `shouldBe` Right Suspended
        Right parentJournal1 <-
          Store.runStoreIO storeHandle $
            Store.readStreamForward (StreamName "wf:parent-p1") (StreamVersion 0) 10
        Right decoded1 <- pure (traverse (decodeRecorded workflowJournalCodec) (Vector.toList parentJournal1))
        decoded1 `shouldSatisfy` \case
          [StepRecorded "child:ship-1" _ _] -> True
          _ -> False
        Right (Just childRow) <- Store.runStoreIO storeHandle $ Child.lookupChild "ship-1" "ship"
        childRow ^. #status `shouldBe` Child.Running
        childRow ^. #parentId `shouldBe` "p1"
        childRow ^. #parentName `shouldBe` "parent"
        childRow ^. #awaitStep `shouldBe` "child:ship-1:result"
        -- 2) drive the child through runChildWorkflow (propagates on completion).
        childOutcome <-
          Store.runStoreIO storeHandle $
            runChildWorkflow defaultWorkflowRunOptions (requireWorkflowName "ship") childWid shipWorkflow
        childOutcome `shouldBe` Right (Completed "packed+labelled")
        Right childJournal <-
          Store.runStoreIO storeHandle $
            Store.readStreamForward (StreamName "wf:ship-ship-1") (StreamVersion 0) 10
        traverse (decodeRecorded workflowJournalCodec) (Vector.toList childJournal)
          `shouldSatisfy` \case
            Right [StepRecorded "pack" _ _, StepRecorded "label" _ _, WorkflowCompleted _] -> True
            _ -> False
        Right parentJournal2 <-
          Store.runStoreIO storeHandle $
            Store.readStreamForward (StreamName "wf:parent-p1") (StreamVersion 0) 10
        Right decoded2 <- pure (traverse (decodeRecorded workflowJournalCodec) (Vector.toList parentJournal2))
        [r | StepRecorded "child:ship-1:result" r _ <- decoded2]
          `shouldBe` [object ["ok" Aeson..= ("packed+labelled" :: Text)]]
        Right (Just childRow2) <- Store.runStoreIO storeHandle $ Child.lookupChild "ship-1" "ship"
        childRow2 ^. #status `shouldBe` Child.ChildCompleted
        -- 3) resume the parent: it replays past awaitChild and completes.
        resumed <-
          Store.runStoreIO storeHandle $
            runWorkflow (requireWorkflowName "parent") (requireWorkflowId "p1") (parentWorkflow childWid)
        resumed `shouldBe` Right (Completed "done:packed+labelled")
        Right parentJournal3 <-
          Store.runStoreIO storeHandle $
            Store.readStreamForward (StreamName "wf:parent-p1") (StreamVersion 0) 10
        Right decoded3 <- pure (traverse (decodeRecorded workflowJournalCodec) (Vector.toList parentJournal3))
        any (\case StepRecorded "notify" _ _ -> True; _ -> False) decoded3 `shouldBe` True
        any (\case WorkflowCompleted {} -> True; _ -> False) decoded3 `shouldBe` True

      it "repairs a completed child row from awaitChild without another completion hook" $ \storeHandle -> do
        let childWid = requireWorkflowId "ship-crash"
        Right Suspended <-
          Store.runStoreIO storeHandle $
            runWorkflow (requireWorkflowName "parent") (requireWorkflowId "p-crash") (parentWorkflow childWid)
        now <- getCurrentTime
        Right transitioned <-
          Store.runStoreIO storeHandle $
            Store.runTransaction $
              Child.markChildResultTx "ship-crash" "ship" (toJSON ("packed+labelled" :: Text)) now
        transitioned `shouldBe` True
        Right beforeRepair <-
          Store.runStoreIO storeHandle $
            Store.readStreamForward (StreamName "wf:parent-p-crash") (StreamVersion 0) 10
        Right beforeDecoded <- pure (traverse (decodeRecorded workflowJournalCodec) (Vector.toList beforeRepair))
        [r | StepRecorded "child:ship-crash:result" r _ <- beforeDecoded] `shouldBe` []
        repaired <-
          Store.runStoreIO storeHandle $
            runWorkflow (requireWorkflowName "parent") (requireWorkflowId "p-crash") (parentWorkflow childWid)
        repaired `shouldBe` Right Suspended
        Right afterRepair <-
          Store.runStoreIO storeHandle $
            Store.readStreamForward (StreamName "wf:parent-p-crash") (StreamVersion 0) 10
        Right afterDecoded <- pure (traverse (decodeRecorded workflowJournalCodec) (Vector.toList afterRepair))
        [r | StepRecorded "child:ship-crash:result" r _ <- afterDecoded]
          `shouldBe` [object ["ok" Aeson..= ("packed+labelled" :: Text)]]
        completed <-
          Store.runStoreIO storeHandle $
            runWorkflow (requireWorkflowName "parent") (requireWorkflowId "p-crash") (parentWorkflow childWid)
        completed `shouldBe` Right (Completed "done:packed+labelled")

      -- M5: re-invoking the parent does not re-spawn the child (crash survival).
      it "does not re-spawn the child when the parent is re-invoked" $ \storeHandle -> do
        let childWid = requireWorkflowId "ship-2"
        s1 <-
          Store.runStoreIO storeHandle $
            runWorkflow (requireWorkflowName "parent") (requireWorkflowId "p2") (parentWorkflow childWid)
        s1 `shouldBe` Right Suspended
        Right (Just beforeRow) <- Store.runStoreIO storeHandle $ Child.lookupChild "ship-2" "ship"
        let createdAt0 = beforeRow ^. #createdAt
        s2 <-
          Store.runStoreIO storeHandle $
            runWorkflow (requireWorkflowName "parent") (requireWorkflowId "p2") (parentWorkflow childWid)
        s2 `shouldBe` Right Suspended
        Right parentJournal <-
          Store.runStoreIO storeHandle $
            Store.readStreamForward (StreamName "wf:parent-p2") (StreamVersion 0) 10
        Right decoded <- pure (traverse (decodeRecorded workflowJournalCodec) (Vector.toList parentJournal))
        length [() | StepRecorded "child:ship-2" _ _ <- decoded] `shouldBe` 1
        Right kids <- Store.runStoreIO storeHandle $ Child.lookupChildrenOfParent "p2" "parent"
        length kids `shouldBe` 1
        map (^. #createdAt) kids `shouldBe` [createdAt0]

      -- M5: cancelling a child stops it and makes the parent's awaitChild throw.
      it "cancels a child: the child stops and the parent's awaitChild throws" $ \storeHandle -> do
        let childWid = requireWorkflowId "cancel-child"
            h = ChildHandle (requireWorkflowName "ship") childWid
        s1 <-
          Store.runStoreIO storeHandle $
            runWorkflow (requireWorkflowName "parent") (requireWorkflowId "p3") (parentWorkflow childWid)
        s1 `shouldBe` Right Suspended
        Right cancelled <- Store.runStoreIO storeHandle $ cancelChild h
        cancelled `shouldBe` True
        Right childJournal <-
          Store.runStoreIO storeHandle $
            Store.readStreamForward (StreamName "wf:ship-cancel-child") (StreamVersion 0) 10
        Right childDecoded <- pure (traverse (decodeRecorded workflowJournalCodec) (Vector.toList childJournal))
        any (\case WorkflowCancelled {} -> True; _ -> False) childDecoded `shouldBe` True
        Right st <- Store.runStoreIO storeHandle $ Child.childStatus "cancel-child" "ship"
        st `shouldBe` Just Child.ChildCancelled
        Right parentJournal <-
          Store.runStoreIO storeHandle $
            Store.readStreamForward (StreamName "wf:parent-p3") (StreamVersion 0) 10
        Right parentDecoded <- pure (traverse (decodeRecorded workflowJournalCodec) (Vector.toList parentJournal))
        [r | StepRecorded "child:cancel-child:result" r _ <- parentDecoded]
          `shouldBe` [object ["cancelled" Aeson..= True]]
        -- driving the child returns Cancelled and runs none of its steps.
        childOutcome <-
          Store.runStoreIO storeHandle $
            runWorkflow (requireWorkflowName "ship") childWid shipWorkflow
        childOutcome `shouldBe` Right Keiro.Workflow.Cancelled
        Right childJournal2 <-
          Store.runStoreIO storeHandle $
            Store.readStreamForward (StreamName "wf:ship-cancel-child") (StreamVersion 0) 10
        Right childDecoded2 <- pure (traverse (decodeRecorded workflowJournalCodec) (Vector.toList childJournal2))
        any (\case StepRecorded "pack" _ _ -> True; _ -> False) childDecoded2 `shouldBe` False
        -- re-invoking the parent throws WorkflowChildCancelled.
        Store.runStoreIO
          storeHandle
          (runWorkflow (requireWorkflowName "parent") (requireWorkflowId "p3") (parentWorkflow childWid))
          `shouldThrow` (== WorkflowChildCancelled (requireWorkflowName "ship") childWid)

      it "repairs a cancelled child row when cancelChild is retried after the row flip" $ \storeHandle -> do
        let childWid = requireWorkflowId "cancel-child-crash"
            h = ChildHandle (requireWorkflowName "ship") childWid
        Right Suspended <-
          Store.runStoreIO storeHandle $
            runWorkflow (requireWorkflowName "parent") (requireWorkflowId "p-cancel-crash") (parentWorkflow childWid)
        Right transitioned <-
          Store.runStoreIO storeHandle $
            Store.runTransaction $
              Child.markChildCancelledTx "cancel-child-crash" "ship"
        transitioned `shouldBe` True
        Right retried <- Store.runStoreIO storeHandle $ cancelChild h
        retried `shouldBe` False
        Right childJournal <-
          Store.runStoreIO storeHandle $
            Store.readStreamForward (StreamName "wf:ship-cancel-child-crash") (StreamVersion 0) 10
        Right childDecoded <- pure (traverse (decodeRecorded workflowJournalCodec) (Vector.toList childJournal))
        any (\case WorkflowCancelled {} -> True; _ -> False) childDecoded `shouldBe` True
        Right parentJournal <-
          Store.runStoreIO storeHandle $
            Store.readStreamForward (StreamName "wf:parent-p-cancel-crash") (StreamVersion 0) 10
        Right parentDecoded <- pure (traverse (decodeRecorded workflowJournalCodec) (Vector.toList parentJournal))
        [r | StepRecorded "child:cancel-child-crash:result" r _ <- parentDecoded]
          `shouldBe` [object ["cancelled" Aeson..= True]]

      it "heals a cancelled-but-unmarked child from runChildWorkflow" $ \storeHandle -> do
        let childWid = requireWorkflowId "cancel-child-drive"
        Right Suspended <-
          Store.runStoreIO storeHandle $
            runWorkflow (requireWorkflowName "parent") (requireWorkflowId "p-cancel-drive") (parentWorkflow childWid)
        Right True <-
          Store.runStoreIO storeHandle $
            Store.runTransaction $
              Child.markChildCancelledTx "cancel-child-drive" "ship"
        childOutcome <-
          Store.runStoreIO storeHandle $
            runChildWorkflow defaultWorkflowRunOptions (requireWorkflowName "ship") childWid shipWorkflow
        childOutcome `shouldBe` Right Keiro.Workflow.Cancelled
        Right childJournal <-
          Store.runStoreIO storeHandle $
            Store.readStreamForward (StreamName "wf:ship-cancel-child-drive") (StreamVersion 0) 10
        Right childDecoded <- pure (traverse (decodeRecorded workflowJournalCodec) (Vector.toList childJournal))
        any (\case WorkflowCancelled {} -> True; _ -> False) childDecoded `shouldBe` True
        Right parentJournal <-
          Store.runStoreIO storeHandle $
            Store.readStreamForward (StreamName "wf:parent-p-cancel-drive") (StreamVersion 0) 10
        Right parentDecoded <- pure (traverse (decodeRecorded workflowJournalCodec) (Vector.toList parentJournal))
        [r | StepRecorded "child:cancel-child-drive:result" r _ <- parentDecoded]
          `shouldBe` [object ["cancelled" Aeson..= True]]

      it "delivers an honest child result equal to the old cancellation sentinel" $ \storeHandle -> do
        let childWid = requireWorkflowId "json-cancelled-object"
        Right Suspended <-
          Store.runStoreIO storeHandle $
            runWorkflow (requireWorkflowName "json-parent") (requireWorkflowId "jp1") (jsonObjectParentWorkflow childWid)
        childOutcome <-
          Store.runStoreIO storeHandle $
            runChildWorkflow defaultWorkflowRunOptions (requireWorkflowName "json-child") childWid jsonObjectChildWorkflow
        childOutcome `shouldBe` Right (Completed (object ["cancelled" Aeson..= True]))
        completed <-
          Store.runStoreIO storeHandle $
            runWorkflow (requireWorkflowName "json-parent") (requireWorkflowId "jp1") (jsonObjectParentWorkflow childWid)
        completed `shouldBe` Right (Completed (object ["cancelled" Aeson..= True]))
        Right parentJournal <-
          Store.runStoreIO storeHandle $
            Store.readStreamForward (StreamName "wf:json-parent-jp1") (StreamVersion 0) 10
        Right parentDecoded <- pure (traverse (decodeRecorded workflowJournalCodec) (Vector.toList parentJournal))
        [r | StepRecorded "child:json-cancelled-object:result" r _ <- parentDecoded]
          `shouldBe` [object ["ok" Aeson..= object ["cancelled" Aeson..= True]]]

      it "throws WorkflowStepDecodeError when an enveloped child result has the wrong type" $ \storeHandle -> do
        let childWid = requireWorkflowId "decode-child"
        Right Suspended <-
          Store.runStoreIO storeHandle $
            runWorkflow (requireWorkflowName "parent") (requireWorkflowId "p-decode") (parentWorkflow childWid)
        Store.runStoreIO
          storeHandle
          (childCompletionHook (requireWorkflowName "ship") childWid (toJSON (42 :: Int)))
          `shouldReturn` Right ()
        Store.runStoreIO
          storeHandle
          (runWorkflow (requireWorkflowName "parent") (requireWorkflowId "p-decode") (parentWorkflow childWid))
          `shouldThrow` \case
            WorkflowStepDecodeError key _ -> key == "child:decode-child:result"
            _ -> False

      it "wakes a parent with WorkflowChildFailed when a child reaches the failure ceiling" $ \storeHandle -> do
        let childWid = requireWorkflowId "failed-child"
            registry =
              Map.fromList
                [ (requireWorkflowName "parent", WorkflowDef (\_ -> parentWorkflow childWid)),
                  (requireWorkflowName "ship", WorkflowDef (\_ -> liftIO (throwIO SimulatedCrash) *> pure ("" :: Text)))
                ]
            opts = defaultWorkflowResumeOptions & #maxAttempts .~ 1
        Right Suspended <-
          Store.runStoreIO storeHandle $
            runWorkflow (requireWorkflowName "parent") (requireWorkflowId "p-failed-child") (parentWorkflow childWid)
        Right summary <- Store.runStoreIO storeHandle $ resumeWorkflowsOnce opts registry
        failed summary `shouldBe` 1
        Right (Just childRow) <- Store.runStoreIO storeHandle $ Child.lookupChild "failed-child" "ship"
        childRow ^. #status `shouldBe` Child.ChildFailed
        Store.runStoreIO
          storeHandle
          (runWorkflow (requireWorkflowName "parent") (requireWorkflowId "p-failed-child") (parentWorkflow childWid))
          `shouldThrow` \case
            WorkflowChildFailed name identifier reason ->
              name == requireWorkflowName "ship"
                && identifier == requireWorkflowId "failed-child"
                && "SimulatedCrash" `Text.isInfixOf` reason

      it "stops at the next step boundary when a workflow is cancelled mid-run" $ \storeHandle -> do
        counter <- newIORef 0
        let name = requireWorkflowName "self-cancel"
            wid = requireWorkflowId "sc1"
        outcome <-
          Store.runStoreIO storeHandle $
            runWorkflow name wid (selfCancellingWorkflow name wid counter)
        outcome `shouldBe` Right Keiro.Workflow.Cancelled
        readIORef counter `shouldReturn` 2
        Right recorded <-
          Store.runStoreIO storeHandle $
            Store.readStreamForward (StreamName "wf:self-cancel-sc1") (StreamVersion 0) 10
        Right decoded <- pure (traverse (decodeRecorded workflowJournalCodec) (Vector.toList recorded))
        any (\case StepRecorded "three" _ _ -> True; _ -> False) decoded `shouldBe` False

      -- EP-42 worker-driven variant: the resume worker drives both parent and
      -- child from a registry, selecting childCompletionHook for the child and
      -- union-discovering the zero-step child.
      it "drives a parent and its child to completion through the resume worker" $ \storeHandle -> do
        let childWid = requireWorkflowId "ship-3"
            registry =
              Map.fromList
                [ (requireWorkflowName "parent", WorkflowDef (\_ -> parentWorkflow childWid)),
                  (requireWorkflowName "ship", WorkflowDef (\_ -> shipWorkflow))
                ]
        Right Suspended <-
          Store.runStoreIO storeHandle $
            runWorkflow (requireWorkflowName "parent") (requireWorkflowId "p4") (parentWorkflow childWid)
        let drive = Store.runStoreIO storeHandle (resumeWorkflowsOnce defaultWorkflowResumeOptions registry)
        Right _ <- drive
        Right _ <- drive
        Right _ <- drive
        Right parentJournal <-
          Store.runStoreIO storeHandle $
            Store.readStreamForward (StreamName "wf:parent-p4") (StreamVersion 0) 10
        Right parentDecoded <- pure (traverse (decodeRecorded workflowJournalCodec) (Vector.toList parentJournal))
        any (\case WorkflowCompleted {} -> True; _ -> False) parentDecoded `shouldBe` True
        Right (Just childRow) <- Store.runStoreIO storeHandle $ Child.lookupChild "ship-3" "ship"
        childRow ^. #status `shouldBe` Child.ChildCompleted

      it "attaches to a completed child after continueAsNew" $ \storeHandle -> do
        let childWid = requireWorkflowId "ship-rotated"
            parentName = requireWorkflowName "parent-rotating"
            parentId = requireWorkflowId "p-rotating"
            body = rotatingParentWorkflow childWid
        Right Suspended <- Store.runStoreIO storeHandle $ runWorkflow parentName parentId body
        childOutcome <-
          Store.runStoreIO storeHandle $
            runChildWorkflow defaultWorkflowRunOptions (requireWorkflowName "ship") childWid shipWorkflow
        childOutcome `shouldBe` Right (Completed "packed+labelled")
        Right ContinuedAsNew <- Store.runStoreIO storeHandle $ runWorkflow parentName parentId body
        repair <- Store.runStoreIO storeHandle $ runWorkflow parentName parentId body
        repair `shouldBe` Right Suspended
        completed <- Store.runStoreIO storeHandle $ runWorkflow parentName parentId body
        completed `shouldBe` Right (Completed "packed+labelled")

  describe "Keiro.Workflow.Child stored result envelope" $ around (withFreshStore fixture) $ do
    it "refuses a retired raw child result before appending a parent completion" $ \storeHandle -> do
      let parentName = requireWorkflowName "parent"
          parentId = requireWorkflowId "raw-child-result"
          childId = requireWorkflowId "c1"
          resultKey = childResultStepName childId
          child = ChildHandle (requireWorkflowName "child") childId :: ChildHandle Text
      now <- getCurrentTime
      _ <-
        Store.runStoreIO storeHandle $
          appendJournalEntry parentName parentId (StepRecorded resultKey (toJSON ("raw result" :: Text)) now)
      Store.runStoreIO storeHandle (runWorkflow parentName parentId (awaitChild child))
        `shouldThrow` \case
          WorkflowStepDecodeError key problem -> key == resultKey && "envelope" `Text.isInfixOf` problem
          _ -> False
      Right journal <-
        Store.runStoreIO storeHandle $
          Store.readStreamForward (workflowGenerationStreamName parentName parentId 0) (StreamVersion 0) 100
      traverse (decodeRecorded workflowJournalCodec) (Vector.toList journal)
        `shouldSatisfy` \case
          Right [StepRecorded key _ _] -> key == resultKey
          _ -> False

  describe "Keiro.Workflow.Child durable failed delivery" $ around (withFreshStore fixture) $ do
    it "delivers a persisted child failure after the parent rotates past the failure journal" $ \storeHandle -> do
      let childWid = requireWorkflowId "failed-before-rotation"
          parentName = requireWorkflowName "parent-failure-rotation"
          parentId = requireWorkflowId "p-failure-rotation"
          registry =
            Map.fromList
              [ (parentName, WorkflowDef (\_ -> failedChildBeforeRotation childWid)),
                (requireWorkflowName "ship", WorkflowDef (\_ -> liftIO (throwIO SimulatedCrash) *> pure ("" :: Text)))
              ]
          opts = defaultWorkflowResumeOptions & #maxAttempts .~ 1
      Right Suspended <-
        Store.runStoreIO storeHandle $
          runWorkflow parentName parentId (failedChildBeforeRotation childWid)
      Right summary <- Store.runStoreIO storeHandle $ resumeWorkflowsOnce opts registry
      failed summary `shouldBe` 1
      Right (Just childRow) <-
        Store.runStoreIO storeHandle $
          Child.lookupChild "failed-before-rotation" "ship"
      childRow ^. #status `shouldBe` Child.ChildFailed
      childRow ^. #failureReason
        `shouldSatisfy` maybe False ("SimulatedCrash" `Text.isInfixOf`)
      Right failedOnGenerationZero <-
        Store.runStoreIO storeHandle $
          stepExists
            parentName
            parentId
            0
            (childResultStepName childWid)
      failedOnGenerationZero `shouldBe` True

      Right ContinuedAsNew <-
        Store.runStoreIO storeHandle $
          runWorkflow parentName parentId (rotatePastFailedChild childWid)
      Right generation <- Store.runStoreIO storeHandle $ currentGeneration parentName parentId
      generation `shouldBe` 1
      Right failedOnGenerationOne <-
        Store.runStoreIO storeHandle $
          stepExists
            parentName
            parentId
            1
            (childResultStepName childWid)
      failedOnGenerationOne `shouldBe` False

      delivered <-
        Store.runStoreIO storeHandle $
          runWorkflow parentName parentId (catchFailedChildAfterRotation childWid)
      delivered `shouldSatisfy` \case
        Right (Completed reason) -> "SimulatedCrash" `Text.isInfixOf` reason
        _ -> False

  describe "Keiro.Workflow.Gc" $ around (withFreshStore fixture) $ do
    it "deletes terminal workflow data after retention" $ \storeHandle -> do
      let name = requireWorkflowName "gc-basic"
          wid = requireWorkflowId "gb-1"
          gcStreamName = workflowGenerationStreamName name wid 0
          aid = fromMaybe (error "invalid gc awakeable uuid") (fromString "00000000-0000-0000-0000-0000000000a1")
          timerId = fromMaybe (error "invalid gc timer uuid") (fromString "00000000-0000-0000-0000-0000000000a2")
      counter <- newIORef (0 :: Int)
      Right (Completed _) <-
        Store.runStoreIO storeHandle $
          runWorkflowWith
            (defaultWorkflowRunOptions & #snapshotPolicy .~ OnTerminal)
            name
            wid
            (demoWorkflow counter)
      now <- getCurrentTime
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $ do
            Awk.registerAwakeableTx aid "gc-basic" "gb-1"
            Tx.statement (timerId, "gc-basic", "gb-1", now, object ["kind" Aeson..= ("keiro.workflow.sleep" :: Text)], "fired") insertGcTimerStmt
      Right beforeCounts <- Store.runStoreIO storeHandle $ workflowOwnedRowCounts "gc-basic" "gb-1"
      beforeCounts `shouldBe` (1, 3, 1, 0, 1, 1)
      Right freshSummary <-
        Store.runStoreIO storeHandle $
          WorkflowGc.gcWorkflowsOnce
            now
            WorkflowGc.WorkflowGcPolicy {retention = 3600, batchSize = 10}
      freshSummary `shouldBe` WorkflowGc.WorkflowGcSummary {scanned = 0, deleted = 0}
      Right (Just _) <- Store.runStoreIO storeHandle $ Store.lookupStreamId gcStreamName
      Right deletedSummary <-
        Store.runStoreIO storeHandle $
          WorkflowGc.gcWorkflowsOnce
            (addUTCTime 1 now)
            WorkflowGc.WorkflowGcPolicy {retention = 0, batchSize = 10}
      deletedSummary `shouldBe` WorkflowGc.WorkflowGcSummary {scanned = 1, deleted = 1}
      Right Nothing <- Store.runStoreIO storeHandle $ Store.lookupStreamId gcStreamName
      Right afterCounts <- Store.runStoreIO storeHandle $ workflowOwnedRowCounts "gc-basic" "gb-1"
      afterCounts `shouldBe` (0, 0, 0, 0, 0, 0)

    it "deletes scheduled sleep timers so a collected workflow cannot resurrect" $ \storeHandle -> do
      counter <- newIORef (0 :: Int)
      let name = requireWorkflowName "gc-scheduled-sleep"
          wid = requireWorkflowId "gss-1"
          journalStream = workflowGenerationStreamName name wid 0
          TimerId timerUuid = sleepTimerId name wid 0 "sleep:wait"
          body = do
            _ <- step (StepName "before-sleep") (liftIO (incrementAndRead counter))
            sleepNamed (StepName "wait") 3600
      Right Suspended <-
        Store.runStoreIO storeHandle $
          runWorkflow name wid body
      Right timerBeforeGc <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $
            Tx.statement timerUuid sleepTimerStatusStmt
      fmap fst timerBeforeGc `shouldBe` Just "scheduled"

      cancelledAt <- getCurrentTime
      Right () <-
        Store.runStoreIO storeHandle $
          appendJournalEntry name wid (WorkflowCancelled cancelledAt)
      gcClock <- getCurrentTime
      Right collected <-
        Store.runStoreIO storeHandle $
          WorkflowGc.gcWorkflowsOnce
            (addUTCTime 1 gcClock)
            WorkflowGc.WorkflowGcPolicy {retention = 0, batchSize = 10}
      collected `shouldBe` WorkflowGc.WorkflowGcSummary {scanned = 1, deleted = 1}

      Right Nothing <- Store.runStoreIO storeHandle $ Instance.lookupInstance name wid
      Right Nothing <- Store.runStoreIO storeHandle $ Store.lookupStreamId journalStream
      Right timerAfterGc <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $
            Tx.statement timerUuid sleepTimerStatusStmt
      timerAfterGc `shouldBe` Nothing

      Right noClaim <-
        Store.runStoreIO storeHandle $
          runWorkflowTimerWorker Nothing (addUTCTime 7200 gcClock) (\_ -> pure Nothing)
      noClaim `shouldBe` Nothing
      Right Nothing <- Store.runStoreIO storeHandle $ Instance.lookupInstance name wid
      Right Nothing <- Store.runStoreIO storeHandle $ Store.lookupStreamId journalStream
      readIORef counter >>= (`shouldBe` 1)

    it "cancels a sleep fire when a terminal instance survives partial GC" $ \storeHandle -> do
      let name = requireWorkflowName "gc-terminal-fire"
          wid = requireWorkflowId "gtf-1"
          full = "sleep:wait"
          timerId@(TimerId timerUuid) = sleepTimerId name wid 0 full
          journalStream = workflowGenerationStreamName name wid 0
      now <- getCurrentTime
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $ do
            Instance.upsertInstanceTx "gtf-1" "gc-terminal-fire" 0 Instance.WfCancelled Nothing
            void $
              scheduleTimerOnceTx
                TimerRequest
                  { traceContext = Nothing,
                    timerId,
                    processManagerName = "gc-terminal-fire",
                    correlationId = "gtf-1",
                    fireAt = now,
                    payload = sleepTimerPayload 0 full
                  }
      Right (Just claimed) <-
        Store.runStoreIO storeHandle $
          runWorkflowTimerWorker Nothing now (\_ -> pure Nothing)
      claimed ^. #timerId `shouldBe` timerId
      Right terminalTimer <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $
            Tx.statement timerUuid sleepTimerStatusStmt
      fmap fst terminalTimer `shouldBe` Just "cancelled"
      Right Nothing <- Store.runStoreIO storeHandle $ Store.lookupStreamId journalStream
      Right resolved <-
        Store.runStoreIO storeHandle $
          stepExists name wid 0 full
      resolved `shouldBe` False

    it "keeps completed children while a parent is live and converges after partial cleanup" $ \storeHandle -> do
      let parentName = requireWorkflowName "gc-live-parent"
          parentId = requireWorkflowId "gp-1"
          childName = requireWorkflowName "gc-child"
          childId = requireWorkflowId "gc-1"
      now <- getCurrentTime
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $ do
            Instance.upsertInstanceTx "gp-1" "gc-live-parent" 0 Instance.WfRunning Nothing
            Child.registerChildTx "gc-1" "gc-child" "gp-1" "gc-live-parent" "child:gc-1:result"
            void (Child.markChildResultTx "gc-1" "gc-child" (toJSON ("ok" :: Text)) now)
      Right () <-
        Store.runStoreIO storeHandle $
          appendJournalEntry childName childId (WorkflowCompleted now)
      Right held <-
        Store.runStoreIO storeHandle $
          WorkflowGc.gcWorkflowsOnce
            (addUTCTime 1 now)
            WorkflowGc.WorkflowGcPolicy {retention = 0, batchSize = 10}
      held `shouldBe` WorkflowGc.WorkflowGcSummary {scanned = 0, deleted = 0}
      Right childStillThere <- Store.runStoreIO storeHandle $ Store.lookupStreamId (workflowGenerationStreamName childName childId 0)
      childStillThere `shouldSatisfy` isJust
      Right () <-
        Store.runStoreIO storeHandle $
          appendJournalEntry parentName parentId (WorkflowCompleted now)
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $
            Tx.statement ("gc-1", "gc-child") deleteGcStepsStmt
      Right collected <-
        Store.runStoreIO storeHandle $
          WorkflowGc.gcWorkflowsOnce
            (addUTCTime 1 now)
            WorkflowGc.WorkflowGcPolicy {retention = 0, batchSize = 10}
      collected `shouldBe` WorkflowGc.WorkflowGcSummary {scanned = 2, deleted = 2}
      Right parentGone <- Store.runStoreIO storeHandle $ Instance.lookupInstance parentName parentId
      parentGone `shouldBe` Nothing
      Right childGone <- Store.runStoreIO storeHandle $ Instance.lookupInstance childName childId
      childGone `shouldBe` Nothing
      Right childRows <- Store.runStoreIO storeHandle $ workflowOwnedChildCount "gc-child" "gc-1"
      childRows `shouldBe` 0

    -- One failing deletion used to take the whole batch with it, and the
    -- summary claimed everything eligible had been deleted regardless. The
    -- sabotage is a workflow id long enough that its derived journal stream
    -- name exceeds kiroku's 512-byte limit, so `hardDeleteStream` throws
    -- `StreamNameTooLong` every time — no timing, no concurrency.
    it "isolates a failing deletion, reports it honestly, and re-scans it" $ \storeHandle -> do
      counter <- newIORef (0 :: Int)
      let healthyName = requireWorkflowName "gc-isolated"
          healthyId = requireWorkflowId "gi-1"
          sabotagedId = Text.replicate 600 "x"
          policy = WorkflowGc.WorkflowGcPolicy {retention = 0, batchSize = 10}
      Right (Completed _) <-
        Store.runStoreIO storeHandle $
          runWorkflow healthyName healthyId (demoWorkflow counter)
      -- Written directly: a workflow with this id could never journal anything,
      -- because the same limit rejects its appends. GC eligibility reads only
      -- the instance row, which is exactly the surface under test.
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $
            Tx.statement (sabotagedId, "gc-sabotaged") insertTerminalGcInstanceStmt
      now <- getCurrentTime
      Right summary <-
        Store.runStoreIO storeHandle $
          WorkflowGc.gcWorkflowsOnce (addUTCTime 1 now) policy
      summary `shouldBe` WorkflowGc.WorkflowGcSummary {scanned = 2, deleted = 1}
      -- The healthy workflow was collected despite the other one failing.
      Right healthyGone <- Store.runStoreIO storeHandle $ Instance.lookupInstance healthyName healthyId
      healthyGone `shouldBe` Nothing
      -- The sabotaged one kept its instance row, so it stays eligible: a
      -- partially collected workflow converges instead of leaking.
      Right nextSummary <-
        Store.runStoreIO storeHandle $
          WorkflowGc.gcWorkflowsOnce (addUTCTime 2 now) policy
      nextSummary `shouldBe` WorkflowGc.WorkflowGcSummary {scanned = 1, deleted = 0}

    it "keeps the gc loop alive across a pass it cannot finish" $ \storeHandle -> do
      logged <- newIORef ([] :: [Text])
      let sabotagedId = Text.replicate 600 "x"
          policy = WorkflowGc.WorkflowGcPolicy {retention = 0, batchSize = 10}
          -- A bare `forever` loop would report at most once and then die on the
          -- error; per-pass isolation keeps it reporting every tick.
          waitForTwoPasses = timeout 5_000_000 $ do
            let go = do
                  seen <- readIORef logged
                  if length seen >= 2
                    then pure ()
                    else threadDelay 20_000 >> go
            go
      Right () <-
        Store.runStoreIO storeHandle $
          Store.runTransaction $
            Tx.statement (sabotagedId, "gc-loop-sabotaged") insertTerminalGcInstanceStmt
      worker <-
        forkIO . void . Store.runStoreIO storeHandle $
          WorkflowGc.runWorkflowGcWorkerWith policy 20_000 (\msg -> modifyIORef' logged (msg :))
      reported <- waitForTwoPasses `finally` killThread worker
      reported `shouldBe` Just ()
      messages <- readIORef logged
      messages `shouldSatisfy` all ("check outstanding GC claims" `Text.isInfixOf`)

-- | One resume pass over four candidates that exercise every outcome a pass
-- can report: one that completes, one that suspends, one whose name is absent
-- from the registry, and one that crashes into terminal failure at a ceiling of
-- one attempt. Parameterised by @maxConcurrentAdvances@ so the sequential and
-- concurrent runs are literally the same scenario.
runMixedResumePass :: Store.KirokuStore -> Int -> IO ResumeSummary
runMixedResumePass storeHandle concurrency = do
  healthyCounter <- newIORef (0 :: Int)
  let healthyName = requireWorkflowName "mixed-healthy"
      suspendedName = requireWorkflowName "mixed-suspended"
      poisonName = requireWorkflowName "mixed-poison"
      orphanName = requireWorkflowName "mixed-orphan"
      opts =
        defaultWorkflowResumeOptions
          & #maxAttempts
          .~ 1
          & #maxConcurrentAdvances
          .~ concurrency
          & #logEvent
          .~ const (pure ())
      registry =
        Map.fromList
          [ (healthyName, WorkflowDef (\_ -> threeStep healthyCounter)),
            (suspendedName, WorkflowDef (\_ -> neverArmingWorkflow)),
            (poisonName, WorkflowDef (\_ -> liftIO (throwIO SimulatedCrash) *> pure (0 :: Int)))
          ]
  now <- getCurrentTime
  for_ [healthyName, suspendedName, poisonName, orphanName] $ \name ->
    Store.runStoreIO
      storeHandle
      (appendJournalEntry name (requireWorkflowId "mixed-1") (StepRecorded "seed" (toJSON True) now))
      `shouldReturn` Right ()
  Right summary <- Store.runStoreIO storeHandle $ resumeWorkflowsOnce opts registry
  readIORef healthyCounter `shouldReturn` 3
  pure summary

expectedMixedResumeSummary :: ResumeSummary
expectedMixedResumeSummary =
  emptyResumeSummary
    { discovered = 4,
      advanced = 2,
      resumed = 3,
      completed = 1,
      stillSuspended = 1,
      unknownName = 1,
      failed = 1,
      unregisteredNames = Set.singleton "mixed-orphan"
    }

-- | Do two recorded execution windows intersect? Used to tell a concurrent
-- resume pass from a sequential one without measuring throughput.
windowsOverlap :: [(Text, UTCTime, UTCTime)] -> Bool
windowsOverlap = \case
  [(_, startA, endA), (_, startB, endB)] -> startA < endB && startB < endA
  _ -> False

-- | Increment a shared counter and return its new value (the step's side
-- effect, so replay can be proven by watching the counter).
incrementAndRead :: IORef Int -> IO Int
incrementAndRead ref = atomicModifyIORef' ref (\n -> (n + 1, n + 1))

forceWorkflowLeaseStmt :: Statement (Text, Text, Text, UTCTime) ()
forceWorkflowLeaseStmt =
  preparable
    """
    UPDATE keiro.keiro_workflows
    SET leased_by = $3,
        lease_expires_at = $4,
        updated_at = now()
    WHERE workflow_id = $1
      AND workflow_name = $2
    """
    ( contrazip4
        (E.param (E.nonNullable E.text))
        (E.param (E.nonNullable E.text))
        (E.param (E.nonNullable E.text))
        (E.param (E.nonNullable E.timestamptz))
    )
    D.noResult

-- | Six numbered steps, each returning its index after bumping a shared
-- counter. The counter lets a re-hydration prove the steps short-circuit
-- (it stays at 6 when every step is replayed from the journal/snapshot).
countingSixSteps :: (Workflow :> es, IOE :> es) => IORef Int -> Eff es [Int]
countingSixSteps counter =
  mapM
    (\i -> step (StepName ("s" <> Text.pack (show i))) (liftIO (incrementAndRead counter) >> pure i))
    [1 .. 6]

newtype Approx = Approx Double
  deriving stock (Eq, Show)

instance ToJSON Approx where
  toJSON (Approx d) = toJSON (round d :: Int)

instance FromJSON Approx where
  parseJSON value = do
    n <- Aeson.parseJSON value
    pure (Approx (fromIntegral (n :: Int)))

data RejectingRoundTrip = RejectingRoundTrip
  deriving stock (Eq, Show)

instance ToJSON RejectingRoundTrip where
  toJSON RejectingRoundTrip = Aeson.String "not-an-object"

instance FromJSON RejectingRoundTrip where
  parseJSON = Aeson.withObject "RejectingRoundTrip" $ \_ -> pure RejectingRoundTrip

-- | A distinguished exception used to simulate a process crash mid-workflow
-- (after a step has committed its journal append but before completion).
data SimulatedCrash = SimulatedCrash
  deriving stock (Show)

instance Exception SimulatedCrash

-- | A three-step workflow; each step bumps a shared counter so a resume can
-- prove steps short-circuit (the counter only advances for steps that run).
threeStep :: (Workflow :> es, IOE :> es) => IORef Int -> Eff es (Int, Int, Int)
threeStep counter = do
  a <- step (StepName "s1") (liftIO (incrementAndRead counter))
  b <- step (StepName "s2") (liftIO (incrementAndRead counter))
  c <- step (StepName "s3") (liftIO (incrementAndRead counter))
  pure (a, b, c)

threeStepThenSignal :: (Workflow :> es, IOE :> es) => IORef Int -> MVar () -> Eff es (Int, Int, Int)
threeStepThenSignal counter done = do
  result <- threeStep counter
  liftIO (putMVar done ())
  pure result

-- | Runs step @"s1"@ (which commits its own journal append) then crashes, so
-- the journal is left with one StepRecorded and no WorkflowCompleted.
crashAfterStep1 :: (Workflow :> es, IOE :> es) => IORef Int -> Eff es (Int, Int, Int)
crashAfterStep1 counter = do
  _ <- step (StepName "s1") (liftIO (incrementAndRead counter))
  _ <- liftIO (throwIO SimulatedCrash)
  pure (0, 0, 0)

-- | A workflow with one durable side effect before a switchable failure and
-- one durable side effect after it. Resurrection tests use the counter to prove
-- the recorded prefix never executes again.
recoverableWorkflow ::
  (Workflow :> es, IOE :> es) =>
  IORef Bool ->
  IORef Int ->
  Eff es Int
recoverableWorkflow shouldCrash counter = do
  _ <- step (StepName "durable-prefix") (liftIO (incrementAndRead counter))
  crashing <- liftIO (readIORef shouldCrash)
  when crashing (liftIO (throwIO SimulatedCrash))
  step (StepName "durable-tail") (liftIO (incrementAndRead counter))

-- | Awaits an external step, then runs a step that bumps the counter. Used to
-- prove the resume worker drives a suspended workflow to completion once its
-- awaited step is journaled.
awaitingThenStep :: (Workflow :> es, IOE :> es) => IORef Int -> Eff es Text
awaitingThenStep counter = do
  decision <- awaitStep (StepName "awk:approval") (pure ())
  _ <- step (StepName "use") (liftIO (incrementAndRead counter) >> pure (decision <> "!"))
  pure (decision <> "-done")

-- | A rolling-total workflow (EP-48 continue-as-new acceptance). It adds @total@
-- unit-valued work steps to a running total, rotating its journal every
-- @rotateEvery@ steps via 'continueAsNew'. The carried seed is the pair
-- @(runningTotal, stepsDoneGlobally)@ so each generation knows the global
-- progress; @genDone@ counts steps within the /current/ generation to bound it.
-- Each work step bumps @counter@ exactly once (proving rotation neither drops
-- nor double-counts) and returns 1, so the final total equals @total@.
--
-- Step names are the global step index (@w0@, @w1@, …), so they are unique
-- within each generation's journal and replay-stable. Note the regression
-- direction: on a tree where 'continueAsNew' did not rotate, this body would put
-- all @total@ steps on generation 0's single journal and the per-generation
-- @<= K@ bound below would fail for @total > K@.
rollingTotal :: (Workflow :> es, IOE :> es) => IORef Int -> Int -> Int -> Eff es Int
rollingTotal counter rotateEvery total = do
  (acc0, done0) <- restoreSeed (0 :: Int, 0 :: Int)
  go acc0 done0 0
  where
    go acc done genDone
      | done >= total = pure acc -- all global work done: this generation completes
      | genDone >= rotateEvery = continueAsNew (acc, done) -- bound this generation; carry onward
      | otherwise = do
          n <-
            step
              (StepName ("w" <> Text.pack (show done)))
              (liftIO (modifyIORef' counter (+ 1) >> pure (1 :: Int)))
          go (acc + n) (done + 1) (genDone + 1)

-- The patch id under test (EP-49).
fraudPatchId :: PatchId
fraudPatchId = PatchId "fraud-check-v2"

-- | The workflow BEFORE the patch shipped: reserve, then await an external step
-- (so an instance can be left in flight, mid-journal, with one ordinary step
-- recorded and no completion). Used to create the in-flight instance.
prePatchWorkflow :: (Workflow :> es, IOE :> es) => IORef Int -> Eff es Text
prePatchWorkflow counter = do
  _ <- step (StepName "reserve-inventory") (liftIO (incrementAndRead counter) >> pure ())
  (_ :: ()) <- awaitStep (StepName "awk:gate") (pure ()) -- park here, in flight
  pure "old-done"

-- | The workflow AFTER the patch shipped: the same first step, then a
-- patch-gated cross-cutting branch. The in-flight instance (which already
-- journaled reserve-inventory under the pre-patch code) must observe False and
-- take the OLD branch; a fresh instance must observe True and take the NEW branch.
postPatchWorkflow :: (Workflow :> es, IOE :> es) => IORef Int -> Eff es Text
postPatchWorkflow counter = do
  _ <- step (StepName "reserve-inventory") (liftIO (incrementAndRead counter) >> pure ())
  useNew <- patch fraudPatchId
  if useNew
    then step (StepName "new-charge") (pure "new-branch")
    else step (StepName "old-charge") (pure "old-branch")

postPatchAfterSuspendWorkflow :: (Workflow :> es, IOE :> es) => IORef Int -> Eff es Text
postPatchAfterSuspendWorkflow counter = do
  _ <- step (StepName "reserve-inventory") (liftIO (incrementAndRead counter) >> pure ())
  (_ :: ()) <- awaitStep (StepName "awk:gate") (pure ())
  useNew <- patch fraudPatchId
  if useNew
    then step (StepName "new-charge") (pure "new-branch")
    else step (StepName "old-charge") (pure "old-branch")

prePatchWakeOnlyWorkflow :: (Workflow :> es) => Eff es Text
prePatchWakeOnlyWorkflow = do
  (_ :: ()) <- awaitStep (StepName "awk:gate") (pure ())
  pure "old-done"

postPatchWakeOnlyWorkflow :: (Workflow :> es) => Eff es Text
postPatchWakeOnlyWorkflow = do
  (_ :: ()) <- awaitStep (StepName "awk:gate") (pure ())
  useNew <- patch fraudPatchId
  if useNew
    then step (StepName "new-charge") (pure "new-branch")
    else step (StepName "old-charge") (pure "old-branch")

rotatingPatchWorkflow :: (Workflow :> es) => Eff es Text
rotatingPatchWorkflow = do
  seed <- restoreSeed (0 :: Int)
  if seed < 1
    then continueAsNew (seed + 1)
    else do
      useNew <- patch fraudPatchId
      if useNew
        then step (StepName "new-charge") (pure "new-branch")
        else step (StepName "old-charge") (pure "old-branch")

-- | A workflow (EP-50 push tests) that awaits an external "awk:gate" step, then
-- runs a step that fills @done@ — so a test can observe the exact moment the
-- workflow resumes to completion. Awaiting first means the journal is empty until
-- the external gate append, which is what makes the instance discoverable by the
-- resume worker (the gate's StepRecorded is the first index row).
gateThenSignal :: (Workflow :> es, IOE :> es) => MVar () -> Eff es Text
gateThenSignal done = do
  (_ :: ()) <- awaitStep (StepName "awk:gate") (pure ())
  _ <- step (StepName "after-gate") (liftIO (putMVar done ()) >> pure ())
  pure "resumed"

-- | A two-step workflow whose steps each bump a shared counter.
-- | Two steps whose names collided under the codepoint-truncating id
-- derivation: U+0101 and U+0001 both hashed as the single byte @0x01@, so the
-- second step's journal append was rejected as a duplicate event id.
collidingStepWorkflow :: (Workflow :> es, IOE :> es) => IORef Int -> Eff es (Int, Int)
collidingStepWorkflow counter = do
  a <- step (StepName "\x0101") (liftIO (incrementAndRead counter))
  b <- step (StepName "\SOH") (liftIO (incrementAndRead counter))
  pure (a, b)

demoWorkflow :: (Workflow :> es, IOE :> es) => IORef Int -> Eff es (Int, Int)
demoWorkflow counter = do
  a <- step (StepName "first") (liftIO (incrementAndRead counter))
  b <- step (StepName "second") (liftIO (incrementAndRead counter))
  pure (a, b)

-- | A workflow that immediately awaits a step nothing ever arms — used to
-- exercise the suspend path and external completion.
neverArmingWorkflow :: (Workflow :> es) => Eff es Int
neverArmingWorkflow = awaitStep (StepName "awk:test") (pure ())

-- | The awakeable validation workflow: allocate a durable promise, suspend on
-- it, and (once signalled) append "!" to the payload through a recorded step.
approvalFlowWithId :: (Workflow :> es, Store :> es, IOE :> es) => IORef (Maybe AwakeableId) -> Eff es Text
approvalFlowWithId ref = do
  (aid, await) <- awakeableNamed (StepName "approval")
  liftIO (writeIORef ref (Just aid))
  v <- await
  step (StepName "use") (pure (v <> "!"))

unicodeApprovalFlowWithId :: (Workflow :> es, Store :> es, IOE :> es) => IORef (Maybe AwakeableId) -> Eff es Text
unicodeApprovalFlowWithId ref = do
  (aid, await) <- awakeableNamed (StepName "\x627F\x8A8D")
  liftIO (writeIORef ref (Just aid))
  v <- await
  step (StepName "use") (pure (v <> "!"))

publishAwakeableBeforeAwait ::
  forall es.
  (Workflow :> es, Store :> es, IOE :> es) =>
  IORef (Maybe AwakeableId) ->
  Eff es ()
publishAwakeableBeforeAwait ref = do
  (aid, _await :: Eff es Text) <- awakeableNamed (StepName "gate")
  _ <-
    step (StepName "publish") $ do
      liftIO (writeIORef ref (Just aid))
  (_ :: ()) <- awaitStep (StepName "hold") (pure ())
  pure ()

awaitPublishedAwakeable ::
  (Workflow :> es, Store :> es, IOE :> es) =>
  IORef (Maybe AwakeableId) ->
  Eff es Text
awaitPublishedAwakeable ref = do
  (aid, await) <- awakeableNamed (StepName "gate")
  _ <-
    step (StepName "publish") $ do
      liftIO (writeIORef ref (Just aid))
  await

snapshotUnsignalledAwakeable ::
  (Workflow :> es, Store :> es, IOE :> es) =>
  IORef (Maybe AwakeableId) ->
  Eff es Text
snapshotUnsignalledAwakeable ref = do
  (aid, await) <- awakeableNamed (StepName "gate")
  liftIO (writeIORef ref (Just aid))
  await

snapshotShadowedAwakeable :: (Workflow :> es, Store :> es, IOE :> es) => Eff es Text
snapshotShadowedAwakeable = do
  (aid, await) <- awakeableNamed (StepName "gate")
  _ <- step (StepName "mid") (void (signalAwakeable aid ("payload" :: Text)))
  await

snapshotStaleAwakeablePhaseOne ::
  forall es.
  (Workflow :> es, Store :> es, IOE :> es) =>
  IORef (Maybe AwakeableId) ->
  Eff es ()
snapshotStaleAwakeablePhaseOne ref = do
  (aid, _await :: Eff es Text) <- awakeableNamed (StepName "gate")
  liftIO (writeIORef ref (Just aid))
  _ <- step (StepName "mid") (void (signalAwakeable aid ("payload" :: Text)))
  (_ :: ()) <- awaitStep (StepName "hold") (pure ())
  pure ()

snapshotStaleAwakeablePhaseTwo :: (Workflow :> es, Store :> es, IOE :> es) => Eff es Text
snapshotStaleAwakeablePhaseTwo = do
  (_aid, await) <- awakeableNamed (StepName "gate")
  _ <- step (StepName "mid") (pure ())
  await

snapshotStaleChildPhaseOne ::
  (Workflow :> es, Store :> es, IOE :> es, Error Store.StoreError :> es) =>
  WorkflowId ->
  Eff es ()
snapshotStaleChildPhaseOne childWid = do
  _h <- spawnChild (requireWorkflowName "snapshot-child") childWid shipWorkflow
  _ <-
    step (StepName "drive") $
      void (runChildWorkflow defaultWorkflowRunOptions (requireWorkflowName "snapshot-child") childWid shipWorkflow)
  (_ :: ()) <- awaitStep (StepName "hold") (pure ())
  pure ()

snapshotStaleChildPhaseTwo ::
  (Workflow :> es, Store :> es, IOE :> es) =>
  WorkflowId ->
  Eff es Text
snapshotStaleChildPhaseTwo childWid = do
  h <- spawnChild (requireWorkflowName "snapshot-child") childWid shipWorkflow
  _ <- step (StepName "drive") (pure ())
  awaitChild h

readRequiredAwakeableId :: IORef (Maybe AwakeableId) -> IO AwakeableId
readRequiredAwakeableId ref =
  readIORef ref >>= \case
    Just aid -> pure aid
    Nothing -> fail "workflow did not allocate an awakeable id"

uuidLiteral :: String -> UUID
uuidLiteral raw =
  case fromString raw of
    Just uuid -> uuid
    Nothing -> error ("invalid UUID literal in test: " <> raw)

-- | A two-step workflow with a durable sleep between the steps. The sleep's
-- name and delay are parameters so one helper drives both the zero-delta and
-- the real-time tests.
sleepDemoNamed ::
  (Workflow :> es, Store :> es, IOE :> es) =>
  IORef Int -> StepName -> NominalDiffTime -> Eff es (Int, Int)
sleepDemoNamed counter sName delta = do
  a <- step (StepName "a") (liftIO (incrementAndRead counter))
  sleepNamed sName delta
  b <- step (StepName "b") (liftIO (incrementAndRead counter))
  pure (a, b)

-- | Two sleeps on one generation with a step between them: the first is due
-- immediately, the second far in the future. Firing the first and resuming
-- moves the live wake hint onto the second sleep, which is the state a stale
-- re-fire of the first timer must not disturb.
twoSleepWorkflow ::
  (Workflow :> es, Store :> es, IOE :> es) =>
  IORef Int -> Eff es Int
twoSleepWorkflow counter = do
  sleepNamed (StepName "first") 0
  n <- step (StepName "mid") (liftIO (incrementAndRead counter))
  sleepNamed (StepName "second") 3600
  pure n

rollingSleepWorkflow ::
  (Workflow :> es, Store :> es, IOE :> es) =>
  IORef Int -> Eff es Int
rollingSleepWorkflow counter = do
  seed <- restoreSeed (0 :: Int)
  _ <- step (StepName "work") (liftIO (incrementAndRead counter))
  if seed < 2
    then sleepNamed (StepName "cool") 0 >> continueAsNew (seed + 1)
    else pure seed

rollingAwakeableWorkflow ::
  (Workflow :> es, Store :> es, IOE :> es) =>
  IORef [AwakeableId] -> Eff es Text
rollingAwakeableWorkflow idsRef = do
  seed <- restoreSeed (0 :: Int)
  (aid, await) <- awakeableNamed (StepName "gate")
  liftIO (modifyIORef' idsRef (\ids -> if aid `elem` ids then ids else ids <> [aid]))
  value <- await
  if seed < 1
    then continueAsNew (seed + 1)
    else step (StepName "use") (pure value)

rotatingParentWorkflow ::
  (Workflow :> es, Store :> es, IOE :> es) =>
  WorkflowId -> Eff es Text
rotatingParentWorkflow childWid = do
  seed <- restoreSeed (0 :: Int)
  h <- spawnChild (requireWorkflowName "ship") childWid shipWorkflow
  result <- awaitChild h
  if seed < 1
    then continueAsNew (seed + 1)
    else pure result

failedChildBeforeRotation ::
  (Workflow :> es, Store :> es) =>
  WorkflowId ->
  Eff es Text
failedChildBeforeRotation childWid = do
  _ <- spawnChild (requireWorkflowName "ship") childWid shipWorkflow
  awaitStep (StepName "rotation-gate") (pure ())

rotatePastFailedChild ::
  (Workflow :> es, Store :> es) =>
  WorkflowId ->
  Eff es Text
rotatePastFailedChild childWid = do
  _ <- spawnChild (requireWorkflowName "ship") childWid shipWorkflow
  continueAsNew ()

catchFailedChildAfterRotation ::
  (Workflow :> es, Store :> es, IOE :> es) =>
  WorkflowId ->
  Eff es Text
catchFailedChildAfterRotation childWid = do
  child <- spawnChild (requireWorkflowName "ship") childWid shipWorkflow
  EffException.catch
    (awaitChild child)
    (\(WorkflowChildFailed _ _ reason) -> pure reason)

-- | A workflow that records one step, then suspends on an await — so it has a
-- step row but no completion marker (the unfinished-discovery case).
stepThenAwaitWorkflow :: (Workflow :> es, IOE :> es) => IORef Int -> Eff es Int
stepThenAwaitWorkflow counter = do
  _ <- step (StepName "s1") (liftIO (incrementAndRead counter))
  awaitStep (StepName "awk:wait") (pure ())

-- | Two sequential gates. Journaling the first makes the workflow discoverable
-- again; the resulting re-invocation replays past it and parks on the second,
-- so the run is re-invoked and still suspends.
twoGateWorkflow :: (Workflow :> es, IOE :> es) => IORef Int -> Eff es Int
twoGateWorkflow counter = do
  _ <- step (StepName "s1") (liftIO (incrementAndRead counter))
  (_ :: ()) <- awaitStep (StepName "awk:first") (pure ())
  awaitStep (StepName "awk:second") (pure ())

-- | A two-step child workflow used in the child-workflow tests.
shipWorkflow :: (Workflow :> es) => Eff es Text
shipWorkflow = do
  a <- step (StepName "pack") (pure ("packed" :: Text))
  b <- step (StepName "label") (pure (a <> "+labelled"))
  pure b

-- | A parent that spawns a @"ship"@ child (id supplied), awaits its result, and
-- then records a @notify@ step. Parametrised by child id so each test isolates
-- its own child journal.
parentWorkflow :: (Workflow :> es, Store :> es, IOE :> es) => WorkflowId -> Eff es Text
parentWorkflow childWid = do
  h <- spawnChild (requireWorkflowName "ship") childWid shipWorkflow
  result <- awaitChild h
  _ <- step (StepName "notify") (pure ("done:" <> result))
  pure ("done:" <> result)

jsonObjectChildWorkflow :: Eff es Aeson.Value
jsonObjectChildWorkflow =
  pure (object ["cancelled" Aeson..= True])

jsonObjectParentWorkflow :: (Workflow :> es, Store :> es, IOE :> es) => WorkflowId -> Eff es Aeson.Value
jsonObjectParentWorkflow childWid = do
  h <- spawnChild (requireWorkflowName "json-child") childWid jsonObjectChildWorkflow
  result <- awaitChild h
  _ <- step (StepName "json-notify") (pure ())
  pure result

-- | The failure counterpart of 'selfCancellingWorkflow': step one's action
-- writes this workflow's own terminal failure marker, standing in for the
-- resume worker marking it failed while another runner is mid-run.
selfFailingWorkflow :: (Workflow :> es, Store :> es, IOE :> es) => WorkflowName -> WorkflowId -> IORef Int -> Eff es Int
selfFailingWorkflow name wid counter = do
  _ <-
    step (StepName "one") $ do
      now <- liftIO getCurrentTime
      appendJournalEntry name wid (WorkflowFailed "ceiling reached" now)
      liftIO (incrementAndRead counter)
  step (StepName "two") (liftIO (incrementAndRead counter))

selfCancellingWorkflow :: (Workflow :> es, Store :> es, IOE :> es) => WorkflowName -> WorkflowId -> IORef Int -> Eff es Int
selfCancellingWorkflow name wid counter = do
  _ <- step (StepName "one") (liftIO (incrementAndRead counter))
  _ <-
    step (StepName "two") $ do
      now <- liftIO getCurrentTime
      appendJournalEntry name wid (WorkflowCancelled now)
      liftIO (incrementAndRead counter)
  step (StepName "three") (liftIO (incrementAndRead counter))

nominalDays :: Int -> NominalDiffTime
nominalDays n = fromIntegral n * 86400

attrKeyText :: AttributeKey Text -> Text
attrKeyText = unkey

attrKeyTextInt64 :: AttributeKey Int64 -> Text
attrKeyTextInt64 = unkey

textAttr :: Attributes -> Text -> Maybe Text
textAttr attrs name = case lookupAttribute attrs name of
  Just (AttributeValue (TextAttribute t)) -> Just t
  _ -> Nothing

intAttr :: Attributes -> Text -> Maybe Int64
intAttr attrs name = case lookupAttribute attrs name of
  Just (AttributeValue (IntAttribute n)) -> Just n
  _ -> Nothing

-- | A frozen snapshot of an 'ImmutableSpan'. In hs-opentelemetry 1.0 the
-- mutable span fields (name, attributes, status) live behind the
-- @spanHot :: IORef SpanHot@ field rather than directly on 'ImmutableSpan',
-- so the tests read that reference once after the span ends and assert on
-- this flat record.
assertCreationContext :: SpanContext -> Maybe Aeson.Value -> Expectation
assertCreationContext expected metadata =
  case Telemetry.traceContextFromMetadata metadata >>= Telemetry.creationLinkFromTraceContext of
    Nothing -> expectationFailure "expected a valid creation context"
    Just link -> do
      traceId (linkContext link) `shouldBe` traceId expected
      spanId (linkContext link) `shouldBe` spanId expected

data CapturedSpan = CapturedSpan
  { csName :: Text,
    csKind :: SpanKind,
    csAttributes :: Attributes,
    csStatus :: SpanStatus,
    csContext :: SpanContext,
    csLinks :: [Link],
    csParent :: Maybe Span
  }

captureSpan :: ImmutableSpan -> IO CapturedSpan
captureSpan sp = do
  hot <- readIORef (spanHot sp)
  pure
    CapturedSpan
      { csName = hotName hot,
        csKind = spanKind sp,
        csAttributes = hotAttributes hot,
        csStatus = hotStatus hot,
        csContext = spanContext sp,
        csLinks = Vector.toList (appendOnlyBoundedCollectionValues (hotLinks hot)),
        csParent = spanParent sp
      }

-- | Tiny in-process \"Kafka topic\": an MVar of consumed records plus an
-- incrementing offset. The publisher pushes records here; the consumer
-- drains the MVar. There is no real broker — the goal of the fixture is
-- to validate that the keiro envelope and outbox/inbox semantics
-- compose correctly across two isolated PostgreSQL contexts.
newtype KafkaTopic = KafkaTopic (MVar (Int64, [InboxKafka.KafkaInboundRecord]))

newKafkaTopic :: IO KafkaTopic
newKafkaTopic = KafkaTopic <$> newMVar (0, [])

kafkaTopicAccept :: (MonadIO m) => KafkaTopic -> OutboxRow -> m ()
kafkaTopicAccept (KafkaTopic ref) row = liftIO $ do
  let record = OutboxKafka.outboxRowToKafkaRecord row
      headersText =
        [ (TE.decodeUtf8 name, TE.decodeUtf8 value)
        | (name, value) <- record ^. #headers
        ]
  now <- getCurrentTime
  modifyMVar ref $ \(nextOffset, acc) ->
    let inbound =
          InboxKafka.KafkaInboundRecord
            { topic = record ^. #topic,
              partition = 0,
              offset = nextOffset,
              key = fmap TE.decodeUtf8 (record ^. #key),
              payload = record ^. #payload,
              headers = headersText,
              receivedAt = now
            }
     in pure ((nextOffset + 1, inbound : acc), ())

kafkaTopicPublish ::
  forall es.
  (IOE :> es) =>
  KafkaTopic ->
  OutboxRow ->
  Eff es PublishOutcome
kafkaTopicPublish topic row = do
  kafkaTopicAccept topic row
  pure PublishSucceeded

perRow ::
  (OutboxRow -> Eff es PublishOutcome) ->
  [OutboxRow] ->
  Eff es [(OutboxId, PublishOutcome)]
perRow publish rows =
  traverse publishOne rows
  where
    publishOne row = do
      outcome <- publish row
      pure (row ^. #outboxId, outcome)

drainKafkaTopic :: KafkaTopic -> IO [InboxKafka.KafkaInboundRecord]
drainKafkaTopic (KafkaTopic ref) = do
  (_, acc) <- readMVar ref
  pure (reverse acc)

redeliverWithDifferentOffset ::
  InboxKafka.KafkaInboundRecord ->
  InboxKafka.KafkaInboundRecord
redeliverWithDifferentOffset record = record & #offset .~ (record ^. #offset) + 1000

data ConsumeResult a
  = ConsumeDecodeFailed !InboxKafka.KafkaDecodeError
  | ConsumePolicyUnsatisfied !InboxError
  | ConsumeApplied !(InboxResult a)
  deriving stock (Eq, Show)

-- | A worker-shaped consumer: decode the Kafka record into an
-- IntegrationEvent and run it through the inbox.
consumeAndApply ::
  forall es.
  (IOE :> es, Store :> es) =>
  InboxKafka.KafkaInboundRecord ->
  (IntegrationEvent -> Tx.Transaction ()) ->
  Eff es (ConsumeResult ())
consumeAndApply record handler =
  case InboxKafka.integrationEventFromKafka record of
    Left err -> pure (ConsumeDecodeFailed err)
    Right (event, kafkaRef) -> do
      result <-
        runInboxTransaction Nothing PreferIntegrationMessageId event (Just kafkaRef) handler
      case result of
        Left err -> pure (ConsumePolicyUnsatisfied err)
        Right applied -> pure (ConsumeApplied applied)

billingReactionHandler :: IntegrationEvent -> Tx.Transaction ()
billingReactionHandler event = case decodeJsonIntegrationEvent event of
  Left _ -> Tx.condemn
  Right (OrderSubmittedPayload orderId quantity) ->
    Tx.statement (orderId, fromIntegral quantity :: Int64) insertReceivedOrderStmt

loggingReactionHandler :: Text -> IntegrationEvent -> Tx.Transaction ()
loggingReactionHandler _ event = do
  -- The cross-context test only needs the (eventType, key) pair, not
  -- the decoded payload.
  let key = fromMaybe "" (event ^. #key)
  Tx.statement (event ^. #source, event ^. #eventType, key) appendBillingEventLogStmt

insertReceivedOrderStmt :: Statement (Text, Int64) ()
insertReceivedOrderStmt =
  preparable
    """
    INSERT INTO billing_received_orders (order_id, quantity) VALUES ($1, $2)
    ON CONFLICT (order_id) DO NOTHING
    """
    ( contrazip2
        (E.param (E.nonNullable E.text))
        (E.param (E.nonNullable E.int8))
    )
    D.noResult

billingReceivedOrdersCountStmt :: Statement () Int
billingReceivedOrdersCountStmt =
  preparable
    "SELECT COUNT(*)::bigint FROM billing_received_orders"
    E.noParams
    (D.singleRow (fromIntegral <$> D.column (D.nonNullable D.int8)))

appendBillingEventLogStmt :: Statement (Text, Text, Text) ()
appendBillingEventLogStmt =
  preparable
    "INSERT INTO billing_event_log (source, event_type, order_id) VALUES ($1, $2, $3)"
    ( contrazip3
        (E.param (E.nonNullable E.text))
        (E.param (E.nonNullable E.text))
        (E.param (E.nonNullable E.text))
    )
    D.noResult

billingEventLogStmt :: Statement () [(Text, Text)]
billingEventLogStmt =
  preparable
    "SELECT event_type, order_id FROM billing_event_log ORDER BY seq"
    E.noParams
    ( D.rowList
        ( (,)
            <$> D.column (D.nonNullable D.text)
            <*> D.column (D.nonNullable D.text)
        )
    )

orderSubmittedEnvelope :: Text -> Int -> Text -> IntegrationEvent
orderSubmittedEnvelope orderId quantity messageId =
  encodeJsonIntegrationEvent
    ( sampleIntegrationEnvelope
        & #messageId
        .~ messageId
        & #eventType
        .~ "OrderSubmitted"
        & #key
        .~ Just orderId
    )
    (OrderSubmittedPayload orderId quantity)

orderCancelledEnvelope :: Text -> Text -> IntegrationEvent
orderCancelledEnvelope orderId messageId =
  sampleIntegrationEnvelope
    & #messageId
    .~ messageId
    & #eventType
    .~ "OrderCancelled"
    & #key
    .~ Just orderId
    & #payloadBytes
    .~ ("{\"orderId\":\"" <> TE.encodeUtf8 orderId <> "\"}")
    & #contentType
    .~ ApplicationJson

prepareDelegatedDeniedInboxRole :: Store.KirokuStore -> IO ()
prepareDelegatedDeniedInboxRole storeHandle = do
  prepared <-
    Store.runStoreIO storeHandle $
      Store.runTransaction $
        Tx.sql $
          ByteString.intercalate
            "\n"
            [ "CREATE TABLE IF NOT EXISTS kiroku.inbox_test_counter (message_id TEXT PRIMARY KEY);",
              "DO $role$ BEGIN",
              "  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'delegated_inbox_denied') THEN",
              "    CREATE ROLE delegated_inbox_denied LOGIN;",
              "  END IF;",
              "END $role$;",
              "GRANT USAGE ON SCHEMA kiroku, keiro, public TO delegated_inbox_denied;",
              "GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA kiroku, public TO delegated_inbox_denied;",
              "GRANT USAGE, SELECT, UPDATE ON ALL SEQUENCES IN SCHEMA kiroku, public TO delegated_inbox_denied;",
              "GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA kiroku, public TO delegated_inbox_denied;",
              "REVOKE ALL PRIVILEGES ON TABLE keiro.keiro_inbox FROM delegated_inbox_denied;"
            ]
  either (fail . show) pure prepared

inboxTestCounterInsertStmt :: Statement Text ()
inboxTestCounterInsertStmt =
  preparable
    "INSERT INTO inbox_test_counter (message_id) VALUES ($1)"
    (E.param (E.nonNullable E.text))
    D.noResult

inboxTestCounterCountStmt :: Statement () Int
inboxTestCounterCountStmt =
  preparable
    "SELECT COUNT(*)::bigint FROM inbox_test_counter"
    E.noParams
    (D.singleRow (fromIntegral <$> D.column (D.nonNullable D.int8)))

telemetryOutboxRow :: IntegrationEvent -> OutboxRow
telemetryOutboxRow event =
  let now = UTCTime (ModifiedJulianDay 60000) (secondsToDiffTime 0)
   in OutboxRow (OutboxId outboxUuid1) (EnqueueSeq 1) event OutboxPending 0 now Nothing Nothing Nothing Nothing now now

sampleProducer :: IntegrationProducer ()
sampleProducer =
  IntegrationProducer
    { name = "ordering-integration-producer",
      source = "ordering",
      messageIdPrefix = "msg",
      tracePolicy = ProducerOutbox.PreserveDraftTrace,
      mapEvent = \_recorded () -> Just sampleDraft
    }

sampleDraft :: IntegrationEventDraft
sampleDraft =
  IntegrationEventDraft
    { destination = "billing.orders.v1",
      key = Just "order-123",
      eventType = "OrderSubmitted",
      schemaVersion = 1,
      contentType = ApplicationJson,
      schemaReference = Nothing,
      sourceEventId = Nothing,
      sourceGlobalPosition = Nothing,
      payloadBytes = "{\"orderId\":\"order-123\",\"quantity\":5}",
      occurredAt = UTCTime (ModifiedJulianDay 60000) (secondsToDiffTime 0),
      causationId = Nothing,
      correlationId = Nothing,
      traceContext = Nothing,
      attributes = Just (object ["source" Aeson..= ("test-suite" :: Text)])
    }

sampleOutboxRow :: IntegrationEvent -> OutboxRow
sampleOutboxRow event =
  OutboxRow
    { outboxId = OutboxId outboxUuid1,
      enqueueSeq = EnqueueSeq 1,
      event,
      status = OutboxPending,
      attemptCount = 0,
      nextAttemptAt = UTCTime (ModifiedJulianDay 60000) (secondsToDiffTime 0),
      lastError = Nothing,
      publishedAt = Nothing,
      rejectedAt = Nothing,
      rejection = Nothing,
      createdAt = UTCTime (ModifiedJulianDay 60000) (secondsToDiffTime 0),
      updatedAt = UTCTime (ModifiedJulianDay 60000) (secondsToDiffTime 0)
    }

backdateOutboxUpdatedAt :: (Store :> es) => OutboxId -> UTCTime -> Eff es ()
backdateOutboxUpdatedAt oid timestamp =
  Store.runTransaction $
    Tx.statement (unOutboxId oid, timestamp) backdateOutboxUpdatedAtStmt

backdateOutboxUpdatedAtStmt :: Statement (UUID, UTCTime) ()
backdateOutboxUpdatedAtStmt =
  preparable
    "UPDATE keiro.keiro_outbox SET updated_at = $2 WHERE outbox_id = $1"
    ( contrazip2
        (E.param (E.nonNullable E.uuid))
        (E.param (E.nonNullable E.timestamptz))
    )
    D.noResult

backdateOutboxPublishedAt :: (Store :> es) => OutboxId -> UTCTime -> Eff es ()
backdateOutboxPublishedAt oid timestamp =
  Store.runTransaction $
    Tx.statement (unOutboxId oid, timestamp) backdateOutboxPublishedAtStmt

backdateOutboxPublishedAtStmt :: Statement (UUID, UTCTime) ()
backdateOutboxPublishedAtStmt =
  preparable
    "UPDATE keiro.keiro_outbox SET published_at = $2 WHERE outbox_id = $1"
    ( contrazip2
        (E.param (E.nonNullable E.uuid))
        (E.param (E.nonNullable E.timestamptz))
    )
    D.noResult

outboxUuid1, outboxUuid2, outboxUuid3, outboxUuid4 :: UUID
outboxUuid1 = case fromString "018f0f18-0000-7000-8000-000000000a01" of
  Just uuid -> uuid
  Nothing -> error "invalid outbox uuid 1"
outboxUuid2 = case fromString "018f0f18-0000-7000-8000-000000000a02" of
  Just uuid -> uuid
  Nothing -> error "invalid outbox uuid 2"
outboxUuid3 = case fromString "018f0f18-0000-7000-8000-000000000a03" of
  Just uuid -> uuid
  Nothing -> error "invalid outbox uuid 3"
outboxUuid4 = case fromString "018f0f18-0000-7000-8000-000000000a04" of
  Just uuid -> uuid
  Nothing -> error "invalid outbox uuid 4"

outboxIdFromOrdinal :: Word64 -> OutboxId
outboxIdFromOrdinal n =
  OutboxId (fromWords64 0x018f0f1800007000 (0x8000000000000000 + n))

uniqueIds :: (Eq a) => [a] -> [a]
uniqueIds = foldr (\x xs -> if x `elem` xs then xs else x : xs) []

data OrderSubmittedPayload = OrderSubmittedPayload
  { orderId :: !Text,
    quantity :: !Int
  }
  deriving stock (Generic, Eq, Show)

instance ToJSON OrderSubmittedPayload where
  toJSON = genericToJSON (aesonPrefix camelCase)
  toEncoding = genericToEncoding (aesonPrefix camelCase)

instance FromJSON OrderSubmittedPayload where
  parseJSON = genericParseJSON (aesonPrefix camelCase)

sampleIntegrationEnvelope :: IntegrationEvent
sampleIntegrationEnvelope =
  IntegrationEvent
    { messageId = "018f0f18-17aa-7000-8000-0000000000aa",
      source = "ordering",
      destination = "billing.orders.v1",
      key = Just "order-123",
      eventType = "OrderSubmitted",
      schemaVersion = 1,
      contentType = ApplicationJson,
      schemaReference =
        Just
          SchemaReference
            { registry = Just "https://schemas.example/registry",
              subject = Just "billing.orders.v1.OrderSubmitted",
              version = Just 1,
              schemaId = Just 42,
              fingerprint = Just "sha256:abc123"
            },
      sourceEventId = Just (EventId integrationSourceEventUuid),
      sourceGlobalPosition = Just (GlobalPosition 42),
      payloadBytes = "{\"orderId\":\"order-123\",\"quantity\":5}",
      occurredAt = UTCTime (ModifiedJulianDay 60000) (secondsToDiffTime 0),
      causationId = Just (EventId integrationCausationUuid),
      correlationId = Just (EventId integrationCorrelationUuid),
      traceContext =
        Just
          TraceContext
            { traceparent = "00-0af7651916cd43dd8448eb211c80319c-b7ad6b7169203331-01",
              tracestate = Just "rojo=00f067aa0ba902b7"
            },
      attributes = Nothing
    }

integrationSourceEventUuid :: UUID
integrationSourceEventUuid =
  case fromString "018f0f18-17aa-7000-8000-000000000003" of
    Just uuid -> uuid
    Nothing -> error "invalid integration source event UUID"

integrationCausationUuid :: UUID
integrationCausationUuid =
  case fromString "018f0f18-17aa-7000-8000-000000000004" of
    Just uuid -> uuid
    Nothing -> error "invalid integration causation UUID"

integrationCorrelationUuid :: UUID
integrationCorrelationUuid =
  case fromString "018f0f18-17aa-7000-8000-000000000005" of
    Just uuid -> uuid
    Nothing -> error "invalid integration correlation UUID"

data OrderStream

data OrderEvent
  = OrderPlaced !Text !Int
  deriving stock (Generic, Eq, Show)

data OrderState
  = Idle
  deriving stock (Generic, Eq, Show)

data OrderCommand
  = PlaceOrder
  deriving stock (Generic, Eq, Show)

orderCodec :: Codec OrderEvent
orderCodec =
  Codec
    { eventTypes = EventType "OrderPlaced" :| [],
      eventType = \case
        OrderPlaced {} -> EventType "OrderPlaced",
      schemaVersion = 2,
      encode = \case
        OrderPlaced orderId quantity ->
          object ["orderId" Aeson..= orderId, "quantity" Aeson..= quantity],
      decode = parseOrderPlaced,
      upcasters = [(1, const upcastOrderPlacedV1)]
    }

gappyCodec :: Codec OrderEvent
gappyCodec =
  Codec
    { eventTypes = orderCodec ^. #eventTypes,
      eventType = orderCodec ^. #eventType,
      schemaVersion = 4,
      encode = orderCodec ^. #encode,
      decode = orderCodec ^. #decode,
      upcasters = [(1, const upcastOrderPlacedV1), (3, const Right)]
    }

parseOrderPlaced :: EventType -> Value -> Either Text OrderEvent
parseOrderPlaced _ value =
  case parseEither parser value of
    Right event -> Right event
    Left message -> Left (fromStringLiteral message)
  where
    parser = withObject "OrderPlaced" $ \objectValue ->
      OrderPlaced
        <$> objectValue .: "orderId"
        <*> objectValue .: "quantity"

upcastOrderPlacedV1 :: Value -> Either Text Value
upcastOrderPlacedV1 value =
  case parseEither parser value of
    Right migrated -> Right migrated
    Left message -> Left (fromStringLiteral message)
  where
    parser = withObject "OrderPlacedV1" $ \objectValue -> do
      orderId <- objectValue .: "orderId"
      quantity <- objectValue .: "qty"
      pure (object ["orderId" Aeson..= (orderId :: Text), "quantity" Aeson..= (quantity :: Int)])

metadataForOrDie :: Int -> Maybe Value -> Value
metadataForOrDie version existing =
  either (error . show) id (metadataFor version existing)

emptyTransducer :: SymTransducer () '[] OrderState OrderCommand OrderEvent
emptyTransducer =
  SymTransducer
    { edgesOut = \_ -> [],
      initial = Idle,
      initialRegs = RNil,
      isFinal = \_ -> True
    }

type CounterEventStream = EventStream (HsPred '[] CounterCommand) '[] CounterState CounterCommand CounterEvent

type ValidatedCounterEventStream = ValidatedEventStream (HsPred '[] CounterCommand) '[] CounterState CounterCommand CounterEvent

type DelegatedOneShotEventStream = EventStream (HsPred '[] CounterCommand) '[] DelegatedOneShotState CounterCommand CounterEvent

type ValidatedDelegatedOneShotEventStream = ValidatedEventStream (HsPred '[] CounterCommand) '[] DelegatedOneShotState CounterCommand CounterEvent

type SnapshotCounterRegs = '[ '("lastAmount", Int)]

type UninitializedSnapshotRegs = '[ '("initialized", Int), '("neverWritten", Int)]

type SnapshotCounterEventStream = EventStream (HsPred SnapshotCounterRegs CounterCommand) SnapshotCounterRegs CounterState CounterCommand CounterEvent

type PartialSnapshotEventStream = EventStream (HsPred SnapshotCounterRegs CounterCommand) SnapshotCounterRegs PartialSnapshotState CounterCommand CounterEvent

type ValidatedSnapshotCounterEventStream = ValidatedEventStream (HsPred SnapshotCounterRegs CounterCommand) SnapshotCounterRegs CounterState CounterCommand CounterEvent

type UninitializedSnapshotEventStream = EventStream (HsPred UninitializedSnapshotRegs CounterCommand) UninitializedSnapshotRegs CounterState CounterCommand CounterEvent

data CounterCommand
  = Add !Int
  deriving stock (Generic, Eq, Show)

data SkipCommand
  = SAdd !Int
  | SSkip
  deriving stock (Generic, Eq, Show)

data CounterEvent
  = CounterAdded !Int
  | CounterAudited !Int
  deriving stock (Generic, Eq, Show)

data CounterState
  = Counting
  deriving stock (Generic, Eq, Show, Enum, Bounded, Ord)
  deriving anyclass (FromJSON, ToJSON)

instance CanonicalStateShape CounterState

data DelegatedOneShotState
  = DelegatedReady
  | DelegatedDone
  deriving stock (Generic, Eq, Show, Enum, Bounded, Ord)

data CounterStateV2
  = CountingV2
  | PausedV2
  deriving stock (Generic, Eq, Show, Enum, Bounded, Ord)
  deriving anyclass (FromJSON, ToJSON)

instance CanonicalStateShape CounterStateV2

data DrainState
  = Draining
  | Drained
  deriving stock (Generic, Eq, Show, Enum, Bounded, Ord)

data PartialSnapshotState
  = SnapshotEncodable
  | SnapshotEncodeBomb
  deriving stock (Generic, Eq, Show, Enum, Bounded, Ord)

instance CanonicalStateShape PartialSnapshotState

instance ToJSON PartialSnapshotState where
  toJSON SnapshotEncodable = Aeson.String "encodable"
  toJSON SnapshotEncodeBomb = error "snapshot state encoder exploded"

instance FromJSON PartialSnapshotState where
  parseJSON = Aeson.withText "PartialSnapshotState" $ \case
    "encodable" -> pure SnapshotEncodable
    "bomb" -> pure SnapshotEncodeBomb
    other -> fail ("unknown partial snapshot state: " <> Text.unpack other)

counterEventStreamDef :: CounterEventStream
counterEventStreamDef =
  EventStream
    { transducer = counterTransducer,
      initialState = Counting,
      initialRegisters = RNil,
      eventCodec = counterCodec,
      resolveStreamName = Stream.streamName,
      snapshotPolicy = Never,
      stateCodec = Nothing
    }

counterEventStream :: ValidatedCounterEventStream
counterEventStream = mkEventStreamOrThrow "counter" counterEventStreamDef

delegatedOneShotEventStream :: ValidatedDelegatedOneShotEventStream
delegatedOneShotEventStream =
  mkEventStreamOrThrow
    "delegated-one-shot"
    EventStream
      { transducer =
          SymTransducer
            { edgesOut = \case
                DelegatedReady ->
                  [ Edge
                      { guard = matchInCtor addCtor,
                        update = UKeep,
                        output = [pack addCtor counterAddedCtor (inpCtor addCtor #amount *: oNil)],
                        target = DelegatedDone,
                        mode = Keiki.Live
                      }
                  ]
                DelegatedDone -> [],
              initial = DelegatedReady,
              initialRegs = RNil,
              isFinal = (== DelegatedDone)
            },
        initialState = DelegatedReady,
        initialRegisters = RNil,
        eventCodec = counterCodec,
        resolveStreamName = Stream.streamName,
        snapshotPolicy = Never,
        stateCodec = Nothing
      }

auditedCounterEventStream :: ValidatedCounterEventStream
auditedCounterEventStream =
  mkEventStreamOrThrow
    "counter-audited-only"
    (counterEventStreamDef & #transducer .~ auditedCounterTransducer)

auditedCounterTransducer :: SymTransducer (HsPred '[] CounterCommand) '[] CounterState CounterCommand CounterEvent
auditedCounterTransducer =
  SymTransducer
    { edgesOut = \case
        Counting ->
          [ Edge
              { guard = matchInCtor addCtor,
                update = UKeep,
                output = [pack addCtor counterAuditedCtor (inpCtor addCtor #amount *: oNil)],
                target = Counting,
                mode = Keiki.Live
              }
          ],
      initial = Counting,
      initialRegs = RNil,
      isFinal = \_ -> False
    }

noOpCounterEventStreamDef :: CounterEventStream
noOpCounterEventStreamDef =
  counterEventStreamDef & #transducer .~ noOpCounterTransducer

noOpCounterEventStream :: ValidatedCounterEventStream
noOpCounterEventStream = mkEventStreamOrThrow "counter-no-op" noOpCounterEventStreamDef

counterTransducer :: SymTransducer (HsPred '[] CounterCommand) '[] CounterState CounterCommand CounterEvent
counterTransducer =
  SymTransducer
    { edgesOut = \case
        Counting ->
          [ Edge
              { guard = matchInCtor addCtor,
                update = UKeep,
                output = [pack addCtor counterAddedCtor (inpCtor addCtor #amount *: oNil)],
                target = Counting,
                mode = Keiki.Live
              }
          ],
      initial = Counting,
      initialRegs = RNil,
      isFinal = \_ -> False
    }

noOpCounterTransducer :: SymTransducer (HsPred '[] CounterCommand) '[] CounterState CounterCommand CounterEvent
noOpCounterTransducer =
  SymTransducer
    { edgesOut = \case
        Counting ->
          [ Edge
              { guard = matchInCtor addCtor,
                update = UKeep,
                output = [],
                target = Counting,
                mode = Keiki.Live
              }
          ],
      initial = Counting,
      initialRegs = RNil,
      isFinal = \_ -> False
    }

multiCounterEventStreamDef :: CounterEventStream
multiCounterEventStreamDef =
  counterEventStreamDef & #transducer .~ multiCounterTransducer

multiCounterEventStream :: ValidatedCounterEventStream
multiCounterEventStream = mkEventStreamOrThrow "counter-multi" multiCounterEventStreamDef

multiCounterTransducer :: SymTransducer (HsPred '[] CounterCommand) '[] CounterState CounterCommand CounterEvent
multiCounterTransducer =
  SymTransducer
    { edgesOut = \case
        Counting ->
          [ Edge
              { guard = matchInCtor addCtor,
                update = UKeep,
                output =
                  [ pack addCtor counterAddedCtor (inpCtor addCtor #amount *: oNil),
                    pack addCtor counterAuditedCtor (inpCtor addCtor #amount *: oNil)
                  ],
                target = Counting,
                mode = Keiki.Live
              }
          ],
      initial = Counting,
      initialRegs = RNil,
      isFinal = \_ -> False
    }

-- | Both guards match at runtime but remain outside keiki's conservative pure
-- overlap fragment. Distinct head event constructors keep inversion unambiguous,
-- so this is a validated stream that exercises the runtime step witness.
ambiguousCounterEventStreamDef :: CounterEventStream
ambiguousCounterEventStreamDef =
  counterEventStreamDef & #transducer .~ ambiguousCounterTransducer

ambiguousCounterEventStream :: ValidatedCounterEventStream
ambiguousCounterEventStream =
  mkEventStreamOrThrow "counter-ambiguous" ambiguousCounterEventStreamDef

ambiguousCounterTransducer :: SymTransducer (HsPred '[] CounterCommand) '[] CounterState CounterCommand CounterEvent
ambiguousCounterTransducer =
  counterTransducer
    { edgesOut = \case
        Counting ->
          [ Edge
              { guard = ambiguousGuard,
                update = UKeep,
                output = [pack addCtor counterAddedCtor (inpCtor addCtor #amount *: oNil)],
                target = Counting,
                mode = Keiki.Live
              },
            Edge
              { guard = ambiguousGuard,
                update = UKeep,
                output = [pack addCtor counterAuditedCtor (inpCtor addCtor #amount *: oNil)],
                target = Counting,
                mode = Keiki.Live
              }
          ]
    }
  where
    ambiguousGuard = PAnd (matchInCtor addCtor) (PNot PBot)

snapshotCounterEventStreamDef :: SnapshotCounterEventStream
snapshotCounterEventStreamDef =
  EventStream
    { transducer = snapshotCounterTransducer,
      initialState = Counting,
      initialRegisters = RCons (Proxy @"lastAmount") 0 RNil,
      eventCodec = counterCodec,
      resolveStreamName = Stream.streamName,
      snapshotPolicy = Every 2,
      stateCodec = Just (defaultStateCodec @SnapshotCounterRegs @CounterState 1)
    }

partialSnapshotEventStream :: ValidatedEventStream (HsPred SnapshotCounterRegs CounterCommand) SnapshotCounterRegs PartialSnapshotState CounterCommand CounterEvent
partialSnapshotEventStream = mkEventStreamOrThrow "partial-snapshot" partialSnapshotEventStreamDef

partialSnapshotEventStreamDef :: PartialSnapshotEventStream
partialSnapshotEventStreamDef =
  EventStream
    { transducer =
        SymTransducer
          { edgesOut = \_ ->
              [ Edge
                  { guard = matchInCtor addCtor,
                    update =
                      USet
                        (#lastAmount :: IndexN "lastAmount" SnapshotCounterRegs Int)
                        (inpCtor addCtor #amount),
                    output = [pack addCtor counterAddedCtor (inpCtor addCtor #amount *: oNil)],
                    target = SnapshotEncodeBomb,
                    mode = Keiki.Live
                  }
              ],
            initial = SnapshotEncodable,
            initialRegs = RCons (Proxy @"lastAmount") 0 RNil,
            isFinal = \_ -> False
          },
      initialState = SnapshotEncodable,
      initialRegisters = RCons (Proxy @"lastAmount") 0 RNil,
      eventCodec = counterCodec,
      resolveStreamName = Stream.streamName,
      snapshotPolicy = Every 1,
      stateCodec = Just (defaultStateCodec @SnapshotCounterRegs @PartialSnapshotState 1)
    }

uninitializedSnapshotEventStreamDef :: UninitializedSnapshotEventStream
uninitializedSnapshotEventStreamDef =
  initializedSnapshotEventStreamDef
    & #initialRegisters
    .~ RCons (Proxy @"initialized") 0 (emptyRegFile @'[ '("neverWritten", Int)])

initializedSnapshotEventStreamDef :: UninitializedSnapshotEventStream
initializedSnapshotEventStreamDef =
  EventStream
    { transducer =
        SymTransducer
          { edgesOut = \case Counting -> [],
            initial = Counting,
            initialRegs = RCons (Proxy @"initialized") 0 (RCons (Proxy @"neverWritten") 0 RNil),
            isFinal = \_ -> False
          },
      initialState = Counting,
      initialRegisters = RCons (Proxy @"initialized") 0 (RCons (Proxy @"neverWritten") 0 RNil),
      eventCodec = counterCodec,
      resolveStreamName = Stream.streamName,
      snapshotPolicy = Every 2,
      stateCodec = Just (defaultStateCodec @UninitializedSnapshotRegs @CounterState 1)
    }

snapshotCounterEventStream :: ValidatedSnapshotCounterEventStream
snapshotCounterEventStream = mkEventStreamOrThrow "snapshot-counter" snapshotCounterEventStreamDef

-- Seed the same accepted fold and snapshot shape as a long-lived stream
-- without running thousands of commands in the verification-bound examples.
seedLongSnapshotCounter :: Store.KirokuStore -> Stream SnapshotCounterEventStream -> Int -> IO ()
seedLongSnapshotCounter storeHandle target historyLength = do
  encoded <- shouldBeRight (encodeForAppend counterCodec (CounterAdded 1))
  let targetName = Stream.streamName target
      rawCount = historyLength - 1
      (fullChunks, remainder) = rawCount `divMod` 500
  forM_ [1 .. fullChunks] $ \_ -> do
    Right _ <- Store.runStoreIO storeHandle $ Store.appendToStream targetName AnyVersion (replicate 500 encoded)
    pure ()
  when (remainder > 0) $ do
    Right _ <- Store.runStoreIO storeHandle $ Store.appendToStream targetName AnyVersion (replicate remainder encoded)
    pure ()
  Right (Right result) <-
    Store.runStoreIO storeHandle $
      runCommand defaultRunCommandOptions foldV1SnapshotCounterEventStream target (Add 1)
  result ^. #streamVersion `shouldBe` StreamVersion (fromIntegral historyLength)

snapshotCounterTransducer :: SymTransducer (HsPred SnapshotCounterRegs CounterCommand) SnapshotCounterRegs CounterState CounterCommand CounterEvent
snapshotCounterTransducer =
  SymTransducer
    { edgesOut = \case
        Counting ->
          [ Edge
              { guard = matchInCtor addCtor,
                update =
                  USet
                    (#lastAmount :: IndexN "lastAmount" SnapshotCounterRegs Int)
                    (inpCtor addCtor #amount),
                output = [pack addCtor counterAddedCtor (inpCtor addCtor #amount *: oNil)],
                target = Counting,
                mode = Keiki.Live
              }
          ],
      initial = Counting,
      initialRegs = RCons (Proxy @"lastAmount") 0 RNil,
      isFinal = \_ -> False
    }

foldV1SnapshotCounterEventStream :: ValidatedSnapshotCounterEventStream
foldV1SnapshotCounterEventStream =
  mkEventStreamOrThrow "snapshot-counter-fold-v1" foldV1SnapshotCounterEventStreamDef

foldV1SnapshotCounterEventStreamDef :: SnapshotCounterEventStream
foldV1SnapshotCounterEventStreamDef =
  snapshotCounterEventStreamDef
    { transducer = foldV1SnapshotCounterTransducer,
      stateCodec =
        Just
          ( defaultStateCodecWithFold
              @SnapshotCounterRegs
              @CounterState
              (FoldVersion "fold-v1")
              1
          )
    }

foldV2SnapshotCounterEventStream :: ValidatedSnapshotCounterEventStream
foldV2SnapshotCounterEventStream =
  mkEventStreamOrThrow "snapshot-counter-fold-v2" foldV2SnapshotCounterEventStreamDef

foldV2SnapshotCounterEventStreamDef :: SnapshotCounterEventStream
foldV2SnapshotCounterEventStreamDef =
  foldV1SnapshotCounterEventStreamDef
    { transducer = foldV2SnapshotCounterTransducer,
      snapshotPolicy = Every 1,
      stateCodec =
        Just
          ( defaultStateCodecWithFold
              @SnapshotCounterRegs
              @CounterState
              (FoldVersion "fold-v2")
              1
          )
    }

foldV2WithoutFingerprintBumpEventStream :: ValidatedSnapshotCounterEventStream
foldV2WithoutFingerprintBumpEventStream =
  mkEventStreamOrThrow
    "snapshot-counter-fold-v2-without-fingerprint-bump"
    foldV2WithoutFingerprintBumpEventStreamDef

foldV2WithoutFingerprintBumpEventStreamDef :: SnapshotCounterEventStream
foldV2WithoutFingerprintBumpEventStreamDef =
  foldV2SnapshotCounterEventStreamDef
    { stateCodec =
        Just
          ( defaultStateCodecWithFold
              @SnapshotCounterRegs
              @CounterState
              (FoldVersion "fold-v1")
              1
          )
    }

foldV1SnapshotCounterTransducer :: SymTransducer (HsPred SnapshotCounterRegs CounterCommand) SnapshotCounterRegs CounterState CounterCommand CounterEvent
foldV1SnapshotCounterTransducer =
  foldSnapshotCounterTransducer
    (inpCtor addCtor #amount)

foldV2SnapshotCounterTransducer :: SymTransducer (HsPred SnapshotCounterRegs CounterCommand) SnapshotCounterRegs CounterState CounterCommand CounterEvent
foldV2SnapshotCounterTransducer =
  foldSnapshotCounterTransducer
    (inpCtor addCtor #amount K..+ lit 1)

foldSnapshotCounterTransducer ::
  Keiki.Term SnapshotCounterRegs CounterCommand AddFields Int ->
  SymTransducer (HsPred SnapshotCounterRegs CounterCommand) SnapshotCounterRegs CounterState CounterCommand CounterEvent
foldSnapshotCounterTransducer nextLastAmount =
  SymTransducer
    { edgesOut = \case
        Counting ->
          [ Edge
              { guard =
                  PAnd
                    (matchInCtor addCtor)
                    (inpCtor addCtor #amount K..< lit 100),
                update =
                  USet
                    (#lastAmount :: IndexN "lastAmount" SnapshotCounterRegs Int)
                    nextLastAmount,
                output = [pack addCtor counterAddedCtor (inpCtor addCtor #amount *: oNil)],
                target = Counting,
                mode = Keiki.Live
              },
            Edge
              { guard =
                  PAnd
                    (matchInCtor addCtor)
                    ( PAnd
                        (inpCtor addCtor #amount K..>= lit 100)
                        ( inpCtor addCtor #amount
                            .== (proj (#lastAmount :: Keiki.Index SnapshotCounterRegs Int) K..+ lit 100)
                        )
                    ),
                update = UKeep,
                output = [pack addCtor counterAuditedCtor (inpCtor addCtor #amount *: oNil)],
                target = Counting,
                mode = Keiki.Live
              }
          ],
      initial = Counting,
      initialRegs = RCons (Proxy @"lastAmount") 0 RNil,
      isFinal = \_ -> False
    }

multiSnapshotCounterEventStreamDef :: SnapshotCounterEventStream
multiSnapshotCounterEventStreamDef =
  snapshotCounterEventStreamDef
    & #transducer
    .~ multiSnapshotCounterTransducer
    & #snapshotPolicy
    .~ Every 1

multiSnapshotCounterEventStream :: ValidatedSnapshotCounterEventStream
multiSnapshotCounterEventStream = mkEventStreamOrThrow "snapshot-counter-multi" multiSnapshotCounterEventStreamDef

multiSnapshotCounterTransducer :: SymTransducer (HsPred SnapshotCounterRegs CounterCommand) SnapshotCounterRegs CounterState CounterCommand CounterEvent
multiSnapshotCounterTransducer =
  SymTransducer
    { edgesOut = \case
        Counting ->
          [ Edge
              { guard = matchInCtor addCtor,
                update =
                  USet
                    (#lastAmount :: IndexN "lastAmount" SnapshotCounterRegs Int)
                    (inpCtor addCtor #amount),
                output =
                  [ pack addCtor counterAddedCtor (inpCtor addCtor #amount *: oNil),
                    pack addCtor counterAuditedCtor (inpCtor addCtor #amount *: oNil)
                  ],
                target = Counting,
                mode = Keiki.Live
              }
          ],
      initial = Counting,
      initialRegs = RCons (Proxy @"lastAmount") 0 RNil,
      isFinal = \_ -> False
    }

guardedSnapshotCounterEventStreamDef :: SnapshotCounterEventStream
guardedSnapshotCounterEventStreamDef =
  snapshotCounterEventStreamDef & #transducer .~ guardedSnapshotCounterTransducer

guardedSnapshotCounterEventStream :: ValidatedSnapshotCounterEventStream
guardedSnapshotCounterEventStream = mkEventStreamOrThrow "snapshot-counter-guarded" guardedSnapshotCounterEventStreamDef

guardedSnapshotCounterTransducer :: SymTransducer (HsPred SnapshotCounterRegs CounterCommand) SnapshotCounterRegs CounterState CounterCommand CounterEvent
guardedSnapshotCounterTransducer =
  SymTransducer
    { edgesOut = \case
        Counting ->
          [ Edge
              { guard =
                  PAnd
                    (matchInCtor addCtor)
                    (inpCtor addCtor #amount .== proj (#lastAmount :: Keiki.Index SnapshotCounterRegs Int)),
                update =
                  USet
                    (#lastAmount :: IndexN "lastAmount" SnapshotCounterRegs Int)
                    (inpCtor addCtor #amount),
                output = [pack addCtor counterAddedCtor (inpCtor addCtor #amount *: oNil)],
                target = Counting,
                mode = Keiki.Live
              }
          ],
      initial = Counting,
      initialRegs = RCons (Proxy @"lastAmount") 0 RNil,
      isFinal = \_ -> False
    }

-- | A deliberately replay-unsafe stream: its single edge is an ε-edge
-- (empty @output@) whose @update@ reads the command's @amount@. Because
-- the edge emits no event, that command field cannot be recovered on
-- replay, so keiki's hidden-input check flags it. Used to prove
-- 'validateEventStream' / 'mkEventStream' reject an unsafe stream.
brokenHiddenInputEventStream :: SnapshotCounterEventStream
brokenHiddenInputEventStream =
  snapshotCounterEventStreamDef & #transducer .~ brokenHiddenInputTransducer

brokenHiddenInputTransducer :: SymTransducer (HsPred SnapshotCounterRegs CounterCommand) SnapshotCounterRegs CounterState CounterCommand CounterEvent
brokenHiddenInputTransducer =
  SymTransducer
    { edgesOut = \case
        Counting ->
          [ Edge
              { guard = matchInCtor addCtor,
                update =
                  USet
                    (#lastAmount :: IndexN "lastAmount" SnapshotCounterRegs Int)
                    (inpCtor addCtor #amount),
                output = [],
                target = Counting,
                mode = Keiki.Live
              }
          ],
      initial = Counting,
      initialRegs = RCons (Proxy @"lastAmount") 0 RNil,
      isFinal = \_ -> False
    }

-- | A multi-event edge whose tail carries the command field omitted from its
-- head. The union of the outputs covers @amount@, but replay commits to an edge
-- by inverting only the head, so the stored chain cannot reconstruct @Add@.
headUnrecoverableEventStreamDef :: CounterEventStream
headUnrecoverableEventStreamDef =
  counterEventStreamDef & #transducer .~ headUnrecoverableTransducer

headUnrecoverableEventStream :: ValidatedCounterEventStream
headUnrecoverableEventStream = mkEventStreamUnchecked headUnrecoverableEventStreamDef

headUnrecoverableTransducer :: SymTransducer (HsPred '[] CounterCommand) '[] CounterState CounterCommand CounterEvent
headUnrecoverableTransducer =
  counterTransducer
    { edgesOut = \case
        Counting ->
          [ Edge
              { guard = matchInCtor addCtor,
                update = UKeep,
                output =
                  [ pack addCtor counterAddedCtor (Keiki.lit 0 *: oNil),
                    pack addCtor counterAuditedCtor (inpCtor addCtor #amount *: oNil)
                  ],
                target = Counting,
                mode = Keiki.Live
              }
          ]
    }

-- | Two edges share a head wire constructor, so one stored event can invert
-- through both. The double-negated guard is true at runtime but deliberately
-- outside keiki's pure overlap fragment, isolating the inversion warning from
-- the separate conservative determinism check.
inversionAmbiguousEventStreamDef :: CounterEventStream
inversionAmbiguousEventStreamDef =
  counterEventStreamDef & #transducer .~ inversionAmbiguousTransducer

inversionAmbiguousEventStream :: ValidatedCounterEventStream
inversionAmbiguousEventStream =
  case mkEventStreamWith
    Keiki.defaultValidationOptions {Keiki.checkInversionAmbiguity = False}
    "counter-inversion-ambiguous"
    inversionAmbiguousEventStreamDef of
    Right validated -> validated
    Left warnings -> error ("expected inversion-ambiguity override to validate: " <> show warnings)

inversionAmbiguousTransducer :: SymTransducer (HsPred '[] CounterCommand) '[] CounterState CounterCommand CounterEvent
inversionAmbiguousTransducer =
  counterTransducer
    { edgesOut = \case
        Counting ->
          [ ambiguousEdge,
            ambiguousEdge
          ]
    }
  where
    ambiguousEdge =
      Edge
        { guard = PAnd (matchInCtor addCtor) (PNot PBot),
          update = UKeep,
          output = [pack addCtor counterAddedCtor (inpCtor addCtor #amount *: oNil)],
          target = Counting,
          mode = Keiki.Live
        }

-- | This edge reads @Add.amount@ while guarded only by @PTop@. A different
-- command constructor would reach the partial projection and crash instead of
-- being rejected.
unguardedInputReadEventStreamDef :: CounterEventStream
unguardedInputReadEventStreamDef =
  counterEventStreamDef & #transducer .~ unguardedInputReadTransducer

unguardedInputReadTransducer :: SymTransducer (HsPred '[] CounterCommand) '[] CounterState CounterCommand CounterEvent
unguardedInputReadTransducer =
  counterTransducer
    { edgesOut = \case
        Counting ->
          [ Edge
              { guard = PTop,
                update = UKeep,
                output = [pack addCtor counterAddedCtor (inpCtor addCtor #amount *: oNil)],
                target = Counting,
                mode = Keiki.Live
              }
          ]
    }

-- | A silent self-loop that writes a register. With no emitted event the
-- write cannot be reconstructed from the durable log.
stateChangingEpsilonEventStreamDef :: SnapshotCounterEventStream
stateChangingEpsilonEventStreamDef =
  snapshotCounterEventStreamDef & #transducer .~ stateChangingEpsilonTransducer

stateChangingEpsilonTransducer :: SymTransducer (HsPred SnapshotCounterRegs CounterCommand) SnapshotCounterRegs CounterState CounterCommand CounterEvent
stateChangingEpsilonTransducer =
  snapshotCounterTransducer
    { edgesOut = \case
        Counting ->
          [ Edge
              { guard = matchInCtor addCtor,
                update =
                  USet
                    (#lastAmount :: IndexN "lastAmount" SnapshotCounterRegs Int)
                    (Keiki.lit 0),
                output = [],
                target = Counting,
                mode = Keiki.Live
              }
          ]
    }

type SilentMoveEventStream = EventStream (HsPred '[] CounterCommand) '[] DrainState CounterCommand CounterEvent

silentMoveEventStreamDef :: SilentMoveEventStream
silentMoveEventStreamDef =
  EventStream
    { transducer = silentMoveTransducer,
      initialState = Draining,
      initialRegisters = RNil,
      eventCodec = counterCodec,
      resolveStreamName = Stream.streamName,
      snapshotPolicy = Never,
      stateCodec = Nothing
    }

silentMoveTransducer :: SymTransducer (HsPred '[] CounterCommand) '[] DrainState CounterCommand CounterEvent
silentMoveTransducer =
  SymTransducer
    { edgesOut = \case
        Draining ->
          [ Edge
              { guard = matchInCtor addCtor,
                update = UKeep,
                output = [],
                target = Drained,
                mode = Keiki.Live
              }
          ]
        Drained -> [],
      initial = Draining,
      initialRegs = RNil,
      isFinal = (== Drained)
    }

isStateChangingEpsilon :: Keiki.TransducerValidationWarning s -> Bool
isStateChangingEpsilon = \case
  Keiki.StateChangingEpsilon {} -> True
  _ -> False

expectValidationWarning ::
  (Bounded s, Enum s, Ord s, Show s) =>
  Text ->
  Text ->
  EventStream (HsPred rs ci) rs s ci co ->
  Expectation
expectValidationWarning label prefix eventStream =
  case mkEventStream label eventStream of
    Left warnings -> do
      map eswStreamLabel warnings `shouldSatisfy` all (== label)
      map eswReason warnings `shouldSatisfy` any (Text.isInfixOf prefix)
    Right _ ->
      expectationFailure
        ( "expected mkEventStream to reject "
            <> Text.unpack label
            <> " with warning prefix "
            <> Text.unpack prefix
        )

type AddFields = '[ '("amount", Int)]

type SkipEventStream = EventStream (HsPred '[] SkipCommand) '[] CounterState SkipCommand CounterEvent

type ValidatedSkipEventStream = ValidatedEventStream (HsPred '[] SkipCommand) '[] CounterState SkipCommand CounterEvent

data SilentChoiceCommand
  = RejectSilently
  | NoOpSilently
  | UnmatchedSilently
  deriving stock (Generic, Eq, Show)

data CoordinatorCommand
  = CoordinatorAccept !Int
  | CoordinatorReject !Text
  | CoordinatorNoOp !Text
  | CoordinatorUnmatched
  deriving stock (Generic, Eq, Show)

data DomainDispatchInput = DomainDispatchInput !Text ![CoordinatorCommand]
  deriving stock (Generic, Eq, Show)

type SilentChoiceEventStream = EventStream (HsPred '[] SilentChoiceCommand) '[] CounterState SilentChoiceCommand CounterEvent

type ValidatedSilentChoiceEventStream = ValidatedEventStream (HsPred '[] SilentChoiceCommand) '[] CounterState SilentChoiceCommand CounterEvent

type CoordinatorEventStream = EventStream (HsPred '[] CoordinatorCommand) '[] CounterState CoordinatorCommand CounterEvent

type ValidatedCoordinatorEventStream = ValidatedEventStream (HsPred '[] CoordinatorCommand) '[] CounterState CoordinatorCommand CounterEvent

type RetryDecisionEventStream = EventStream (HsPred '[] CounterCommand) '[] DrainState CounterCommand CounterEvent

type ValidatedRetryDecisionEventStream = ValidatedEventStream (HsPred '[] CounterCommand) '[] DrainState CounterCommand CounterEvent

data FeasibilityGateCommand
  = TryAccept !Int
  | OpenGate
  deriving stock (Generic, Eq, Show)

data FeasibilityGateEvent
  = GateOpened
  | GateAccepted !Int
  deriving stock (Generic, Eq, Show)

data FeasibilityGateState
  = GateClosed
  | GateOpen
  deriving stock (Generic, Eq, Show, Enum, Bounded, Ord)

type FeasibilityGateEventStream = EventStream (HsPred '[] FeasibilityGateCommand) '[] FeasibilityGateState FeasibilityGateCommand FeasibilityGateEvent

type ValidatedFeasibilityGateEventStream = ValidatedEventStream (HsPred '[] FeasibilityGateCommand) '[] FeasibilityGateState FeasibilityGateCommand FeasibilityGateEvent

skipEventStream :: ValidatedSkipEventStream
skipEventStream = mkEventStreamOrThrow "skip-command" skipEventStreamDef

skipEventStreamDef :: SkipEventStream
skipEventStreamDef =
  EventStream
    { transducer = skipTransducer,
      initialState = Counting,
      initialRegisters = RNil,
      eventCodec = counterCodec,
      resolveStreamName = Stream.streamName,
      snapshotPolicy = Never,
      stateCodec = Nothing
    }

silentChoiceEventStream :: ValidatedSilentChoiceEventStream
silentChoiceEventStream = mkEventStreamOrThrow "silent-choice-command" silentChoiceEventStreamDef

silentChoiceEventStreamDef :: SilentChoiceEventStream
silentChoiceEventStreamDef =
  EventStream
    { transducer = silentChoiceTransducer,
      initialState = Counting,
      initialRegisters = RNil,
      eventCodec = counterCodec,
      resolveStreamName = Stream.streamName,
      snapshotPolicy = Never,
      stateCodec = Nothing
    }

retryDecisionEventStream :: ValidatedRetryDecisionEventStream
retryDecisionEventStream = mkEventStreamOrThrow "retry-domain-decision" retryDecisionEventStreamDef

retryDecisionEventStreamDef :: RetryDecisionEventStream
retryDecisionEventStreamDef =
  EventStream
    { transducer =
        SymTransducer
          { edgesOut = \case
              Draining ->
                [ Edge
                    { guard = matchInCtor addCtor,
                      update = UKeep,
                      output = [pack addCtor counterAddedCtor (inpCtor addCtor #amount *: oNil)],
                      target = Drained,
                      mode = Keiki.Live
                    }
                ]
              Drained ->
                [ Edge
                    { guard = matchInCtor addCtor,
                      update = UKeep,
                      output = [],
                      target = Drained,
                      mode = Keiki.Live
                    }
                ],
            initial = Draining,
            initialRegs = RNil,
            isFinal = const False
          },
      initialState = Draining,
      initialRegisters = RNil,
      eventCodec = counterCodec,
      resolveStreamName = Stream.streamName,
      snapshotPolicy = Never,
      stateCodec = Nothing
    }

feasibilityGateEventStream :: ValidatedFeasibilityGateEventStream
feasibilityGateEventStream = mkEventStreamOrThrow "reaction-feasibility-gate" feasibilityGateEventStreamDef

feasibilityGateEventStreamDef :: FeasibilityGateEventStream
feasibilityGateEventStreamDef =
  EventStream
    { transducer = feasibilityGateTransducer,
      initialState = GateClosed,
      initialRegisters = RNil,
      eventCodec = feasibilityGateCodec,
      resolveStreamName = Stream.streamName,
      snapshotPolicy = Never,
      stateCodec = Nothing
    }

feasibilityGateTransducer :: SymTransducer (HsPred '[] FeasibilityGateCommand) '[] FeasibilityGateState FeasibilityGateCommand FeasibilityGateEvent
feasibilityGateTransducer =
  SymTransducer
    { edgesOut = \case
        GateClosed ->
          [ Edge
              { guard = matchInCtor tryAcceptCtor,
                update = UKeep,
                output = [],
                target = GateClosed,
                mode = Keiki.Live
              },
            Edge
              { guard = matchInCtor openGateCtor,
                update = UKeep,
                output = [pack openGateCtor gateOpenedCtor oNil],
                target = GateOpen,
                mode = Keiki.Live
              }
          ]
        GateOpen ->
          [ Edge
              { guard = matchInCtor tryAcceptCtor,
                update = UKeep,
                output = [pack tryAcceptCtor gateAcceptedCtor (inpCtor tryAcceptCtor #amount *: oNil)],
                target = GateOpen,
                mode = Keiki.Live
              }
          ],
      initial = GateClosed,
      initialRegs = RNil,
      isFinal = const False
    }

tryAcceptCtor :: InCtor FeasibilityGateCommand AddFields
tryAcceptCtor =
  Keiki.unavailableInCtor
    "TryAccept"
    (\case TryAccept amount -> Just (RCons Proxy amount RNil); OpenGate -> Nothing)
    (\case RCons _ amount RNil -> TryAccept amount)

openGateCtor :: InCtor FeasibilityGateCommand '[]
openGateCtor =
  Keiki.unavailableInCtor
    "OpenGate"
    (\case OpenGate -> Just RNil; TryAccept {} -> Nothing)
    (\RNil -> OpenGate)

gateOpenedCtor :: WireCtor FeasibilityGateEvent ()
gateOpenedCtor =
  Keiki.unavailableWireCtor
    "GateOpened"
    (\case GateOpened -> Just (); GateAccepted {} -> Nothing)
    (const GateOpened)

gateAcceptedCtor :: WireCtor FeasibilityGateEvent (Int, ())
gateAcceptedCtor =
  Keiki.unavailableWireCtor
    "GateAccepted"
    (\case GateAccepted amount -> Just (amount, ()); GateOpened -> Nothing)
    (\case (amount, ()) -> GateAccepted amount)

feasibilityGateCodec :: Codec FeasibilityGateEvent
feasibilityGateCodec =
  Codec
    { eventTypes = EventType "GateOpened" :| [EventType "GateAccepted"],
      eventType = \case GateOpened -> EventType "GateOpened"; GateAccepted {} -> EventType "GateAccepted",
      schemaVersion = 1,
      encode = \case
        GateOpened -> object []
        GateAccepted amount -> object ["amount" Aeson..= amount],
      decode = \(EventType tag) value ->
        case tag of
          "GateOpened" -> Right GateOpened
          "GateAccepted" ->
            case parseEither (withObject "GateAccepted" (.: "amount")) value of
              Right amount -> Right (GateAccepted amount)
              Left message -> Left (fromStringLiteral message)
          _ -> Left ("unknown feasibility gate event type: " <> tag),
      upcasters = []
    }

coordinatorEventStream :: ValidatedCoordinatorEventStream
coordinatorEventStream = mkEventStreamOrThrow "coordinator-domain" coordinatorEventStreamDef

coordinatorEventStreamDef :: CoordinatorEventStream
coordinatorEventStreamDef =
  EventStream
    { transducer =
        SymTransducer
          { edgesOut = \case
              Counting ->
                [ Edge
                    { guard = matchInCtor coordinatorAcceptCtor,
                      update = UKeep,
                      output = [pack coordinatorAcceptCtor counterAddedCtor (inpCtor coordinatorAcceptCtor #amount *: oNil)],
                      target = Counting,
                      mode = Keiki.Live
                    },
                  Edge
                    { guard = matchInCtor coordinatorRejectCtor,
                      update = UKeep,
                      output = [],
                      target = Counting,
                      mode = Keiki.Live
                    },
                  Edge
                    { guard = matchInCtor coordinatorNoOpCtor,
                      update = UKeep,
                      output = [],
                      target = Counting,
                      mode = Keiki.Live
                    }
                ],
            initial = Counting,
            initialRegs = RNil,
            isFinal = const False
          },
      initialState = Counting,
      initialRegisters = RNil,
      eventCodec = counterCodec,
      resolveStreamName = Stream.streamName,
      snapshotPolicy = Never,
      stateCodec = Nothing
    }

type CoordinatorMessageFields = '[ '("message", Text)]

coordinatorAcceptCtor :: InCtor CoordinatorCommand AddFields
coordinatorAcceptCtor =
  Keiki.unavailableInCtor
    "CoordinatorAccept"
    (\case CoordinatorAccept amount -> Just (RCons Proxy amount RNil); _ -> Nothing)
    (\case RCons _ amount RNil -> CoordinatorAccept amount)

coordinatorRejectCtor :: InCtor CoordinatorCommand CoordinatorMessageFields
coordinatorRejectCtor =
  Keiki.unavailableInCtor
    "CoordinatorReject"
    (\case CoordinatorReject message -> Just (RCons Proxy message RNil); _ -> Nothing)
    (\case RCons _ message RNil -> CoordinatorReject message)

coordinatorNoOpCtor :: InCtor CoordinatorCommand CoordinatorMessageFields
coordinatorNoOpCtor =
  Keiki.unavailableInCtor
    "CoordinatorNoOp"
    (\case CoordinatorNoOp message -> Just (RCons Proxy message RNil); _ -> Nothing)
    (\case RCons _ message RNil -> CoordinatorNoOp message)

silentChoiceTransducer :: SymTransducer (HsPred '[] SilentChoiceCommand) '[] CounterState SilentChoiceCommand CounterEvent
silentChoiceTransducer =
  SymTransducer
    { edgesOut = \case
        Counting ->
          [ Edge
              { guard = matchInCtor rejectSilentlyCtor,
                update = UKeep,
                output = [],
                target = Counting,
                mode = Keiki.Live
              },
            Edge
              { guard = matchInCtor noOpSilentlyCtor,
                update = UKeep,
                output = [],
                target = Counting,
                mode = Keiki.Live
              }
          ],
      initial = Counting,
      initialRegs = RNil,
      isFinal = \_ -> False
    }

rejectSilentlyCtor :: InCtor SilentChoiceCommand '[]
rejectSilentlyCtor =
  Keiki.unavailableInCtor
    "RejectSilently"
    (\case RejectSilently -> Just RNil; _ -> Nothing)
    (\RNil -> RejectSilently)

noOpSilentlyCtor :: InCtor SilentChoiceCommand '[]
noOpSilentlyCtor =
  Keiki.unavailableInCtor
    "NoOpSilently"
    (\case NoOpSilently -> Just RNil; _ -> Nothing)
    (\RNil -> NoOpSilently)

-- A delivery-status aggregate for delegated typed no-op intake. Recording an
-- outcome is accepted once; afterwards the same command is a silent edge that
-- the two handlers below classify as a replay-stable no-op or as a rejection.
-- Annotating a delivered stream is a later legal state change that keeps the
-- no-op.
data DeliveryCommand
  = RecordDelivered !Int
  | AnnotateDelivery !Int
  deriving stock (Generic, Eq, Show)

type DeliveryEventStream = EventStream (HsPred '[] DeliveryCommand) '[] DelegatedOneShotState DeliveryCommand CounterEvent

type ValidatedDeliveryEventStream = ValidatedEventStream (HsPred '[] DeliveryCommand) '[] DelegatedOneShotState DeliveryCommand CounterEvent

type DeliveryDomainHandler = DomainCommandHandler (HsPred '[] DeliveryCommand) '[] DelegatedOneShotState DeliveryCommand CounterEvent Text Text

type DeliveryOutcome = DelegatedOutcome (DelegatedDomainResult DeliveryEventStream CounterEvent Text)

type DeliveryAdapterResult = Either (DelegatedDomainCommandError Text) DeliveryOutcome

recordDeliveredCtor :: InCtor DeliveryCommand AddFields
recordDeliveredCtor =
  Keiki.unavailableInCtor
    "RecordDelivered"
    (\case RecordDelivered amount -> Just (RCons Proxy amount RNil); AnnotateDelivery {} -> Nothing)
    (\case RCons _ amount RNil -> RecordDelivered amount)

annotateDeliveryCtor :: InCtor DeliveryCommand AddFields
annotateDeliveryCtor =
  Keiki.unavailableInCtor
    "AnnotateDelivery"
    (\case AnnotateDelivery amount -> Just (RCons Proxy amount RNil); RecordDelivered {} -> Nothing)
    (\case RCons _ amount RNil -> AnnotateDelivery amount)

deliveryEventStream :: ValidatedDeliveryEventStream
deliveryEventStream =
  mkEventStreamOrThrow
    "delegated-delivery-status"
    EventStream
      { transducer =
          SymTransducer
            { edgesOut = \case
                DelegatedReady ->
                  [ Edge
                      { guard = matchInCtor recordDeliveredCtor,
                        update = UKeep,
                        output = [pack recordDeliveredCtor counterAddedCtor (inpCtor recordDeliveredCtor #amount *: oNil)],
                        target = DelegatedDone,
                        mode = Keiki.Live
                      }
                  ]
                DelegatedDone ->
                  [ Edge
                      { guard = matchInCtor recordDeliveredCtor,
                        update = UKeep,
                        output = [],
                        target = DelegatedDone,
                        mode = Keiki.Live
                      },
                    Edge
                      { guard = matchInCtor annotateDeliveryCtor,
                        update = UKeep,
                        output = [pack annotateDeliveryCtor counterAuditedCtor (inpCtor annotateDeliveryCtor #amount *: oNil)],
                        target = DelegatedDone,
                        mode = Keiki.Live
                      }
                  ],
              initial = DelegatedReady,
              initialRegs = RNil,
              isFinal = const False
            },
        initialState = DelegatedReady,
        initialRegisters = RNil,
        eventCodec = counterCodec,
        resolveStreamName = Stream.streamName,
        snapshotPolicy = Never,
        stateCodec = Nothing
      }

deliveryNoOpDomainHandler :: DeliveryDomainHandler
deliveryNoOpDomainHandler =
  DomainCommandHandler
    { eventStream = deliveryEventStream,
      classifySilent = \SilentCommandContext {state, selectedEdge} ->
        case (state, Keiki.edgeIndex selectedEdge) of
          (DelegatedDone, 0) -> SilentNoOp "already delivered"
          other -> error ("deliveryNoOpDomainHandler: unexpected selected edge " <> show other)
    }

deliveryRejectingDomainHandler :: DeliveryDomainHandler
deliveryRejectingDomainHandler =
  DomainCommandHandler
    { eventStream = deliveryEventStream,
      classifySilent = \SilentCommandContext {state, selectedEdge} ->
        case (state, Keiki.edgeIndex selectedEdge) of
          (DelegatedDone, 0) -> SilentRejected "already delivered"
          other -> error ("deliveryRejectingDomainHandler: unexpected selected edge " <> show other)
    }

deliveryReceipt :: InboxPersistence -> Text -> Text -> IntegrationEvent -> DelegatedNoOpReceipt
deliveryReceipt persistence consumer dedupe event =
  DelegatedNoOpReceipt
    { consumer,
      operation = "record-outcome",
      dedupeKey = dedupe,
      event,
      kafka = Nothing,
      persistence
    }

deliveryMarker :: Text -> IntegrationEvent -> Text -> EventId
deliveryMarker consumer event target =
  delegatedEventId consumer (event ^. #source) (event ^. #messageId) (StreamName target) "record-outcome"

-- | Run the typed no-op adapter for one delivery command. @beforeDispatch@ runs
-- inside the callback, after the preflight marker probe and receipt lookup.
runDeliveryAdapter ::
  (IOE :> es, Store :> es, Error Store.StoreError :> es) =>
  DeliveryDomainHandler ->
  InboxPersistence ->
  IO () ->
  Text ->
  Text ->
  IntegrationEvent ->
  Text ->
  DeliveryCommand ->
  Eff es DeliveryAdapterResult
runDeliveryAdapter handler persistence beforeDispatch consumer dedupe event target command =
  delegatedDomainCommand (deliveryReceipt persistence consumer dedupe event) defaultRunCommandOptions (StreamName target) $ \prepared -> do
    liftIO beforeDispatch
    runDomainCommand prepared handler (stream target) command

-- | Hand only a successful adapter outcome to the delegated wrapper.
acknowledgeDelivery :: (IOE :> es) => Eff es DeliveryAdapterResult -> Eff es DeliveryOutcome
acknowledgeDelivery action =
  action >>= either (liftIO . throwIO . userError . show) pure

-- | A delegated intake handler for one delivery command on one target.
deliveryIntake ::
  (IOE :> es, Store :> es, Error Store.StoreError :> es) =>
  DeliveryDomainHandler ->
  IO () ->
  Text ->
  Text ->
  DeliveryCommand ->
  Text ->
  IntegrationEvent ->
  Eff es DeliveryOutcome
deliveryIntake handler beforeDispatch consumer target command dedupe event =
  acknowledgeDelivery (runDeliveryAdapter handler PersistFullEnvelope beforeDispatch consumer dedupe event target command)

isNoOpProcessed :: Either Store.StoreError (Either InboxError (InboxResult (DelegatedDomainResult DeliveryEventStream CounterEvent Text))) -> Bool
isNoOpProcessed = \case
  Right (Right (InboxProcessed (DelegatedDomainNoOp "already delivered" result))) -> result ^. #eventsAppended == 0
  _ -> False

isAcceptedProcessed :: Either Store.StoreError (Either InboxError (InboxResult (DelegatedDomainResult DeliveryEventStream CounterEvent Text))) -> Bool
isAcceptedProcessed = \case
  Right (Right (InboxProcessed (DelegatedDomainAccepted _ result))) -> result ^. #eventsAppended > 0
  _ -> False

awaitMVar :: String -> MVar a -> IO a
awaitMVar label var =
  timeout 30_000_000 (takeMVar var) >>= \case
    Just value -> pure value
    Nothing -> fail ("timed out waiting for " <> label)

prepareDelegatedSelectOnlyInboxRole :: Store.KirokuStore -> IO ()
prepareDelegatedSelectOnlyInboxRole storeHandle = do
  prepared <-
    Store.runStoreIO storeHandle $
      Store.runTransaction $
        Tx.sql $
          ByteString.intercalate
            "\n"
            [ "DO $role$ BEGIN",
              "  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'delegated_inbox_select_only') THEN",
              "    CREATE ROLE delegated_inbox_select_only LOGIN;",
              "  END IF;",
              "END $role$;",
              "GRANT USAGE ON SCHEMA kiroku, keiro, public TO delegated_inbox_select_only;",
              "GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA kiroku, public TO delegated_inbox_select_only;",
              "GRANT USAGE, SELECT, UPDATE ON ALL SEQUENCES IN SCHEMA kiroku, public TO delegated_inbox_select_only;",
              "GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA kiroku, public TO delegated_inbox_select_only;",
              "REVOKE ALL PRIVILEGES ON TABLE keiro.keiro_inbox FROM delegated_inbox_select_only;",
              "GRANT SELECT ON TABLE keiro.keiro_inbox TO delegated_inbox_select_only;"
            ]
  either (fail . show) pure prepared

multiCounterDomainHandler :: DomainCommandHandler (HsPred '[] CounterCommand) '[] CounterState CounterCommand CounterEvent Text Text
multiCounterDomainHandler =
  DomainCommandHandler
    { eventStream = multiCounterEventStream,
      classifySilent = \_ -> error "multiCounterDomainHandler: eventful edge classified as silent"
    }

ambiguousCounterDomainHandler :: DomainCommandHandler (HsPred '[] CounterCommand) '[] CounterState CounterCommand CounterEvent Text Text
ambiguousCounterDomainHandler =
  DomainCommandHandler
    { eventStream = ambiguousCounterEventStream,
      classifySilent = \_ -> error "ambiguousCounterDomainHandler: no edge should be selected"
    }

silentChoiceDomainHandler :: DomainCommandHandler (HsPred '[] SilentChoiceCommand) '[] CounterState SilentChoiceCommand CounterEvent Text Text
silentChoiceDomainHandler =
  DomainCommandHandler
    { eventStream = silentChoiceEventStream,
      classifySilent = \SilentCommandContext {command = selectedCommand, selectedEdge} ->
        case (selectedCommand, Keiki.edgeIndex selectedEdge) of
          (RejectSilently, 0) -> SilentRejected "edge-0: rejected"
          (NoOpSilently, 1) -> SilentNoOp "edge-1: already complete"
          other -> error ("silentChoiceDomainHandler: unexpected selected edge " <> show other)
    }

retryDecisionDomainHandler :: DomainCommandHandler (HsPred '[] CounterCommand) '[] DrainState CounterCommand CounterEvent Text Text
retryDecisionDomainHandler =
  DomainCommandHandler
    { eventStream = retryDecisionEventStream,
      classifySilent = \SilentCommandContext {state, selectedEdge} ->
        case (state, Keiki.edgeIndex selectedEdge) of
          (Drained, 0) -> SilentNoOp "already drained"
          other -> error ("retryDecisionDomainHandler: unexpected selected edge " <> show other)
    }

feasibilityGateDomainHandler :: DomainCommandHandler (HsPred '[] FeasibilityGateCommand) '[] FeasibilityGateState FeasibilityGateCommand FeasibilityGateEvent Text Text
feasibilityGateDomainHandler =
  DomainCommandHandler
    { eventStream = feasibilityGateEventStream,
      classifySilent = \SilentCommandContext {state, selectedEdge} ->
        case (state, Keiki.edgeIndex selectedEdge) of
          (GateClosed, 0) -> SilentNoOp "gate closed"
          other -> error ("feasibilityGateDomainHandler: unexpected selected edge " <> show other)
    }

strictFeasibilityGateEventStream :: ValidatedFeasibilityGateEventStream
strictFeasibilityGateEventStream =
  mkEventStreamOrThrow
    "reaction-strict-target"
    feasibilityGateEventStreamDef {transducer = strictFeasibilityGateTransducer}

strictFeasibilityGateTransducer :: SymTransducer (HsPred '[] FeasibilityGateCommand) '[] FeasibilityGateState FeasibilityGateCommand FeasibilityGateEvent
strictFeasibilityGateTransducer =
  feasibilityGateTransducer
    { edgesOut = \case
        GateClosed ->
          [ Edge
              { guard = matchInCtor openGateCtor,
                update = UKeep,
                output = [pack openGateCtor gateOpenedCtor oNil],
                target = GateOpen,
                mode = Keiki.Live
              }
          ]
        GateOpen ->
          [ Edge
              { guard = matchInCtor tryAcceptCtor,
                update = UKeep,
                output = [pack tryAcceptCtor gateAcceptedCtor (inpCtor tryAcceptCtor #amount *: oNil)],
                target = GateOpen,
                mode = Keiki.Live
              },
            Edge
              { guard = matchInCtor openGateCtor,
                update = UKeep,
                output = [],
                target = GateOpen,
                mode = Keiki.Live
              }
          ]
    }

coordinatorDomainHandler :: DomainCommandHandler (HsPred '[] CoordinatorCommand) '[] CounterState CoordinatorCommand CounterEvent Text Text
coordinatorDomainHandler =
  DomainCommandHandler
    { eventStream = coordinatorEventStream,
      classifySilent = \SilentCommandContext {command, selectedEdge} ->
        case (command, Keiki.edgeIndex selectedEdge) of
          (CoordinatorReject reason, 1) -> SilentRejected reason
          (CoordinatorNoOp explanation, 2) -> SilentNoOp explanation
          other -> error ("coordinatorDomainHandler: unexpected selected edge " <> show other)
    }

skipTransducer :: SymTransducer (HsPred '[] SkipCommand) '[] CounterState SkipCommand CounterEvent
skipTransducer =
  SymTransducer
    { edgesOut = \case
        Counting ->
          [ Edge
              { guard = matchInCtor sAddCtor,
                update = UKeep,
                output = [pack sAddCtor counterAddedCtor (inpCtor sAddCtor #amount *: oNil)],
                target = Counting,
                mode = Keiki.Live
              },
            Edge
              { guard = matchInCtor sSkipCtor,
                update = UKeep,
                output = [],
                target = Counting,
                mode = Keiki.Live
              }
          ],
      initial = Counting,
      initialRegs = RNil,
      isFinal = \_ -> False
    }

sAddCtor :: InCtor SkipCommand AddFields
sAddCtor =
  Keiki.unavailableInCtor
    "SAdd"
    ( \case
        SAdd amount -> Just (RCons Proxy amount RNil)
        SSkip -> Nothing
    )
    ( \case
        RCons _ amount RNil -> SAdd amount
    )

sSkipCtor :: InCtor SkipCommand '[]
sSkipCtor =
  Keiki.unavailableInCtor
    "SSkip"
    ( \case
        SAdd {} -> Nothing
        SSkip -> Just RNil
    )
    ( \case
        RNil -> SSkip
    )

addCtor :: InCtor CounterCommand AddFields
addCtor =
  Keiki.unavailableInCtor
    "Add"
    ( \case
        Add amount -> Just (RCons Proxy amount RNil)
    )
    ( \case
        RCons _ amount RNil -> Add amount
    )

counterAddedCtor :: WireCtor CounterEvent (Int, ())
counterAddedCtor =
  Keiki.unavailableWireCtor
    "CounterAdded"
    ( \case
        CounterAdded amount -> Just (amount, ())
        CounterAudited {} -> Nothing
    )
    ( \case
        (amount, ()) -> CounterAdded amount
    )

counterAuditedCtor :: WireCtor CounterEvent (Int, ())
counterAuditedCtor =
  Keiki.unavailableWireCtor
    "CounterAudited"
    ( \case
        CounterAudited amount -> Just (amount, ())
        CounterAdded {} -> Nothing
    )
    ( \case
        (amount, ()) -> CounterAudited amount
    )

counterCodec :: Codec CounterEvent
counterCodec =
  Codec
    { eventTypes = EventType "CounterAdded" :| [EventType "CounterAudited"],
      eventType = \case
        CounterAdded {} -> EventType "CounterAdded"
        CounterAudited {} -> EventType "CounterAudited",
      schemaVersion = 1,
      encode = \case
        CounterAdded amount -> object ["amount" Aeson..= amount]
        CounterAudited amount -> object ["amount" Aeson..= amount, "audited" Aeson..= True],
      decode = parseCounterEvent,
      upcasters = []
    }

parseCounterEvent :: EventType -> Value -> Either Text CounterEvent
parseCounterEvent (EventType tag) value =
  case parseEither parser value of
    Right event -> Right event
    Left message -> Left (fromStringLiteral message)
  where
    parser = withObject "CounterEvent" $ \objectValue -> do
      amount <- objectValue .: "amount"
      case tag of
        "CounterAdded" -> pure (CounterAdded amount)
        "CounterAudited" -> pure (CounterAudited amount)
        _ -> fail "unknown counter event type"

-- * Divert fixture (plan 143: replay-only transitions / black-acuity) -----

type DivertEventStream = EventStream (HsPred '[] DivertCommand) '[] DivertState DivertCommand DivertEvent

type ValidatedDivertEventStream = ValidatedEventStream (HsPred '[] DivertCommand) '[] DivertState DivertCommand DivertEvent

data DivertCommand
  = ConfirmDivert !Bool
  deriving stock (Generic, Eq, Show)

newtype DivertEvent
  = DivertConfirmed Bool
  deriving stock (Generic, Eq, Show)

data DivertState
  = DivertHeld
  deriving stock (Generic, Eq, Show, Enum, Bounded, Ord)

type DivertFields = '[ '("acuityBlack", Bool)]

confirmDivertCtor :: InCtor DivertCommand DivertFields
confirmDivertCtor =
  Keiki.unavailableInCtor
    "ConfirmDivert"
    ( \case
        ConfirmDivert acuityBlack -> Just (RCons Proxy acuityBlack RNil)
    )
    ( \case
        RCons _ acuityBlack RNil -> ConfirmDivert acuityBlack
    )

divertConfirmedCtor :: WireCtor DivertEvent (Bool, ())
divertConfirmedCtor =
  Keiki.unavailableWireCtor
    "DivertConfirmed"
    ( \case
        DivertConfirmed acuityBlack -> Just (acuityBlack, ())
    )
    ( \case
        (acuityBlack, ()) -> DivertConfirmed acuityBlack
    )

divertCodec :: Codec DivertEvent
divertCodec =
  Codec
    { eventTypes = EventType "DivertConfirmed" :| [],
      eventType = \_ -> EventType "DivertConfirmed",
      schemaVersion = 1,
      encode = \case
        DivertConfirmed acuityBlack -> object ["acuityBlack" Aeson..= acuityBlack],
      decode = parseDivertEvent,
      upcasters = []
    }

parseDivertEvent :: EventType -> Value -> Either Text DivertEvent
parseDivertEvent _ value =
  case parseEither parser value of
    Right event -> Right event
    Left message -> Left (fromStringLiteral message)
  where
    parser = withObject "DivertConfirmed" $ \objectValue ->
      DivertConfirmed <$> objectValue .: "acuityBlack"

-- | The old rule: confirm any reservation.
divertOldGuard :: HsPred '[] DivertCommand
divertOldGuard = matchInCtor confirmDivertCtor

-- | The tightened rule: confirm only non-black acuity.
divertNewGuard :: HsPred '[] DivertCommand
divertNewGuard =
  PAnd
    (matchInCtor confirmDivertCtor)
    (inpCtor confirmDivertCtor #acuityBlack .== Keiki.lit False)

-- | The removed region, @old ∧ ¬new@: exactly black acuity.
divertRemovedRegionGuard :: HsPred '[] DivertCommand
divertRemovedRegionGuard =
  PAnd
    (matchInCtor confirmDivertCtor)
    (inpCtor confirmDivertCtor #acuityBlack .== Keiki.lit True)

divertConfirmEdge ::
  HsPred '[] DivertCommand ->
  Keiki.EdgeMode ->
  Edge (HsPred '[] DivertCommand) '[] DivertCommand DivertEvent DivertState
divertConfirmEdge edgeGuard edgeMode =
  Edge
    { guard = edgeGuard,
      update = UKeep,
      output = [pack confirmDivertCtor divertConfirmedCtor (inpCtor confirmDivertCtor #acuityBlack *: oNil)],
      target = DivertHeld,
      mode = edgeMode
    }

divertEventStreamDef ::
  [Edge (HsPred '[] DivertCommand) '[] DivertCommand DivertEvent DivertState] ->
  DivertEventStream
divertEventStreamDef heldEdges =
  EventStream
    { transducer =
        SymTransducer
          { edgesOut = \case
              DivertHeld -> heldEdges,
            initial = DivertHeld,
            initialRegs = RNil,
            isFinal = const False
          },
      initialState = DivertHeld,
      initialRegisters = RNil,
      eventCodec = divertCodec,
      resolveStreamName = Stream.streamName,
      snapshotPolicy = Never,
      stateCodec = Nothing
    }

-- | Machine A: the original permissive rule.
permissiveDivertEventStream :: ValidatedDivertEventStream
permissiveDivertEventStream =
  mkEventStreamOrThrow
    "divert-permissive"
    (divertEventStreamDef [divertConfirmEdge divertOldGuard Keiki.Live])

-- | Machine B without the twin: the tightened rule alone.
tightenedDivertEventStream :: ValidatedDivertEventStream
tightenedDivertEventStream =
  mkEventStreamOrThrow
    "divert-tightened"
    (divertEventStreamDef [divertConfirmEdge divertNewGuard Keiki.Live])

-- | Machine B with the replay-only twin carrying the removed region:
-- the tightened rule governs new traffic; black-acuity history keeps
-- its inverting edge.
twinDivertEventStream :: ValidatedDivertEventStream
twinDivertEventStream =
  mkEventStreamOrThrow
    "divert-twin"
    ( divertEventStreamDef
        [ divertConfirmEdge divertNewGuard Keiki.Live,
          divertConfirmEdge divertRemovedRegionGuard Keiki.ReplayOnly
        ]
    )

domainProcessManager ::
  DomainProcessManager
    DomainDispatchInput
    (HsPred '[] CounterCommand)
    '[]
    CounterState
    CounterCommand
    CounterEvent
    (HsPred '[] CoordinatorCommand)
    '[]
    CounterState
    CoordinatorCommand
    CounterEvent
    Text
    Text
domainProcessManager =
  DomainProcessManager
    { name = "domain-pm",
      correlate = \(DomainDispatchInput correlationId _) -> correlationId,
      eventStream = counterEventStream,
      streamFor = \correlationId -> stream ("domain-pm:" <> correlationId),
      targetHandler = coordinatorDomainHandler,
      targetProjections = const [],
      handle = \(DomainDispatchInput correlationId targetCommands) ->
        ProcessManagerAction
          { command = Add 1,
            commands =
              Prelude.zipWith
                (\targetIndex targetCommand -> PMCommand {target = stream ("domain-pm-target:" <> correlationId <> ":" <> Text.pack (show targetIndex)), command = targetCommand})
                [0 :: Int ..]
                targetCommands,
            timers = []
          }
    }

domainRouter ::
  DomainRouter
    DomainDispatchInput
    (HsPred '[] CoordinatorCommand)
    '[]
    CounterState
    CoordinatorCommand
    CounterEvent
    Text
    Text
    es
domainRouter =
  DomainRouter
    { name = "domain-router",
      key = \(DomainDispatchInput correlationId _) -> correlationId,
      resolve = \(DomainDispatchInput correlationId targetCommands) ->
        pure
          ( Prelude.zipWith
              (\targetIndex targetCommand -> PMCommand {target = stream ("domain-router-target:" <> correlationId <> ":" <> Text.pack (show targetIndex)), command = targetCommand})
              [0 :: Int ..]
              targetCommands
          ),
      targetHandler = coordinatorDomainHandler,
      targetProjections = const []
    }

counterProcessManager ::
  ProcessManager
    CounterEvent
    (HsPred '[] CounterCommand)
    '[]
    CounterState
    CounterCommand
    CounterEvent
    (HsPred '[] CounterCommand)
    '[]
    CounterState
    CounterCommand
    CounterEvent
counterProcessManager =
  ProcessManager
    { name = "counter-pm",
      correlate = \_ -> "order-1",
      eventStream = counterEventStream,
      streamFor = \correlationId -> stream ("pm:counter-" <> correlationId),
      targetEventStream = counterEventStream,
      targetProjections = const [],
      handle = \case
        CounterAdded amount ->
          ProcessManagerAction
            { command = Add amount,
              commands =
                [ PMCommand
                    { target = stream "counter-target-order-1",
                      command = Add amount
                    }
                ],
              timers = [counterTimerRequest]
            }
        CounterAudited amount ->
          ProcessManagerAction
            { command = Add amount,
              commands = [],
              timers = []
            }
    }

type CounterReactionInput = (Text, Reaction.ReactionPlan CounterCommand CounterCommand)

counterReactionManager ::
  Reaction.ReactiveProcessManager
    CounterReactionInput
    (HsPred '[] CounterCommand)
    '[]
    CounterState
    CounterCommand
    CounterEvent
    (HsPred '[] CounterCommand)
    '[]
    CounterState
    CounterCommand
    CounterEvent
    Text
    Text
counterReactionManager =
  Reaction.ReactiveProcessManager
    "counter-reaction"
    Prelude.fst
    multiCounterDomainHandler
    (\correlationId -> stream ("reaction-saga:" <> correlationId))
    counterEventStream
    (const [])
    Prelude.snd

type SilentReactionInput = (Text, Reaction.ReactionPlan SilentChoiceCommand CounterCommand)

silentReactionManager ::
  Reaction.ReactiveProcessManager
    SilentReactionInput
    (HsPred '[] SilentChoiceCommand)
    '[]
    CounterState
    SilentChoiceCommand
    CounterEvent
    (HsPred '[] CounterCommand)
    '[]
    CounterState
    CounterCommand
    CounterEvent
    Text
    Text
silentReactionManager =
  Reaction.ReactiveProcessManager
    "silent-reaction"
    Prelude.fst
    silentChoiceDomainHandler
    (\correlationId -> stream ("reaction-silent-saga:" <> correlationId))
    counterEventStream
    (const [])
    Prelude.snd

retryTargetReactionManager ::
  Reaction.ReactiveProcessManager
    CounterReactionInput
    (HsPred '[] CounterCommand)
    '[]
    CounterState
    CounterCommand
    CounterEvent
    (HsPred '[] CounterCommand)
    '[]
    DrainState
    CounterCommand
    CounterEvent
    Text
    Text
retryTargetReactionManager =
  Reaction.ReactiveProcessManager
    "retry-target-reaction"
    Prelude.fst
    multiCounterDomainHandler
    (\correlationId -> stream ("reaction-retry-saga:" <> correlationId))
    retryDecisionEventStream
    (const [])
    Prelude.snd

type StrictTargetReactionInput = (Text, Reaction.ReactionPlan CounterCommand FeasibilityGateCommand)

strictTargetReactionManager ::
  Reaction.ReactiveProcessManager
    StrictTargetReactionInput
    (HsPred '[] CounterCommand)
    '[]
    CounterState
    CounterCommand
    CounterEvent
    (HsPred '[] FeasibilityGateCommand)
    '[]
    FeasibilityGateState
    FeasibilityGateCommand
    FeasibilityGateEvent
    Text
    Text
strictTargetReactionManager =
  Reaction.ReactiveProcessManager
    "strict-target-reaction"
    Prelude.fst
    multiCounterDomainHandler
    (\correlationId -> stream ("reaction-strict-saga:" <> correlationId))
    strictFeasibilityGateEventStream
    (const [])
    Prelude.snd

unicodeCounterProcessManager ::
  ProcessManager
    CounterEvent
    (HsPred '[] CounterCommand)
    '[]
    CounterState
    CounterCommand
    CounterEvent
    (HsPred '[] CounterCommand)
    '[]
    CounterState
    CounterCommand
    CounterEvent
unicodeCounterProcessManager =
  counterProcessManager
    { name = "unicode-pm",
      correlate = const "\x4E2D\x6587-42",
      streamFor = const (stream "pm:counter-unicode"),
      handle = \case
        CounterAdded amount ->
          ProcessManagerAction
            { command = Add amount,
              commands = [PMCommand {target = stream "counter-target-unicode", command = Add amount}],
              timers = []
            }
        CounterAudited amount ->
          ProcessManagerAction
            { command = Add amount,
              commands = [],
              timers = []
            }
    }

timerOnlyProcessManager ::
  ProcessManager
    CounterEvent
    (HsPred '[] CounterCommand)
    '[]
    CounterState
    CounterCommand
    CounterEvent
    (HsPred '[] CounterCommand)
    '[]
    CounterState
    CounterCommand
    CounterEvent
timerOnlyProcessManager =
  ProcessManager
    { name = "timer-only-pm",
      correlate = \_ -> "order-1",
      eventStream = noOpCounterEventStream,
      streamFor = \correlationId -> stream ("pm:timer-only-" <> correlationId),
      targetEventStream = counterEventStream,
      targetProjections = const [],
      handle = \case
        CounterAdded amount ->
          ProcessManagerAction
            { command = Add amount,
              commands = [],
              timers =
                [ counterTimerRequest
                    & #processManagerName
                    .~ "timer-only-pm"
                ]
            }
        CounterAudited amount ->
          ProcessManagerAction
            { command = Add amount,
              commands = [],
              timers = []
            }
    }

-- A process manager whose OWN state stream snapshots under Every 2.
-- This is the first PM fixture to exercise a state-stream snapshot: the only
-- difference from counterProcessManager is that its eventStream carries a
-- snapshotPolicy + stateCodec (it reuses snapshotCounterEventStream), so
-- runProcessManagerOnce's manager-state append (which goes through
-- runCommandWithSql) writes and reuses snapshots. The manager registers are
-- SnapshotCounterRegs because the eventStream is a SnapshotCounterEventStream;
-- the target side stays '[]/counterEventStream exactly as counterProcessManager.
pmSnapshotCounterEventStreamDef :: SnapshotCounterEventStream
pmSnapshotCounterEventStreamDef = snapshotCounterEventStreamDef

pmSnapshotCounterEventStream :: ValidatedSnapshotCounterEventStream
pmSnapshotCounterEventStream = mkEventStreamOrThrow "pm-snapshot-counter" pmSnapshotCounterEventStreamDef

pmSnapshotProcessManager ::
  ProcessManager
    CounterEvent
    (HsPred SnapshotCounterRegs CounterCommand)
    SnapshotCounterRegs
    CounterState
    CounterCommand
    CounterEvent
    (HsPred '[] CounterCommand)
    '[]
    CounterState
    CounterCommand
    CounterEvent
pmSnapshotProcessManager =
  ProcessManager
    { name = "counter-snap-pm",
      correlate = \_ -> "order-1",
      eventStream = pmSnapshotCounterEventStream,
      streamFor = \correlationId -> stream ("pm:counter-snap-" <> correlationId),
      targetEventStream = counterEventStream,
      targetProjections = const [],
      handle = \case
        CounterAdded amount ->
          ProcessManagerAction
            { command = Add amount,
              commands = [], -- keep the test focused on the manager state stream
              timers = []
            }
        CounterAudited amount ->
          ProcessManagerAction
            { command = Add amount,
              commands = [],
              timers = []
            }
    }

workflowProcessManager ::
  Text ->
  Text ->
  Text ->
  ProcessManager
    CounterEvent
    (HsPred '[] CounterCommand)
    '[]
    CounterState
    CounterCommand
    CounterEvent
    (HsPred '[] CounterCommand)
    '[]
    CounterState
    CounterCommand
    CounterEvent
workflowProcessManager managerName managerCategory targetStreamName =
  counterProcessManager
    { name = managerName,
      streamFor = \correlationId -> stream (managerCategory <> "-" <> correlationId),
      handle = \case
        CounterAdded amount ->
          ProcessManagerAction
            { command = Add amount,
              commands =
                [ PMCommand
                    { target = stream targetStreamName,
                      command = Add amount
                    }
                ],
              timers = []
            }
        CounterAudited amount ->
          ProcessManagerAction
            { command = Add amount,
              commands = [],
              timers = []
            }
    }

assertWorkflowProcessManagerAppended ::
  Either
    Store.StoreError
    ( Either
        CommandError
        (ProcessManagerResult CounterEventStream CounterEventStream)
    ) ->
  Expectation
assertWorkflowProcessManagerAppended = \case
  Right (Right pmResult) -> do
    pmResult ^. #managerResult `shouldSatisfy` \case
      PMStateAppended {} -> True
      _ -> False
    pmResult ^. #commandResults `shouldSatisfy` \case
      [PMCommandAppended {}] -> True
      _ -> False
  other -> expectationFailure ("expected workflow process-manager success, got " <> show other)

counterTimerRequest :: TimerRequest
counterTimerRequest =
  TimerRequest
    { traceContext = Nothing,
      timerId = TimerId sampleUuid,
      processManagerName = "counter-pm",
      correlationId = "order-1",
      fireAt = dueTimerTime,
      payload = object ["kind" Aeson..= ("counter-timeout" :: Text)]
    }

dueTimerTime :: UTCTime
dueTimerTime = UTCTime (ModifiedJulianDay 1) (secondsToDiffTime 0)

reactionTimerFailureTriggerSql :: ByteString
reactionTimerFailureTriggerSql =
  """
  CREATE OR REPLACE FUNCTION keiro.fail_reaction_timer()
  RETURNS trigger LANGUAGE plpgsql AS $$
  BEGIN
    IF NEW.process_manager_name = 'reaction-fail' THEN
      RAISE EXCEPTION 'injected reaction timer failure';
    END IF;
    RETURN NEW;
  END;
  $$;
  CREATE TRIGGER fail_reaction_timer
    BEFORE INSERT OR UPDATE ON keiro.keiro_timers
    FOR EACH ROW EXECUTE FUNCTION keiro.fail_reaction_timer();
  """

-- | An ordinary (non-sleep) process-manager timer, already due, distinguished
-- only by index. Used to build a drainable backlog.
plainTimerRequest :: Int -> TimerRequest
plainTimerRequest i =
  TimerRequest
    { traceContext = Nothing,
      timerId = TimerId (fromWords64 0xd7a10 (fromIntegral i)),
      processManagerName = "drain-pm",
      correlationId = "drain-" <> Text.pack (show i),
      fireAt = dueTimerTime,
      payload = object ["kind" Aeson..= ("drain-timeout" :: Text)]
    }

timerStatusAndErrorStmt :: Statement UUID (Maybe (Text, Maybe Text))
timerStatusAndErrorStmt =
  preparable
    """
    SELECT status, last_error
    FROM keiro.keiro_timers
    WHERE timer_id = $1
    """
    (E.param (E.nonNullable E.uuid))
    (D.rowMaybe ((,) <$> D.column (D.nonNullable D.text) <*> D.column (D.nullable D.text)))

-- | Read a timer's status and JSON payload by id (for the workflow-sleep tests).
sleepTimerStatusStmt :: Statement UUID (Maybe (Text, Value))
sleepTimerStatusStmt =
  preparable
    """
    SELECT status, payload
    FROM keiro.keiro_timers
    WHERE timer_id = $1
    """
    (E.param (E.nonNullable E.uuid))
    (D.rowMaybe ((,) <$> D.column (D.nonNullable D.text) <*> D.column (D.nonNullable D.jsonb)))

-- | Read a timer's fire time by id (for workflow-sleep re-arm tests).
sleepTimerFireAtStmt :: Statement UUID (Maybe UTCTime)
sleepTimerFireAtStmt =
  preparable
    """
    SELECT fire_at
    FROM keiro.keiro_timers
    WHERE timer_id = $1
    """
    (E.param (E.nonNullable E.uuid))
    (D.rowMaybe (D.column (D.nonNullable D.timestamptz)))

catalogInlineProjectionCatalog :: ProjectionCatalog
catalogInlineProjectionCatalog =
  ProjectionCatalog
    { sources =
        [ SourceDeclaration
            { sourceId = catalogInlineSourceId,
              sourceScope = CategorySource (CategoryName "counter"),
              codecFingerprint = "counter-codec-v1",
              claimSite = catalogClaimSite "test:catalog-inline-source"
            }
        ],
      targets =
        [ TargetDeclaration
            { targetId = catalogInlineTargetId,
              qualifiedTable = QualifiedTable "app" "catalog_inline_counter",
              resetPolicy = ClearBeforeReplay,
              dependsOn = [],
              claimSite = catalogClaimSite "test:catalog-inline-target"
            }
        ],
      rebuildGroups =
        [ RebuildGroupDeclaration
            { rebuildGroupId = catalogInlineGroupId,
              orderedTargets = [catalogInlineTargetId],
              verificationHooks = [],
              claimSite = catalogClaimSite "test:catalog-inline-group"
            }
        ],
      projectionRevisions =
        [ catalogInlineProjectionRevision catalogInlineRevisionV1Id 101,
          catalogInlineProjectionRevision catalogInlineRevisionV2Id 202
        ],
      externalReadContracts = [],
      subscriptions = [],
      dedupKeys = [],
      queryModels = [],
      projectionSets = [SomeProjectionSet catalogInlineProjectionSet]
    }

catalogInlineV1Catalog :: ProjectionCatalog
catalogInlineV1Catalog =
  catalogInlineProjectionCatalog
    { projectionRevisions =
        [catalogInlineProjectionRevision catalogInlineRevisionV1Id 101]
    }

catalogInlineProjectionRevision :: ProjectionRevisionId -> Int64 -> ProjectionRevision
catalogInlineProjectionRevision revisionId marker =
  ProjectionRevision
    { revisionId,
      rebuildGroup = catalogInlineGroupId,
      targetProvisioners =
        Map.singleton
          catalogInlineTargetId
          TargetProvisioner
            { provisionerId = "catalog-inline-provisioner-" <> projectionRevisionIdText revisionId,
              provisionerVersion = 1,
              schemaVersion = TargetSchemaVersion (projectionRevisionIdText revisionId),
              expectedShapeId = "catalog-inline-shape-" <> projectionRevisionIdText revisionId,
              provisionTarget = \_ -> pure (),
              validatorId = "catalog-inline-validator-" <> projectionRevisionIdText revisionId,
              validatorVersion = 1,
              validateTarget =
                Just
                  ( \_ ->
                      pure
                        ( Right
                            TargetSchemaEvidence
                              { relationOid = 1,
                                observedShapeFingerprint = "catalog-inline-observed",
                                observedPromotionObjects = [],
                                catalogSnapshot = "catalog-inline-snapshot"
                              }
                        )
                  ),
              promotionObjectNames = []
            },
      liveHandlers =
        [ RevisionLiveHandler
            ("catalog-inline-live-" <> projectionRevisionIdText revisionId)
            1
            (RevisionInlineDelivery catalogInlineProjectionId "catalog-inline-counter")
            [catalogInlineTargetId]
            (\physicalTargets _recorded -> insertCatalogInlineRevisionMarker physicalTargets marker)
        ],
      replayAdapters =
        [ RevisionReplayAdapter
            ("catalog-inline-replay-" <> projectionRevisionIdText revisionId)
            1
            [catalogInlineTargetId]
            (\_ _ -> pure (Right False))
        ],
      revisionVerifications = [],
      streamScopedReplays = [],
      claimSite = catalogClaimSite ("test:catalog-inline-revision:" <> projectionRevisionIdText revisionId)
    }

insertCatalogInlineRevisionMarker :: PhysicalTargets -> Int64 -> Tx.Transaction ()
insertCatalogInlineRevisionMarker physicalTargets marker =
  case resolvePhysicalTarget catalogInlineTargetId physicalTargets of
    Nothing -> error "catalog inline revision target was not resolved"
    Just table ->
      Tx.sql
        ( TE.encodeUtf8
            ( "INSERT INTO "
                <> qualifyTable (table ^. #schemaName) (table ^. #tableName)
                <> " (amount) VALUES ("
                <> Text.pack (show marker)
                <> ")"
            )
        )

catalogInlineProjectionSet :: ProjectionSet CounterEvent
catalogInlineProjectionSet = catalogInlineProjectionSetWith applyCatalogInlineCounter

catalogSlowInlineProjectionSet :: ProjectionSet CounterEvent
catalogSlowInlineProjectionSet = catalogInlineProjectionSetWith applySlowCatalogInlineCounter

catalogInlineProjectionSetWith :: (CounterEvent -> RecordedEvent -> Tx.Transaction ()) -> ProjectionSet CounterEvent
catalogInlineProjectionSetWith applyEvent =
  ProjectionSet
    { projectionSource = catalogInlineSourceId,
      projectionDefinitions =
        ProjectionDefinition
          { projectionId = catalogInlineProjectionId,
            rebuildGroup = catalogInlineGroupId,
            ownedTargets = catalogInlineTargetId :| [],
            replayPolicy = Replayable (replayAdapterFromCodec counterCodec applyCatalogInlineCounter),
            handlers =
              InlineHandler
                InlineProjection
                  { name = "catalog-inline-counter",
                    apply = applyEvent
                  }
                (catalogClaimSite "test:catalog-inline-handler")
                :| [],
            claimSite = catalogClaimSite "test:catalog-inline-projection"
          }
          :| [],
      claimSite = catalogClaimSite "test:catalog-inline-set"
    }

applyCatalogInlineCounter :: CounterEvent -> RecordedEvent -> Tx.Transaction ()
applyCatalogInlineCounter event _recorded =
  case event of
    CounterAdded amount -> Tx.statement (Prelude.fromIntegral amount) catalogInlineInsertStmt
    CounterAudited amount -> Tx.statement (Prelude.fromIntegral amount) catalogInlineInsertStmt

applySlowCatalogInlineCounter :: CounterEvent -> RecordedEvent -> Tx.Transaction ()
applySlowCatalogInlineCounter event recorded = do
  Tx.sql "SELECT pg_sleep(1)"
  applyCatalogInlineCounter event recorded

catalogInlineSourceId :: SourceId
catalogInlineSourceId = catalogIdentity mkSourceId "catalog-inline-source"

catalogInlineTargetId :: TargetId
catalogInlineTargetId = catalogIdentity mkTargetId "catalog-inline-target"

catalogInlineGroupId :: RebuildGroupId
catalogInlineGroupId = catalogIdentity mkRebuildGroupId "catalog-inline-group"

catalogInlineProjectionId :: ProjectionId
catalogInlineProjectionId = catalogIdentity mkProjectionId "catalog-inline-projection"

catalogInlineRevisionV1Id :: ProjectionRevisionId
catalogInlineRevisionV1Id = catalogIdentity mkProjectionRevisionId "catalog-inline-v1"

catalogInlineRevisionV2Id :: ProjectionRevisionId
catalogInlineRevisionV2Id = catalogIdentity mkProjectionRevisionId "catalog-inline-v2"

catalogInlineRunId :: Rebuild.RebuildRunId
catalogInlineRunId =
  case Rebuild.mkRebuildRunId "catalog-inline-run" of
    Left err -> error (Text.unpack err)
    Right value -> value

catalogClaimSite :: Text -> ClaimSite
catalogClaimSite = catalogIdentity mkClaimSite

catalogIdentity :: (Text -> Either CatalogIdentityError identity) -> Text -> identity
catalogIdentity constructor raw =
  case constructor raw of
    Left err -> error (show err)
    Right value -> value

expectValidatedCatalog :: ProjectionCatalog -> IO ValidatedProjectionCatalog
expectValidatedCatalog catalog =
  case validateProjectionCatalog catalog of
    Failure diagnostics ->
      expectationFailure ("catalog fixture failed validation: " <> show diagnostics)
        >> error "unreachable"
    Success validated -> pure validated

catalogInlineFixtureSql :: ByteString
catalogInlineFixtureSql =
  "CREATE SCHEMA app; CREATE TABLE app.catalog_inline_counter (amount bigint NOT NULL);"

seedCatalogInlineVersionedV1Sql :: ByteString
seedCatalogInlineVersionedV1Sql =
  """
  INSERT INTO keiro.keiro_projection_target_generations
    (generation_id, group_id, target_id, revision_id, schema_name, relation_name,
     relation_oid, schema_version, expected_shape_id, observed_shape_fingerprint,
     observed_catalog_snapshot, lifecycle, served_at)
  SELECT '10000000-0000-0000-0000-000000000001'::uuid,
         'catalog-inline-group', 'catalog-inline-target', 'catalog-inline-v1',
         'app', 'catalog_inline_counter', classes.oid::bigint, 'v1',
         'catalog-inline-shape-v1', 'catalog-inline-observed-v1',
         'catalog-inline-snapshot-v1', 'serving', now()
  FROM pg_catalog.pg_class AS classes
  JOIN pg_catalog.pg_namespace AS namespaces
    ON namespaces.oid = classes.relnamespace
  WHERE namespaces.nspname = 'app' AND classes.relname = 'catalog_inline_counter';

  UPDATE keiro.keiro_projection_rebuild_groups
  SET status = 'serving-versioned',
      serving_revision_id = 'catalog-inline-v1',
      reads_allowed = TRUE,
      writes_allowed = TRUE,
      updated_at = now()
  WHERE group_id = 'catalog-inline-group';

  CREATE TABLE app.catalog_inline_counter_v2 (amount bigint NOT NULL);
  """

promoteCatalogInlineV2Sql :: ByteString
promoteCatalogInlineV2Sql =
  """
  ALTER TABLE app.catalog_inline_counter RENAME TO catalog_inline_counter_retired_v1;
  ALTER TABLE app.catalog_inline_counter_v2 RENAME TO catalog_inline_counter;

  UPDATE keiro.keiro_projection_target_generations
  SET relation_name = 'catalog_inline_counter_retired_v1',
      lifecycle = 'retired',
      retired_at = now()
  WHERE generation_id = '10000000-0000-0000-0000-000000000001'::uuid;

  INSERT INTO keiro.keiro_projection_target_generations
    (generation_id, group_id, target_id, revision_id, schema_name, relation_name,
     relation_oid, schema_version, expected_shape_id, observed_shape_fingerprint,
     observed_catalog_snapshot, lifecycle, served_at)
  SELECT '20000000-0000-0000-0000-000000000002'::uuid,
         'catalog-inline-group', 'catalog-inline-target', 'catalog-inline-v2',
         'app', 'catalog_inline_counter', classes.oid::bigint, 'v2',
         'catalog-inline-shape-v2', 'catalog-inline-observed-v2',
         'catalog-inline-snapshot-v2', 'serving', now()
  FROM pg_catalog.pg_class AS classes
  JOIN pg_catalog.pg_namespace AS namespaces
    ON namespaces.oid = classes.relnamespace
  WHERE namespaces.nspname = 'app' AND classes.relname = 'catalog_inline_counter';

  UPDATE keiro.keiro_projection_rebuild_groups
  SET serving_revision_id = 'catalog-inline-v2',
      serving_epoch = serving_epoch + 1,
      updated_at = now()
  WHERE group_id = 'catalog-inline-group';
  """

catalogInlineInsertStmt :: Statement Int64 ()
catalogInlineInsertStmt =
  preparable
    "INSERT INTO app.catalog_inline_counter (amount) VALUES ($1)"
    (E.param (E.nonNullable E.int8))
    D.noResult

catalogInlineCountStmt :: Statement () Int64
catalogInlineCountStmt =
  preparable
    "SELECT count(*) FROM app.catalog_inline_counter"
    E.noParams
    (D.singleRow (D.column (D.nonNullable D.int8)))

catalogInlineAmountsStmt :: Statement () [Int64]
catalogInlineAmountsStmt =
  preparable
    "SELECT amount FROM app.catalog_inline_counter ORDER BY amount"
    E.noParams
    (D.rowList (D.column (D.nonNullable D.int8)))

recordedFrom :: EventData -> RecordedEvent
recordedFrom event =
  RecordedEvent
    { eventId = EventId sampleUuid,
      eventType = event ^. #eventType,
      streamVersion = StreamVersion 1,
      globalPosition = GlobalPosition 1,
      originalStreamId = StreamId 1,
      originalVersion = StreamVersion 1,
      payload = event ^. #payload,
      metadata = event ^. #metadata,
      causationId = Nothing,
      correlationId = Nothing,
      createdAt = UTCTime (ModifiedJulianDay 0) (secondsToDiffTime 0)
    }

recordedFromEventId :: EventId -> CounterEvent -> RecordedEvent
recordedFromEventId eventId event =
  case encodeForAppend counterCodec event of
    Right encoded -> recordedFrom encoded & #eventId .~ eventId
    Left err -> error ("test fixture failed to encode counter event: " <> show err)

appendCounterEventWithId :: Store.KirokuStore -> StreamName -> EventId -> CounterEvent -> IO ()
appendCounterEventWithId storeHandle streamName eventId event = do
  encoded <- shouldBeRight (encodeForAppend counterCodec event)
  outcome <-
    Store.runStoreIO storeHandle $
      Store.appendToStream streamName NoStream [encoded & #eventId ?~ eventId]
  case outcome of
    Right _ -> pure ()
    Left err -> expectationFailure ("failed to insert concurrent duplicate event: " <> show err)

appendCounterEvents :: Store.KirokuStore -> StreamName -> [CounterEvent] -> IO ()
appendCounterEvents storeHandle destinationStreamName events = do
  encoded <- traverse (shouldBeRight . encodeForAppend counterCodec) events
  outcome <-
    Store.runStoreIO storeHandle $
      Store.appendToStream destinationStreamName NoStream encoded
  case outcome of
    Right _ -> pure ()
    Left err -> expectationFailure ("failed to insert counter events: " <> show err)

-- Insert a real source event and drive Kiroku's acknowledgement bridge to park
-- it in kiroku.dead_letters. A second event lets the test observe that the
-- checkpoint advanced after the dead letter before stopping the subscription.
deadLetterCounterSource :: Store.KirokuStore -> SubscriptionName -> CounterEvent -> IO RecordedEvent
deadLetterCounterSource storeHandle subName sourceEvent = do
  appendCounterEvents
    storeHandle
    (StreamName "counter-replay-source")
    [sourceEvent, CounterAdded 0]
  let subConfig =
        ( KirokuSub.defaultSubscriptionConfig
            subName
            AllStreams
            (\_ -> pure KirokuSub.Continue)
        )
          { KirokuSub.retryPolicy = KirokuSub.RetryPolicy 1
          }
      pull label source = do
        result <- timeout 5_000_000 (Streamly.uncons source)
        case result of
          Just (Just itemAndRest) -> pure itemAndRest
          Just Nothing -> fail (label <> ": subscription ended early")
          Nothing -> fail (label <> ": timed out waiting for delivery")
  (stream0, cancelStream) <- subscriptionAckStream storeHandle subConfig (either (error . show) id (KirokuStream.mkStreamBufferSize 4))
  ( do
      (first, stream1) <- pull "source delivery" stream0
      atomically $
        putTMVar
          (ackReply first)
          (KirokuSub.Retry (KirokuSub.RetryDelay 0))
      (next, stream2) <- pull "event after source dead letter" stream1
      ackEvent next ^. #eventId `shouldNotBe` ackEvent first ^. #eventId
      atomically (putTMVar (ackReply next) KirokuSub.Stop)
      ended <- timeout 5_000_000 (Streamly.uncons stream2)
      case ended of
        Just Nothing -> pure ()
        Just (Just _) -> expectationFailure "replay fixture delivered after Stop"
        Nothing -> expectationFailure "replay fixture did not stop"
      pure (ackEvent first)
    )
    `finally` cancelStream

classifyProcessManagerReplay :: ProcessManagerResult managerTarget commandTarget -> ReplayResult
classifyProcessManagerReplay result =
  case result ^. #managerResult of
    PMStateDuplicate {}
      | Prelude.all commandIsDuplicate (result ^. #commandResults) -> ReplayedDuplicate
    _ -> ReplayedFresh
  where
    commandIsDuplicate = \case
      PMCommandDuplicate {} -> True
      _ -> False

processManagerReplayCounts :: Store.KirokuStore -> IO (Int, Int)
processManagerReplayCounts storeHandle = do
  Right managerEvents <-
    Store.runStoreIO storeHandle $
      Store.readStreamForward (StreamName "pm:counter-order-1") (StreamVersion 0) 10
  Right targetEvents <-
    Store.runStoreIO storeHandle $
      Store.readStreamForward (StreamName "counter-target-order-1") (StreamVersion 0) 10
  pure (Vector.length managerEvents, Vector.length targetEvents)

sampleUuid :: UUID
sampleUuid =
  case fromString "018f0f18-17aa-7000-8000-000000000001" of
    Just uuid -> uuid
    Nothing -> error "invalid test UUID"

sampleUuid2 :: UUID
sampleUuid2 =
  case fromString "018f0f18-17aa-7000-8000-000000000002" of
    Just uuid -> uuid
    Nothing -> error "invalid test UUID"

sampleUuid3 :: UUID
sampleUuid3 =
  case fromString "018f0f18-17aa-7000-8000-000000000003" of
    Just uuid -> uuid
    Nothing -> error "invalid test UUID"

shouldBeRight :: (HasCallStack, Show e) => Either e a -> IO a
shouldBeRight = \case
  Right value -> pure value
  Left err -> expectationFailure ("expected Right, got Left " <> show err) *> error "unreachable"

shouldBeRight_ :: (HasCallStack, Show e) => Either e a -> Expectation
shouldBeRight_ = \case
  Right _ -> pure ()
  Left err -> expectationFailure ("expected Right, got Left " <> show err)

shouldBeLeft :: (HasCallStack, Eq e, Show e) => Either e a -> e -> Expectation
shouldBeLeft actual expected =
  case actual of
    Left err -> err `shouldBe` expected
    Right _ -> expectationFailure ("expected Left " <> show expected <> ", got Right")

fromStringLiteral :: String -> Text
fromStringLiteral = Text.pack

snapshotVersionForStreamStmt :: Statement Text (Maybe StreamVersion)
snapshotVersionForStreamStmt =
  preparable
    """
    SELECT ks.stream_version
    FROM keiro.keiro_snapshots ks
    JOIN streams s ON s.stream_id = ks.stream_id
    WHERE s.stream_name = $1
    """
    (E.param (E.nonNullable E.text))
    (D.rowMaybe (StreamVersion <$> D.column (D.nonNullable D.int8)))

snapshotStateShapeForStreamStmt :: Statement Text (Maybe Text)
snapshotStateShapeForStreamStmt =
  preparable
    """
    SELECT ks.state_shape_hash
    FROM keiro.keiro_snapshots ks
    JOIN streams s ON s.stream_id = ks.stream_id
    WHERE s.stream_name = $1
    """
    (E.param (E.nonNullable E.text))
    (D.rowMaybe (D.column (D.nonNullable D.text)))

corruptSnapshotStateStmt :: Statement (Text, Value) ()
corruptSnapshotStateStmt =
  preparable
    """
    UPDATE keiro.keiro_snapshots ks
    SET state = $2
    FROM streams s
    WHERE s.stream_id = ks.stream_id
      AND s.stream_name = $1
    """
    ( contrazip2
        (E.param (E.nonNullable E.text))
        (E.param (E.nonNullable E.jsonb))
    )
    D.noResult

corruptSnapshotShapeStmt :: Statement (Text, Text) ()
corruptSnapshotShapeStmt =
  preparable
    """
    UPDATE keiro.keiro_snapshots ks
    SET regfile_shape_hash = $2
    FROM streams s
    WHERE s.stream_id = ks.stream_id
      AND s.stream_name = $1
    """
    ( contrazip2
        (E.param (E.nonNullable E.text))
        (E.param (E.nonNullable E.text))
    )
    D.noResult

counterReadModel :: ReadModel Text Int
counterReadModel =
  immediateReadModel
    (counterReadModelBlueprint (DurableQueryCursor "counter-read-model-sub") & #schema .~ "kiroku")

counterImmediateReadModel :: ReadModel Text Int
counterImmediateReadModel =
  immediateReadModel (counterReadModelBlueprint NoQueryCursor)

counterCursorReadModel :: ReadModel Text Int
counterCursorReadModel =
  immediateReadModel
    (counterReadModelBlueprint (DurableQueryCursor "counter-read-model-sub"))

counterReadModelBlueprint :: QueryCursorAuthority -> ReadModelBlueprint Text Int
counterReadModelBlueprint authority =
  ReadModelBlueprint
    { name = "counter-read-model",
      tableName = "counter_read_model",
      schema = "public",
      version = 1,
      shapeHash = "counter-read-model-v1",
      cursorAuthority = authority,
      query = \modelId -> Tx.statement modelId selectCounterReadModelStmt
    }

registerReadModelDefinition :: (Store :> es) => ReadModel q r -> Eff es ()
registerReadModelDefinition readModel =
  let blueprint = readModelBlueprint readModel
      table = QualifiedTable (blueprint ^. #schema) (blueprint ^. #tableName)
   in registerCatalogReadModel table readModel

registerCatalogReadModel :: (Store :> es) => QualifiedTable -> ReadModel q r -> Eff es ()
registerCatalogReadModel table readModel =
  case validateProjectionCatalog catalog of
    Failure failures -> error ("invalid test projection catalog: " <> show failures)
    Success validated -> do
      registered <- Rebuild.registerProjectionCatalog validated
      case registered of
        Left failure -> error ("test projection catalog registration failed: " <> show failure)
        Right _ -> pure ()
  where
    source = catalogIdentity mkSourceId "counter-test-source"
    group = catalogIdentity mkRebuildGroupId "counter-test-group"
    target = catalogIdentity mkTargetId "counter-test-target"
    claim = catalogClaimSite "test:read-model"
    applyNothing _ _ = pure ()
    projection =
      ProjectionDefinition
        { projectionId = catalogIdentity mkProjectionId "counter-test-owner",
          rebuildGroup = group,
          ownedTargets = target :| [],
          replayPolicy = Replayable (replayAdapterFromCodec counterCodec applyNothing),
          handlers = InlineHandler (InlineProjection "counter-test-inline" applyNothing) claim :| [],
          claimSite = claim
        }
    catalog =
      emptyProjectionCatalog
        { sources = [SourceDeclaration source (CategorySource (CategoryName "counter")) "counter-v1" claim],
          targets = [TargetDeclaration target table ClearBeforeReplay [] claim],
          rebuildGroups = [RebuildGroupDeclaration group [target] [] claim],
          queryModels =
            [ SomeQueryModelBinding
                (QueryModelBinding (catalogIdentity mkQueryModelId "counter-test-query") readModel group [target] claim)
            ],
          projectionSets = [SomeProjectionSet (ProjectionSet source (projection :| []) claim)]
        }

initializeRegisteredReadModel ::
  (Store :> es) =>
  ReadModel q r ->
  Tx.Transaction () ->
  Eff es ()
initializeRegisteredReadModel readModel initializeTable = do
  Store.runTransaction initializeTable
  registerReadModelDefinition readModel

counterInlineProjection :: InlineProjection CounterEvent
counterInlineProjection =
  InlineProjection
    { name = "counter-inline-projection",
      apply = \event recorded ->
        case event of
          CounterAdded amount ->
            Tx.statement
              ( "inline",
                Prelude.fromIntegral amount,
                globalPositionToInt (recorded ^. #globalPosition),
                Just (eventIdToUuid (recorded ^. #eventId)),
                metadataActor recorded
              )
              upsertCounterReadModelStmt
          CounterAudited {} -> pure ()
    }

counterAsyncProjection :: AsyncProjection
counterAsyncProjection =
  AsyncProjection
    { name = "counter-async-projection",
      readModelName = "counter-read-model",
      subscriptionName = "counter-read-model-sub",
      applyRecorded = \recorded ->
        case decodeRecorded counterCodec recorded of
          Right (CounterAdded amount) ->
            Tx.statement
              ( "async-idempotent",
                Prelude.fromIntegral amount,
                globalPositionToInt (recorded ^. #globalPosition),
                Just (eventIdToUuid (recorded ^. #eventId)),
                Nothing
              )
              upsertCounterReadModelStmt
          Right CounterAudited {} -> pure ()
          Left _ -> pure (),
      idempotencyKey = \recorded -> recorded ^. #eventId
    }

fastWaitOptions :: PositionWaitOptions
fastWaitOptions =
  PositionWaitOptions
    { target = Nothing,
      timeoutMicros = 50000,
      pollMicros = 5000
    }

initializeCounterReadModelTable :: Tx.Transaction ()
initializeCounterReadModelTable =
  Tx.sql
    """
    CREATE TABLE IF NOT EXISTS counter_read_model (
      model_id TEXT PRIMARY KEY,
      amount BIGINT NOT NULL,
      last_seen BIGINT NOT NULL,
      source_event_id UUID UNIQUE,
      actor TEXT
    )
    """

-- A read model whose data table lives in an application-configured schema
-- (@app_reads@), demonstrating EP-4's configurable projection schema. Its SQL is
-- fully qualified via 'placedTable'; Keiro's own metadata stays in @keiro@.
placedTable :: Text
placedTable = qualifyTable "app_reads" "placed_counter"

placedReadModel :: ReadModel Text Int
placedReadModel =
  immediateReadModel
    ReadModelBlueprint
      { name = "placed-counter-read-model",
        tableName = "placed_counter",
        schema = "app_reads",
        cursorAuthority = DurableQueryCursor "placed-counter-sub",
        version = 1,
        shapeHash = "placed-counter-v1",
        query = \modelId -> Tx.statement modelId selectPlacedStmt
      }

placedInlineProjection :: InlineProjection CounterEvent
placedInlineProjection =
  InlineProjection
    { name = "placed-inline-projection",
      apply = \event recorded ->
        case event of
          CounterAdded amount ->
            Tx.statement
              ( "placed",
                Prelude.fromIntegral amount,
                globalPositionToInt (recorded ^. #globalPosition)
              )
              upsertPlacedStmt
          CounterAudited {} -> pure ()
    }

initializePlacedTable :: Tx.Transaction ()
initializePlacedTable =
  Tx.sql $
    TE.encodeUtf8 $
      "CREATE TABLE IF NOT EXISTS "
        <> placedTable
        <> " (\n"
        <> "  model_id TEXT PRIMARY KEY,\n"
        <> "  amount BIGINT NOT NULL,\n"
        <> "  last_seen BIGINT NOT NULL\n"
        <> ")"

upsertPlacedStmt :: Statement (Text, Int64, Int64) ()
upsertPlacedStmt =
  preparable
    ( "INSERT INTO "
        <> placedTable
        <> " (model_id, amount, last_seen)\n"
        <> "VALUES ($1, $2, $3)\n"
        <> "ON CONFLICT (model_id) DO UPDATE\n"
        <> "  SET amount = EXCLUDED.amount, last_seen = EXCLUDED.last_seen"
    )
    ( contrazip3
        (E.param (E.nonNullable E.text))
        (E.param (E.nonNullable E.int8))
        (E.param (E.nonNullable E.int8))
    )
    D.noResult

selectPlacedStmt :: Statement Text Int
selectPlacedStmt =
  preparable
    ("SELECT COALESCE((SELECT amount FROM " <> placedTable <> " WHERE model_id = $1), 0)")
    (E.param (E.nonNullable E.text))
    (D.singleRow (Prelude.fromIntegral <$> D.column (D.nonNullable D.int8)))

-- Count matching base tables in a given schema; proves table placement.
pgTableCountStmt :: Statement (Text, Text) Int
pgTableCountStmt =
  preparable
    "SELECT count(*)::int FROM pg_tables WHERE schemaname = $1 AND tablename = $2"
    ( contrazip2
        (E.param (E.nonNullable E.text))
        (E.param (E.nonNullable E.text))
    )
    (D.singleRow (Prelude.fromIntegral <$> D.column (D.nonNullable D.int4)))

initializeProjectionDedupCounterTable :: Tx.Transaction ()
initializeProjectionDedupCounterTable =
  Tx.sql
    """
    CREATE TABLE IF NOT EXISTS projection_dedup_counter (
      id BOOLEAN PRIMARY KEY DEFAULT TRUE,
      amount BIGINT NOT NULL
    );

    INSERT INTO projection_dedup_counter (id, amount)
    VALUES (TRUE, 0)
    ON CONFLICT (id) DO NOTHING;
    """

upsertCounterReadModelStmt :: Statement (Text, Int64, Int64, Maybe UUID, Maybe Text) ()
upsertCounterReadModelStmt =
  preparable
    """
    INSERT INTO counter_read_model (model_id, amount, last_seen, source_event_id, actor)
    VALUES ($1, $2, $3, $4, $5)
    ON CONFLICT (source_event_id) DO NOTHING
    """
    ( contrazip5
        (E.param (E.nonNullable E.text))
        (E.param (E.nonNullable E.int8))
        (E.param (E.nonNullable E.int8))
        (E.param (E.nullable E.uuid))
        (E.param (E.nullable E.text))
    )
    D.noResult

incrementProjectionDedupCounterStmt :: Statement () ()
incrementProjectionDedupCounterStmt =
  preparable
    """
    UPDATE projection_dedup_counter
    SET amount = amount + 1
    WHERE id = TRUE
    """
    E.noParams
    D.noResult

selectProjectionDedupCounterStmt :: Statement () Int
selectProjectionDedupCounterStmt =
  preparable
    """
    SELECT amount
    FROM projection_dedup_counter
    WHERE id = TRUE
    """
    E.noParams
    (D.singleRow (Prelude.fromIntegral <$> D.column (D.nonNullable D.int8)))

projectionDedupCountStmt :: Statement Text Int64
projectionDedupCountStmt =
  preparable
    """
    SELECT count(*)
    FROM keiro.keiro_projection_dedup
    WHERE projection_name = $1
    """
    (E.param (E.nonNullable E.text))
    (D.singleRow (D.column (D.nonNullable D.int8)))

selectCounterMetaStmt :: Statement Text (Int64, Maybe Text, Maybe UUID)
selectCounterMetaStmt =
  preparable
    """
    SELECT amount, actor, source_event_id
    FROM counter_read_model
    WHERE model_id = $1
    """
    (E.param (E.nonNullable E.text))
    ( D.singleRow
        ( (,,)
            <$> D.column (D.nonNullable D.int8)
            <*> D.column (D.nullable D.text)
            <*> D.column (D.nullable D.uuid)
        )
    )

selectCounterReadModelStmt :: Statement Text Int
selectCounterReadModelStmt =
  preparable
    """
    SELECT COALESCE((SELECT amount FROM counter_read_model WHERE model_id = $1), 0)
    """
    (E.param (E.nonNullable E.text))
    (D.singleRow (Prelude.fromIntegral <$> D.column (D.nonNullable D.int8)))

upsertSubscriptionCursorStmt :: Statement (Text, Int64) ()
upsertSubscriptionCursorStmt =
  preparable
    """
    INSERT INTO subscriptions (subscription_name, target_kind, last_seen)
    VALUES ($1, 'all', $2)
    ON CONFLICT (subscription_name, consumer_group_member) DO UPDATE
      SET last_seen = EXCLUDED.last_seen,
          updated_at = now()
    """
    ( contrazip2
        (E.param (E.nonNullable E.text))
        (E.param (E.nonNullable E.int8))
    )
    D.noResult

upsertSubscriptionCursorMemberStmt :: Statement (Text, Int32, Int64) ()
upsertSubscriptionCursorMemberStmt =
  preparable
    """
    INSERT INTO subscriptions (subscription_name, target_kind, consumer_group_member, consumer_group_size, last_seen)
    VALUES ($1, 'all', $2, 2, $3)
    ON CONFLICT (subscription_name, consumer_group_member) DO UPDATE
      SET last_seen = EXCLUDED.last_seen,
          updated_at = now()
    """
    ( contrazip3
        (E.param (E.nonNullable E.text))
        (E.param (E.nonNullable E.int4))
        (E.param (E.nonNullable E.int8))
    )
    D.noResult

updateReadModelVersionStmt :: Statement (Text, Int64) ()
updateReadModelVersionStmt =
  preparable
    """
    UPDATE keiro.keiro_read_models
    SET version = $2
    WHERE name = $1
    """
    ( contrazip2
        (E.param (E.nonNullable E.text))
        (E.param (E.nonNullable E.int8))
    )
    D.noResult

updateReadModelStatusStmt :: Statement (Text, Text) ()
updateReadModelStatusStmt =
  preparable
    """
    UPDATE keiro.keiro_read_models
    SET status = $2
    WHERE name = $1
    """
    ( contrazip2
        (E.param (E.nonNullable E.text))
        (E.param (E.nonNullable E.text))
    )
    D.noResult

readModelXminStmt :: Statement Text Text
readModelXminStmt =
  preparable
    """
    SELECT xmin::text
    FROM keiro.keiro_read_models
    WHERE name = $1
    """
    (E.param (E.nonNullable E.text))
    (D.singleRow (D.column (D.nonNullable D.text)))

globalPositionToInt :: GlobalPosition -> Int64
globalPositionToInt (GlobalPosition value) = value

eventIdToUuid :: EventId -> UUID
eventIdToUuid (EventId value) = value

metadataActor :: RecordedEvent -> Maybe Text
metadataActor recorded = do
  Aeson.Object o <- recorded ^. #metadata
  Aeson.String s <- KeyMap.lookup "actor" o
  pure s

-- Router test fixtures: an effectful, data-dependent fan-out whose target set
-- is stored in a read-model table (router_targets) rather than computed purely.

newtype RouteGroup = RouteGroup Text
  deriving stock (Generic, Eq, Show)

testSelectionContract :: EmptySelectionPolicy -> SelectionFailurePolicy -> Natural -> IO RouterSelectionContract
testSelectionContract selectedEmptyPolicy selectedFailurePolicy limitValue = do
  recipientLimit <- shouldBeRight (mkRecipientLimit limitValue)
  selectionVersion <- shouldBeRight (mkSelectionVersion 1)
  pure
    RouterSelectionContract
      { identity = SelectionIdentity "router-test-selection",
        version = selectionVersion,
        fingerprint = SelectionFingerprint (Text.replicate 64 "a"),
        limit = recipientLimit,
        order = OrderByTargetStream,
        dedupe = DedupeByTargetStream,
        emptyPolicy = selectedEmptyPolicy,
        failurePolicy = selectedFailurePolicy,
        redeliveryPolicy = StableUnion,
        partialPolicy = RetainSuccesses
      }

-- | Maps a routing group to the list of target counter stream identifiers seeded
-- for it. The query is genuinely effectful: 'demoRouter' calls it via 'runQuery'.
routerTargetsReadModel :: ReadModel Text [Text]
routerTargetsReadModel =
  immediateReadModel
    ReadModelBlueprint
      { name = "router-targets-read-model",
        tableName = "router_targets",
        schema = "kiroku",
        cursorAuthority = DurableQueryCursor "router-targets-sub",
        version = 1,
        shapeHash = "router-targets-v1",
        query = \groupId -> Tx.statement groupId selectRouterTargetsStmt
      }

demoRouter ::
  (IOE :> es, Store :> es) =>
  Router
    RouteGroup
    (HsPred '[] CounterCommand)
    '[]
    CounterState
    CounterCommand
    CounterEvent
    es
demoRouter =
  Router
    { name = "demo-router",
      key = \(RouteGroup g) -> g,
      resolve = \(RouteGroup g) -> do
        result <- runQuery Nothing routerTargetsReadModel g
        pure $ case result of
          Right targetIds ->
            [ PMCommand {target = stream targetId, command = Add 1}
            | targetId <- targetIds
            ]
          Left _ -> [],
      targetEventStream = counterEventStream,
      targetProjections = const []
    }

selectionRouter ::
  RouterSelectionContract ->
  Eff es (Either RouterSelectionFailure [PMCommand CounterCommand]) ->
  DeclarativeRouter
    RouteGroup
    (HsPred '[] CounterCommand)
    '[]
    CounterState
    CounterCommand
    CounterEvent
    es
selectionRouter contract selection =
  DeclarativeRouter
    { name = "declarative-test-router",
      key = \(RouteGroup groupName) -> groupName,
      selectionContract = contract,
      select = const selection,
      targetEventStream = counterEventStream,
      targetProjections = const []
    }

unstableRouter ::
  (IOE :> es) =>
  IORef Int ->
  (Int -> [Text]) ->
  Router
    RouteGroup
    (HsPred '[] CounterCommand)
    '[]
    CounterState
    CounterCommand
    CounterEvent
    es
unstableRouter attemptsRef targetsFor =
  Router
    { name = "unstable-router",
      key = \(RouteGroup g) -> g,
      resolve = \_ -> do
        attempt <- liftIO (atomicModifyIORef' attemptsRef (\n -> (n + 1, n)))
        pure
          [ PMCommand {target = stream targetId, command = Add 1}
          | targetId <- targetsFor attempt
          ],
      targetEventStream = counterEventStream,
      targetProjections = const []
    }

isAppended :: PMCommandResult target -> Bool
isAppended = \case
  PMCommandAppended {} -> True
  _ -> False

isDuplicate :: PMCommandResult target -> Bool
isDuplicate = \case
  PMCommandDuplicate {} -> True
  _ -> False

isFailed :: PMCommandResult target -> Bool
isFailed = \case
  PMCommandFailed {} -> True
  _ -> False

initializeRouterTargetsTable :: Tx.Transaction ()
initializeRouterTargetsTable =
  Tx.sql
    """
    CREATE TABLE IF NOT EXISTS router_targets (
      group_id TEXT NOT NULL,
      target_id TEXT NOT NULL
    )
    """

insertRouterTargetStmt :: Statement (Text, Text) ()
insertRouterTargetStmt =
  preparable
    """
    INSERT INTO router_targets (group_id, target_id)
    VALUES ($1, $2)
    """
    ( contrazip2
        (E.param (E.nonNullable E.text))
        (E.param (E.nonNullable E.text))
    )
    D.noResult

selectRouterTargetsStmt :: Statement Text [Text]
selectRouterTargetsStmt =
  preparable
    """
    SELECT target_id
    FROM router_targets
    WHERE group_id = $1
    ORDER BY target_id
    """
    (E.param (E.nonNullable E.text))
    (D.rowList (D.column (D.nonNullable D.text)))

-- Router worker fixtures: an in-memory Shibuya adapter that records every
-- finalized AckDecision, plus a router whose dispatch always fails.

inMemoryAdapter ::
  (IOE :> es) =>
  IORef [AckDecision] ->
  [msg] ->
  Adapter es msg
inMemoryAdapter decisionsRef messages =
  Adapter
    { adapterName = "router-test-adapter",
      telemetry = defaultAdapterTelemetry,
      source = Streamly.fromList (fmap ingest messages),
      shutdown = pure ()
    }
  where
    ingest message =
      Ingested
        { envelope = routerTestEnvelope message,
          ack = AckHandle (\decision -> liftIO (modifyIORef' decisionsRef (<> [decision]))),
          lease = Nothing,
          deliveryStatus = pure DeliveryCurrent
        }

withAdapterCreation :: TraceCorrelation -> Maybe TraceContext -> Adapter es msg -> Adapter es msg
withAdapterCreation policy context adapter@Adapter {source = messages} =
  adapter
    { telemetry = defaultAdapterTelemetry {traceCorrelation = policy},
      source = fmap install messages
    }
  where
    install ingested@Ingested {envelope = env} =
      ingested {envelope = env & #traceContext .~ fmap headers context}
    headers context = [(TE.encodeUtf8 headerTraceParent, TE.encodeUtf8 (context ^. #traceparent))] <> maybe [] (\state -> [(TE.encodeUtf8 IntegrationEvent.headerTraceState, TE.encodeUtf8 state)]) (context ^. #tracestate)

routerTestEnvelope :: msg -> Envelope msg
routerTestEnvelope message =
  Envelope
    { messageId = "router-test-message",
      cursor = Nothing,
      partition = Nothing,
      enqueuedAt = Nothing,
      traceContext = Nothing,
      headers = Nothing,
      attempt = Nothing,
      attributes = mempty,
      payload = message
    }

-- | A target aggregate with no outgoing edges: every command is rejected
-- (CommandRejected), so a dispatch through it surfaces as PMCommandFailed,
-- driving the worker's AckHalt branch.
rejectingEventStreamDef :: CounterEventStream
rejectingEventStreamDef =
  counterEventStreamDef & #transducer .~ rejectingTransducer

rejectingEventStream :: ValidatedCounterEventStream
rejectingEventStream = mkEventStreamOrThrow "rejecting-counter" rejectingEventStreamDef

-- | Accept every Add command except amount 9, which exercises a worker that
-- dead-letters one rejected dispatch and then successfully processes the next.
rejectNineEventStream :: ValidatedCounterEventStream
rejectNineEventStream = mkEventStreamOrThrow "reject-nine-counter" rejectNineEventStreamDef

rejectNineEventStreamDef :: CounterEventStream
rejectNineEventStreamDef =
  counterEventStreamDef & #transducer .~ rejectNineTransducer

rejectNineTransducer :: SymTransducer (HsPred '[] CounterCommand) '[] CounterState CounterCommand CounterEvent
rejectNineTransducer =
  SymTransducer
    { edgesOut = \case
        Counting ->
          [ Edge
              { guard =
                  PAnd
                    (matchInCtor addCtor)
                    (PNot (inpCtor addCtor #amount .== Keiki.lit 9)),
                update = UKeep,
                output = [pack addCtor counterAddedCtor (inpCtor addCtor #amount *: oNil)],
                target = Counting,
                mode = Keiki.Live
              }
          ],
      initial = Counting,
      initialRegs = RNil,
      isFinal = \_ -> False
    }

rejectingTransducer :: SymTransducer (HsPred '[] CounterCommand) '[] CounterState CounterCommand CounterEvent
rejectingTransducer =
  SymTransducer
    { edgesOut = \case
        Counting -> [],
      initial = Counting,
      initialRegs = RNil,
      isFinal = \_ -> False
    }

failingRouter ::
  Router
    RouteGroup
    (HsPred '[] CounterCommand)
    '[]
    CounterState
    CounterCommand
    CounterEvent
    es
failingRouter =
  Router
    { name = "failing-router",
      key = \(RouteGroup g) -> g,
      resolve = \_ -> pure [PMCommand {target = stream "failing-target", command = Add 1}],
      targetEventStream = rejectingEventStream,
      targetProjections = const []
    }

-- Flatten exported counter/gauge points to (instrument name, value).
flattenScalarPoints :: [ResourceMetricsExport] -> [(Text, NumberValue)]
flattenScalarPoints rmes =
  [ (name, val)
  | rme <- rmes,
    scope <- Vector.toList (resourceMetricsScopes rme),
    export <- Vector.toList (scopeMetricsExports scope),
    (name, val) <- pointsOf export
  ]
  where
    pointsOf (MetricExportSum n _ _ _ _ _ _ pts) =
      [(n, sumDataPointValue p) | p <- Vector.toList pts]
    pointsOf (MetricExportGauge n _ _ _ _ pts) =
      [(n, gaugeDataPointValue p) | p <- Vector.toList pts]
    pointsOf _ = []

-- Flatten scalar points while retaining their bounded metric attributes.
flattenScalarPointsWithAttributes :: [ResourceMetricsExport] -> [(Text, NumberValue, Attributes)]
flattenScalarPointsWithAttributes rmes =
  [ point
  | rme <- rmes,
    scope <- Vector.toList (resourceMetricsScopes rme),
    export <- Vector.toList (scopeMetricsExports scope),
    point <- pointsOf export
  ]
  where
    pointsOf (MetricExportSum name _ _ _ _ _ _ points) =
      [ (name, sumDataPointValue point, sumDataPointAttributes point)
      | point <- Vector.toList points
      ]
    pointsOf (MetricExportGauge name _ _ _ _ points) =
      [ (name, gaugeDataPointValue point, gaugeDataPointAttributes point)
      | point <- Vector.toList points
      ]
    pointsOf _ = []

-- Flatten exported histogram points to (instrument name, count, sum).
flattenHistogramPoints :: [ResourceMetricsExport] -> [(Text, Word64, Double)]
flattenHistogramPoints rmes =
  [ (n, histogramDataPointCount p, histogramDataPointSum p)
  | rme <- rmes,
    scope <- Vector.toList (resourceMetricsScopes rme),
    export <- Vector.toList (scopeMetricsExports scope),
    MetricExportHistogram n _ _ _ _ pts <- [export],
    p <- Vector.toList pts
  ]

-- ===========================================================================
-- EP-51 sharded-subscription test helpers
-- ===========================================================================

-- A test sink the sharded handlers write to: one row per processed event,
-- idempotent on event_id (an at-least-once handler may redeliver during a
-- rebalance). worker_tag identifies which worker process handled it; stream_id
-- is the originating stream (the partition key kiroku hashes on).
createShardSinkSql :: ByteString
createShardSinkSql =
  "CREATE TABLE IF NOT EXISTS shard_sink \
  \(event_id uuid PRIMARY KEY, worker_tag int NOT NULL, stream_id bigint NOT NULL)"

-- Seed @nStreams@ category-@orders@ streams with @perStream@ events each
-- (upsert append, so it is safe to call twice in one test). Returns the total
-- number of events appended.
seedOrders :: Store.KirokuStore -> Int -> Int -> IO Int
seedOrders store nStreams perStream = do
  for_ [0 .. nStreams - 1] $ \i -> do
    let sname = StreamName ("orders-" <> Text.pack (show i))
        evs =
          [ EventData
              { eventId = Nothing,
                eventType = EventType "OrderPlaced",
                payload = object ["n" Aeson..= (j :: Int)],
                metadata = Nothing,
                causationId = Nothing,
                correlationId = Nothing
              }
          | j <- [0 .. perStream - 1]
          ]
    Right _ <- Store.runStoreIO store $ Store.appendToStream sname AnyVersion evs
    pure ()
  pure (nStreams * perStream)

-- A handler for worker @tag@: idempotently record (event_id, tag, stream_id).
sinkHandler :: Store.KirokuStore -> Int32 -> RecordedEvent -> IO ()
sinkHandler store tag ev =
  void $
    Store.runStoreIO store $
      Store.runTransaction $
        Tx.statement (eventUuid (ev ^. #eventId), tag, streamIdInt (ev ^. #originalStreamId)) insertShardSinkStmt
  where
    eventUuid (EventId u) = u
    streamIdInt (StreamId s) = s

insertShardSinkStmt :: Statement (UUID, Int32, Int64) ()
insertShardSinkStmt =
  preparable
    "INSERT INTO shard_sink (event_id, worker_tag, stream_id) VALUES ($1, $2, $3) ON CONFLICT (event_id) DO NOTHING"
    ( contrazip3
        (E.param (E.nonNullable E.uuid))
        (E.param (E.nonNullable E.int4))
        (E.param (E.nonNullable E.int8))
    )
    D.noResult

shardSinkCount :: Store.KirokuStore -> IO Int
shardSinkCount store =
  either (const 0) id
    <$> Store.runStoreIO store (Store.runTransaction (Tx.statement () countShardSinkStmt))

countShardSinkStmt :: Statement () Int
countShardSinkStmt =
  preparable
    "SELECT count(*) FROM shard_sink"
    E.noParams
    (D.singleRow (fromIntegral <$> D.column (D.nonNullable D.int8)))

shardDeadLetterDetails :: Store.KirokuStore -> Text -> IO (Int, Maybe Text, Maybe Int)
shardDeadLetterDetails store subscription =
  either (const (0, Nothing, Nothing)) id
    <$> Store.runStoreIO store (Store.runTransaction (Tx.statement subscription shardDeadLetterDetailsStmt))

shardDeadLetterDetailsStmt :: Statement Text (Int, Maybe Text, Maybe Int)
shardDeadLetterDetailsStmt =
  preparable
    "SELECT count(*)::bigint, max(reason_summary), max(attempt_count) \
    \FROM kiroku.dead_letters \
    \WHERE subscription_name = $1 AND consumer_group_member = 0"
    (E.param (E.nonNullable E.text))
    ( D.singleRow $
        (,,)
          <$> (fromIntegral <$> D.column (D.nonNullable D.int8))
          <*> D.column (D.nullable D.text)
          <*> (fmap fromIntegral <$> D.column (D.nullable D.int4))
    )

-- The largest number of distinct workers that processed any single stream. 1
-- means perfectly disjoint ownership (no stream split across workers).
maxWorkersPerStream :: Store.KirokuStore -> IO Int
maxWorkersPerStream store =
  either (const 0) id
    <$> Store.runStoreIO store (Store.runTransaction (Tx.statement () maxWorkersPerStreamStmt))

maxWorkersPerStreamStmt :: Statement () Int
maxWorkersPerStreamStmt =
  preparable
    "SELECT COALESCE(MAX(c), 0) FROM \
    \(SELECT count(DISTINCT worker_tag) AS c FROM shard_sink GROUP BY stream_id) s"
    E.noParams
    (D.singleRow (fromIntegral <$> D.column (D.nonNullable D.int8)))

-- How many distinct workers processed at least one event (proves the work
-- spread across the pool rather than monopolised by one worker).
distinctWorkers :: Store.KirokuStore -> IO Int
distinctWorkers store =
  either (const 0) id
    <$> Store.runStoreIO store (Store.runTransaction (Tx.statement () distinctWorkersStmt))

distinctWorkersStmt :: Statement () Int
distinctWorkersStmt =
  preparable
    "SELECT count(DISTINCT worker_tag) FROM shard_sink"
    E.noParams
    (D.singleRow (fromIntegral <$> D.column (D.nonNullable D.int8)))

-- Poll the sink count until it reaches @target@ or the timeout elapses.
waitUntilSinkCount :: Store.KirokuStore -> Int -> Int -> IO Bool
waitUntilSinkCount store target timeoutMicros = go (max 1 (timeoutMicros `div` step))
  where
    step = 100_000
    go :: Int -> IO Bool
    go 0 = (>= target) <$> shardSinkCount store
    go n = do
      c <- shardSinkCount store
      if c >= target
        then pure True
        else threadDelay step >> go (n - 1)

-- Poll until at least @target@ shard rows have a live owner. Tests use this to
-- join a second worker at a precise point in the one-bucket-per-pass ramp-up.
waitUntilOwnedShardCount :: Store.KirokuStore -> SubscriptionName -> Int -> Int -> IO Bool
waitUntilOwnedShardCount store sub target timeoutMicros = go (max 1 (timeoutMicros `div` step))
  where
    step = 50_000
    go 0 = hasTarget
    go n = do
      reached <- hasTarget
      if reached then pure True else threadDelay step >> go (n - 1)
    hasTarget = do
      rows <- either (const []) id <$> Store.runStoreIO store (Store.runTransaction (listShardOwnership sub))
      pure (length [() | (_, Just _, _) <- rows] >= target)

-- Poll the lease table until cooperative ownership has converged: every bucket
-- owned, at least @minWorkers@ distinct owners, and no owner holding more than
-- its fair share. This is the "balanced on the empty category" gate the
-- failover test waits on before seeding, so the drain runs under stable
-- membership.
waitShardsBalanced :: Store.KirokuStore -> SubscriptionName -> Int -> Int -> Int -> IO Bool
waitShardsBalanced store sub n minWorkers timeoutMicros = go (max 1 (timeoutMicros `div` step))
  where
    step = 200_000
    go :: Int -> IO Bool
    go 0 = isBalanced
    go k = do
      ok <- isBalanced
      if ok then pure True else threadDelay step >> go (k - 1)
    isBalanced :: IO Bool
    isBalanced = do
      rows <- either (const []) id <$> Store.runStoreIO store (Store.runTransaction (listShardOwnership sub))
      let owners = [w | (_, Just w, _) <- rows]
          distinct = length (nubOrd owners)
          perOwner = [length g | g <- groupByOwner owners]
          fairShare = (n + max 1 distinct - 1) `div` max 1 distinct
      pure (length rows == n && length owners == n && distinct >= minWorkers && all (<= fairShare) perOwner)
    groupByOwner ws = [filter (== w) ws | w <- nubOrd ws]
    nubOrd = Set.toList . Set.fromList

waitShardsUnowned :: Store.KirokuStore -> SubscriptionName -> Int -> Int -> IO Bool
waitShardsUnowned store sub n timeoutMicros = go (max 1 (timeoutMicros `div` step))
  where
    step = 100_000
    go 0 = isUnowned
    go k = do
      ok <- isUnowned
      if ok then pure True else threadDelay step >> go (k - 1)
    isUnowned = do
      rows <- either (const []) id <$> Store.runStoreIO store (Store.runTransaction (listShardOwnership sub))
      pure (length rows == n && all (\(_, owner, _) -> isNothing owner) rows)

workflowOwnedRowCounts :: (Store :> es) => Text -> Text -> Eff es (Int64, Int64, Int64, Int64, Int64, Int64)
workflowOwnedRowCounts name wid =
  Store.runTransaction (Tx.statement (wid, name) workflowOwnedRowCountsStmt)

workflowOwnedChildCount :: (Store :> es) => Text -> Text -> Eff es Int64
workflowOwnedChildCount name wid =
  Store.runTransaction (Tx.statement (wid, name, wid, name) workflowOwnedChildCountStmt)

workflowWakeAfter :: (Store :> es) => WorkflowName -> WorkflowId -> Eff es (Maybe UTCTime)
workflowWakeAfter name wid =
  Store.runTransaction (Tx.statement (Identity.unWorkflowId wid, Identity.unWorkflowName name) workflowWakeAfterStmt)

insertGcTimerStmt :: Statement (UUID, Text, Text, UTCTime, Value, Text) ()
insertGcTimerStmt =
  preparable
    """
    INSERT INTO keiro.keiro_timers
      (timer_id, process_manager_name, correlation_id, fire_at, payload, status)
    VALUES ($1, $2, $3, $4, $5, $6)
    """
    ( contrazip6
        (E.param (E.nonNullable E.uuid))
        (E.param (E.nonNullable E.text))
        (E.param (E.nonNullable E.text))
        (E.param (E.nonNullable E.timestamptz))
        (E.param (E.nonNullable E.jsonb))
        (E.param (E.nonNullable E.text))
    )
    D.noResult

-- | Write a terminal, GC-eligible instance row directly, with no journal
-- stream behind it. Used to plant a workflow whose deletion is guaranteed to
-- fail without having to make a real workflow misbehave.
insertTerminalGcInstanceStmt :: Statement (Text, Text) ()
insertTerminalGcInstanceStmt =
  preparable
    """
    INSERT INTO keiro.keiro_workflows
      (workflow_id, workflow_name, generation, status, completed_at)
    VALUES ($1, $2, 0, 'cancelled', now())
    """
    ( contrazip2
        (E.param (E.nonNullable E.text))
        (E.param (E.nonNullable E.text))
    )
    D.noResult

deleteGcStepsStmt :: Statement (Text, Text) ()
deleteGcStepsStmt =
  preparable
    """
    DELETE FROM keiro.keiro_workflow_steps
    WHERE workflow_id = $1 AND workflow_name = $2
    """
    ( contrazip2
        (E.param (E.nonNullable E.text))
        (E.param (E.nonNullable E.text))
    )
    D.noResult

-- | Instance rows covering every status the discovery predicate must classify:
-- a running instance, a suspended instance with no wake hint (parked on a wake
-- source), a suspended instance whose sleep is due, one whose sleep is still in
-- the future, and the three terminal statuses. Only the running row and the
-- due-sleep row have progress to make.
discoveryFixtureRows :: UTCTime -> [(Text, Text, Text, Maybe UTCTime)]
discoveryFixtureRows now =
  [ ("a-running", "discovery-index", "running", Nothing),
    ("b-suspended", "discovery-index", "suspended", Nothing),
    ("c-due-sleep", "discovery-index", "suspended", Just (addUTCTime (-60) now)),
    ("d-future-sleep", "discovery-index", "suspended", Just (addUTCTime 3600 now)),
    ("e-completed", "discovery-index", "completed", Nothing),
    ("f-cancelled", "discovery-index", "cancelled", Nothing),
    ("g-failed", "discovery-index", "failed", Nothing)
  ]

insertWorkflowInstanceStmt :: Statement (Text, Text, Text, Maybe UTCTime) ()
insertWorkflowInstanceStmt =
  preparable
    """
    INSERT INTO keiro.keiro_workflows
      (workflow_id, workflow_name, generation, status, wake_after)
    VALUES ($1, $2, 0, $3, $4)
    ON CONFLICT (workflow_id, workflow_name) DO NOTHING
    """
    ( contrazip4
        (E.param (E.nonNullable E.text))
        (E.param (E.nonNullable E.text))
        (E.param (E.nonNullable E.text))
        (E.param (E.nullable E.timestamptz))
    )
    D.noResult

-- | The discovery predicate as 'findUnfinishedWorkflowIdsStmt' states it, run
-- through EXPLAIN so a test can assert which index the planner picks. Kept
-- textually in step with that statement.
explainDiscoveryStmt :: Statement () [Text]
explainDiscoveryStmt =
  preparable
    """
    EXPLAIN (FORMAT TEXT)
    SELECT workflow_id, workflow_name
    FROM keiro.keiro_workflows
    WHERE status = 'running'
       OR (status = 'suspended' AND wake_after IS NOT NULL AND wake_after <= now())
    ORDER BY workflow_name, workflow_id
    """
    E.noParams
    (D.rowList (D.column (D.nonNullable D.text)))

deleteWorkflowInstanceStmt :: Statement (Text, Text) ()
deleteWorkflowInstanceStmt =
  preparable
    """
    DELETE FROM keiro.keiro_workflows
    WHERE workflow_id = $1 AND workflow_name = $2
    """
    ( contrazip2
        (E.param (E.nonNullable E.text))
        (E.param (E.nonNullable E.text))
    )
    D.noResult

workflowWakeAfterStmt :: Statement (Text, Text) (Maybe UTCTime)
workflowWakeAfterStmt =
  preparable
    """
    SELECT wake_after
    FROM keiro.keiro_workflows
    WHERE workflow_id = $1 AND workflow_name = $2
    """
    ( contrazip2
        (E.param (E.nonNullable E.text))
        (E.param (E.nonNullable E.text))
    )
    (maybe Nothing id <$> D.rowMaybe (D.column (D.nullable D.timestamptz)))

workflowOwnedRowCountsStmt :: Statement (Text, Text) (Int64, Int64, Int64, Int64, Int64, Int64)
workflowOwnedRowCountsStmt =
  preparable
    """
    SELECT
      (SELECT count(*) FROM keiro.keiro_workflows WHERE workflow_id = $1 AND workflow_name = $2),
      (SELECT count(*) FROM keiro.keiro_workflow_steps WHERE workflow_id = $1 AND workflow_name = $2),
      (SELECT count(*) FROM keiro.keiro_awakeables WHERE owner_workflow_id = $1 AND owner_workflow_name = $2),
      (SELECT count(*) FROM keiro.keiro_workflow_children
        WHERE (parent_id = $1 AND parent_name = $2) OR (child_id = $1 AND child_name = $2)),
      (SELECT count(*) FROM keiro.keiro_timers
        WHERE correlation_id = $1 AND process_manager_name = $2 AND payload->>'kind' = 'keiro.workflow.sleep'),
      (SELECT count(*)
         FROM keiro.keiro_snapshots s
         JOIN streams st ON st.stream_id = s.stream_id
        WHERE st.stream_name = 'wf:' || $2 || '-' || $1)
    """
    ( contrazip2
        (E.param (E.nonNullable E.text))
        (E.param (E.nonNullable E.text))
    )
    ( D.singleRow $
        (,,,,,)
          <$> D.column (D.nonNullable D.int8)
          <*> D.column (D.nonNullable D.int8)
          <*> D.column (D.nonNullable D.int8)
          <*> D.column (D.nonNullable D.int8)
          <*> D.column (D.nonNullable D.int8)
          <*> D.column (D.nonNullable D.int8)
    )

workflowOwnedChildCountStmt :: Statement (Text, Text, Text, Text) Int64
workflowOwnedChildCountStmt =
  preparable
    """
    SELECT count(*)
    FROM keiro.keiro_workflow_children
    WHERE (parent_id = $1 AND parent_name = $2)
       OR (child_id = $3 AND child_name = $4)
    """
    ( contrazip4
        (E.param (E.nonNullable E.text))
        (E.param (E.nonNullable E.text))
        (E.param (E.nonNullable E.text))
        (E.param (E.nonNullable E.text))
    )
    (D.singleRow (D.column (D.nonNullable D.int8)))

-- Test-only legacy fixture and complete persistence snapshot, including timestamps.
legacyDeadTimerReasonStmt :: Statement UUID ()
legacyDeadTimerReasonStmt =
  preparable
    "UPDATE keiro.keiro_timers SET last_error = NULL WHERE timer_id = $1"
    (E.param (E.nonNullable E.uuid))
    D.noResult

timerReadSnapshotStmt :: Statement () [Value]
timerReadSnapshotStmt =
  preparable
    "SELECT to_jsonb(t) FROM keiro.keiro_timers t ORDER BY timer_id"
    E.noParams
    (D.rowList (D.column (D.nonNullable D.jsonb)))

-- Test-only deterministic expiry; foreground consumer code uses public APIs.
expireTimerResumesTx :: Tx.Transaction ()
expireTimerResumesTx = Tx.sql "UPDATE keiro.keiro_timers SET resume_lease_until = clock_timestamp() - interval '1 second' WHERE resume_claim_token IS NOT NULL"

-- Both independent connections begin only after the common barrier opens.
-- Exceptions are transported to the test thread instead of stranding its wait.
timerRaceIO :: IO a -> IO b -> IO (a, b)
timerRaceIO first second = do
  start <- newEmptyMVar
  a <- newEmptyMVar
  b <- newEmptyMVar
  let capture :: IO x -> IO (Either SomeException x)
      capture = try
  _ <- forkIO $ capture (readMVar start >> first) >>= putMVar a
  _ <- forkIO $ capture (readMVar start >> second) >>= putMVar b
  putMVar start ()
  ar <- takeMVar a >>= either throwIO pure
  br <- takeMVar b >>= either throwIO pure
  pure (ar, br)

requireWorkflowName :: Text.Text -> Identity.WorkflowName
requireWorkflowName = either (error . show) (\checked -> checked) . Identity.mkWorkflowDefinitionName

requireWorkflowId :: Text.Text -> Identity.WorkflowId
requireWorkflowId = either (error . show) (\checked -> checked) . Identity.mkWorkflowId
