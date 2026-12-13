-- | A consumer of the public @keiro-dsl@ library and nothing else. This suite
-- depends on @keiro-dsl@, never on @keiro-dsl:keiro-dsl-internal@, so it
-- compiles only while every module and type it names is importable from the
-- library's re-exported module list. Each binding has an explicit signature;
-- @main@ then runs one path through each public use: parse a source, check it,
-- build a check report, diff two sources, compose and check a workspace, and
-- build and encode a topology.
module Main (main) where

import Control.Monad (unless)
import Data.Aeson qualified as Aeson
import Data.ByteString (ByteString)
import Data.ByteString qualified as ByteString
import Data.ByteString.Lazy qualified as LazyByteString
import Data.List.NonEmpty (NonEmpty)
import Data.Set (Set)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TextEncoding
import Keiro.Dsl.CheckReport (CheckReport, CheckReportEnforcement (..), checkReport, effectiveDenyCodes, workspaceCheckReport)
import Keiro.Dsl.Diff (Change, CompatibilitySurface, FoldSurfaceError, defaultGate, diffSources, renderFoldSurfaceError)
import Keiro.Dsl.DiffReport (DiffReport, diffReport)
import Keiro.Dsl.FrontendPublicApiProbe (apiProbe)
import Keiro.Dsl.LanguageVersion (ParseFailure, ParsedSource (..), SourceLanguage, renderParseFailure)
import Keiro.Dsl.Parser (ParseError, parseSource, parseSourceDocument)
import Keiro.Dsl.SemanticContract (CheckedService, checkedSource)
import Keiro.Dsl.SourceIndex (ParsedSourceDocument)
import Keiro.Dsl.Topology (ServiceTopology, TopologyError, TopologySourceKind (..), buildServiceTopology, encodeServiceTopology, memberDigest, renderTopologyError)
import Keiro.Dsl.Validate (Diagnostic (..), DiagnosticCode, Severity (..), validateService)
import Keiro.Dsl.Workspace (WorkspaceDiagnostic, WorkspaceManifest, WorkspaceSpec, checkWorkspace, checkedWorkspace, composeWorkspace, parseWorkspaceManifest, renderWorkspaceDiagnostic)
import System.Exit (exitFailure)

-- Parse a source.

parseSourceUse :: FilePath -> Text -> Either ParseFailure ParsedSource
parseSourceUse = parseSource

renderParseFailureUse :: ParseFailure -> Text
renderParseFailureUse = renderParseFailure

-- Check it.

checkedSourceUse :: ParsedSource -> CheckedService
checkedSourceUse = checkedSource

validateServiceUse :: CheckedService -> [Diagnostic]
validateServiceUse = validateService

-- Build a check report.

effectiveDenyCodesUse :: CheckReportEnforcement -> Set DiagnosticCode
effectiveDenyCodesUse = effectiveDenyCodes

checkReportUse :: FilePath -> SourceLanguage -> CheckedService -> CheckReportEnforcement -> [Diagnostic] -> Set DiagnosticCode -> CheckReport
checkReportUse = checkReport

-- Diff two sources.

diffSourcesUse :: ParsedSource -> ParsedSource -> Either FoldSurfaceError [Change]
diffSourcesUse = diffSources

renderFoldSurfaceErrorUse :: FoldSurfaceError -> Text
renderFoldSurfaceErrorUse = renderFoldSurfaceError

defaultGateUse :: Set CompatibilitySurface
defaultGateUse = defaultGate

diffReportUse :: Set CompatibilitySurface -> [Change] -> DiffReport
diffReportUse = diffReport

-- Compose and check a workspace.

parseWorkspaceManifestUse :: FilePath -> Text -> Either ParseError WorkspaceManifest
parseWorkspaceManifestUse = parseWorkspaceManifest

parseSourceDocumentUse :: FilePath -> Text -> Either ParseFailure ParsedSourceDocument
parseSourceDocumentUse = parseSourceDocument

composeWorkspaceUse :: FilePath -> WorkspaceManifest -> [(FilePath, Text, ParsedSourceDocument)] -> Either (NonEmpty WorkspaceDiagnostic) WorkspaceSpec
composeWorkspaceUse = composeWorkspace

checkWorkspaceUse :: WorkspaceSpec -> [WorkspaceDiagnostic]
checkWorkspaceUse = checkWorkspace

checkedWorkspaceUse :: WorkspaceSpec -> CheckedService
checkedWorkspaceUse = checkedWorkspace

renderWorkspaceDiagnosticUse :: FilePath -> WorkspaceDiagnostic -> Text
renderWorkspaceDiagnosticUse = renderWorkspaceDiagnostic

workspaceCheckReportUse :: FilePath -> WorkspaceSpec -> CheckedService -> CheckReportEnforcement -> [WorkspaceDiagnostic] -> Set DiagnosticCode -> CheckReport
workspaceCheckReportUse = workspaceCheckReport

-- Build and encode a topology.

memberDigestUse :: ByteString -> Text
memberDigestUse = memberDigest

buildServiceTopologyUse :: TopologySourceKind -> FilePath -> WorkspaceSpec -> [(FilePath, Text)] -> Either TopologyError ServiceTopology
buildServiceTopologyUse = buildServiceTopology

