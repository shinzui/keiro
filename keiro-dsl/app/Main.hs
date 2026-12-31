-- | The @keiro-dsl@ command-line tool, including parsing, checking, diffing
-- and scaffolding.
module Main (main) where

import Control.Exception (IOException, onException, try)
import Control.Monad (forM_, unless, when)
import Data.Aeson ((.:), (.=))
import Data.Aeson qualified as Aeson
import Data.Aeson.Text qualified as AesonText
import Data.Aeson.Types qualified as AesonTypes
import Data.Bifunctor (bimap)
import Data.ByteString qualified as BS
import Data.Char (isDigit)
import Data.Either (partitionEithers)
import Data.IORef (IORef, modifyIORef', newIORef, readIORef)
import Data.List (isPrefixOf, nub)
import Data.List.NonEmpty qualified as NE
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, isJust)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Text.IO qualified as TIO
import Data.Text.Lazy.IO qualified as TLIO
import Keiro.Dsl.BehaviorCoverage qualified as Behavior
import Keiro.Dsl.BehaviorSourceMap qualified as BehaviorSource
import Keiro.Dsl.CheckReport qualified as CheckReport
import Keiro.Dsl.Composition qualified as Composition
import Keiro.Dsl.ConformancePackage qualified as Conformance
import Keiro.Dsl.CoordinationImpact (CoordinationImpact (..), CoordinationSeverity (..), coordinationImpact)
import Keiro.Dsl.Coverage qualified as Coverage
import Keiro.Dsl.Diff (Change (..), CompatibilitySurface, diffSources, gateWith, gatedBreaking)
import Keiro.Dsl.Diff qualified as CheckedDiff
import Keiro.Dsl.DiffReport (diffReportWithImpacts, parseSurfaceName, renderCoordinationImpact, renderExplainBlock, renderFinding, renderSemanticImpact)
import Keiro.Dsl.ExplainBindings (bindingObligationsForService, renderBindingObligations)
import Keiro.Dsl.FoldFingerprint (renderFoldSurfaceError)
import Keiro.Dsl.Goldens (emitGoldenPayloads, loadGoldenPayloads)
import Keiro.Dsl.Grammar (Loc (..), Placement (..), Spec (..))
import Keiro.Dsl.LanguageVersion (LanguageVersion, ParseFailure (..), ParsedSource (..), SourceLanguage (..), declaredSourceForm, effectiveLanguageVersion, languageVersion, languageVersionText, supportedLanguageVersions)
import Keiro.Dsl.Parser (parseSourceDocument, renderParseFailure)
import Keiro.Dsl.PrettyPrint (renderSource, renderSpec)
import Keiro.Dsl.ReplayImpact (renderReplayImpact, replayImpactServices)
import Keiro.Dsl.RuntimePackage (RuntimePackageName, mkRuntimePackageName)
import Keiro.Dsl.Scaffold (Context (..), ScaffoldModule (..), codecComparisonBanner, codecComparisonModule)
import Keiro.Dsl.ScaffoldRun (checkIndexedServiceDiagnostics, executeServiceScaffoldWithRuntimePackage, planIndexedServiceScaffoldWithRuntimePackageAndGoldens, renderRefusals, renderScaffoldReport)
import Keiro.Dsl.SemanticContract (CheckedService, checkedLanguageContract, checkedSource, checkedSpec, contractLanguageVersion)
import Keiro.Dsl.ServiceHarness (serviceConformanceModuleName)
import Keiro.Dsl.Skeleton (skeletonFor)
import Keiro.Dsl.SourceIndex (ParsedSourceDocument (..), SemanticSourceIndex)
import Keiro.Dsl.Topology (TopologySourceKind (..), buildServiceTopology, encodeServiceTopology, memberDigest, renderTopologyError)
import Keiro.Dsl.Validate (Diagnostic (..), DiagnosticCode (..), DiagnosticOrigin (..), Severity (..), diagnosticCodeText, diagnosticOrigin, minimumLanguageDiagnostics, parseDiagnosticCode, renderDiagnostic, retiredDiagnosticCodes, validateService)
import Keiro.Dsl.Workspace (ContentSource (..), LineMap (..), OwnershipIndex (..), WorkspaceDiagnostic (..), WorkspaceFailure (..), WorkspaceFile (..), WorkspaceLocation (..), WorkspaceManifest (..), WorkspaceMember (..), WorkspaceMemberRef (..), WorkspaceSpec (..), checkWorkspace, checkWorkspaceForService, checkedWorkspace, emptyWorkspaceBaseline, fileContentSource, isWorkspacePath, loadWorkspace, nodeOwner, oneMemberParsedDocumentWorkspace, parseWorkspaceManifest, renderWorkspaceDiagnostic, renderWorkspaceFailure, renderWorkspaceManifest, workspaceDisplayPath)
import Keiro.Dsl.WorkspaceDiff (WorkspaceChange (..), WorkspaceMeta (..), diffWorkspaces, renderWorkspaceFinding, workspaceDiffReportWithImpacts)
import Keiro.Dsl.WorkspaceScaffold (WorkspacePlan (..), executeWorkspaceScaffold, planWorkspaceScaffoldWithRuntimePackageAndGoldens, renderWorkspaceScaffoldReport)
import Numeric.Natural (Natural)
import Options.Applicative
import System.Directory (canonicalizePath, createDirectory, createDirectoryIfMissing, doesDirectoryExist, doesFileExist, doesPathExist, removeDirectory, removeFile, renameFile)
import System.Exit (ExitCode (..), exitFailure, exitSuccess, exitWith)
import System.FilePath (addTrailingPathSeparator, isAbsolute, makeRelative, normalise, takeDirectory, takeFileName, (</>))
import System.IO (BufferMode (..), hPutStrLn, hSetBuffering, stderr)
import System.IO.Error (tryIOError)
import System.Process (readProcessWithExitCode)
import Text.Read (readMaybe)

data Command
  = Parse FilePath
  | Pretty FilePath
  | Check FilePath CheckOptions
  | Inspect FilePath InspectionFormat
  | Topology FilePath TopologyFormat (Maybe FilePath)
  | BehaviorObligations FilePath BehaviorFormat
  | AcceptConformance FilePath FilePath (Maybe String) (Maybe RuntimePackageName) Bool
  | Scaffold FilePath FilePath (Maybe String) (Maybe RuntimePackageName) Bool Bool (Maybe FilePath) (Maybe (String, FilePath)) (Maybe FilePath)
  | Diff FilePath String (Maybe FilePath) (Maybe FilePath) [CompatibilitySurface] Bool (Maybe FilePath) (Maybe DiffCoverageOptions) [DiagnosticCode] [RetiredDenyCode]
  | New String

data InspectionFormat = InspectionJson

data TopologyFormat = TopologyJson

data BehaviorFormat = BehaviorText | BehaviorJson

data CheckCoverageOptions = CheckCoverageOptions
  { checkCoveragePath :: !FilePath,
    checkFailOnOpaque :: !Bool
  }

data CheckOptions = CheckOptions
  { checkEmit :: !Bool,
    checkExplainBindings :: !Bool,
    checkCoverage :: !(Maybe CheckCoverageOptions),
    checkMinLanguage :: !(Maybe LanguageVersion),
    checkDenyWarnings :: !Bool,
    checkDenyCodes :: ![DiagnosticCode],
    checkReportOut :: !(Maybe FilePath),
    -- | Retired diagnostic code names given to @--deny@; reported once by
    -- 'run' and otherwise ignored.
    checkRetiredDenyCodes :: ![RetiredDenyCode]
  }

-- | A @--deny@ token naming a retired diagnostic code, with the release that
-- retired it (from 'retiredDiagnosticCodes').
type RetiredDenyCode = (T.Text, T.Text)

-- | The @--deny@ selection: retired names beside the codes actually selected.
type DenySelection = ([RetiredDenyCode], [DiagnosticCode])

data DiffCoverageOptions = DiffCoverageOptions
  { diffCoveragePath :: !FilePath,
    diffFailOnOpaqueIncrease :: !Bool
  }

main :: IO ()
main = do
  -- stderr is unbuffered by default and Data.Text.IO writes an unbuffered
  -- handle one character at a time; a check that reports thousands of
  -- diagnostics spent most of its time there (plan 357). Line buffering keeps
  -- every line whole and in order and flushes each one.
  hSetBuffering stderr LineBuffering
  run =<< execParser opts
  where
    opts =
      info
        (commands <**> helper)
        (fullDesc <> progDesc "keiro-dsl: a typed-specification toolchain for keiro services")

commands :: Parser Command
commands =
  subparser
    ( command
        "parse"
        (info (Parse <$> fileArg <**> helper) (progDesc "Parse a .keiro file and pretty-print it back"))
        <> command
          "pretty"
          (info (Pretty <$> fileArg <**> helper) (progDesc "Parse a .keiro file and print its canonical source form"))
        <> command
          "check"
          (info (Check <$> fileArg <*> checkOptions <**> helper) (progDesc "Validate a .keiro file; print diagnostics and exit non-zero on any error"))
        <> command
          "inspect"
          (info (Inspect <$> fileArg <*> inspectionFormatOpt <**> helper) (progDesc "Inspect source-language provenance for a .keiro file or workspace as JSON"))
        <> command
          "topology"
          (info (Topology <$> fileArg <*> topologyFormatOpt <*> optional topologyCheckOpt <**> helper) (progDesc "Export the service topology (keiro-dsl/service-topology/1) of a .keiro file or workspace as canonical JSON"))
        <> command
          "behavior-obligations"
          (info (BehaviorObligations <$> fileArg <*> behaviorFormatOpt <**> helper) (progDesc "List static aggregate behavior obligations for a .keiro file or workspace"))
        <> command
          "accept-conformance"
          ( info
              (AcceptConformance <$> fileArg <*> outOpt <*> optional moduleRootOpt <*> optional runtimePackageOpt <*> collocateSwitch <**> helper)
              (progDesc "Accept all reviewed service fact changes in the existing application-owned literal Expectations.hs under --out. Does not scaffold or update witnesses.")
          )
        <> command
          "scaffold"
          (info (Scaffold <$> fileArg <*> outOpt <*> optional moduleRootOpt <*> optional runtimePackageOpt <*> collocateSwitch <*> forceGeneratedOverwriteSwitch <*> optional goldensOpt <*> codecComparisonOpts <*> optional topologyOutOpt <**> helper) (progDesc "Emit the generated layer + typed holes from a .keiro file"))
        <> command
          "diff"
          (info (withDenySelection <$> (Diff <$> fileArg <*> sinceOpt <*> optional emitGoldensOpt <*> optional replayImpactOutOpt <*> many gateOpt <*> explainSwitch <*> optional reportOutOpt <*> diffCoverageOptions) <*> diffDenyCodesOptions <**> helper) (progDesc "Classify spec changes since a git ref as per-surface compatibility vectors; exit non-zero on any gated BREAKING surface"))
        <> command
          "new"
          (info (New <$> kindArg <**> helper) (progDesc "Print a minimal valid .keiro skeleton for a node kind (aggregate, process, router, contract, intake, emit, publisher, workqueue, dispatch, workflow, operation)"))
    )

outOpt :: Parser FilePath
outOpt = strOption (long "out" <> metavar "DIR" <> help "Output directory for the scaffolded modules")

moduleRootOpt :: Parser String
moduleRootOpt = strOption (long "module-root" <> metavar "PREFIX" <> help "Namespace prefix for emitted modules, e.g. Acme or Acme.Services (overrides the spec's module clause)")

runtimePackageOpt :: Parser RuntimePackageName
runtimePackageOpt =
  option
    ( eitherReader $ \raw -> case mkRuntimePackageName (T.pack raw) of
        Left message -> Left (T.unpack message)
        Right packageName -> Right packageName
    )
    (long "runtime-package" <> metavar "PACKAGE" <> help "Cabal package that compiles the generated service runtime (overrides the workspace manifest)")

