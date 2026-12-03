{-# LANGUAGE TypeFamilies #-}

-- | Internal operations shared by the durable and recording interpreters.
module Keiro.Workflow.Effect (Workflow (..)) where

import Data.Aeson qualified as Aeson
import Data.Text (Text)
import Effectful (Dispatch (Dynamic), DispatchOf, Effect)
import Keiro.Telemetry (Tracer)
import Keiro.Workflow.Types (PatchId, StepName, WorkflowId, WorkflowName)

-- | The durable workflow effect. Its operations are interpreted by
-- @runWorkflow@ and @runWorkflowWith@, which journal and replay them.
data Workflow :: Effect where
  -- | Run a side-effecting action under a name, journaling its result; on
  --     replay, return the recorded result without re-running the action.
  Step :: (Aeson.ToJSON a, Aeson.FromJSON a) => StepName -> m a -> Workflow m a
  -- | Return the awaited step's journaled result, or run the (idempotent)
  --     arming action once and suspend the run.
  Await :: (Aeson.FromJSON a) => StepName -> m () -> Workflow m a
  -- | The running workflow's identity (for keying wake sources).
  CurrentWorkflow :: Workflow m (WorkflowName, WorkflowId)
  -- | The journal generation this run is operating on.
  CurrentRunGeneration :: Workflow m Int
  -- | Explicit tracing policy of the current run, for durable wake sources.
  CurrentWorkflowTracer :: Workflow m (Maybe Tracer)
  -- | A per-run, per-namespace counter for deterministic ordinal step names.
  FreshOrdinal :: Text -> Workflow m Int
  -- | EP-48: snapshot the carried seed, rotate onto a fresh journal generation,
  --     and unwind this run; the next run/resume continues from the seed. Never
  --     returns to the caller within this run (result type is fully polymorphic).
  ContinueAsNew :: (Aeson.ToJSON s) => s -> Workflow m a
  -- | EP-49: decide and journal a cross-cutting branch — returns the stable
  --     'Bool' branch decision for the given patch. Fresh instances get 'True'
  --     (new branch); instances already in flight when the patch shipped get
  --     'False' (old branch). The decision is journaled on first encounter and
  --     replayed verbatim thereafter.
  Patch :: PatchId -> Workflow m Bool

type instance DispatchOf Workflow = Dynamic
