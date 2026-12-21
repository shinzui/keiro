module Wrapper.Bindings
  ( countBinding,
    countCases,
    gapBinding,
    gapCases,
    levelBinding,
    levelCases,
    revisionBinding,
    revisionCases,
  )
where

import Data.List.NonEmpty (NonEmpty (..))
import Generated.NaturalWrapperWrites.Structural.Shape.Count qualified as CountShape
import Generated.NaturalWrapperWrites.Structural.Shape.Gap qualified as GapShape
import Generated.NaturalWrapperWrites.Structural.Shape.Level qualified as LevelShape
import Generated.NaturalWrapperWrites.Structural.Shape.Revision qualified as RevisionShape
import Keiro.Codec.Structural (FixtureCases (..), StructuralBinding (..))
import Wrapper.Domain

countBinding :: StructuralBinding Count CountShape.CountShape
countBinding =
  StructuralBinding
    { bindingToShape = CountShape.Count . countValue,
      bindingFromShape = \(CountShape.Count value) -> count value
    }

countCases :: FixtureCases Count
countCases = FixtureCases (("zero", count 0) :| [("one", count 1), ("above-word", count (2 ^ (130 :: Int)))])

levelBinding :: StructuralBinding Level LevelShape.LevelShape
levelBinding =
  StructuralBinding
    { bindingToShape = LevelShape.Level . levelValue,
      bindingFromShape = \(LevelShape.Level value) -> level value
    }

levelCases :: FixtureCases Level
levelCases = FixtureCases (("zero", level 0) :| [("one", level 1), ("above-word", level (2 ^ (130 :: Int)))])

gapBinding :: StructuralBinding Gap GapShape.GapShape
gapBinding =
  StructuralBinding
    { bindingToShape = GapShape.Gap . gapValue,
      bindingFromShape = \(GapShape.Gap value) -> gap value
    }

gapCases :: FixtureCases Gap
gapCases = FixtureCases (("zero", gap 0) :| [("one", gap 1), ("above-word", gap (2 ^ (130 :: Int)))])

revisionBinding :: StructuralBinding Revision RevisionShape.RevisionShape
revisionBinding =
  StructuralBinding
    { bindingToShape = RevisionShape.Revision . revisionValue,
      bindingFromShape = \(RevisionShape.Revision value) -> revision value
    }

revisionCases :: FixtureCases Revision
revisionCases = FixtureCases (("zero", revision 0) :| [("one", revision 1), ("above-word", revision (2 ^ (130 :: Int)))])
