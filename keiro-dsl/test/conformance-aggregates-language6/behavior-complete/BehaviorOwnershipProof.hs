{-# LANGUAGE OverloadedRecordDot #-}

module BehaviorOwnershipProof (runProof) where

import BehaviorComplete.Journey.BehaviorHoles (behaviorWitnesses)
import Control.Monad (forM_, unless)
import Data.Aeson qualified as Aeson
import Data.ByteString.Lazy.Char8 qualified as BL
import Data.Text qualified as T
import Data.Text.IO qualified as TIO
import Generated.BehaviorComplete.Journey.BehaviorContract
import System.Environment (getArgs)
import System.Exit (exitFailure)

runProof :: IO ()
runProof = do
  arguments <- getArgs
  let report = behaviorCoverageReport behaviorWitnesses
      jsonOutput = "--format=json" `elem` arguments || ["--format", "json"] `isSubsequenceOf` arguments
      failOnUnverified = "--fail-on-unverified" `elem` arguments
      conformancePassed = behaviorConformancePassedWith failOnUnverified report
  if jsonOutput
    then BL.putStrLn (Aeson.encode report)
    else TIO.putStr (renderBehaviorConformanceText report)
  -- The labelled checks run only in the suite's default mode, so the JSON and
  -- strict report entry points keep their exact output.
  if null arguments
    then do
      let rendered = renderBehaviorConformanceText report
          checks =
            [ ("behavior-complete report has no pending, missing, duplicate, stale or failed obligation", behaviorConformancePassedWith False report),
              ("behavior-complete reconciles 19 filled obligations, 17 verified and 2 unverified", (length report.filled, length report.verified, length report.unverified) == (19, 17, 2)),
              ("behavior-complete strict mode refuses its unverified witnesses", not (behaviorConformancePassedWith True report)),
              ("behavior-complete text report states its filled, verified and unverified counts", all (`elem` T.lines rendered) ["filled: 19", "verified: 17", "unverified: 2"])
            ]
      forM_ checks $ \(label, passed) ->
        putStrLn ((if passed then "PASS  " else "FAIL  ") <> label)
      unless (all snd checks) exitFailure
    else if conformancePassed then pure () else exitFailure

isSubsequenceOf :: (Eq value) => [value] -> [value] -> Bool
isSubsequenceOf [] _ = True
isSubsequenceOf _ [] = False
isSubsequenceOf expected@(first : rest) (value : values)
  | first == value = isSubsequenceOf rest values
  | otherwise = isSubsequenceOf expected values
