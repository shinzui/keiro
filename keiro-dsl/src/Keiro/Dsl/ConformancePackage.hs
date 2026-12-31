-- | Planning and safe filesystem execution for the one runnable conformance
-- package generated per checked service.
--
-- This module is internal to keiro-dsl and not covered by the package versioning policy; see the package description for the supported modules.
module Keiro.Dsl.ConformancePackage
  ( ConformanceServiceKey (..),
    ConformanceFile (..),
    ConformancePackagePlan (..),
    ConformancePackageFailure (..),
    ConformancePackageRecord (..),
    ConformanceFactSide (..),
    DuplicateFactKey (..),
    ConformanceFactResult (..),
    ConformanceWriteDisposition (..),
    ConformanceStaleFile (..),
    PreparedConformancePackage,
    ConformancePackageReport (..),
    cabaliseConformanceService,
    conformancePackageDirectory,
    conformanceRecordFileName,
    planConformancePackage,
    parseConformancePackageRecord,
    renderConformancePackageRecord,
    preflightConformancePackage,
    executePreparedConformancePackage,
    acceptConformance,
    compareConformanceFacts,
    renderConformancePackageFailure,
    renderConformancePackageReport,
  )
where

import Control.Monad (forM, forM_, unless, when)
import Data.Aeson (FromJSON (..), ToJSON (..), object, withObject, (.:), (.=))
import Data.Aeson qualified as Aeson
import Data.ByteString qualified as BS
import Data.ByteString.Lazy qualified as BL
import Data.Char (isAlphaNum, isAscii, ord)
import Data.List (groupBy, sortOn)
import Data.Map.Strict qualified as Map
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as Text
import Data.Text.IO qualified as TIO
import Keiro.Dsl.ConformanceExpectations qualified as Expectations
import Keiro.Dsl.LedgerFailure (LedgerFailure (..), LedgerRow, decodeRowAt, exactlyOneRow, firstDuplicate, ledgerFailureHint, ledgerMalformedAt, ledgerRows, rowsWithPrefix)
import Keiro.Dsl.RuntimePackage (RuntimePackageName (..), isCabalPackageName, mkRuntimePackageName)
import Keiro.Dsl.Scaffold (Context, ModuleKind (..), ScaffoldModule (..), generatedBannerFor, isGeneratedBannerLine)
import Keiro.Dsl.SemanticContract (CheckedService, checkedLanguageContract)
import Keiro.Dsl.ServiceHarness (serviceConformanceFactValues, serviceFactModuleNames)
import Keiro.Dsl.SidecarNames (conformanceLedgerFileName)
import Numeric (showHex)
import System.Directory (createDirectoryIfMissing, doesFileExist, pathIsSymbolicLink)
import System.FilePath (isAbsolute, splitDirectories, takeDirectory, (</>))

data ConformanceServiceKey
  = WorkspaceConformanceService !Text
  | StandaloneConformanceService !Text
  deriving stock (Eq, Ord, Show)

data ConformanceFile = ConformanceFile
  { path :: !FilePath,
    text :: !Text,
    kind :: !ModuleKind
  }
  deriving stock (Eq, Show)

data ConformancePackagePlan = ConformancePackagePlan
  { serviceKey :: !ConformanceServiceKey,
    directory :: !FilePath,
    packageName :: !Text,
    runtimePackage :: !RuntimePackageName,
    facadeModule :: !Text,
    files :: ![ConformanceFile]
  }
  deriving stock (Eq, Show)

data ConformanceFactSide = ExpectedFact | ActualFact
  deriving stock (Eq, Ord, Show)

data DuplicateFactKey = DuplicateFactKey
  { side :: !ConformanceFactSide,
    key :: !String
  }
  deriving stock (Eq, Ord, Show)

data ConformanceFactResult
  = ConformanceFactMatch !String !String
  | ConformanceFactMismatch !String !String !String
  | ConformanceFactMissing !String !String
  | ConformanceFactUnexpected !String !String
  deriving stock (Eq, Ord, Show)

data ConformancePackageFailure
  = UnsafeConformanceServiceKey !Text
  | UnsafeConformancePath !FilePath
  | ConformancePathCollision ![FilePath]
  | PackageDuplicateFactKeys ![DuplicateFactKey]
  | ConformanceGeneratedBannerMissing ![FilePath]
  | InvalidConformancePackageRecord !FilePath !LedgerFailure
  | ConformancePackageRecordMismatch !FilePath
  deriving stock (Eq, Show)

data ConformancePackageRecord = ConformancePackageRecord
  { schema :: !Int,
    serviceKey :: !ConformanceServiceKey,
    runtimePackage :: !RuntimePackageName,
    facadeModule :: !Text,
    files :: ![(ModuleKind, FilePath)]
  }
  deriving stock (Eq, Show)

data ConformanceWriteDisposition = ConformanceCreated | ConformanceOverwritten | ConformanceSkipped | ConformanceUnchanged
  deriving stock (Eq, Show)