collocateSwitch :: Parser Bool
collocateSwitch = switch (long "collocate" <> help "Place the generated layer as a leaf under the domain (<Ctx>.<Node>.Generated) instead of a parallel Generated.* tree")

forceGeneratedOverwriteSwitch :: Parser Bool
forceGeneratedOverwriteSwitch = switch (long "force-generated-overwrite" <> help "Overwrite a Generated path even when the existing file lacks the @generated banner")

goldensOpt :: Parser FilePath
goldensOpt = strOption (long "goldens" <> metavar "DIR" <> help "Golden-payload root to embed in generated aggregate harnesses")

codecComparisonOpts :: Parser (Maybe (String, FilePath))
codecComparisonOpts =
  optional
    ( (,)
        <$> strOption (long "codec-comparison" <> metavar "MAPPED-NAME" <> help "Emit a non-production historical-codec comparison module for one structural mapped type (requires --comparison-out)")
        <*> strOption (long "comparison-out" <> metavar "FILE" <> help "Exact generated comparison-module path under --out (requires --codec-comparison)")
    )

emitGoldensOpt :: Parser FilePath
emitGoldensOpt = strOption (long "emit-goldens" <> metavar "DIR" <> help "Write old-shape payload fixtures for event version bumps without overwriting existing files")

replayImpactOutOpt :: Parser FilePath
replayImpactOutOpt = strOption (long "replay-impact-out" <> metavar "FILE" <> help "Write the replay-neutral or affected audit input as JSON")

gateOpt :: Parser CompatibilitySurface
gateOpt = option (eitherReader parseSurfaceName) (long "gate" <> metavar "SURFACE" <> help "Also fail on a breaking verdict for this compatibility surface (repeatable)")

explainSwitch :: Parser Bool
explainSwitch = switch (long "explain" <> help "Print containing paths, failing directions, and remediation choices")

reportOutOpt :: Parser FilePath
reportOutOpt = strOption (long "report-out" <> metavar "FILE" <> help "Write the full keiro-dsl/diff-report/1 compatibility report as JSON")

coverageReportOpt :: Parser FilePath
coverageReportOpt = strOption (long "coverage-report" <> metavar "FILE" <> help "Write reporting-only structural/opaque mapped-root coverage as JSON")

checkCoverageOptions :: Parser (Maybe CheckCoverageOptions)
checkCoverageOptions =
  optional
    ( CheckCoverageOptions
        <$> coverageReportOpt
        <*> switch (long "fail-on-opaque" <> help "Fail when a private persisted root contains an opaque boundary (requires --coverage-report)")
    )

checkOptions :: Parser CheckOptions
checkOptions =
  build
    <$> emitSwitch
    <*> explainBindingsSwitch
    <*> checkCoverageOptions
    <*> optional minLanguageOpt
    <*> switch (long "deny-warnings" <> help "Exit non-zero when any warning-severity diagnostic fires")
    <*> denyCodesOptions
    <*> optional checkReportOutOpt
  where
    build emit explainBindings coverage minLanguage denyWarnings (retired, denyCodes) reportOut =
      CheckOptions emit explainBindings coverage minLanguage denyWarnings denyCodes reportOut retired

-- | Apply a constructor expecting the selected codes, then the retired names.
withDenySelection :: ([DiagnosticCode] -> [RetiredDenyCode] -> a) -> DenySelection -> a
withDenySelection k (retired, denyCodes) = k denyCodes retired

-- | Merge the selections of repeated @--deny@ options, naming each retired code once.
concatDenySelections :: [DenySelection] -> DenySelection
concatDenySelections selections = (nub (concatMap fst selections), concatMap snd selections)

-- | Classify one @--deny@ token that 'parseDiagnosticCode' refused: a retired
-- name is kept for the notice, anything else is an unknown code.
retiredOrUnknown :: String -> T.Text -> Either String (Either RetiredDenyCode DiagnosticCode)
retiredOrUnknown unknownMessage token = case lookup token retiredDiagnosticCodes of
  Just release -> Right (Left (token, release))
  Nothing -> Left unknownMessage

-- | The notice 'run' prints for each retired code named by @--deny@.
reportRetiredDenyCodes :: T.Text -> [RetiredDenyCode] -> IO ()
reportRetiredDenyCodes commandName retired =
  forM_ retired $ \(code, release) ->
    TIO.hPutStrLn
      stderr
      ( commandName
          <> ": --deny "
          <> code
          <> " names a diagnostic code retired in "
          <> release
          <> "; it can never match and is ignored. Remove it; the next release rejects it."
      )

minLanguageOpt :: Parser LanguageVersion
minLanguageOpt =
  option
    (eitherReader parseMinimumLanguage)
    (long "min-language" <> metavar "N" <> help "Require at least released keiro-dsl language version N")

parseMinimumLanguage :: String -> Either String LanguageVersion
parseMinimumLanguage raw =
  -- Spelled as in a preamble: digits only, no leading zero (plan 358, F8).
  case (if all isDigit raw && not (leadingZero raw) then readMaybe raw else Nothing :: Maybe Natural) >>= languageVersion of
    Just version
      | version `elem` supportedLanguageVersions -> Right version
    _ ->
      Left
        ( "minimum keiro-dsl language version "
            <> raw
            <> " is unsupported; supported versions: "
            <> T.unpack (T.intercalate ", " (map languageVersionText (NE.toList supportedLanguageVersions)))
        )

leadingZero :: String -> Bool
leadingZero ('0' : _ : _) = True
leadingZero _ = False

denyCodesOptions :: Parser DenySelection
denyCodesOptions =
  concatDenySelections
    <$> many
      ( option
          (eitherReader parseDenyCodes)
          (long "deny" <> metavar "CODE[,CODE...]" <> help "Exit non-zero for warning diagnostics with these stable codes (repeatable)")
      )

diffDenyCodesOptions :: Parser DenySelection
diffDenyCodesOptions =
  concatDenySelections
    <$> many
      ( option
          (eitherReader parseDiffDenyCodes)
          (long "deny" <> metavar "CODE[,CODE...]" <> help "Exit non-zero for advisory diff findings with these stable codes (repeatable)")
      )

parseDiffDenyCodes :: String -> Either String DenySelection
parseDiffDenyCodes raw = partitionEithers <$> traverse parseOne (T.splitOn "," (T.pack raw))
  where
    parseOne token
      | T.null token = Left "--deny requires one or more comma-separated diagnostic codes"
      | otherwise = case parseDiagnosticCode token of
          Nothing -> retiredOrUnknown ("unknown diagnostic code `" <> T.unpack token <> "`; copy the spelling exactly from WARNING output") token
          Just diagnosticCode -> case diagnosticOrigin diagnosticCode of
            DiffDiagnostic -> Right (Right diagnosticCode)
            _ ->
              Left
                ( "diagnostic code `"
                    <> T.unpack token
                    <> "` is not emitted by the cross-revision diff finding pipeline"
                )

-- | Parse a @--deny@ argument, refusing codes @check@ can never emit.
--
-- A denial that can never match is worse than no denial: it reads like a gate in
-- a CI file and silently is not one. Diff-side and codec-comparison codes are
-- therefore rejected outright here. Coverage codes are accepted at this stage
-- and validated against @--coverage-report@ once the whole invocation is known,
-- because an option reader cannot see its sibling options. A retired code
-- name ('retiredDiagnosticCodes') is set aside for 'run' to report and ignore.
parseDenyCodes :: String -> Either String DenySelection
parseDenyCodes raw = partitionEithers <$> traverse parseOne (T.splitOn "," (T.pack raw))
  where
    parseOne token
      | T.null token = Left "--deny requires one or more comma-separated diagnostic codes"
      | otherwise = case parseDiagnosticCode token of
          Just diagnosticCode -> Right <$> classify token diagnosticCode
          Nothing ->
            retiredOrUnknown
              ( "unknown diagnostic code `"
                  <> T.unpack token
                  <> "`; copy the spelling exactly from warning[Code] output"
              )
              token
    classify token diagnosticCode = case diagnosticOrigin diagnosticCode of
      CheckDiagnostic -> Right diagnosticCode
      CoverageDiagnostic -> Right diagnosticCode
      DiffDiagnostic ->
        Left
          ( "diagnostic code `"
              <> T.unpack token
              <> "` is emitted by `keiro-dsl diff`, which compares two revisions; `check` can never emit it, so denying it here would never match"
          )
      CodecCompareDiagnostic ->
        Left
          ( "diagnostic code `"
              <> T.unpack token
              <> "` is emitted only by the generated codec-comparison path; `check` can never emit it, so denying it here would never match"
          )

-- | Reject a @--deny@ selection of a coverage code when this invocation never
-- runs the coverage pass, for the same reason 'parseDenyCodes' rejects
-- diff-side codes: the denial could not fire.
--
-- 'CoverageOpaqueGateExceeded' is refused outright: it is the error
-- @--fail-on-opaque@ itself raises, never a warning, so the deny scan can never
-- match it — without the flag the code does not fire at all, and with the flag
-- the run already fails. A denial in CI must be either effective or an
-- immediate error, and this one could only ever be a silent no-op.
validateCheckDenyCodes :: CheckOptions -> IO ()
validateCheckDenyCodes options = do
  when (CoverageOpaqueGateExceeded `elem` (.checkDenyCodes) options) $ do
    TIO.hPutStrLn
      stderr
      "check: --deny CoverageOpaqueGateExceeded can never match; the code is the error --fail-on-opaque itself raises, so pass --fail-on-opaque instead of denying it"
    exitFailure
  case [diagnosticCode | diagnosticCode <- (.checkDenyCodes) options, diagnosticOrigin diagnosticCode == CoverageDiagnostic, diagnosticCode /= CoverageOpaqueGateExceeded] of
    [] -> pure ()
    unreachable
      | Just _ <- (.checkCoverage) options -> pure ()
      | otherwise -> do
          TIO.hPutStrLn
            stderr
            ( "check: --deny "
                <> T.intercalate ", " (map diagnosticCodeText unreachable)
                <> " selects a structural-coverage code, which only the coverage pass emits; add --coverage-report FILE or drop the code"
            )
          exitFailure

checkReportOutOpt :: Parser FilePath
checkReportOutOpt =
  strOption
    (long "report-out" <> metavar "FILE" <> help "Write the full keiro-dsl/check-report/1 validation report as JSON")

diffCoverageOptions :: Parser (Maybe DiffCoverageOptions)
diffCoverageOptions =
  optional
    ( DiffCoverageOptions
        <$> coverageReportOpt
        <*> switch (long "fail-on-opaque-increase" <> help "Fail when diff adds a named opaque boundary (requires --coverage-report)")
    )

emitSwitch :: Parser Bool
emitSwitch = switch (long "emit" <> help "On success, pretty-print the parsed spec to stdout (folds parse + check into one call)")

explainBindingsSwitch :: Parser Bool
explainBindingsSwitch = switch (long "explain-bindings" <> help "On success, list the consumer-owned binding, fixture, and register-initial symbols required by structural mapped types")

sinceOpt :: Parser String
sinceOpt = strOption (long "since" <> metavar "GIT-REF" <> help "Git ref to diff the spec against (e.g. HEAD, a tag, a branch)")

fileArg :: Parser FilePath
fileArg = argument str (metavar "FILE" <> help "Path to a .keiro spec or .keiro-workspace manifest (use /dev/stdin for stdin)")

kindArg :: Parser String
kindArg = argument str (metavar "KIND" <> help "Node kind to scaffold a starter spec for")

