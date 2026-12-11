{-# LANGUAGE OverloadedRecordDot #-}

{- | Compiles and runs the module that @keiro-dsl scaffold --codec-comparison@
emits for 'Domain.ArtifactInfo' (plan 364 M4). Two historical codecs are
compared with the generated one over five JSON goldens: one delegates to the
generated codec and must report parity, and one spells a field differently and
must report the difference.
-}
module Conformance.Structural.CodecCompareProof (runProof) where

import Conformance.Structural.Domain qualified as Domain
import Control.Monad (forM_, unless)
import Data.Aeson (Value (..))
import Data.Aeson.KeyMap qualified as KeyMap
import Generated.StructuralConformance.ArtifactCatalog.Codec qualified as GeneratedCodec
import Generated.StructuralConformance.Structural.CodecCompare.ArtifactInfo (compareWithHistorical)
import Keiro.Dsl.CodecCompare
import System.Exit (exitFailure)

runProof :: IO ()
runProof = do
    identical <- compareWithHistorical identicalCodec goldenDirectory
    differing <- compareWithHistorical differingCodec goldenDirectory
    let differences report =
            [difference | observation <- report.observations, RequiresVersionWork difference <- [observation.verdict]]
        assertions =
            [
                ( "codec comparison: an identical historical codec reports parity"
                , reportSucceeded identical
                    && null (differences identical)
                    && length identical.observations > 5
                )
            ,
                ( "codec comparison: a differing historical codec reports a difference"
                , not (reportSucceeded differing) && any isDisplayNameDifference (differences differing)
                )
            ,
                ( "codec comparison: declared branch coverage is complete"
                , null identical.coverageGaps && null identical.inputIssues
                )
            ]
    forM_ assertions $ \(label, ok) ->
        putStrLn ((if ok then "PASS  " else "FAIL  ") <> label)
    unless (all snd assertions) $ do
        putStrLn ("identical: " <> show identical)
        putStrLn ("differing: " <> show (differences differing))
        exitFailure
  where
    goldenDirectory = "test/conformance-aggregates-language6/structural/fixtures/codec-compare"

-- | Stands in for a historical codec that already agrees with the generated one.
identicalCodec :: HistoricalCodec Domain.ArtifactInfo
identicalCodec =
    HistoricalCodec
        { identity = "conformance.structural.ArtifactInfo.generated-equivalent"
        , version = "current"
        , encode = GeneratedCodec.encodeArtifactInfoMapped
        , decode = GeneratedCodec.decodeArtifactInfoMapped
        }

-- | A historical codec that wrote @displayName@ where the binding says @display_name@.
differingCodec :: HistoricalCodec Domain.ArtifactInfo
differingCodec =
    HistoricalCodec
        { identity = "conformance.structural.ArtifactInfo.camel-display-name"
        , version = "legacy"
        , encode = renameKey "display_name" "displayName" . GeneratedCodec.encodeArtifactInfoMapped
        , decode = GeneratedCodec.decodeArtifactInfoMapped . renameKey "displayName" "display_name"
        }

renameKey :: KeyMap.Key -> KeyMap.Key -> Value -> Value
renameKey from to (Object fields) = case KeyMap.lookup from fields of
    Just value -> Object (KeyMap.insert to value (KeyMap.delete from fields))
    Nothing -> Object fields
renameKey _ _ value = value

isDisplayNameDifference :: ComparisonDifference -> Bool
isDisplayNameDifference difference = case difference of
    EncodedValueDifference (JsonPointer pointer) _ _ -> pointer `elem` ["/display_name", "/displayName"]
    _ -> False