data ConformanceStaleFile = ConformanceStaleFile
  { kind :: !ModuleKind,
    path :: !FilePath,
    bannerPresent :: !(Maybe Bool)
  }
  deriving stock (Eq, Show)

data PreparedConformancePackage = PreparedConformancePackage
  { root :: !FilePath,
    plan :: !ConformancePackagePlan,
    stale :: ![ConformanceStaleFile]
  }
  deriving stock (Eq, Show)

data ConformancePackageReport = ConformancePackageReport
  { root :: !FilePath,
    plan :: !ConformancePackagePlan,
    dispositions :: ![(ConformanceFile, ConformanceWriteDisposition)],
    stale :: ![ConformanceStaleFile]
  }
  deriving stock (Eq, Show)

conformanceRecordFileName :: FilePath
conformanceRecordFileName = conformanceLedgerFileName

conformancePackageDirectory :: ConformanceServiceKey -> FilePath
conformancePackageDirectory = \case
  WorkspaceConformanceService service -> "keiro-dsl-conformance.workspace." <> T.unpack service
  StandaloneConformanceService context -> "keiro-dsl-conformance." <> T.unpack context

-- | Produce a collision-safe Cabal fragment. Ordinary lowercase Cabal names,
-- including hyphenated names, stay readable; every other spelling is encoded
-- character by character so @_@ and @-@ (and case) can never alias.
cabaliseConformanceService :: Text -> Text
cabaliseConformanceService service
  | isCabalPackageName service,
    T.toLower service == service =
      service
  | otherwise = "x-" <> T.intercalate "-" (map encodeCharacter (T.unpack service))
  where
    encodeCharacter character = "c" <> T.pack (showHex (ord character) "")

planConformancePackage :: ConformanceServiceKey -> RuntimePackageName -> Text -> CheckedService -> Either [ConformancePackageFailure] ConformancePackagePlan
planConformancePackage serviceKey runtimePackage facadeModule service
  | not (safeServiceKey serviceKey) = Left [UnsafeConformanceServiceKey (serviceKeyText serviceKey)]
  | not (null unsafePaths) = Left (map UnsafeConformancePath unsafePaths)
  | not (null collisions) = Left (map ConformancePathCollision collisions)
  | not (null duplicateFacts) = Left [PackageDuplicateFactKeys duplicateFacts]
  | otherwise = Right plan
  where
    serviceName = serviceKeyText serviceKey
    packageName = "keiro-" <> cabaliseConformanceService serviceName <> "-conformance"
    packageDirectory = conformancePackageDirectory serviceKey
    banner = generatedBannerFor (checkedLanguageContract service) ("conformance package " <> renderServiceKey serviceKey)
    factValues = sortOn fst (serviceConformanceFactValues service)
    duplicateFacts = duplicateKeys ActualFact [(T.unpack key, T.unpack value) | (key, value) <- factValues]
    cabalPath = T.unpack packageName <> ".cabal"
    baseFiles =
      [ ConformanceFile cabalPath (renderCabal banner packageName runtimePackage serviceName) Generated,
        ConformanceFile "src/Main.hs" (renderMain banner facadeModule) Generated,
        ConformanceFile "src/KeiroConformance/Expectations.hs" (renderExpectations factValues) HoleStub
      ]
    recordRows = [((.kind) file, (.path) file) | file <- baseFiles] <> [(Generated, conformanceRecordFileName)]
    record =
      ConformancePackageRecord
        { schema = 1,
          serviceKey = serviceKey,
          runtimePackage = runtimePackage,
          facadeModule = facadeModule,
          files = recordRows
        }
    recordFile = ConformanceFile conformanceRecordFileName (banner <> "\n" <> renderConformancePackageRecord record) Generated
    files = baseFiles <> [recordFile]
    paths = packageDirectory : map (.path) files
    unsafePaths = filter (not . safeRelativePath) paths
    collisions =
      [ entries
      | entries <- Map.elems (Map.fromListWith (<>) [(T.toCaseFold (T.pack path), [path]) | path <- map (.path) files]),
        length entries > 1
      ]
    plan =
      ConformancePackagePlan
        { serviceKey = serviceKey,
          directory = packageDirectory,
          packageName = packageName,
          runtimePackage = runtimePackage,
          facadeModule = facadeModule,
          files = files
        }

renderCabal :: Text -> Text -> RuntimePackageName -> Text -> Text
renderCabal banner packageName runtimePackage serviceName =
  T.unlines
    [ "cabal-version: 3.0",
      banner,
      "name: " <> packageName,
      "version: 0.0.0.0",
      "synopsis: Generated conformance runner for Keiro service " <> serviceName,
      "license: BSD-3-Clause",
      "build-type: Simple",
      "",
      "test-suite conformance",
      "  type: exitcode-stdio-1.0",
      "  hs-source-dirs: src",
      "  main-is: Main.hs",
      "  other-modules: KeiroConformance.Expectations",
      "  ghc-options: -Wall",
      "  build-depends:",
      "      base >=4.18 && <5",
      "    , " <> (.unRuntimePackageName) runtimePackage,
      "  default-language: GHC2024",
      "  default-extensions: OverloadedStrings"
    ]

