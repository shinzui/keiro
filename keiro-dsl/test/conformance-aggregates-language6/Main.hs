module Main (main) where

import AggregateScalarsProof qualified
import ScalarExpressionsProof qualified
import BehaviorOwnershipProof qualified
import ImportPlanningProof qualified
import NominalScalarsProof qualified
import StructuralCodecProof qualified
import ReservationEvolutionProof qualified

main :: IO ()
main = do
  AggregateScalarsProof.runProof
  ScalarExpressionsProof.runProof
  BehaviorOwnershipProof.runProof
  ImportPlanningProof.runProof
  NominalScalarsProof.runProof
  StructuralCodecProof.runProof
  ReservationEvolutionProof.runProof
