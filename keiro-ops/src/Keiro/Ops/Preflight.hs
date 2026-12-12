{-# LANGUAGE OverloadedRecordDot #-}

-- | Upgrade preflights: read-only reports an operator runs before moving a
-- deployment to a new Keiro release.
module Keiro.Ops.Preflight
  ( Command (..),
    commandParser,
    isMutation,
    runCommand,
    storedDataResult,
  )
where

import Data.Aeson (object, (.=))
import Data.Text (Text)
import Data.Text qualified as Text
import Keiro.Ops.Env (OpsEnv (..))
import Keiro.Ops.Parse (nonNegativeIntReader)
import Keiro.Ops.Render
import Keiro.StoredDataPreflight
import Kiroku.Store.Effect (runStoreIO)
import Options.Applicative hiding (info)
import Options.Applicative qualified as Opt
import System.Exit (ExitCode (..))

newtype Command = StoredData {limit :: Int}
  deriving stock (Eq, Show)

commandParser :: Parser Command
commandParser =
  hsubparser
    ( command
        "stored-data"
        ( Opt.info
            (StoredData <$> option nonNegativeIntReader (long "limit" <> metavar "N" <> value 20 <> showDefault <> help "Sample rows per category (clamped to 1..500)"))
            (progDesc "Report stored data that Keiro 0.28 parks, dead-letters or refuses; exits 3 when any blocking category matches")
        )
    )

isMutation :: Command -> Bool
isMutation = const False

runCommand :: OpsEnv -> Command -> IO OpsOutcome
runCommand env (StoredData limit) = do
  result <- runStoreIO env.store (runStoredDataPreflight limit)
  pure $ case result of
    Left storeError -> InternalFailure (Text.pack (show storeError))
    Right report
      | reportBlocks report -> SucceededWithExit (storedDataResult report) (ExitFailure 3)
      | otherwise -> Succeeded (storedDataResult report)

-- | One row per category, then one per category the report cannot detect.
storedDataResult :: StoredDataReport -> OpsResult
storedDataResult report =
  OpsResult
    { headers = ["category", "count", "blocking", "sample"],
      rows =
        map findingRow report.findings
          <> [[name, "n/a", "no", "not detectable: " <> reason] | (name, reason) <- undetectableCategories],
      jsonValue =
        object
          [ "blocking" .= reportBlocks report,
            "categories" .= map findingJson report.findings,
            "undetectable" .= [object ["category" .= name, "reason" .= reason] | (name, reason) <- undetectableCategories]
          ]
    }
  where
    findingRow finding =
      [ finding.category,
        Text.pack (show finding.count),
        if finding.blocking then "yes" else "no",
        firstSample finding.samples
      ]
    findingJson finding =
      object
        [ "category" .= finding.category,
          "count" .= finding.count,
          "blocking" .= finding.blocking,
          "samples" .= finding.samples
        ]
    firstSample :: [Text] -> Text
    firstSample = \case
      [] -> ""
      sample : rest
        | null rest -> sample
        | otherwise -> sample <> " …"
