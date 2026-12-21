{-# LANGUAGE DataKinds #-}
{-# LANGUAGE TypeApplications #-}

module Main (main) where

import Control.Monad (foldM, forM_, unless)
import Data.Maybe (isJust)
import Data.Text (Text)
import Data.Text qualified as T
import Generated.NaturalWrapperWrites.Criteria.BehaviorContract qualified as Behavior
import Generated.NaturalWrapperWrites.Criteria.Codec
import Generated.NaturalWrapperWrites.Criteria.Domain
import Generated.NaturalWrapperWrites.Criteria.EventStream (criteriaEventStreamDef)
import Generated.NaturalWrapperWrites.Criteria.Harness (harnessAssertions)
import Generated.NaturalWrapperWrites.Criteria.Transducer
import Generated.NaturalWrapperWrites.StructuralConformance (structuralConformanceAssertions)
import Keiki.Core qualified as K
import Keiki.Symbolic qualified as S
import Keiro.Codec (eventType)
import Keiro.EventStream (EventStream (..), StateCodec (..))
import Keiro.Snapshot.Codec (defaultStateCodec, withFoldFingerprint)
import NaturalWrapperWrites.Criteria.BehaviorHoles (behaviorWitnesses)
import Numeric.Natural (Natural)
import System.Exit (exitFailure)
import Wrapper.Domain

main :: IO ()
main = do
  verifications <- criteriaPredicateVerifications
  proofs <- sequence solverProofs
  let coverage = Behavior.behaviorCoverageReport behaviorWitnesses
  unless (Behavior.behaviorConformancePassed coverage) (print coverage)
  let checks =
        harnessAssertions
          <> [("structural/" <> label, passed) | (label, passed) <- structuralConformanceAssertions]
          <> [ ("count goes through 0, 1, 2, 0 in every replay prefix", countPath),
               ("publication is refused at zero", not (publishedAfter [create])),
               ("publication is enabled by the first increment", publishedAfter [create, increment]),
               ("publication is refused again after a reset", not (publishedAfter [create, increment, reset])),
               ("consecutive assessments read the level before each command", consecutiveAssessments)
             ]
          <> [("difference of " <> show pair <> " is floored in every replay prefix", assessmentOf pair) | pair <- orderedPairs]
          <> [ ("the machine is valid", null (K.validateTransducer K.defaultValidationOptions criteriaTransducer)),
               ("the machine is deterministic", null (S.checkTransitionDeterminismSym criteriaTransducer)),
               ("every predicate has its pinned verdict", verifications == pinnedVerifications),
               ("all consumer behavior witnesses pass", Behavior.behaviorConformancePassed coverage),
               ("a changed fold identity invalidates the snapshot", snapshotFollowsFold)
             ]
          <> proofs
  forM_ checks $ \(label, passed) -> putStrLn ((if passed then "PASS  " else "FAIL  ") <> label)
  unless (all snd checks) exitFailure

-- Every edge that updates a register must have an exact proof. Publication
-- updates none, and its guard reads an ordinary structural projection, which
-- Keiki translates conservatively.
pinnedVerifications :: [(Text, BehaviorOwnership, S.PredicateVerification)]
pinnedVerifications =
  [ ("transition1EmptyCreate", GeneratedOwned, S.VerifiedSatisfiable),
    ("transition2DraftingIncrement", GeneratedOwned, S.VerifiedSatisfiable),
    ("transition3DraftingReset", GeneratedOwned, S.VerifiedSatisfiable),
    ("transition4DraftingAssess", GeneratedOwned, S.VerifiedSatisfiable),
    ("transition5DraftingPublish", GeneratedOwned, S.UnverifiedOpaque)
  ]

create, increment, reset, publish :: CriteriaCommand
create = Create (CreateData "author")
increment = Increment (IncrementData "author")
reset = Reset (ResetData "author")
publish = Publish (PublishData "author")

assess :: Natural -> CriteriaCommand
assess target = Assess (AssessData {targetLevel = wrapped})
  where
    -- The annotation fails to compile if generation lowers the field to Natural.
    wrapped :: Level
    wrapped = level target

type Settled = (CriteriaVertex, K.RegFile CriteriaRegs)

initialPair :: Settled
initialPair = (CriteriaEmpty, initialCriteriaRegs)

-- | Every register, at its declared wrapper type. A register lowered to
-- Natural, or given another wrapper with equal storage, does not compile.
data Registers = Registers
  { criterionCount :: Count,
    acceptedLevelHigh :: Level,
    levelDelta :: Level,
    gapSize :: Gap,
    revision :: Revision
  }
  deriving stock (Eq, Show)

observe :: Settled -> Registers
observe (_, registers) =
  Registers
    { criterionCount = registers K.! #criterionCount,
      acceptedLevelHigh = registers K.! #acceptedLevelHigh,
      levelDelta = registers K.! #levelDelta,
      gapSize = registers K.! #gapSize,
      revision = registers K.! #revision
    }

start :: Registers
start = Registers (count 0) (level 0) (level 0) (gap 0) (revision 0)

-- | Force every number, so that a lazy underflow cannot hide behind a later
-- reset that never reads it.
magnitudes :: Registers -> [Natural]
magnitudes registers =
  [ countValue registers.criterionCount,
    levelValue registers.acceptedLevelHigh,
    levelValue registers.levelDelta,
    gapValue registers.gapSize,
    revisionValue registers.revision
  ]

run :: [CriteriaCommand] -> Maybe Settled
run = foldM (\pair command -> (\(vertex, registers, _) -> (vertex, registers)) <$> K.step criteriaTransducer pair command) initialPair

publishedAfter :: [CriteriaCommand] -> Bool
publishedAfter commands = isJust (run (commands <> [publish]))

-- | Compare forward execution with codec replay, full reconstruction and a
-- snapshot round trip after every command, so that a later reset cannot hide a
-- wrong earlier write.
scenario :: [(CriteriaCommand, Registers)] -> Bool
scenario rows = isJust (foldM advance (initialPair, []) rows)
  where
    advance (pair, history) (command, expected) = do
      (vertex, registers, events) <- K.step criteriaTransducer pair command
      let next = (vertex, registers)
          allEvents = history <> events
      decoded <- rightToMaybe (traverse roundTrip allEvents)
      encodedReplay <- rightToMaybe (K.applyEventsEither criteriaTransducer initialPair decoded)
      fullReplay <- K.reconstitute criteriaTransducer allEvents
      codec <- stateCodec criteriaEventStreamDef
      restored <- rightToMaybe (codec.decode (codec.encode next))
      let agrees settled = fst settled == vertex && observe settled == expected && magnitudes (observe settled) == magnitudes expected
      if all agrees [next, encodedReplay, fullReplay, restored] then Just (next, allEvents) else Nothing
    roundTrip event = parseCriteriaEvent (eventType criteriaCodec event) (encodeCriteriaEvent event)
    rightToMaybe = either (const Nothing) Just

-- | The generated snapshot identity embeds the fold fingerprint, which the unit
-- suite proves changes with a used witness. The stored bytes do not change.
snapshotFollowsFold :: Bool
snapshotFollowsFold = case stateCodec criteriaEventStreamDef of
  Nothing -> False
  Just current ->
    let changed :: StateCodec Settled
        changed = withFoldFingerprint (criteriaFoldFingerprint <> "-other") (defaultStateCodec 1)
     in (";fold=" <> criteriaFoldFingerprint) `T.isSuffixOf` current.stateShapeHash
          && current.stateShapeHash /= changed.stateShapeHash
          && current.shapeHash == changed.shapeHash

countPath :: Bool
countPath =
  scenario
    [ (create, start),
      (increment, start {criterionCount = count 1}),
      (increment, start {criterionCount = count 2}),
      (reset, start)
    ]

orderedPairs :: [(Natural, Natural)]
orderedPairs = [(5, 3), (3, 3), (2, 3), (0, 0), (2 ^ (130 :: Int), 3)]

-- | What an assessment leaves behind: the specification's own arithmetic, over
-- unbounded integers, instead of a second use of the code under test.
assessed :: Natural -> Natural -> Registers -> Registers
assessed target high registers =
  registers
    { acceptedLevelHigh = level target,
      levelDelta = level floored,
      gapSize = gap floored,
      revision = revision (revisionValue registers.revision + 1)
    }
  where
    floored = fromInteger (max 0 (toInteger target - toInteger high))

assessmentOf :: (Natural, Natural) -> Bool
assessmentOf (target, high) = scenario [(create, start), (assess high, accepted), (assess target, assessed target high accepted)]
  where
    accepted = assessed high 0 start

consecutiveAssessments :: Bool
consecutiveAssessments = scenario ((create, start) : zip (map assess targets) (drop 1 (scanl step start (zip targets (0 : targets)))))
  where
    targets = [4, 9, 2, 2]
    step registers (target, high) = assessed target high registers

--------------------------------------------------------------------------------
-- Solver evidence over the terms the settled machine holds
--------------------------------------------------------------------------------

type Term ifs = K.Term CriteriaRegs CriteriaCommand ifs

type Predicate = K.HsPred CriteriaRegs CriteriaCommand

-- | A term taken out of a generated update. Its input schema stays hidden.
data Written result = forall ifs. Written (Term ifs result)

data Writes = Writes
  { countWrites :: [Written Count],
    levelDeltaWrites :: [Written Level],
    gapSizeWrites :: [Written Gap]
  }

-- | Walk the actual update. Matching each index against the generated register
-- list is what ties a term to its slot: moving a register breaks compilation.
writesOf :: K.Update CriteriaRegs written CriteriaCommand -> Writes
writesOf = \case
  K.UKeep -> Writes [] [] []
  K.UCombine left right ->
    let (leftWrites, rightWrites) = (writesOf left, writesOf right)
     in Writes
          { countWrites = leftWrites.countWrites <> rightWrites.countWrites,
            levelDeltaWrites = leftWrites.levelDeltaWrites <> rightWrites.levelDeltaWrites,
            gapSizeWrites = leftWrites.gapSizeWrites <> rightWrites.gapSizeWrites
          }
  K.USet K.IZ term -> (Writes [] [] []) {countWrites = [Written term]}
  K.USet (K.IS (K.IS K.IZ)) term -> (Writes [] [] []) {levelDeltaWrites = [Written term]}
  K.USet (K.IS (K.IS (K.IS K.IZ))) term -> (Writes [] [] []) {gapSizeWrites = [Written term]}
  K.USet {} -> Writes [] [] []

solverProofs :: [IO (String, Bool)]
solverProofs = case K.edgesOut criteriaTransducer CriteriaDrafting of
  [incrementEdge, resetEdge, assessEdge, _publishEdge] ->
    incrementProofs incrementEdge <> resetProofs resetEdge <> assessProofs assessEdge
  edges -> [pure ("drafting has four generated edges, found " <> show (length edges), False)]

type CriteriaEdge = K.Edge Predicate CriteriaRegs CriteriaCommand CriteriaEvent CriteriaVertex

incrementProofs :: CriteriaEdge -> [IO (String, Bool)]
incrementProofs (K.Edge guard update _ _ _) = case writesOf update of
  Writes {countWrites = [Written next], levelDeltaWrites = [], gapSizeWrites = []} ->
    claim guard "increment adds one" K.PTop (K.readNatural countWitness next K..== (K.readNatural countWitness (K.proj #criterionCount) K..+ natural 1))
  _ -> [pure ("increment writes the count exactly once", False)]

resetProofs :: CriteriaEdge -> [IO (String, Bool)]
resetProofs (K.Edge guard update _ _ _) = case writesOf update of
  Writes {countWrites = [Written _], levelDeltaWrites = [], gapSizeWrites = []} -> [proves "reset is reachable" S.VerifiedSatisfiable guard]
  _ -> [pure ("reset writes the count exactly once", False)]

assessProofs :: CriteriaEdge -> [IO (String, Bool)]
assessProofs (K.Edge guard update _ _ _) = case writesOf update of
  Writes {countWrites = [], levelDeltaWrites = [Written delta], gapSizeWrites = [Written size]} ->
    difference guard "delta" (K.readNatural levelWitness delta) <> difference guard "gap" (K.readNatural gapWitness size)
  _ -> [pure ("an assessment writes each difference exactly once", False)]

-- | Both rules of a floored difference, and the one pair the request names.
difference :: Predicate -> String -> Term ifs Natural -> [IO (String, Bool)]
difference guard name result =
  claim guard (name <> " is zero at or below the accepted level") (target K..<= high) (result K..== natural 0)
    <> claim guard (name <> " is exact above the accepted level") (target K..> high) ((result K..+ high) K..== target)
    <> [ proves (name <> " of 2 and 3 cannot be positive") S.VerifiedUnsatisfiable (guard `K.PAnd` twoAndThree `K.PAnd` (result K..> natural 0)),
         proves (name <> " of 2 and 3 can be zero") S.VerifiedSatisfiable (guard `K.PAnd` twoAndThree `K.PAnd` (result K..== natural 0))
       ]
  where
    target = K.readNatural levelWitness (K.inpCtor inCtorAssess #targetLevel)
    high = K.readNatural levelWitness (K.proj #acceptedLevelHigh)
    twoAndThree = (target K..== natural 2) `K.PAnd` (high K..== natural 3)

natural :: Natural -> Term '[] Natural
natural = K.lit

-- | A rule holds when its branch is reachable under the command's own guard
-- and no input on that branch breaks it.
claim :: Predicate -> String -> Predicate -> Predicate -> [IO (String, Bool)]
claim guard label branch conclusion =
  [ proves (label <> ": the branch is reachable") S.VerifiedSatisfiable (guard `K.PAnd` branch),
    proves (label <> ": no counterexample exists") S.VerifiedUnsatisfiable (guard `K.PAnd` (branch `K.PAnd` K.pnot conclusion))
  ]

-- | An unknown, opaque, timed-out or approximate answer is a failure.
proves :: String -> S.PredicateVerification -> Predicate -> IO (String, Bool)
proves label verdict predicate = do
  verified <- S.verifyPredicate predicate
  pure ("solver/" <> label, S.predicateTranslationReport predicate == S.ExactTranslation && verified == verdict)
