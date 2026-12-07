module Main
  ( main,
  )
where

import Control.Exception (bracket)
import Control.Lens ((&), (.~))
import Control.Monad (void, when)
import Data.Aeson qualified as Aeson
import Data.Foldable (traverse_)
import Data.Generics.Labels ()
import Data.IORef (IORef, atomicModifyIORef', newIORef, readIORef)
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Encoding qualified as TE
import Data.Time (UTCTime, addUTCTime)
import Data.Time.Clock (getCurrentTime)
import Data.Time.Format (defaultTimeLocale, formatTime)
import Data.UUID (UUID)
import Data.UUID.V5 qualified as UUID.V5
import Data.Vector qualified as Vector
import Effectful (Eff, IOE, UnliftStrategy (..), liftIO, raise, runEff, withEffToIO)
import Effectful.Error.Static (Error, runErrorNoCallStack)
import Hasql.Decoders qualified as D
import Hasql.Encoders qualified as E
import Hasql.Statement (Statement, preparable)
import Jitsurei
import Keiro
import Keiro.Connection (keiroConnectionSettings)
import Keiro.Integration.Event (IntegrationContentType (ApplicationJson), TraceContext (..))
import Keiro.Ops qualified as Ops
import Keiro.Outbox qualified as Outbox
import Keiro.ProcessManager (defaultWorkerOptions, runProcessManagerWorkerWith)
import Keiro.ProcessManager qualified as PM
import Keiro.Projection (ProjectionCommandOutcome (..), runCommandWithCatalogProjections)
import Keiro.ReadModel (runQuery)
import Keiro.Telemetry qualified as Telemetry
import Keiro.Timer qualified as Timer
import Keiro.Workflow
  ( WorkflowId,
    WorkflowJournalEvent (StepRecorded, WorkflowCompleted),
    WorkflowName,
    WorkflowOutcome (Completed, Suspended),
    findUnfinishedWorkflowIds,
    runWorkflowWith,
    unWorkflowId,
    workflowJournalCodec,
    workflowStreamName,
  )
import Keiro.Workflow qualified as Workflow
import Keiro.Workflow.Awakeable (AwakeableId, awakeableIdText, signalAwakeable)
import Keiro.Workflow.Resume (WorkflowRegistry, WorkflowResumeOptions, resumeWorkflowsOnce)
import Keiro.Workflow.Sleep (runWorkflowTimerWorker)
import Keiro.Workflow.Sleep qualified as Sleep
import Kiroku.Store qualified as Store
import Kiroku.Store.Effect qualified as StoreEffect
import Kiroku.Store.Effect.Resource qualified as StoreResource
import Kiroku.Store.Error (StoreError)
import Kiroku.Store.Types
  ( EventId (..),
    GlobalPosition (..),
    RecordedEvent (..),
    StreamId (..),
    StreamName (..),
    StreamVersion (..),
  )
import OpenTelemetry.Exporter.Handle.Metric (stdoutMetricExporter)
import OpenTelemetry.MeterProvider
  ( SdkMeterProviderOptions (..),
    createMeterProvider,
    defaultSdkMeterProviderOptions,
  )
import OpenTelemetry.Metric.Core (getMeter, shutdownMeterProvider)
import OpenTelemetry.Resource (emptyMaterializedResources)
import OpenTelemetry.Trace qualified as Trace
import Shibuya.Adapter (Adapter (..), AdapterTelemetry (traceCorrelation), TraceCorrelation (LinkOnly), defaultAdapterTelemetry)
import Shibuya.Core.AckHandle (AckHandle (..))
import Shibuya.Core.Ingested (DeliveryStatus (..), Ingested (..))
import Shibuya.Core.Types (Envelope (..), MessageId (..))
import Streamly.Data.Stream qualified as Streamly
import System.Environment (getArgs, lookupEnv, withArgs, withProgName)
import "hasql-transaction" Hasql.Transaction qualified as Tx

main :: IO ()
main = do
  args <- getArgs
  case args of
    ("ops" : opsArgs) ->
      withProgName "jitsurei-demo ops" (withArgs opsArgs (Ops.mainWithHooks (jitsureiOpsHooks Nothing)))
    _ -> withJitsureiMetrics (\metrics -> runDemo metrics args)

runDemo :: Maybe Telemetry.KeiroMetrics -> [String] -> IO ()
runDemo metrics args =
  case args of
    [] -> runFulfillmentDemo metrics
    ["fulfillment"] -> runFulfillmentDemo metrics
    ["snapshots"] -> runSnapshotsDemo metrics
    ["registers"] -> runRegistersDemo metrics
    ["escalation"] -> runEscalationDemo metrics
    ["paging"] -> runPagingDemo metrics
    ["agent-qual"] -> runAgentQualDemo metrics
    ["workflow"] -> runDurableWorkflowDemo metrics
    ["tracing"] -> runTraceCorrelationDemo
    ["all"] -> do
      runFulfillmentDemo metrics
      runSnapshotsDemo metrics
      runRegistersDemo metrics
      runPagingDemo metrics
      runEscalationDemo metrics
      runAgentQualDemo metrics
      runDurableWorkflowDemo metrics
    _ -> fail "usage: jitsurei-demo [fulfillment|snapshots|registers|paging|escalation|agent-qual|workflow|ops|all]"

runRegistersDemo :: Maybe Telemetry.KeiroMetrics -> IO ()
runRegistersDemo metrics = withJitsureiStore $ \store -> do
  aggregateId <- freshTextId "registers"
  result <-
    requireEither
      =<< requireEither
      =<< runJitsureiStore store (runCommand (commandOptions metrics) creditLimitEventStream (creditLimitStream aggregateId) (AdjustCredit (AdjustCreditData 25)))
  print result
  putStrLn ("[jitsurei:registers] aggregate id: " <> Text.unpack aggregateId)
  putStrLn ("[jitsurei:registers] stream: creditLimit-" <> Text.unpack aggregateId)
  putStrLn "[jitsurei:registers] balance=25 active=false at version 1; read URLs:"
  let base = "http://127.0.0.1:9092"
  putStrLn (base <> "/aggregate/show?name=credit-limit&id=" <> Text.unpack aggregateId)
  putStrLn (base <> "/aggregate/snapshot?name=credit-limit&id=" <> Text.unpack aggregateId)
  putStrLn (base <> "/snapshot/show?stream=creditLimit-" <> Text.unpack aggregateId)

-- | Give the whole executable one SDK meter provider and one instrument set.
-- The console exporter makes the short-lived demo self-observing; shutting the
-- provider down performs the final collection and flush.
withJitsureiMetrics :: (Maybe Telemetry.KeiroMetrics -> IO a) -> IO a
withJitsureiMetrics action =
  bracket setup cleanup (action . Just . snd)
  where
    setup = do
      exporter <- stdoutMetricExporter
      (provider, _environment) <-
        createMeterProvider
          emptyMaterializedResources
          defaultSdkMeterProviderOptions {metricExporter = Just exporter}
      meter <- getMeter provider Telemetry.keiroInstrumentationLibrary
      metrics <- Telemetry.newKeiroMetrics meter
      pure (provider, metrics)
    cleanup (provider, _metrics) =
      void (shutdownMeterProvider provider Nothing)

commandOptions :: Maybe Telemetry.KeiroMetrics -> RunCommandOptions
commandOptions metrics =
  defaultRunCommandOptions & #metrics .~ metrics

-- | One request across delayed boundaries. The outbox publisher uses a local
-- transport stub; the SDK exports the real framework spans to the configured
-- OTLP backend. Use a migrated disposable database for this demonstration.
runTraceCorrelationDemo :: IO ()
runTraceCorrelationDemo = Trace.withTracerProvider $ \provider -> do
  let tracer = Trace.makeTracer provider "jitsurei-durable-tracing" Trace.tracerOptions
  withJitsureiStore $ \store -> Trace.inSpan' tracer "jitsurei request" Trace.defaultSpanArguments $ \_ -> do
    orderId <- freshOrderId "trace"
    name <- either (fail . show) pure (Workflow.mkWorkflowDefinitionName "jitsurei-trace")
    wid <- either (fail . show) pure (workflowIdFor orderId)
    let options = defaultRunCommandOptions & #tracer .~ Just tracer
        workflowOptions = Workflow.defaultWorkflowRunOptions & #tracer .~ Just tracer
        flow = do
          _ <- Workflow.step (Workflow.StepName "origin") (pure (7 :: Int))
          _ <- Workflow.awaitStep (Workflow.StepName "sleep:ready") (pure ()) :: Eff (Workflow.Workflow : JitsureiEffects) Aeson.Value
          pure ()
    putStrLn ("[jitsurei:tracing] request " <> Text.unpack (orderIdText orderId))
    print =<< Telemetry.traceContextFromCurrentSpan
    requireEither =<< runJitsureiStore store initializeJitsureiTables
    first <- requireEither =<< runJitsureiStore store (runWorkflowWith workflowOptions name wid flow)
    when (first /= Suspended) (fail "trace workflow did not suspend")
    _ <- requireEither =<< requireEither =<< runJitsureiStore store (runCommand options orderEventStream (orderStream orderId) (PlaceOrder (PlaceOrderData orderId (Sku "TRACE-SKU") (Quantity 1))))
    _ <- requireEither =<< requireEither =<< runJitsureiStore store (runCommand options orderEventStream (orderStream orderId) (ApprovePayment (ApprovePaymentData orderId (PaymentRef "trace-payment"))))
    payment <- requirePaymentEvent =<< readEvents store ("order-" <> orderIdText orderId)
    now <- getCurrentTime
    let request = Timer.TimerRequest (Sleep.sleepTimerId name wid 0 "sleep:ready") "jitsurei-trace" (Workflow.unWorkflowId wid) now (Sleep.sleepTimerPayload 0 "sleep:ready") Nothing
        manager :: FulfillmentProcessManager
        manager =
          fulfillmentProcessManager
            & #handle
              .~ ( \event -> case fulfillmentProcessManager.handle event of
                     PM.ProcessManagerAction command commands _ -> PM.ProcessManagerAction command commands [request]
                 )
        base@Adapter {source = incoming} = processManagerAdapter payment (PaymentApproved (PaymentApprovedData orderId (PaymentRef "trace-payment")))
        creationHeaders = fmap (\ctx -> [("traceparent", TE.encodeUtf8 ctx.traceparent)] <> maybe [] (\state -> [("tracestate", TE.encodeUtf8 state)]) ctx.tracestate) (Telemetry.traceContextFromMetadata payment.metadata)
        adapter =
          base
            { telemetry = defaultAdapterTelemetry {traceCorrelation = LinkOnly},
              source = fmap (\ingested@Ingested {envelope = envelope} -> ingested {envelope = envelope {traceContext = creationHeaders}}) incoming
            }
    requireEither =<< runJitsureiStore store (runProcessManagerWorkerWith defaultWorkerOptions options manager adapter Just)
    packed <- requireLast "OrderPacked" =<< readEvents store ("order-" <> orderIdText orderId)
    -- Source-stream reads intentionally report global position zero. Producer
    -- cutover eligibility needs the event's durable $all coordinate.
    packedAtGlobalPosition <- requireEither =<< runJitsureiStore store (Store.getEvent packed.eventId)
    producerSource <- maybe (fail "packed event missing from global log") pure packedAtGlobalPosition
    let draft = Outbox.IntegrationEventDraft "jitsurei.traces" (Just (orderIdText orderId)) "OrderPacked" 1 ApplicationJson Nothing Nothing Nothing "{}" now Nothing Nothing Nothing Nothing
        -- A new producer in this fresh demo store; the immutable adoption point
        -- is before every source event. Never copy this cutoff onto an old producer.
        producer = Outbox.IntegrationProducer "jitsurei-trace-demo" "jitsurei" "trace" (Outbox.DeriveTraceAfter (GlobalPosition 0)) (\_ (_ :: ()) -> Nothing)
    print =<< requireEither =<< runJitsureiStore store (Store.runTransaction (Outbox.enqueueProducerEventTx producer producerSource 0 draft))
    print =<< requireEither =<< runJitsureiStore store (Outbox.publishClaimedOutbox (\rows -> pure [(row.outboxId, Outbox.PublishSucceeded) | row <- rows]) (Outbox.defaultPublishOptions & #tracer .~ Just tracer) Nothing)
    _ <- requireEither =<< runJitsureiStore store (Sleep.runWorkflowTimerWorkerWith (Timer.defaultTimerWorkerOptions & #tracer .~ Just tracer) Nothing now (const (pure Nothing)))
    resumed <- requireEither =<< runJitsureiStore store (runWorkflowWith workflowOptions name wid flow)
    when (resumed /= Completed ()) (fail "trace workflow did not complete")
    putStrLn "[jitsurei:tracing] command, process, dispatched command, send, timer and workflow spans exported"

runFulfillmentDemo :: Maybe Telemetry.KeiroMetrics -> IO ()
runFulfillmentDemo metrics = withJitsureiStore $ \store -> do
  orderId <- freshOrderId "demo"
  let options = commandOptions metrics
  putStrLn ("[jitsurei:fulfillment] running order fulfillment demo for " <> Text.unpack (orderIdText orderId))
  requireEither =<< runJitsureiStore store initializeJitsureiTables

  putStrLn "[jitsurei:fulfillment] appending PlaceOrder with the order-summary inline projection"
  placed <-
    requireProjectionCommand
      =<< requireEither
      =<< requireEither
      =<< runJitsureiStore
        store
        ( runCommandWithCatalogProjections
            options
            orderEventStream
            (orderStream orderId)
            ( PlaceOrder
                PlaceOrderData
                  { orderId = orderId,
                    sku = Sku "SKU-RED-MUG",
                    quantity = Quantity 3
                  }
            )
            jitsureiProjectionCatalog
            orderProjectionSet
        )
  print placed

  putStrLn "[jitsurei:fulfillment] appending ApprovePayment with the same projection"
  paid <-
    requireProjectionCommand
      =<< requireEither
      =<< requireEither
      =<< runJitsureiStore
        store
        ( runCommandWithCatalogProjections
            options
            orderEventStream
            (orderStream orderId)
            ( ApprovePayment
                ApprovePaymentData
                  { orderId = orderId,
                    paymentRef = PaymentRef "pay_demo"
                  }
            )
            jitsureiProjectionCatalog
            orderProjectionSet
        )
  print paid

  orderEventsBefore <- readEvents store ("order-" <> orderIdText orderId)
  putStrLn "[jitsurei:fulfillment] order stream after payment"
  printDecoded orderCodec orderEventsBefore

  summary <- requireEither =<< runJitsureiStore store (runQuery metrics orderSummaryReadModel (OrderSummaryQuery orderId))
  putStrLn "[jitsurei:fulfillment] jitsurei_order_summary row"
  print summary

  paymentRecorded <- requirePaymentEvent orderEventsBefore
  let paymentApproved =
        PaymentApproved
          PaymentApprovedData
            { orderId = orderId,
              paymentRef = PaymentRef "pay_demo"
            }
  putStrLn "[jitsurei:fulfillment] running fulfillment process-manager worker for PaymentApproved"
  requireEither
    =<< runJitsureiStore
      store
      ( runProcessManagerWorkerWith
          (defaultWorkerOptions & #metrics .~ metrics)
          options
          fulfillmentProcessManager
          (processManagerAdapter paymentRecorded paymentApproved)
          Just
      )
  putStrLn "[jitsurei:fulfillment] fulfillment process-manager worker drained one adapter message"

  orderEventsAfter <- readEvents store ("order-" <> orderIdText orderId)
  putStrLn "[jitsurei:fulfillment] order stream after process manager dispatch"
  printDecoded orderCodec orderEventsAfter

  fulfillmentEvents <- readEvents store ("fulfillment-" <> orderIdText orderId)
  putStrLn "[jitsurei:fulfillment] fulfillment process-manager stream"
  printDecoded fulfillmentCodec fulfillmentEvents

runSnapshotsDemo :: Maybe Telemetry.KeiroMetrics -> IO ()
runSnapshotsDemo metrics = withJitsureiStore $ \store -> do
  orderId <- freshOrderId "snapshot"
  let options = commandOptions metrics
  putStrLn ("[jitsurei:snapshots] running snapshot demo for " <> Text.unpack (orderIdText orderId))
  requireEither =<< runJitsureiStore store initializeJitsureiTables

  putStrLn "[jitsurei:snapshots] appending PlaceOrder through snapshotOrderEventStream"
  _ <-
    requireEither
      =<< requireEither
      =<< runJitsureiStore
        store
        ( runCommand
            options
            snapshotOrderEventStream
            (orderStream orderId)
            ( PlaceOrder
                PlaceOrderData
                  { orderId = orderId,
                    sku = Sku "SKU-SNAPSHOT",
                    quantity = Quantity 2
                  }
            )
        )

  putStrLn "[jitsurei:snapshots] appending ApprovePayment; Every 2 writes keiro_snapshots at stream version 2"
  _ <-
    requireEither
      =<< requireEither
      =<< runJitsureiStore
        store
        ( runCommand
            options
            snapshotOrderEventStream
            (orderStream orderId)
            ( ApprovePayment
                ApprovePaymentData
                  { orderId = orderId,
                    paymentRef = PaymentRef "pay_snapshot"
                  }
            )
        )

  orderEvents <- readEvents store ("order-" <> orderIdText orderId)
  putStrLn "[jitsurei:snapshots] order stream"
  printDecoded orderCodec orderEvents
  printSnapshotRows store orderId

runPagingDemo :: Maybe Telemetry.KeiroMetrics -> IO ()
runPagingDemo metrics = withJitsureiStore $ \store -> do
  runId <- freshTextId "paging"
  let options = commandOptions metrics
      service = Service ("checkout-" <> runId)
      incidentId = IncidentId ("inc-" <> runId)
      raised =
        IncidentRaisedData
          { incidentId = incidentId,
            service = service,
            severity = Sev1,
            raisedAt = stableRaisedAt
          }
      source = sourceEvent "IncidentRaised" ("paging:" <> incidentIdText incidentId) stableRaisedAt
  putStrLn ("[jitsurei:paging] seeding jitsurei_service_oncall for " <> Text.unpack (serviceText service))
  requireEither =<< runJitsureiStore store initializeJitsureiTables
  requireEither =<< runJitsureiStore store initializeOncallRoster
  requireEither
    =<< runJitsureiStore
      store
      ( Store.runTransaction do
          Tx.statement (serviceText service, "alice", 1) insertOncallStmt
          Tx.statement (serviceText service, "bob", 1) insertOncallStmt
          Tx.statement (serviceText service, "carol", 2) insertOncallStmt
      )
  roster <- requireEither =<< runJitsureiStore store (lookupOncallResponders service)
  putStrLn "[jitsurei:paging] resolved roster read-model rows"
  print roster

  putStrLn "[jitsurei:paging] routing IncidentRaised to page streams"
  routerResult <-
    requireEither
      =<< runJitsureiStore
        store
        (runRouterOnce options pagingRouter source raised)
  print routerResult
  traverse_
    ( \responderId -> do
        events <- readEvents store ("page-" <> incidentIdText incidentId <> "-" <> responderIdText responderId)
        putStrLn ("[jitsurei:paging] page stream for " <> Text.unpack (responderIdText responderId))
        printDecoded pageCodec events
    )
    [ResponderId "alice", ResponderId "bob", ResponderId "carol"]

runEscalationDemo :: Maybe Telemetry.KeiroMetrics -> IO ()
runEscalationDemo metrics = withJitsureiStore $ \store -> do
  runId <- freshTextId "esc"
  let options = commandOptions metrics
      incidentId = IncidentId ("inc-" <> runId)
      service = Service ("checkout-" <> runId)
      raisedAt = stableRaisedAt
      raisedData =
        RaiseIncidentData
          { incidentId = incidentId,
            service = service,
            severity = Sev1,
            raisedAt = raisedAt
          }
      raisedEvent =
        IncidentRaisedData
          { incidentId = incidentId,
            service = service,
            severity = Sev1,
            raisedAt = raisedAt
          }
      alice = ResponderId "alice"
  putStrLn ("[jitsurei:escalation] running incident escalation demo for " <> Text.unpack (incidentIdText incidentId))
  requireEither =<< runJitsureiStore store initializeJitsureiTables
  requireEither =<< runJitsureiStore store initializeOncallRoster
  requireEither
    =<< runJitsureiStore
      store
      ( Store.runTransaction do
          Tx.statement (serviceText service, responderIdText alice, 1) insertOncallStmt
          Tx.statement (serviceText service, "bob", 2) insertOncallStmt
      )

  putStrLn "[jitsurei:escalation] raising the incident aggregate"
  _ <-
    requireEither
      =<< requireEither
      =<< runJitsureiStore
        store
        (runCommand options incidentEventStream (incidentStream incidentId) (RaiseIncident raisedData))
  incidentEventsAfterRaise <- readEvents store ("incident-" <> incidentIdText incidentId)
  raisedRecorded <- requireLast "IncidentRaised" incidentEventsAfterRaise

  putStrLn "[jitsurei:escalation] running the paging router from the persisted IncidentRaised"
  pagingResult <-
    requireEither
      =<< runJitsureiStore
        store
        (runRouterOnce options pagingRouter raisedRecorded raisedEvent)
  print pagingResult

  putStrLn "[jitsurei:escalation] running EscalationProcess for IncidentRaised; this persists esc-* saga data and a timer"
  escalationRaised <-
    requireEither
      =<< requireEither
      =<< runJitsureiStore
        store
        (runEscalationOnce options raisedRecorded (IncidentReported raisedEvent))
  print escalationRaised
  printTimerRows store incidentId

  putStrLn "[jitsurei:escalation] acknowledging Alice's page and feeding PageAcknowledged to EscalationProcess"
  _ <-
    requireEither
      =<< requireEither
      =<< runJitsureiStore
        store
        (runCommand options pageEventStream (pageStream incidentId alice) (AcknowledgePage (AcknowledgePageData incidentId alice)))
  alicePageEvents <- readEvents store ("page-" <> incidentIdText incidentId <> "-" <> responderIdText alice)
  ackRecorded <- requireLast "PageAcknowledged" alicePageEvents
  escalationAcked <-
    requireEither
      =<< requireEither
      =<< runJitsureiStore
        store
        (runEscalationOnce options ackRecorded (ResponderAcked (PageAcknowledgedData incidentId alice)))
  print escalationAcked

  putStrLn "[jitsurei:escalation] firing the due timer after acknowledgement; the incident aggregate rejects escalation benignly"
  fired <-
    requireEither
      =<< runJitsureiStore
        store
        (runEscalationTimerWorker metrics options (addUTCTime 600 raisedAt))
  print fired

  incidentEvents <- readEvents store ("incident-" <> incidentIdText incidentId)
  putStrLn "[jitsurei:escalation] incident stream"
  printDecoded incidentCodec incidentEvents
  escalationEvents <- readEvents store ("esc-" <> incidentIdText incidentId)
  putStrLn "[jitsurei:escalation] escalation saga stream"
  printDecoded escalationCodec escalationEvents
  putStrLn "[jitsurei:escalation] Alice page stream"
  printDecoded pageCodec alicePageEvents
  bobPageEvents <- readEvents store ("page-" <> incidentIdText incidentId <> "-bob")
  putStrLn "[jitsurei:escalation] Bob page stream"
  printDecoded pageCodec bobPageEvents
  printTimerRows store incidentId

runAgentQualDemo :: Maybe Telemetry.KeiroMetrics -> IO ()
runAgentQualDemo metrics = withJitsureiStore $ \store -> do
  runId <- freshTextId "agent"
  let options = commandOptions metrics
      north = AreaId ("north-" <> runId)
      south = AreaId ("south-" <> runId)
      txn =
        Transaction
          { txnId = TxnId ("txn-" <> runId),
            areas = [north, south]
          }
      source = sourceEvent "TransactionSubmitted" ("agent-qual:" <> txnIdText txn.txnId) stableRaisedAt
  putStrLn "[jitsurei:agent-qual] seeding jitsurei_area_chapters"
  requireEither =<< runJitsureiStore store initializeJitsureiTables
  requireEither =<< runJitsureiStore store initializeAreaChapters
  requireEither
    =<< runJitsureiStore
      store
      ( Store.runTransaction do
          Tx.statement (areaIdText north, "m1", "c1") insertAreaChapterStmt
          Tx.statement (areaIdText north, "m2", "c2") insertAreaChapterStmt
          Tx.statement (areaIdText south, "m2", "c2") insertAreaChapterStmt
          Tx.statement (areaIdText south, "m3", "c3") insertAreaChapterStmt
      )
  northTargets <- requireEither =<< runJitsureiStore store (lookupAreaChapters north)
  southTargets <- requireEither =<< runJitsureiStore store (lookupAreaChapters south)
  putStrLn "[jitsurei:agent-qual] area read-model rows"
  print (northTargets, southTargets)

  putStrLn "[jitsurei:agent-qual] routing the transaction to de-duplicated chapter streams"
  routerResult <-
    requireEither
      =<< runJitsureiStore
        store
        (runRouterOnce options agentQualRouter source txn)
  print routerResult
  traverse_
    ( \(member, chapter) -> do
        let chapterStreamName = "chapter-" <> memberIdText member <> "-" <> chapterIdText chapter
        events <- readEvents store chapterStreamName
        putStrLn ("[jitsurei:agent-qual] " <> Text.unpack chapterStreamName)
        printDecoded chapterCodec events
    )
    [(MemberId "m1", ChapterId "c1"), (MemberId "m2", ChapterId "c2"), (MemberId "m3", ChapterId "c3")]

-- | A durable order-fulfillment workflow demo. It runs the workflow to its
-- first suspension, fires the cooling-off sleep timer, resumes it past the
-- sleep, signals the payment-webhook awakeable, drives the resume worker until
-- the parent and its ship-order child both complete, dumps both journals, and
-- finally re-opens the store and re-runs discovery to prove the completed
-- workflow lives in the journal — not in the process.
runDurableWorkflowDemo :: Maybe Telemetry.KeiroMetrics -> IO ()
runDurableWorkflowDemo metrics = do
  orderId <- freshOrderId "workflow"
  wfId <- either (fail . show) pure (workflowIdFor orderId)
  childWfId <- either (fail . show) pure (shipChildId orderId)
  publishedAwakeables <- newIORef []
  let runOptions = jitsureiWorkflowRunOptions metrics
      resumeOptions = jitsureiWorkflowResumeOptions metrics
      publishAwakeable = capturePaymentAwakeable publishedAwakeables
      registry = jitsureiWorkflowRegistryWith publishAwakeable
      workflow = orderFulfillmentWorkflow (raise . publishAwakeable) orderId
      idText = unWorkflowId wfId
      childIdText = unWorkflowId childWfId
      parentStream = workflowStreamNameText orderFulfillmentWorkflowName wfId
      childStream = workflowStreamNameText shipOrderWorkflowName childWfId
      expectedTracking = "TRK-" <> childIdText

  withJitsureiStore $ \store -> do
    putStrLn ("[jitsurei:workflow] running durable order-fulfillment workflow for " <> Text.unpack idText)
    requireEither =<< runJitsureiStore store initializeJitsureiTables

    -- 1) First run: reserve inventory runs, the cooling-off sleep arms, the
    --    run suspends.
    putStrLn "[jitsurei:workflow] first run: invoking the workflow"
    outcome1 <-
      requireEither
        =<< runJitsureiStore store (runWorkflowWith runOptions orderFulfillmentWorkflowName wfId workflow)
    putStrLn ("[jitsurei:workflow] first run outcome: " <> show outcome1 <> " (armed the cooling-off sleep)")
    when (outcome1 /= Suspended) $
      fail ("expected first workflow run to suspend, got " <> show outcome1)

    -- 2) Fire the durable sleep timer (advance the clock well past the delay).
    putStrLn "[jitsurei:workflow] firing the cooling-off sleep timer"
    fireSleepTimerUntilJournaled metrics store parentStream

    -- 3) Resume pass 1: replays reserve-inventory + sleep:cooling-off, arms
    --    the payment-webhook awakeable, and parks again.
    summary1 <-
      requireEither
        =<< runJitsureiStore store (resumeWorkflowsOnce resumeOptions registry)
    putStrLn ("[jitsurei:workflow] resume pass 1: " <> show summary1)
    putStrLn "  (replayed reserve-inventory + sleep:cooling-off, parked on the payment-webhook awakeable)"

    awakeableId <- requireSinglePublishedAwakeable publishedAwakeables

    -- 4) Signal the awakeable (simulate the payment webhook callback).
    putStrLn "[jitsurei:workflow] signalling the payment-webhook awakeable (simulated webhook)"
    signalled <-
      requireEither
        =<< runJitsureiStore
          store
          (signalAwakeable awakeableId (PaymentConfirmation "pay_demo" 4200))
    putStrLn ("  signalAwakeable payment-webhook -> " <> show signalled)
    when (not signalled) $
      fail "signalAwakeable returned False for the published payment-webhook id"

    -- 5) Drive the resume worker until both the parent and its child finish.
    driveResumeUntilDone resumeOptions registry store [idText, childIdText] 2

    -- 6) Read the final outcome by replaying the now-complete journal.
    finalOutcome <-
      requireEither
        =<< runJitsureiStore store (runWorkflowWith runOptions orderFulfillmentWorkflowName wfId workflow)
    putStrLn ("[jitsurei:workflow] final outcome: " <> show finalOutcome)
    case finalOutcome of
      Completed tracking | tracking == expectedTracking -> pure ()
      _ ->
        fail
          ( "expected completed workflow with tracking "
              <> Text.unpack expectedTracking
              <> ", got "
              <> show finalOutcome
          )

    publishedAfterReplay <- readIORef publishedAwakeables
    when (publishedAfterReplay /= [awakeableId]) $
      fail ("payment awakeable publication changed after replay: " <> show publishedAfterReplay)

    -- 7) Dump both journals.
    parentJournal <- readEvents store parentStream
    putStrLn ("[jitsurei:workflow] order-fulfillment journal (" <> Text.unpack parentStream <> ")")
    printDecoded workflowJournalCodec parentJournal
    childJournal <- readEvents store childStream
    putStrLn ("[jitsurei:workflow] ship-order child journal (" <> Text.unpack childStream <> ")")
    printDecoded workflowJournalCodec childJournal
    when (not (journalEventsHaveCompletion parentJournal)) $
      fail "order-fulfillment journal has no WorkflowCompleted event"
    when (not (journalEventsHaveCompletion childJournal)) $
      fail "ship-order child journal has no WorkflowCompleted event"

  -- 8) Simulated restart: a fresh store connection (a new "process") re-runs
  --    the resume worker's discovery and finds nothing to do for our workflow,
  --    proving the completed state lives in the journal, not in the process.
  putStrLn "[jitsurei:workflow] --- simulated restart: re-opening the store ---"
  withJitsureiStore $ \store -> do
    remaining <- ourUnfinishedWorkflows store [idText, childIdText]
    when (not (null remaining)) $
      fail ("restart found unfinished parent/child workflows: " <> show remaining)
    parentJournal <- readEvents store parentStream
    when (not (journalEventsHaveCompletion parentJournal)) $
      fail "restart found no WorkflowCompleted event in the parent journal"
    putStrLn ("  restart: resume worker discovery found no unfinished work for order-fulfillment-" <> Text.unpack idText)
    putStrLn "[jitsurei:workflow] durability proven: completed workflow journal survived restart"

