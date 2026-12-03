-- Consumer-owned behavioral witnesses. Created once; never overwritten.
module ReplayDisjointness.BoolPair.BehaviorHoles (behaviorWitnesses) where

import Generated.ReplayDisjointness.BoolPair.BehaviorContract

behaviorWitnesses :: [BehaviorWitness]
behaviorWitnesses =
  [ Pending (BehaviorKey "behavior-v1-ad9ce5e838a5c887") -- BoolPairEmpty x Decide: required rejection
  , Pending (BehaviorKey "behavior-v1-b061aa52cb99cba8") -- BoolPairDone x Start: required rejection
  , Pending (BehaviorKey "behavior-v1-b8cc29603a8b4154") -- BoolPairDone x Decide: required rejection
  , Pending (BehaviorKey "behavior-v1-bc303bc240f21108") -- BoolPairOpen x Start: required rejection
  , Pending (BehaviorKey "behavior-v1-bd3300e022a147f0") -- BoolPairOpen x Decide: live transition
  , Pending (BehaviorKey "behavior-v1-de3ad56313f2d77f") -- BoolPairOpen x Decide: live transition
  , Pending (BehaviorKey "behavior-v1-f9312cfede2a0f0f") -- BoolPairEmpty x Start: live transition
  ]