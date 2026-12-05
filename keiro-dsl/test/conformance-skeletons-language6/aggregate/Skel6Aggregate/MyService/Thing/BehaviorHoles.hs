-- Consumer-owned behavioral witnesses. Created once; never overwritten.
module Skel6Aggregate.MyService.Thing.BehaviorHoles (behaviorWitnesses) where

import Skel6Aggregate.Generated.MyService.Thing.BehaviorContract

behaviorWitnesses :: [BehaviorWitness]
behaviorWitnesses =
  [ Pending (BehaviorKey "behavior-v1-9879aa7cdadb6004") -- ThingDone x DoThing: required rejection
  , Pending (BehaviorKey "behavior-v1-c1b356b00484077a") -- ThingPending x DoThing: live transition
  ]