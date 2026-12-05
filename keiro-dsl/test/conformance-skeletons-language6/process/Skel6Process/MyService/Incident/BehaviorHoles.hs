-- Consumer-owned behavioral witnesses. Created once; never overwritten.
module Skel6Process.MyService.Incident.BehaviorHoles (behaviorWitnesses) where

import Skel6Process.Generated.MyService.Incident.BehaviorContract

behaviorWitnesses :: [BehaviorWitness]
behaviorWitnesses =
  [ Pending (BehaviorKey "behavior-v1-43a1defcdca5cffc") -- IncidentOpen x AcknowledgeIncident: live transition
  ]