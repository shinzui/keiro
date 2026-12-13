-- | The context ledger: what one successful single-specification scaffold run
-- wrote, read back by the next run to report stale files and drift.
--
-- The file is @keiro-dsl-ledger.context.\<context\>.txt@. Its first line is the
-- header @keiro-dsl scaffold record v1@, which names the container: one header
-- line, then one row per line, each a prefix such as @spec: @, @generated @ or
-- @semantic-impact @ followed by text or one line of canonical JSON. The
-- reader requires every row the writer always emits and refuses known rows
-- that are malformed, naming the line ('parseRecord'); unknown rows and unknown
-- JSON keys are ignored so a later tool version can add them.
--
-- This module is internal to keiro-dsl and not covered by the package versioning policy; see the package description for the supported modules.
module Keiro.Dsl.ScaffoldRecord
  ( ScaffoldRecord (..),
    ScaffoldModuleRoleRow (..),
    ProcessReactionRecordRow (..),
    renderRecord,
    parseRecord,
    recordFileName,
    projectionCatalogFacts,
    projectionCatalogFactsForService,
    processReactionRowsForService,
  )
where

import Control.Monad (when)
import Data.Aeson ((.:), (.=))
import Data.Aeson qualified as Aeson
import Data.ByteString.Lazy qualified as BL
import Data.List (sort)
import Data.List.NonEmpty qualified as NE
import Data.Maybe (fromMaybe)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as Text
import Keiro.Dsl.BehaviorCoverage (BehaviorRecordRow (..))
import Keiro.Dsl.CoordinationImpact (RouterSelectionSnapshot (..))
import Keiro.Dsl.ExplainBindings (BindingHole (..))
import Keiro.Dsl.Grammar
import Keiro.Dsl.HaskellName (generatedHaskellNamingEdition)
import Keiro.Dsl.LanguageVersion (SourceLanguage)
import Keiro.Dsl.LedgerFailure
import Keiro.Dsl.MappedConsumer (MappingIdentity (..))
import Keiro.Dsl.ProcessReaction (CheckedProcessReaction (..), checkProcessReaction)
import Keiro.Dsl.ProjectionSupply
import Keiro.Dsl.ReadModelQueryContract (QueryContractIdentity, queryContractIdentityKey)
import Keiro.Dsl.Scaffold (ModuleKind (..), ModuleRole (..))
import Keiro.Dsl.SemanticContract (CheckedService, EffectiveLanguageContract, checkedLanguageContract, checkedProjectionSupplies, checkedSpec, checkedTypeGraph, effectiveLanguageContract)
import Keiro.Dsl.SemanticImpact (SemanticImpactSnapshot)
import Keiro.Dsl.SidecarNames (contextLedgerFileName)
import Numeric.Natural (Natural)

data ScaffoldRecord = ScaffoldRecord
  { specPath :: !Text,
    moduleRoot :: !Text,
    layout :: !Text,
    sourceLanguage :: !SourceLanguage,
    languageContract :: !EffectiveLanguageContract,
    moduleRoles :: ![ScaffoldModuleRoleRow],
    files :: ![(ModuleKind, FilePath)],
    mappings :: ![MappingIdentity],
    idDomains :: ![Text],
    nominalEqualities :: ![Text],
    structuralEnumEqualities :: ![Text],
    bindingObligations :: ![BindingHole],
    behaviorRequirements :: ![BehaviorRecordRow],
    projectionCatalogFacts :: ![Text],
    queryContractBaseline :: !Bool,
    queryContracts :: ![QueryContractIdentity],
    routerSelections :: ![RouterSelectionSnapshot],
    processReactions :: ![ProcessReactionRecordRow],
    semanticImpact :: !SemanticImpactSnapshot
  }
  deriving stock (Eq, Show)

data ScaffoldModuleRoleRow = ScaffoldModuleRoleRow
  { role :: !ModuleRole,
    kind :: !ModuleKind,
    path :: !FilePath
  }
  deriving stock (Eq, Show)