inspectionFormatOpt :: Parser InspectionFormat
inspectionFormatOpt =
  option
    (eitherReader parseFormat)
    (long "format" <> metavar "json" <> value InspectionJson <> help "Inspection output format (json)")
  where
    parseFormat "json" = Right InspectionJson
    parseFormat other = Left ("unsupported inspection format: " <> other <> " (expected json)")

topologyCheckOpt :: Parser FilePath
topologyCheckOpt =
  strOption
    (long "check" <> metavar "FILE" <> help "Print no document; exit 1 and name the stale member when FILE differs from the regenerated topology")

topologyOutOpt :: Parser FilePath
topologyOutOpt =
  strOption
    (long "topology-out" <> metavar "FILE" <> help "Also write the keiro-dsl/service-topology document, byte-identical to `keiro-dsl topology`, after a successful scaffold")

topologyFormatOpt :: Parser TopologyFormat
topologyFormatOpt =
  option
    (eitherReader parseFormat)
    (long "format" <> metavar "json" <> value TopologyJson <> help "Topology output format (json)")
  where
    parseFormat "json" = Right TopologyJson
    parseFormat other = Left ("unsupported topology format: " <> other <> " (expected json)")

behaviorFormatOpt :: Parser BehaviorFormat
behaviorFormatOpt =
  option
    (eitherReader parseFormat)
    (long "format" <> metavar "text|json" <> value BehaviorText <> help "Behavior obligation output format (text or json)")
  where
    parseFormat "text" = Right BehaviorText
    parseFormat "json" = Right BehaviorJson
    parseFormat other = Left ("unsupported behavior obligation format: " <> other <> " (expected text or json)")

minimumWorkspaceLanguageDiagnostics :: LanguageVersion -> WorkspaceSpec -> [WorkspaceDiagnostic]
minimumWorkspaceLanguageDiagnostics floorVersion workspace
  | effectiveVersion >= floorVersion = []
  | otherwise =
      [ WorkspaceDiagnostic
          { locations =
              NE.fromList
                ( WorkspaceLocation WorkspaceManifestFile 1 ""
                    : [ WorkspaceLocation
                          (WorkspaceMemberFile ((.path) member))
                          (sourceLanguageLine ((.sourceLanguage) member))
                          ( "member selects effective language version "
                              <> languageVersionText (effectiveLanguageVersion ((.sourceLanguage) member))
                          )
                      | member <- (.members) workspace
                      ]
                ),
            severity = Error,
            code = LanguageVersionBelowMinimum,
            sourceLanguageCause = Nothing,
            message =
              "effective language version "
                <> languageVersionText effectiveVersion
                <> " (workspace-composed) is below the required minimum "
                <> languageVersionText floorVersion
                <> "; declare `language keiro-dsl "
                <> languageVersionText floorVersion
                <> "` in every member"
          }
      ]
  where
    effectiveVersion = contractLanguageVersion (checkedLanguageContract (checkedWorkspace workspace))
    sourceLanguageLine DeclaredLanguage {languageVersionLoc = Loc lineNumber} = lineNumber

deniesWarningCode :: CheckOptions -> DiagnosticCode -> Bool
deniesWarningCode options diagnosticCode =
  (.checkDenyWarnings) options || diagnosticCode `elem` (.checkDenyCodes) options

deniedSourceWarningCodes :: CheckOptions -> [Diagnostic] -> [DiagnosticCode]
deniedSourceWarningCodes options diagnostics =
  [ (.code) diagnostic
  | diagnostic <- diagnostics,
    (.severity) diagnostic == Warning,
    deniesWarningCode options ((.code) diagnostic)
  ]

deniedWorkspaceWarningCodes :: CheckOptions -> [WorkspaceDiagnostic] -> [DiagnosticCode]
deniedWorkspaceWarningCodes options diagnostics =
  [ (.code) diagnostic
  | diagnostic <- diagnostics,
    (.severity) diagnostic == Warning,
    deniesWarningCode options ((.code) diagnostic)
  ]

emitDeniedWarningSummary :: [DiagnosticCode] -> IO ()
emitDeniedWarningSummary deniedCodes =
  when (not (null deniedCodes)) $
    TIO.hPutStrLn stderr $
      "check: "
        <> T.pack (show (length deniedCodes))
        <> " warning(s) escalated to failure (denied: "
        <> T.intercalate ", " [diagnosticCodeText diagnosticCode | diagnosticCode <- [minBound .. maxBound], diagnosticCode `elem` deniedCodes]
        <> ")"

deniedDiffWarningCodes :: [DiagnosticCode] -> [Change] -> [DiagnosticCode]
deniedDiffWarningCodes selected changes =
  [ (.code) kind
  | Advisory kind <- changes,
    (.code) kind `elem` selected
  ]

emitDeniedDiffSummary :: [DiagnosticCode] -> IO ()
emitDeniedDiffSummary deniedCodes =
  when (not (null deniedCodes)) $
    TIO.hPutStrLn stderr $
      "diff: "
        <> T.pack (show (length deniedCodes))
        <> " advisory finding(s) escalated to failure (denied: "
        <> T.intercalate ", " [diagnosticCodeText diagnosticCode | diagnosticCode <- [minBound .. maxBound], diagnosticCode `elem` deniedCodes]
        <> ")"

checkReportEnforcement :: CheckOptions -> CheckReport.CheckReportEnforcement
checkReportEnforcement options =
  CheckReport.CheckReportEnforcement
    { CheckReport.minLanguage = (.checkMinLanguage) options,
      CheckReport.denyWarnings = (.checkDenyWarnings) options,
      CheckReport.denyCodes = (.checkDenyCodes) options
    }

-- | Write a check report to @--report-out@, creating any missing parent
-- directories first. CI recipes routinely point this at a not-yet-created
-- artifact directory; the coverage writer has always done this.
writeCheckReportFile :: CheckOptions -> CheckReport.CheckReport -> IO ()
writeCheckReportFile options report =
  mapM_
    ( \path -> do
        createDirectoryIfMissing True (takeDirectory path)
        Aeson.encodeFile path report
    )
    ((.checkReportOut) options)

writeSourceCheckReport :: FilePath -> ParsedSource -> CheckedService -> CheckOptions -> [Diagnostic] -> IO ()
writeSourceCheckReport subject parsedSource service options diagnostics =
  writeCheckReportFile
    options
    ( CheckReport.checkReport
        subject
        ((.sourceLanguage) parsedSource)
        service
        enforcement
        diagnostics
        (CheckReport.effectiveDenyCodes enforcement)
    )
  where
    enforcement = checkReportEnforcement options

writeWorkspaceCheckReport :: FilePath -> WorkspaceSpec -> CheckedService -> CheckOptions -> [WorkspaceDiagnostic] -> IO ()
writeWorkspaceCheckReport subject workspace service options diagnostics =
  writeCheckReportFile
    options
    ( CheckReport.workspaceCheckReport
        subject
        workspace
        service
        enforcement
        diagnostics
        (CheckReport.effectiveDenyCodes enforcement)
    )
  where
    enforcement = checkReportEnforcement options

-- | Write the machine report for a workspace refused during composition. The
-- single-spec path already reports the equivalent failure, so a CI job that
-- consumes @--report-out@ must not lose the workspace one.
writeWorkspaceRefusalReport :: FilePath -> CheckOptions -> WorkspaceFailure -> IO ()
writeWorkspaceRefusalReport subject options failure = case failure of
  WorkspaceRefused diagnostics ->
    writeCheckReportFile
      options
      ( CheckReport.workspaceRefusalReport
          subject
          enforcement
          diagnostics
          (CheckReport.effectiveDenyCodes enforcement)
      )
  -- An unreadable or unparseable manifest has no coded diagnostic, exactly as a
  -- `.keiro` parse error has none on the single-spec path. Both write no report.
  _ -> pure ()
  where
    enforcement = checkReportEnforcement options

run :: Command -> IO ()
-- A retired code named by @--deny@ is reported once and then dropped, so the
-- run is exactly that of the same command without it.
run (Check fp options)
  | retired@(_ : _) <- (.checkRetiredDenyCodes) options = do
      reportRetiredDenyCodes "check" retired
      run (Check fp options {checkRetiredDenyCodes = []})
run (Diff fp ref goldens replayImpact gate explain report coverage denyCodes retired@(_ : _)) = do
  reportRetiredDenyCodes "diff" retired
  run (Diff fp ref goldens replayImpact gate explain report coverage denyCodes [])
run (Check fp options) | Composition.isCompositionPath fp = runCompositionCheck fp options
run (Diff fp ref goldens replayImpact gate explain report coverage denyCodes _)
  | Composition.isCompositionPath fp = do
      when
        (any isJust [() <$ goldens, () <$ replayImpact, () <$ report, () <$ coverage])
        (refuseComposition fp "diff report, golden, replay-impact and coverage options apply to individual units")
      runCompositionDiff fp ref gate explain denyCodes
run requested
  | Just fp <- compositionInput requested,
    Composition.isCompositionPath fp =
      refuseComposition fp "composition files support check and diff; run this command on an individual unit"
run (Pretty fp) = run (Parse fp)
-- Workspace dispatch. A @FILE@ ending in @.keiro-workspace@ is a workspace
-- manifest; everything else takes the untouched single-file path below.
run (Parse fp) | isWorkspacePath fp = runWorkspaceParse fp
run (Check fp checkOptionsValue)
  | isWorkspacePath fp = runWorkspaceCheck fp checkOptionsValue
run (Inspect fp format)
  | isWorkspacePath fp = runWorkspaceInspect fp format
run (BehaviorObligations fp format)
  | isWorkspacePath fp = runWorkspaceBehaviorObligations fp format
run (AcceptConformance fp out cliRoot runtime collocate) = do
  let missing :: IO a
      missing = hPutStrLn stderr "accept-conformance needs --runtime-package or a workspace runtime-package" >> exitFailure
      accept ctx service modules package = do
        result <- tryIOError (Conformance.acceptConformance out ctx service modules package)
        either (\err -> hPutStrLn stderr ("accept-conformance: " <> show err) >> exitFailure) TIO.putStrLn result
      planned result = either (\errors -> mapM_ (TIO.hPutStrLn stderr) (renderRefusals errors) >> exitFailure) pure result
  if isWorkspacePath fp
    then do
      (workspace, ctx, effective) <- workspaceInput fp cliRoot runtime collocate
      packageName <- maybe missing pure effective
      plan <- planned (planWorkspaceScaffoldWithRuntimePackageAndGoldens [] (Just packageName) (takeDirectory fp </> "golden-payloads") ctx workspace)
      package <- maybe missing pure plan.conformancePackage
      accept ctx plan.checkedService (map fst plan.modules) package
    else do
      packageName <- maybe missing pure runtime
      (_, sourceIndex, service, ctx) <- standaloneInput fp cliRoot collocate
      modules <- planned (planIndexedServiceScaffoldWithRuntimePackageAndGoldens [] (Just packageName) sourceIndex ctx service)
      case Conformance.planConformancePackage (Conformance.StandaloneConformanceService ctx.name) packageName (serviceConformanceModuleName ctx) service of
        Left failures -> mapM_ (TIO.hPutStrLn stderr) (concatMap Conformance.renderConformancePackageFailure failures) >> exitFailure
        Right package -> accept ctx service modules package
run (Scaffold fp out cliRoot cliRuntimePackage cliCollocate forceGeneratedOverwrite cliGoldens comparisonRequest topologyOut)
  | isWorkspacePath fp = runWorkspaceScaffold fp out cliRoot cliRuntimePackage cliCollocate forceGeneratedOverwrite cliGoldens comparisonRequest topologyOut
run (Diff fp ref emitGoldensRoot replayImpactOut gatedSurfaces explain reportOut coverageOptions denyCodes _)
  | isWorkspacePath fp = runWorkspaceDiff fp ref emitGoldensRoot replayImpactOut gatedSurfaces explain reportOut coverageOptions denyCodes
