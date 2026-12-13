-- | The workspace ledger: what one successful __whole-workspace__ scaffold run
-- wrote.
--
-- A workspace record answers three questions a context-keyed
-- "Keiro.Dsl.ScaffoldRecord" cannot: which service produced this output tree,
-- which member files it was composed from, and __which member produced each
-- emitted module__. The last one is what makes moving an aggregate from one member
-- file to another an ownership move rather than a stale/new pair.
--
-- __Coexistence.__ Workspace history is keyed by the service name in the explicit
-- @keiro-dsl-ledger.workspace.\<service\>.txt@ slot, while standalone history uses
-- @keiro-dsl-ledger.context.\<context\>.txt@. The distinct literal slot segments
-- make collision impossible by construction, including for a context literally
-- named @workspace@. The first workspace run into a directory adopts that
-- directory's context ledger ("Keiro.Dsl.WorkspaceAdoption") and /appends/ a
-- @superseded-by:@ line to it; readers ignore unknown rows, so the context
-- ledger stays readable.
--
-- The format is line-oriented like the context ledger, with a distinct header so
-- no reader can confuse the two:
--
-- @
-- keiro-dsl workspace scaffold record v1
-- service: demo-project
-- manifest: service.keiro-workspace
-- context: demo-project
-- module-root: Demo.Modules.Project
-- layout: collocated
-- naming-edition idiomatic-v2
-- member domain/project.keiro
-- source-language {…}
-- semantic-contract {…}
-- module {"kind":"generated","path":"Demo/Project/Generated/StructuralProjections.hs","roleFamily":"…","roleOwnerKind":"…","roleOwnerName":"…"}
-- module {"kind":"generated","owner":"domain/project.keiro","path":"Demo/Project/Project/Generated/Domain.hs",…}
-- mapping {…}
-- binding {…}
-- semantic-impact {…}
-- adopted {"evidence":"record","path":"…","source":"keiro-dsl-ledger.context.demo-project.txt"}
-- @
--
-- @module@ rows are canonical single-line JSON and always carry the three role
-- keys. An /absent/ @owner@ means the module is context-level: emitted once for
-- the whole merged graph (the structural projection facade, the replay-audit
-- assembly, or a binding skeleton shared by declarations from several members).
-- The reader requires every row the writer always emits and refuses known rows
-- that are malformed, naming the line ('parseWorkspaceRecord'); unknown rows
-- and unknown JSON keys are ignored so a later tool version can extend the
-- schema.
--
-- This module is internal to keiro-dsl and not covered by the package versioning policy; see the package description for the supported modules.
module Keiro.Dsl.WorkspaceRecord
  ( WorkspaceRecord (..),
    WorkspaceModuleRow (..),
    WorkspaceSourceLanguageRow (..),
    AdoptedRow (..),
    renderWorkspaceRecord,
    parseWorkspaceRecord,
    workspaceRecordFileName,
    workspaceManifestFileName,
    workspaceMigrationReportFileName,
    supersededByLine,
  )
where

import Data.Aeson (FromJSON (..), ToJSON (..), object, withObject, (.:), (.:?), (.=))
import Data.Aeson qualified as Aeson
import Data.ByteString.Lazy qualified as BL
import Data.List (nub)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as Text
import Keiro.Dsl.BehaviorCoverage (BehaviorRecordRow (..))
import Keiro.Dsl.CoordinationImpact (RouterSelectionSnapshot (..))
import Keiro.Dsl.ExplainBindings (BindingHole (..))
import Keiro.Dsl.HaskellName (generatedHaskellNamingEdition)
import Keiro.Dsl.LanguageVersion (SourceLanguage, declaredSourceForm, effectiveLanguageVersion)
import Keiro.Dsl.LedgerFailure
import Keiro.Dsl.MappedConsumer (MappingIdentity (..))
import Keiro.Dsl.ReadModelQueryContract (QueryContractIdentity, queryContractIdentityKey)
import Keiro.Dsl.Scaffold (ModuleKind (..), ModuleRole (..))
import Keiro.Dsl.SemanticContract (EffectiveLanguageContract, effectiveLanguageContract)
import Keiro.Dsl.SemanticImpact (SemanticImpactSnapshot)
import Keiro.Dsl.SidecarNames qualified as SidecarNames