-- | Capture ids handed to an external callback system. Insertion is an
-- idempotent upsert keyed by the opaque id: a retry of the publication action
-- leaves one entry, while publication of a different allocation stays visible
-- and makes 'requireSinglePublishedAwakeable' fail closed.
capturePaymentAwakeable :: IORef [AwakeableId] -> PublishPaymentAwakeable JitsureiEffects
capturePaymentAwakeable sink awakeableId = do
  inserted <-
    liftIO $
      atomicModifyIORef' sink $ \published ->
        if awakeableId `elem` published
          then (published, False)
          else (published <> [awakeableId], True)
  when inserted $
    liftIO $
      putStrLn
        ( "  published payment-webhook awakeable id: "
            <> Text.unpack (awakeableIdText awakeableId)
        )

requireSinglePublishedAwakeable :: IORef [AwakeableId] -> IO AwakeableId
requireSinglePublishedAwakeable sink =
  readIORef sink >>= \case
    [awakeableId] -> pure awakeableId
    [] -> fail "resume pass did not publish a payment-webhook awakeable id"
    awakeableIds ->
      fail
        ( "resume pass published more than one payment-webhook awakeable id: "
            <> show awakeableIds
        )

-- | The journal stream name for a workflow instance, as the 'Text' 'readEvents'
-- expects (unwrapping the 'StreamName' 'workflowStreamName' returns).
workflowStreamNameText :: WorkflowName -> WorkflowId -> Text
workflowStreamNameText name wid =
  let StreamName s = workflowStreamName name wid in s