renderMain :: Text -> Text -> Text
renderMain banner facadeModule =
  T.unlines
    [ banner,
      "module Main (main) where",
      "",
      "import Control.Monad (guard, when)",
      "import Data.Function (on)",
      "import Data.List (group, groupBy, nub, sort, sortOn, stripPrefix)",
      "import " <> facadeModule <> " (runServiceBehaviorChecks, runServiceConformanceChecks, serviceConformanceFacts)",
      "import KeiroConformance.Expectations (expectedServiceConformanceFacts)",
      "import System.Environment (getArgs, getProgName)",
      "import System.Exit (ExitCode (ExitFailure), exitFailure, exitSuccess, exitWith)",
      "import System.IO (hPutStr, hPutStrLn, stderr)",
      "",
      "data RunMode = DefaultChecks | BehaviorComplete",
      "",
      "data FactResult",
      "  = FactMatch String String",
      "  | FactMismatch String String String",
      "  | FactMissing String String",
      "  | FactUnexpected String String",
      "",
      "newtype UniqueFactMap = UniqueFactMap [(String, String)]",
      "",
      "main :: IO ()",
      "main = do",
      "  mode <- getArgs >>= parseArguments",
      "  checks <- runServiceConformanceChecks",
      "  mapM_ renderCheck checks",
      "  factsPassed <- case compareFacts expectedServiceConformanceFacts serviceConformanceFacts of",
      "    Left duplicates -> do",
      "      mapM_ (putStrLn . (\"FAIL  duplicate conformance fact key: \" <>)) duplicates",
      "      pure False",
      "    Right facts -> do",
      "      renderFacts facts",
      "      pure (not (any factFailed facts))",
      "  behaviorPassed <- case mode of",
      "    DefaultChecks -> pure True",
      "    BehaviorComplete -> do",
      "      rows <- runServiceBehaviorChecks",
      "      mapM_ renderCheck rows",
      "      pure (all snd rows)",
      "  when (any (not . snd) checks || not factsPassed || not behaviorPassed) exitFailure",
      "",
      "parseArguments :: [String] -> IO RunMode",
      "parseArguments arguments = case arguments of",
      "  [] -> pure DefaultChecks",
      "  [\"--behavior-complete\"] -> pure BehaviorComplete",
      "  [\"--help\"] -> do",
      "    usage >>= putStr",
      "    exitSuccess",
      "  _ -> do",
      "    hPutStrLn stderr (\"unrecognized arguments: \" <> unwords arguments)",
      "    usage >>= hPutStr stderr",
      "    exitWith (ExitFailure 2)",
      "",
      "usage :: IO String",
      "usage = do",
      "  program <- getProgName",
      "  pure (unlines",
      "    [ \"usage: \" <> program <> \" [--behavior-complete | --help]\"",
      "    , \"\"",
      "    , \"Default: run the generated service checks (structural, read-model, and\"",
      "    , \"aggregate harness assertions, including hole-owned initial live edges) and\"",
      "    , \"compare service facts with KeiroConformance.Expectations. The default is not\"",
      "    , \"a complete witness gate: Pending, missing, duplicate, stale, or failing\"",
      "    , \"BehaviorHoles witnesses outside that initial-edge subset do not fail it.\"",
      "    , \"\"",
      "    , \"--behavior-complete  also evaluate every declared behavior key of every\"",
      "    , \"                     aggregate against its BehaviorHoles witnesses and fail\"",
      "    , \"                     on any pending, missing, duplicate, stale, or failed\"",
      "    , \"                     witness. Passing witnesses whose evidence is unverified\"",
      "    , \"                     still pass; this is finite evidence, not a proof.\"",
      "    , \"--help               print this message and exit.\"",
      "    ])",
      "",
      "renderCheck :: (String, Bool) -> IO ()",
      "renderCheck (key, passed) = putStrLn ((if passed then \"PASS  \" else \"FAIL  \") <> key)",
      "",
      "renderFact :: FactResult -> IO ()",
      "renderFact result = putStrLn (case result of",
      "  FactMatch key _ -> \"PASS  \" <> key",
      "  FactMismatch key expected actual -> \"FAIL  \" <> key <> \" expected=\" <> show expected <> \" actual=\" <> show actual",
      "  FactMissing key expected -> \"FAIL  \" <> key <> \" expected=\" <> show expected <> \" actual=<missing>\"",
      "  FactUnexpected key actual -> \"FAIL  \" <> key <> \" expected=<missing> actual=\" <> show actual)",
      "",
      "-- The verdict always uses the original rows. Only compress evidence when",
      "-- the two inventories can be reconstructed from shared sequences and paths.",
      "renderFacts :: [FactResult] -> IO ()",
      "renderFacts rows",
      "  | not (any factFailed rows) = mapM_ renderFact rows",
      "  | otherwise = mapM_ renderGroup (groupBy ((==) `on` declaration) (sortOn declaration rows))",
      "  where",
      "    declaration = fmap fst . mappedKey",
      "    renderGroup groupRows@(first : _)",
      "      | Just (name, _) <- mappedKey first, any factFailed groupRows = do",
      "          putStrLn (\"FAIL  mapped-surface/\" <> name)",
      "          case traverse decodeRow groupRows >>= summarize of",
      "            Just report | not (null report) -> mapM_ putStrLn report",
      "            _ -> mapM_ renderFact (filter factFailed groupRows)",
      "    renderGroup groupRows = mapM_ renderFact groupRows",
      "",
      "factSides :: FactResult -> (String, Maybe String, Maybe String)",
      "factSides result = case result of",
      "  FactMatch k v -> (k, Just v, Just v)",
      "  FactMismatch k x y -> (k, Just x, Just y)",
      "  FactMissing k x -> (k, Just x, Nothing)",
      "  FactUnexpected k y -> (k, Nothing, Just y)",
      "",
      "mappedKey :: FactResult -> Maybe (String, String)",
      "mappedKey row = do",
      "  let (key, _, _) = factSides row",
      "  rest <- stripPrefix \"mapped-surface/\" key",
      "  (surface, r1) <- component rest",
      "  (consumer, r2) <- component r1",
      "  (name, path) <- component r2",
      "  guard (not (null path))",
      "  pure (name, surface <> \"/\" <> consumer <> \"/\" <> path)",
      "  where",
      "    component input = case break (== '/') input of",
      "      (part, '/' : rest) | not (null part) -> Just (part, rest)",
      "      _ -> Nothing",
      "",
      "type Evidence = ([String], String)",
      "type MappedRow = (String, Maybe Evidence, Maybe Evidence)",
      "",
      "decodeRow :: FactResult -> Maybe MappedRow",
      "decodeRow row = do",
      "  (_, path) <- mappedKey row",
      "  let (_, before, after) = factSides row",
      "  (path,,) <$> traverse decode before <*> traverse decode after",
      "  where",
      "    decode value = do",
      "      let (shared, suffix) = break (== ';') value",
      "          tokens = splitTokens shared",
      "      guard (all valid tokens && tokens == nub tokens)",
      "      guard (null suffix || maybe False (not . null) (stripPrefix \";projection-operation:\" suffix))",
      "      pure (tokens, suffix)",
      "    valid token = case break (== ':') token of",
      "      (kind, ':' : target) -> not (null kind || null target)",
      "      _ -> False",
      "    splitTokens input = case break (== ',') input of",
      "      (token, []) -> [token]",
      "      (token, _ : rest) -> token : splitTokens rest",
      "",
      "summarize :: [MappedRow] -> Maybe [String]",
      "summarize rows = do",
      "  before <- common [xs | (_, Just (xs, _), _) <- rows]",
      "  after <- common [ys | (_, _, Just (ys, _)) <- rows]",
      "  guard (filter (`elem` after) before == filter (`elem` before) after)",
      "  pure ([\"  - consequence \" <> x | x <- before, x `notElem` after]",
      "     <> [\"  + consequence \" <> y | y <- after, y `notElem` before]",
      "     <> concatMap pathChange rows)",
      "  where",
      "    common [] = Just []",
      "    common (xs : rest) = xs <$ guard (all (== xs) rest)",
      "    pathChange (path, Just (_, op), Nothing) = [\"  - path \" <> path <> op]",
      "    pathChange (path, Nothing, Just (_, op)) = [\"  + path \" <> path <> op]",
      "    pathChange (path, Just (_, old), Just (_, new))",
      "      | old /= new = [\"  ~ path \" <> path <> \" expected=\" <> show old <> \" actual=\" <> show new]",
      "    pathChange _ = []",
      "",
      "factFailed :: FactResult -> Bool",
      "factFailed FactMatch {} = False",
      "factFailed _ = True",
      "",
      "compareFacts :: [(String, String)] -> [(String, String)] -> Either [String] [FactResult]",
      "compareFacts expected actual = do",
      "  expectedMap <- uniqueFactMap \"expected\" expected",
      "  actualMap <- uniqueFactMap \"actual\" actual",
      "  pure [compareKey key expectedMap actualMap | key <- factKeys expectedMap actualMap]",
      "",
      "uniqueFactMap :: String -> [(String, String)] -> Either [String] UniqueFactMap",
      "uniqueFactMap side facts =",
      "  case [side <> \"/\" <> fst first | entries@(first : _) <- groupBy sameKey (sortOn fst facts), length entries > 1] of",
      "    [] -> Right (UniqueFactMap (sortOn fst facts))",
      "    duplicates -> Left duplicates",
      "  where",
      "    sameKey left right = fst left == fst right",
      "",
      "factKeys :: UniqueFactMap -> UniqueFactMap -> [String]",
      "factKeys (UniqueFactMap expected) (UniqueFactMap actual) = [key | key : _ <- group (sort (map fst expected <> map fst actual))]",
      "",
      "compareKey :: String -> UniqueFactMap -> UniqueFactMap -> FactResult",
      "compareKey key (UniqueFactMap expected) (UniqueFactMap actual) =",
      "  case (lookup key expected, lookup key actual) of",
      "    (Just expectedValue, Just actualValue)",
      "      | expectedValue == actualValue -> FactMatch key actualValue",
      "      | otherwise -> FactMismatch key expectedValue actualValue",
      "    (Just expectedValue, Nothing) -> FactMissing key expectedValue",
      "    (Nothing, Just actualValue) -> FactUnexpected key actualValue",
      "    (Nothing, Nothing) -> error \"factKeys returned a key absent from both validated maps\""
    ]

