-- Consumer-owned behavioral witnesses. Created once; never overwritten.
module ReplayDisjointness.TextPair.BehaviorHoles (behaviorWitnesses) where

import Generated.ReplayDisjointness.TextPair.BehaviorContract

behaviorWitnesses :: [BehaviorWitness]
behaviorWitnesses =
  [ Pending (BehaviorKey "behavior-v1-21d07c1f154c7694") -- TextPairEmpty x Decide: required rejection
  , Pending (BehaviorKey "behavior-v1-35fc85fa1e77d957") -- TextPairOpen x Start: required rejection
  , Pending (BehaviorKey "behavior-v1-584f48d63618d2e2") -- TextPairOpen x Decide: live transition
  , Pending (BehaviorKey "behavior-v1-7af54792afc23b3f") -- TextPairDone x Start: required rejection
  , Pending (BehaviorKey "behavior-v1-a95169b236ca19ea") -- TextPairEmpty x Start: live transition
  , Pending (BehaviorKey "behavior-v1-b46fd97324dd0af7") -- TextPairOpen x Decide: live transition
  , Pending (BehaviorKey "behavior-v1-b71db49b87ef6a01") -- TextPairDone x Decide: required rejection
  ]