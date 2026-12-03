-- Consumer-owned behavioral witnesses. Created once; never overwritten.
module InitialGuardedPair.RegisterSplit.BehaviorHoles (behaviorWitnesses) where

import Generated.InitialGuardedPair.RegisterSplit.BehaviorContract

behaviorWitnesses :: [BehaviorWitness]
behaviorWitnesses =
  [ Pending (BehaviorKey "behavior-v1-535d3a8b23dd059f") -- RegisterSplitOpen x Decide: live transition
  , Pending (BehaviorKey "behavior-v1-6d4965c889f3e690") -- RegisterSplitOpen x Decide: live transition
  , Pending (BehaviorKey "behavior-v1-d0137d1cde480914") -- RegisterSplitDone x Decide: required rejection
  ]