-- | Unfinished workflows (per 'findUnfinishedWorkflowIds') whose id is one of
-- ours this run — the parent and the ship-order child carry distinct ids.
ourUnfinishedWorkflows :: JitsureiStore -> [Text] -> IO [(Text, Text)]
ourUnfinishedWorkflows store ourIds = do
  now <- getCurrentTime
  pairs <- requireEither =<< runJitsureiStore store (findUnfinishedWorkflowIds now)
  pure [pair | pair@(wid, _) <- pairs, wid `elem` ourIds]

-- | Fire workflow-sleep timers (with a clock well past the delay) until the
-- @sleep:cooling-off@ completion appears in the journal, bounded so a stray
-- non-sleep timer cannot hang the demo.
fireSleepTimerUntilJournaled :: Maybe Telemetry.KeiroMetrics -> JitsureiStore -> Text -> IO ()
fireSleepTimerUntilJournaled metrics store parentStream = do
  fireTime <- addUTCTime 3600 <$> getCurrentTime
  let loop :: Int -> IO ()
      loop n
        | n > 10 = fail "sleep:cooling-off was not journaled after 10 timer passes"
        | otherwise = do
            done <- journalHasStep store parentStream "sleep:cooling-off"
            if done
              then putStrLn "  timer worker fired sleep:cooling-off -> journal"
              else do
                _ <-
                  requireEither
                    =<< runJitsureiStore store (runWorkflowTimerWorker metrics fireTime (\_ -> pure Nothing))
                loop (n + 1)
  loop 0