renderExpectations :: [(Text, Text)] -> Text
renderExpectations facts =
  T.unlines $
    [ "-- Created once by keiro-dsl. This module is application-owned; review and edit it to accept conformance changes.",
      "module KeiroConformance.Expectations (expectedServiceConformanceFacts) where",
      "",
      "expectedServiceConformanceFacts :: [(String, String)]"
    ]
      <> case facts of
        [] -> ["expectedServiceConformanceFacts = []"]
        _ ->
          ["expectedServiceConformanceFacts ="]
            <> [ (if index == (0 :: Int) then "  [ " else "  , ") <> "(" <> haskellString key <> ", " <> haskellString value <> ")"
               | (index, (key, value)) <- zip [0 ..] facts
               ]
            <> ["  ]"]
  where
    haskellString = T.pack . show . T.unpack

renderConformancePackageRecord :: ConformancePackageRecord -> Text
renderConformancePackageRecord record =
  T.unlines $
    [ conformanceLedgerHeader,
      "service-key " <> renderServiceKey ((.serviceKey) record),
      "runtime-package " <> (.unRuntimePackageName) ((.runtimePackage) record),
      "facade-module " <> (.facadeModule) record
    ]
      <> ["file " <> encodeConformanceFileRow (ConformanceFileRow fileKind path) | (fileKind, path) <- (.files) record]

