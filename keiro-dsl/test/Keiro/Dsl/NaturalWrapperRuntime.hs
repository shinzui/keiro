{-# LANGUAGE BlockArguments #-}
{-# LANGUAGE DataKinds #-}
{-# LANGUAGE QualifiedDo #-}
{-# LANGUAGE TemplateHaskell #-}
{-# LANGUAGE TypeApplications #-}

-- | A proof against the public Keiki API that the checked Natural arithmetic
-- generated aggregates rely on is exact, floored at zero and visible to the
-- solver. The machine uses the constructor derivation and the builder that
-- generated transducers use, and the owner types keep their constructors
-- private in "Keiro.Dsl.NaturalWrapperTypes".
module Keiro.Dsl.NaturalWrapperRuntime (naturalWrapperRuntimeSpec) where

import Control.Monad (forM_)
import Data.Proxy (Proxy (..))
import GHC.Generics (Generic)
import Keiki.Builder ((=:))
import Keiki.Builder qualified as B
import Keiki.Core (HsPred, RegFile (..), SymTransducer)
import Keiki.Core qualified as K
import Keiki.Generics.TH (deriveAggregateCtorsAll, deriveWireCtorsAll)
import Keiki.Symbolic qualified as S
import Keiro.Dsl.NaturalWrapperTypes
import Numeric.Natural (Natural)
import Test.Hspec

data AssessData = AssessData {target :: !Level}
  deriving stock (Generic, Eq, Show)

data AssessmentCommand = Assess !AssessData
  deriving stock (Generic, Eq, Show)

data AssessedData = AssessedData {target :: !Level}
  deriving stock (Generic, Eq, Show)

data AssessmentEvent = Assessed !AssessedData
  deriving stock (Generic, Eq, Show)

data AssessmentVertex = Assessing
  deriving stock (Generic, Eq, Ord, Show, Enum, Bounded)

type AssessmentRegs = '[ '("high", Level), '("next", Level), '("delta", Level), '("gapSize", Gap)]

$(deriveAggregateCtorsAll ''AssessmentCommand ''AssessmentRegs)

$(deriveWireCtorsAll ''AssessmentEvent)

registers :: Natural -> RegFile AssessmentRegs
registers high =
  RCons (Proxy @"high") (level high) $
    RCons (Proxy @"next") (level 0) $
      RCons (Proxy @"delta") (level 0) $
        RCons (Proxy @"gapSize") (gap 0) RNil

machine :: SymTransducer (HsPred AssessmentRegs AssessmentCommand) AssessmentRegs AssessmentVertex AssessmentCommand AssessmentEvent
machine =
  B.buildTransducer Assessing (registers 0) (const False) do
    B.from Assessing do
      B.onCmd inCtorAssess $ \d -> B.do
        B.slot @"next" =: K.addNatural levelWitness (B.reg @"high") (K.buildNatural levelWitness (K.lit 1))
        B.slot @"delta" =: K.subNatural levelWitness d.target (B.reg @"high")
        B.slot @"gapSize" =: K.buildNatural gapWitness (K.tsub (K.readNatural levelWitness d.target) (K.readNatural levelWitness (B.reg @"high")))
        B.emit wireAssessed (AssessedTermFields {target = d.target})
        B.goto Assessing

observe :: RegFile AssessmentRegs -> (Level, Level, Level, Gap)
observe file = (file K.! #high, file K.! #next, file K.! #delta, file K.! #gapSize)

naturalWrapperRuntimeSpec :: Spec
naturalWrapperRuntimeSpec = describe "Keiki Natural wrapper arithmetic" $ do
  it "passes default transducer validation" $
    K.validateTransducer K.defaultValidationOptions machine `shouldBe` []

  it "floors differences at zero in execution and replay, whatever Num says" $
    forM_ [(5, 3), (3, 3), (2, 3), (0, 0), (2 ^ (130 :: Int), 3)] $ \(wanted, high) -> do
      let difference = fromInteger (max 0 (toInteger wanted - toInteger high))
          expected = (level high, level (high + 1), level difference, gap difference)
          start = (Assessing, registers high)
      case K.step machine start (Assess (AssessData {target = level wanted})) of
        Nothing -> expectationFailure "the assessment did not step"
        Just (_, forward, events) -> do
          observe forward `shouldBe` expected
          fmap (observe . snd) (K.applyEventsEither machine start events) `shouldBe` Right expected

  it "tells a lossless wrapper from a bounded one by the owner's invariant" $ do
    forM_ [0, 1, 100, 101, 2 ^ (130 :: Int)] $ \number -> do
      K.checkNaturalWitnessValue levelWitness (level number) `shouldBe` Right ()
      K.checkNaturalWitnessNatural levelWitness (const True) number `shouldBe` Right (level number)
    let percentage = K.checkNaturalWitnessNatural percentageWitness percentageIsValid
    fmap (K.checkNaturalWitnessValue percentageWitness) (percentage 100) `shouldBe` Right (Right ())
    percentage 101 `shouldBe` Left K.NaturalWitnessRejectedNatural

  it "translates the arithmetic exactly and proves the floor" $ do
    let high = B.reg @"high"
        wanted = K.inpCtor inCtorAssess #target
        readHigh = K.readNatural levelWitness high
        readWanted = K.readNatural levelWitness wanted
        result = K.readNatural gapWitness (K.buildNatural gapWitness (K.tsub readWanted readHigh))
        delta = K.readNatural levelWitness (K.subNatural levelWitness wanted high)
        next = K.readNatural levelWitness (K.addNatural levelWitness high (K.buildNatural levelWitness (K.lit 1)))
        guarded = K.PAnd (K.PInCtor inCtorAssess)
        zero = K.lit (0 :: Natural)
        proves label verdict predicate = do
          (label, S.predicateTranslationReport predicate) `shouldBe` (label :: String, S.ExactTranslation)
          verified <- S.verifyPredicate predicate
          (label, verified) `shouldBe` (label, verdict)
        claim :: String -> HsPred AssessmentRegs AssessmentCommand -> HsPred AssessmentRegs AssessmentCommand -> Expectation
        claim label branch conclusion = do
          proves (label <> " branch") S.VerifiedSatisfiable (guarded branch)
          proves (label <> " violation") S.VerifiedUnsatisfiable (guarded (K.PAnd branch (K.pnot conclusion)))
    claim "increment" K.PTop (next K..== (readHigh K..+ K.lit 1))
    forM_ [("gap", result), ("delta", delta)] $ \(label, value) -> do
      claim (label <> " floor") (readWanted K..<= readHigh) (value K..== zero)
      claim (label <> " difference") (readWanted K..> readHigh) ((value K..+ readHigh) K..== readWanted)
      let twoMinusThree = K.PAnd (readWanted K..== K.lit 2) (readHigh K..== K.lit 3)
      proves (label <> " of 2 and 3 positive") S.VerifiedUnsatisfiable (guarded (K.PAnd twoMinusThree (value K..> zero)))
      proves (label <> " of 2 and 3 zero") S.VerifiedSatisfiable (guarded (K.PAnd twoMinusThree (value K..== zero)))