-- | One emitted module: what kind it is, where it landed relative to the output
-- directory, and which member file produced it ('Nothing' for context-level
-- modules emitted once from the merged graph).
data WorkspaceModuleRow = WorkspaceModuleRow
  { kind :: !ModuleKind,
    path :: !FilePath,
    owner :: !(Maybe FilePath),
    role :: !(Maybe ModuleRole)
  }
  deriving stock (Eq, Show)

instance ToJSON WorkspaceModuleRow where
  toJSON row =
    object $
      [ "kind" .= (case (.kind) row of Generated -> "generated" :: Text; HoleStub -> "hole"),
        "path" .= T.pack ((.path) row)
      ]
        <> ["owner" .= T.pack owner | Just owner <- [(.owner) row]]
        <> ["roleOwnerKind" .= (.ownerKind) role | Just role <- [(.role) row]]
        <> ["roleOwnerName" .= (.ownerName) role | Just role <- [(.role) row]]
        <> ["roleFamily" .= (.family) role | Just role <- [(.role) row]]

instance FromJSON WorkspaceModuleRow where
  parseJSON = withObject "WorkspaceModuleRow" $ \fields -> do
    kindLabel <- fields .: "kind"
    moduleKind <- case (kindLabel :: Text) of
      "generated" -> pure Generated
      "hole" -> pure HoleStub
      other -> fail ("unknown module kind: " <> T.unpack other)
    path <- fields .: "path"
    owner <- fields .:? "owner"
    roleOwnerKindValue <- fields .:? "roleOwnerKind"
    roleOwnerNameValue <- fields .:? "roleOwnerName"
    roleFamilyValue <- fields .:? "roleFamily"
    moduleRoleValue <- case (roleOwnerKindValue, roleOwnerNameValue, roleFamilyValue) of
      (Nothing, Nothing, Nothing) -> pure Nothing
      (Just ownerKind, Just ownerName, Just family) -> pure (Just (ModuleRole ownerKind ownerName family))
      _ -> fail "module role fields must be all present or all absent"
    pure
      WorkspaceModuleRow
        { kind = moduleKind,
          path = T.unpack (path :: Text),
          owner = T.unpack <$> (owner :: Maybe Text),
          role = moduleRoleValue
        }

-- | One member's source-language provenance in a workspace record.
data WorkspaceSourceLanguageRow = WorkspaceSourceLanguageRow
  { path :: !FilePath,
    sourceLanguage :: !SourceLanguage
  }
  deriving stock (Eq, Show)

instance ToJSON WorkspaceSourceLanguageRow where
  toJSON row =
    object
      [ "path" .= T.pack ((.path) row),
        "sourceForm" .= declaredSourceForm,
        "declaredLanguageVersion" .= Just (effectiveLanguageVersion sourceLanguage),
        "effectiveLanguageVersion" .= effectiveLanguageVersion sourceLanguage
      ]
    where
      sourceLanguage = (.sourceLanguage) row

instance FromJSON WorkspaceSourceLanguageRow where
  parseJSON value@(Aeson.Object fields) = do
    path <- fields .: "path"
    sourceLanguage <- parseJSON value
    pure
      WorkspaceSourceLanguageRow
        { path = T.unpack (path :: Text),
          sourceLanguage = sourceLanguage
        }
  parseJSON _ = fail "WorkspaceSourceLanguageRow must be an object"

