-- Consumer-owned behavioral witnesses. Created once; never overwritten.
module InitialGuardedPair.EnumRegisterGuard.BehaviorHoles (behaviorWitnesses) where

import Generated.InitialGuardedPair.EnumRegisterGuard.BehaviorContract

behaviorWitnesses :: [BehaviorWitness]
behaviorWitnesses =
  [ Pending (BehaviorKey "behavior-v1-171bdeecf97318d1") -- EnumRegisterGuardEmpty x Decide: required rejection
  , Pending (BehaviorKey "behavior-v1-200a2e82331cf501") -- EnumRegisterGuardOpen x Decide: live transition
  , Pending (BehaviorKey "behavior-v1-2695f5efbcb568bd") -- EnumRegisterGuardEmpty x Start: live transition
  , Pending (BehaviorKey "behavior-v1-65ee747b485b4cee") -- EnumRegisterGuardOpen x Start: required rejection
  , Pending (BehaviorKey "behavior-v1-749b98a066775776") -- EnumRegisterGuardDone x Start: required rejection
  , Pending (BehaviorKey "behavior-v1-f974a43ce379b2b2") -- EnumRegisterGuardDone x Decide: required rejection
  ]