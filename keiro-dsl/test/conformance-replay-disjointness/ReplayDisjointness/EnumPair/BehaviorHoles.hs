-- Consumer-owned behavioral witnesses. Created once; never overwritten.
module ReplayDisjointness.EnumPair.BehaviorHoles (behaviorWitnesses) where

import Generated.ReplayDisjointness.EnumPair.BehaviorContract

behaviorWitnesses :: [BehaviorWitness]
behaviorWitnesses =
  [ Pending (BehaviorKey "behavior-v1-4982df74ea6a7ffc") -- EnumPairEmpty x Start: live transition
  , Pending (BehaviorKey "behavior-v1-6982cbdaf75e441f") -- EnumPairDone x Decide: required rejection
  , Pending (BehaviorKey "behavior-v1-736f393a8df0a11d") -- EnumPairOpen x Decide: live transition
  , Pending (BehaviorKey "behavior-v1-a96f6ece0d43fa44") -- EnumPairOpen x Decide: live transition
  , Pending (BehaviorKey "behavior-v1-aa822293b0018e9d") -- EnumPairOpen x Start: required rejection
  , Pending (BehaviorKey "behavior-v1-c4e628ad40ad6ebd") -- EnumPairDone x Start: required rejection
  , Pending (BehaviorKey "behavior-v1-e82f351b11f6ebc6") -- EnumPairEmpty x Decide: required rejection
  ]