-- | One file imported into workspace history from pre-workspace scaffold
-- output. @adEvidence@ is @record@ when a legacy per-context scaffold record
-- listed the file, or @banner@ when the file sits at a planned Generated path and
-- carries the @-- \@generated@ banner but no surviving record lists it (the orphan
-- case created when one legacy record overwrote another).
data AdoptedRow = AdoptedRow
  { path :: !FilePath,
    evidence :: !Text,
    -- | The legacy record's file name, when the evidence is @record@.
    source :: !(Maybe Text),
    -- | The legacy record's @spec:@ field, when available.
    spec :: !(Maybe Text)
  }
  deriving stock (Eq, Show)

instance ToJSON AdoptedRow where
  toJSON row =
    object $
      ["path" .= T.pack ((.path) row), "evidence" .= (.evidence) row]
        <> ["source" .= source | Just source <- [(.source) row]]
        <> ["spec" .= specPath | Just specPath <- [(.spec) row]]

instance FromJSON AdoptedRow where
  parseJSON = withObject "AdoptedRow" $ \fields -> do
    path <- fields .: "path"
    evidence <- fields .: "evidence"
    source <- fields .:? "source"
    specPath <- fields .:? "spec"
    pure
      AdoptedRow
        { path = T.unpack (path :: Text),
          evidence = evidence,
          source = source,
          spec = specPath
        }

-- | Everything one successful whole-workspace scaffold produced.
data WorkspaceRecord = WorkspaceRecord
  { -- | The manifest's @service@ name: the workspace's durable identity.
    service :: !Text,
    -- | The manifest's __file name__, not a path. Members are relative to its
    --     directory, so the directory is wherever the manifest currently sits;
    --     recording only the name keeps the record independent of the invoking
    --     working directory, which is what makes byte-identical output provable.
    manifest :: !Text,
    context :: !Text,
    moduleRoot :: !Text,
    layout :: !Text,
    -- | Canonically ordered manifest-relative member paths.
    members :: ![FilePath],
    sourceLanguages :: ![WorkspaceSourceLanguageRow],
    languageContract :: !EffectiveLanguageContract,
    modules :: ![WorkspaceModuleRow],
    mappings :: ![MappingIdentity],
    idDomains :: ![Text],
    nominalEqualities :: ![Text],
    structuralEnumEqualities :: ![Text],
    bindingObligations :: ![BindingHole],
    requirements :: ![BehaviorRecordRow],
    projectionCatalogFacts :: ![Text],
    queryContractBaseline :: !Bool,
    queryContracts :: ![QueryContractIdentity],
    routerSelections :: ![RouterSelectionSnapshot],
    adopted :: ![AdoptedRow],
    semanticImpact :: !SemanticImpactSnapshot
  }
  deriving stock (Eq, Show)

workspaceRecordHeader :: Text
workspaceRecordHeader = "keiro-dsl workspace scaffold record v1"

renderWorkspaceRecord :: WorkspaceRecord -> Text
renderWorkspaceRecord record =
  T.unlines $
    [ workspaceRecordHeader,
      "service: " <> (.service) record,
      "manifest: " <> (.manifest) record,
      "context: " <> (.context) record,
      "module-root: " <> rootLabel,
      "layout: " <> (.layout) record,
      "naming-edition " <> generatedHaskellNamingEdition
    ]
      <> ["member " <> T.pack path | path <- (.members) record]
      <> ["source-language " <> encodeRow row | row <- (.sourceLanguages) record]
      <> ["semantic-contract " <> encodeRow ((.languageContract) record)]
      <> ["module " <> encodeRow row | row <- (.modules) record]
      <> [mappingRowPrefix mapping <> encodeRow mapping | mapping <- (.mappings) record]
      <> ["id-domain " <> identity | identity <- (.idDomains) record]
      <> ["nominal-equality " <> identity | identity <- (.nominalEqualities) record]
      <> ["structural-enum-equality " <> identity | identity <- record.structuralEnumEqualities]
      <> ["binding " <> encodeRow obligation | obligation <- (.bindingObligations) record]
      <> ["behavior " <> encodeRow requirement | requirement <- (.requirements) record]
      <> ["projection-catalog-fact " <> fact | fact <- (.projectionCatalogFacts) record]
      <> ["query-contract-baseline v1" | (.queryContractBaseline) record]
      <> ["query-contract " <> encodeRow identity | identity <- (.queryContracts) record]
      <> ["router-selection " <> encodeRow selection | selection <- (.routerSelections) record]
      <> ["semantic-impact " <> encodeRow ((.semanticImpact) record)]
      <> ["adopted " <> encodeRow adopted | adopted <- (.adopted) record]
  where
    rootLabel = if T.null ((.moduleRoot) record) then "(none)" else (.moduleRoot) record