run (Parse fp) = do
  input <- TIO.readFile fp
  case parseSourceDocument fp input of
    Left failure -> do
      hPutStrLn stderr (T.unpack (renderParseFailure failure))
      exitFailure
    Right ParsedSourceDocument {parsedSource = parsedSource} -> do
      TIO.putStrLn (renderSource parsedSource)
run (Check fp options) = do
  input <- TIO.readFile fp
  case parseSourceDocument fp input of
    Left failure -> do
      hPutStrLn stderr (T.unpack (renderParseFailure failure))
      -- Every coded source-language refusal writes the report (plan 358, F8);
      -- a plain syntax error has no code and writes none.
      case failure of
        SourceLanguageFailure diagnostic ->
          writeCheckReportFile options (CheckReport.sourceRefusalReport fp (checkReportEnforcement options) diagnostic)
        BodyGrammarFailure _ -> pure ()
      exitFailure
    Right ParsedSourceDocument {parsedSource = parsedSource, sourceIndex = sourceIndex} -> do
      validateCheckDenyCodes options
      let service = checkedSource parsedSource
          spec = checkedSpec service
          floorDiags = maybe [] (\floorVersion -> minimumLanguageDiagnostics floorVersion ((.sourceLanguage) parsedSource)) ((.checkMinLanguage) options)
          semanticDiags = floorDiags <> checkIndexedServiceDiagnostics Nothing sourceIndex (mkContext Nothing False spec) service
          semanticFailed = any ((== Error) . (.severity)) semanticDiags
      mapM_ (TIO.hPutStrLn stderr . renderDiagnostic fp) semanticDiags
      -- Coverage is part of this invocation's diagnostic surface, not a
      -- success-path artifact: its findings must reach the deny policy, the exit
      -- code, and the check report. It still runs only after semantic validation
      -- passes, because an unresolvable graph has nothing to cover.
      coveragePlan <- planCheckCoverage fp service (if semanticFailed then Nothing else (.checkCoverage) options)
      coverageOk <- emitPlannedCoverage coveragePlan
      let diags = semanticDiags <> plannedCoverageDiagnostics coveragePlan
          deniedWarningCodes = deniedSourceWarningCodes options diags
      emitDeniedWarningSummary deniedWarningCodes
      writeSourceCheckReport fp parsedSource service options diags
      if semanticFailed || not coverageOk || not (null deniedWarningCodes)
        then exitFailure
        else do
          when ((.checkEmit) options) (TIO.putStrLn (renderSource parsedSource))
          if (.checkExplainBindings) options
            then case bindingObligationsForService service of
              Left graphErrors -> do
                hPutStrLn stderr ("validated spec did not resolve its mapped type graph: " <> show graphErrors)
                exitFailure
              Right obligations -> TIO.putStrLn (renderBindingObligations ((.context) spec) obligations)
            else pure ()
          when (not ((.checkEmit) options) && not ((.checkExplainBindings) options)) (putStrLn "OK")
run (Scaffold fp out cliRoot cliRuntimePackage cliCollocate forceGeneratedOverwrite cliGoldens comparisonRequest topologyOut) = do
  (parsedSource, sourceIndex, service, ctx) <- standaloneInput fp cliRoot cliCollocate
  let spec = checkedSpec service
      goldenRoot = fromMaybe (takeDirectory fp </> "golden-payloads") cliGoldens
  goldens <- loadGoldenPayloads goldenRoot spec
  case (planIndexedServiceScaffoldWithRuntimePackageAndGoldens goldens cliRuntimePackage sourceIndex ctx service, traverse (\(name, _) -> codecComparisonModule ctx service (T.pack name)) comparisonRequest) of
    (Left refusals, _) -> do
      mapM_ (TIO.hPutStrLn stderr) (renderRefusals refusals)
      exitFailure
    (_, Left comparisonError) -> TIO.hPutStrLn stderr comparisonError >> exitFailure
    (Right modules, Right comparisonModule) -> do
      -- The comparison preflight writes nothing and may throw, so it runs
      -- before the topology's temporary file exists (plan 358, F9).
      comparisonReady <- preflightComparison out comparisonRequest comparisonModule
      topologyExport <- prepareTopologyOut fp out [fp] (map (.path) modules) (snd <$> comparisonRequest) topologyOut
      discardTopologyOutOnFailure topologyExport $ case comparisonReady of
        Left comparisonError -> TIO.hPutStrLn stderr comparisonError >> exitFailure
        Right () -> do
          result <- executeServiceScaffoldWithRuntimePackage cliRuntimePackage out forceGeneratedOverwrite fp ((.sourceLanguage) parsedSource) ctx service modules
          case result of
            Left refusals -> do
              mapM_ (TIO.hPutStrLn stderr) (renderRefusals refusals)
              exitFailure
            Right report -> do
              mapM_ (TIO.hPutStrLn stderr) (renderScaffoldReport report)
              writeComparison comparisonRequest comparisonModule
              writeTopologyOut topologyExport
run (New kind) =
  case skeletonFor (T.pack kind) of
    Left err -> hPutStrLn stderr (T.unpack err) >> exitFailure
    Right skel -> TIO.putStr skel
run (Inspect fp InspectionJson) = do
  input <- TIO.readFile fp
  case parseSourceDocument fp input of
    Left failure -> hPutStrLn stderr (T.unpack (renderParseFailure failure)) >> exitFailure
    Right ParsedSourceDocument {parsedSource = parsedSource} -> do
      TLIO.putStrLn
        (AesonText.encodeToLazyText (sourceInspection fp ((.sourceLanguage) parsedSource) (checkedSource parsedSource)))
run (Topology fp TopologyJson checkFile) = case checkFile of
  Nothing -> renderTopology fp >>= either refuse BS.putStr
  Just committed -> checkTopology fp committed
  where
    refuse diagnostics = mapM_ (TIO.hPutStrLn stderr) diagnostics >> exitFailure
run (BehaviorObligations fp format) = do
  input <- TIO.readFile fp
  case parseSourceDocument fp input of
    Left failure -> hPutStrLn stderr (T.unpack (renderParseFailure failure)) >> exitFailure
    Right ParsedSourceDocument {parsedSource = parsedSource, sourceIndex = sourceIndex} -> do
      let service = checkedSource parsedSource
          spec = checkedSpec service
          diagnostics = validateService service
      mapM_ (TIO.hPutStrLn stderr . renderDiagnostic fp) diagnostics
      if any ((== Error) . (.severity)) diagnostics
        then exitFailure
        else case sourceAwareBehaviorReport fp Nothing sourceIndex spec of
          Left failure -> renderBehaviorReportFailure failure
          Right report -> writeBehaviorReport format report
run (Diff fp ref emitGoldensRoot replayImpactOut gatedSurfaces explain reportOut coverageOptions denyCodes _) = do
  -- Resolve the spec to a repo-relative path so `git show <ref>:<relpath>` works.
  let dir = takeDirectory fp
  rootRes <- git dir ["rev-parse", "--show-toplevel"]
  case rootRes of
    Left err -> hPutStrLn stderr err >> exitFailure
    Right rootRaw -> do
      let repoRoot = trim rootRaw
      absFp <- canonicalizePath fp
      let relPath = makeRelative repoRoot absFp
      oldRes <- git repoRoot ["show", ref <> ":" <> relPath]
      case oldRes of
        Left err -> hPutStrLn stderr ("git show " <> ref <> ":" <> relPath <> " failed:\n" <> err) >> exitFailure
        Right oldText -> do
          newText <- TIO.readFile fp
          case (,) <$> parseSourceDocument (ref <> ":" <> relPath) (T.pack oldText) <*> parseSourceDocument fp newText of
            Left failure -> hPutStrLn stderr (T.unpack (renderParseFailure failure)) >> exitFailure
            Right
              ( ParsedSourceDocument {parsedSource = oldSource},
                ParsedSourceDocument {parsedSource = newSource}
                ) -> do
                let oldService = checkedSource oldSource
                    newService = checkedSource newSource
                case (,) <$> diffSources oldSource newSource <*> replayImpactServices oldService newService of
                  Left surfaceError -> TIO.hPutStrLn stderr (renderFoldSurfaceError surfaceError) >> exitFailure
                  Right (changes, impact) -> do
                    written <- maybe (pure []) (\root -> emitGoldenPayloads root oldService newService) emitGoldensRoot
                    mapM_ (putStrLn . ("golden: wrote synthesized weak stand-in " <>)) written
                    let effectiveGate = gateWith gatedSurfaces
                        semanticImpact = CheckedDiff.mappedSemanticImpactForServices oldService newService
                        coordination = coordinationImpact oldService newService semanticImpact
                    mapM_ (TIO.putStrLn . renderFinding) changes
                    mapM_ TIO.putStrLn (renderSemanticImpact semanticImpact)
                    mapM_ TIO.putStrLn (renderCoordinationImpact coordination)
                    when explain $
                      mapM_ (TIO.putStrLn . renderExplainBlock) (filter shouldExplain changes)
                    TIO.putStrLn (renderReplayImpact impact)
                    mapM_ (`Aeson.encodeFile` impact) replayImpactOut
                    mapM_ (\path -> Aeson.encodeFile path (diffReportWithImpacts effectiveGate changes semanticImpact coordination)) reportOut
                    coverageOk <- runDiffCoverage fp (T.pack ref) oldService newService coverageOptions
                    let deniedWarningCodes = deniedDiffWarningCodes denyCodes changes
                    emitDeniedDiffSummary deniedWarningCodes
                    if any (gatedBreaking effectiveGate) changes || any ((== CoordinationBreaking) . (.severity)) coordination || not coverageOk || not (null deniedWarningCodes) then exitFailure else pure ()

-- | @parse@ on a workspace manifest: read it, parse it, and print it back in
-- canonical form (clauses in order, members codepoint-sorted).
runWorkspaceParse :: FilePath -> IO ()
runWorkspaceParse fp = do
  input <- TIO.readFile fp
  case parseWorkspaceManifest fp input of
    Left err -> do
      hPutStrLn stderr (T.unpack err)
      exitFailure
    Right manifest -> TIO.putStrLn (renderWorkspaceManifest manifest)

sourceInspection :: FilePath -> SourceLanguage -> CheckedService -> Aeson.Value
sourceInspection path sourceLanguage service =
  Aeson.object
    [ "schema" .= ("keiro-dsl/source-inspection/1" :: T.Text),
      "kind" .= ("source" :: T.Text),
      "path" .= path,
      "sourceForm" .= declaredSourceForm,
      "declaredLanguageVersion" .= Just (effectiveLanguageVersion sourceLanguage),
      "effectiveLanguageVersion" .= effectiveLanguageVersion sourceLanguage,
      "effectiveSemanticContract" .= checkedLanguageContract service
    ]

runWorkspaceInspect :: FilePath -> InspectionFormat -> IO ()
runWorkspaceInspect fp InspectionJson = do
  loaded <- loadWorkspace (fileContentSource (takeDirectory fp)) fp
  case loaded of
    Left failure -> do
      mapM_ (TIO.hPutStrLn stderr) (renderWorkspaceFailure fp failure)
      exitFailure
    Right workspace -> do
      TLIO.putStrLn
        ( AesonText.encodeToLazyText
            ( Aeson.object
                [ "schema" .= ("keiro-dsl/source-inspection/1" :: T.Text),
                  "kind" .= ("workspace" :: T.Text),
                  "path" .= fp,
                  "service" .= (.service) workspace,
                  "effectiveSemanticContract" .= checkedLanguageContract (checkedWorkspace workspace),
                  "members" .= map memberInspection ((.members) workspace)
                ]
            )
        )
  where
    memberInspection member =
      Aeson.object
        [ "path" .= (.path) member,
          "sourceForm" .= declaredSourceForm,
          "declaredLanguageVersion" .= Just (effectiveLanguageVersion sourceLanguage),
          "effectiveLanguageVersion" .= effectiveLanguageVersion sourceLanguage
        ]
      where
        sourceLanguage = (.sourceLanguage) member

