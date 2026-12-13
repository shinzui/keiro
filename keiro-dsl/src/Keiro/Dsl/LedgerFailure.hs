-- | Why a scaffold or conformance ledger cannot be used, and the row helpers
-- the three ledger readers share to say so precisely.
--
-- A failure is either 'LedgerFromRetiredFormat' (a row written by a release
-- this one no longer reads; @keiro-dsl 0.27.0.0@ migrates it) or
-- 'LedgerMalformed' (anything else; the file was edited or damaged). The
-- reason names the 1-based line when one row is at fault.
--
-- Every helper here works on rows already in memory: each JSON payload is
-- decoded once, and duplicate detection is one ordered pass.
--
-- This module is internal to keiro-dsl and not covered by the package versioning policy; see the package description for the supported modules.
module Keiro.Dsl.LedgerFailure
  ( LedgerFailureClass (..),
    LedgerFailure (..),
    LedgerRow,
    ledgerMalformed,
    ledgerMalformedAt,
    ledgerRetiredAt,
    ledgerRows,
    rowsWithPrefix,
    exactlyOneRow,
    decodeRowAt,
    decodeSourceLanguageRowAt,
    ledgerWithoutSourceLanguage,
    safeRowPath,
    checkNamingEdition,
    firstDuplicate,
    rejectDuplicate,
    ledgerFailureHint,
    renderLedgerRefusal,
  )
where

import Data.Aeson (FromJSON)
import Data.Aeson qualified as Aeson
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as Text
import System.FilePath (isAbsolute, splitDirectories)

data LedgerFailureClass
  = -- | Content a predecessor release wrote and this release no longer reads.
    LedgerFromRetiredFormat
  | -- | Content no release writes: a damaged or hand-edited ledger.
    LedgerMalformed
  deriving stock (Eq, Show)

data LedgerFailure = LedgerFailure
  { failureClass :: !LedgerFailureClass,
    reason :: !Text
  }
  deriving stock (Eq, Show)

-- | One ledger row: its 1-based line number in the file and its text.
type LedgerRow = (Int, Text)

ledgerMalformed :: Text -> LedgerFailure
ledgerMalformed = LedgerFailure LedgerMalformed

ledgerMalformedAt :: Int -> Text -> LedgerFailure
ledgerMalformedAt line detail = ledgerMalformed (atLine line detail)

ledgerRetiredAt :: Int -> Text -> LedgerFailure
ledgerRetiredAt line detail = LedgerFailure LedgerFromRetiredFormat (atLine line detail)

atLine :: Int -> Text -> Text
atLine line detail = "line " <> T.pack (show line) <> ": " <> detail

-- | Number a ledger's lines from 1.
ledgerRows :: Text -> [LedgerRow]
ledgerRows = zip [1 ..] . T.lines

-- | The rows carrying a prefix, with the prefix removed, in file order.
rowsWithPrefix :: Text -> [LedgerRow] -> [LedgerRow]
rowsWithPrefix prefix rows =
  [(line, payload) | (line, row) <- rows, Just payload <- [T.stripPrefix prefix row]]

-- | The one row carrying a prefix. The reason gives the count found.
exactlyOneRow :: Text -> [LedgerRow] -> Either LedgerFailure LedgerRow
exactlyOneRow prefix rows = case rowsWithPrefix prefix rows of
  [row] -> Right row
  found ->
    Left
      ( ledgerMalformed
          ("expected exactly one `" <> prefix <> "` row, found " <> T.pack (show (length found)))
      )

-- | Decode a row's JSON payload once, naming the row kind and line on failure.
decodeRowAt :: (FromJSON a) => Text -> LedgerRow -> Either LedgerFailure a
decodeRowAt prefix (line, payload) =
  case Aeson.eitherDecodeStrict' (Text.encodeUtf8 payload) of
    Right value -> Right value
    Left failure -> Left (ledgerMalformedAt line ("`" <> prefix <> "` row does not decode: " <> T.pack failure))