-- | Parse the conformance ledger, naming the line and the reason when it cannot
-- be used. Blank lines and the generated banner are skipped; line numbers count
-- them. The header comes first, and each of @service-key @, @runtime-package @
-- and @facade-module @ occurs exactly once as a row and then parses.
parseConformancePackageRecord :: Text -> Either LedgerFailure ConformancePackageRecord
parseConformancePackageRecord input = case meaningfulRows input of
  (_, header) : rows
    | header == conformanceLedgerHeader -> parseRows rows
  (line, _) : _ -> Left (ledgerMalformedAt line ("expected the header `" <> conformanceLedgerHeader <> "`"))
  [] -> Left (ledgerMalformedAt 1 ("expected the header `" <> conformanceLedgerHeader <> "`"))
  where
    parseRows rows = do
      serviceKey <- exactlyOneRow "service-key " rows >>= checkedServiceKey
      runtimePackage <- exactlyOneRow "runtime-package " rows >>= checkedRuntimePackage
      facadeModule <- exactlyOneRow "facade-module " rows >>= checkedFacadeModule
      fileRows <- traverse checkedFileRow (rowsWithPrefix "file " rows)
      case firstDuplicate (T.toCaseFold . T.pack . (.path) . snd) fileRows of
        Just (line, _) -> Left (ledgerMalformedAt line "`file ` row repeats an earlier path, ignoring case")
        Nothing ->
          Right
            ConformancePackageRecord
              { schema = 1,
                serviceKey = serviceKey,
                runtimePackage = runtimePackage,
                facadeModule = facadeModule,
                files = [((.kind) row, (.path) row) | (_, row) <- fileRows]
              }
    checkedServiceKey (line, raw) = case parseServiceKeyText raw of
      Nothing -> Left (ledgerMalformedAt line "`service-key ` row is not `workspace <name>` or `standalone <name>`")
      Just key
        | safeServiceKey key -> Right key
        | otherwise -> Left (ledgerMalformedAt line ("`service-key ` row names an unsafe service `" <> serviceKeyText key <> "`"))
    checkedRuntimePackage (line, raw) = case mkRuntimePackageName raw of
      Left failure -> Left (ledgerMalformedAt line ("`runtime-package ` row: " <> failure))
      Right name -> Right name
    checkedFacadeModule (line, value)
      | T.null value || T.any (`elem` [' ', '\t']) value = Left (ledgerMalformedAt line "`facade-module ` row is not one module name")
      | otherwise = Right value
    checkedFileRow row@(line, _) = do
      decoded <- decodeRowAt "file " row :: Either LedgerFailure ConformanceFileRow
      if safeRelativePath ((.path) decoded)
        then Right (line, decoded)
        else Left (ledgerMalformedAt line ("`file ` row has an unsafe path `" <> T.pack ((.path) decoded) <> "`"))

conformanceLedgerHeader :: Text
conformanceLedgerHeader = "keiro-dsl conformance ledger v1"

data ConformanceFileRow = ConformanceFileRow
  { kind :: !ModuleKind,
    path :: !FilePath
  }

instance ToJSON ConformanceFileRow where
  toJSON row =
    object
      [ "kind" .= case (.kind) row of Generated -> "generated" :: Text; HoleStub -> "create-once",
        "path" .= T.pack ((.path) row)
      ]

