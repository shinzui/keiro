-- | Consumer-owned Natural wrappers for the Keiki API proof. The constructors
-- are private, so the proof can use the arithmetic only through the witnesses
-- exported here. 'Level' has a 'Num' instance on purpose: its partial
-- subtraction must never decide a floored difference. 'Gap' has none.
module Keiro.Dsl.NaturalWrapperTypes
  ( Level,
    level,
    levelWitness,
    Gap,
    gap,
    gapWitness,
    Percentage,
    percentageIsValid,
    percentageWitness,
  )
where

import Keiki.Core (NaturalWitness, naturalWitness)
import Numeric.Natural (Natural)

newtype Level = Level Natural
  deriving stock (Eq, Show)
  deriving newtype (Num)

level :: Natural -> Level
level = Level

levelWitness :: NaturalWitness Level
levelWitness = naturalWitness

newtype Gap = Gap Natural
  deriving stock (Eq, Show)

gap :: Natural -> Gap
gap = Gap

gapWitness :: NaturalWitness Gap
gapWitness = naturalWitness

-- | An ineligible type: its owner allows no more than 100, yet its storage
-- still lets a witness be declared. Only the owner's own law check finds it.
newtype Percentage = Percentage Natural
  deriving stock (Eq, Show)

percentageIsValid :: Percentage -> Bool
percentageIsValid (Percentage value) = value <= 100

percentageWitness :: NaturalWitness Percentage
percentageWitness = naturalWitness
