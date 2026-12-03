-- IR-68 characterization: which same-event guarded pairs does Keiki's default
-- validation report as InversionAmbiguity on the transducer Keiro generates?
--
-- Each aggregate in test/fixtures/replay-disjointness.keiro holds one pair of
-- transitions out of one state with the same first emitted event. This suite
-- pins Keiki's answer per pair. It imports the transducers directly: the
-- generated harnesses assert that validation is empty, which the reported
-- rows are meant to fail.
module Main (main) where

import Control.Monad (forM, unless)
import Data.List (isInfixOf)
import Generated.ReplayDisjointness.BoolPair.Transducer qualified as BoolPair
import Generated.ReplayDisjointness.BoolUnderOr.Transducer qualified as BoolUnderOr
import Generated.ReplayDisjointness.CommandOnly.Transducer qualified as CommandOnly
import Generated.ReplayDisjointness.CrossMode.Transducer qualified as CrossMode
import Generated.ReplayDisjointness.EnumPair.Transducer qualified as EnumPair
import Generated.ReplayDisjointness.IdPair.Transducer qualified as IdPair
import Generated.ReplayDisjointness.NaturalOverlap.Transducer qualified as NaturalOverlap
import Generated.ReplayDisjointness.NaturalSplit.Transducer qualified as NaturalSplit
import Generated.ReplayDisjointness.TextPair.Transducer qualified as TextPair
import Keiki.Core qualified as K
import System.Exit (exitFailure)

-- | What Keiki reports for one pair.
data Observed = Observed
  { ambiguities :: [String],
    others :: [String]
  }

observe :: (Bounded s, Enum s, Ord s, Show s) => K.SymTransducer (K.HsPred rs ci) rs s ci co -> Observed
observe transducer =
  Observed
    { ambiguities = [detail | K.InversionAmbiguity {K.tvwDetail = detail} <- warnings],
      others = [show warning | warning <- warnings, not (isAmbiguity warning)]
    }
  where
    warnings = K.validateTransducer K.defaultValidationOptions transducer
    isAmbiguity K.InversionAmbiguity {} = True
    isAmbiguity _ = False

-- | Expected verdict: 'Nothing' is clean; 'Just' is reported, with a fragment
-- the detail text must contain.
rows :: [(String, Maybe String, Observed)]
rows =
  [ ("bool-register-complement", Nothing, observe BoolPair.boolPairTransducer),
    ("enum-register-constructors", Just "field projection (TFieldProj)", observe EnumPair.enumPairTransducer),
    ("natural-register-disjoint-ranges", Nothing, observe NaturalSplit.naturalSplitTransducer),
    ("natural-register-overlapping-ranges", Just "satisfiable", observe NaturalOverlap.naturalOverlapTransducer),
    ("text-register-literals", Just "unsupported register carrier Text", observe TextPair.textPairTransducer),
    ("id-register-against-command-field", Just "field projection (TFieldProj)", observe IdPair.idPairTransducer),
    ("command-field-only", Just "input-field read (TInpCtorField)", observe CommandOnly.commandOnlyTransducer),
    ("bool-register-under-disjunction", Just "disjunction conjunct (POr)", observe BoolUnderOr.boolUnderOrTransducer),
    ("enum-register-live-and-replay-only", Nothing, observe CrossMode.crossModeTransducer)
  ]

main :: IO ()
main = do
  results <- forM rows $ \(label, expected, observed) -> do
    let verdict = case observed.ambiguities of
          [] -> "clean"
          details -> "InversionAmbiguity (" <> unwords details <> ")"
        agrees = case (expected, observed.ambiguities) of
          (Nothing, []) -> True
          (Just fragment, _ : _) -> any (fragment `isInfixOf`) observed.ambiguities
          _ -> False
    putStrLn ((if agrees then "PASS  " else "FAIL  ") <> label <> "  keiki: " <> verdict)
    mapM_ (\warning -> putStrLn ("      other warning: " <> warning)) observed.others
    pure agrees
  unless (and results) exitFailure