instance FromJSON ConformanceFileRow where
  parseJSON = withObject "ConformanceFileRow" $ \fields -> do
    kindLabel <- fields .: "kind"
    fileKind <- case (kindLabel :: Text) of
      "generated" -> pure Generated
      "create-once" -> pure HoleStub
      other -> fail ("unknown conformance file kind: " <> T.unpack other)
    path <- fields .: "path"
    pure (ConformanceFileRow fileKind (T.unpack (path :: Text)))

encodeConformanceFileRow :: ConformanceFileRow -> Text
encodeConformanceFileRow = Text.decodeUtf8 . BL.toStrict . Aeson.encode

-- | Non-blank, non-banner lines, stripped, each with its 1-based line number.
meaningfulRows :: Text -> [LedgerRow]
meaningfulRows input =
  [ (line, stripped)
  | (line, raw) <- ledgerRows input,
    let stripped = T.strip raw,
    not (T.null stripped),
    not (isGeneratedBannerLine stripped)
  ]

parseServiceKeyText :: Text -> Maybe ConformanceServiceKey
parseServiceKeyText = parseServiceKeyWords . T.words

parseServiceKeyWords :: [Text] -> Maybe ConformanceServiceKey
parseServiceKeyWords ["workspace", value] = Just (WorkspaceConformanceService value)
parseServiceKeyWords ["standalone", value] = Just (StandaloneConformanceService value)
parseServiceKeyWords _ = Nothing

preflightConformancePackage :: FilePath -> Bool -> ConformancePackagePlan -> IO (Either [ConformancePackageFailure] PreparedConformancePackage)
preflightConformancePackage out forceGeneratedOverwrite plan = do
  bannerless <- if forceGeneratedOverwrite then pure [] else missingPackageBanners root ((.files) plan)
  previousResult <- readPreviousRecord root forceGeneratedOverwrite bannerless plan
  case [ConformanceGeneratedBannerMissing (map ((.directory) plan </>) bannerless) | not (null bannerless)] <> either id (const []) previousResult of
    failures@(_ : _) -> pure (Left failures)
    [] -> do
      let previous = either (const Nothing) id previousResult
      stale <- maybe (pure []) (stalePackageFiles root (map (.path) ((.files) plan))) previous
      pure (Right PreparedConformancePackage {root = root, plan = plan, stale = stale})
  where
    root = out </> (.directory) plan

readPreviousRecord :: FilePath -> Bool -> [FilePath] -> ConformancePackagePlan -> IO (Either [ConformancePackageFailure] (Maybe ConformancePackageRecord))
readPreviousRecord root forceGeneratedOverwrite bannerless plan = do
  let path = root </> conformanceRecordFileName
  exists <- doesFileExist path
  if not exists || conformanceRecordFileName `elem` bannerless || forceGeneratedOverwrite
    then pure (Right Nothing)
    else do
      parsed <- parseConformancePackageRecord <$> TIO.readFile path
      pure $ case parsed of
        Left failure -> Left [InvalidConformancePackageRecord ((.directory) plan </> conformanceRecordFileName) failure]
        Right record
          | (.serviceKey) record == (.serviceKey) plan -> Right (Just record)
          | otherwise -> Left [ConformancePackageRecordMismatch ((.directory) plan </> conformanceRecordFileName)]

missingPackageBanners :: FilePath -> [ConformanceFile] -> IO [FilePath]
missingPackageBanners root files = fmap concat . forM generated $ \file -> do
  let path = root </> (.path) file
  exists <- doesFileExist path
  if not exists
    then pure []
    else do
      contents <- TIO.readFile path
      pure [(.path) file | not (any isGeneratedBannerLine (T.lines contents))]
  where
    generated = [file | file <- files, (.kind) file == Generated]

stalePackageFiles :: FilePath -> [FilePath] -> ConformancePackageRecord -> IO [ConformanceStaleFile]
stalePackageFiles root current record = fmap concat . forM removed $ \(fileKind, path) -> do
  exists <- doesFileExist (root </> path)
  if not exists
    then pure []
    else do
      evidence <- case fileKind of
        HoleStub -> pure Nothing
        Generated -> do
          contents <- TIO.readFile (root </> path)
          pure (Just (any isGeneratedBannerLine (T.lines contents)))
      pure [ConformanceStaleFile fileKind path evidence]
  where
    currentSet = Set.fromList current
    removed = [(fileKind, path) | (fileKind, path) <- (.files) record, path `Set.notMember` currentSet]

executePreparedConformancePackage :: PreparedConformancePackage -> IO ConformancePackageReport
executePreparedConformancePackage prepared = do
  dispositions <- traverse (writeConformanceFile ((.root) prepared)) ((.files) plan)
  pure
    ConformancePackageReport
      { root = (.root) prepared,
        plan = plan,
        dispositions = dispositions,
        stale = (.stale) prepared
      }
  where
    plan = (.plan) prepared

