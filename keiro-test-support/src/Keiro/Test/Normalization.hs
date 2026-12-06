-- | Normalization and replay checks for currently admitted wire forms.
module Keiro.Test.Normalization
  ( NormalizationFailure (..),
    checkNormalizationLaw,
  )
where

import Data.Text (Text)

-- | Failures for a codec whose decoder intentionally admits non-canonical wire
-- forms. The law covers normalization, the whole domain round trip, and replay
-- of the raw historical chain versus its canonical replacement.
data NormalizationFailure
  = NonCanonicalDecodeFailed Text
  | CanonicalEncodingMismatch
  | CanonicalDecodeFailed Text
  | DomainRoundTripFailed
  | NonCanonicalReplayFailed Text
  | CanonicalReplayFailed Text
  | NormalizedReplayDiverged
  deriving stock (Eq, Show)

-- | Check the shared normalization law for one non-canonical wire value.
--
-- The supplied replay function receives raw wire values, so a generated harness
-- can exercise its real parser and transducer rather than proving equality only
-- after both inputs have already been normalized.
checkNormalizationLaw ::
  (Eq wire, Eq domain, Eq observation) =>
  (wire -> Either Text domain) ->
  (domain -> wire) ->
  ([wire] -> Either Text observation) ->
  [wire] ->
  wire ->
  wire ->
  [wire] ->
  [NormalizationFailure]
checkNormalizationLaw decode encode replay prefix nonCanonical canonical suffix =
  case decode nonCanonical of
    Left problem -> [NonCanonicalDecodeFailed problem]
    Right decoded ->
      [CanonicalEncodingMismatch | encode decoded /= canonical]
        <> case decode canonical of
          Left problem -> [CanonicalDecodeFailed problem]
          Right canonicalDomain ->
            [DomainRoundTripFailed | canonicalDomain /= decoded || decode (encode decoded) /= Right decoded]
              <> replayFailures
  where
    replayFailures = case (replay (prefix <> [nonCanonical] <> suffix), replay (prefix <> [canonical] <> suffix)) of
      (Left problem, _) -> [NonCanonicalReplayFailed problem]
      (_, Left problem) -> [CanonicalReplayFailed problem]
      (Right historical, Right normalized) -> [NormalizedReplayDiverged | historical /= normalized]
