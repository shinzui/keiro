module Wrapper.Bindings
  ( countBinding,
    countCases,
  )
where

import Data.List.NonEmpty (NonEmpty (..))
import Generated.NaturalWrapperWrites.Structural.Shape.Count qualified as Shape
import Keiro.Codec.Structural (FixtureCases (..), StructuralBinding (..))
import Wrapper.Domain (Count, count, countValue)

countBinding :: StructuralBinding Count Shape.CountShape
countBinding =
  StructuralBinding
    { bindingToShape = Shape.Count . countValue,
      bindingFromShape = \(Shape.Count value) -> count value
    }

countCases :: FixtureCases Count
countCases = FixtureCases (("zero", count 0) :| [("one", count 1), ("above-word", count (2 ^ (130 :: Int)))])