-- | Load, check and export the source or workspace at the given path. Left
-- carries the rendered diagnostics that refuse the export. The @topology@
-- command, @scaffold --topology-out@ and @topology --check@ all call this, so
-- the three cannot disagree on the bytes.
renderTopology :: FilePath -> IO (Either [T.Text] BS.ByteString)
renderTopology fp
  | isWorkspacePath fp = do
      (source, recorded) <- digestingContentSource (takeDirectory fp)
      loaded <- loadWorkspace source fp
      case loaded of
        Left failure -> pure (Left (renderWorkspaceFailure fp failure))
        Right workspace -> do
          -- The whole-service validation `check` runs on a workspace.
          let diagnostics = checkWorkspace workspace
          if any ((== Error) . (.severity)) diagnostics
            then pure (Left (map (renderWorkspaceDiagnostic fp) diagnostics))
            else do
              -- Digests of the bytes the loader parsed, never a second read. A
              -- member missing here is reported as TopologyMissingDigest.
              digestOf <- readIORef recorded
              let digests =
                    [ (path, digest)
                    | member <- (.members) workspace,
                      let path = (.path) member,
                      Just digest <- [Map.lookup path digestOf]
                    ]
              pure (exportTopology TopologyWorkspace fp workspace digests)
  | otherwise = do
      -- Read the bytes once: the digest and the parse must see the same
      -- content, and /dev/stdin cannot be read twice.
      bytes <- BS.readFile fp
      case TE.decodeUtf8' bytes of
        Left decodeError -> pure (Left [T.pack (fp <> ": not valid UTF-8: " <> show decodeError)])
        Right input -> case parseSourceDocument fp input of
          Left failure -> pure (Left [renderParseFailure failure])
          Right document@ParsedSourceDocument {parsedSource = parsedSource, sourceIndex = sourceIndex} -> do
            let service = checkedSource parsedSource
                diagnostics = checkIndexedServiceDiagnostics Nothing sourceIndex (mkContext Nothing False (checkedSpec service)) service
            pure $
              if any ((== Error) . (.severity)) diagnostics
                then Left (map (renderDiagnostic fp) diagnostics)
                else case oneMemberParsedDocumentWorkspace fp document of
                  Left failure -> Left [T.pack ("topology: cannot index " <> fp <> ": " <> show failure)]
                  Right workspace -> exportTopology TopologySingleSource fp workspace [(takeFileName fp, memberDigest bytes)]

-- | Read files under a directory like 'fileContentSource', but read bytes,
-- record each file's 'memberDigest' under the relative path it was asked for,
-- and decode it as UTF-8 regardless of the process locale. The topology export
-- digests exactly the bytes the workspace loader parsed.
digestingContentSource :: FilePath -> IO (ContentSource, IORef (Map.Map FilePath T.Text))
digestingContentSource root = do
  recorded <- newIORef Map.empty
  let readRelative relative = do
        let full = if root == "." then relative else root </> relative
        exists <- doesFileExist full
        if not exists
          then pure (Left ("no such file: " <> T.pack full))
          else do
            attempt <- try (BS.readFile full)
            case attempt of
              Left readError -> pure (Left (T.pack (show (readError :: IOException))))
              Right bytes -> case TE.decodeUtf8' bytes of
                Left decodeError -> pure (Left ("not valid UTF-8: " <> T.pack (show decodeError)))
                Right text -> do
                  modifyIORef' recorded (Map.insert relative (memberDigest bytes))
                  pure (Right text)
  pure (ContentSource {csRead = readRelative}, recorded)

exportTopology :: TopologySourceKind -> FilePath -> WorkspaceSpec -> [(FilePath, T.Text)] -> Either [T.Text] BS.ByteString
exportTopology sourceKind fp workspace digests =
  either (Left . pure . renderTopologyError) (Right . encodeServiceTopology) (buildServiceTopology sourceKind fp workspace digests)

-- | @topology --check FILE@: regenerate and compare bytes. On a difference,
-- name every member whose recorded digest differs, is new or was removed; when
-- every digest matches, say that the document differs with unchanged sources
-- (usually a keiro-dsl upgrade, because the generator version is recorded).
checkTopology :: FilePath -> FilePath -> IO ()
checkTopology fp committedPath = do
  committedRead <- try (BS.readFile committedPath) :: IO (Either IOException BS.ByteString)
  committedBytes <- either (const unreadable) pure committedRead
  committed <- maybe unreadable pure (topologySummary committedBytes)
  rendered <- renderTopology fp
  currentBytes <- case rendered of
    Left diagnostics -> mapM_ (TIO.hPutStrLn stderr) diagnostics >> exitFailure
    Right bytes -> pure bytes
  when (currentBytes == committedBytes) exitSuccess
  current <- case topologySummary currentBytes of
    Nothing -> TIO.hPutStrLn stderr "topology check: internal error: the regenerated document does not decode" >> exitFailure
    Just summary -> pure summary
  let recorded = Map.fromList committed.members
      present = Map.fromList current.members
      memberLines =
        [ case Map.lookup path recorded of
            Nothing -> "topology stale: member '" <> T.pack path <> "' is not recorded in " <> T.pack committedPath
            Just recordedDigest -> "topology stale: member '" <> T.pack path <> "' changed (recorded " <> recordedDigest <> ", current " <> currentDigest <> ")"
        | (path, currentDigest) <- Map.toList present,
          Map.lookup path recorded /= Just currentDigest
        ]
          <> [ "topology stale: recorded member '" <> T.pack path <> "' is no longer a source member"
             | path <- Map.keys recorded,
               not (Map.member path present)
             ]
      -- With every member digest equal, blame the first remaining fact that
      -- differs: the generator, then the manifest (service name or source file
      -- name, which are not members and carry no digest).
      unchangedLine
        | committed.generatorVersion /= current.generatorVersion =
            "topology stale: document differs with unchanged sources (generated by keiro-dsl "
              <> committed.generatorVersion
              <> ", current keiro-dsl "
              <> current.generatorVersion
              <> "); regenerate it"
        | committed.service /= current.service || committed.source /= current.source =
            "topology stale: the service or manifest changed (recorded service '"
              <> committed.service
              <> "', current '"
              <> current.service
              <> "'"
              <> ( if committed.source /= current.source
                     then "; recorded source '" <> committed.source <> "', current '" <> current.source <> "'"
                     else ""
                 )
              <> "); regenerate it"
        | otherwise =
            "topology stale: document differs with unchanged sources and the same keiro-dsl version; regenerate it"
  mapM_ (TIO.hPutStrLn stderr) (if null memberLines then [unchangedLine] else memberLines)
  exitWith (ExitFailure 1)
  where
    unreadable :: IO a
    unreadable = do
      TIO.hPutStrLn stderr ("topology check: cannot read '" <> T.pack committedPath <> "' as a keiro-dsl service-topology document")
      exitWith (ExitFailure 1)

-- | The facts @topology --check@ compares when two documents differ.
data TopologySummary = TopologySummary
  { schema :: T.Text,
    service :: T.Text,
    -- | The source kind and file name, as @kind:path@.
    source :: T.Text,
    members :: [(FilePath, T.Text)],
    generatorVersion :: T.Text
  }

-- | The schema id, service, source, members (path and digest) and generator
-- version a topology document records, or Nothing when the bytes are not a
-- service-topology document.
topologySummary :: BS.ByteString -> Maybe TopologySummary
topologySummary bytes = Aeson.decodeStrict bytes >>= AesonTypes.parseMaybe parser
  where
    parser = Aeson.withObject "service topology" $ \document -> do
      schema <- document .: "schema"
      unless ("keiro-dsl/service-topology/" `T.isPrefixOf` schema) (fail "not a service-topology schema id")
      service <- document .: "service"
      sourceObject <- document .: "source"
      sourceKind <- sourceObject .: "kind"
      sourcePath <- sourceObject .: "path"
      members <- document .: "members" >>= mapM (Aeson.withObject "member" (\member -> (,) <$> member .: "path" <*> member .: "sha256"))
      generator <- document .: "generator"
      version <- generator .: "version"
      pure
        TopologySummary
          { schema = schema,
            service = service,
            source = sourceKind <> ":" <> sourcePath,
            members = members,
            generatorVersion = version
          }

-- | A prepared @scaffold --topology-out@: the document already written to a
-- temporary file beside the target, and the directories created to hold it.
data TopologyExport = TopologyExport
  { target :: FilePath,
    temporary :: FilePath,
    -- | Innermost first, so they can be removed in order.
    createdDirectories :: [FilePath]
  }

-- | Prepare @scaffold --topology-out@ before anything is written: refuse a
-- path that would overwrite a scaffold input or output, render the document,
-- and prove the target writable by writing the document to
-- @<target>.keiro-dsl-tmp@ in the target's directory. The caller renames it
-- onto the target only after the scaffold succeeds ('writeTopologyOut') and
-- removes it on every other path ('discardTopologyOutOnFailure').
prepareTopologyOut :: FilePath -> FilePath -> [FilePath] -> [FilePath] -> Maybe FilePath -> Maybe FilePath -> IO (Maybe TopologyExport)
prepareTopologyOut _ _ _ _ _ Nothing = pure Nothing
prepareTopologyOut fp out inputs plannedModules comparisonOut (Just exportPath) = do
  exportCanonical <- canonicalizePath exportPath
  outCanonical <- canonicalizePath out
  -- The comparison module is planned apart from the scaffold modules, so its
  -- requested path is protected here too (plan 358, F9).
  protected <- mapM canonicalizePath (inputs <> map (out </>) plannedModules <> maybe [] pure comparisonOut)
  -- Ledgers, Cabal fragments, build manifests and migration reports all live
  -- directly under --out with a keiro-dsl- prefix.
  let scaffoldRecord = takeDirectory exportCanonical == outCanonical && "keiro-dsl-" `isPrefixOf` takeFileName exportCanonical
  when (exportCanonical `elem` protected || scaffoldRecord) $ do
    hPutStrLn stderr ("scaffold: --topology-out " <> exportPath <> " names a scaffold input, a generated or create-once module, the --comparison-out file, or a keiro-dsl record under --out; nothing was written")
    exitFailure
  let cannotWrite :: String -> IO a
      cannotWrite reason = do
        hPutStrLn stderr ("scaffold: --topology-out " <> exportPath <> " cannot be written: " <> reason <> "; nothing was written")
        exitFailure
      -- The scaffold creates --out and every directory above a planned module.
      scaffoldDirectory = exportCanonical == outCanonical || any ((addTrailingPathSeparator exportCanonical `isPrefixOf`) . normalise) (outCanonical : protected)
  isDirectory <- doesDirectoryExist exportPath
  when isDirectory (cannotWrite "it is a directory")
  when scaffoldDirectory (cannotWrite "it is a directory the scaffold creates")
  let temporary = exportPath <> ".keiro-dsl-tmp"
  temporaryExists <- doesPathExist temporary
  when temporaryExists (cannotWrite ("its temporary file " <> temporary <> " already exists"))
  rendered <- renderTopology fp
  bytes <- case rendered of
    Left diagnostics -> mapM_ (TIO.hPutStrLn stderr) diagnostics >> exitFailure
    Right bytes -> pure bytes
  missing <- missingDirectories (takeDirectory exportPath)
  created <- try (mapM_ createDirectory (reverse missing) >> BS.writeFile temporary bytes) :: IO (Either IOException ())
  case created of
    Left writeError -> do
      removeCreatedDirectories missing
      cannotWrite (show writeError)
    Right () -> pure (Just TopologyExport {target = exportPath, temporary = temporary, createdDirectories = missing})
  where
    -- The directories that do not exist yet, innermost first.
    missingDirectories directory = do
      exists <- doesPathExist directory
      if exists || takeDirectory directory == directory
        then pure []
        else (directory :) <$> missingDirectories (takeDirectory directory)

