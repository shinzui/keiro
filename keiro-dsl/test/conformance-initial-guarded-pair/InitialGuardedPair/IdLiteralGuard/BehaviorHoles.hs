-- Consumer-owned behavioral witnesses. Created once; never overwritten.
module InitialGuardedPair.IdLiteralGuard.BehaviorHoles (behaviorWitnesses) where

import Generated.InitialGuardedPair.IdLiteralGuard.BehaviorContract

behaviorWitnesses :: [BehaviorWitness]
behaviorWitnesses =
  [ Pending (BehaviorKey "behavior-v1-001f79f742326679") -- IdLiteralGuardEmpty x Start: live transition
  , Pending (BehaviorKey "behavior-v1-2f252718c3a33f94") -- IdLiteralGuardDone x Start: required rejection
  , Pending (BehaviorKey "behavior-v1-9c3bbf79e119d073") -- IdLiteralGuardOpen x Decide: live transition
  , Pending (BehaviorKey "behavior-v1-aa587709ff36ddec") -- IdLiteralGuardOpen x Start: required rejection
  , Pending (BehaviorKey "behavior-v1-c4437732c7f764d8") -- IdLiteralGuardDone x Decide: required rejection
  , Pending (BehaviorKey "behavior-v1-e1f0016d3c3960fb") -- IdLiteralGuardEmpty x Decide: required rejection
  ]