encodeServiceTopologyUse :: ServiceTopology -> ByteString
encodeServiceTopologyUse = encodeServiceTopology

renderTopologyErrorUse :: TopologyError -> Text
renderTopologyErrorUse = renderTopologyError

-- The inputs. One literal per source keeps each a single Language 6 document.

thingSource :: Text
thingSource =
  "language keiro-dsl 6\n\
  \context my-service\n\
  \\n\
  \id ThingId prefix=thing\n\
  \\n\
  \aggregate Thing\n\
  \  regs\n\
  \    thingId ThingId = placeholder\n\
  \  states Pending Done!\n\
  \\n\
  \  command DoThing { thingId attempt:Int }\n\
  \  event ThingCompleted { thingId attempt:Int }\n\
  \\n\
  \  Pending -- DoThing -->\n\
  \    emit ThingCompleted\n\
  \    goto Done\n\
  \\n\
  \  wire kind=ctorName fields=camelCase schemaVersion=1\n"

-- The same service with a second aggregate, an additive change.
changedSource :: Text
changedSource =
  thingSource
    <> "\n\
       \aggregate Other\n\
       \  regs\n\
       \    thingId ThingId = placeholder\n\
       \  states Waiting Finished!\n\
       \\n\
       \  command FinishOther { thingId }\n\
       \  event OtherFinished { thingId }\n\
       \\n\
       \  Waiting -- FinishOther -->\n\
       \    emit OtherFinished\n\
       \    goto Finished\n\
       \\n\
       \  wire kind=ctorName fields=camelCase schemaVersion=1\n"

manifestSource :: Text
manifestSource = "service my-service\nspec thing.keiro\n"

enforcement :: CheckReportEnforcement
enforcement = CheckReportEnforcement {minLanguage = Nothing, denyWarnings = False, denyCodes = []}

expect :: String -> Bool -> IO ()
expect label holds = do
  unless holds $ do
    putStrLn ("FAIL: " <> label)
    exitFailure
  putStrLn ("ok: " <> label)

orFail :: String -> (failure -> Text) -> Either failure value -> IO value
orFail label render = \case
  Left failure -> do
    putStrLn ("FAIL: " <> label <> "\n" <> T.unpack (render failure))
    exitFailure
  Right value -> pure value

jsonContains :: (Aeson.ToJSON value) => ByteString -> value -> Bool
jsonContains needle value = needle `ByteString.isInfixOf` LazyByteString.toStrict (Aeson.encode value)

isError :: Diagnostic -> Bool
isError diagnostic = diagnostic.severity == Error

main :: IO ()
main = do
  expect "the frontend parser and renderer signatures compile against the public library" (apiProbe == ())

  parsed <- orFail "parse a source" renderParseFailureUse (parseSourceUse "thing.keiro" thingSource)
  let service = checkedSourceUse parsed
      diagnostics = validateServiceUse service
  expect "check a source without errors" (not (any isError diagnostics))

  let report = checkReportUse "thing.keiro" parsed.sourceLanguage service enforcement diagnostics (effectiveDenyCodesUse enforcement)
  expect "build a passing check report" (jsonContains "\"ok\":true" report)

  changed <- orFail "parse the changed source" renderParseFailureUse (parseSourceUse "thing.keiro" changedSource)
  changes <- orFail "diff two sources" renderFoldSurfaceErrorUse (diffSourcesUse parsed changed)
  expect "diff two sources into a finding" (not (null changes))
  expect "build a diff report" (jsonContains "\"findings\"" (diffReportUse defaultGateUse changes))

  manifest <- orFail "parse a workspace manifest" id (parseWorkspaceManifestUse "my-service.keiro-workspace" manifestSource)
  document <- orFail "parse a member document" renderParseFailureUse (parseSourceDocumentUse "thing.keiro" thingSource)
  workspace <-
    orFail "compose a workspace" (T.intercalate "\n" . map (renderWorkspaceDiagnosticUse "my-service.keiro-workspace") . foldr (:) []) $
      composeWorkspaceUse "my-service.keiro-workspace" manifest [("thing.keiro", thingSource, document)]
  let workspaceDiagnostics = checkWorkspaceUse workspace
  expect "check a workspace without diagnostics" (null workspaceDiagnostics)
  let workspaceReport = workspaceCheckReportUse "my-service.keiro-workspace" workspace (checkedWorkspaceUse workspace) enforcement workspaceDiagnostics (effectiveDenyCodesUse enforcement)
  expect "build a passing workspace check report" (jsonContains "\"ok\":true" workspaceReport)

  let digest = memberDigestUse (TextEncoding.encodeUtf8 thingSource)
  topology <-
    orFail "build a topology" renderTopologyErrorUse $
      buildServiceTopologyUse TopologyWorkspace "my-service.keiro-workspace" workspace [("thing.keiro", digest)]
  let encoded = encodeServiceTopologyUse topology
  expect "encode a topology naming its schema and member digest" $
    "keiro-dsl/service-topology/" `ByteString.isInfixOf` encoded
      && TextEncoding.encodeUtf8 digest `ByteString.isInfixOf` encoded
