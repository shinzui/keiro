{-# LANGUAGE DataKinds #-}
{-# LANGUAGE TypeApplications #-}

module Main (main) where

import Control.Monad (foldM, forM_, unless)
import Data.Maybe (isJust)
import Data.Text (Text)
import Generated.NaturalWrapperWrites.Criteria.BehaviorContract qualified as Behavior
import Generated.NaturalWrapperWrites.Criteria.Codec
import Generated.NaturalWrapperWrites.Criteria.Domain
import Generated.NaturalWrapperWrites.Criteria.Harness (harnessAssertions)
import Generated.NaturalWrapperWrites.Criteria.Transducer
import Generated.NaturalWrapperWrites.StructuralConformance (structuralConformanceAssertions)
import Keiki.Core qualified as K
import Keiki.Symbolic qualified as S
import Keiro.Codec (eventType)
import NaturalWrapperWrites.Criteria.BehaviorHoles (behaviorWitnesses)
import Numeric.Natural (Natural)
import System.Exit (exitFailure)
import Wrapper.Domain (Count, count, countValue)

main :: IO ()
main = do
  verifications <- criteriaPredicateVerifications
  let coverage = Behavior.behaviorCoverageReport behaviorWitnesses
  unless (Behavior.behaviorConformancePassed coverage) (print coverage)
  let checks =
        harnessAssertions
          <> [("structural/" <> label, passed) | (label, passed) <- structuralConformanceAssertions]
          <> [ ("count goes through 0, 1, 2, 0 in every replay prefix", scenario [(create, 0), (increment, 1), (increment, 2), (reset, 0)]),
               ("publication is refused at zero", not (publishedAfter [create])),
               ("publication is enabled by the first increment", publishedAfter [create, increment]),
               ("publication is refused again after a reset", not (publishedAfter [create, increment, reset])),
               ("the machine is deterministic", null (S.checkTransitionDeterminismSym criteriaTransducer)),
               ("every predicate has its pinned verdict", verifications == pinnedVerifications),
               ("all consumer behavior witnesses pass", Behavior.behaviorConformancePassed coverage)
             ]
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
    ("transition4DraftingPublish", GeneratedOwned, S.UnverifiedOpaque)
  ]

create, increment, reset, publish :: CriteriaCommand
create = Create (CreateData "author")
increment = Increment (IncrementData "author")
reset = Reset (ResetData "author")
publish = Publish (PublishData "author")

type Settled = (CriteriaVertex, K.RegFile CriteriaRegs)

initialPair :: Settled
initialPair = (CriteriaEmpty, initialCriteriaRegs)

-- The annotation is the check that generation kept the wrapper type: a
-- register lowered to Natural would not compile here.
currentCount :: Settled -> Count
currentCount (_, registers) = registers K.! #criterionCount

run :: [CriteriaCommand] -> Maybe Settled
run = foldM (\pair command -> (\(vertex, registers, _) -> (vertex, registers)) <$> K.step criteriaTransducer pair command) initialPair

publishedAfter :: [CriteriaCommand] -> Bool
publishedAfter commands = isJust (run (commands <> [publish]))

-- Compare forward execution with codec replay and full reconstruction after
-- every command, so a later reset cannot hide a wrong earlier write.
scenario :: [(CriteriaCommand, Natural)] -> Bool
scenario rows = isJust (foldM advance (initialPair, []) rows)
  where
    advance (pair, history) (command, expected) = do
      (vertex, registers, events) <- K.step criteriaTransducer pair command
      let next = (vertex, registers)
          allEvents = history <> events
      decoded <- either (const Nothing) Just (traverse roundTrip allEvents)
      encodedReplay <- either (const Nothing) Just (K.applyEventsEither criteriaTransducer initialPair decoded)
      fullReplay <- K.reconstitute criteriaTransducer allEvents
      let agrees settled = fst settled == vertex && currentCount settled == count expected && countValue (currentCount settled) == expected
      if all agrees [next, encodedReplay, fullReplay] then Just (next, allEvents) else Nothing
    roundTrip event = parseCriteriaEvent (eventType criteriaCodec event) (encodeCriteriaEvent event)
