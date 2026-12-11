{- | Conformance driver for the evolved (v2) HospitalCapacity/Reservation
aggregate (EP-2). Compiling this component proves the scaffolded v2 Generated
modules — a Codec with @schemaVersion = 2@ and
@upcasters = [(1, upcastTransferReservationCreatedV1)]@ — build against
keiki/keiro with the hand-filled upcaster hole. Running it proves the upcaster
chain actually migrates a v1-tagged payload forward (the "upcaster wired"
harness assertion is green only because the hole is filled).
-}
module ReservationEvolutionProof (runProof) where

import Control.Monad (forM, forM_, unless)
import Data.Aeson (Value, eitherDecodeFileStrict', encode, object)
import Data.List (sort)
import Data.Text qualified as T
import Generated.HospitalCapacity.Nominals (DivertStatus (..), PatientAcuity (..), parseCommandId, parseHospitalId, parseTransferReservationId)
import Generated.HospitalCapacity.Reservation.Codec (encodeReservationEvent, parseReservationEvent, reservationCodec)
import Generated.HospitalCapacity.Reservation.Domain (ReservationEvent (..), TransferReservationCreatedData (..))
import Generated.HospitalCapacity.Reservation.Harness (harnessAssertions)
import Keiro.Codec (EventType (..), decodeRaw)
import System.Directory (listDirectory)
import System.Exit (exitFailure)
import Text.Read (readMaybe)

runProof :: IO ()
runProof = do
    goldenAssertions <- loadGoldenAssertions
    let assertions =
            harnessAssertions
                <> goldenAssertions
                <> [ ("Reservation generated harness has assertions and every one passes", not (null harnessAssertions) && all snd harnessAssertions)
                   , ("retained TransferReservationCreated.v1 golden decodes through the declared v1 upcaster", lookup "golden TransferReservationCreated.v1" goldenAssertions == Just True)
                   ]
                <> currentCodecAssertions
    forM_ assertions $ \(label, ok) ->
        putStrLn ((if ok then "PASS  " else "FAIL  ") <> label)
    let failed = [label | (label, ok) <- assertions, not ok]
    unless (null failed) $ do
        putStrLn ("harness: " <> show (length failed) <> " assertion(s) failed")
        exitFailure

currentCodecAssertions :: [(String, Bool)]
currentCodecAssertions =
    [ ("Language 6 reservation writes the current v2 event bytes", encode payload == expectedBytes)
    , ("Language 6 reservation decodes the current event", parseReservationEvent (EventType "TransferReservationCreated") payload == Right sample)
    , ("Language 6 reservation rejects unknown event types", either (const True) (const False) (parseReservationEvent (EventType "UnknownEvent") (object [])))
    ]
  where
    sample =
        TransferReservationCreated
            (TransferReservationCreatedData
                (checked (parseTransferReservationId "rsv_01h455vb4pex5vsknk084sn02q"))
                (checked (parseHospitalId "hosp_01h455vb4pex5vsknk084sn02q"))
                (checked (parseCommandId "cmd_01h455vb4pex5vsknk084sn02q"))
                RedTag Open False "priority")
    checked :: Show problem => Either problem value -> value
    checked = either (error . show) id
    payload = encodeReservationEvent sample
    expectedBytes = "{\"commandId\":\"cmd_01h455vb4pex5vsknk084sn02q\",\"divertStatus\":\"open\",\"hospitalId\":\"hosp_01h455vb4pex5vsknk084sn02q\",\"kind\":\"TransferReservationCreated\",\"lifeCriticalOverride\":false,\"patientAcuity\":\"red\",\"reservationId\":\"rsv_01h455vb4pex5vsknk084sn02q\",\"triageNote\":\"priority\"}"

loadGoldenAssertions :: IO [(String, Bool)]
loadGoldenAssertions = do
    files <- sort <$> listDirectory goldenDirectory
    forM [file | file <- files, ".json" `T.isSuffixOf` T.pack file] $ \file ->
        case parseGoldenName file of
            Nothing -> pure ("golden " <> file <> " (invalid fixture filename)", False)
            Just (tag, version) -> do
                payloadResult <- eitherDecodeFileStrict' (goldenDirectory <> "/" <> file) :: IO (Either String Value)
                pure
                    ( "golden " <> T.unpack tag <> ".v" <> show version
                    , case payloadResult of
                        Left _ -> False
                        Right payload ->
                            either
                                (const False)
                                (const True)
                                (decodeRaw reservationCodec (EventType tag) version payload)
                    )

goldenDirectory :: FilePath
goldenDirectory = "test/golden-payloads/hospital-capacity/Reservation"

parseGoldenName :: FilePath -> Maybe (T.Text, Int)
parseGoldenName file = do
    stem <- T.stripSuffix ".json" (T.pack file)
    let (tagWithMarker, versionText) = T.breakOnEnd ".v" stem
        tag = T.dropEnd 2 tagWithMarker
    version <- readMaybe (T.unpack versionText)
    if T.null tag || T.null versionText then Nothing else Just (tag, version)