-- | Decode a @source-language@ row. The decoder in "Keiro.Dsl.LanguageVersion"
-- refuses a retired or unversioned language with one sentence; that refusal is
-- classified as 'LedgerFromRetiredFormat' and reported by its first clause,
-- since the refusal hint already carries the pointer to 0.27.0.0.
decodeSourceLanguageRowAt :: (FromJSON a) => Text -> LedgerRow -> Either LedgerFailure a
decodeSourceLanguageRowAt prefix row@(line, payload) =
  case Aeson.eitherDecodeStrict' (Text.encodeUtf8 payload) of
    Right value -> Right value
    Left failure
      | retiredLanguageSentence `T.isInfixOf` T.pack failure -> Left (ledgerRetiredAt line retiredLanguageSentence)
      | otherwise -> decodeRowAt prefix row
  where
    retiredLanguageSentence = "unsupported source language in ledger"

-- | A ledger with no @source-language@ row is unversioned: only releases
-- before source-language provenance wrote one, so it is from a retired format
-- rather than damaged.
ledgerWithoutSourceLanguage :: LedgerFailure
ledgerWithoutSourceLanguage =
  LedgerFailure LedgerFromRetiredFormat "no `source-language ` row: the ledger records no source language"

-- | A relative path that stays inside the output root.
safeRowPath :: Text -> Int -> Text -> Either LedgerFailure FilePath
safeRowPath prefix line raw
  | null path || isAbsolute path || ".." `elem` splitDirectories path =
      Left (ledgerMalformedAt line ("`" <> prefix <> "` row has an unsafe path `" <> raw <> "`"))
  | otherwise = Right path
  where
    path = T.unpack raw

-- | Check the one @naming-edition@ row against the current edition. The two
-- predecessor spellings were written by releases before 0.15.0.0.
checkNamingEdition :: Text -> LedgerRow -> Either LedgerFailure ()
checkNamingEdition current (line, edition)
  | edition == current = Right ()
  | edition `elem` ["legacy-v1", "idiomatic-v1"] =
      Left (ledgerRetiredAt line ("naming edition `" <> edition <> "` is retired"))
  | otherwise =
      Left (ledgerMalformedAt line ("unknown naming edition `" <> edition <> "`; expected `" <> current <> "`"))

-- | The first element whose key an earlier element already had.
firstDuplicate :: (Ord k) => (a -> k) -> [a] -> Maybe a
firstDuplicate keyOf = go Set.empty
  where
    go _ [] = Nothing
    go seen (value : rest)
      | key `Set.member` seen = Just value
      | otherwise = go (Set.insert key seen) rest
      where
        key = keyOf value

-- | Refuse the first row whose key repeats an earlier row of the same kind.
rejectDuplicate :: (Ord k) => Text -> (a -> k) -> [(Int, a)] -> Either LedgerFailure ()
rejectDuplicate prefix keyOf rows = case firstDuplicate (keyOf . snd) rows of
  Nothing -> Right ()
  Just (line, _) -> Left (ledgerMalformedAt line ("duplicate `" <> prefix <> "` row"))

-- | What the user can do about a failure of each class.
ledgerFailureHint :: LedgerFailureClass -> Text
ledgerFailureHint LedgerFromRetiredFormat = "use keiro-dsl 0.27.0.0 to migrate the ledger before regenerating"
ledgerFailureHint LedgerMalformed = "restore the ledger from version control before scaffolding again"

-- | The refusal for a scaffold ledger at a path: headline, reason, hint.
renderLedgerRefusal :: FilePath -> LedgerFailure -> [Text]
renderLedgerRefusal path failure =
  [ "error: scaffold ledger " <> T.pack path <> " cannot be used; nothing was written",
    "  " <> (.reason) failure,
    "  " <> ledgerFailureHint ((.failureClass) failure)
  ]
