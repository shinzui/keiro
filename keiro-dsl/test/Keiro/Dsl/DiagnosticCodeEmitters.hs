-- | Every 'DiagnosticCode' constructor must have an emitter.
--
-- A constructor that no source outside its own declaration and the
-- 'diagnosticOrigin' table mentions can never be produced, and a @--deny@
-- naming it reads like a CI gate while it can never match. Codes retired for
-- that reason are listed in 'retiredDiagnosticCodes' and must no longer parse.
module Keiro.Dsl.DiagnosticCodeEmitters (diagnosticCodeEmittersSpec) where

import Control.Monad (filterM, forM)
import Data.Char (isAlphaNum, isSpace, isUpper)
import Data.List (sort)
import Data.Map.Strict qualified as Map
import Data.Maybe (isJust)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.IO qualified as TIO
import Keiro.Dsl.ConformanceBaseline (resolveRepoDirectory)
import Keiro.Dsl.Validate (DiagnosticCode, diagnosticCodeText, parseDiagnosticCode, retiredDiagnosticCodes)
import System.Directory (doesDirectoryExist, listDirectory)
import System.FilePath (takeExtension, takeFileName, (</>))
import Test.Hspec

diagnosticCodeEmittersSpec :: Spec
diagnosticCodeEmittersSpec = describe "diagnostic code emitters" $ do
  it "finds an emitter for every DiagnosticCode constructor" $ do
    sources <- emitterSources
    validate <- case [text | (path, text) <- sources, takeFileName path == "Validate.hs", declaresDiagnosticCode text] of
      [text] -> pure text
      found -> expectationFailure ("expected one source declaring DiagnosticCode, found " <> show (length found)) >> fail "unreachable"
    let declared = declaredConstructors validate
        counts =
          Map.fromListWith
            (+)
            [ (word, 1 :: Int)
            | (_, text) <- sources,
              word <- identifierWords (stripComments (withoutDeclarationAndOrigin text))
            ]
        unused = [constructor | constructor <- declared, Map.notMember constructor counts]
    -- The declaration was read correctly: it names exactly the derived constructors.
    sort declared `shouldBe` sort (map (T.unpack . diagnosticCodeText) ([minBound .. maxBound] :: [DiagnosticCode]))
    unused `shouldBe` []

  it "parses no retired diagnostic code" $ do
    map fst retiredDiagnosticCodes `shouldContain` ["DeprecatedLanguageVersion"]
    [name | (name, _) <- retiredDiagnosticCodes, isJust (parseDiagnosticCode name)] `shouldBe` []

-- | Every Haskell source under @keiro-dsl/src@ and @keiro-dsl/app@.
emitterSources :: IO [(FilePath, Text)]
emitterSources = do
  roots <- mapM resolveRepoDirectory ["keiro-dsl/src", "keiro-dsl/app"]
  paths <- concat <$> mapM haskellFiles roots
  forM paths $ \path -> (,) path <$> TIO.readFile path

haskellFiles :: FilePath -> IO [FilePath]
haskellFiles directory = do
  entries <- map (directory </>) . sort <$> listDirectory directory
  directories <- filterM doesDirectoryExist entries
  nested <- concat <$> mapM haskellFiles directories
  pure ([entry | entry <- entries, entry `notElem` directories, takeExtension entry == ".hs"] <> nested)

declaresDiagnosticCode :: Text -> Bool
declaresDiagnosticCode = any ("data DiagnosticCode" `T.isPrefixOf`) . T.lines

-- | The lines of @data DiagnosticCode@, up to but excluding its deriving clause.
declarationLines :: Text -> [Text]
declarationLines =
  takeWhile (not . ("  deriving " `T.isPrefixOf`)) . dropWhile (not . ("data DiagnosticCode" `T.isPrefixOf`)) . T.lines

declaredConstructors :: Text -> [String]
declaredConstructors text =
  [ word
  | word <- identifierWords (stripComments (T.unlines (declarationLines text))),
    word /= "DiagnosticCode"
  ]

-- | The source with the @data DiagnosticCode@ declaration and the
-- 'diagnosticOrigin' table (signature to the next blank line) removed. A
-- mention in either is not an emitter.
withoutDeclarationAndOrigin :: Text -> Text
withoutDeclarationAndOrigin = T.unlines . go . T.lines
  where
    go [] = []
    go (line : rest)
      | "data DiagnosticCode" `T.isPrefixOf` line =
          go (drop 1 (dropWhile (not . ("  deriving " `T.isPrefixOf`)) rest))
      | "diagnosticOrigin ::" `T.isPrefixOf` line =
          go (dropWhile (not . T.null . T.strip) rest)
      | otherwise = line : go rest

-- | Drop block comments and line comments, so that a mention in a comment is
-- not mistaken for an emitter. A line comment starts at @--@ preceded by
-- whitespace or the line start and followed by whitespace, @|@, @^@ or the line
-- end, which leaves operators and string literals such as @"--deny"@ intact.
stripComments :: Text -> Text
stripComments = T.unlines . map stripLineComment . T.lines . T.pack . stripBlocks (0 :: Int) . T.unpack
  where
    stripBlocks depth ('{' : '-' : rest) = stripBlocks (depth + 1) rest
    stripBlocks depth ('-' : '}' : rest)
      | depth > 0 = stripBlocks (depth - 1) rest
    stripBlocks depth (c : rest)
      | depth > 0 = if c == '\n' then '\n' : stripBlocks depth rest else stripBlocks depth rest
      | otherwise = c : stripBlocks depth rest
    stripBlocks _ [] = []
    stripLineComment line = T.pack (lineCode ' ' (T.unpack line))
    lineCode previous ('-' : '-' : rest)
      | isSpace previous && opensComment rest = []
    lineCode _ (c : rest) = c : lineCode c rest
    lineCode _ [] = []
    opensComment rest = case rest of
      [] -> True
      next : _ -> isSpace next || next == '|' || next == '^'

-- | Capitalised identifier words, as @grep -ow '[A-Z][A-Za-z0-9]+'@ sees them.
identifierWords :: Text -> [String]
identifierWords text =
  [ T.unpack word
  | word <- T.split (\c -> not (isAlphaNum c || c == '_')) text,
    Just (first, _) <- [T.uncons word],
    isUpper first
  ]
