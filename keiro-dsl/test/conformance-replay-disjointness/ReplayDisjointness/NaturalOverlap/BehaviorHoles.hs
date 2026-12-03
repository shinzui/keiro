-- Consumer-owned behavioral witnesses. Created once; never overwritten.
module ReplayDisjointness.NaturalOverlap.BehaviorHoles (behaviorWitnesses) where

import Generated.ReplayDisjointness.NaturalOverlap.BehaviorContract

behaviorWitnesses :: [BehaviorWitness]
behaviorWitnesses =
  [ Pending (BehaviorKey "behavior-v1-6fe6943f5c9752df") -- NaturalOverlapEmpty x Decide: required rejection
  , Pending (BehaviorKey "behavior-v1-74c98403481ba7e2") -- NaturalOverlapOpen x Decide: live transition
  , Pending (BehaviorKey "behavior-v1-847aaf51e88a3d9c") -- NaturalOverlapDone x Decide: required rejection
  , Pending (BehaviorKey "behavior-v1-a17d937c313df085") -- NaturalOverlapOpen x Decide: live transition
  , Pending (BehaviorKey "behavior-v1-d61fb2a3b0926c70") -- NaturalOverlapOpen x Start: required rejection
  , Pending (BehaviorKey "behavior-v1-db316e9a36f934b0") -- NaturalOverlapDone x Start: required rejection
  , Pending (BehaviorKey "behavior-v1-f6e9de8219b2bddb") -- NaturalOverlapEmpty x Start: live transition
  ]