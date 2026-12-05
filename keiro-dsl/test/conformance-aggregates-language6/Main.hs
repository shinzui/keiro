module Main (main) where

import AggregateScalarsProof qualified
import BehaviorOwnershipProof qualified
import ImportPlanningProof qualified
import NominalScalarsProof qualified
import ReservationEvolutionProof qualified
import ScalarExpressionsProof qualified
import StructuralCodecProof qualified
import System.Environment (getArgs, withArgs)

main :: IO ()
main = getArgs >>= \case
  "--behavior-report" : args -> withArgs args BehaviorOwnershipProof.runProof
  _ -> runAllProofs

runAllProofs :: IO ()
runAllProofs = do
  AggregateScalarsProof.runProof
  ScalarExpressionsProof.runProof
  BehaviorOwnershipProof.runProof
  ImportPlanningProof.runProof
  NominalScalarsProof.runProof
  StructuralCodecProof.runProof
  ReservationEvolutionProof.runProof
