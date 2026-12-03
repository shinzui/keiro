-- Consumer-owned behavioral witnesses. Created once; never overwritten.
module InitialGuardedPair.SilentSibling.BehaviorHoles (behaviorWitnesses) where

import Generated.InitialGuardedPair.SilentSibling.BehaviorContract

behaviorWitnesses :: [BehaviorWitness]
behaviorWitnesses =
  [ Pending (BehaviorKey "behavior-v1-7cdb2ec22234a4d5") -- SilentSiblingDone x Touch: required rejection
  , Pending (BehaviorKey "behavior-v1-c72351821a229de1") -- SilentSiblingOpen x Touch: live transition
  , Pending (BehaviorKey "behavior-v1-ef7e44b68f5131fb") -- SilentSiblingOpen x Touch: live transition
  ]