-- | Run the resume worker until no workflow of ours remains unfinished, bounded
-- so a non-converging journal cannot hang the demo. Prints each pass's summary.
driveResumeUntilDone :: WorkflowResumeOptions -> WorkflowRegistry JitsureiEffects -> JitsureiStore -> [Text] -> Int -> IO ()
driveResumeUntilDone options registry store ourIds = go
  where
    go :: Int -> IO ()
    go passNo
      | passNo > 7 = fail "reached the resume-pass bound (7) without completing"
      | otherwise = do
          remaining <- ourUnfinishedWorkflows store ourIds
          if null remaining
            then pure ()
            else do
              summary <-
                requireEither
                  =<< runJitsureiStore store (resumeWorkflowsOnce options registry)
              putStrLn ("[jitsurei:workflow] resume pass " <> show passNo <> ": " <> show summary)
              go (passNo + 1)

-- | Whether a workflow journal already records a 'StepRecorded' for @target@.
journalHasStep :: JitsureiStore -> Text -> Text -> IO Bool
journalHasStep store journalStream target = do
  events <- readEvents store journalStream
  let decoded = [event | Right event <- decodeRecorded workflowJournalCodec <$> events]
  pure (any matchesTarget decoded)
  where
    matchesTarget = \case
      StepRecorded name _ _ -> name == target
      _ -> False