writeConformanceFile :: FilePath -> ConformanceFile -> IO (ConformanceFile, ConformanceWriteDisposition)
writeConformanceFile root file = do
  let path = root </> (.path) file
  exists <- doesFileExist path
  case (.kind) file of
    HoleStub
      | exists -> pure (file, ConformanceSkipped)
      | otherwise -> write path ConformanceCreated
    Generated
      | exists -> do
          existing <- TIO.readFile path
          if existing == (.text) file
            then pure (file, ConformanceUnchanged)
            else write path ConformanceOverwritten
      | otherwise -> write path ConformanceCreated
  where
    write path disposition = do
      createDirectoryIfMissing True (takeDirectory path)
      TIO.writeFile path ((.text) file)
      pure (file, disposition)

-- | The only write allowed here is a reviewed edit of the existing literal
-- baseline. Use the same pure plans as scaffold, without running its writers.
acceptConformance :: FilePath -> Context -> CheckedService -> [ScaffoldModule] -> ConformancePackagePlan -> IO Text
acceptConformance out ctx service modules plan = do
  let package = conformancePackageDirectory plan.serviceKey
      refuse = ioError . userError
      checkPath relative = do
        unless (safeRelativePath relative) (refuse ("unsafe path: " <> relative))
        let paths = scanl (</>) out (splitDirectories relative)
        forM_ paths $ \path -> do
          linked <- pathIsSymbolicLink path
          when linked (refuse ("refusing symlink: " <> path))
        pure (out </> relative)
      decode path = either (const (refuse ("invalid UTF-8: " <> path))) pure . Text.decodeUtf8'
      stale path = refuse ("missing or stale generated fact source: " <> path <> ". Run scaffold and review the test again.")
  ledger <- checkPath (package </> conformanceRecordFileName)
  contents <- BS.readFile ledger >>= decode ledger
  record <- either (\failure -> refuse (ledger <> ": " <> T.unpack failure.reason)) pure (parseConformancePackageRecord contents)
  unless
    ( record.serviceKey == plan.serviceKey
        && record.runtimePackage == plan.runtimePackage
        && record.facadeModule == plan.facadeModule
        && sortOn snd record.files == sortOn snd [(f.kind, f.path) | f <- plan.files]
    )
    $ refuse ("conformance ledger does not match service, runtime, facade or create-once ownership: " <> ledger)
  relative <- case [f.path | f <- plan.files, f.kind == HoleStub] of
    [path] -> pure (package </> path)
    _ -> refuse "ambiguous expectations ownership"
  path <- checkPath relative
  forM_ (serviceFactModuleNames ctx service) $ \name -> do
    let file = T.unpack (T.replace "." "/" name) <> ".hs"
    case [m.text | m <- modules, m.kind == Generated, m.path == file] of
      [planned] -> do
        exists <- doesFileExist (out </> file)
        unless exists (stale file)
        actual <- checkPath file >>= BS.readFile
        unless (actual == Text.encodeUtf8 planned) (stale file)
      _ -> stale file
  bytes <- BS.readFile path
  source <- decode path bytes
  let manual :: String -> IO a
      manual reason = refuse (path <> ": " <> reason <> ". Review and edit the application module manually.")
      intended = [(T.unpack k, T.unpack v) | (k, v) <- serviceConformanceFactValues service]
  baseline <- either manual pure (Expectations.parseExpectations source)
  delta <-
    either
      (\duplicates -> manual ("duplicate conformance fact keys: " <> show duplicates))
      pure
      (compareConformanceFacts (Expectations.facts baseline) intended)
  let added = length [() | ConformanceFactUnexpected {} <- delta]
      changed = length [() | ConformanceFactMismatch {} <- delta]
      removed = length [() | ConformanceFactMissing {} <- delta]
      report = "expectations: " <> T.pack path
  if added + changed + removed == 0
    then pure (report <> " unchanged")
    else do
      candidate <- either manual pure (Expectations.splice baseline intended)
      _ <- checkPath relative
      Expectations.replaceFile path bytes candidate
      pure (report <> " added=" <> tshow added <> " changed=" <> tshow changed <> " removed=" <> tshow removed)

compareConformanceFacts :: [(String, String)] -> [(String, String)] -> Either [DuplicateFactKey] [ConformanceFactResult]
compareConformanceFacts expected actual =
  case duplicateKeys ExpectedFact expected <> duplicateKeys ActualFact actual of
    duplicates@(_ : _) -> Left duplicates
    [] -> Right (map compareKey allKeys)
  where
    expectedMap = Map.fromList expected
    actualMap = Map.fromList actual
    allKeys = Set.toAscList (Map.keysSet expectedMap <> Map.keysSet actualMap)
    compareKey key = case (Map.lookup key expectedMap, Map.lookup key actualMap) of
      (Just expectedValue, Just actualValue)
        | expectedValue == actualValue -> ConformanceFactMatch key actualValue
        | otherwise -> ConformanceFactMismatch key expectedValue actualValue
      (Just expectedValue, Nothing) -> ConformanceFactMissing key expectedValue
      (Nothing, Just actualValue) -> ConformanceFactUnexpected key actualValue
      (Nothing, Nothing) -> error "compareConformanceFacts union key missing from both maps"

