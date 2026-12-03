-- Consumer-owned behavioral witnesses. Created once; never overwritten.
module ReplayDisjointness.CommandOnly.BehaviorHoles (behaviorWitnesses) where

import Generated.ReplayDisjointness.CommandOnly.BehaviorContract

behaviorWitnesses :: [BehaviorWitness]
behaviorWitnesses =
  [ Pending (BehaviorKey "behavior-v1-01ebb8437242b938") -- CommandOnlyEmpty x Decide: required rejection
  , Pending (BehaviorKey "behavior-v1-0e46dbefeb4aa8a5") -- CommandOnlyDone x Decide: required rejection
  , Pending (BehaviorKey "behavior-v1-589326f079810e4b") -- CommandOnlyDone x Start: required rejection
  , Pending (BehaviorKey "behavior-v1-9ca548568c799d2a") -- CommandOnlyOpen x Decide: live transition
  , Pending (BehaviorKey "behavior-v1-c8efde557e82e01d") -- CommandOnlyOpen x Decide: live transition
  , Pending (BehaviorKey "behavior-v1-d0a31e940d7be654") -- CommandOnlyEmpty x Start: live transition
  , Pending (BehaviorKey "behavior-v1-d45877df3a256aeb") -- CommandOnlyOpen x Start: required rejection
  ]