{-# LANGUAGE OverloadedRecordDot #-}

-- | Run a workflow body with an in-memory journal and observe its journal keys.
module Keiro.Workflow.Recording
  ( RecordingOptions (..),
    defaultRecordingOptions,
    RecordedKind (..),
    RecordedLabel (..),
    RecordingEnd (..),
    Recording (..),
    recordWorkflow,
    recordedKeys,
  )
where

import Data.Aeson qualified as Aeson
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Set (Set)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as Text
import Effectful (Eff, (:>))
import Effectful.Dispatch.Dynamic (LocalEnv, localSeqUnlift, reinterpret)
import Effectful.Error.Static qualified as Error
import Effectful.Exception (throwIO)
import Effectful.State.Static.Local qualified as State
import Keiro.Workflow.Effect (Workflow (..))
import Keiro.Workflow.Types (PatchId, StepName (..), WorkflowError (..), WorkflowId, WorkflowName, patchStepName)

data RecordingOptions = RecordingOptions
  { workflowName :: !WorkflowName,
    workflowId :: !WorkflowId,
    generation :: !Int,
    activePatches :: !(Set PatchId),
    -- | Journal results supplied before the first encounter.
    journal :: !(Map Text Aeson.Value)
  }
  deriving stock (Eq, Show)

-- | Generation zero with no active patches and an empty journal.
defaultRecordingOptions :: WorkflowName -> WorkflowId -> RecordingOptions
defaultRecordingOptions name ident = RecordingOptions name ident 0 Set.empty Map.empty

data RecordedKind = RecordedStep | RecordedAwait | RecordedPatch
  deriving stock (Eq, Show)

data RecordedLabel = RecordedLabel
  { kind :: !RecordedKind,
    -- | The raw journal key, including any runtime prefix.
    key :: !Text,
    -- | A result for this key was already in the journal.
    replayed :: !Bool
  }
  deriving stock (Eq, Show)

data RecordingEnd a
  = RecordingCompleted a
  | RecordingSuspended !StepName
  | RecordingContinuedAsNew !Aeson.Value
  deriving stock (Eq, Show)

data Recording a = Recording
  { end :: !(RecordingEnd a),
    -- | Every step, await and patch reached, in encounter order.
    labels :: ![RecordedLabel]
  }
  deriving stock (Eq, Show)

data RecorderState = RecorderState
  { values :: !(Map Text Aeson.Value),
    encounters :: ![RecordedLabel],
    ordinals :: !(Map Text Int)
  }

-- | Trace the workflow operations reached by one invocation. Fresh steps run
-- their actions in the supplied effects. An unresolved await stops immediately
-- and leaves its arming action unevaluated.
recordWorkflow :: RecordingOptions -> Eff (Workflow : es) a -> Eff es (Recording a)
recordWorkflow options action = do
  (result, final) <-
    reinterpret
      (State.runState initial . Error.runErrorNoCallStack)
      (recordingHandler options)
      action
  let end = case result of
        Right value -> RecordingCompleted value
        Left (SuspendedOn stepName) -> RecordingSuspended stepName
        Left (ContinuedWith seed) -> RecordingContinuedAsNew seed
  pure (Recording end (reverse final.encounters))
  where
    initial = RecorderState options.journal [] Map.empty

data StopRecording
  = SuspendedOn !StepName
  | ContinuedWith !Aeson.Value
  deriving stock (Show)

recordingHandler ::
  (State.State RecorderState :> es, Error.Error StopRecording :> es) =>
  RecordingOptions ->
  LocalEnv localEs ->
  Workflow (Eff localEs) a ->
  Eff es a
recordingHandler options env = \case
  Step (StepName key) action -> do
    encounter RecordedStep key >>= \case
      Just value -> decodeStored key value
      Nothing -> do
        value <- Aeson.toJSON <$> localSeqUnlift env (\unlift -> unlift action)
        -- A nested step can have written this key while the action ran.
        State.gets (Map.lookup key . values) >>= \case
          Just existing -> decodeStored key existing
          Nothing -> storeValue key value >> decodeStored key value
  Await stepName@(StepName key) _ -> do
    encounter RecordedAwait key >>= \case
      Just value -> decodeStored key value
      Nothing -> Error.throwError (SuspendedOn stepName)
  Patch patchId -> do
    let key = patchStepName patchId
    encounter RecordedPatch key >>= \case
      Just value -> decodeStored key value
      Nothing -> do
        let active = Set.member patchId options.activePatches
        storeValue key (Aeson.toJSON active)
        pure active
  CurrentWorkflow -> pure (options.workflowName, options.workflowId)
  CurrentRunGeneration -> pure options.generation
  CurrentWorkflowTracer -> pure Nothing
  FreshOrdinal namespace -> State.state $ \st ->
    let ordinal = Map.findWithDefault 0 namespace st.ordinals
     in (ordinal, st {ordinals = Map.insert namespace (ordinal + 1) st.ordinals})
  ContinueAsNew seed -> Error.throwError (ContinuedWith (Aeson.toJSON seed))

encounter :: (State.State RecorderState :> es) => RecordedKind -> Text -> Eff es (Maybe Aeson.Value)
encounter kind key = State.state $ \st ->
  let stored = Map.lookup key st.values
      label = RecordedLabel kind key (maybe False (const True) stored)
   in (stored, st {encounters = label : st.encounters})

storeValue :: (State.State RecorderState :> es) => Text -> Aeson.Value -> Eff es ()
storeValue key value = State.modify $ \st -> st {values = Map.insert key value st.values}

-- | Distinct keys in first-encounter order.
recordedKeys :: Recording a -> [Text]
recordedKeys = distinct Set.empty . map (.key) . (.labels)
  where
    distinct _ [] = []
    distinct seen (key : keys)
      | Set.member key seen = distinct seen keys
      | otherwise = key : distinct (Set.insert key seen) keys

decodeStored :: (Aeson.FromJSON a) => Text -> Aeson.Value -> Eff es a
decodeStored key value = case Aeson.fromJSON value of
  Aeson.Success decoded -> pure decoded
  Aeson.Error message -> throwIO (WorkflowStepDecodeError key (Text.pack message))