duplicateKeys :: ConformanceFactSide -> [(String, String)] -> [DuplicateFactKey]
duplicateKeys side facts =
  [ DuplicateFactKey side key
  | entries@((key, _) : _) <- groupBy (\left right -> fst left == fst right) (sortOn fst facts),
    length entries > 1
  ]

renderConformancePackageFailure :: ConformancePackageFailure -> [Text]
renderConformancePackageFailure = \case
  UnsafeConformanceServiceKey key -> ["error: unsafe conformance service key '" <> key <> "' -- refusing to scaffold; nothing was written"]
  UnsafeConformancePath path -> ["error: unsafe conformance package path -- refusing to scaffold; nothing was written", "  " <> T.pack path]
  ConformancePathCollision paths -> ["error: conformance package path collision -- refusing to scaffold; nothing was written"] <> map ("  " <>) (map T.pack paths)
  PackageDuplicateFactKeys duplicates ->
    ["error: duplicate conformance fact keys -- refusing to scaffold; nothing was written"]
      <> ["  " <> sideLabel ((.side) duplicate) <> "/" <> T.pack ((.key) duplicate) | duplicate <- duplicates]
  ConformanceGeneratedBannerMissing paths ->
    ["error: refusing to overwrite generated conformance package files without a recognized '-- @generated' banner"]
      <> map ("  " <>) (map T.pack paths)
      <> ["nothing was written"]
  InvalidConformancePackageRecord path failure ->
    [ "error: invalid generated conformance package record -- refusing to scaffold; nothing was written",
      "  " <> T.pack path,
      "  " <> (.reason) failure,
      "  " <> ledgerFailureHint ((.failureClass) failure)
    ]
  ConformancePackageRecordMismatch path -> ["error: conformance package record belongs to a different service -- refusing to scaffold; nothing was written", "  " <> T.pack path]
  where
    sideLabel ExpectedFact = "expected"
    sideLabel ActualFact = "actual"

renderConformancePackageReport :: ConformancePackageReport -> [Text]
renderConformancePackageReport report =
  [ "conformance-package: " <> T.pack cabalPath,
    "conformance-target: cabal test " <> (.packageName) plan
  ]
    <> [ "conformance-file: " <> T.pack (root </> (.path) file) <> " " <> dispositionTag disposition
       | (file, disposition) <- dispositions,
         (.kind) file == Generated,
         (.path) file /= conformanceRecordFileName
       ]
    <> ["expectations: " <> T.pack (root </> (.path) file) <> " " <> dispositionTag disposition | (file, disposition) <- dispositions, (.kind) file == HoleStub]
    <> ["conformance-record: " <> T.pack (root </> conformanceRecordFileName) <> " " <> dispositionTag disposition | (file, disposition) <- dispositions, (.path) file == conformanceRecordFileName]
    <> staleLines
  where
    plan = (.plan) report
    root = (.root) report
    dispositions = (.dispositions) report
    cabalPath = root </> T.unpack ((.packageName) plan) <> ".cabal"
    dispositionTag ConformanceCreated = "(created)"
    dispositionTag ConformanceOverwritten = "(overwritten)"
    dispositionTag ConformanceSkipped = "(skipped: already present)"
    dispositionTag ConformanceUnchanged = "(unchanged)"
    staleLines = case (.stale) report of
      [] -> []
      stale ->
        ["conformance-stale: " <> tshow (length stale) <> " file(s) are no longer produced; keiro-dsl never deletes files."]
          <> ["  " <> staleKindLabel ((.kind) file) <> " " <> T.pack (root </> (.path) file) <> staleEvidence file | file <- stale]
    staleKindLabel Generated = "generated"
    staleKindLabel HoleStub = "create-once"
    staleEvidence file = case (.bannerPresent) file of
      Nothing -> " (hand-owned; preserve and review)"
      Just True -> " (recognized generated banner present; review before deleting)"
      Just False -> " (generated banner missing; preserve and review)"

safeServiceKey :: ConformanceServiceKey -> Bool
safeServiceKey key = case T.uncons (serviceKeyText key) of
  Nothing -> False
  Just (first, rest) -> asciiAlphaNum first && T.all wireCharacter rest
  where
    asciiAlphaNum character = isAscii character && isAlphaNum character
    wireCharacter character = asciiAlphaNum character || character == '_' || character == '-'

safeRelativePath :: FilePath -> Bool
safeRelativePath path =
  not (null path)
    && not (isAbsolute path)
    && all (\component -> component /= ".." && component /= "." && not (null component)) (splitDirectories path)

serviceKeyText :: ConformanceServiceKey -> Text
serviceKeyText (WorkspaceConformanceService service) = service
serviceKeyText (StandaloneConformanceService context) = context

renderServiceKey :: ConformanceServiceKey -> Text
renderServiceKey (WorkspaceConformanceService service) = "workspace " <> service
renderServiceKey (StandaloneConformanceService context) = "standalone " <> context

tshow :: (Show a) => a -> Text
tshow = T.pack . show
