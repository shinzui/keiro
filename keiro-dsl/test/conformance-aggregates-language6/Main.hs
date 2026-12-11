module Main (main) where

import AggregateScalarsProof qualified
import BehaviorOwnershipProof qualified
import Conformance.Structural.CodecCompareProof qualified as CodecCompareProof
import ImportPlanningProof qualified
import NominalScalarsProof qualified
import ReservationEvolutionProof qualified
import ScalarExpressionsProof qualified
import StructuralCodecProof qualified
import System.Environment (getArgs, withArgs)
import System.IO (BufferMode (LineBuffering), hSetBuffering, stdout)

main :: IO ()
main = do
  -- Proofs report failures on stderr and labels on stdout. When stdout is a
  -- pipe it is block-buffered, and a flush can end mid-line just before a
  -- stderr message, gluing the two; the mutation scripts match whole lines.
  hSetBuffering stdout LineBuffering
  getArgs >>= dispatch

dispatch :: [String] -> IO ()
dispatch = \case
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
  CodecCompareProof.runProof
  ReservationEvolutionProof.runProof
