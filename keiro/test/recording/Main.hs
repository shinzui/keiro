{-# LANGUAGE OverloadedRecordDot #-}

module Main (main) where

import Control.Exception (evaluate)
import Data.Aeson qualified as Aeson
import Data.Map.Strict qualified as Map
import Data.Set qualified as Set
import Effectful (Eff, runPureEff)
import Keiro.Workflow qualified as Workflow
import Keiro.Workflow.Recording
import Test.Hspec

main :: IO ()
main = hspec $ describe "Workflow recording" $ do
  it "completes with a preloaded await and traces steps and await in order" $ do
    let recording = runPureEff (recordWorkflow options {journal = Map.singleton "review" (Aeson.toJSON (2 :: Int))} body)
    recording.end `shouldBe` RecordingCompleted 6
    recording.labels
      `shouldBe` [ RecordedLabel RecordedStep "first" False,
                   RecordedLabel RecordedAwait "review" True,
                   RecordedLabel RecordedStep "last" False
                 ]
    recordedKeys recording `shouldBe` ["first", "review", "last"]

  it "suspends at an unresolved await without arming it" $ do
    let recording = runPureEff (recordWorkflow options body)
    recording.end `shouldBe` RecordingSuspended (Workflow.StepName "review")
    recording.labels `shouldBe` [RecordedLabel RecordedStep "first" False, RecordedLabel RecordedAwait "review" False]

  it "traces repeated encounters and reuses the first result" $ do
    let recording = runPureEff $ recordWorkflow options $ do
          first <- Workflow.step (Workflow.StepName "same") (pure (7 :: Int))
          second <- Workflow.step (Workflow.StepName "same") (error "replayed step ran")
          pure (first, second :: Int)
    recording.end `shouldBe` RecordingCompleted (7, 7)
    recording.labels `shouldBe` [RecordedLabel RecordedStep "same" False, RecordedLabel RecordedStep "same" True]
    recordedKeys recording `shouldBe` ["same"]

  it "skips preloaded step actions" $ do
    let preload = options {journal = Map.singleton "saved" (Aeson.toJSON (42 :: Int))}
        recording = runPureEff $ recordWorkflow preload $ Workflow.step @_ @Int (Workflow.StepName "saved") (error "preloaded step ran")
    recording.end `shouldBe` RecordingCompleted 42
    recording.labels `shouldBe` [RecordedLabel RecordedStep "saved" True]

  it "uses the active patch set for fresh decisions and the journal for existing ones" $ do
    let active = options {activePatches = Set.singleton (Workflow.PatchId "p")}
        preloaded = active {journal = Map.singleton "patch:p" (Aeson.Bool False)}
        run config = runPureEff $ recordWorkflow config $ Workflow.patch (Workflow.PatchId "p")
    (run active).end `shouldBe` RecordingCompleted True
    (run options).end `shouldBe` RecordingCompleted False
    run preloaded `shouldBe` Recording (RecordingCompleted False) [RecordedLabel RecordedPatch "patch:p" True]

  it "decides fresh patches from the recorded patch set as the runtime does" $ do
    let patchId = Workflow.PatchId "p"
        run config = (runPureEff $ recordWorkflow config $ Workflow.patch patchId).end
        active = options {activePatches = Set.singleton patchId}
    -- A journal already past its first step never records the set, so a
    -- patch activated mid-flight stays off for this generation.
    run active {journal = Map.singleton "first" (Aeson.toJSON (1 :: Int))} `shouldBe` RecordingCompleted False
    -- The continuation seed alone still counts as a fresh journal.
    run active {journal = Map.singleton Workflow.continueSeedStepName Aeson.Null} `shouldBe` RecordingCompleted True
    -- The set the journal recorded wins over the deployment's active set.
    run options {journal = Map.singleton Workflow.patchSetStepName (Aeson.toJSON ["p" :: String])} `shouldBe` RecordingCompleted True
    evaluate (run options {journal = Map.singleton Workflow.patchSetStepName (Aeson.Bool True)}) `shouldThrow` \case
      Workflow.WorkflowStepDecodeError key _ -> key == Workflow.patchSetStepName
      _ -> False
    -- The recorded set is not a label.
    (runPureEff $ recordWorkflow active $ Workflow.patch patchId).labels
      `shouldBe` [RecordedLabel RecordedPatch "patch:p" False]

  it "reports malformed journal data as a workflow decode error" $ do
    let malformed = options {journal = Map.singleton "first" (Aeson.Bool True)}
    evaluate (runPureEff (recordWorkflow malformed body)) `shouldThrow` \case
      Workflow.WorkflowStepDecodeError "first" _ -> True
      _ -> False

  it "preserves an encoded continuation seed" $ do
    let recording = runPureEff $ recordWorkflow options $ do
          seed <- Workflow.step (Workflow.StepName "seed") (pure (5 :: Int))
          Workflow.continueAsNew seed :: Eff '[Workflow.Workflow] ()
    recording `shouldBe` Recording (RecordingContinuedAsNew (Aeson.toJSON (5 :: Int))) [RecordedLabel RecordedStep "seed" False]

  it "records a step before operations nested in its action" $ do
    let recording =
          runPureEff $
            recordWorkflow options $
              Workflow.step (Workflow.StepName "outer") $
                Workflow.step (Workflow.StepName "inner") (pure (2 :: Int))
    recordedKeys recording `shouldBe` ["outer", "inner"]

  it "supplies identity, generation and per-namespace ordinals" $ do
    let recording = runPureEff $ recordWorkflow options {generation = 3} $ do
          identity <- Workflow.currentWorkflow
          generation <- Workflow.currentRunGeneration
          first <- Workflow.freshOrdinal "item"
          second <- Workflow.freshOrdinal "item"
          other <- Workflow.freshOrdinal "other"
          pure (identity, generation, [first, second, other])
    recording.end `shouldBe` RecordingCompleted ((options.workflowName, options.workflowId), 3, [0, 1, 0])

options :: RecordingOptions
options =
  defaultRecordingOptions
    (either (error . show) id (Workflow.mkWorkflowName "recorded"))
    (either (error . show) id (Workflow.mkWorkflowId "fixture"))

body :: Eff '[Workflow.Workflow] Int
body = do
  first <- Workflow.step (Workflow.StepName "first") (pure (1 :: Int))
  review <- Workflow.awaitStep (Workflow.StepName "review") (error "await arm ran")
  lastValue <- Workflow.step (Workflow.StepName "last") (pure (3 :: Int))
  pure (first + review + lastValue)
