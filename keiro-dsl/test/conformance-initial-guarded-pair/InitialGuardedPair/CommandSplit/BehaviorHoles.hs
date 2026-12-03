-- Consumer-owned behavioral witnesses. Created once; never overwritten.
module InitialGuardedPair.CommandSplit.BehaviorHoles (behaviorWitnesses) where

import Generated.InitialGuardedPair.CommandSplit.BehaviorContract

behaviorWitnesses :: [BehaviorWitness]
behaviorWitnesses =
  [ Pending (BehaviorKey "behavior-v1-0e36303cd1fe47b3") -- CommandSplitOpen x Decide: live transition
  , Pending (BehaviorKey "behavior-v1-49f9f9472b099572") -- CommandSplitOpen x Decide: live transition
  , Pending (BehaviorKey "behavior-v1-8796a388e3cb7df5") -- CommandSplitSlow x Decide: required rejection
  , Pending (BehaviorKey "behavior-v1-92da574ab4931164") -- CommandSplitFast x Decide: required rejection
  ]