-- | Whether decoded workflow journal events contain the terminal marker.
journalEventsHaveCompletion :: [RecordedEvent] -> Bool
journalEventsHaveCompletion events =
  any isCompleted [event | Right event <- decodeRecorded workflowJournalCodec <$> events]
  where
    isCompleted = \case
      WorkflowCompleted _ -> True
      _ -> False

type JitsureiEffects =
  '[StoreEffect.Store, Error StoreError, StoreResource.KirokuStoreResource, IOE]

newtype JitsureiStore
  = JitsureiStore
      (forall a. Eff JitsureiEffects a -> IO (Either StoreError a))

runJitsureiStore ::
  JitsureiStore ->
  Eff JitsureiEffects a ->
  IO (Either StoreError a)
runJitsureiStore (JitsureiStore runner) = runner

withJitsureiStore :: (JitsureiStore -> IO ()) -> IO ()
withJitsureiStore action = do
  connString <- getConnectionString
  putStrLn ("[jitsurei] connecting to " <> Text.unpack connString)
  runEff $
    StoreResource.withKirokuStore (keiroConnectionSettings connString jitsureiProjectionSchema) $
      withEffToIO SeqUnlift \unlift ->
        action
          ( JitsureiStore
              (unlift . runErrorNoCallStack . StoreEffect.runStoreResource)
          )