encodeRow :: (ToJSON a) => a -> Text
encodeRow = Text.decodeUtf8 . BL.toStrict . Aeson.encode

-- | Parse a workspace record, naming the line and the reason when it cannot be
-- used.
--
-- The header must come first. The @service: @, @manifest: @, @context: @,
-- @module-root: @ and @layout: @ rows, @naming-edition idiomatic-v2@,
-- @semantic-contract@ and @semantic-impact@ each appear exactly once; there is
-- one @source-language@ row per @member@ row; every @module@ row carries its
-- three role keys. A @query-contract@ row requires the
-- @query-contract-baseline v1@ row. Known JSON rows that do not decode, unsafe
-- paths and duplicate identities are refused. Unknown rows and unknown JSON
-- keys are ignored so later tool versions can extend the format.
parseWorkspaceRecord :: Text -> Either LedgerFailure WorkspaceRecord
parseWorkspaceRecord contents = case ledgerRows contents of
  (_, header) : rows
    | header == workspaceRecordHeader -> parseRows rows
  _ -> Left (ledgerMalformedAt 1 ("expected the header `" <> workspaceRecordHeader <> "`"))
  where
    parseRows rows = do
      (_, service) <- exactlyOneRow "service: " rows
      (_, manifest) <- exactlyOneRow "manifest: " rows
      (_, context) <- exactlyOneRow "context: " rows
      (_, rootLabel) <- exactlyOneRow "module-root: " rows
      (_, layout) <- exactlyOneRow "layout: " rows
      members <- traverse (\(line, raw) -> (,) line <$> safeRowPath "member " line raw) (rowsWith "member " rows)
      rejectDuplicate "member " id members
      sourceLanguages <- parseSourceLanguages members rows
      languageContract <- parseLanguageContract sourceLanguages rows
      exactlyOneRow "naming-edition " rows >>= checkNamingEdition generatedHaskellNamingEdition
      modules <- traverse checkedModule (rowsWith "module " rows)
      -- Ordinary and nominal mapping rows are one list, kept in file order.
      mappings <- traverse decodeMapping [(line, row) | (line, row) <- rows, isMappingRow row]
      let idDomains = rowsWith "id-domain " rows
          nominalEqualities = rowsWith "nominal-equality " rows
          structuralEnumEqualities = rowsWith "structural-enum-equality " rows
          catalogFacts = rowsWith "projection-catalog-fact " rows
      obligations <- traverse (decodeNumbered "binding ") (rowsWith "binding " rows)
      requirements <- traverse (decodeNumbered "behavior ") (rowsWith "behavior " rows)
      queryContractBaseline <- parseQueryContractBaseline rows
      queryContracts <- traverse (decodeNumbered "query-contract ") (rowsWith "query-contract " rows)
      requireQueryContractBaseline queryContractBaseline queryContracts
      routerSelections <- traverse (decodeNumbered "router-selection ") (rowsWith "router-selection " rows)
      semanticImpact <- exactlyOneRow "semantic-impact " rows >>= decodeRowAt "semantic-impact "
      adopted <- traverse checkedAdoption (rowsWith "adopted " rows)
      rejectDuplicate "module " (.path) modules
      rejectDuplicate "mapping " (.specName) mappings
      rejectDuplicate "id-domain " id idDomains
      rejectDuplicate "nominal-equality " id nominalEqualities
      rejectDuplicate "structural-enum-equality " id structuralEnumEqualities
      rejectDuplicate "binding " bindingKey obligations
      rejectDuplicate "behavior " (.key) requirements
      rejectDuplicate "projection-catalog-fact " id catalogFacts
      rejectDuplicate "query-contract " queryContractIdentityKey queryContracts
      rejectDuplicate "router-selection " (.router) routerSelections
      pure
        WorkspaceRecord
          { service = service,
            manifest = manifest,
            context = context,
            moduleRoot = if rootLabel == "(none)" then "" else rootLabel,
            layout = layout,
            members = map snd members,
            sourceLanguages = sourceLanguages,
            languageContract = languageContract,
            modules = map snd modules,
            mappings = map snd mappings,
            idDomains = map snd idDomains,
            nominalEqualities = map snd nominalEqualities,
            structuralEnumEqualities = map snd structuralEnumEqualities,
            bindingObligations = map snd obligations,
            requirements = map snd requirements,
            projectionCatalogFacts = map snd catalogFacts,
            queryContractBaseline = queryContractBaseline,
            queryContracts = map snd queryContracts,
            routerSelections = map snd routerSelections,
            adopted = map snd adopted,
            semanticImpact = semanticImpact
          }
    rowsWith = rowsWithPrefix
    decodeMapping :: LedgerRow -> Either LedgerFailure (Int, MappingIdentity)
    decodeMapping (line, row) = case T.stripPrefix "nominal-mapping " row of
      Just payload -> decodeNumbered "nominal-mapping " (line, payload)
      Nothing -> decodeNumbered "mapping " (line, T.drop (T.length "mapping ") row)
    isMappingRow row = "mapping " `T.isPrefixOf` row || "nominal-mapping " `T.isPrefixOf` row
    decodeNumbered :: (FromJSON a) => Text -> LedgerRow -> Either LedgerFailure (Int, a)
    decodeNumbered prefix row = (,) (fst row) <$> decodeRowAt prefix row
    checkedModule :: LedgerRow -> Either LedgerFailure (Int, WorkspaceModuleRow)
    checkedModule row@(line, _) = do
      decoded <- decodeRowAt "module " row :: Either LedgerFailure WorkspaceModuleRow
      path <- safeRowPath "module " line (T.pack ((.path) decoded))
      owner <- traverse (safeRowPath "module " line . T.pack) ((.owner) decoded)
      case (.role) decoded of
        Nothing -> Left (ledgerMalformedAt line "`module ` row lacks the role keys `roleOwnerKind`, `roleOwnerName` and `roleFamily`")
        Just _ ->
          pure
            ( line,
              WorkspaceModuleRow
                { kind = (.kind) decoded,
                  path = path,
                  owner = owner,
                  role = (.role) decoded
                }
            )
    checkedAdoption :: LedgerRow -> Either LedgerFailure (Int, AdoptedRow)
    checkedAdoption row@(line, _) = do
      decoded <- decodeRowAt "adopted " row :: Either LedgerFailure AdoptedRow
      path <- safeRowPath "adopted " line (T.pack ((.path) decoded))
      pure
        ( line,
          AdoptedRow
            { path = path,
              evidence = (.evidence) decoded,
              source = (.source) decoded,
              spec = (.spec) decoded
            }
        )
    -- One source-language row per member, naming exactly the member paths.
    parseSourceLanguages :: [(Int, FilePath)] -> [LedgerRow] -> Either LedgerFailure [WorkspaceSourceLanguageRow]
    parseSourceLanguages members rows = do
      checked <- case rowsWith "source-language " rows of
        [] -> Left ledgerWithoutSourceLanguage
        sourceRows -> traverse checkedSourceLanguage sourceRows
      rejectDuplicate "source-language " (.path) checked
      let memberPaths = Set.fromList (map snd members)
          sourcePaths = Set.fromList (map ((.path) . snd) checked)
      case ( [line | (line, row) <- checked, (.path) row `Set.notMember` memberPaths],
             [line | (line, path) <- members, path `Set.notMember` sourcePaths]
           ) of
        (line : _, _) -> Left (ledgerMalformedAt line "`source-language ` row names no `member ` row")
        (_, line : _) -> Left (ledgerMalformedAt line "`member ` row has no `source-language ` row")
        ([], []) -> Right (map snd checked)
    checkedSourceLanguage :: LedgerRow -> Either LedgerFailure (Int, WorkspaceSourceLanguageRow)
    checkedSourceLanguage row@(line, _) = do
      decoded <- decodeSourceLanguageRowAt "source-language " row :: Either LedgerFailure WorkspaceSourceLanguageRow
      path <- safeRowPath "source-language " line (T.pack ((.path) decoded))
      pure (line, WorkspaceSourceLanguageRow {path = path, sourceLanguage = (.sourceLanguage) decoded})
    parseLanguageContract sourceLanguages rows = do
      contractRow <- exactlyOneRow "semantic-contract " rows
      contract <- decodeRowAt "semantic-contract " contractRow
      case nub [effectiveLanguageContract ((.sourceLanguage) source) | source <- sourceLanguages] of
        [common] | contract == common -> Right contract
        _ -> Left (ledgerMalformedAt (fst contractRow) "semantic contract does not match the recorded source languages")
    parseQueryContractBaseline rows = case rowsWith "query-contract-baseline " rows of
      [] -> Right False
      [(_, "v1")] -> Right True
      [(line, _)] -> Left (ledgerMalformedAt line "`query-contract-baseline ` row is not `query-contract-baseline v1`")
      found -> Left (ledgerMalformed ("expected at most one `query-contract-baseline ` row, found " <> T.pack (show (length found))))
    requireQueryContractBaseline baseline queryContracts = case queryContracts of
      (line, _) : _
        | not baseline -> Left (ledgerMalformedAt line "`query-contract ` row requires the `query-contract-baseline v1` row")
      _ -> Right ()
    bindingKey hole =
      ( (.mappedName) hole,
        (.moduleName) hole,
        (.symbol) hole,
        (.kind) hole,
        (.path) hole
      )