-- | Checked process-reaction identity retained by the scaffold ledger. The
-- prefixed JSON row is forward-compatible with older readers, which ignore
-- unknown row kinds. Every Language 6 process has a reaction body, so the
-- version and fingerprint are always present.
data ProcessReactionRecordRow = ProcessReactionRecordRow
  { processName :: !Text,
    verification :: !Text,
    version :: !Natural,
    fingerprint :: !Text,
    holeObligations :: ![Text]
  }
  deriving stock (Eq, Show)

instance Aeson.ToJSON ProcessReactionRecordRow where
  toJSON row =
    Aeson.object
      [ "processName" .= (.processName) row,
        "verification" .= (.verification) row,
        "version" .= (.version) row,
        "fingerprint" .= (.fingerprint) row,
        "holeObligations" .= (.holeObligations) row
      ]

instance Aeson.FromJSON ProcessReactionRecordRow where
  parseJSON value = do
    wire <- Aeson.parseJSON value
    maybe (fail "process reaction row requires a version and a fingerprint") pure (processReactionFromWire wire)

-- | The row as releases 0.17 to 0.27 could write it: a process without a
-- reaction body recorded @"version":null,"fingerprint":null@. Decoding into
-- this shape once lets the reader classify that row as retired rather than
-- malformed.
data ProcessReactionWire = ProcessReactionWire
  { wireProcessName :: !Text,
    wireVerification :: !Text,
    wireVersion :: !(Maybe Natural),
    wireFingerprint :: !(Maybe Text),
    wireHoleObligations :: ![Text]
  }

instance Aeson.FromJSON ProcessReactionWire where
  parseJSON = Aeson.withObject "ProcessReactionRecordRow" $ \fields ->
    ProcessReactionWire
      <$> fields .: "processName"
      <*> fields .: "verification"
      <*> fields Aeson..:? "version"
      <*> fields Aeson..:? "fingerprint"
      <*> fields .: "holeObligations"

processReactionFromWire :: ProcessReactionWire -> Maybe ProcessReactionRecordRow
processReactionFromWire wire = do
  version <- (.wireVersion) wire
  fingerprint <- (.wireFingerprint) wire
  pure
    ProcessReactionRecordRow
      { processName = (.wireProcessName) wire,
        verification = (.wireVerification) wire,
        version = version,
        fingerprint = fingerprint,
        holeObligations = (.wireHoleObligations) wire
      }

instance Aeson.ToJSON ScaffoldModuleRoleRow where
  toJSON row =
    Aeson.object
      [ "ownerKind" .= (.ownerKind) role,
        "ownerName" .= (.ownerName) role,
        "family" .= (.family) role,
        "kind" .= (case (.kind) row of Generated -> "generated" :: Text; HoleStub -> "hole"),
        "path" .= T.pack ((.path) row)
      ]
    where
      role = (.role) row

instance Aeson.FromJSON ScaffoldModuleRoleRow where
  parseJSON = Aeson.withObject "ScaffoldModuleRoleRow" $ \fields -> do
    ownerKind <- fields .: "ownerKind"
    ownerName <- fields .: "ownerName"
    family <- fields .: "family"
    kindLabel <- fields .: "kind"
    rowKind <- case (kindLabel :: Text) of
      "generated" -> pure Generated
      "hole" -> pure HoleStub
      other -> fail ("unknown module kind: " <> T.unpack other)
    rowPath <- fields .: "path"
    pure
      ScaffoldModuleRoleRow
        { role = ModuleRole ownerKind ownerName family,
          kind = rowKind,
          path = T.unpack (rowPath :: Text)
        }