-- | Publish a prepared export after a successful scaffold.
writeTopologyOut :: Maybe TopologyExport -> IO ()
writeTopologyOut = mapM_ $ \export -> renameFile export.temporary export.target

-- | Run the scaffold; if it exits or fails before 'writeTopologyOut' published
-- the export, remove the temporary file and the directories made for it.
discardTopologyOutOnFailure :: Maybe TopologyExport -> IO a -> IO a
discardTopologyOutOnFailure export scaffold = scaffold `onException` mapM_ discard export
  where
    discard prepared = do
      _ <- try (removeFile prepared.temporary) :: IO (Either IOException ())
      removeCreatedDirectories prepared.createdDirectories

-- | Remove directories innermost first, stopping silently at one that is not
-- empty or cannot be removed.
removeCreatedDirectories :: [FilePath] -> IO ()
removeCreatedDirectories = \case
  [] -> pure ()
  directory : rest -> do
    removed <- try (removeDirectory directory) :: IO (Either IOException ())
    either (const (pure ())) (const (removeCreatedDirectories rest)) removed

runWorkspaceBehaviorObligations :: FilePath -> BehaviorFormat -> IO ()
runWorkspaceBehaviorObligations fp format = do
  loaded <- loadWorkspace (fileContentSource (takeDirectory fp)) fp
  case loaded of
    Left failure -> mapM_ (TIO.hPutStrLn stderr) (renderWorkspaceFailure fp failure) >> exitFailure
    Right workspace -> do
      let diagnostics = checkWorkspace workspace
      mapM_ (TIO.hPutStrLn stderr . renderWorkspaceDiagnostic fp) diagnostics
      if any ((== Error) . (.severity)) diagnostics
        then exitFailure
        else case workspaceBehaviorReport workspace of
          Left failure -> renderBehaviorReportFailure failure
          Right report -> writeBehaviorReport format report

workspaceBehaviorReport :: WorkspaceSpec -> Either BehaviorReportFailure Behavior.BehaviorObligationsReport
workspaceBehaviorReport workspace =
  sourceAwareBehaviorReport
    ((.manifestPath) workspace)
    (Just ((.service) workspace))
    ((.sourceIndex) workspace)
    (checkedSpec (checkedWorkspace workspace))
    >>= \report ->
      pure
        Behavior.BehaviorObligationsReport
          { Behavior.subject = report.subject,
            Behavior.workspaceService = report.workspaceService,
            Behavior.requirements =
              map
                (Behavior.attributeBehaviorOwner (fmap fst . nodeOwner workspace.ownership "aggregate"))
                report.requirements
          }

data BehaviorReportFailure
  = BehaviorReportDerivationFailed ![Behavior.BehaviorDerivationError]
  | BehaviorReportSourceFailed ![BehaviorSource.BehaviorSourceFailure]

sourceAwareBehaviorReport :: FilePath -> Maybe T.Text -> SemanticSourceIndex -> Spec -> Either BehaviorReportFailure Behavior.BehaviorObligationsReport
sourceAwareBehaviorReport subject workspaceService sourceIndex spec = do
  requirements <- either (Left . BehaviorReportDerivationFailed) Right (Behavior.deriveBehaviorRequirements spec)
  sourceEntries <- either (Left . BehaviorReportSourceFailed) Right (BehaviorSource.planBehaviorSourceMap requirements sourceIndex)
  pure
    Behavior.BehaviorObligationsReport
      { Behavior.subject = subject,
        Behavior.workspaceService = workspaceService,
        Behavior.requirements = BehaviorSource.attachBehaviorSourceLocations sourceEntries requirements
      }

writeBehaviorReport :: BehaviorFormat -> Behavior.BehaviorObligationsReport -> IO ()
writeBehaviorReport format report = case format of
  BehaviorText -> TIO.putStr (Behavior.renderBehaviorObligationsText report)
  BehaviorJson -> TIO.putStrLn (Behavior.encodeBehaviorObligationsJson report)

renderBehaviorErrors :: [Behavior.BehaviorDerivationError] -> IO ()
renderBehaviorErrors errors = do
  mapM_ (hPutStrLn stderr . ("behavior obligation derivation failed: " <>) . show) errors
  exitFailure

renderBehaviorReportFailure :: BehaviorReportFailure -> IO ()
renderBehaviorReportFailure failure = case failure of
  BehaviorReportDerivationFailed errors -> renderBehaviorErrors errors
  BehaviorReportSourceFailed errors -> do
    mapM_
      ( \sourceFailure ->
          hPutStrLn
            stderr
            ( show ((.code) sourceFailure)
                <> " "
                <> T.unpack (Behavior.unBehaviorKey ((.key) sourceFailure))
                <> ": "
                <> T.unpack ((.message) sourceFailure)
            )
      )
      errors
    exitFailure

-- | @check@ on a workspace manifest: compose the whole service from its member
-- @.keiro@ files and validate it as one contract. Diagnostics are rendered
-- against the member file and line that produced them, and a single diagnostic
-- may cite several files at once.
--
-- The success options work against the merged graph, which is an ordinary 'Spec':
-- @--emit@ prints the canonical whole-service view, @--explain-bindings@ lists the
-- service's binding obligations, and the coverage options report on the merged
-- mapped-type graph with the manifest as the report's subject.
runWorkspaceCheck :: FilePath -> CheckOptions -> IO ()
runWorkspaceCheck fp options = do
  validateCheckDenyCodes options
  loaded <- loadWorkspace (fileContentSource (takeDirectory fp)) fp
  case loaded of
    Left failure -> do
      mapM_ (TIO.hPutStrLn stderr) (renderWorkspaceFailure fp failure)
      writeWorkspaceRefusalReport fp options failure
      exitFailure
    Right workspace -> do
      let service = checkedWorkspace workspace
          floorDiags = maybe [] (\floorVersion -> minimumWorkspaceLanguageDiagnostics floorVersion workspace) ((.checkMinLanguage) options)
          semanticDiags = floorDiags <> checkWorkspaceForService workspace service
          spec = checkedSpec service
          semanticFailed = any ((== Error) . (.severity)) semanticDiags
      mapM_ (TIO.hPutStrLn stderr . renderWorkspaceDiagnostic fp) semanticDiags
      -- Same contract as the single-spec path: coverage findings are gated
      -- diagnostics, not success-path output. See `run (Check …)` above.
      coveragePlan <- planCheckCoverage fp service (if semanticFailed then Nothing else (.checkCoverage) options)
      coverageOk <- emitPlannedCoverage coveragePlan
      let diags = semanticDiags <> map (workspaceCoverageDiagnostic fp) (plannedCoverageFindings coveragePlan)
          deniedWarningCodes = deniedWorkspaceWarningCodes options diags
      emitDeniedWarningSummary deniedWarningCodes
      writeWorkspaceCheckReport fp workspace service options diags
      if semanticFailed || not coverageOk || not (null deniedWarningCodes)
        then exitFailure
        else do
          when ((.checkEmit) options) (TIO.putStrLn (renderSpec spec))
          if (.checkExplainBindings) options
            then case bindingObligationsForService service of
              Left graphErrors -> do
                hPutStrLn stderr ("validated workspace did not resolve its mapped type graph: " <> show graphErrors)
                exitFailure
              Right obligations -> TIO.putStrLn (renderBindingObligations ((.context) workspace) obligations)
            else pure ()
          when (not ((.checkEmit) options) && not ((.checkExplainBindings) options)) (putStrLn "OK")

-- | @scaffold@ on a workspace manifest: compose the whole service, then plan
-- and emit the complete module set for every member in one invocation.
--
-- Every refusal — a member that will not parse, a cross-member conflict, a
-- validation error anywhere in the merged graph, a module-path collision, a golden
-- fixture stranded beside a member, a Generated target without the banner — is
-- raised before the first output byte changes, exactly as on the single-file path.
--
-- The context is folded with the same precedence the single-file path uses: a CLI
-- flag beats the workspace authority, which (per EP-153) beats a member clause.
-- The single-file branch below is not touched, so existing users' bytes are
-- unchanged by construction.
runWorkspaceScaffold ::
  FilePath ->
  FilePath ->
  Maybe String ->
  Maybe RuntimePackageName ->
  Bool ->
  Bool ->
  Maybe FilePath ->
  Maybe (String, FilePath) ->
  Maybe FilePath ->
  IO ()
runWorkspaceScaffold fp out cliRoot cliRuntimePackage cliCollocate forceGeneratedOverwrite cliGoldens comparisonRequest topologyOut = do
  (workspace, ctx, effectiveRuntimePackage) <- workspaceInput fp cliRoot cliRuntimePackage cliCollocate
  let service = checkedWorkspace workspace
      spec = checkedSpec service
      goldenRoot = fromMaybe (takeDirectory fp </> "golden-payloads") cliGoldens
  goldens <- loadGoldenPayloads goldenRoot spec
  case ( planWorkspaceScaffoldWithRuntimePackageAndGoldens goldens effectiveRuntimePackage goldenRoot ctx workspace,
         traverse (\(name, _) -> codecComparisonModule ctx service (T.pack name)) comparisonRequest
       ) of
    (Left refusals, _) -> do
      mapM_ (TIO.hPutStrLn stderr) (renderRefusals refusals)
      exitFailure
    (_, Left comparisonError) -> TIO.hPutStrLn stderr comparisonError >> exitFailure
    (Right plan, Right comparisonModule) -> do
      let memberInputs = [workspaceDisplayPath fp (WorkspaceMemberFile ((.path) member)) | member <- (.members) workspace]
      comparisonReady <- preflightComparison out comparisonRequest comparisonModule
      topologyExport <- prepareTopologyOut fp out (fp : memberInputs) (map ((.path) . fst) ((.modules) plan)) (snd <$> comparisonRequest) topologyOut
      discardTopologyOutOnFailure topologyExport $ case comparisonReady of
        Left comparisonError -> TIO.hPutStrLn stderr comparisonError >> exitFailure
        Right () -> do
          result <- executeWorkspaceScaffold out forceGeneratedOverwrite plan
          case result of
            Left refusals -> do
              mapM_ (TIO.hPutStrLn stderr) (renderRefusals refusals)
              exitFailure
            Right report -> do
              mapM_ (TIO.hPutStrLn stderr) (renderWorkspaceScaffoldReport report)
              writeComparison comparisonRequest comparisonModule
              writeTopologyOut topologyExport

standaloneInput :: FilePath -> Maybe String -> Bool -> IO (ParsedSource, SemanticSourceIndex, CheckedService, Context)
standaloneInput fp cliRoot cliCollocate = do
  input <- TIO.readFile fp
  case parseSourceDocument fp input of
    Left failure -> do
      hPutStrLn stderr (T.unpack (renderParseFailure failure))
      exitFailure
    Right ParsedSourceDocument {parsedSource = parsedSource, sourceIndex = sourceIndex} -> do
      let service = checkedSource parsedSource
      -- Validation gate: never scaffold an invalid spec. Abort on any
      -- error-severity diagnostic before writing a single module.
      let diags = validateService service
      mapM_ (TIO.hPutStrLn stderr . renderDiagnostic fp) diags
      when (any ((== Error) . (.severity)) diags) exitFailure
      let ctx = mkContext cliRoot cliCollocate (checkedSpec service)
      pure (parsedSource, sourceIndex, service, ctx)

