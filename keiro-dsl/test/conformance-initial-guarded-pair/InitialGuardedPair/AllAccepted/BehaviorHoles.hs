-- Consumer-owned behavioral witnesses. Created once; never overwritten.
module InitialGuardedPair.AllAccepted.BehaviorHoles (behaviorWitnesses) where

import Generated.InitialGuardedPair.AllAccepted.BehaviorContract

behaviorWitnesses :: [BehaviorWitness]
behaviorWitnesses =
  [ Pending (BehaviorKey "behavior-v1-1fd42a983ffb8749") -- AllAcceptedOpen x Finish: live transition
  , Pending (BehaviorKey "behavior-v1-4a25c029ac5b0030") -- AllAcceptedDone x Finish: required rejection
  ]