renderRecord :: ScaffoldRecord -> Text
renderRecord record =
  T.unlines $
    [ scaffoldRecordHeader,
      "spec: " <> (.specPath) record,
      "module-root: " <> rootLabel,
      "layout: " <> (.layout) record,
      "source-language " <> Text.decodeUtf8 (BL.toStrict (Aeson.encode ((.sourceLanguage) record))),
      "semantic-contract " <> Text.decodeUtf8 (BL.toStrict (Aeson.encode ((.languageContract) record))),
      "naming-edition " <> generatedHaskellNamingEdition
    ]
      <> map ("module-role " <>) (map (Text.decodeUtf8 . BL.toStrict . Aeson.encode) ((.moduleRoles) record))
      <> map renderFile ((.files) record)
      <> map renderMapping ((.mappings) record)
      <> map ("id-domain " <>) ((.idDomains) record)
      <> map ("nominal-equality " <>) ((.nominalEqualities) record)
      <> map ("structural-enum-equality " <>) record.structuralEnumEqualities
      <> map renderBindingObligation ((.bindingObligations) record)
      <> map renderBehaviorRequirement ((.behaviorRequirements) record)
      <> map ("projection-catalog-fact " <>) ((.projectionCatalogFacts) record)
      <> ["query-contract-baseline v1" | (.queryContractBaseline) record]
      <> map ("query-contract " <>) (map (Text.decodeUtf8 . BL.toStrict . Aeson.encode) ((.queryContracts) record))
      <> map ("router-selection " <>) (map (Text.decodeUtf8 . BL.toStrict . Aeson.encode) ((.routerSelections) record))
      <> map ("process-reaction " <>) (map (Text.decodeUtf8 . BL.toStrict . Aeson.encode) ((.processReactions) record))
      <> ["semantic-impact " <> Text.decodeUtf8 (BL.toStrict (Aeson.encode ((.semanticImpact) record)))]
  where
    rootLabel = if T.null ((.moduleRoot) record) then "(none)" else (.moduleRoot) record
    renderFile (Generated, path) = "generated " <> T.pack path
    renderFile (HoleStub, path) = "hole " <> T.pack path
    renderMapping mapping =
      mappingRowPrefix mapping <> Text.decodeUtf8 (BL.toStrict (Aeson.encode mapping))
    renderBindingObligation obligation =
      "binding " <> Text.decodeUtf8 (BL.toStrict (Aeson.encode obligation))
    renderBehaviorRequirement requirement =
      "behavior " <> Text.decodeUtf8 (BL.toStrict (Aeson.encode requirement))

