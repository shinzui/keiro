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