-- | @keiro-dsl-ledger.workspace.\<service\>.txt@ — the machine-owned workspace
-- history ledger.
workspaceRecordFileName :: Text -> FilePath
workspaceRecordFileName = SidecarNames.workspaceLedgerFileName

-- | @keiro-dsl-cabal-fragment.workspace.\<service\>.txt@ — the human-facing
-- Cabal fragment. Kept under the historical helper name for API compatibility.
workspaceManifestFileName :: Text -> FilePath
workspaceManifestFileName = SidecarNames.workspaceCabalFragmentFileName

-- | @keiro-dsl-migration-report.workspace.\<service\>.txt@ — the durable review
-- artifact written once, on the run that adopts pre-workspace scaffold output.
workspaceMigrationReportFileName :: Text -> FilePath
workspaceMigrationReportFileName = SidecarNames.workspaceMigrationReportFileName

-- | The single line adoption appends to a superseded legacy record. The v1
-- parser ignores unknown lines, so the legacy record keeps parsing for old
-- binaries and stays readable for humans; nothing is renamed or deleted.
supersededByLine :: Text -> Text
supersededByLine service = "superseded-by: " <> T.pack (workspaceRecordFileName service)

mappingRowPrefix :: MappingIdentity -> Text
mappingRowPrefix NominalMapping {} = "nominal-mapping "
mappingRowPrefix _ = "mapping "