-- | Parse a v1 record, naming the line and the reason when it cannot be used.
--
-- The header must come first. Every row the writer always emits is required:
-- @spec: @, @module-root: @, @layout: @, @source-language@, @semantic-contract@,
-- @naming-edition idiomatic-v2@ and @semantic-impact@ exactly once, and one
-- @module-role@ row per @generated@ or @hole@ row, in the same order. A
-- @query-contract@ row requires the @query-contract-baseline v1@ row, and a
-- @process-reaction@ row must carry its version and fingerprint. Known JSON
-- rows that do not decode, unsafe paths and duplicate identities are refused.
-- Unknown rows are ignored so later tool versions can extend the format, and
-- so adoption's @superseded-by:@ line keeps the ledger readable.
parseRecord :: Text -> Either LedgerFailure ScaffoldRecord
parseRecord contents = case ledgerRows contents of
  (_, header) : rows
    | header == scaffoldRecordHeader -> parseRows rows
  _ -> Left (ledgerMalformedAt 1 ("expected the header `" <> scaffoldRecordHeader <> "`"))
  where
    parseRows rows = do
      (_, specPath) <- exactlyOneRow "spec: " rows
      (_, rootLabel) <- exactlyOneRow "module-root: " rows
      (_, layout) <- exactlyOneRow "layout: " rows
      sourceLanguage <- case rowsWithPrefix "source-language " rows of
        [] -> Left ledgerWithoutSourceLanguage
        _ -> exactlyOneRow "source-language " rows >>= decodeSourceLanguageRowAt "source-language "
      contractRow <- exactlyOneRow "semantic-contract " rows
      languageContract <- decodeRowAt "semantic-contract " contractRow
      when (languageContract /= effectiveLanguageContract sourceLanguage) $
        Left (ledgerMalformedAt (fst contractRow) "semantic contract does not match the recorded source language")
      requireNamingEdition rows
      moduleRoles <- traverse (decodeChecked "module-role " checkedRole) (rowsWithPrefix "module-role " rows)
      files <- traverse checkedFile [(line, row) | (line, row) <- rows, isFileRow row]
      requireModuleRoles moduleRoles files
      -- Ordinary and nominal mapping rows are one list, kept in file order.
      mappings <- traverse decodeMapping [(line, row) | (line, row) <- rows, isMappingRow row]
      let idDomains = rowsWithPrefix "id-domain " rows
          nominalEqualities = rowsWithPrefix "nominal-equality " rows
          structuralEnumEqualities = rowsWithPrefix "structural-enum-equality " rows
          catalogFacts = rowsWithPrefix "projection-catalog-fact " rows
      bindingEntries <- traverse (decodeNumbered "binding ") (rowsWithPrefix "binding " rows)
      behaviorEntries <- traverse (decodeNumbered "behavior ") (rowsWithPrefix "behavior " rows)
      queryContractBaseline <- parseQueryContractBaseline rows
      queryContracts <- traverse (decodeNumbered "query-contract ") (rowsWithPrefix "query-contract " rows)
      requireQueryContractBaseline queryContractBaseline queryContracts
      routerSelections <- traverse (decodeNumbered "router-selection ") (rowsWithPrefix "router-selection " rows)
      processReactions <- traverse processReactionAt (rowsWithPrefix "process-reaction " rows)
      semanticImpact <- exactlyOneRow "semantic-impact " rows >>= decodeRowAt "semantic-impact "
      rejectDuplicate "mapping " (.specName) mappings
      rejectDuplicate "id-domain " id idDomains
      rejectDuplicate "nominal-equality " id nominalEqualities
      rejectDuplicate "structural-enum-equality " id structuralEnumEqualities
      rejectDuplicate "binding " bindingKey bindingEntries
      rejectDuplicate "behavior " (.key) behaviorEntries
      rejectDuplicate "projection-catalog-fact " id catalogFacts
      rejectDuplicate "query-contract " queryContractIdentityKey queryContracts
      rejectDuplicate "router-selection " (.router) routerSelections
      rejectDuplicate "process-reaction " (.processName) processReactions
      pure
        ScaffoldRecord
          { specPath = specPath,
            moduleRoot = if rootLabel == "(none)" then "" else rootLabel,
            layout = layout,
            sourceLanguage = sourceLanguage,
            languageContract = languageContract,
            moduleRoles = map snd moduleRoles,
            files = [(fileKind, path) | (_, _, fileKind, path) <- files],
            mappings = map snd mappings,
            idDomains = map snd idDomains,
            nominalEqualities = map snd nominalEqualities,
            structuralEnumEqualities = map snd structuralEnumEqualities,
            bindingObligations = map snd bindingEntries,
            behaviorRequirements = map snd behaviorEntries,
            projectionCatalogFacts = map snd catalogFacts,
            queryContractBaseline = queryContractBaseline,
            queryContracts = map snd queryContracts,
            routerSelections = map snd routerSelections,
            processReactions = map snd processReactions,
            semanticImpact = semanticImpact
          }
    isFileRow row = "generated " `T.isPrefixOf` row || "hole " `T.isPrefixOf` row
    checkedFile (line, row)
      | Just path <- T.stripPrefix "generated " row = (\safe -> (line, "generated ", Generated, safe)) <$> safeRowPath "generated " line path
      | Just path <- T.stripPrefix "hole " row = (\safe -> (line, "hole ", HoleStub, safe)) <$> safeRowPath "hole " line path
      | otherwise = Left (ledgerMalformedAt line "not a `generated ` or `hole ` row")
    decodeMapping :: LedgerRow -> Either LedgerFailure (Int, MappingIdentity)
    decodeMapping (line, row) = case T.stripPrefix "nominal-mapping " row of
      Just payload -> decodeNumbered "nominal-mapping " (line, payload)
      Nothing -> decodeNumbered "mapping " (line, T.drop (T.length "mapping ") row)
    isMappingRow row = "mapping " `T.isPrefixOf` row || "nominal-mapping " `T.isPrefixOf` row
    decodeNumbered :: (Aeson.FromJSON a) => Text -> LedgerRow -> Either LedgerFailure (Int, a)
    decodeNumbered prefix row = (,) (fst row) <$> decodeRowAt prefix row
    decodeChecked prefix check row = do
      decoded <- decodeRowAt prefix row
      checked <- check (fst row) decoded
      pure (fst row, checked)
    checkedRole :: Int -> ScaffoldModuleRoleRow -> Either LedgerFailure ScaffoldModuleRoleRow
    checkedRole line roleRow = do
      path <- safeRowPath "module-role " line (T.pack ((.path) roleRow))
      pure
        ScaffoldModuleRoleRow
          { role = (.role) roleRow,
            kind = (.kind) roleRow,
            path = path
          }
    -- The writer emits one module-role row per generated or hole row, in the
    -- same order, so the two lists must describe the same modules.
    requireModuleRoles :: [(Int, ScaffoldModuleRoleRow)] -> [(Int, Text, ModuleKind, FilePath)] -> Either LedgerFailure ()
    requireModuleRoles ((roleLine, roleRow) : roles) ((fileLine, filePrefix, fileKind, path) : rest)
      | (.kind) roleRow == fileKind && (.path) roleRow == path = requireModuleRoles roles rest
      | otherwise =
          Left
            ( ledgerMalformedAt
                roleLine
                ("`module-role ` row does not describe the `" <> filePrefix <> "` row at line " <> T.pack (show fileLine))
            )
    requireModuleRoles ((roleLine, _) : _) [] =
      Left (ledgerMalformedAt roleLine "`module-role ` row has no matching `generated ` or `hole ` row")
    requireModuleRoles [] ((fileLine, filePrefix, _, _) : _) =
      Left (ledgerMalformedAt fileLine ("`" <> filePrefix <> "` row has no matching `module-role ` row"))
    requireModuleRoles [] [] = Right ()
    parseQueryContractBaseline rows = case rowsWithPrefix "query-contract-baseline " rows of
      [] -> Right False
      [(_, "v1")] -> Right True
      [(line, _)] -> Left (ledgerMalformedAt line "`query-contract-baseline ` row is not `query-contract-baseline v1`")
      found -> Left (ledgerMalformed ("expected at most one `query-contract-baseline ` row, found " <> T.pack (show (length found))))
    requireQueryContractBaseline baseline queryContracts = case queryContracts of
      (line, _) : _
        | not baseline -> Left (ledgerMalformedAt line "`query-contract ` row requires the `query-contract-baseline v1` row")
      _ -> Right ()
    processReactionAt row@(line, _) = do
      wire <- decodeRowAt "process-reaction " row
      case processReactionFromWire wire of
        Just reaction -> Right (line, reaction)
        Nothing ->
          Left
            ( ledgerRetiredAt
                line
                ("`process-reaction ` row for `" <> (.wireProcessName) wire <> "` records no reaction version or fingerprint")
            )
    requireNamingEdition rows = exactlyOneRow "naming-edition " rows >>= checkNamingEdition generatedHaskellNamingEdition
    bindingKey hole =
      ( (.mappedName) hole,
        (.moduleName) hole,
        (.symbol) hole,
        (.kind) hole,
        (.path) hole
      )

