-- Consumer-owned behavioral witnesses. Created once; never overwritten.
module ReplayDisjointness.NaturalSplit.BehaviorHoles (behaviorWitnesses) where

import Generated.ReplayDisjointness.NaturalSplit.BehaviorContract

behaviorWitnesses :: [BehaviorWitness]
behaviorWitnesses =
  [ Pending (BehaviorKey "behavior-v1-389d61d60885a1e9") -- NaturalSplitOpen x Decide: live transition
  , Pending (BehaviorKey "behavior-v1-405e529e248bc7e4") -- NaturalSplitEmpty x Decide: required rejection
  , Pending (BehaviorKey "behavior-v1-4349906ec43c9f95") -- NaturalSplitOpen x Decide: live transition
  , Pending (BehaviorKey "behavior-v1-8189371618219b6f") -- NaturalSplitDone x Start: required rejection
  , Pending (BehaviorKey "behavior-v1-8912766b89654ab2") -- NaturalSplitEmpty x Start: live transition
  , Pending (BehaviorKey "behavior-v1-a80702155d5e7811") -- NaturalSplitDone x Decide: required rejection
  , Pending (BehaviorKey "behavior-v1-f1485aceb7ef73a7") -- NaturalSplitOpen x Start: required rejection
  ]