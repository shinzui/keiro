{-# LANGUAGE DataKinds #-}
{-# LANGUAGE TypeApplications #-}

module Main (main) where

import Control.Monad (foldM, forM_, unless)
import Conformance.MappedRegisterConstruction.Bindings (noTime)
import Conformance.MappedRegisterConstruction.Domain (MaybeTime (..))
import Data.Aeson (Value (Null), object, (.=))
import Data.Proxy (Proxy (..))
import Data.Text qualified as T
import Data.Text.IO qualified as TIO
import Data.Time.Calendar (fromGregorian)
import Data.Time.Clock (UTCTime (..))
import Generated.MappedRegisterConstruction.Inspection qualified as Inspection
import Generated.MappedRegisterConstruction.Lifecycle.BehaviorContract qualified as Behavior
import Generated.MappedRegisterConstruction.Lifecycle.Codec
import Generated.MappedRegisterConstruction.Lifecycle.Domain
import Generated.MappedRegisterConstruction.Lifecycle.EventStream (lifecycleEventStreamDef, lifecycleSnapshotFixture)
import Generated.MappedRegisterConstruction.Lifecycle.Harness (harnessAssertions)
import Generated.MappedRegisterConstruction.Lifecycle.Transducer
import Generated.MappedRegisterConstruction.StructuralConformance (structuralConformanceAssertions)
import Keiki.Core qualified as K
import Keiki.Shape qualified as Shape
import Keiki.Symbolic qualified as S
import Keiro.Codec (eventType)
import Keiro.EventStream (EventStream (..), SnapshotPolicy (..), StateCodec (..))
import Keiro.EventStream.Validate (unvalidated)
import Keiro.Inspection.Aggregate (AggregateInspector (..), AggregateTypeSummary (AggregateTypeSummary), SomeAggregateInspector (..), listAggregateTypes)
import Keiro.Projection.Catalog (Validation (..), catalogFingerprint, catalogFingerprintText, emptyProjectionCatalog, validateProjectionCatalog)
import Keiro.Snapshot.Codec (defaultStateCodec, withFoldFingerprint)
import MappedRegisterConstruction.Lifecycle.BehaviorHoles (behaviorWitnesses)
import System.Exit (exitFailure)

main :: IO ()
main = do
  verifications <- lifecyclePredicateVerifications
  source <- TIO.readFile "test/conformance-mapped-register-construction/Generated/MappedRegisterConstruction/Lifecycle/Transducer.hs"
  let checks = harnessAssertions
        <> [("structural/" <> label, passed) | (label, passed) <- structuralConformanceAssertions]
        <> [ ("generated guarded initial write selects no timestamp", scenario [(Create (CreateData True), LifecycleAwake, noTime, True)]),
             ("generated mapped lift writes the command timestamp", scenario [(Create (CreateData True), LifecycleAwake, noTime, True), (Mark (MarkData time), LifecycleDormant, MaybeTime (Just time), True)]),
             ("automatic awakening clears the timestamp", automaticPath),
             ("dormant complement retains a freshly lifted timestamp", dormantPath),
             ("explicit awakening and reopening clear the timestamp", explicitPath),
             ("complementary guard verification remains disjoint", null (S.checkTransitionDeterminismSym lifecycleTransducer)),
             ("every predicate retains generated ownership and verification", all (\(_, owner, verdict) -> owner == GeneratedOwned && verdict == S.VerifiedSatisfiable) verifications),
             ("forward, encoded replay, and full replay agree", automaticPath && dormantPath && explicitPath),
             ("all consumer behavior witnesses pass", Behavior.behaviorConformancePassed (Behavior.behaviorCoverageReport behaviorWitnesses)),
             ("lift version participates in fold and snapshot identity", snapshotAgreement),
             ("live snapshot discriminator matches the captured Language 6 baseline", snapshotDiscriminatorMatches),
             ("snapshot codec preserves the complete lifted register file", snapshotRoundTrip),
             ("snapshot fixture records the configured version and shape label", snapshotFixtureMatches),
             ("initial snapshot JSON matches the current wire contract and round-trips", initialSnapshotMatches),
             ("mapped lift occurs only inside declared register slots", all (\line -> not ("K.TApp1" `T.isInfixOf` line) || "B.slot @\"dormantSince\" =:" `T.isInfixOf` line) (T.lines source))
           ]
      inspectionChecks =
        [ ("aggregate inspection displays the snapshot codec's state and registers", inspectionDisplayMatches),
          ("aggregate inspection exposes the snapshot interval", inspectionIntervalMatches),
          ("aggregate-only inspection uses an empty projection catalog", inspectionCatalogIsEmpty)
        ]
  -- The generated inspector constructs a validated stream. Report core
  -- assertion failures before asking it to use a deliberately mutated stream.
  forM_ [checks, inspectionChecks] $ \group -> do
    forM_ group $ \(label, passed) -> putStrLn ((if passed then "PASS  " else "FAIL  ") <> label)
    unless (all snd group) exitFailure

time :: UTCTime
time = UTCTime (fromGregorian 2026 10 14) 12345

later :: UTCTime
later = UTCTime (fromGregorian 2026 10 15) 9876

initialPair :: (LifecycleVertex, K.RegFile LifecycleRegs)
initialPair = (LifecycleEmpty, initialLifecycleRegs)

observe :: (LifecycleVertex, K.RegFile LifecycleRegs) -> (LifecycleVertex, MaybeTime, Bool)
observe (vertex, registers) = (vertex, registers K.! #dormantSince, registers K.! #automatic)

-- Both registers form the complete file. Compare every prefix to encoded and
-- full replay, so a later clear cannot mask an incorrect earlier lifted write.
scenario :: [(LifecycleCommand, LifecycleVertex, MaybeTime, Bool)] -> Bool
scenario rows = case foldM advance (initialPair, []) rows of
  Nothing -> False
  Just _ -> True
  where
    advance (pair, history) (command, vertex, timestamp, automatic) = do
      (nextVertex, nextRegisters, events) <- K.step lifecycleTransducer pair command
      let next = (nextVertex, nextRegisters)
          allEvents = history <> events
          expected = (vertex, timestamp, automatic)
      decoded <- either (const Nothing) Just (traverse roundTrip allEvents)
      encodedReplay <- either (const Nothing) Just (K.applyEventsEither lifecycleTransducer initialPair decoded)
      fullReplay <- K.reconstitute lifecycleTransducer allEvents
      if observe next == expected && observe encodedReplay == expected && observe fullReplay == expected
        then Just (next, allEvents)
        else Nothing
    roundTrip event = parseLifecycleEvent (eventType lifecycleCodec event) (encodeLifecycleEvent event)

automaticPath :: Bool
automaticPath = scenario
  [ (Create (CreateData True), LifecycleAwake, noTime, True),
    (Mark (MarkData time), LifecycleDormant, MaybeTime (Just time), True),
    (Ping (PingData later), LifecycleAwake, noTime, True)
  ]

dormantPath :: Bool
dormantPath = scenario
  [ (Create (CreateData False), LifecycleAwake, noTime, False),
    (Mark (MarkData time), LifecycleDormant, MaybeTime (Just time), False),
    (Ping (PingData later), LifecycleDormant, MaybeTime (Just later), False)
  ]

explicitPath :: Bool
explicitPath = scenario
  [ (Create (CreateData False), LifecycleAwake, noTime, False),
    (Mark (MarkData time), LifecycleDormant, MaybeTime (Just time), False),
    (Awaken (AwakenData time), LifecycleAwake, noTime, False),
    (Close (CloseData time), LifecycleClosed, noTime, False),
    (Reopen (ReopenData time), LifecycleAwake, noTime, False)
  ]

snapshotAgreement :: Bool
snapshotAgreement = case stateCodec lifecycleEventStreamDef of
  Nothing -> False
  Just current ->
    let changed :: StateCodec (LifecycleVertex, K.RegFile LifecycleRegs)
        changed = withFoldFingerprint (lifecycleFoldFingerprint <> ":lift-version-2") (defaultStateCodec 1)
     in lifecycleFoldFingerprint == "36d736d8808e56273d8ad11b24937942"
          && current.shapeHash == Shape.regFileShapeHash (Proxy @LifecycleRegs)
          && current.stateShapeHash == Shape.stateShapeHash (Proxy @LifecycleVertex) <> ";fold=" <> lifecycleFoldFingerprint
          && current.stateShapeHash /= changed.stateShapeHash
          && current.shapeHash == changed.shapeHash

-- Captured from the generated Language 6 stream at baseline revision 4cafc829.
snapshotDiscriminatorMatches :: Bool
snapshotDiscriminatorMatches = case stateCodec lifecycleEventStreamDef of
  Nothing -> False
  Just codec ->
    (codec.stateCodecVersion, codec.shapeHash, codec.stateShapeHash)
      == ( 1,
           "2a61a1740212c94236a79f4f0c0ac97f55c0e609077970b1161ce05efaa0246b",
           "f5c79d88fe9c08c18fac90421eab0745b9f48abb696ad75cc3918e52a2e937bc;fold=36d736d8808e56273d8ad11b24937942"
         )

snapshotFixtureMatches :: Bool
snapshotFixtureMatches = case stateCodec lifecycleEventStreamDef of
  Nothing -> False
  Just codec ->
    lifecycleSnapshotFixture == (1, "mapped-register-construction-v1")
      && codec.stateCodecVersion == fst lifecycleSnapshotFixture

initialSnapshotJson :: Value
initialSnapshotJson =
  object
    [ "state" .= ("LifecycleEmpty" :: T.Text),
      "registers" .= object ["dormantSince" .= object ["timestamp" .= Null], "automatic" .= False]
    ]

initialSnapshotMatches :: Bool
initialSnapshotMatches = case stateCodec lifecycleEventStreamDef of
  Nothing -> False
  Just codec ->
    codec.encode initialPair == initialSnapshotJson
      && fmap observe (codec.decode initialSnapshotJson) == Right (observe initialPair)

inspectionDisplayMatches :: Bool
inspectionDisplayMatches = case Inspection.aggregateInspectorCatalog of
  [SomeAggregateInspector inspector] ->
    let definition = unvalidated inspector.eventStream
     in inspector.displayState (initialState definition) (initialRegisters definition) == initialSnapshotJson
  _ -> False

inspectionIntervalMatches :: Bool
inspectionIntervalMatches =
  let summaryMatches = case listAggregateTypes Inspection.aggregateInspectors of
        [AggregateTypeSummary _ _ True "every:1"] -> True
        _ -> False
   in case snapshotPolicy lifecycleEventStreamDef of
        Every 1 -> summaryMatches
        _ -> False

inspectionCatalogIsEmpty :: Bool
inspectionCatalogIsEmpty = case validateProjectionCatalog emptyProjectionCatalog of
  Success empty -> fingerprint Inspection.inspectionProjectionCatalog == fingerprint empty
  Failure _ -> False
  where
    fingerprint = catalogFingerprintText . catalogFingerprint

snapshotRoundTrip :: Bool
snapshotRoundTrip = case stateCodec lifecycleEventStreamDef of
  Nothing -> False
  Just codec -> case K.step lifecycleTransducer initialPair (Create (CreateData True)) of
    Nothing -> False
    Just (vertex, registers, _) -> case K.step lifecycleTransducer (vertex, registers) (Mark (MarkData time)) of
      Nothing -> False
      Just (target, written, _) ->
        case codec.decode (codec.encode (target, written)) of
          Left _ -> False
          Right decoded -> observe decoded == (LifecycleDormant, MaybeTime (Just time), True)
