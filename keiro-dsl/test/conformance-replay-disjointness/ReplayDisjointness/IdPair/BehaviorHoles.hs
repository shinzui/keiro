-- Consumer-owned behavioral witnesses. Created once; never overwritten.
module ReplayDisjointness.IdPair.BehaviorHoles (behaviorWitnesses) where

import Generated.ReplayDisjointness.IdPair.BehaviorContract

behaviorWitnesses :: [BehaviorWitness]
behaviorWitnesses =
  [ Pending (BehaviorKey "behavior-v1-05ea831539a46181") -- IdPairOpen x Decide: live transition
  , Pending (BehaviorKey "behavior-v1-154657004bd217c7") -- IdPairDone x Decide: required rejection
  , Pending (BehaviorKey "behavior-v1-2ed8263f8e3f9885") -- IdPairOpen x Start: required rejection
  , Pending (BehaviorKey "behavior-v1-72e99479b7da157e") -- IdPairEmpty x Decide: required rejection
  , Pending (BehaviorKey "behavior-v1-8db6810a351f3a18") -- IdPairEmpty x Start: live transition
  , Pending (BehaviorKey "behavior-v1-95ab328998335912") -- IdPairOpen x Decide: live transition
  , Pending (BehaviorKey "behavior-v1-d94c0732aef9e925") -- IdPairDone x Start: required rejection
  ]