workspaceInput :: FilePath -> Maybe String -> Maybe RuntimePackageName -> Bool -> IO (WorkspaceSpec, Context, Maybe RuntimePackageName)
workspaceInput fp cliRoot cliRuntimePackage cliCollocate = do
  loaded <- loadWorkspace (fileContentSource (takeDirectory fp)) fp
  case loaded of
    Left failure -> do
      mapM_ (TIO.hPutStrLn stderr) (renderWorkspaceFailure fp failure)
      exitFailure
    Right workspace -> do
      -- Validation gate: never scaffold an invalid service. Abort on any
      -- error-severity diagnostic before writing a single module.
      let diags = checkWorkspace workspace
      mapM_ (TIO.hPutStrLn stderr . renderWorkspaceDiagnostic fp) diags
      when (any ((== Error) . (.severity)) diags) exitFailure
      let ctx = workspaceContext cliRoot cliCollocate workspace
          effectiveRuntimePackage = case cliRuntimePackage of
            Just packageName -> Just packageName
            Nothing -> (.runtimePackage) workspace
      pure (workspace, ctx, effectiveRuntimePackage)

-- | @diff@ on a workspace manifest: compose the working-tree service and the
-- service described by the manifest and member blobs at @--since@, then feed both
-- merged specs through the existing differ, replay-impact analysis, coverage
-- report, golden emission, and gates.
--
-- The historical side is read exclusively through 'ContentSource'.  In
-- particular, member paths are joined textually beneath the manifest's
-- repository-relative directory; they are never canonicalized because an old
-- member may no longer exist in the working tree.
runWorkspaceDiff ::
  FilePath ->
  String ->
  Maybe FilePath ->
  Maybe FilePath ->
  [CompatibilitySurface] ->
  Bool ->
  Maybe FilePath ->
  Maybe DiffCoverageOptions ->
  [DiagnosticCode] ->
  IO ()
runWorkspaceDiff fp ref emitGoldensRoot replayImpactOut gatedSurfaces explain reportOut coverageOptions denyCodes = do
  let dir = takeDirectory fp
  rootRes <- git dir ["rev-parse", "--show-toplevel"]
  case rootRes of
    Left err -> hPutStrLn stderr err >> exitFailure
    Right rootRaw -> do
      let repoRoot = trim rootRaw
      absFp <- canonicalizePath fp
      let relManifestPath = makeRelative repoRoot absFp
          relManifestDir = takeDirectory relManifestPath
          oldSource = gitContentSource repoRoot ref relManifestDir
      refRes <- git repoRoot ["cat-file", "-e", ref <> "^{commit}"]
      case refRes of
        Left err -> hPutStrLn stderr err >> exitFailure
        Right _ -> do
          newLoaded <- loadWorkspace (fileContentSource dir) fp
          case newLoaded of
            Left failure -> printWorkspaceFailure fp failure
            Right newWorkspace -> do
              currentManifestText <- TIO.readFile fp
              case parseWorkspaceManifest fp currentManifestText of
                Left err -> hPutStrLn stderr (T.unpack err) >> exitFailure
                Right currentManifest -> do
                  oldManifestRes <- git repoRoot ["show", ref <> ":" <> relManifestPath]
                  (adoptionBaseline, oldLoaded) <- case oldManifestRes of
                    Right _ -> do
                      loaded <- loadWorkspace oldSource fp
                      pure (False, loaded)
                    Left _ -> do
                      loaded <- loadAdoptionBaseline oldSource fp currentManifest newWorkspace
                      pure (True, loaded)
                  case oldLoaded of
                    Left failure -> do
                      printWorkspaceFailureLines fp failure
                      when adoptionBaseline $
                        hPutStrLn stderr "workspace adoption baseline could not be composed; commit the workspace manifest before diffing across it, or fix the member files at the old revision"
                      exitFailure
                    Right oldWorkspace -> do
                      when adoptionBaseline $
                        putStrLn
                          ( "workspace adoption baseline: "
                              <> fp
                              <> " does not exist at "
                              <> ref
                              <> "; composing the old service from the current members' blobs at "
                              <> ref
                          )
                      let oldService = checkedWorkspace oldWorkspace
                          newService = checkedWorkspace newWorkspace
                          goldenRoot = fmap (workspaceGoldenRoot fp) emitGoldensRoot
                      case (,) <$> diffWorkspaces oldWorkspace newWorkspace <*> replayImpactServices oldService newService of
                        Left surfaceError -> TIO.hPutStrLn stderr (renderFoldSurfaceError surfaceError) >> exitFailure
                        Right (workspaceChanges, impact) -> do
                          written <- maybe (pure []) (\root -> emitGoldenPayloads root oldService newService) goldenRoot
                          mapM_ (putStrLn . ("golden: wrote synthesized weak stand-in " <>)) written
                          let changes = map (.change) workspaceChanges
                              effectiveGate = gateWith gatedSurfaces
                              semanticImpact = CheckedDiff.mappedSemanticImpactForServices oldService newService
                              coordination = coordinationImpact oldService newService semanticImpact
                              reportMeta =
                                WorkspaceMeta
                                  { identity = (.service) newWorkspace,
                                    manifest = fp,
                                    since = T.pack ref,
                                    membersOld = map (.path) ((.members) oldWorkspace),
                                    membersNew = map (.path) ((.members) newWorkspace),
                                    adoptionBaseline = adoptionBaseline
                                  }
                          mapM_ (TIO.putStrLn . renderWorkspaceFinding) workspaceChanges
                          mapM_ TIO.putStrLn (renderSemanticImpact semanticImpact)
                          mapM_ TIO.putStrLn (renderCoordinationImpact coordination)
                          when explain $
                            mapM_ (TIO.putStrLn . renderExplainBlock) (filter shouldExplain changes)
                          TIO.putStrLn (renderReplayImpact impact)
                          mapM_ (`Aeson.encodeFile` impact) replayImpactOut
                          mapM_ (\path -> Aeson.encodeFile path (workspaceDiffReportWithImpacts reportMeta effectiveGate workspaceChanges semanticImpact coordination)) reportOut
                          coverageOk <- runDiffCoverage fp (T.pack ref) oldService newService coverageOptions
                          let deniedWarningCodes = deniedDiffWarningCodes denyCodes changes
                          emitDeniedDiffSummary deniedWarningCodes
                          if any (gatedBreaking effectiveGate) changes || any ((== CoordinationBreaking) . (.severity)) coordination || not coverageOk || not (null deniedWarningCodes) then exitFailure else pure ()

-- | A @git show@ backed source rooted at a workspace manifest directory.
gitContentSource :: FilePath -> String -> FilePath -> ContentSource
gitContentSource repoRoot ref relManifestDir =
  ContentSource
    { csRead = \relative -> do
        let relPath = normalise (relManifestDir </> relative)
        result <- git repoRoot ["show", ref <> ":" <> relPath]
        pure $ case result of
          Left err -> Left (T.pack ("git show " <> ref <> ":" <> relPath <> " failed: " <> trim err))
          Right contents -> Right (T.pack contents)
    }

-- | Build the historical side for the commit that introduces a workspace
-- manifest.  Current members absent from the old revision contribute no nodes;
-- members that do exist are still parsed and composed by the ordinary workspace
-- loader, so malformed or mutually inconsistent old specs remain hard refusals.
loadAdoptionBaseline ::
  ContentSource ->
  FilePath ->
  WorkspaceManifest ->
  WorkspaceSpec ->
  IO (Either WorkspaceFailure WorkspaceSpec)
loadAdoptionBaseline oldSource manifestPath currentManifest newWorkspace = do
  present <- traverse presentAtRevision (NE.toList ((.members) currentManifest))
  case NE.nonEmpty [member | (member, True) <- present] of
    Nothing -> pure (Right (emptyWorkspaceBaseline newWorkspace))
    Just members ->
      let oldManifest =
            WorkspaceManifest
              { service = (.service) currentManifest,
                serviceLoc = (.serviceLoc) currentManifest,
                runtimePackage = (.runtimePackage) currentManifest,
                runtimePackageLoc = (.runtimePackageLoc) currentManifest,
                moduleRoot = (.moduleRoot) currentManifest,
                moduleRootLoc = (.moduleRootLoc) currentManifest,
                layout = (.layout) currentManifest,
                layoutLoc = (.layoutLoc) currentManifest,
                members = members
              }
          manifestName = takeFileName manifestPath
          baselineSource =
            ContentSource
              { csRead = \relative ->
                  if relative == manifestName
                    then pure (Right (renderWorkspaceManifest oldManifest))
                    else (.csRead) oldSource relative
              }
       in loadWorkspace baselineSource manifestPath
  where
    presentAtRevision member = do
      result <- (.csRead) oldSource ((.path) member)
      pure (member, either (const False) (const True) result)

-------------------------------------------------------------------------------
-- Executable compositions
-------------------------------------------------------------------------------

compositionInput :: Command -> Maybe FilePath
compositionInput = \case
  Parse fp -> Just fp
  Pretty fp -> Just fp
  Inspect fp _ -> Just fp
  Topology fp _ _ -> Just fp
  BehaviorObligations fp _ -> Just fp
  AcceptConformance fp _ _ _ _ -> Just fp
  Scaffold fp _ _ _ _ _ _ _ _ -> Just fp
  _ -> Nothing

refuseComposition :: FilePath -> String -> IO a
refuseComposition fp reason = hPutStrLn stderr (fp <> ": " <> reason) >> exitFailure

runCompositionCheck :: FilePath -> CheckOptions -> IO ()
runCompositionCheck fp options = do
  when
    (options.checkEmit || options.checkExplainBindings || any isJust [() <$ options.checkCoverage, () <$ options.checkMinLanguage, () <$ options.checkReportOut])
    (refuseComposition fp "check output, coverage and language options apply to individual units")
  validateCheckDenyCodes options
  composition <- requireComposition (Composition.loadComposition (fileContentSource (takeDirectory fp)) fp)
  let diagnostics = Composition.checkComposition composition
      denied = deniedWorkspaceWarningCodes options diagnostics
  mapM_ (TIO.hPutStrLn stderr . renderWorkspaceDiagnostic fp) diagnostics
  emitDeniedWarningSummary denied
  if any ((== Error) . (.severity)) diagnostics || not (null denied)
    then exitFailure
    else putStrLn "OK"

requireComposition :: IO (Either Composition.CompositionFailure a) -> IO a
requireComposition load =
  load >>= \case
    Left failure -> mapM_ (TIO.hPutStrLn stderr) failure.messages >> exitFailure
    Right loaded -> pure loaded

runCompositionDiff ::
  FilePath ->
  String ->
  [CompatibilitySurface] ->
  Bool ->
  [DiagnosticCode] ->
  IO ()
