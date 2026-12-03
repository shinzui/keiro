-- Consumer-owned behavioral witnesses. Created once; never overwritten.
module ReplayDisjointness.BoolUnderOr.BehaviorHoles (behaviorWitnesses) where

import Generated.ReplayDisjointness.BoolUnderOr.BehaviorContract

behaviorWitnesses :: [BehaviorWitness]
behaviorWitnesses =
  [ Pending (BehaviorKey "behavior-v1-0cffc133b755e243") -- BoolUnderOrDone x Start: required rejection
  , Pending (BehaviorKey "behavior-v1-259160592c4962c4") -- BoolUnderOrEmpty x Start: live transition
  , Pending (BehaviorKey "behavior-v1-3fcf44729e6cbdfd") -- BoolUnderOrDone x Decide: required rejection
  , Pending (BehaviorKey "behavior-v1-616e846297afe4d6") -- BoolUnderOrOpen x Decide: live transition
  , Pending (BehaviorKey "behavior-v1-a4014723f9fac0e3") -- BoolUnderOrOpen x Start: required rejection
  , Pending (BehaviorKey "behavior-v1-afb3b1f1dfb6d360") -- BoolUnderOrEmpty x Decide: required rejection
  , Pending (BehaviorKey "behavior-v1-e966c113020a10e6") -- BoolUnderOrOpen x Decide: live transition
  ]