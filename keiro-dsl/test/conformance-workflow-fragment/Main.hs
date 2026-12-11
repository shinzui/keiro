{-# LANGUAGE OverloadedRecordDot #-}

module Main (main) where

import Keiro.Workflow.Types qualified as Identity
import Control.Monad (when)
import Data.Aeson qualified as Aeson
import Data.Map.Strict qualified as Map
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as Text
import Effectful (Eff, runPureEff)
import Generated.ExamplesPack.ExamplesFlows.FragmentFacts (FragmentFacts (..), fragmentFacts)
import Keiro.Workflow qualified as Workflow
import Keiro.Workflow.Recording
import Test.Hspec

main :: IO ()
main = hspec $ describe "workflow fragment conformance" $ do
  it "records every declared operation in order, including the nested patch step" $ do
    let recording = run body
    recording.end `shouldBe` RecordingCompleted ()
    declaredEncounters `shouldBe` Right (map encounter recording.labels)

  it "detects reordering across kinds even though the same keys are present" $ do
    let recording = run (review *> classify *> audit)
    recording.end `shouldBe` RecordingCompleted ()
    declaredEncounters `shouldNotBe` Right (map encounter recording.labels)

  it "detects a renamed label even though the kinds and count agree" $ do
    let recording = run (Workflow.step (Workflow.StepName "examples-changed") (pure ()) *> review *> audit)
    recording.end `shouldBe` RecordingCompleted ()
    declaredEncounters `shouldNotBe` Right (map encounter recording.labels)
  where
    encounter label = (label.kind, label.key)
    run = runPureEff . recordWorkflow options

options :: RecordingOptions
options =
  (defaultRecordingOptions (requireWorkflowName "fixture.agent-run") (requireWorkflowId "test"))
    { -- The instance is past its first run, so its journal holds the patch set
      -- recorded then; as at runtime, a fresh patch decision reads that set.
      journal =
        Map.fromList
          [ (Identity.patchSetStepName, Aeson.toJSON ["examples-audit-v1" :: Text]),
            ("examples-review", Aeson.toJSON ())
          ],
      activePatches = Set.singleton (Workflow.PatchId "examples-audit-v1")
    }

body, classify, review, audit :: Eff '[Workflow.Workflow] ()
body = classify *> review *> audit
classify = Workflow.step (Workflow.StepName "examples-classify") (pure ())
review = Workflow.awaitStep (Workflow.StepName "examples-review") (error "preloaded await armed")
audit = do
  enabled <- Workflow.patch (Workflow.PatchId "examples-audit-v1")
  when enabled (Workflow.step (Workflow.StepName "examples-audit") (pure ()))

declaredEncounters :: Either Text [(RecordedKind, Text)]
declaredEncounters = traverse parseTag tags
  where
    tags =
      [ tag
      | bodyTag <- fragmentFacts.body,
        tag <- Text.split (\c -> c == '(' || c == ')' || c == ',') (Text.pack bodyTag),
        not (Text.null tag)
      ]
    parseTag tag = case Text.breakOn ":" tag of
      ("step", key) -> Right (RecordedStep, Text.drop 1 key)
      ("await", key) -> Right (RecordedAwait, Text.drop 1 key)
      ("patch", _) -> Right (RecordedPatch, tag)
      _ -> Left tag

requireWorkflowName :: Text.Text -> Identity.WorkflowName
requireWorkflowName = either (error . show) (\checked -> checked) . Identity.mkWorkflowDefinitionName

requireWorkflowId :: Text.Text -> Identity.WorkflowId
requireWorkflowId = either (error . show) (\checked -> checked) . Identity.mkWorkflowId