runCompositionDiff fp ref gatedSurfaces explain denyCodes = do
  dir <- canonicalizePath (takeDirectory fp)
  root <- requireGit =<< git dir ["rev-parse", "--show-toplevel"]
  commit <- requireGit =<< git root ["rev-parse", "--verify", "--end-of-options", ref <> "^{commit}"]
  let base = makeRelative root dir
      repositoryPath = Composition.resolveCompositionPath base
      currentSource = ContentSource $ \relative -> do
        let rel = repositoryPath relative
        case insideRepository rel of
          Left reason -> pure (Left reason)
          Right () -> do
            let full = root </> rel
            canonical <- canonicalizePath full
            case insideRepository (makeRelative root canonical) of
              Left _ -> pure (Left (separateRepository rel))
              Right () -> do
                enclosing <- existingDirectory (takeDirectory canonical)
                enclosingRoot <- git enclosing ["rev-parse", "--show-toplevel"]
                case enclosingRoot of
                  Right enclosingPath | trim enclosingPath == root -> (.csRead) (fileContentSource root) rel
                  _ -> pure (Left (separateRepository rel))
      oldSource = ContentSource $ \relative -> do
        let path = repositoryPath relative
        historicalBlob root commit path >>= \case
          Left reason -> pure (Left reason)
          Right Nothing -> pure (Left ("no file at " <> T.pack (commit <> ":" <> path)))
          Right (Just blob) -> do
            attempt <- tryIOError (git root ["cat-file", "blob", blob])
            pure (bimap T.pack T.pack (either (Left . show) id attempt))
      exists relative = fmap isJust <$> historicalBlob root commit (repositoryPath relative)
  current <- requireComposition (Composition.loadComposition currentSource fp)
  checkDiffComposition (Composition.checkComposition current)
  previousExists <- either (refuseComposition fp . T.unpack) pure =<< exists (takeFileName fp)
  previous <-
    if previousExists
      then do
        composition <- requireComposition (Composition.loadComposition oldSource fp)
        checkDiffComposition (Composition.checkComposition composition)
        pure composition
      else do
        composition <- requireComposition (Composition.loadCompositionBaseline oldSource exists current)
        checkDiffComposition (Composition.checkCompositionUnits composition)
        pure composition
  case Composition.diffCompositions previous current of
    Left surfaceError -> TIO.hPutStrLn stderr (renderFoldSurfaceError surfaceError) >> exitFailure
    Right workspaceChanges -> do
      let changes = map (.change) workspaceChanges
          denied = deniedDiffWarningCodes denyCodes changes
      mapM_ (TIO.putStrLn . renderWorkspaceFinding) workspaceChanges
      when explain $ mapM_ (TIO.putStrLn . renderExplainBlock) (filter shouldExplain changes)
      emitDeniedDiffSummary denied
      when (any (gatedBreaking (gateWith gatedSurfaces)) changes || not (null denied)) exitFailure
  where
    requireGit = either (refuseComposition fp) (pure . trim)
    checkDiffComposition diagnostics = do
      mapM_ (TIO.hPutStrLn stderr . renderWorkspaceDiagnostic fp) diagnostics
      when (any ((== Error) . (.severity)) diagnostics) exitFailure
    existingDirectory path = do
      exists <- doesDirectoryExist path
      if exists || takeDirectory path == path then pure path else existingDirectory (takeDirectory path)

insideRepository :: FilePath -> Either T.Text ()
insideRepository path
  | isAbsolute path || path == ".." || "../" `isPrefixOf` path = Left (separateRepository path)
  | otherwise = Right ()

separateRepository :: FilePath -> T.Text
separateRepository path =
  "unit path '" <> T.pack path <> "' is outside the composition's Git repository; run diff on each unit in its own repository and check on the composition"

-- A missing tree entry is distinct from a Git failure, directory, symlink,
-- submodule or unreadable object. Adoption can skip only the missing entry.
historicalBlob :: FilePath -> String -> FilePath -> IO (Either T.Text (Maybe String))
historicalBlob root commit path = case insideRepository path of
  Left reason -> pure (Left reason)
  Right () -> do
    result <- git root ["--literal-pathspecs", "ls-tree", "-z", "--full-tree", commit, "--", path]
    case result of
      Left reason -> pure (Left (T.pack reason))
      Right "" -> probeParents (takeDirectory path)
      Right entry -> pure $ case treeEntry entry of
        (mode, "blob", blob) | mode == "100644" || mode == "100755" -> Right (Just blob)
        ("160000", _, _) -> Left (separateRepository path)
        _ -> Left ("expected a regular file at " <> T.pack (commit <> ":" <> path))
  where
    treeEntry entry = case words (takeWhile (/= '\t') entry) of
      [mode, kind, objectId] -> (mode, kind, objectId)
      _ -> ("", "", "")
    probeParents parent
      | parent == "." = pure (Right Nothing)
      | otherwise = do
          result <- git root ["--literal-pathspecs", "ls-tree", "-z", "--full-tree", commit, "--", parent]
          case result of
            Left reason -> pure (Left (T.pack reason))
            Right entry -> case treeEntry entry of
              ("160000", _, _) -> pure (Left (separateRepository path))
              _ -> probeParents (takeDirectory parent)

workspaceGoldenRoot :: FilePath -> FilePath -> FilePath
workspaceGoldenRoot manifestPath requested
  | isAbsolute requested = requested
  | otherwise = normalise (takeDirectory manifestPath </> requested)

printWorkspaceFailure :: FilePath -> WorkspaceFailure -> IO a
printWorkspaceFailure fp failure = printWorkspaceFailureLines fp failure >> exitFailure

printWorkspaceFailureLines :: FilePath -> WorkspaceFailure -> IO ()
printWorkspaceFailureLines fp = mapM_ (TIO.hPutStrLn stderr) . renderWorkspaceFailure fp

-- | Fold the workspace's module-root and layout authority with the CLI
-- overrides to a 'Context'. Precedence is CLI flag > workspace authority >
-- built-in default; EP-153 already resolved the manifest-versus-member question
-- into 'wsModuleRoot' and 'wsLayout', so this mirrors 'mkContext' exactly one
-- level up.
workspaceContext :: Maybe String -> Bool -> WorkspaceSpec -> Context
workspaceContext cliRoot cliCollocate workspace =
  Context
    { name = (.context) workspace,
      moduleRoot = maybe (fromMaybe "" ((.moduleRoot) workspace)) T.pack cliRoot,
      placement =
        if cliCollocate
          then CollocatedLeaf
          else fromMaybe GeneratedPrefix ((.layout) workspace)
    }

shouldExplain :: Change -> Bool
shouldExplain Additive {} = False
shouldExplain Advisory {} = True
shouldExplain Breaking {} = True

-- | Run git in a directory, returning trimmed stdout or stderr.
git :: FilePath -> [String] -> IO (Either String String)
git dir args = do
  (ec, out, err) <- readProcessWithExitCode "git" (["-C", dir] <> args) ""
  pure $ case ec of
    ExitSuccess -> Right out
    ExitFailure _ -> Left (if null err then out else err)

trim :: String -> String
trim = f . f where f = reverse . dropWhile (`elem` (" \t\r\n" :: String))

preflightComparison :: FilePath -> Maybe (String, FilePath) -> Maybe ScaffoldModule -> IO (Either T.Text ())
preflightComparison _ Nothing Nothing = pure (Right ())
preflightComparison out (Just (_, requestedPath)) (Just comparisonModule) = do
  let expectedPath = normalise (out </> (.path) comparisonModule)
      actualPath = normalise requestedPath
  if actualPath /= expectedPath
    then
      pure
        ( Left
            ( "--comparison-out must match the generated module path under --out: expected "
                <> T.pack expectedPath
            )
        )
    else do
      exists <- doesFileExist actualPath
      if not exists
        then pure (Right ())
        else do
          existing <- TIO.readFile actualPath
          pure
            ( if codecComparisonBanner `elem` T.lines existing
                then Right ()
                else Left ("refusing to overwrite non-comparison output: " <> T.pack actualPath)
            )
preflightComparison _ _ _ = pure (Left "internal error: incomplete codec-comparison option pair")

writeComparison :: Maybe (String, FilePath) -> Maybe ScaffoldModule -> IO ()
writeComparison Nothing Nothing = pure ()
writeComparison (Just (_, path)) (Just comparisonModule) = do
  createDirectoryIfMissing True (takeDirectory path)
  TIO.writeFile path ((.text) comparisonModule)
  TIO.hPutStrLn stderr ("comparison generated " <> T.pack path <> " (migration evidence only)")
writeComparison _ _ = hPutStrLn stderr "internal error: incomplete codec-comparison output" >> exitFailure

-- | What this @check@ invocation's coverage pass will do, decided before the
-- warning policy is applied so the findings can take part in it.
data PlannedCoverage
  = -- | @--coverage-report@ was not supplied, or semantic validation already failed.
    NoCoverage
  | -- | The report to render, and the path to write it to.
    PlannedCoverage !FilePath !Coverage.CoverageReport
  | -- | The mapped-type graph did not resolve; the pass cannot run.
    CoverageUnresolved !String

planCheckCoverage :: FilePath -> CheckedService -> Maybe CheckCoverageOptions -> IO PlannedCoverage
planCheckCoverage _ _ Nothing = pure NoCoverage
planCheckCoverage specPath service (Just options) =
  pure $ case Coverage.coverageReportForService specPath service of
    Left graphErrors -> CoverageUnresolved (show graphErrors)
    Right baseReport ->
      PlannedCoverage
        ((.checkCoveragePath) options)
        (if (.checkFailOnOpaque) options then Coverage.failOnOpaque baseReport else baseReport)

plannedCoverageFindings :: PlannedCoverage -> [Coverage.CoverageFinding]
plannedCoverageFindings (PlannedCoverage _ report) = (.findings) report
plannedCoverageFindings _ = []

-- | Coverage findings as ordinary source diagnostics. They carry no line, which
-- the rendered form has always shown as @:0:@.
plannedCoverageDiagnostics :: PlannedCoverage -> [Diagnostic]
plannedCoverageDiagnostics plan =
  [ Diagnostic
      { line = 0,
        severity = (.severity) finding,
        code = (.code) finding,
        relatedLocations = [],
        message = Coverage.coverageFindingMessage finding
      }
  | finding <- plannedCoverageFindings plan
  ]

-- | The workspace twin: coverage runs on the merged graph, so every finding is
-- attributed to the manifest rather than to one member.
workspaceCoverageDiagnostic :: FilePath -> Coverage.CoverageFinding -> WorkspaceDiagnostic
workspaceCoverageDiagnostic _ finding =
  WorkspaceDiagnostic
    { locations = NE.fromList [WorkspaceLocation WorkspaceManifestFile 0 ""],
      severity = (.severity) finding,
      code = (.code) finding,
      sourceLanguageCause = Nothing,
      message = Coverage.coverageFindingMessage finding
    }

emitPlannedCoverage :: PlannedCoverage -> IO Bool
emitPlannedCoverage NoCoverage = pure True
emitPlannedCoverage (CoverageUnresolved graphErrors) = do
  hPutStrLn stderr ("validated spec did not resolve its mapped type graph for coverage: " <> graphErrors)
  pure False
emitPlannedCoverage (PlannedCoverage path report) = emitCoverageReport path report

runDiffCoverage :: FilePath -> T.Text -> CheckedService -> CheckedService -> Maybe DiffCoverageOptions -> IO Bool
runDiffCoverage _ _ _ _ Nothing = pure True
runDiffCoverage specPath reference oldSpec newSpec (Just options) =
  case Coverage.coverageDiffReport specPath reference oldSpec newSpec of
    Left graphErrors -> do
      hPutStrLn stderr ("diff specs did not resolve their mapped type graph for coverage: " <> show graphErrors)
      pure False
    Right baseReport -> do
      let report = if (.diffFailOnOpaqueIncrease) options then Coverage.failOnOpaqueIncrease baseReport else baseReport
      emitCoverageReport ((.diffCoveragePath) options) report

emitCoverageReport :: FilePath -> Coverage.CoverageReport -> IO Bool
emitCoverageReport path report = do
  mapM_ (TIO.hPutStrLn stderr . Coverage.renderCoverageFinding ((.spec) report)) ((.findings) report)
  TIO.putStr (Coverage.renderCoverageSummary report)
  Coverage.writeCoverageReport path report
  putStrLn ("coverage report written to " <> path)
  pure (Coverage.coverageSucceeded report)

-- | Fold the spec's @module@/@layout@ clauses with the CLI overrides to a
-- 'Context'. Precedence is CLI flag > spec clause > built-in default.
mkContext :: Maybe String -> Bool -> Spec -> Context
mkContext cliRoot cliCollocate spec =
  Context
    { name = (.context) spec,
      moduleRoot = maybe (fromMaybe "" ((.moduleRoot) spec)) T.pack cliRoot,
      placement =
        if cliCollocate
          then CollocatedLeaf
          else fromMaybe GeneratedPrefix ((.layout) spec)
    }