scaffoldRecordHeader :: Text
scaffoldRecordHeader = "keiro-dsl scaffold record v1"

recordFileName :: Text -> FilePath
recordFileName = contextLedgerFileName

mappingRowPrefix :: MappingIdentity -> Text
mappingRowPrefix NominalMapping {} = "nominal-mapping "
mappingRowPrefix _ = "mapping "

processReactionRowsForService :: CheckedService -> Either (NE.NonEmpty Text) [ProcessReactionRecordRow]
processReactionRowsForService service =
  traverse rowFor [process | NProcess process <- (.nodes) spec]
  where
    spec = checkedSpec service
    rowFor process = case checkedTypeGraph service of
      Left failures -> Left (T.pack ("checked service type graph did not resolve for process ledger: " <> show failures) NE.:| [])
      Right graph -> case checkProcessReaction (checkedLanguageContract service) graph spec process of
        Left failures -> Left (T.pack ("validated process reaction did not check for process ledger: " <> show failures) NE.:| [])
        Right checked ->
          Right
            ProcessReactionRecordRow
              { processName = (.name) process,
                verification = (.verification) checked,
                version = (.version) checked,
                fingerprint = (.fingerprint) checked,
                holeObligations = decoderObligation process : (.holeObligations) checked
              }
    decoderObligation process =
      "decode"
        <> (.id) process
        <> "Input :: RecordedEvent -> Maybe "
        <> (.id) process
        <> "Input"