getConnectionString :: IO Text
getConnectionString = do
  configured <- lookupEnv "PG_CONNECTION_STRING"
  case configured of
    Just value -> pure (Text.pack value)
    Nothing -> pure "host=db dbname=jitsurei"

freshOrderId :: Text -> IO OrderId
freshOrderId prefix = OrderId <$> freshTextId prefix

freshTextId :: Text -> IO Text
freshTextId prefix = do
  now <- getCurrentTime
  pure (prefix <> "-" <> Text.pack (formatTime defaultTimeLocale "%Y%m%d%H%M%S%q" now))

processManagerAdapter :: RecordedEvent -> OrderEvent -> Adapter es (RecordedEvent, OrderEvent)
processManagerAdapter recorded event =
  Adapter
    { adapterName = "jitsurei-fulfillment-demo",
      telemetry = defaultAdapterTelemetry,
      source =
        Streamly.fromList
          [ Ingested
              { envelope =
                  Envelope
                    { messageId = MessageId "jitsurei-payment-approved",
                      cursor = Nothing,
                      partition = Nothing,
                      enqueuedAt = Nothing,
                      traceContext = Nothing,
                      headers = Nothing,
                      attempt = Nothing,
                      attributes = mempty,
                      payload = (recorded, event)
                    },
                ack = AckHandle (\_ -> pure ()),
                lease = Nothing,
                deliveryStatus = pure DeliveryCurrent
              }
          ],
      shutdown = pure ()
    }

