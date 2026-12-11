module KeywordSegments.ReservationWorkProof (reservationWorkAssertions) where

import Data.Aeson (encode, object, (.=))
import Data.ByteString.Lazy (ByteString)
import Data.Either (isLeft)
import Data.Text (Text)
import Effectful (Eff, runEff)
import Generated.KeywordSegments.ReservationWork.Queue
import Generated.KeywordSegments.ReservationWork.QueueCodec (reservationWorkJobCodec)
import Generated.KeywordSegments.ReservationWork.QueuePolicy qualified as Policy
import Keiro.Dsl.Validate (derivedQueueTrio)
import Keiro.PGMQ.Codec (JobCodec (..))
import Keiro.PGMQ.Job (Job (..), JobOrdering (..), JobOutcome (..), JobTuning (..), RetryDelay (..), RetryPolicy (..), defaultJobTuning, queueProvisionConfigs)
import Keiro.PGMQ.Runtime (QueueRef (..), queueRef)
import Pgmq.Config qualified as Config
import Pgmq.Types (queueNameToText)

reservationWorkAssertions :: IO [(String, Bool)]
reservationWorkAssertions = do
  handled <- runEff (handleReservationWork sample)
  pure $
    [ ("reservation job preserves the published payload bytes", encode payload == expectedBytes),
      ("reservation payload round-trips and rejects an omitted required field", parseReservationWorkItem payload == Right sample && isLeft (parseReservationWorkItem incompletePayload)),
      ("reservation job writes and reads the versioned envelope", job.jobCodec.encodeJob sample == envelope && job.jobCodec.decodeJob envelope == Right sample),
      ("reservation queue constants and live physical names agree", queueConstantsMatch),
      ("reservation queue keeps its raw FIFO group key", groupKeyFor sample == "rsv-123"),
      ("reservation job applies FIFO throughput even with deployment tuning", job.jobOrdering == FifoThroughput && (Policy.jobTuningFor defaultJobTuning).ordering == FifoThroughput),
      ("reservation job provisions a FIFO index only on the standard main queue", provisionMatches),
      ("reservation job applies the configured retry and dead-letter policy", retryPolicyMatches),
      ("reservation disposition retries store failures and dead-letters poison", dispositionsMatch),
      ("filled reservation worker handles a job assembled with generated policies", job.jobName == "reservation-work" && handledSuccessfully handled)
    ]
      <> [("derived and live queue names agree for " <> show logical, derivedQueueTrio logical == liveQueueTrio logical) | logical <- queueNames]
      <> [("derived and live queue names agree for every logical queue", not (null queueNames) && all (\logical -> derivedQueueTrio logical == liveQueueTrio logical) queueNames)]
  where
    sample = ReservationWorkItem "rsv-123" "hsp-1" "cmd-1" True
    payload = encodeReservationWorkItem sample
    expectedBytes :: ByteString
    expectedBytes = "{\"command_id\":\"cmd-1\",\"hospital_id\":\"hsp-1\",\"life_critical_override\":true,\"reservation_id\":\"rsv-123\"}"
    incompletePayload = object ["reservation_id" .= ("rsv-123" :: Text)]
    envelope = object ["v" .= (1 :: Int), "t" .= ("ReservationWorkItem" :: Text), "data" .= payload]
    logicalQueue = "hospital_capacity.reservation_work"
    queueConstantsMatch =
      (queuePhysical, queueDlq, queueTable) == ("hospital_capacity_reservation_work", "hospital_capacity_reservation_work_dlq", "pgmq.q_hospital_capacity_reservation_work")
        && (queuePhysical, queueDlq, queueTable) == liveQueueTrio logicalQueue
    job =
      Job
        { jobName = "reservation-work",
          jobQueue = queueRef logicalQueue,
          jobCodec = reservationWorkJobCodec,
          jobOrdering = Policy.jobOrdering,
          jobPolicy = Policy.retryPolicy
        }
    retryPolicyMatches =
      job.jobPolicy.maxRetries == 3
        && job.jobPolicy.useDeadLetter
        && case job.jobPolicy.defaultRetryDelay of
          RetryDelay 5 -> True
          _ -> False
    dispositionsMatch = case Policy.jobOutcomeFor Policy.StoreFailure of
      Retry (RetryDelay 5) -> all (deadLetters . Policy.jobOutcomeFor) [Policy.DecodeFailure, Policy.CommandRejected, Policy.OnCodecReject]
      _ -> False
    deadLetters (Dead _) = True
    deadLetters _ = False
    provisionMatches = case queueProvisionConfigs Policy.queueProvision job of
      [mainQueue, deadLetterQueue] ->
        Config.fifoIndex mainQueue
          && not (Config.fifoIndex deadLetterQueue)
          && isStandard mainQueue
          && isStandard deadLetterQueue
      _ -> False
    isStandard config = case Config.queueType config of
      Config.StandardQueue -> True
      _ -> False
    handledSuccessfully Done = True
    handledSuccessfully _ = False
    queueNames =
      [ logicalQueue,
        "Repro.Work",
        "a__b..c",
        "9lives",
        "already_dlq",
        "hospital_capacity.reservation_work.per_hospital_fifo_lane_assignments"
      ]

handleReservationWork :: ReservationWorkItem -> Eff es JobOutcome
handleReservationWork item
  | item.lifeCriticalOverride = pure Done
  | otherwise = pure (Policy.jobOutcomeFor Policy.CommandRejected)

liveQueueTrio :: Text -> (Text, Text, Text)
liveQueueTrio logical =
  (physical, queueNameToText (dlqName ref), "pgmq.q_" <> physical)
  where
    ref = queueRef logical
    physical = queueNameToText (physicalName ref)