-- | Canonical durable catalog identities used when a declaration disappears
-- from the next graph. Source lines remain part of the attribution evidence.
projectionCatalogFacts :: Spec -> [Text]
projectionCatalogFacts spec = projectionCatalogFactsWith spec (analyzeProjectionSupplies spec)

projectionCatalogFactsForService :: CheckedService -> [Text]
projectionCatalogFactsForService service =
  projectionCatalogFactsWith (checkedSpec service) (checkedProjectionSupplies service)

projectionCatalogFactsWith :: Spec -> ProjectionSupplyAnalysis -> [Text]
projectionCatalogFactsWith spec supplyAnalysis = sort (concatMap nodeFacts ((.nodes) spec) <> map supplyFact supplies)
  where
    supplies = (.resolvedProjectionSupplies) supplyAnalysis
    owners = [owner | NProjectionOwner owner <- (.nodes) spec]
    nodeFacts (NProjectionTarget target) =
      [T.intercalate "|" ["target", (.name) target, (.schema) target, (.table) target, resetText ((.reset) target), T.intercalate "," ((.dependsOn) target), lineText ((.loc) target)]]
    nodeFacts (NRebuildGroup groupNode) =
      [T.intercalate "|" ["group", (.name) groupNode, T.intercalate "," (sort ((.targets) groupNode)), T.intercalate "," ((.order) groupNode), lineText ((.loc) groupNode)]]
    nodeFacts (NProjectionRevision revision) =
      [ T.intercalate
          "|"
          [ "revision",
            (.name) revision,
            (.group) revision,
            T.intercalate ";" (map revisionTargetText ((.targets) revision)),
            lineText ((.loc) revision)
          ]
      ]
    nodeFacts (NExternalRead externalRead) =
      [ T.intercalate
          "|"
          [ "external-read",
            (.name) externalRead,
            T.pack (show ((.version) externalRead)),
            (.queryModel) externalRead,
            (.resultSchema) externalRead <> "." <> (.resultType) externalRead,
            externalReadShape externalRead,
            T.intercalate "," (sort ((.compatibleRevisions) externalRead)),
            T.pack (show ((.surfaceGeneration) externalRead)),
            lineText ((.loc) externalRead)
          ]
      ]
    nodeFacts (NProjectionOwner owner) =
      [ T.intercalate
          "|"
          [ "owner",
            (.name) owner,
            T.intercalate "," (map sourceText ((.sources) owner)),
            (.group) owner,
            T.intercalate "," (sort ((.targets) owner)),
            T.pack (show ((.order) owner)),
            maybe "" id ((.subscription) owner),
            maybe "" id ((.dedup) owner),
            T.intercalate "," (map checkpointOnMissingText ((.checkpointOnMissing) owner)),
            replayText ((.replay) owner),
            lineText ((.loc) owner)
          ],
        T.intercalate
          "|"
          [ "delivery",
            (.name) owner,
            deliveryText ((.delivery) owner),
            lineText ((.loc) owner)
          ]
      ]
    nodeFacts (NReadModel readModel) =
      [ T.intercalate
          "|"
          [ "query",
            (.name) readModel,
            (.group) readModel,
            T.intercalate "," (sort ((.observedTargets) readModel)),
            fromMaybe "" (effectiveBacking readModel),
            lineText ((.loc) readModel)
          ],
        T.intercalate
          "|"
          [ "freshness",
            (.name) readModel,
            freshnessText ((.freshness) readModel),
            lineText ((.loc) readModel)
          ],
        T.intercalate
          "|"
          [ "cursor",
            (.name) readModel,
            fromMaybe "none" (resolvedCursor readModel),
            lineText ((.loc) readModel)
          ]
      ]
    nodeFacts _ = []
    externalReadShape externalRead = case [(.shape) readModel | NReadModel readModel <- (.nodes) spec, (.name) readModel == (.queryModel) externalRead] of
      shape : _ -> shape
      [] -> "missing-query"
    revisionTargetText target =
      T.intercalate
        ","
        [ (.target) target,
          (.schemaVersion) target,
          (.provisioner) target,
          T.pack (show ((.provisionerVersion) target)),
          (.expectedShape) target,
          (.validator) target,
          T.pack (show ((.validatorVersion) target)),
          T.intercalate ":" (map promotionText ((.promotionObjects) target))
        ]
    promotionText promotionObject =
      T.intercalate
        ">"
        [ promotionKindText ((.kind) promotionObject),
          (.generationName) promotionObject,
          (.canonicalName) promotionObject
        ]
    promotionKindText PromotionIndexNode = "index"
    promotionKindText PromotionConstraintNode = "constraint"
    promotionKindText PromotionOwnedSequenceNode = "owned-sequence"
    supplyFact supply =
      T.intercalate
        "|"
        [ "supply",
          (.queryModel) supply,
          (.projectionOwner) supply,
          (.rebuildGroup) supply,
          T.intercalate "," (NE.toList ((.observedTargets) supply)),
          lineText ((.queryLoc) supply),
          lineText ((.ownerLoc) supply)
        ]
    effectiveBacking readModel = case (.backingTarget) readModel of
      Just targetName -> Just targetName
      Nothing -> case sort ((.observedTargets) readModel) of
        [targetName] -> Just targetName
        _ -> Nothing
    resetText TargetClear = "clear"
    resetText TargetPreserve = "preserve"
    sourceText CatalogAll = "all"
    sourceText (CatalogCategory categoryName) = "category:" <> categoryName
    sourceText (CatalogAggregate aggregateName) = "aggregate:" <> aggregateName
    deliveryText DeliveryInline = "inline"
    deliveryText DeliverySubscription = "subscription"
    freshnessText FreshnessImmediate = "immediate"
    freshnessText (FreshnessWaitForHead RmEntireLog) = "wait-for-head:entire-log"
    freshnessText (FreshnessWaitForHead (RmCategory categoryName)) = "wait-for-head:category:" <> categoryName
    resolvedCursor readModel = do
      ownerName <- case [ (.projectionOwner) supply
                        | supply <- supplies,
                          (.queryModel) supply == (.name) readModel
                        ] of
        [name] -> Just name
        _ -> Nothing
      owner <- case [candidate | candidate <- owners, (.name) candidate == ownerName] of
        [candidate] -> Just candidate
        _ -> Nothing
      case (.delivery) owner of
        DeliveryInline -> Nothing
        DeliverySubscription -> (.subscription) owner
    checkpointOnMissingText CheckpointFromBeginning = "from-beginning"
    checkpointOnMissingText CheckpointFromCurrentHead = "from-current-head"
    checkpointOnMissingText CheckpointFail = "fail"
    replayText ProjectionReplayExplicit = "explicit"
    replayText (ProjectionLiveOnly reason) = "live-only:" <> reason
    lineText (Loc lineNumber) = T.pack (show lineNumber)
