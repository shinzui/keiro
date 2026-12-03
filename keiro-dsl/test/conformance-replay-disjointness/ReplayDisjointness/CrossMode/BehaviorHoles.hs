-- Consumer-owned behavioral witnesses. Created once; never overwritten.
module ReplayDisjointness.CrossMode.BehaviorHoles (behaviorWitnesses) where

import Generated.ReplayDisjointness.CrossMode.BehaviorContract

behaviorWitnesses :: [BehaviorWitness]
behaviorWitnesses =
  [ Pending (BehaviorKey "behavior-v1-2f9c1bdbdddb7e85") -- CrossModeDone x Decide: required rejection
  , Pending (BehaviorKey "behavior-v1-41ee8c44a74aff98") -- CrossModeEmpty x Decide: required rejection
  , Pending (BehaviorKey "behavior-v1-51e8a5f5bff7fc4b") -- CrossModeOpen x Start: required rejection
  , Pending (BehaviorKey "behavior-v1-5e095ff4dd276b00") -- CrossModeOpen x Decide: replay-only transition
  , Pending (BehaviorKey "behavior-v1-8936cd72a8dee8a8") -- CrossModeOpen x Decide: live transition
  , Pending (BehaviorKey "behavior-v1-e842de4d2d790e88") -- CrossModeEmpty x Start: live transition
  , Pending (BehaviorKey "behavior-v1-f04402542c8fc1ab") -- CrossModeDone x Start: required rejection
  ]