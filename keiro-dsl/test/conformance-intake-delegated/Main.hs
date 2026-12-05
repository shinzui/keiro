module Main (main) where

import Control.Monad (unless)
import Data.Text (Text)
import Data.Time (UTCTime (..), fromGregorian)
import Effectful (runEff)
import Generated.HospitalCapacity.HospitalPublisher.Publisher (publisherBackoff, publisherMaxAttempts, publisherOrdering)
import Generated.HospitalCapacity.IncidentInbox.Inbox (inboxIdempotence)
import Generated.HospitalCapacity.IncidentReceiptInbox.Inbox qualified as Receipt
import HospitalCapacity.IncidentInbox.DelegatedIntegration (runIncidentInbox)
import Keiro.Inbox (runInboxTransactionWith)
import Keiro.Inbox.Schema (lookupInbox)
import Keiro.Inbox.Types (DelegatedOutcome (..), InboxDedupePolicy (..), InboxIdempotence (..), InboxPersistence (..), InboxResult (..), InboxRow (..), InboxStatus (..), RetryDelay (..))
import Keiro.Integration.Event (IntegrationContentType (..), IntegrationEvent (..))
import Keiro.Outbox (IntegrationProducer (..), ProducerTracePolicy (..), mkIntegrationProducer)
import Keiro.Outbox.Types (BackoffSchedule (..), OrderingPolicy (..))
import Keiro.Test.Postgres (StoreRunner (..), withFreshResourceStore, withMigratedSuite)
import System.Exit (exitFailure)

main :: IO ()
main = do
  fresh <- runEff $ runIncidentInbox event Nothing (\key _ -> pure (DelegatedFresh key))
  duplicate <- runEff $ runIncidentInbox event Nothing (\_ _ -> pure (DelegatedDuplicate :: DelegatedOutcome Text))
  let modeOk = inboxIdempotence == IdempotenceDelegated
      freshOk = fresh == Right (InboxProcessed "delegated-message")
      duplicateOk = duplicate == Right InboxDuplicate
  putStrLn ("delegated idempotence mode: " <> show modeOk)
  putStrLn ("generated runner returns fresh: " <> show freshOk)
  putStrLn ("generated runner returns duplicate: " <> show duplicateOk)
  unless (modeOk && freshOk && duplicateOk) exitFailure
  checkTableDisposition
  checkTableInbox event
  checkPublisher
  where
    event =
      IntegrationEvent
        { messageId = "delegated-message",
          source = "hospital-capacity",
          destination = "billing",
          key = Nothing,
          eventType = "IncidentTransferNeedDeclared",
          schemaVersion = 1,
          contentType = ApplicationJson,
          schemaReference = Nothing,
          sourceEventId = Nothing,
          sourceGlobalPosition = Nothing,
          payloadBytes = "{}",
          occurredAt = UTCTime (fromGregorian 2026 9 15) 0,
          causationId = Nothing,
          correlationId = Nothing,
          traceContext = Nothing,
          attributes = Nothing
        }

checkTableDisposition :: IO ()
checkTableDisposition = do
  let disposition = Receipt.inboxDisposition @()
  assert "duplicate and processed deliveries acknowledge" $
    disposition InboxDuplicate == Receipt.InboxAccept
      && disposition (InboxProcessed ()) == Receipt.InboxAccept
  assert "an in-progress delivery retries after five seconds" $
    disposition InboxInProgress == Receipt.InboxRetryAfter (RetryDelay 5) Nothing
  assert "a previously failed delivery dead-letters with the declared reason" $
    disposition (InboxPreviouslyFailed Nothing) == Receipt.InboxDeadLetter (Just "previous inbox failure") Nothing
  assert "a previously failed delivery retains the runtime reason" $
    disposition (InboxPreviouslyFailed (Just "poison detail"))
      == Receipt.InboxDeadLetter (Just "previous inbox failure") (Just (Receipt.InboxFailure "poison detail" Nothing))
  assert "a handler failure retains its reason and attempt" $
    disposition (InboxHandlerFailed "database unavailable" 2)
      == Receipt.InboxRetryAfter (RetryDelay 5) (Just (Receipt.InboxFailure "database unavailable" (Just 2)))
  assert "decode and dedupe failures dead-letter and a store failure retries" $
    Receipt.inboxDispositionFor Receipt.IncidentReceiptInboxDecodeFailed == Receipt.InboxDeadLetter Nothing Nothing
      && Receipt.inboxDispositionFor Receipt.IncidentReceiptInboxDedupeFailed == Receipt.InboxDeadLetter Nothing Nothing
      && Receipt.inboxDispositionFor Receipt.IncidentReceiptInboxStoreFailed == Receipt.InboxRetryAfter (RetryDelay 5) Nothing

checkTableInbox :: IntegrationEvent -> IO ()
checkTableInbox delivery =
  withMigratedSuite $ \fixture ->
    withFreshResourceStore fixture $ \(_storeHandle, StoreRunner runStore) -> do
      assert "inbox table policy uses the integration message ID and keeps only dedupe data" $
        Receipt.inboxDedupePolicy == PreferIntegrationMessageId
          && Receipt.inboxPersistence == PersistDedupeOnly
      let deliveryInTable = delivery {messageId = "table-message", payloadBytes = "nonempty payload"}
          runIntake result =
            runStore $
              runInboxTransactionWith Nothing Receipt.inboxPersistence Receipt.inboxDedupePolicy deliveryInTable Nothing (\_ -> pure (result :: Text))
      fresh <- runIntake "table-processed"
      duplicate <- runIntake "unexpected redelivery"
      row <- runStore (lookupInbox deliveryInTable.source deliveryInTable.messageId)
      assert "filled transaction processes once and acknowledges a duplicate" $
        fresh == Right (Right (InboxProcessed "table-processed"))
          && duplicate == Right (Right InboxDuplicate)
      assert "dedupe-only completion stores the message ID without its payload" $ case row of
        Right (Just receipt) ->
          receipt.status == InboxCompleted
            && receipt.event.messageId == "table-message"
            && receipt.event.payloadBytes == ""
        _ -> False

checkPublisher :: IO ()
checkPublisher = do
  assert "publisher uses head-of-line ordering per key" (publisherOrdering == PerKeyHeadOfLine)
  assert "publisher uses a constant two-second backoff" $ case publisherBackoff of
    ConstantBackoff delay -> delay == 2
    _ -> False
  assert "publisher stops after ten attempts" (publisherMaxAttempts == 10)
  case mkIntegrationProducer incidentProducer of
    Left err -> fail (show err)
    Right producer -> do
      assert "outbox producer source is hospital-capacity" (producer.source == "hospital-capacity")
      assert "outbox message ID prefix is msg" (producer.messageIdPrefix == "msg")
  where
    -- The fixture supplies the declared fallback as the hand-owned producer.
    incidentProducer :: IntegrationProducer ()
    incidentProducer =
      IntegrationProducer
        { name = "hospital-capacity-outbox",
          source = "hospital-capacity",
          messageIdPrefix = "msg",
          tracePolicy = PreserveDraftTrace,
          mapEvent = \_recorded _event -> Nothing
        }

assert :: String -> Bool -> IO ()
assert label passed = do
  putStrLn ((if passed then "PASS  " else "FAIL  ") <> label)
  unless passed exitFailure
