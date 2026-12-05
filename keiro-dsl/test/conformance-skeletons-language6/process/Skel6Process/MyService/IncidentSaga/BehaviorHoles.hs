-- Consumer-owned behavioral witnesses. Created once; never overwritten.
module Skel6Process.MyService.IncidentSaga.BehaviorHoles (behaviorWitnesses) where

import Skel6Process.Generated.MyService.IncidentSaga.BehaviorContract

behaviorWitnesses :: [BehaviorWitness]
behaviorWitnesses =
  [ Pending (BehaviorKey "behavior-v1-39876b35bef05367") -- IncidentSagaOpen x MarkTimerFired: live transition
  , Pending (BehaviorKey "behavior-v1-59ce3eb33346f9be") -- IncidentSagaOpen x NoteIncident: live transition
  ]