readEvents :: JitsureiStore -> Text -> IO [RecordedEvent]
readEvents store targetStreamName = do
  events <-
    requireEither
      =<< runJitsureiStore
        store
        (Store.readStreamForward (StreamName targetStreamName) (StreamVersion 0) 100)
  pure (Vector.toList events)

requirePaymentEvent :: [RecordedEvent] -> IO RecordedEvent
requirePaymentEvent events =
  case filter isPaymentApproved events of
    payment : _ -> pure payment
    [] -> fail "PaymentApproved was not found in the order stream"
  where
    isPaymentApproved recorded =
      case decodeRecorded orderCodec recorded of
        Right PaymentApproved {} -> True
        _ -> False

requireLast :: Text -> [RecordedEvent] -> IO RecordedEvent
requireLast label events =
  case reverse events of
    event : _ -> pure event
    [] -> fail (Text.unpack label <> " stream was empty")

printDecoded :: (Show event) => Codec event -> [RecordedEvent] -> IO ()
printDecoded codec events =
  traverse_ printOne events
  where
    printOne recorded =
      case decodeRecorded codec recorded of
        Left err -> putStrLn ("  decode failed: " <> show err)
        Right event ->
          putStrLn
            ( "  "
                <> show recorded.streamVersion
                <> " "
                <> show recorded.globalPosition
                <> " "
                <> show event
            )

printTimerRows :: JitsureiStore -> IncidentId -> IO ()
printTimerRows store incidentId = do
  rows <-
    requireEither
      =<< runJitsureiStore
        store
        (Store.runTransaction (Tx.statement (incidentIdText incidentId) selectTimerRowsStmt))
  putStrLn "[jitsurei:escalation] keiro_timers rows for incident"
  traverse_ print rows

printSnapshotRows :: JitsureiStore -> OrderId -> IO ()
printSnapshotRows store orderId = do
  rows <-
    requireEither
      =<< runJitsureiStore
        store
        (Store.runTransaction (Tx.statement ("order-" <> orderIdText orderId) selectSnapshotRowsStmt))
  putStrLn "[jitsurei:snapshots] keiro_snapshots rows for order stream"
  traverse_ print rows

data TimerView = TimerView
  { processManagerName :: !Text,
    correlationId :: !Text,
    status :: !Text,
    attempts :: !Int,
    fired :: !Bool
  }
  deriving stock (Show)

data SnapshotView = SnapshotView
  { streamName :: !Text,
    streamVersion :: !StreamVersion,
    state :: !Aeson.Value,
    stateCodecVersion :: !Int,
    regfileShapeHash :: !Text
  }
  deriving stock (Show)

selectTimerRowsStmt :: Statement Text [TimerView]
selectTimerRowsStmt =
  preparable
    """
    SELECT process_manager_name, correlation_id, status, attempts, fired_event_id IS NOT NULL
    FROM keiro.keiro_timers
    WHERE correlation_id = $1
    ORDER BY fire_at, timer_id
    """
    (E.param (E.nonNullable E.text))
    ( D.rowList
        ( TimerView
            <$> D.column (D.nonNullable D.text)
            <*> D.column (D.nonNullable D.text)
            <*> D.column (D.nonNullable D.text)
            <*> (fromIntegral <$> D.column (D.nonNullable D.int8))
            <*> D.column (D.nonNullable D.bool)
        )
    )

selectSnapshotRowsStmt :: Statement Text [SnapshotView]
selectSnapshotRowsStmt =
  preparable
    """
    SELECT s.stream_name, ks.stream_version, ks.state, ks.state_codec_version, ks.regfile_shape_hash
    FROM keiro.keiro_snapshots ks
    JOIN streams s ON s.stream_id = ks.stream_id
    WHERE s.stream_name = $1
    ORDER BY ks.stream_version DESC
    """
    (E.param (E.nonNullable E.text))
    ( D.rowList
        ( SnapshotView
            <$> D.column (D.nonNullable D.text)
            <*> (StreamVersion <$> D.column (D.nonNullable D.int8))
            <*> D.column (D.nonNullable D.jsonb)
            <*> (fromIntegral <$> D.column (D.nonNullable D.int8))
            <*> D.column (D.nonNullable D.text)
        )
    )

sourceEvent :: Text -> Text -> UTCTime -> RecordedEvent
sourceEvent eventType seed createdAt =
  RecordedEvent
    { eventId = EventId (namedUuid ("jitsurei-source:" <> eventType <> ":" <> seed)),
      eventType = EventType eventType,
      streamVersion = StreamVersion 1,
      globalPosition = GlobalPosition 1,
      originalStreamId = StreamId 1,
      originalVersion = StreamVersion 1,
      payload = Aeson.Null,
      metadata = Nothing,
      causationId = Nothing,
      correlationId = Nothing,
      createdAt = createdAt
    }

stableRaisedAt :: UTCTime
stableRaisedAt = read "2026-05-23 12:00:00 UTC"

namedUuid :: Text -> UUID
namedUuid value =
  UUID.V5.generateNamed UUID.V5.namespaceURL (fmap (fromIntegral . fromEnum) (Text.unpack value))

requireEither :: (Show err) => Either err a -> IO a
requireEither = \case
  Left err -> fail (show err)
  Right value -> pure value

requireProjectionCommand :: ProjectionCommandOutcome target -> IO (CommandResult target)
requireProjectionCommand = \case
  ProjectionCommandApplied result -> pure result
  outcome -> fail (show outcome)
