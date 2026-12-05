{-# OPTIONS_GHC -Werror=incomplete-patterns #-}

-- | The scaffold engine. Given an 'Aggregate' (and a 'Context' naming the
-- service and output module-namespace root), it emits deterministic
-- @-- \@generated@ modules plus create-if-absent Hole modules for the behavior
-- that remains explicitly hand-owned.
--
-- The load-bearing invariant of this module is the __firewall__: generated
-- aggregate @Transducer.hs@ owns transition terms, while an outcome-enabled
-- @EventStream.hs@ may evaluate its checked reason terms after exact-edge
-- selection. Hand-owned Hole modules remain the other intentional construction
-- boundary. A generated-text scan enforces these narrow exceptions.
--
-- Version-2 generated-owned transition bodies are rendered authoritatively in
-- that transducer. Explicit Hole-owned transitions keep only predicate/update
-- ownership; the generated command/event/target envelope remains authoritative.
-- Read-model SQL (the projection @apply@) is still a DB-coupled Hole delegated
-- to @codd@/the agent; the @Generated@ Projection module emits deterministic
-- @InlineProjection@ wiring and the pure event→status mapping. The decode emitted
-- here is /strict/ (every field required); lenient\/optional decode is EP-4's
-- concern.
module Keiro.Dsl.Scaffold
  ( ScaffoldModule (..),
    ModuleRole (..),
    moduleRole,
    ModuleKind (..),
    Context (..),
    Placement (..),
    defaultContext,
    genPrefixFor,
    contextGeneratedPrefix,
    holePrefixFor,
    generatedNominalModule,
    behaviorSourceMapModule,
    NominalUseSite (..),
    NominalGenerationOwner (..),
    planNominalGeneration,
    planNominalGenerationForService,
    generatedNominalsInTypes,
    generatedNominalTypeImports,
    generatedNominalTypeImportsForService,
    generatedIdSampleHaskell,
    scaffoldReplayAudit,
    scaffoldInspection,
    aggregateStreamCategory,
    scaffoldStructural,
    scaffoldStructuralForService,
    scaffoldStructuralOwners,
    scaffoldStructuralOwnersForService,
    codecComparisonModule,
    codecComparisonBanner,
    bindingSkeletonModules,
    bindingSkeletonOwners,
    scaffoldAggregateForService,
    scaffoldAggregate,
    aggregateHasBehaviorContract,
    obsoleteGeneratedOutputHooks,
    obsoleteGeneratedOutputHooksForService,
    scaffoldProcess,
    scaffoldProcessForService,
    scaffoldRouter,
    scaffoldRouterForService,
    scaffoldContract,
    scaffoldContractForService,
    scaffoldIntake,
    scaffoldPublisher,
    scaffoldWorkqueue,
    scaffoldWorkqueueForService,
    scaffoldReadModel,
    readModelStem,
    scaffoldReadModelForService,
    resolveCatalogReadModel,
    scaffoldProjectionCatalog,
    scaffoldProjectionCatalogForService,
    scaffoldRefusals,
    scaffoldRefusalsForService,
    windowSeconds,

    -- * Firewall self-check (M3)
    FirewallSurface (..),
    firewallSurface,
    firewallBreaches,

    -- * Internal resolution, shared with "Keiro.Dsl.Harness"
    Agg (..),
    ResolvedDomainOutcomeTypes (..),
    aggregateCheckedService,
    behaviorRequirementsFor,
    ResolvedRegister (..),
    ResolvedCtor (..),
    StructuralProjection (..),
    resolveAggForService,
    resolveAgg,
    nominalEqualityUsedInGeneratedExpressions,
    nominalEqualityWitnessName,
    projectionSpecs,
    projectionWitnessName,
    structuralProjectionModule,
    resolveProjectionModules,
    nominalProjectionModule,
    codecMappedDeclarations,
    FieldCat (..),
    fieldCat,
    vertexCtor,
    initialVertex,
    firstEnumCtor,
    lowerFirst,
    pascal,
    pascalFromKebab,
    generatedBanner,
    generatedBannerFor,
    isGeneratedBannerLine,
    modernizeScaffoldModule,
    stampGeneratedModule,
    stampGeneratedModules,
  )
where

import Data.Char (isAlpha, isAlphaNum, isDigit, isUpper)
import Data.List (find, findIndex, groupBy, isSuffixOf, nub, sort, sortOn)
import Data.List.NonEmpty (NonEmpty)
import Data.List.NonEmpty qualified as NE
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, isJust, isNothing, mapMaybe, maybeToList)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Version (showVersion)
import Keiro.Dsl.AggregateGenerationPlan
import Keiro.Dsl.AggregateType
import Keiro.Dsl.BehaviorCoverage qualified as Behavior
import Keiro.Dsl.BehaviorSourceMap qualified as BehaviorSource
import Keiro.Dsl.CodecCompare (BranchArm (..), BranchField (..), BranchSchema (..))
import Keiro.Dsl.ConsumerTypePlan
import Keiro.Dsl.EventOutput
import Keiro.Dsl.ExplainBindings (BindingObligation (..), BindingObligationKind (..), bindingObligations, bindingObligationsForService)
import Keiro.Dsl.Expression
import Keiro.Dsl.FieldIdentity
import Keiro.Dsl.FoldFingerprint (aggregateFoldFingerprintForService, renderFoldSurfaceError)
import Keiro.Dsl.GeneratedHaskellLanguage
import Keiro.Dsl.Grammar
import Keiro.Dsl.HaskellImport
import Keiro.Dsl.HaskellName qualified as HaskellName
import Keiro.Dsl.IdDomain (IdDomainContract, contractIdDomainContractFor, idDomainAdmission, idDomainContractFor, idDomainContractForAdmission, idDomainPrefix, idDomainSampleText)
import Keiro.Dsl.LanguageVersion (SourceLanguage (LegacyUnversioned), languageVersionText)
import Keiro.Dsl.MappedCodecPlan
import Keiro.Dsl.NominalType
import Keiro.Dsl.PrettyPrint (renderExpr)
import Keiro.Dsl.ProcessReaction (processReactionFingerprintFrom)
import Keiro.Dsl.ProjectionMappedImpact (projectionAggregateSourceFingerprint, projectionAggregateSourceFingerprintForService)
import Keiro.Dsl.ProjectionSupply
import Keiro.Dsl.ReadModelShape (fnv1a64, registryNameFor, subscriptionNameFor)
import Keiro.Dsl.RouterSelection
import Keiro.Dsl.SemanticContract (CheckedService, EffectiveLanguageContract (..), checkedLanguageContract, checkedProjectionSupplies, checkedSpec, checkedTypeGraph, effectiveLanguageContract, legacyCheckedService)
import Keiro.Dsl.SourceIndex qualified as SourceIndex
import Keiro.Dsl.TypeGraph
import Keiro.Dsl.Validate (sagaCategoryError)
import Paths_keiro_dsl qualified as Package
import Text.Read (readMaybe)

-- | One emitted module: its on-disk path (relative to the scaffold @--out@
-- directory), its full text, and whether it is overwritten every run
-- ('Generated') or written only when absent ('HoleStub').
data ScaffoldModule = ScaffoldModule
  { path :: !FilePath,
    text :: !Text,
    kind :: !ModuleKind,
    origin :: !Text
  }
  deriving stock (Eq, Show)

-- | Stable semantic identity for a generated artifact.  It is deliberately
-- independent of the cased module path: source-name migrations pair artifacts
-- by this role, then compare their old and current paths.
data ModuleRole = ModuleRole
  { ownerKind :: !Text,
    ownerName :: !Text,
    family :: !Text
  }
  deriving stock (Eq, Ord, Show)

moduleRole :: ScaffoldModule -> ModuleRole
moduleRole scaffoldModule =
  ModuleRole
    { ownerKind = headOr "module" originWords,
      ownerName = (.origin) scaffoldModule,
      family = case reverse (T.splitOn "." moduleName) of
        family : _ -> family
        [] -> moduleName
    }
  where
    originWords = T.words ((.origin) scaffoldModule)
    moduleName = T.replace "/" "." (T.dropEnd 3 (T.pack ((.path) scaffoldModule)))
    headOr fallback = \case
      value : _ -> value
      [] -> fallback

data ModuleKind
  = -- | @-- \@generated@; overwritten on every scaffold.
    Generated
  | -- | Hand-owned; created only when absent, never overwritten.
    HoleStub
  deriving stock (Eq, Show)

-- | The threading context: the spec's @context@ name, the chosen output
-- module-namespace root, and the placement style. Extended additively (never
-- re-shaped) by later verticals.
data Context = Context
  { name :: !Text,
    -- | @""@ means no namespace prefix (the historical default).
    moduleRoot :: !Text,
    -- | 'GeneratedPrefix' is the historical default.
    placement :: !Placement
  }
  deriving stock (Eq, Show)

-- | One aggregate-level reason a generated nominal declaration must be visible.
-- The declaration itself is context-owned; these use sites determine the
-- aggregate modules that import it.
data NominalUseSite = NominalUseSite
  { aggregate :: !Name,
    kind :: !AggregateUseSite
  }
  deriving stock (Eq, Ord, Show)

-- | The checked generation owner for one unbound ID or enum. Every owner in a
-- service points at the same context-level module, while retaining its source
-- location through 'ResolvedNominalType' and all aggregate use sites explicitly.
data NominalGenerationOwner = NominalGenerationOwner
  { declaration :: !ResolvedNominalType,
    moduleName :: !Text,
    useSites :: !(Set.Set NominalUseSite),
    equalityUsed :: !Bool
  }
  deriving stock (Eq, Show)

-- | A context with today's default placement ('GeneratedPrefix', no root prefix)
-- for the given @context@ name. Callers that do not care about placement (the
-- @parse@ path, tests) build their context with this.
defaultContext :: Text -> Context
defaultContext name = Context {name = name, moduleRoot = "", placement = GeneratedPrefix}

-- | The generated-layer namespace for a node, honouring the root prefix and the
-- placement style. The 'Text' argument is the already-pascalised node name (e.g.
-- @Reservation@, @HospitalSurge@). For 'GeneratedPrefix' this is
-- @\<root\>.Generated.\<Ctx\>.\<Node\>@ (identical to the historical layout); for
-- 'CollocatedLeaf' it is @\<root\>.\<Ctx\>.\<Node\>.Generated@.
genPrefixFor :: Context -> Text -> Text
genPrefixFor ctx node = case (.placement) ctx of
  GeneratedPrefix -> rootPrefix ctx <> "Generated." <> ctxPascalOf ctx <> "." <> node
  CollocatedLeaf -> rootPrefix ctx <> ctxPascalOf ctx <> "." <> node <> ".Generated"

-- | The generated-layer namespace shared by modules emitted once for a whole
-- service context, such as Nominals, ReplayAudit, and Conformance.
contextGeneratedPrefix :: Context -> Text
contextGeneratedPrefix ctx = case (.placement) ctx of
  GeneratedPrefix -> rootPrefix ctx <> "Generated." <> ctxPascalOf ctx
  CollocatedLeaf -> rootPrefix ctx <> ctxPascalOf ctx <> ".Generated"

-- | The hand-owned (hole) namespace for a node: @\<root\>.\<Ctx\>.\<Node\>@ —
-- the same for both placement styles (holes always sit beside the domain).
holePrefixFor :: Context -> Text -> Text
holePrefixFor ctx node = rootPrefix ctx <> ctxPascalOf ctx <> "." <> node

-- | The one context-level Haskell owner for generated IDs and enums.
generatedNominalModule :: Context -> Text
generatedNominalModule ctx = contextGeneratedPrefix ctx <> ".Nominals"

-- | Emit the one context-owned table that contains every current behavior
-- source position. Services without behavior requirements emit no table and,
-- consequently, no aggregate behavior contract imports one.
behaviorSourceMapModule :: Context -> [BehaviorSource.BehaviorSourceEntry] -> Maybe ScaffoldModule
behaviorSourceMapModule _ [] = Nothing
behaviorSourceMapModule ctx entries =
  Just
    ScaffoldModule
      { path = T.unpack (T.replace "." "/" moduleName <> ".hs"),
        text =
          nl
            ( renderGeneratedLanguagePragmas []
                <> [ generatedBanner,
                     "module " <> moduleName,
                     "  ( BehaviorSourceLocation (..)",
                     "  , behaviorSourceLocation",
                     "  , renderBehaviorSourceLocation",
                     "  ) where",
                     "",
                     "import Data.Text (Text)",
                     "import Data.Text qualified as T",
                     "",
                     "data BehaviorSourceLocation = BehaviorSourceLocation",
                     "  { sourceFile :: !FilePath",
                     "  , sourceLine :: !Int",
                     "  , sourceColumn :: !Int",
                     "  }",
                     "  deriving stock (Eq, Ord, Show)",
                     "",
                     "behaviorSourceLocation :: Text -> Maybe BehaviorSourceLocation",
                     "behaviorSourceLocation key = case key of"
                   ]
                <> [ "  "
                       <> tshow (Behavior.unBehaviorKey ((.key) entry))
                       <> " -> Just (BehaviorSourceLocation "
                       <> tshow (T.pack ((.file) entry))
                       <> " "
                       <> tshow' ((.line) entry)
                       <> " "
                       <> tshow' ((.column) entry)
                       <> ")"
                   | entry <- sortOn (.key) entries
                   ]
                <> [ "  _ -> Nothing",
                     "",
                     "renderBehaviorSourceLocation :: Text -> Text",
                     "renderBehaviorSourceLocation key = case behaviorSourceLocation key of",
                     "  Just location -> T.pack location.sourceFile <> \":\" <> tshow location.sourceLine <> \":\" <> tshow location.sourceColumn",
                     "  Nothing -> \"<internal invariant: missing behavior source for \" <> key <> \">\"",
                     "",
                     "tshow :: Show value => value -> Text",
                     "tshow = T.pack . show"
                   ]
            ),
        kind = Generated,
        origin = "context " <> (.name) ctx <> " behavior source map"
      }
  where
    moduleName = contextGeneratedPrefix ctx <> ".BehaviorSourceMap"

-- | The root namespace prefix, dot-terminated, or @""@ when no root is set.
rootPrefix :: Context -> Text
rootPrefix ctx = case (.moduleRoot) ctx of r | T.null r -> ""; r -> r <> "."

-- | The context name in PascalCase, e.g. @hospital-capacity@ -> @HospitalCapacity@.
ctxPascalOf :: Context -> Text
ctxPascalOf = pascalFromKebab . (.name)

--------------------------------------------------------------------------------
-- Firewall self-check (M3)
--------------------------------------------------------------------------------

-- | The canonical keiki surface forbidden in generated modules. Symbolic
-- operators are matched as maximal Haskell symbol tokens, identifiers as complete
-- tokens, qualifiers by their leading module alias, and imports structurally.
data FirewallSurface = FirewallSurface
  { forbiddenSymbolic :: ![Text],
    forbiddenIdents :: ![Text],
    forbiddenQualifiers :: ![Text],
    forbiddenImports :: ![Text],
    restrictedImports :: ![(Text, [Text])]
  }
  deriving stock (Eq, Show)

firewallSurface :: FirewallSurface
firewallSurface =
  FirewallSurface
    { forbiddenSymbolic = [".==", "./=", ".<", ".<=", ".>", ".>=", ".&&", ".||", ".+", ".-", ".*", "=:", "*:"],
      forbiddenIdents = ["lit", "pnot", "tadd", "tsub", "tmul"],
      forbiddenQualifiers = ["B"],
      forbiddenImports = ["Keiki.Builder", "Keiki.Operators", "Keiki.Symbolic"],
      -- Generated aggregate modules use the first two names; generated
      -- harnesses validate, step, and replay filled holes register by register.
      restrictedImports =
        [ ( "Keiki.Core",
            [ "RegFile",
              "HsPred",
              "FieldProjection",
              "ExactFieldProjection",
              "FieldWitness",
              "fieldWitness",
              "exactFieldWitness",
              "fieldWitnessGet",
              "fieldWitnessAgrees",
              "checkFieldProjectionOwner",
              "checkFieldProjectionKey",
              "applyEventsEither",
              "defaultValidationOptions",
              "step",
              "validateTransducer",
              "EdgeMode",
              "EdgeRef",
              "StepSuccess",
              "StepFailure",
              "ReplayEventSpan",
              "ReplayAttribution",
              "ReplaySuccess",
              "applyEventsDetailedEither",
              "stepDetailedEither",
              "!"
            ]
          )
        ]
    }

-- | Scan generated modules for firewall breaches, returning every offending
-- @(module path, token, 1-based line number)@. Only modules whose 'kind' is
-- 'Generated' are scanned. Strings and comments are skipped, symbol runs use
-- maximal munch, and keiki imports are checked independently of token spelling.
firewallBreaches :: [ScaffoldModule] -> [(FilePath, Text, Int)]
firewallBreaches mods =
  [ ((.path) m, breach, n)
  | m <- mods,
    (.kind) m == Generated,
    not (authoritativeScalarModule m),
    (n, line) <- zip [1 ..] (T.lines ((.text) m)),
    breach <- lineBreaches line
  ]

-- The version-2 aggregate transducer and an outcome-enabled aggregate event
-- stream are the narrow, intentional exceptions to the generated
-- symbolic-operator firewall. The former owns transition terms; the latter
-- evaluates a checked reason term only after Keiki has selected an exact edge.
-- Ordinary event-stream modules remain scanned.
authoritativeScalarModule :: ScaffoldModule -> Bool
authoritativeScalarModule scaffoldModule =
  "/Transducer.hs" `isSuffixOf` path
    || ( "/EventStream.hs" `isSuffixOf` path
           && "DomainCommandHandler" `T.isInfixOf` (.text) scaffoldModule
       )
  where
    path = (.path) scaffoldModule

lineBreaches :: Text -> [Text]
lineBreaches line = case importModule line of
  Just _ -> importBreaches line
  Nothing -> tokenBreaches (codeTokens line)
  where
    tokenBreaches = mapMaybe breachFor
    breachFor (IdentToken ident)
      | ident `elem` (.forbiddenIdents) firewallSurface = Just ident
    breachFor (QualifiedToken qualifier)
      | qualifier `elem` (.forbiddenQualifiers) firewallSurface = Just (qualifier <> ".*")
    breachFor (SymbolToken symbol)
      | symbol `elem` (.forbiddenSymbolic) firewallSurface = Just symbol
    breachFor _ = Nothing

data CodeToken = IdentToken !Text | QualifiedToken !Text | SymbolToken !Text

codeTokens :: Text -> [CodeToken]
codeTokens = go . T.unpack
  where
    go [] = []
    go ('-' : '-' : _) = []
    go ('"' : rest) = go (dropString rest)
    go ('\'' : rest) = go (dropChar rest)
    go (c : rest)
      | isIdentStart c =
          let (identTail, afterIdent) = span isIdentContinue rest
              ident = T.pack (c : identTail)
           in case afterIdent of
                '.' : next : more
                  | isUpper c && isIdentStart next ->
                      let (_member, afterMember) = span isIdentContinue more
                       in QualifiedToken ident : go afterMember
                _ -> IdentToken ident : go afterIdent
      | isSymbolChar c =
          let (symbolTail, afterSymbol) = span isSymbolChar rest
           in SymbolToken (T.pack (c : symbolTail)) : go afterSymbol
      | otherwise = go rest
    isIdentStart c = isAlpha c || c == '_'
    isIdentContinue c = isAlphaNum c || c == '_' || c == '\''
    isSymbolChar c = c `elem` ("!#$%&*+./<=>?@\\^|-~:" :: String)
    dropString [] = []
    dropString ('\\' : _escaped : rest) = dropString rest
    dropString ('"' : rest) = rest
    dropString (_ : rest) = dropString rest
    dropChar [] = []
    dropChar ('\\' : _escaped : rest) = dropChar rest
    dropChar ('\'' : rest) = rest
    dropChar (_ : rest) = dropChar rest

importBreaches :: Text -> [Text]
importBreaches line = case importModule line of
  Nothing -> []
  Just imported
    | imported `elem` (.forbiddenImports) firewallSurface -> ["import:" <> imported]
    | Just allowed <- lookup imported ((.restrictedImports) firewallSurface),
      not (hasAllowedExplicitImportList allowed line) ->
        ["import:" <> imported]
    | otherwise -> []

importModule :: Text -> Maybe Text
importModule line = case T.words (T.strip line) of
  "import" : rest -> find (T.isPrefixOf "Keiki.") rest
  _ -> Nothing

hasAllowedExplicitImportList :: [Text] -> Text -> Bool
hasAllowedExplicitImportList allowed line =
  case (T.breakOn "(" line, T.breakOnEnd ")" line) of
    ((_, open), (close, _))
      | not (T.null open) && not (T.null close) ->
          let inside = T.takeWhile (/= ')') (T.drop 1 open)
              names = filter (not . T.null) (T.split (not . isAlphaNum) inside)
           in all (`elem` allowed) names
    _ -> False

--------------------------------------------------------------------------------
-- Derived naming
--------------------------------------------------------------------------------

-- | Resolved, denormalized view of an aggregate used by every emitter.
data Agg = Agg
  { context :: !Context,
    checkedService :: !CheckedService,
    languageContract :: !EffectiveLanguageContract,
    spec :: !Spec,
    aggregate :: !Aggregate,
    ctxPascal :: !Text,
    name :: !Text,
    loc :: !Loc,
    vertexType :: !Text,
    ids :: ![IdDecl],
    enums :: ![EnumDecl],
    regs :: ![ResolvedRegister],
    states :: ![StateDecl],
    commands :: ![ResolvedCtor],
    events :: ![ResolvedCtor],
    domainOutcomeTypes :: !(Maybe ResolvedDomainOutcomeTypes),
    -- | Generated IDs and enums used by this aggregate, in stable name order.
    generatedNominals :: ![ResolvedNominalType],
    transitions :: ![Transition],
    outputMappings :: !(Map.Map (Int, Int) EventOutputMapping),
    wire :: !WireSpec,
    projection :: !(Maybe ProjectionSpec),
    snapshot :: !(Maybe SnapshotSpec),
    foldFingerprint :: !Text,
    readModels :: ![ReadModelNode],
    typeGraph :: !(Maybe TypeGraph),
    symbols :: !AggregateSymbols,
    -- | e.g. @Generated.HospitalCapacity.Reservation@
    genPrefix :: !Text,
    -- | e.g. @HospitalCapacity.Reservation@
    holePrefix :: !Text
  }

data ResolvedDomainOutcomeTypes = ResolvedDomainOutcomeTypes
  { rejectionType :: !ResolvedAggregateType,
    noOpType :: !ResolvedAggregateType
  }
  deriving stock (Eq, Show)

aggregateCheckedService :: Agg -> CheckedService
aggregateCheckedService = (.checkedService)

data ResolvedRegister = ResolvedRegister
  { name :: !Name,
    valueType :: !ResolvedAggregateType,
    initial :: !ResolvedRegisterInitial,
    loc :: !Loc
  }
  deriving stock (Eq, Show)

-- | A command or event constructor with its fully-resolved field identities and
-- aggregate types.
data ResolvedCtor = ResolvedCtor
  { name :: !Text,
    -- | (DSL/selector/wire identity, canonical aggregate type)
    fields :: ![(ResolvedFieldIdentity, ResolvedAggregateType)],
    -- | EP-2: schema version (1 for commands and unversioned events).
    version :: !Int,
    -- | EP-2: the source version this event migrates from (the upcaster step).
    upcastFrom :: !(Maybe Int)
  }

defaultWire :: WireSpec
defaultWire = WireSpec {kind = "ctorName", fields = "camelCase", schemaVersion = 1}

resolveAgg :: Context -> Spec -> Aggregate -> Agg
resolveAgg ctx spec = resolveAggForService ctx (legacyCheckedService spec)

-- | Resolve one aggregate under the service's effective runtime semantics.
resolveAggForService :: Context -> CheckedService -> Aggregate -> Agg
resolveAggForService ctx service agg =
  Agg
    { context = ctx,
      checkedService = service,
      languageContract = checkedLanguageContract service,
      spec = spec,
      aggregate = agg,
      ctxPascal = ctxPascal,
      name = nm,
      loc = (.loc) agg,
      vertexType = vertexType,
      ids = (.ids) spec,
      enums = (.enums) spec,
      regs = map resolveRegister ((.regs) agg),
      states = (.states) agg,
      commands = map resolveCommand ((.commands) agg),
      events = map resolveEvent ((.events) agg),
      domainOutcomeTypes = resolvedDomainOutcomeTypes,
      generatedNominals = generatedNominalsInTypes aggregateResolvedTypes,
      transitions = (.transitions) agg,
      outputMappings =
        Map.fromList
          [ ( (transitionIndex, emitIndex),
              orDieOutput (eventOutputMappingFromGraphResult typeGraphResult spec agg transition emitIndex eventName)
            )
          | (transitionIndex, transition) <- zip [1 ..] ((.transitions) agg),
            (emitIndex, eventName) <- zip [1 ..] ((.emits) transition)
          ],
      wire = fromMaybe defaultWire ((.wire) agg),
      projection = (.projection) agg,
      snapshot = (.snapshot) agg,
      foldFingerprint = either (error . T.unpack . renderFoldSurfaceError) id (aggregateFoldFingerprintForService service agg),
      readModels = [readModel | NReadModel readModel <- (.nodes) spec],
      typeGraph = either (const Nothing) Just typeGraphResult,
      symbols = symbols,
      genPrefix = genPrefixFor ctx nm,
      holePrefix = holePrefixFor ctx nm
    }
  where
    spec = checkedSpec service
    nm = (.name) agg
    typeGraphResult = checkedTypeGraph service
    symbols = aggregateSymbolsFromGraphResult typeGraphResult spec
    ctxPascal = pascalFromKebab ((.name) ctx)
    vertexType = nm <> "Vertex"
    commandFieldTypes = [((.name) c, (.fields) c) | c <- (.commands) agg]
    resolveCommand c = mkCtor CommandFieldUse ((.name) c) ((.fields) c) 1 Nothing
    resolveEvent e =
      mkCtor EventFieldUse ((.name) e) (eventFields e) ((.version) e) (fst <$> (.upcastFrom) e)
      where
        eventFields ev = case (.body) ev of
          EventFields fs -> fs
          EventFromCommand cn -> fromMaybe [] (lookup cn commandFieldTypes)
    mkCtor useSite cn fs version upcastFrom =
      ResolvedCtor
        { name = cn,
          fields = map (\field -> (resolveAggregateFieldIdentity field, orDie (inferAggregateFieldType symbols agg useSite field))) fs,
          version,
          upcastFrom
        }
    aggregateResolvedTypes =
      map (.valueType) (map resolveRegister ((.regs) agg))
        <> map snd (concatMap (.fields) (map resolveCommand ((.commands) agg)))
        <> map snd (concatMap (.fields) (map resolveEvent ((.events) agg)))
    resolvedDomainOutcomeTypes = case (.domainOutcomeTypes) agg of
      Nothing -> Nothing
      Just declaration ->
        Just
          ResolvedDomainOutcomeTypes
            { rejectionType = resolveOutcomeType declaration ((.rejectionType) declaration),
              noOpType = resolveOutcomeType declaration ((.noOpType) declaration)
            }
    resolveOutcomeType declaration name =
      orDie (resolveAggregateType symbols ((.outcomeTypesLoc) declaration) HaskellLoweringUse (TRef name))
    resolveRegister register =
      let resolvedType = orDie (resolveAggregateType symbols ((.loc) register) RegisterUse ((.valueType) register))
          resolvedInitial = orDie (resolveRegisterInitial symbols ((.loc) register) resolvedType ((.initial) register))
       in ResolvedRegister
            { name = (.name) register,
              valueType = resolvedType,
              initial = resolvedInitial,
              loc = (.loc) register
            }
    orDie = either (error . ("validated aggregate resolution failed: " <>) . show) id
    orDieOutput = either (error . ("validated aggregate output resolution failed: " <>) . show) id

-- | Keep only generated nominal IDs/enums from a resolved aggregate type list.
-- The map both deduplicates and makes declaration/import order independent of
-- member and field order.
generatedNominalsInTypes :: [ResolvedAggregateType] -> [ResolvedNominalType]
generatedNominalsInTypes resolvedTypes =
  Map.elems . Map.fromList $
    [ ((.name) nominal, nominal)
    | AggregateNominal nominal <- resolvedTypes,
      GeneratedNominal <- [(.ownership) nominal]
    ]

-- | Plan declaration ownership and use closure without emitting text. Parsing
-- and validation already reject malformed declarations; retaining the checked
-- error here keeps this function total for direct library callers.
planNominalGeneration :: Context -> Spec -> Either (NonEmpty NominalTypeError) [NominalGenerationOwner]
planNominalGeneration ctx spec = planNominalGenerationForService ctx (legacyCheckedService spec)

planNominalGenerationForService :: Context -> CheckedService -> Either (NonEmpty NominalTypeError) [NominalGenerationOwner]
planNominalGenerationForService ctx service = do
  registry <- resolveNominalTypes spec
  let aggregates = [resolveAggForService ctx service aggregate | NAggregate aggregate <- (.nodes) spec]
      generated =
        [ nominal
        | nominal <- Map.elems (nominalTypes registry),
          GeneratedNominal <- [(.ownership) nominal]
        ]
  pure
    [ NominalGenerationOwner
        { declaration = nominal,
          moduleName = generatedNominalModule ctx,
          useSites = Set.fromList (concatMap (usesFor nominal) aggregates),
          equalityUsed = any (nominalEqualityUsedInGeneratedExpressions nominal) aggregates
        }
    | nominal <- generated
    ]
  where
    spec = checkedSpec service
    usesFor nominal aggregate =
      [ NominalUseSite ((.name) aggregate) useKind
      | useKind <- aggregateUseKinds nominal aggregate
      ]

nominalEqualityUsedInGeneratedExpressions :: ResolvedNominalType -> Agg -> Bool
nominalEqualityUsedInGeneratedExpressions nominal aggregate =
  any
    (anyTypedExpression comparesNominal)
    (resolvedGeneratedExpressions aggregate <> resolvedOutcomeExpressions aggregate)
  where
    comparesNominal expression = case (.node) expression of
      TypedEqual left _ -> (.valueType) left == AggregateNominal nominal
      TypedNotEqual left _ -> (.valueType) left == AggregateNominal nominal
      _ -> False

aggregateUseKinds :: ResolvedNominalType -> Agg -> [AggregateUseSite]
aggregateUseKinds nominal aggregate =
  nub $
    [RegisterUse | nominal `elem` registerNominals]
      <> [CommandFieldUse | nominal `elem` commandNominals]
      <> [EventFieldUse | nominal `elem` eventNominals]
      <> [CodecUse | nominal `elem` eventNominals]
      <> [SnapshotUse | hasSnapshot aggregate && nominal `elem` registerNominals]
      <> [HarnessSampleUse | nominal `elem` commandNominals || nominal `elem` eventNominals]
      <> [HaskellLoweringUse | nominal `elem` ((.generatedNominals) aggregate <> outcomeNominals)]
  where
    registerNominals = generatedNominalsInTypes (map (.valueType) ((.regs) aggregate))
    commandNominals = generatedNominalsInTypes (map snd (concatMap (.fields) ((.commands) aggregate)))
    eventNominals = generatedNominalsInTypes (map snd (concatMap (.fields) ((.events) aggregate)))
    outcomeNominals =
      generatedNominalsInTypes
        [ resolvedType
        | outcomeTypes <- maybeToList ((.domainOutcomeTypes) aggregate),
          resolvedType <- [(.rejectionType) outcomeTypes, (.noOpType) outcomeTypes]
        ]

--------------------------------------------------------------------------------
-- Entry point
--------------------------------------------------------------------------------

-- | Emit the context-level private structural stratum. Shape modules contain
-- only generated wire representations. The projection facade contains only
-- schema-derived Keiki field witnesses; neither layer owns consumer behavior.
scaffoldStructural :: Context -> Spec -> [ScaffoldModule]
scaffoldStructural ctx spec = scaffoldStructuralForService ctx (legacyCheckedService spec)

scaffoldStructuralForService :: Context -> CheckedService -> [ScaffoldModule]
scaffoldStructuralForService ctx service = map fst (scaffoldStructuralOwnersForService ctx service)

-- | 'scaffoldStructural' paired with the mapped declarations each module was
-- emitted for. A shape module names exactly one declaration; a binding skeleton
-- names every declaration whose obligations it carries (several declarations may
-- share one leaf binding module); the projection facade names __none__, because it
-- is emitted once for the whole context from the complete resolved graph.
--
-- This is the attribution seam whole-workspace scaffolding needs: a workspace
-- emits from one merged spec, and this list says which declaration — and therefore
-- which member file — produced each structural module, without parsing the
-- human-readable 'origin' string.
scaffoldStructuralOwners :: Context -> Spec -> [(ScaffoldModule, [Name])]
scaffoldStructuralOwners ctx spec = scaffoldStructuralOwnersForService ctx (legacyCheckedService spec)

scaffoldStructuralOwnersForService :: Context -> CheckedService -> [(ScaffoldModule, [Name])]
scaffoldStructuralOwnersForService ctx service = case checkedTypeGraph service of
  Left _ -> []
  Right graph ->
    [(shapeModule ctx graph entry, [(.name) (fst entry)]) | entry <- structural]
      <> projectionModules
      <> generatedNominalOwners ctx service
      <> structuralNominalLeafOwners ctx service graph
      <> nominalRepresentationOwners ctx spec
      <> nominalProjectionOwners ctx service
      <> bindingSkeletonOwnersForService ctx service graph
    where
      structural =
        [ (declaration, shape)
        | ResolvedStructural declaration shape <- Map.elems ((.declarations) graph)
        ]
      projectionModules =
        [ ( ScaffoldModule
              { path = T.unpack (T.replace "." "/" (structuralProjectionModule ctx) <> ".hs"),
                text = emitStructuralProjections ctx graph,
                kind = Generated,
                origin = "context " <> (.context) spec <> " mapped structural facade"
              },
            []
          )
        | not (null (projectionSpecs graph))
        ]
      spec = checkedSpec service

-- | Plan one opt-in, non-production historical-codec comparison module.
--
-- The module is intentionally absent from 'scaffoldStructural' and therefore
-- from production manifests and scaffold records. It must be requested by name
-- and is compiled only by consumer-owned test/tool components.
codecComparisonModule :: Context -> Spec -> Name -> Either Text ScaffoldModule
codecComparisonModule ctx spec requestedName = do
  graph <- either (Left . ("mapped type graph did not resolve: " <>) . T.pack . show) Right (resolveTypeGraph spec)
  (declaration, shape) <- case Map.lookup (MappedKey requestedName) ((.declarations) graph) of
    Nothing -> Left ("codec comparison target is not a mapped declaration: " <> requestedName)
    Just (ResolvedOpaque _) ->
      Left
        ( "codec comparison target "
            <> requestedName
            <> " is opaque; finite evidence must never upgrade an opaque declaration to a structural claim"
        )
    Just (ResolvedStructural declaration shape) -> Right (declaration, shape)
  owner <- case sortOn (.name) (comparisonOwners declaration) of
    [] ->
      Left
        ( "codec comparison target "
            <> requestedName
            <> " is not reachable from a persisted private event payload"
        )
    aggregate : _ -> Right aggregate
  let moduleName = structuralPrefix ctx <> ".CodecCompare." <> requestedName
  pure
    ScaffoldModule
      { path = T.unpack (T.replace "." "/" moduleName <> ".hs"),
        text = emitCodecComparison ctx moduleName graph declaration shape owner,
        kind = Generated,
        origin = "non-production codec comparison " <> requestedName
      }
  where
    comparisonOwners declaration =
      [ aggregate
      | NAggregate aggregate <- (.nodes) spec,
        let resolved = resolveAgg ctx spec aggregate,
        any ((== (.name) declaration) . mappedName) (codecMappedDeclarations resolved)
      ]
      where
        mappedName (ResolvedStructural structural _) = (.name) structural
        mappedName (ResolvedOpaque opaque) = (.name) opaque

codecComparisonBanner :: Text
codecComparisonBanner =
  "-- @generated by keiro-dsl codec comparison; non-production migration evidence; do not edit."

emitCodecComparison :: Context -> Text -> TypeGraph -> StructuralDecl -> ResolvedMappedShape -> Aggregate -> Text
emitCodecComparison ctx moduleName graph declaration shape owner =
  nl
    [ "",
      codecComparisonBanner,
      "-- This module compares historical and generated codecs in consumer-owned tests only.",
      "-- It is never a runtime fallback and never changes the generated codec's authority.",
      "module " <> moduleName <> " (compareWithHistorical) where",
      "",
      "import Control.Monad (filterM)",
      "import Data.Aeson (Value)",
      "import Data.Aeson qualified as Aeson",
      "import Data.List (sort)",
      "import Data.List.NonEmpty qualified as NonEmpty",
      "import Data.Text (Text)",
      "import Data.Text qualified",
      "import " <> codecModule <> " qualified as GeneratedCodec",
      "import Keiro.Codec.Structural (FixtureCases (..))",
      "import Keiro.Dsl.CodecCompare",
      "import Keiro.Dsl.TypeGraph (BindingVersion (..), CanonicalTypeId (..), QualifiedValueName (..))",
      "import System.Directory (doesFileExist, listDirectory)",
      "import System.FilePath (takeExtension, (</>))",
      renderPlannedImports importPlan,
      "",
      "compareWithHistorical :: HistoricalCodec " <> domainType <> " -> FilePath -> IO CompareReport",
      "compareWithHistorical historicalCodec goldenDirectory = do",
      "  names <- sort . filter ((== \".json\") . takeExtension) <$> listDirectory goldenDirectory",
      "  files <- filterM doesFileExist [goldenDirectory </> name | name <- names]",
      "  loaded <- traverse (loadGolden historicalCodec) files",
      "  let inputIssues = [issue | Left issue <- loaded]",
      "      entries = [entry | Right entry <- loaded]",
      "      typedCases = NonEmpty.toList (fixtureCases " <> fixtureReference <> ")",
      "      encodeObservations =",
      "        [ EncodeObservation label (historicalCodec.encode value) (GeneratedCodec.encode" <> name <> "Mapped value)",
      "        | (label, value) <- typedCases",
      "        ]",
      "      decodeObservations = [observation | (observation, _) <- entries]",
      "      typedObserved =",
      "        concat",
      "          [ observedBranchesFor FromBinding branchSchema (GeneratedCodec.encode" <> name <> "Mapped value)",
      "          | (_, value) <- typedCases",
      "          ]",
      "      historicalObserved =",
      "        concat [observedBranchesFor HistoricalGolden branchSchema value | (_, values) <- entries, value <- values]",
      "      declared = declaredBranchesFor FromBinding branchSchema <> declaredBranchesFor HistoricalGolden branchSchema",
      "      provenance =",
      "        CompareProvenance",
      "          { historicalCodecIdentity = historicalCodec.identity",
      "          , historicalCodecVersion = historicalCodec.version",
      "          , canonicalType = CanonicalTypeId " <> tshow (unCanonicalTypeId ((.canonical) declaration)),
      "          , bindingSymbol = QualifiedValueName " <> tshow (unQualifiedValueName ((.binding) declaration)),
      "          , bindingVersion = BindingVersion " <> tshow (unBindingVersion ((.bindingVersion) declaration)),
      "          , wireFingerprint = " <> tshow (wireFingerprint graph name),
      "          }",
      "  pure (compareReport provenance inputIssues (encodeObservations <> decodeObservations) declared (typedObserved <> historicalObserved))",
      "",
      "loadGolden :: HistoricalCodec " <> domainType <> " -> FilePath -> IO (Either CompareInputIssue (CompareObservation, [Value]))",
      "loadGolden historicalCodec path = do",
      "  decoded <- Aeson.eitherDecodeFileStrict path",
      "  pure $ case decoded of",
      "    Left reason -> Left (HistoricalGoldenUnreadable path (fromString reason))",
      "    Right inputValue ->",
      "      let historicalDecoded = historicalCodec.decode inputValue",
      "          historicalOutcome = normalizeDecode historicalDecoded",
      "          generatedOutcome = normalizeDecode (GeneratedCodec.decode" <> name <> "Mapped inputValue)",
      "          observation = DecodeObservation path inputValue historicalOutcome generatedOutcome",
      "          coveredValues = case historicalDecoded of",
      "            Right value -> [inputValue, GeneratedCodec.encode" <> name <> "Mapped value]",
      "            Left _ -> []",
      "       in Right (observation, coveredValues)",
      "",
      "normalizeDecode :: Either Text " <> domainType <> " -> DecodeOutcome",
      "normalizeDecode = either DecodeFailed (DecodedShape . GeneratedCodec.encode" <> name <> "Mapped)",
      "",
      "fromString :: String -> Text",
      "fromString = Data.Text.pack",
      "",
      "branchSchema :: BranchSchema",
      "branchSchema = " <> renderBranchSchema (branchSchemaFor graph (ResolvedStructural declaration shape))
    ]
  where
    name = (.name) declaration
    domainType = renderReferenceOrDie importPlan (haskellTypeReference ((.haskell) declaration))
    codecModule = genPrefixFor ctx ((.name) owner) <> ".Codec"
    fixtureReference = renderReferenceOrDie importPlan (qualifiedValueReference ((.fixtures) declaration))
    importPlan =
      planImportsOrDie
        moduleName
        Set.empty
        ( Set.fromList
            [ haskellTypeReference ((.haskell) declaration),
              qualifiedValueReference ((.fixtures) declaration)
            ]
        )

branchSchemaFor :: TypeGraph -> ResolvedMappedDecl -> BranchSchema
branchSchemaFor graph =
  foldMappedDecl
    MappedDeclAlgebra
      { onStructuralDecl = \_ shape ->
          foldMappedShape
            MappedShapeAlgebra
              { onRecord = \_ _ fields ->
                  BranchRecord
                    [ BranchField
                        ((.key) field)
                        ((.presence) field == POptional)
                        (branchExpr graph ((.valueType) field))
                    | field <- fields
                    ],
                onEnum = const BranchScalar,
                onUnion = \encoding arms ->
                  BranchUnion
                    ((.tagField) encoding)
                    ((.contentsField) encoding)
                    [BranchArm ((.tag) arm) (branchExpr graph <$> (.payload) arm) | arm <- arms],
                onBare = branchExpr graph,
                onRefined = const BranchScalar
              }
            shape,
        onOpaqueDecl = const BranchScalar
      }

branchExpr :: TypeGraph -> ResolvedTypeExpr -> BranchSchema
branchExpr graph =
  foldTypeExpr
    TypeExprAlgebra
      { onText = BranchScalar,
        onInt = BranchScalar,
        onInteger = BranchScalar,
        onBool = BranchScalar,
        onNatural = BranchScalar,
        onTime = BranchScalar,
        onDay = BranchScalar,
        onTextSet = BranchScalar,
        onJson = BranchScalar,
        onOptional = BranchOptional,
        onList = BranchList,
        onMap = BranchMap,
        onKeyedMap = \_ -> BranchMap,
        onRef = \key -> maybe BranchScalar (branchSchemaFor graph) (Map.lookup key ((.declarations) graph)),
        onNominal = const BranchScalar
      }

renderBranchSchema :: BranchSchema -> Text
renderBranchSchema schema = case schema of
  BranchScalar -> "BranchScalar"
  BranchOptional nested -> "BranchOptional (" <> renderBranchSchema nested <> ")"
  BranchList nested -> "BranchList (" <> renderBranchSchema nested <> ")"
  BranchMap nested -> "BranchMap (" <> renderBranchSchema nested <> ")"
  BranchRecord fields ->
    "BranchRecord ["
      <> T.intercalate
        ", "
        [ "BranchField "
            <> tshow ((.wireKey) field)
            <> " "
            <> (if (.presenceOptional) field then "True" else "False")
            <> " ("
            <> renderBranchSchema ((.schema) field)
            <> ")"
        | field <- fields
        ]
      <> "]"
  BranchUnion tagField contentsField arms ->
    "BranchUnion "
      <> tshow tagField
      <> " "
      <> tshow contentsField
      <> " ["
      <> T.intercalate
        ", "
        [ "BranchArm "
            <> tshow ((.wireTag) arm)
            <> " "
            <> maybe "Nothing" (\nested -> "(Just (" <> renderBranchSchema nested <> "))") ((.payloadSchema) arm)
        | arm <- arms
        ]
      <> "]"

-- | Emit one create-once consumer module per distinct qualified obligation
-- owner. Multiple mapped declarations may intentionally share a leaf binding
-- module, so grouping happens by module rather than by declaration.
bindingSkeletonModules :: Context -> Spec -> TypeGraph -> [ScaffoldModule]
bindingSkeletonModules ctx spec graph = map fst (bindingSkeletonOwners ctx spec graph)

-- | 'bindingSkeletonModules' paired with the mapped declarations whose
-- obligations each skeleton carries, in first-appearance order. A skeleton shared
-- by declarations from different member files therefore names all of them, which
-- is what lets whole-workspace scaffolding treat it as context-level rather than
-- attributing it to an arbitrary member.
bindingSkeletonOwners :: Context -> Spec -> TypeGraph -> [(ScaffoldModule, [Name])]
bindingSkeletonOwners ctx spec graph = bindingSkeletonOwnersWithObligations ctx spec graph (bindingObligations spec)

bindingSkeletonOwnersForService :: Context -> CheckedService -> TypeGraph -> [(ScaffoldModule, [Name])]
bindingSkeletonOwnersForService ctx service graph =
  bindingSkeletonOwnersWithObligations ctx (checkedSpec service) graph (bindingObligationsForService service)

bindingSkeletonOwnersWithObligations :: Context -> Spec -> TypeGraph -> Either errors [BindingObligation] -> [(ScaffoldModule, [Name])]
bindingSkeletonOwnersWithObligations ctx spec graph obligationResult = case obligationResult of
  Left _ -> []
  Right obligations ->
    [ (emitBindingSkeleton ctx spec graph owner entries, nub (map (.mappedName) entries))
    | (owner, entries) <- Map.toAscList (Map.fromListWith (<>) [((.moduleName) obligation, [obligation]) | obligation <- obligations])
    ]

emitBindingSkeleton :: Context -> Spec -> TypeGraph -> Text -> [BindingObligation] -> ScaffoldModule
emitBindingSkeleton ctx spec graph owner obligations =
  ScaffoldModule
    { path = T.unpack (T.replace "." "/" owner <> ".hs"),
      text =
        nl $
          [ "{-# LANGUAGE DataKinds #-}",
            "{-# LANGUAGE LambdaCase #-}",
            "",
            "-- This is a HAND-OWNED consumer binding skeleton. keiro-dsl creates it once",
            "-- and never overwrites it. Fill each HOLE and run the generated harness.",
            "module " <> owner <> " ("
          ]
            <> exportLines
            <> [") where", ""]
            <> importLines
            <> [""]
            <> intercalateBlank (map renderObligation obligations),
      kind = HoleStub,
      origin = "consumer binding skeleton " <> owner
    }
  where
    exportLines =
      [ (if index == (0 :: Int) then "    " else "  , ") <> (.symbol) obligation
      | (index, obligation) <- zip [0 ..] obligations
      ]
    importPlan = bindingSkeletonImportPlan ctx spec graph owner obligations
    importLines =
      sort . nub $
        map ("import " <>) staticImports
          <> T.lines (renderPlannedImports importPlan)
    staticImports =
      sort . nub $
        [ "Keiro.Codec.Structural (FixtureCases, StructuralBinding (..))"
        | any (\obligation -> (.category) obligation == "structural" && (.kind) obligation `elem` [BindingValue, FixtureValue]) obligations
        ]
          <> [ "Keiro.Codec.Nominal (NominalBinding (..), NominalFixtureCases)"
             | any (\obligation -> "nominal-" `T.isPrefixOf` obligation.category) obligations
             ]
          <> [ "Data.KindID (KindID)"
             | obligation <- obligations,
               Just (nominal, _) <- [nominalFor obligation],
               IdRepresentation {} <- [(.representation) nominal]
             ]
          <> [ "Data.Text (Text)"
             | obligation <- obligations,
               Just (nominal, _) <- [nominalFor obligation],
               ScalarRepresentation NominalText <- [(.representation) nominal]
             ]
          <> [ "Data.Time (UTCTime)"
             | obligation <- obligations,
               Just (nominal, _) <- [nominalFor obligation],
               ScalarRepresentation NominalTime <- [(.representation) nominal]
             ]
          <> [ "Numeric.Natural (Natural)"
             | obligation <- obligations,
               Just (nominal, _) <- [nominalFor obligation],
               ScalarRepresentation NominalNatural <- [(.representation) nominal]
             ]
    liftFor obligation = case Map.lookup (MappedKey obligation.mappedName) graph.declarations of
      Just (ResolvedStructural declaration _) -> (declaration.haskell,) <$> declaration.writeLift
      Just (ResolvedOpaque declaration) -> (declaration.haskell,) <$> declaration.writeLift
      Nothing -> Nothing
    renderLiftObligation obligation = case liftFor obligation of
      Just (source, lift) ->
        [ "-- HOLE: supply a pure total versioned write-lift and finite labelled cases.",
          renderLiftSignature importPlan source lift obligation,
          obligation.symbol <> " = error " <> tshow ("HOLE: fill " <> obligation.mappedName <> " " <> obligation.symbol)
        ]
      Nothing -> error "checked lift obligation has no declaration"
    renderObligation obligation
      | obligation.kind `elem` [WriteLiftFunction, WriteLiftCases] = renderLiftObligation obligation
      | otherwise = renderOrdinaryObligation obligation
    renderOrdinaryObligation obligation = case structuralFor obligation of
      Nothing -> case nominalFor obligation of
        Just (nominal, binding) -> renderNominalObligation nominal binding obligation
        Nothing -> ["-- HOLE: declaration disappeared before skeleton rendering"]
      Just (declaration, shape) -> case (.kind) obligation of
        WriteLiftFunction -> renderLiftObligation obligation
        WriteLiftCases -> renderLiftObligation obligation
        BindingValue -> renderBinding importPlan ctx declaration shape obligation
        FixtureValue ->
          [ "-- HOLE: provide deterministic labelled conformance fixtures for " <> (.name) declaration,
            renderStructuralObligationSignature importPlan declaration obligation,
            (.symbol) obligation <> " = error " <> tshow ("HOLE: fill " <> (.name) declaration <> " fixtures")
          ]
        InitialValue ->
          [ "-- HOLE: provide the initial register value for " <> (.name) declaration,
            renderStructuralObligationSignature importPlan declaration obligation,
            (.symbol) obligation <> " = error " <> tshow ("HOLE: fill " <> (.name) declaration <> " initial value")
          ]
    structuralFor obligation = case Map.lookup (MappedKey ((.mappedName) obligation)) ((.declarations) graph) of
      Just (ResolvedStructural declaration shape) -> Just (declaration, shape)
      _ -> Nothing
    nominalFor obligation = do
      registry <- either (const Nothing) Just (resolveNominalTypes spec)
      nominal <- lookupNominalType ((.mappedName) obligation) registry
      binding <- case (.ownership) nominal of
        ConsumerNominal value -> Just value
        GeneratedNominal -> Nothing
      pure (nominal, binding)
    renderNominalObligation nominal binding obligation = case (.kind) obligation of
      WriteLiftFunction -> error "mapped lift on nominal obligation"
      WriteLiftCases -> error "mapped lift on nominal obligation"
      BindingValue ->
        [ "-- HOLE: complete both total directions; the generated codec remains wire authority.",
          renderNominalObligationSignature importPlan ctx nominal binding obligation,
          (.symbol) obligation <> " =",
          "  NominalBinding",
          "    { nominalToRepresentation = \\_domainValue -> error " <> tshow ("HOLE: fill " <> (.name) nominal <> " nominalToRepresentation"),
          "    , nominalFromRepresentation = \\_representationValue -> error " <> tshow ("HOLE: fill " <> (.name) nominal <> " nominalFromRepresentation"),
          "    }"
        ]
      FixtureValue ->
        [ "-- HOLE: provide deterministic labelled expected-wire fixtures for " <> (.name) nominal,
          renderNominalObligationSignature importPlan ctx nominal binding obligation,
          (.symbol) obligation <> " = error " <> tshow ("HOLE: fill " <> (.name) nominal <> " fixtures")
        ]
      InitialValue ->
        [ "-- HOLE: provide the initial register value for " <> (.name) nominal,
          renderNominalObligationSignature importPlan ctx nominal binding obligation,
          (.symbol) obligation <> " = error " <> tshow ("HOLE: fill " <> (.name) nominal <> " initial value")
        ]
    intercalateBlank [] = []
    intercalateBlank (section : rest) = section <> concatMap ("" :) rest

liftScalarReference :: LiftSource -> Maybe HaskellReference
liftScalarReference = \case
  LiftText -> Just (HaskellReference "Data.Text" "Text" TypeNamespace PreferUnqualified)
  LiftTime -> Just (HaskellReference "Data.Time" "UTCTime" TypeNamespace PreferUnqualified)
  LiftNatural -> Just (HaskellReference "Numeric.Natural" "Natural" TypeNamespace PreferUnqualified)
  LiftInt -> Nothing
  LiftInteger -> Nothing
  LiftBool -> Nothing

liftSignatureReferences :: BindingObligationKind -> MappedWriteLift -> [HaskellReference]
liftSignatureReferences kind lift =
  maybe [] pure (liftScalarReference lift.source)
    <> [HaskellReference "Data.Text" "Text" TypeNamespace PreferUnqualified | kind == WriteLiftCases]
    <> [HaskellReference "Data.List.NonEmpty" "NonEmpty" TypeNamespace PreferUnqualified | kind == WriteLiftCases]

renderLiftSignature :: HaskellImportPlan -> HaskellSource -> MappedWriteLift -> BindingObligation -> Text
renderLiftSignature importPlan source lift obligation = obligation.symbol <> " :: " <> signature
  where
    target = renderReferenceOrDie importPlan (haskellTypeReference source)
    scalar = maybe (liftSourceName lift.source) (renderReferenceOrDie importPlan) (liftScalarReference lift.source)
    textType = renderReferenceOrDie importPlan (HaskellReference "Data.Text" "Text" TypeNamespace PreferUnqualified)
    nonEmpty = renderReferenceOrDie importPlan (HaskellReference "Data.List.NonEmpty" "NonEmpty" TypeNamespace PreferUnqualified)
    signature = case obligation.kind of
      WriteLiftFunction -> scalar <> " -> " <> target
      WriteLiftCases -> nonEmpty <> " (" <> textType <> ", " <> scalar <> ", " <> target <> ")"
      BindingValue -> error "binding obligation is not a lift"
      FixtureValue -> error "fixture obligation is not a lift"
      InitialValue -> error "initial obligation is not a lift"

renderBinding :: HaskellImportPlan -> Context -> StructuralDecl -> ResolvedMappedShape -> BindingObligation -> [Text]
renderBinding importPlan ctx declaration shape obligation =
  [ "-- HOLE: complete both total directions; wire policy remains in the generated codec.",
    (.symbol) obligation <> " :: StructuralBinding " <> domainType <> " " <> shapeType,
    (.symbol) obligation <> " =",
    "  StructuralBinding",
    "    { bindingToShape = \\case"
  ]
    <> indentCases (bindingCases True)
    <> ["    , bindingFromShape = \\case"]
    <> indentCases (bindingCases False)
    <> ["    }"]
  where
    domainType = renderReferenceOrDie importPlan (haskellTypeReference ((.haskell) declaration))
    shapeModuleName = structuralShapeModule ctx ((.name) declaration)
    shapeType = renderReferenceOrDie importPlan (qualifiedTypeReference shapeModuleName ((.name) declaration <> "Shape"))
    domainCtor constructor = renderReferenceOrDie importPlan (constructorReference ((.moduleName) ((.haskell) declaration)) constructor)
    shapeCtor constructor = renderReferenceOrDie importPlan (constructorReference shapeModuleName constructor)
    indentCases = map ("      " <>)
    bindingCases toShapeDirection =
      foldMappedShape
        MappedShapeAlgebra
          { onRecord = \constructor _ fields -> [recordCase toShapeDirection constructor fields],
            onEnum = \entries -> map (enumCase toShapeDirection . (.ctor)) entries,
            onUnion = \_ arms -> map (unionCase toShapeDirection) arms,
            onBare = \_ -> [bareCase toShapeDirection],
            onRefined = const [bareCase toShapeDirection]
          }
        shape
    bareCase toShapeDirection =
      variable <> " -> " <> holeFor toShapeDirection "value"
      where
        variable = if toShapeDirection then "_domainValue" else "_shapeValue"
    recordCase toShapeDirection constructor fields =
      sourceCtor
        <> arguments variables
        <> " -> "
        <> targetCtor
        <> arguments (map (holeFor toShapeDirection . (.haskell)) fields)
      where
        variables = map (("_" <>) . (<> "Value") . (.haskell)) fields
        sourceCtor = if toShapeDirection then domainCtor constructor else shapeCtor constructor
        targetCtor = if toShapeDirection then shapeCtor constructor else domainCtor constructor
    enumCase toShapeDirection constructor =
      sourceCtor <> " -> " <> holeFor toShapeDirection constructor
      where
        sourceCtor = if toShapeDirection then domainCtor constructor else shapeCtor constructor
    unionCase toShapeDirection arm =
      sourceCtor
        <> maybe "" (const " _payloadValue") ((.payload) arm)
        <> " -> "
        <> case (.payload) arm of
          Nothing -> holeFor toShapeDirection ((.ctor) arm)
          Just _ -> targetCtor <> " " <> holeFor toShapeDirection ((.ctor) arm <> ".payload")
      where
        sourceCtor = if toShapeDirection then domainCtor ((.ctor) arm) else shapeCtor ((.ctor) arm)
        targetCtor = if toShapeDirection then shapeCtor ((.ctor) arm) else domainCtor ((.ctor) arm)
    arguments [] = ""
    arguments values = " " <> T.unwords values
    holeFor toShapeDirection name =
      "(error "
        <> tshow
          ( "HOLE: fill "
              <> (.name) declaration
              <> (if toShapeDirection then " bindingToShape." else " bindingFromShape.")
              <> name
          )
        <> ")"

bindingSkeletonImportPlan :: Context -> Spec -> TypeGraph -> Text -> [BindingObligation] -> HaskellImportPlan
bindingSkeletonImportPlan ctx spec graph owner obligations =
  planImportsOrDie owner (Set.fromList (map (.symbol) obligations) <> if any ((`elem` [WriteLiftFunction, WriteLiftCases]) . (.kind)) obligations then Set.fromList ["Bool", "Int", "Integer"] else Set.empty) (Set.fromList (concatMap (\obligation -> obligationReferences obligation <> liftReferences obligation) obligations))
  where
    liftReferences obligation
      | obligation.kind `elem` [WriteLiftFunction, WriteLiftCases] = case Map.lookup (MappedKey obligation.mappedName) graph.declarations of
          Just (ResolvedStructural declaration _) -> maybe [] (liftSignatureReferences obligation.kind) declaration.writeLift
          Just (ResolvedOpaque declaration) -> maybe [] (liftSignatureReferences obligation.kind) declaration.writeLift
          Nothing -> []
      | otherwise = []
    obligationReferences obligation = case Map.lookup (MappedKey ((.mappedName) obligation)) ((.declarations) graph) of
      Just (ResolvedStructural declaration shape) ->
        haskellTypeReference ((.haskell) declaration)
          : [ qualifiedTypeReference shapeModuleName ((.name) declaration <> "Shape")
            | (.kind) obligation == BindingValue
            ]
            <> [ reference
               | (.kind) obligation == BindingValue,
                 constructor <- structuralConstructorNames shape,
                 reference <-
                   [ constructorReference ((.moduleName) ((.haskell) declaration)) constructor,
                     constructorReference shapeModuleName constructor
                   ]
               ]
        where
          shapeModuleName = structuralShapeModule ctx ((.name) declaration)
      Just (ResolvedOpaque declaration) -> [haskellTypeReference declaration.haskell]
      _ -> case nominalForName ((.mappedName) obligation) of
        Just (nominal, binding) ->
          haskellTypeReference ((.haskell) binding)
            : [ qualifiedTypeReference
                  (nominalRepresentationModule ctx ((.name) nominal))
                  ((.name) nominal <> "Representation")
              | (.kind) obligation == BindingValue,
                EnumRepresentation {} <- [(.representation) nominal]
              ]
        Nothing -> []
    nominalForName name = do
      registry <- either (const Nothing) Just (resolveNominalTypes spec)
      nominal <- lookupNominalType name registry
      binding <- case (.ownership) nominal of
        ConsumerNominal value -> Just value
        GeneratedNominal -> Nothing
      pure (nominal, binding)

structuralConstructorNames :: ResolvedMappedShape -> [Text]
structuralConstructorNames =
  foldMappedShape
    MappedShapeAlgebra
      { onRecord = \constructor _ _ -> [constructor],
        onEnum = map (.ctor),
        onUnion = \_ -> map (.ctor),
        onBare = const [],
        onRefined = const []
      }

structuralShapeReferences :: Context -> StructuralDecl -> ResolvedMappedShape -> [HaskellReference]
structuralShapeReferences ctx declaration shape =
  qualifiedTypeReference moduleName ((.name) declaration <> "Shape")
    : [constructorReference moduleName constructor | constructor <- structuralConstructorNames shape]
      <> [ HaskellReference moduleName selector ValueNamespace RequireQualified
         | selector <- structuralSelectorNames shape
         ]
  where
    moduleName = structuralShapeModule ctx ((.name) declaration)

structuralSelectorNames :: ResolvedMappedShape -> [Text]
structuralSelectorNames =
  foldMappedShape
    MappedShapeAlgebra
      { onRecord = \_ _ -> map (.haskell),
        onEnum = const [],
        onUnion = \_ _ -> [],
        onBare = const [],
        onRefined = const []
      }

nominalRepresentationEncoderReference :: Context -> ResolvedNominalType -> HaskellReference
nominalRepresentationEncoderReference ctx nominal =
  HaskellReference
    (nominalRepresentationModule ctx name)
    (lowerFirst name <> "RepresentationText")
    ValueNamespace
    RequireQualified
  where
    name = (.name) nominal

nominalRepresentationConstructorReference :: Context -> ResolvedNominalType -> Text -> HaskellReference
nominalRepresentationConstructorReference ctx nominal constructor =
  HaskellReference
    (nominalRepresentationModule ctx ((.name) nominal))
    constructor
    ConstructorNamespace
    RequireQualified

renderStructuralObligationSignature :: HaskellImportPlan -> StructuralDecl -> BindingObligation -> Text
renderStructuralObligationSignature importPlan declaration obligation =
  (.symbol) obligation
    <> " :: "
    <> case (.kind) obligation of
      BindingValue -> error "structural binding signatures are rendered with renderBinding"
      FixtureValue -> "FixtureCases " <> domainType
      WriteLiftFunction -> error "lift signatures use renderLiftSignature"
      WriteLiftCases -> error "lift signatures use renderLiftSignature"
      InitialValue -> domainType
  where
    domainType = renderReferenceOrDie importPlan (haskellTypeReference ((.haskell) declaration))

renderNominalObligationSignature :: HaskellImportPlan -> Context -> ResolvedNominalType -> ConsumerNominalBinding -> BindingObligation -> Text
renderNominalObligationSignature importPlan ctx nominal binding obligation =
  (.symbol) obligation
    <> " :: "
    <> case (.kind) obligation of
      BindingValue -> "NominalBinding " <> domainType <> " " <> representationType
      FixtureValue -> "NominalFixtureCases " <> domainType
      WriteLiftFunction -> error "lift signatures use renderLiftSignature"
      WriteLiftCases -> error "lift signatures use renderLiftSignature"
      InitialValue -> domainType
  where
    domainType = renderReferenceOrDie importPlan (haskellTypeReference ((.haskell) binding))
    representationType = case (.representation) nominal of
      IdRepresentation prefix _ -> "(KindID " <> tshow prefix <> ")"
      EnumRepresentation {} ->
        renderReferenceOrDie
          importPlan
          ( qualifiedTypeReference
              (nominalRepresentationModule ctx ((.name) nominal))
              ((.name) nominal <> "Representation")
          )
      ScalarRepresentation NominalText -> "Text"
      ScalarRepresentation NominalInt -> "Int"
      ScalarRepresentation NominalNatural -> "Natural"
      ScalarRepresentation NominalBool -> "Bool"
      ScalarRepresentation NominalTime -> "UTCTime"

qualifiedTypeReference :: Text -> Text -> HaskellReference
qualifiedTypeReference moduleName typeName =
  HaskellReference moduleName typeName TypeNamespace RequireQualified

constructorReference :: Text -> Text -> HaskellReference
constructorReference moduleName constructor =
  HaskellReference moduleName constructor ConstructorNamespace RequireQualified

shapeModule :: Context -> TypeGraph -> (StructuralDecl, ResolvedMappedShape) -> ScaffoldModule
shapeModule ctx graph (declaration, shape) =
  ScaffoldModule
    { path = T.unpack (T.replace "." "/" (structuralShapeModule ctx ((.name) declaration)) <> ".hs"),
      text = emitShape ctx graph declaration shape,
      kind = Generated,
      origin = nodeOrigin "mapped structural" ((.name) declaration) ((.loc) declaration)
    }

structuralPrefix :: Context -> Text
structuralPrefix ctx = case (.placement) ctx of
  GeneratedPrefix -> rootPrefix ctx <> "Generated." <> ctxPascalOf ctx <> ".Structural"
  CollocatedLeaf -> rootPrefix ctx <> ctxPascalOf ctx <> ".Generated.Structural"

structuralNominalLeavesModule :: Context -> Text
structuralNominalLeavesModule ctx = structuralPrefix ctx <> ".NominalLeaves"

nominalLeafCodecImport :: Context -> Set.Set Name -> Text
nominalLeafCodecImport ctx names =
  "import "
    <> structuralNominalLeavesModule ctx
    <> " ("
    <> T.intercalate
      ", "
      [ functionName <> name <> "Leaf"
      | name <- Set.toAscList names,
        functionName <- ["encode", "parse"]
      ]
    <> ")"

nominalLeafKeyCodecImport :: Context -> Set.Set Name -> Text
nominalLeafKeyCodecImport ctx names =
  "import "
    <> structuralNominalLeavesModule ctx
    <> " ("
    <> T.intercalate
      ", "
      [ functionName <> name <> "LeafKey"
      | name <- Set.toAscList names,
        functionName <- ["parse", "render"]
      ]
    <> ")"

structuralShapeModule :: Context -> Name -> Text
structuralShapeModule ctx name = structuralPrefix ctx <> ".Shape." <> name

nominalRepresentationModule :: Context -> Name -> Text
nominalRepresentationModule ctx name = case (.placement) ctx of
  GeneratedPrefix -> rootPrefix ctx <> "Generated." <> ctxPascalOf ctx <> ".Nominal.Shape." <> name
  CollocatedLeaf -> rootPrefix ctx <> ctxPascalOf ctx <> ".Nominal.Shape." <> name <> ".Generated"

-- | Emit the one generated nominal authority for the complete context. The
-- empty declaration attribution is intentional: in a workspace this module is
-- context-level even when all declarations currently happen to live in one
-- member, so moving that member cannot move Haskell type ownership.
generatedNominalOwners :: Context -> CheckedService -> [(ScaffoldModule, [Name])]
generatedNominalOwners ctx service = case planNominalGenerationForService ctx service of
  Left _ -> []
  Right [] -> []
  Right owners ->
    [ ( ScaffoldModule
          { path = T.unpack (T.replace "." "/" (generatedNominalModule ctx) <> ".hs"),
            text = emitGeneratedNominals languageContract ctx owners,
            kind = Generated,
            origin = "context " <> (.context) spec <> " generated nominal declarations"
          },
        []
      )
    ]
      <> [ ( ScaffoldModule
               { path = T.unpack (T.replace "." "/" (generatedNominalInternalModule ctx) <> ".hs"),
                 text = emitGeneratedNominalInternals ctx enforcingIds,
                 kind = Generated,
                 origin = "context " <> (.context) spec <> " generated nominal ID internals"
               },
             []
           )
         | not (null enforcingIds)
         ]
    where
      enforcingIds =
        [ (nominal, contract)
        | owner <- owners,
          let nominal = (.declaration) owner,
          IdRepresentation prefix admission <- [(.representation) nominal],
          Just contract <- [idDomainContractForAdmission languageContract admission prefix]
        ]
  where
    spec = checkedSpec service
    languageContract = checkedLanguageContract service

-- | One context-level admission authority for every nominal leaf used by a
-- structural codec, a direct workqueue codec, or a declared-ID contract field. Read-model query aliases need
-- only the domain type import and therefore do not cause this JSON helper to be
-- emitted on their own.
structuralNominalLeafOwners :: Context -> CheckedService -> TypeGraph -> [(ScaffoldModule, [Name])]
structuralNominalLeafOwners ctx service graph =
  [ ( ScaffoldModule
        { path = T.unpack (T.replace "." "/" moduleName <> ".hs"),
          text = emitStructuralNominalLeaves ctx keyedNames leaves,
          kind = Generated,
          origin = "context " <> (.context) spec <> " structural nominal leaves"
        },
      []
    )
  | not (null leaves)
  ]
  where
    spec = checkedSpec service
    moduleName = structuralNominalLeavesModule ctx
    structuralNames = Set.unions (Map.elems ((.nominalReachability) graph))
    queueNames =
      Set.fromList
        [ (.nominal) site
        | site <- (.nominalRootSites) graph,
          RootWorkqueueField {} <- [(.root) site]
        ]
    contractNames =
      Set.fromList
        [ (.nominal) site
        | site <- (.nominalRootSites) graph,
          RootContractField {} <- [(.root) site]
        ]
    leaves =
      [ leaf
      | name <- Set.toAscList (structuralNames <> queueNames <> contractNames),
        Just leaf <- [Map.lookup name ((.nominalLeaves) graph)]
      ]
    keyedNames =
      Set.unions
        [ keyedMapNominalNames expression
        | ResolvedStructural _ shape <- Map.elems ((.declarations) graph),
          expression <- shapeExpressions shape
        ]
    shapeExpressions (RRecord _ _ fields) = map (.valueType) fields
    shapeExpressions (RUnion _ arms) = [payload | arm <- arms, payload <- maybe [] pure ((.payload) arm)]
    shapeExpressions REnum {} = []
    shapeExpressions (RBare expression) = [expression]
    shapeExpressions RRefined {} = []

emitStructuralNominalLeaves :: Context -> Set.Set Name -> [NominalLeaf] -> Text
emitStructuralNominalLeaves ctx keyedNames leaves =
  nl $
    renderGeneratedLanguagePragmas []
      <> [ generatedBanner,
           "module " <> moduleName <> " where",
           ""
         ]
      <> imports
      <> ["", T.intercalate "\n\n" (map emitLeaf leaves)]
  where
    moduleName = structuralNominalLeavesModule ctx
    importPlan =
      planImportsOrDie
        moduleName
        ( Set.fromList
            [ functionName <> name <> "Leaf"
            | leaf <- leaves,
              name <- [(.name) leaf],
              functionName <- ["encode", "parse"]
            ]
            <> Set.fromList
              [ functionName <> (.name) leaf <> "LeafKey"
              | leaf <- leaves,
                Set.member ((.name) leaf) keyedNames,
                NominalIdLeaf {} <- [(.kind) leaf],
                functionName <- ["parse", "render"]
              ]
        )
        (Set.fromList (concatMap leafReferences leaves))
    imports =
      [ "import Data.Aeson (" <> T.intercalate ", " aesonImports <> ")",
        "import Data.Aeson.Types (Parser)"
      ]
        <> ["import Data.KindID qualified as KindID" | any isConsumerId leaves]
        <> ["import Data.Text (Text)" | not (Set.null keyedNames)]
        <> ["import Data.Text qualified as T" | any isGeneratedId leaves]
        <> ["import Keiro.Codec.IdDomain (" <> T.intercalate ", " consumerIdImports <> ")" | not (null consumerIdImports)]
        <> ["import Keiro.Codec.Nominal (nominalFromRepresentation, nominalToRepresentation)" | any isConsumer leaves]
        <> T.lines (renderPlannedImports importPlan)
    aesonImports =
      ["Value (..)"]
        <> (if any isConsumerScalar leaves then ["parseJSON", "toJSON"] else [])
        <> ["withText" | any (\leaf -> isId leaf || isEnum leaf) leaves]
    leafReferences leaf =
      nominalLeafTypeReference ctx leaf
        : case ((.kind) leaf, (.ownership) leaf) of
          (NominalIdLeaf _ _, GeneratedLeaf) ->
            [ generatedNominalValueReference ("parse" <> (.name) leaf),
              generatedNominalValueReference (lowerFirst ((.name) leaf) <> "Text")
            ]
          (NominalEnumLeaf constructors, GeneratedLeaf) ->
            generatedNominalValueReference (lowerFirst ((.name) leaf) <> "Text")
              : [generatedNominalConstructorReference constructor | (constructor, _) <- NE.toList constructors]
          (NominalEnumLeaf constructors, ConsumerLeaf binding) ->
            qualifiedValueReference ((.binding) binding)
              : nominalRepresentationEncoderReference ctx (resolvedNominalFromLeaf leaf)
              : [ nominalRepresentationConstructorReference ctx (resolvedNominalFromLeaf leaf) constructor
                | (constructor, _) <- NE.toList constructors
                ]
          (_, ConsumerLeaf binding) -> [qualifiedValueReference ((.binding) binding)]
          (NominalScalarLeaf {}, GeneratedLeaf) -> error "generated nominal scalar reached structural leaf emission"
    generatedNominalValueReference occurrence =
      HaskellReference (generatedNominalModule ctx) occurrence ValueNamespace RequireQualified
    generatedNominalConstructorReference occurrence =
      HaskellReference (generatedNominalModule ctx) occurrence ConstructorNamespace RequireQualified
    emitLeaf leaf = case ((.kind) leaf, (.ownership) leaf) of
      (NominalIdLeaf _ _, GeneratedLeaf) -> emitGeneratedId leaf
      (NominalIdLeaf prefix admission, ConsumerLeaf binding) -> emitConsumerId leaf prefix admission binding
      (NominalEnumLeaf constructors, GeneratedLeaf) -> emitGeneratedEnum leaf constructors
      (NominalEnumLeaf constructors, ConsumerLeaf binding) -> emitConsumerEnum leaf constructors binding
      (NominalScalarLeaf _, ConsumerLeaf binding) -> emitConsumerScalar leaf binding
      (NominalScalarLeaf {}, GeneratedLeaf) -> error "generated nominal scalar reached structural leaf emission"
    emitGeneratedId leaf =
      nl
        ( [ encodeName leaf <> " :: " <> leafType leaf <> " -> Value",
            encodeName leaf <> " = String . " <> generatedText leaf,
            "{-# NOINLINE " <> encodeName leaf <> " #-}",
            "",
            parseName leaf <> " :: Value -> Parser " <> leafType leaf,
            parseName leaf <> " = withText " <> tshow ((.name) leaf) <> " (either (fail . T.unpack) pure . " <> generatedParser leaf <> ")",
            "{-# NOINLINE " <> parseName leaf <> " #-}"
          ]
            <> if Set.member ((.name) leaf) keyedNames
              then
                [ "",
                  renderKeyName leaf <> " :: " <> leafType leaf <> " -> Text",
                  renderKeyName leaf <> " = " <> generatedText leaf,
                  "{-# NOINLINE " <> renderKeyName leaf <> " #-}",
                  "",
                  parseKeyName leaf <> " :: Text -> Parser " <> leafType leaf,
                  parseKeyName leaf <> " = either (fail . T.unpack) pure . " <> generatedParser leaf,
                  "{-# NOINLINE " <> parseKeyName leaf <> " #-}"
                ]
              else []
        )
    emitConsumerId leaf prefix admission binding =
      nl
        ( [ encodeName leaf <> " :: " <> leafType leaf <> " -> Value",
            encodeName leaf <> " = String . KindID.toText . nominalToRepresentation " <> bindingValue binding,
            "{-# NOINLINE " <> encodeName leaf <> " #-}",
            "",
            parseName leaf <> " :: Value -> Parser " <> leafType leaf,
            parseName leaf <> " = withText " <> tshow ((.name) leaf) <> " $ \\input ->",
            "  case " <> parseKindIdTextCall admission prefix "input" <> " of",
            "    Left reason -> fail (show reason)",
            "    Right representation -> pure (nominalFromRepresentation " <> bindingValue binding <> " representation)",
            "{-# NOINLINE " <> parseName leaf <> " #-}"
          ]
            <> if Set.member ((.name) leaf) keyedNames
              then
                [ "",
                  renderKeyName leaf <> " :: " <> leafType leaf <> " -> Text",
                  renderKeyName leaf <> " = KindID.toText . nominalToRepresentation " <> bindingValue binding,
                  "{-# NOINLINE " <> renderKeyName leaf <> " #-}",
                  "",
                  parseKeyName leaf <> " :: Text -> Parser " <> leafType leaf,
                  parseKeyName leaf <> " input = case " <> parseKindIdTextCall admission prefix "input" <> " of",
                  "  Left reason -> fail (show reason)",
                  "  Right representation -> pure (nominalFromRepresentation " <> bindingValue binding <> " representation)",
                  "{-# NOINLINE " <> parseKeyName leaf <> " #-}"
                ]
              else []
        )
    emitGeneratedEnum leaf constructors =
      nl $
        [ encodeName leaf <> " :: " <> leafType leaf <> " -> Value",
          encodeName leaf <> " = String . " <> generatedText leaf,
          "{-# NOINLINE " <> encodeName leaf <> " #-}",
          "",
          parseName leaf <> " :: Value -> Parser " <> leafType leaf,
          parseName leaf <> " = withText " <> tshow ((.name) leaf) <> " $ \\input -> case input of"
        ]
          <> ["  " <> tshow wire <> " -> pure " <> generatedConstructor constructor | (constructor, wire) <- NE.toList constructors]
          <> [ "  unknown -> " <> renderUnknownFailure ((.name) leaf <> " wire value") "unknown" (map snd (NE.toList constructors)),
               "{-# NOINLINE " <> parseName leaf <> " #-}"
             ]
    emitConsumerEnum leaf constructors binding =
      nl $
        [ encodeName leaf <> " :: " <> leafType leaf <> " -> Value",
          encodeName leaf <> " = String . " <> representationEncoder leaf <> " . nominalToRepresentation " <> bindingValue binding,
          "{-# NOINLINE " <> encodeName leaf <> " #-}",
          "",
          parseName leaf <> " :: Value -> Parser " <> leafType leaf,
          parseName leaf <> " = withText " <> tshow ((.name) leaf) <> " $ \\input -> case input of"
        ]
          <> [ "  "
                 <> tshow wire
                 <> " -> pure (nominalFromRepresentation "
                 <> bindingValue binding
                 <> " "
                 <> representationConstructor leaf constructor
                 <> ")"
             | (constructor, wire) <- NE.toList constructors
             ]
          <> [ "  unknown -> " <> renderUnknownFailure ((.name) leaf <> " wire value") "unknown" (map snd (NE.toList constructors)),
               "{-# NOINLINE " <> parseName leaf <> " #-}"
             ]
    emitConsumerScalar leaf binding =
      nl
        [ encodeName leaf <> " :: " <> leafType leaf <> " -> Value",
          encodeName leaf <> " = toJSON . nominalToRepresentation " <> bindingValue binding,
          "{-# NOINLINE " <> encodeName leaf <> " #-}",
          "",
          parseName leaf <> " :: Value -> Parser " <> leafType leaf,
          parseName leaf <> " value = nominalFromRepresentation " <> bindingValue binding <> " <$> parseJSON value",
          "{-# NOINLINE " <> parseName leaf <> " #-}"
        ]
    leafType = renderReferenceOrDie importPlan . nominalLeafTypeReference ctx
    generatedParser leaf = renderReferenceOrDie importPlan (generatedNominalValueReference ("parse" <> (.name) leaf))
    generatedText leaf = renderReferenceOrDie importPlan (generatedNominalValueReference (lowerFirst ((.name) leaf) <> "Text"))
    generatedConstructor = renderReferenceOrDie importPlan . generatedNominalConstructorReference
    representationEncoder = renderReferenceOrDie importPlan . nominalRepresentationEncoderReference ctx . resolvedNominalFromLeaf
    representationConstructor leaf = renderReferenceOrDie importPlan . nominalRepresentationConstructorReference ctx (resolvedNominalFromLeaf leaf)
    bindingValue = renderReferenceOrDie importPlan . qualifiedValueReference . (.binding)
    encodeName leaf = "encode" <> (.name) leaf <> "Leaf"
    parseName leaf = "parse" <> (.name) leaf <> "Leaf"
    renderKeyName leaf = "render" <> (.name) leaf <> "LeafKey"
    parseKeyName leaf = "parse" <> (.name) leaf <> "LeafKey"
    isConsumer leaf = case (.ownership) leaf of ConsumerLeaf {} -> True; GeneratedLeaf -> False
    isGeneratedId leaf = case ((.kind) leaf, (.ownership) leaf) of (NominalIdLeaf {}, GeneratedLeaf) -> True; _ -> False
    isConsumerId leaf = case ((.kind) leaf, (.ownership) leaf) of (NominalIdLeaf {}, ConsumerLeaf {}) -> True; _ -> False
    isConsumerScalar leaf = case ((.kind) leaf, (.ownership) leaf) of (NominalScalarLeaf {}, ConsumerLeaf {}) -> True; _ -> False
    isId leaf = case (.kind) leaf of NominalIdLeaf {} -> True; NominalEnumLeaf {} -> False; NominalScalarLeaf {} -> False
    isEnum leaf = case (.kind) leaf of NominalEnumLeaf {} -> True; NominalIdLeaf {} -> False; NominalScalarLeaf {} -> False
    consumerIdAdmissions = [admission | NominalLeaf {kind = NominalIdLeaf _ admission, ownership = ConsumerLeaf {}} <- leaves]
    consumerIdImports = idDomainParserImports consumerIdAdmissions

generatedNominalInternalModule :: Context -> Text
generatedNominalInternalModule ctx = generatedNominalModule ctx <> ".Internal"

emitGeneratedNominals :: EffectiveLanguageContract -> Context -> [NominalGenerationOwner] -> Text
emitGeneratedNominals languageContract ctx owners =
  nl
    ( renderGeneratedLanguagePragmas localExtensions
        <> [ generatedBanner,
             moduleHeader,
             ""
           ]
        <> baseImports
        <> internalImports
        <> equalityImports
        <> if T.null declarations then [] else ["", declarations]
    )
  where
    usesEquality = any (.equalityUsed) owners
    exactEqualityOwners = [owner | owner <- owners, (.equalityUsed) owner, exactOwner ((.declaration) owner)]
    inexactEqualityOwners = [owner | owner <- owners, (.equalityUsed) owner, not (exactOwner ((.declaration) owner))]
    usesExactEquality = not (null exactEqualityOwners)
    usesInexactEquality = not (null inexactEqualityOwners)
    legacyNominals =
      [ nominal
      | owner <- owners,
        let nominal = (.declaration) owner,
        case (.representation) nominal of
          IdRepresentation prefix _ -> not (isJust (idDomainContractFor languageContract prefix))
          EnumRepresentation {} -> True
          ScalarRepresentation {} -> False
      ]
    hasExactEnum = any (\owner -> case (.representation) ((.declaration) owner) of EnumRepresentation {} -> True; _ -> False) exactEqualityOwners
    hasExactEnforcedId = any (\owner -> case (.representation) ((.declaration) owner) of IdRepresentation prefix _ -> isJust (idDomainContractFor languageContract prefix); _ -> False) exactEqualityOwners
    equalityIdDomainImports =
      ["idDomainTextPattern"]
        <> idDomainConstructorImports
          [ admission
          | owner <- exactEqualityOwners,
            IdRepresentation prefix admission <- [(.representation) ((.declaration) owner)],
            isJust (idDomainContractFor languageContract prefix)
          ]
    enforcingIds =
      [ nominal
      | owner <- owners,
        let nominal = (.declaration) owner,
        IdRepresentation prefix _ <- [(.representation) nominal],
        Just _ <- [idDomainContractFor languageContract prefix]
      ]
    moduleHeader
      | null enforcingIds = "module " <> generatedNominalModule ctx <> " where"
      | otherwise =
          nl
            [ "module " <> generatedNominalModule ctx,
              "  ( " <> T.intercalate "\n  , " (concatMap ownerExports owners),
              "  ) where"
            ]
    ownerExports owner =
      baseExports <> equalityExports
      where
        nominal = (.declaration) owner
        name = (.name) nominal
        baseExports = case (.representation) nominal of
          IdRepresentation prefix _
            | Just _ <- idDomainContractFor languageContract prefix ->
                [name, "parse" <> name, "mk" <> name, nominalTextName nominal]
          _ -> [name <> " (..)", nominalTextName nominal]
        equalityExports =
          if (.equalityUsed) owner
            then [nominalEqualityTagName nominal, nominalEqualityWitnessName nominal]
            else []
    localExtensions =
      [ExtDeriveAnyClass | any (nominalUsesDeriveAnyClass . (.declaration)) owners]
        <> [ExtTypeFamilies | usesEquality]
    baseImports =
      ["import Data.Aeson (FromJSON, ToJSON)" | not (null legacyNominals)]
        <> ["import Data.Text (Text)" | not (null legacyNominals) || usesEquality]
        <> ["import GHC.Generics (Generic)" | not (null legacyNominals)]
        <> ["import Keiki.Shape (CanonicalTypeName)" | not (null legacyNominals)]
    equalityImports =
      [ "import Keiki.Core (" <> T.intercalate ", " coreImports <> ")"
      | usesEquality
      ]
        <> ["import Data.List.NonEmpty (NonEmpty (..))" | hasExactEnum]
        <> [ "import Keiki.ProjectionDomain (" <> T.intercalate ", " projectionDomainImports <> ")"
           | not (null projectionDomainImports)
           ]
        <> ["import Keiro.Codec.IdDomain (" <> T.intercalate ", " equalityIdDomainImports <> ")" | hasExactEnforcedId]
      where
        coreImports =
          ["FieldProjection (..)", "FieldWitness"]
            <> (if usesExactEquality then ["ExactFieldProjection (..)", "exactFieldWitness"] else [])
            <> ["fieldWitness" | usesInexactEquality]
        projectionDomainImports =
          ["finiteProjectionDomain" | hasExactEnum]
            <> (if hasExactEnforcedId then ["TextPattern", "textProjectionDomain"] else [])
    internalImports =
      [ "import "
          <> generatedNominalInternalModule ctx
          <> " ("
          <> T.intercalate
            ", "
            (concatMap (\nominal -> [(.name) nominal, "mk" <> (.name) nominal, "parse" <> (.name) nominal, nominalTextName nominal]) enforcingIds)
          <> ")"
      | not (null enforcingIds)
      ]
    declarations = T.dropWhileEnd (== '\n') (sectionsOf [map emitOwner owners])
    emitOwner owner = emitGeneratedNominal languageContract ((.equalityUsed) owner) ((.declaration) owner)
    exactOwner nominal = case (.representation) nominal of
      EnumRepresentation {} -> True
      IdRepresentation prefix _ -> isJust (idDomainContractFor languageContract prefix)
      ScalarRepresentation {} -> False
    nominalUsesDeriveAnyClass nominal = case (.representation) nominal of
      IdRepresentation prefix _ -> not (isJust (idDomainContractFor languageContract prefix))
      EnumRepresentation {} -> True
      ScalarRepresentation {} -> False

emitGeneratedNominal :: EffectiveLanguageContract -> Bool -> ResolvedNominalType -> Text
emitGeneratedNominal languageContract equalityUsed nominal = case (.representation) nominal of
  IdRepresentation prefix _
    | Just _ <- idDomainContractFor languageContract prefix ->
        nl equalitySection
  IdRepresentation {} ->
    nl $
      [ "newtype " <> name <> " = " <> name <> " Text",
        "  deriving stock (Generic, Eq, Ord, Show)",
        "  deriving anyclass (ToJSON, FromJSON)",
        "",
        "instance CanonicalTypeName " <> name,
        "",
        nominalTextName nominal <> " :: " <> name <> " -> Text",
        nominalTextName nominal <> " (" <> name <> " value) = value"
      ]
        <> equalitySection
  EnumRepresentation constructors ->
    nl $
      [ "data " <> name <> " = " <> T.intercalate " | " (map fst (NE.toList constructors)),
        "  deriving stock (Generic, Eq, Ord, Show, Enum, Bounded)",
        "  deriving anyclass (ToJSON, FromJSON)",
        "",
        "instance CanonicalTypeName " <> name,
        "",
        nominalTextName nominal <> " :: " <> name <> " -> Text",
        nominalTextName nominal <> " = \\case",
        nl ["  " <> constructor <> " -> " <> tshow wire | (constructor, wire) <- NE.toList constructors]
      ]
        <> equalitySection
  ScalarRepresentation {} ->
    error "generated nominal scalar reached generated declaration emission"
  where
    name = (.name) nominal
    equalitySection = if equalityUsed then ["", emitGeneratedNominalEquality languageContract nominal] else []

emitGeneratedNominalEquality :: EffectiveLanguageContract -> ResolvedNominalType -> Text
emitGeneratedNominalEquality languageContract nominal =
  nl $
    [ "data " <> tagName,
      "",
      "instance FieldProjection " <> tagName <> " where",
      "  type FieldName " <> tagName <> " = " <> tshow name,
      "  type FieldOwner " <> tagName <> " = " <> name,
      "  type FieldResult " <> tagName <> " = Text",
      "  fieldShapeId _ = " <> tshow equalityIdentity,
      "  projectFieldValue _ = " <> nominalTextName nominal
    ]
      <> exactInstance
      <> [ "",
           witnessName <> " :: FieldWitness " <> tagName,
           witnessName <> " = " <> witnessConstructor <> " @" <> tagName
         ]
  where
    name = (.name) nominal
    tagName = nominalEqualityTagName nominal
    witnessName = nominalEqualityWitnessName nominal
    equalityIdentity = fromMaybe (error "generated nominal equality contract missing") (nominalEqualityIdentityForService languageContract nominal)
    (exactInstance, witnessConstructor) = case (.representation) nominal of
      IdRepresentation prefix admission -> case idDomainContractFor languageContract prefix of
        Nothing -> ([], "fieldWitness")
        Just _ ->
          ( [ "",
              patternName <> " :: TextPattern",
              patternName <> " = either (error . show) id (idDomainTextPattern (" <> idDomainContractExpression admission prefix <> "))",
              "",
              "instance ExactFieldProjection " <> tagName <> " where",
              "  fieldProjectionDomain _ = textProjectionDomain " <> patternName,
              "  reconstructFieldOwner _ = either (const Nothing) Just . parse" <> name
            ],
            "exactFieldWitness"
          )
      EnumRepresentation constructors ->
        ( [ "",
            "instance ExactFieldProjection " <> tagName <> " where",
            "  fieldProjectionDomain _ = finiteProjectionDomain (" <> renderNonEmpty (map (tshow . snd) (NE.toList constructors)) <> ")",
            "  reconstructFieldOwner _ = \\case"
          ]
            <> ["    " <> tshow wire <> " -> Just " <> constructor | (constructor, wire) <- NE.toList constructors]
            <> ["    _ -> Nothing"],
          "exactFieldWitness"
        )
      ScalarRepresentation {} -> error "generated nominal scalar equality emission"
    patternName = lowerFirst name <> "IdDomainPattern"

emitGeneratedNominalInternals :: Context -> [(ResolvedNominalType, IdDomainContract)] -> Text
emitGeneratedNominalInternals ctx nominals =
  nl
    [ generatedBanner,
      "module " <> generatedNominalInternalModule ctx,
      "  ( " <> T.intercalate "\n  , " (concatMap exportsFor nominals),
      "  ) where",
      "",
      "import Data.Aeson (FromJSON (..), ToJSON (..), withText)",
      "import Data.Text (Text)",
      "import Data.Text qualified as T",
      "import GHC.Generics (Generic)",
      "import Keiki.Shape (CanonicalTypeName)",
      "import Keiro.Codec.IdDomain (" <> T.intercalate ", " internalIdDomainImports <> ")",
      "",
      sectionsOf [map emitInternal nominals]
    ]
  where
    exportsFor (nominal, _) =
      [ (.name) nominal,
        "parse" <> (.name) nominal,
        "mk" <> (.name) nominal,
        nominalTextName nominal,
        legacyNominalConstructorName nominal
      ]
    emitInternal (nominal, contract) =
      nl
        [ "newtype " <> name <> " = " <> name <> " Text",
          "  deriving stock (Generic, Eq, Ord, Show)",
          "",
          "instance CanonicalTypeName " <> name,
          "",
          "instance ToJSON " <> name <> " where",
          "  toJSON = toJSON . " <> textName,
          "",
          "instance FromJSON " <> name <> " where",
          "  parseJSON = withText " <> tshow name <> " (either (fail . T.unpack) pure . parse" <> name <> ")",
          "",
          "parse" <> name <> " :: Text -> Either Text " <> name,
          "parse" <> name <> " input = case validateIdDomainText (" <> idDomainContractExpression (idDomainAdmission contract) (idDomainPrefix contract) <> ") input of",
          "  Left reason -> Left (T.pack (show reason))",
          "  Right () -> Right (" <> name <> " input)",
          "",
          "mk" <> name <> " :: Text -> Either Text " <> name,
          "mk" <> name <> " = parse" <> name,
          "",
          textName <> " :: " <> name <> " -> Text",
          textName <> " (" <> name <> " value) = value",
          "",
          legacyNominalConstructorName nominal <> " :: Text -> " <> name,
          legacyNominalConstructorName nominal <> " = " <> name
        ]
      where
        name = (.name) nominal
        textName = nominalTextName nominal
    internalIdDomainImports = idDomainConstructorImports (map (idDomainAdmission . snd) nominals) <> ["validateIdDomainText"]

nominalEqualityTagName :: ResolvedNominalType -> Text
nominalEqualityTagName nominal = (.name) nominal <> "EqualityProjection"

nominalEqualityWitnessName :: ResolvedNominalType -> Text
nominalEqualityWitnessName nominal = lowerFirst ((.name) nominal) <> "EqualityWitness"

renderNonEmpty :: [Text] -> Text
renderNonEmpty values = case values of
  [] -> error "cannot render an empty exact projection domain"
  firstValue : rest -> firstValue <> " :| [" <> T.intercalate ", " rest <> "]"

nominalTextName :: ResolvedNominalType -> Text
nominalTextName = (<> "Text") . lowerFirst . (.name)

idDomainContractExpression :: IdAdmission -> Text -> Text
idDomainContractExpression admission prefix =
  idDomainConstructorName admission <> " " <> tshow prefix

idDomainConstructorName :: IdAdmission -> Text
idDomainConstructorName TypeIdV7 = "typeIdV7Domain"
idDomainConstructorName TypeIdV5OrV7 = "typeIdV5OrV7Domain"

idDomainConstructorImports :: [IdAdmission] -> [Text]
idDomainConstructorImports admissions =
  ["typeIdV7Domain" | TypeIdV7 `elem` admissions]
    <> ["typeIdV5OrV7Domain" | TypeIdV5OrV7 `elem` admissions]

idDomainParserImports :: [IdAdmission] -> [Text]
idDomainParserImports admissions =
  ["parseKindIdV7Text" | TypeIdV7 `elem` admissions]
    <> if TypeIdV5OrV7 `elem` admissions then ["parseKindIdText", "typeIdV5OrV7Domain"] else []

parseKindIdTextCall :: IdAdmission -> Text -> Text -> Text
parseKindIdTextCall TypeIdV7 prefix input =
  "parseKindIdV7Text @" <> tshow prefix <> " " <> input
parseKindIdTextCall TypeIdV5OrV7 prefix input =
  "parseKindIdText @" <> tshow prefix <> " (typeIdV5OrV7Domain " <> tshow prefix <> ") " <> input

-- | Explicit type/constructor imports for exactly the generated declarations a
-- generated aggregate module uses. Keeping an import list avoids making every
-- aggregate depend on every service declaration merely because they share the
-- one owner module.
generatedNominalTypeImports :: Context -> [ResolvedNominalType] -> [Text]
generatedNominalTypeImports _ [] = []
generatedNominalTypeImports ctx nominals =
  [ "import "
      <> generatedNominalModule ctx
      <> " ("
      <> T.intercalate ", " [(.name) nominal <> " (..)" | nominal <- stableNominals nominals]
      <> ")"
  ]

generatedNominalTypeImportsForService :: CheckedService -> Context -> [ResolvedNominalType] -> [Text]
generatedNominalTypeImportsForService service ctx nominals =
  generatedNominalTypeImportsWithParsers service ctx nominals nominals

-- | As 'generatedNominalTypeImportsForService', but importing an enforced ID's
-- @parse\<Name\>@ only for the nominals in @parsing@.
--
-- The parser is emitted only where a literal of that ID is constructed. A module
-- that merely mentions the type — a guard operand, say — needs the type name and
-- nothing else, and importing the parser there is an unused import.
generatedNominalTypeImportsWithParsers :: CheckedService -> Context -> [ResolvedNominalType] -> [ResolvedNominalType] -> [Text]
generatedNominalTypeImportsWithParsers _ _ [] _ = []
generatedNominalTypeImportsWithParsers service ctx nominals parsing =
  [ "import "
      <> generatedNominalModule ctx
      <> " ("
      <> T.intercalate ", " (concatMap importsFor (stableNominals nominals))
      <> ")"
  ]
  where
    parsingNames = map (.name) (stableNominals parsing)
    importsFor nominal = case (.representation) nominal of
      IdRepresentation prefix _
        | Just _ <- idDomainContractFor (checkedLanguageContract service) prefix ->
            [(.name) nominal]
              <> ["parse" <> (.name) nominal | (.name) nominal `elem` parsingNames]
      _ -> [(.name) nominal <> " (..)"]

generatedNominalCodecImports :: CheckedService -> Context -> [ResolvedNominalType] -> [Text]
generatedNominalCodecImports _ _ [] = []
generatedNominalCodecImports service ctx nominals =
  [ "import "
      <> generatedNominalModule ctx
      <> " ("
      <> T.intercalate
        ", "
        ( concat
            [ publicImports nominal
            | nominal <- stableNominals nominals
            ]
        )
      <> ")"
  ]
    <> [ "import "
           <> generatedNominalInternalModule ctx
           <> " ("
           <> T.intercalate ", " [legacyNominalConstructorName nominal | nominal <- enforcingIds]
           <> ")"
       | not (null enforcingIds)
       ]
  where
    publicImports nominal = case (.representation) nominal of
      IdRepresentation prefix _
        | Just _ <- idDomainContractFor (checkedLanguageContract service) prefix -> [nominalTextName nominal]
      _ -> [(.name) nominal <> " (..)", nominalTextName nominal]
    enforcingIds =
      [ nominal
      | nominal <- stableNominals nominals,
        IdRepresentation prefix _ <- [(.representation) nominal],
        Just _ <- [idDomainContractFor (checkedLanguageContract service) prefix]
      ]

legacyNominalConstructorName :: ResolvedNominalType -> Text
legacyNominalConstructorName nominal = "unsafe" <> (.name) nominal <> "FromLegacyText"

stableNominals :: [ResolvedNominalType] -> [ResolvedNominalType]
stableNominals = Map.elems . Map.fromList . map (\nominal -> ((.name) nominal, nominal))

nominalRepresentationOwners :: Context -> Spec -> [(ScaffoldModule, [Name])]
nominalRepresentationOwners ctx spec = case resolveNominalTypes spec of
  Left _ -> []
  Right registry ->
    [ (nominalRepresentationModuleValue ctx nominal constructors, [(.name) nominal])
    | nominal <- Map.elems (nominalTypes registry),
      ConsumerNominal {} <- [(.ownership) nominal],
      EnumRepresentation constructors <- [(.representation) nominal]
    ]

nominalRepresentationModuleValue :: Context -> ResolvedNominalType -> NonEmpty (Name, Text) -> ScaffoldModule
nominalRepresentationModuleValue ctx nominal constructors =
  ScaffoldModule
    { path = T.unpack (T.replace "." "/" moduleName <> ".hs"),
      text =
        nl
          [ generatedBanner,
            "module " <> moduleName <> " (" <> representationType <> " (..), " <> encoderName <> ") where",
            "",
            "import Data.Text (Text)",
            "import GHC.Generics (Generic)",
            "",
            "data " <> representationType <> " = " <> T.intercalate " | " (map fst (NE.toList constructors)),
            "  deriving stock (Eq, Generic, Ord, Show, Enum, Bounded)",
            "",
            encoderName <> " :: " <> representationType <> " -> Text",
            encoderName <> " = \\case",
            nl ["  " <> constructor <> " -> " <> tshow wire | (constructor, wire) <- NE.toList constructors]
          ],
      kind = Generated,
      origin = nodeOrigin "bound nominal enum representation" ((.name) nominal) ((.loc) nominal)
    }
  where
    moduleName = nominalRepresentationModule ctx ((.name) nominal)
    representationType = (.name) nominal <> "Representation"
    encoderName = lowerFirst ((.name) nominal) <> "RepresentationText"

nominalProjectionModule :: Context -> Text
nominalProjectionModule ctx = case (.placement) ctx of
  GeneratedPrefix -> rootPrefix ctx <> "Generated." <> ctxPascalOf ctx <> ".NominalProjections"
  CollocatedLeaf -> rootPrefix ctx <> ctxPascalOf ctx <> ".Generated.NominalProjections"

nominalProjectionOwners :: Context -> CheckedService -> [(ScaffoldModule, [Name])]
nominalProjectionOwners ctx service = case nominalProjectionTypes (checkedTypeGraph service) spec of
  [] -> []
  nominals ->
    [ ( ScaffoldModule
          { path = T.unpack (T.replace "." "/" (nominalProjectionModule ctx) <> ".hs"),
            text = emitNominalProjections (checkedLanguageContract service) ctx nominals,
            kind = Generated,
            origin = "context " <> (.context) spec <> " nominal scalar projection facade"
          },
        []
      )
    ]
  where
    spec = checkedSpec service

nominalProjectionTypes :: Either (NE.NonEmpty TypeGraphError) TypeGraph -> Spec -> [ResolvedNominalType]
nominalProjectionTypes typeGraphResult spec =
  Map.elems . Map.fromList $
    [ ((.name) nominal, nominal)
    | aggregate <- [value | NAggregate value <- (.nodes) spec],
      resolved <- registerTypes aggregate <> commandTypes aggregate,
      AggregateNominal nominal <- [resolved],
      ConsumerNominal {} <- [(.ownership) nominal]
    ]
  where
    symbols = aggregateSymbolsFromGraphResult typeGraphResult spec
    registerTypes aggregate =
      [ resolved
      | register <- (.regs) aggregate,
        Right resolved <- [resolveAggregateType symbols ((.loc) register) RegisterUse ((.valueType) register)]
      ]
    commandTypes aggregate =
      [ resolved
      | command <- (.commands) aggregate,
        field <- (.fields) command,
        Right resolved <- [inferAggregateFieldType symbols aggregate CommandFieldUse field]
      ]

emitNominalProjections :: EffectiveLanguageContract -> Context -> [ResolvedNominalType] -> Text
emitNominalProjections languageContract ctx nominals =
  nl $
    renderGeneratedLanguagePragmas [ExtTypeFamilies]
      <> [ generatedBanner,
           "module " <> moduleName <> " where",
           ""
         ]
      <> map ("import " <>) imports
      <> T.lines (renderPlannedImports importPlan)
      <> [""]
      <> [T.intercalate "\n\n" (map emitNominalProjection nominals)]
  where
    moduleName = nominalProjectionModule ctx
    imports =
      sort . nub $
        [ "Keiki.Core (" <> T.intercalate ", " coreImports <> ")",
          "Keiro.Codec.Nominal (" <> T.intercalate ", " nominalCodecImports <> ")"
        ]
          <> ["Data.KindID qualified as KindID" | any hasId nominals]
          <> ["Keiro.Codec.IdDomain (" <> T.intercalate ", " enforcedIdDomainImports <> ")" | any hasEnforcedId nominals]
          <> ["Data.List.NonEmpty (NonEmpty (..))" | any hasEnum nominals || any hasUnenforcedId nominals]
          <> ["Data.Text (Text)" | any usesText nominals]
          <> ["Data.Time (UTCTime)" | any (hasScalar NominalTime) nominals]
          -- The four text combinators build the legacy hand-rolled TypeID
          -- pattern and are used only by the unenforced-ID branch; importing
          -- them unconditionally warns under -Wunused-imports whenever every
          -- exact-domain nominal is an enum or an enforced ID.
          <> [ "Keiki.ProjectionDomain ("
                 <> T.intercalate
                   ", "
                   ( (if any hasId nominals then ["TextPattern", "matchesTextPattern", "textProjectionDomain"] else [])
                       <> ["finiteProjectionDomain" | any hasEnum nominals]
                       <> (if any hasUnenforcedId nominals then ["textCharSet", "textConcat", "textLiteral", "textRepeatBetween"] else [])
                   )
                 <> ")"
             | any hasExactDomain nominals
             ]
          <> ["Numeric.Natural (Natural)" | any (hasScalar NominalNatural) nominals]
    hasExactProjection nominal = case (.representation) nominal of ScalarRepresentation {} -> False; _ -> True
    hasInexactProjection = any (not . hasExactProjection) nominals
    hasReconstruction = any hasExactProjection nominals
    coreImports =
      ["FieldProjection (..)", "FieldWitness"]
        <> (if hasReconstruction then ["ExactFieldProjection (..)", "exactFieldWitness"] else [])
        <> ["fieldWitness" | hasInexactProjection]
    nominalCodecImports =
      ["nominalToRepresentation"]
        <> ["nominalFromRepresentation" | hasReconstruction]
    hasScalar wanted nominal = (.representation) nominal == ScalarRepresentation wanted
    hasId nominal = case (.representation) nominal of IdRepresentation {} -> True; _ -> False
    hasEnum nominal = case (.representation) nominal of EnumRepresentation {} -> True; _ -> False
    hasEnforcedId nominal = case (.representation) nominal of
      IdRepresentation prefix _ -> isJust (idDomainContractFor languageContract prefix)
      _ -> False
    hasUnenforcedId nominal = case (.representation) nominal of
      IdRepresentation prefix _ -> isNothing (idDomainContractFor languageContract prefix)
      _ -> False
    enforcedIdDomainImports =
      ["idDomainTextPattern"]
        <> idDomainConstructorImports
          [ admission
          | nominal <- nominals,
            IdRepresentation prefix admission <- [(.representation) nominal],
            isJust (idDomainContractFor languageContract prefix)
          ]
        <> ["validateIdDomainText"]
    hasExactDomain nominal = case (.representation) nominal of ScalarRepresentation {} -> False; _ -> True
    usesText nominal = case (.representation) nominal of ScalarRepresentation NominalText -> True; IdRepresentation {} -> True; EnumRepresentation {} -> True; _ -> False
    importPlan =
      planImportsOrDie
        moduleName
        ( Set.fromList
            [ tagName
            | nominal <- nominals,
              tagName <- case (.representation) nominal of
                ScalarRepresentation {} -> [(.name) nominal <> "NominalProjection"]
                IdRepresentation {} -> [nominalEqualityTagName nominal]
                EnumRepresentation {} -> [nominalEqualityTagName nominal]
            ]
        )
        ( Set.fromList
            [ reference
            | nominal <- nominals,
              ConsumerNominal binding <- [(.ownership) nominal],
              reference <-
                [ haskellTypeReference ((.haskell) binding),
                  qualifiedValueReference ((.binding) binding)
                ]
                  <> case (.representation) nominal of
                    EnumRepresentation constructors ->
                      HaskellReference representationModule (lowerFirst ((.name) nominal) <> "RepresentationText") ValueNamespace RequireQualified
                        : [ HaskellReference representationModule constructor ConstructorNamespace RequireQualified
                          | (constructor, _) <- NE.toList constructors
                          ]
                      where
                        representationModule = nominalRepresentationModule ctx ((.name) nominal)
                    _ -> []
            ]
        )
    emitNominalProjection nominal = case (.ownership) nominal of
      GeneratedNominal -> ""
      ConsumerNominal binding -> case (.representation) nominal of
        ScalarRepresentation {} -> emitScalarProjection nominal binding
        IdRepresentation prefix admission -> emitConsumerIdProjection nominal binding prefix admission
        EnumRepresentation constructors -> emitConsumerEnumProjection nominal binding constructors
    emitScalarProjection nominal binding =
      nl
        [ "data " <> tagName,
          "",
          "instance FieldProjection " <> tagName <> " where",
          "  type FieldName " <> tagName <> " = " <> tshow name,
          "  type FieldOwner " <> tagName <> " = " <> renderReferenceOrDie importPlan (haskellTypeReference ((.haskell) binding)),
          "  type FieldResult " <> tagName <> " = " <> scalarHaskellType ((.representation) nominal),
          "  fieldShapeId _ = " <> tshow (unCanonicalTypeId ((.canonical) binding)),
          "  projectFieldValue _ = nominalToRepresentation " <> renderReferenceOrDie importPlan (qualifiedValueReference ((.binding) binding)),
          "",
          witnessName <> " :: FieldWitness " <> tagName,
          witnessName <> " = fieldWitness @" <> tagName
        ]
      where
        name = (.name) nominal
        tagName = name <> "NominalProjection"
        witnessName = lowerFirst name <> "Witness"
    emitConsumerIdProjection nominal binding prefix admission =
      nl
        ( patternLines
            <> [ "",
                 "data " <> tagName,
                 "",
                 "instance FieldProjection " <> tagName <> " where",
                 "  type FieldName " <> tagName <> " = " <> tshow name,
                 "  type FieldOwner " <> tagName <> " = " <> ownerType,
                 "  type FieldResult " <> tagName <> " = Text",
                 "  fieldShapeId _ = " <> tshow equalityIdentity,
                 "  projectFieldValue _ = KindID.toText . nominalToRepresentation " <> bindingName,
                 "",
                 "instance ExactFieldProjection " <> tagName <> " where",
                 "  fieldProjectionDomain _ = textProjectionDomain " <> patternName,
                 "  reconstructFieldOwner _ value"
               ]
            <> validationGuard
            <> [ "    | not (matchesTextPattern " <> patternName <> " value) = Nothing",
                 "    | otherwise = case KindID.parseText @" <> tshow prefix <> " value of",
                 "        Left _ -> Nothing",
                 "        Right representation -> Just (nominalFromRepresentation " <> bindingName <> " representation)",
                 "",
                 witnessName <> " :: FieldWitness " <> tagName,
                 witnessName <> " = exactFieldWitness @" <> tagName
               ]
        )
      where
        name = (.name) nominal
        tagName = nominalEqualityTagName nominal
        witnessName = nominalEqualityWitnessName nominal
        patternName = lowerFirst name <> "EqualityPattern"
        ownerType = renderReferenceOrDie importPlan (haskellTypeReference ((.haskell) binding))
        bindingName = renderReferenceOrDie importPlan (qualifiedValueReference ((.binding) binding))
        equalityIdentity = fromMaybe (error "consumer ID equality contract missing") (nominalEqualityIdentityForService languageContract nominal)
        enforced = isJust (idDomainContractFor languageContract prefix)
        patternLines
          | enforced =
              [ patternName <> " :: TextPattern",
                patternName <> " = either (error . show) id (idDomainTextPattern (" <> idDomainContractExpression admission prefix <> "))"
              ]
          | otherwise =
              [ patternName <> " :: TextPattern",
                patternName <> " = either (error . show) id $ do",
                "  prefix <- textLiteral " <> tshow (prefix <> "_"),
                "  leading <- textCharSet ('0' :| \"1234567\")",
                "  crockford <- textCharSet ('0' :| \"123456789abcdefghjkmnpqrstvwxyz\")",
                "  suffix <- textRepeatBetween 25 25 crockford",
                "  pure (textConcat (prefix :| [leading, suffix]))"
              ]
        validationGuard =
          [ "    | Left _ <- validateIdDomainText (" <> idDomainContractExpression admission prefix <> ") value = Nothing"
          | enforced
          ]
    emitConsumerEnumProjection nominal binding constructors =
      nl $
        [ "data " <> tagName,
          "",
          "instance FieldProjection " <> tagName <> " where",
          "  type FieldName " <> tagName <> " = " <> tshow name,
          "  type FieldOwner " <> tagName <> " = " <> ownerType,
          "  type FieldResult " <> tagName <> " = Text",
          "  fieldShapeId _ = " <> tshow equalityIdentity,
          "  projectFieldValue _ = " <> encoderName <> " . nominalToRepresentation " <> bindingName,
          "",
          "instance ExactFieldProjection " <> tagName <> " where",
          "  fieldProjectionDomain _ = finiteProjectionDomain (" <> renderNonEmpty (map (tshow . snd) (NE.toList constructors)) <> ")",
          "  reconstructFieldOwner _ = \\case"
        ]
          <> [ "    " <> tshow wire <> " -> Just (nominalFromRepresentation " <> bindingName <> " " <> representationConstructor constructor <> ")"
             | (constructor, wire) <- NE.toList constructors
             ]
          <> [ "    _ -> Nothing",
               "",
               witnessName <> " :: FieldWitness " <> tagName,
               witnessName <> " = exactFieldWitness @" <> tagName
             ]
      where
        name = (.name) nominal
        tagName = nominalEqualityTagName nominal
        witnessName = nominalEqualityWitnessName nominal
        ownerType = renderReferenceOrDie importPlan (haskellTypeReference ((.haskell) binding))
        bindingName = renderReferenceOrDie importPlan (qualifiedValueReference ((.binding) binding))
        representationModule = nominalRepresentationModule ctx name
        encoderName = renderReferenceOrDie importPlan (HaskellReference representationModule (lowerFirst name <> "RepresentationText") ValueNamespace RequireQualified)
        representationConstructor constructor = renderReferenceOrDie importPlan (HaskellReference representationModule constructor ConstructorNamespace RequireQualified)
        equalityIdentity = fromMaybe (error "consumer enum equality contract missing") (nominalEqualityIdentityForService languageContract nominal)
    scalarHaskellType representation = case representation of
      ScalarRepresentation NominalText -> "Text"
      ScalarRepresentation NominalInt -> "Int"
      ScalarRepresentation NominalNatural -> "Natural"
      ScalarRepresentation NominalBool -> "Bool"
      ScalarRepresentation NominalTime -> "UTCTime"
      IdRepresentation {} -> "()"
      EnumRepresentation {} -> "()"

structuralProjectionModule :: Context -> Text
structuralProjectionModule ctx = structuralPrefix ctx <> "Projections"

emitShape :: Context -> TypeGraph -> StructuralDecl -> ResolvedMappedShape -> Text
emitShape ctx graph declaration shape =
  nl $
    languagePragmas
      <> [ generatedBanner,
           "module " <> moduleName <> " (" <> shapeExport <> ") where",
           ""
         ]
      <> map ("import " <>) imports
      <> T.lines (renderPlannedImports importPlan)
      <> ["" | not (null imports) || not (T.null (renderPlannedImports importPlan))]
      <> [shapeDeclaration]
  where
    moduleName = structuralShapeModule ctx ((.name) declaration)
    shapeType = (.name) declaration <> "Shape"
    requirements = shapeRequirements ctx graph shape
    languagePragmas = renderGeneratedLanguagePragmas []
    imports =
      sort . nub $
        ["Data.Aeson (Value)" | ReqJson `elem` requirements]
          <> ["Data.Map.Strict (Map)" | ReqMap `elem` requirements]
          <> ["Data.Text (Text)" | ReqText `elem` requirements]
          <> ["Data.Time (UTCTime)" | ReqTime `elem` requirements]
          <> ["Data.Time.Calendar (Day)" | ReqDay `elem` requirements]
          <> ["Data.Set (Set)" | ReqSet `elem` requirements]
          <> ["Data.ByteString (ByteString)" | ReqByteString `elem` requirements]
          <> ["GHC.Generics (Generic)" | shapeNeedsGeneric]
          <> ["Numeric.Natural (Natural)" | ReqNatural `elem` requirements]
    shapeDeclaration =
      foldMappedShape
        MappedShapeAlgebra
          { onRecord = \constructor _ fields ->
              nl $
                ["data " <> shapeType <> " = " <> constructor]
                  <> recordFields
                    [ ((.haskell) field, renderShapeType importPlan ctx graph ((.valueType) field))
                    | field <- fields
                    ]
                  <> ["  deriving stock (Eq, Generic, Show)"],
            onEnum = \entries ->
              "data "
                <> shapeType
                <> " = "
                <> T.intercalate " | " (map (.ctor) entries)
                <> "\n  deriving stock (Eq, Generic, Show)",
            onUnion = \_ arms ->
              nl $
                case arms of
                  [] -> ["data " <> shapeType <> " = " <> shapeType <> "Empty", "  deriving stock (Eq, Generic, Show)"]
                  firstArm : rest ->
                    ["data " <> shapeType <> " = " <> renderArm firstArm]
                      <> ["  | " <> renderArm arm | arm <- rest]
                      <> ["  deriving stock (Eq, Generic, Show)"],
            onBare = \expression -> "type " <> shapeType <> " = " <> renderShapeType importPlan ctx graph expression,
            onRefined = const ("type " <> shapeType <> " = ByteString")
          }
        shape
    shapeNeedsGeneric = case shape of
      RBare {} -> False
      RRefined {} -> False
      _ -> True
    shapeExport = case shape of
      RBare {} -> shapeType
      RRefined {} -> shapeType
      _ -> shapeType <> " (..)"
    renderArm arm = (.ctor) arm <> maybe "" ((" !" <>) . renderShapeType importPlan ctx graph) ((.payload) arm)
    importPlan =
      planImportsOrDie
        moduleName
        (Set.singleton shapeType)
        (Set.fromList [reference | ReqReference reference <- requirements])

data ShapeRequirement
  = ReqJson
  | ReqMap
  | ReqText
  | ReqTime
  | ReqDay
  | ReqSet
  | ReqByteString
  | ReqNatural
  | ReqReference !HaskellReference
  deriving stock (Eq, Ord, Show)

shapeRequirements :: Context -> TypeGraph -> ResolvedMappedShape -> [ShapeRequirement]
shapeRequirements ctx graph =
  foldMappedShape
    MappedShapeAlgebra
      { onRecord = \_ _ fields -> concatMap (exprRequirements ctx graph . (.valueType)) fields,
        onEnum = const [],
        onUnion = \_ arms -> concatMap (maybe [] (exprRequirements ctx graph) . (.payload)) arms,
        onBare = exprRequirements ctx graph,
        onRefined = const [ReqByteString]
      }

exprRequirements :: Context -> TypeGraph -> ResolvedTypeExpr -> [ShapeRequirement]
exprRequirements ctx graph =
  foldTypeExpr
    TypeExprAlgebra
      { onText = [ReqText],
        onInt = [],
        onInteger = [],
        onBool = [],
        onNatural = [ReqNatural],
        onTime = [ReqTime],
        onDay = [ReqDay],
        onTextSet = [ReqSet, ReqText],
        onJson = [ReqJson],
        onOptional = id,
        onList = id,
        onMap = (ReqMap :) . (ReqText :),
        onKeyedMap = \key value -> ReqMap : ReqReference (nominalLeafTypeReference ctx key) : value,
        onRef = \key -> case Map.lookup key ((.declarations) graph) of
          Just (ResolvedStructural declaration _) ->
            [ ReqReference
                ( HaskellReference
                    (structuralShapeModule ctx ((.name) declaration))
                    ((.name) declaration <> "Shape")
                    TypeNamespace
                    RequireQualified
                )
            ]
          Just (ResolvedOpaque declaration) -> [ReqReference (haskellTypeReference ((.haskell) declaration))]
          Nothing -> [],
        onNominal = pure . ReqReference . nominalLeafTypeReference ctx
      }

renderShapeType :: HaskellImportPlan -> Context -> TypeGraph -> ResolvedTypeExpr -> Text
renderShapeType importPlan ctx graph =
  renderStrictOrApplicationArgument
    . foldTypeExpr
      TypeExprAlgebra
        { onText = atomicShapeType "Text",
          onInt = atomicShapeType "Int",
          onInteger = atomicShapeType "Integer",
          onBool = atomicShapeType "Bool",
          onNatural = atomicShapeType "Natural",
          onTime = atomicShapeType "UTCTime",
          onDay = atomicShapeType "Day",
          onTextSet = applicationShapeType "Set Text",
          onJson = atomicShapeType "Value",
          onOptional = applicationShapeType . ("Maybe " <>) . renderStrictOrApplicationArgument,
          onList = atomicShapeType . ("[" <>) . (<> "]") . (.text),
          onMap = applicationShapeType . ("Map Text " <>) . renderStrictOrApplicationArgument,
          onKeyedMap = \key value ->
            applicationShapeType
              ( "Map "
                  <> renderReferenceOrDie importPlan (nominalLeafTypeReference ctx key)
                  <> " "
                  <> renderStrictOrApplicationArgument value
              ),
          onRef =
            atomicShapeType . \key -> case Map.lookup key ((.declarations) graph) of
              Just (ResolvedStructural nested _) ->
                renderReferenceOrDie
                  importPlan
                  (HaskellReference (structuralShapeModule ctx ((.name) nested)) ((.name) nested <> "Shape") TypeNamespace RequireQualified)
              Just (ResolvedOpaque opaque) ->
                renderReferenceOrDie importPlan (haskellTypeReference ((.haskell) opaque))
              Nothing -> error ("keiro-dsl internal invariant: shape type references missing mapped declaration " <> show key),
          onNominal = atomicShapeType . renderReferenceOrDie importPlan . nominalLeafTypeReference ctx
        }

nominalLeafTypeReference :: Context -> NominalLeaf -> HaskellReference
nominalLeafTypeReference ctx leaf = case (.ownership) leaf of
  GeneratedLeaf -> HaskellReference (generatedNominalModule ctx) ((.name) leaf) TypeNamespace RequireQualified
  ConsumerLeaf binding -> haskellTypeReference ((.haskell) binding)

resolvedNominalFromLeaf :: NominalLeaf -> ResolvedNominalType
resolvedNominalFromLeaf leaf =
  ResolvedNominalType
    { name = (.name) leaf,
      representation = case (.kind) leaf of
        NominalIdLeaf prefix admission -> IdRepresentation prefix admission
        NominalEnumLeaf constructors -> EnumRepresentation constructors
        NominalScalarLeaf representation -> ScalarRepresentation representation,
      ownership = case (.ownership) leaf of
        GeneratedLeaf -> GeneratedNominal
        ConsumerLeaf binding -> ConsumerNominal binding,
      loc = (.loc) leaf
    }

consumerNominalLeafTypeReference :: Context -> NominalLeaf -> HaskellReference
consumerNominalLeafTypeReference ctx leaf = case (.ownership) leaf of
  GeneratedLeaf -> HaskellReference (generatedNominalModule ctx) ((.name) leaf) TypeNamespace PreferUnqualified
  ConsumerLeaf binding -> haskellTypeReference ((.haskell) binding)

-- A mapped reference names its consumer type. Its codec may traverse more
-- nominal leaves, but those leaves do not appear in the rendered type.
directNominalLeaves :: ResolvedTypeExpr -> [NominalLeaf]
directNominalLeaves =
  foldTypeExpr
    TypeExprAlgebra
      { onText = [],
        onInt = [],
        onInteger = [],
        onBool = [],
        onNatural = [],
        onTime = [],
        onDay = [],
        onTextSet = [],
        onJson = [],
        onOptional = id,
        onList = id,
        onMap = id,
        onKeyedMap = \key value -> key : value,
        onRef = const [],
        onNominal = pure
      }

data ShapeTypePrecedence
  = AtomicShapeType
  | ApplicationShapeType

data RenderedShapeType = RenderedShapeType
  { precedence :: !ShapeTypePrecedence,
    text :: !Text
  }

atomicShapeType :: Text -> RenderedShapeType
atomicShapeType = RenderedShapeType AtomicShapeType

applicationShapeType :: Text -> RenderedShapeType
applicationShapeType = RenderedShapeType ApplicationShapeType

renderStrictOrApplicationArgument :: RenderedShapeType -> Text
renderStrictOrApplicationArgument rendered = case (.precedence) rendered of
  AtomicShapeType -> (.text) rendered
  ApplicationShapeType -> "(" <> (.text) rendered <> ")"

data StructuralProjection = StructuralProjection
  { tag :: !Text,
    witness :: !Text,
    getter :: !Text,
    rawGetter :: !(Maybe Text),
    pointer :: !Text,
    owner :: !HaskellSource,
    result :: !Text,
    canonical :: !CanonicalTypeId,
    binding :: !QualifiedValueName,
    fixtures :: !QualifiedValueName,
    terminalNominal :: !(Maybe NominalLeaf),
    rootEnum :: !(Maybe (Text, [(Name, Text)])),
    selectors :: ![(Text, Text)]
  }
  deriving stock (Eq, Show)

projectionSpecs :: TypeGraph -> [StructuralProjection]
projectionSpecs graph =
  sortOn (.tag) . allocateProjectionNames . concat $
    [ projectionsForRoot graph declaration shape
    | ResolvedStructural declaration shape <- Map.elems ((.declarations) graph)
    ]

projectionsForRoot :: TypeGraph -> StructuralDecl -> ResolvedMappedShape -> [StructuralProjection]
projectionsForRoot graph root rootShape = case rootShape of
  RRecord _ _ fields -> concatMap (walkField [] []) fields
  REnum entries -> [(mkProjection [] [] "Text" Nothing) {rootEnum = Just ("__SHAPE__." <> root.name, [(entry.ctor, entry.tag) | entry <- entries])}]
  RUnion {} -> []
  RBare {} -> []
  RRefined {} -> []
  where
    walkField keys selectors field
      | (.presence) field /= PRequired = []
      | otherwise = case projectionScalar ((.valueType) field) of
          Just (result, nominal) -> [mkProjection (keys <> [(.key) field]) (selectors <> [(shapeModuleForOwner, (.haskell) field)]) result nominal]
          Nothing -> case (.valueType) field of
            RRef key -> case Map.lookup key ((.declarations) graph) of
              Just (ResolvedStructural nested (RRecord _ _ nestedFields)) ->
                concatMap
                  (walkNested nested (keys <> [(.key) field]) (selectors <> [(shapeModuleForOwner, (.haskell) field)]))
                  nestedFields
              _ -> []
            _ -> []
      where
        shapeModuleForOwner = "__SHAPE__." <> (.name) root

    walkNested owner keys selectors field
      | (.presence) field /= PRequired = []
      | otherwise = case projectionScalar ((.valueType) field) of
          Just (result, nominal) -> [mkProjection (keys <> [(.key) field]) (selectors <> [(shapeModuleFor owner, (.haskell) field)]) result nominal]
          Nothing -> case (.valueType) field of
            RRef key -> case Map.lookup key ((.declarations) graph) of
              Just (ResolvedStructural nested (RRecord _ _ nestedFields)) ->
                concatMap
                  (walkNested nested (keys <> [(.key) field]) (selectors <> [(shapeModuleFor owner, (.haskell) field)]))
                  nestedFields
              _ -> []
            _ -> []

    -- Context is supplied when rendering; this marker is replaced there.
    shapeModuleFor declaration = "__SHAPE__." <> (.name) declaration
    mkProjection keys selectors result nominal =
      StructuralProjection
        { tag = nameStem <> "Projection",
          witness = lowerFirst nameStem <> "Witness",
          getter = lowerFirst nameStem <> "Get",
          rawGetter = (lowerFirst nameStem <> "RawGet") <$ nominal,
          pointer = pointer,
          owner = (.haskell) root,
          result = result,
          canonical = (.canonical) root,
          binding = (.binding) root,
          fixtures = (.fixtures) root,
          terminalNominal = nominal,
          rootEnum = Nothing,
          selectors = selectors
        }
      where
        pointer = T.concat ["/" <> escapePointer key | key <- keys]
        nameStem = projectionNameStem ((.name) root) pointer

projectionScalar :: ResolvedTypeExpr -> Maybe (Text, Maybe NominalLeaf)
projectionScalar = \case
  RText -> primitive "Text"
  RInt -> primitive "Int"
  RInteger -> primitive "Integer"
  RBool -> primitive "Bool"
  RTime -> primitive "UTCTime"
  RDay -> Nothing
  RTextSet -> Nothing
  RNatural -> primitive "Natural"
  RJson -> Nothing
  ROptional {} -> Nothing
  RList {} -> Nothing
  RMap {} -> Nothing
  RKeyedMap {} -> Nothing
  RRef {} -> Nothing
  RNominal leaf -> Just (nominalResultType leaf, Just leaf)
  where
    primitive result = Just (result, Nothing)
    nominalResultType leaf = case (.kind) leaf of
      NominalIdLeaf {} -> "Text"
      NominalEnumLeaf {} -> "Text"
      NominalScalarLeaf representation -> case representation of
        NominalText -> "Text"
        NominalInt -> "Int"
        NominalNatural -> "Natural"
        NominalBool -> "Bool"
        NominalTime -> "UTCTime"

escapePointer :: Text -> Text
escapePointer = T.replace "/" "~1" . T.replace "~" "~0"

projectionNameStem :: Name -> Text -> Text
projectionNameStem owner pointer =
  pascal owner
    <> T.concat
      [ normaliseAliasPart (unescapePointer segment)
      | segment <- filter (not . T.null) (T.splitOn "/" pointer)
      ]

-- | Add a stable digest only when two distinct wire paths normalize to the
-- same Haskell name. Digest collisions receive a deterministic ordinal, so the
-- emitter never produces duplicate declarations even in that unlikely case.
allocateProjectionNames :: [StructuralProjection] -> [StructuralProjection]
allocateProjectionNames specs = concatMap allocateGroup groups
  where
    groups = groupBy (\left right -> (.tag) left == (.tag) right) (sortOn (.tag) specs)
    allocateGroup [spec] = [spec]
    allocateGroup collided = reverse named
      where
        ordered = sortOn projectionIdentity collided
        digest spec = T.take 8 (fnv1a64 (projectionIdentity spec))
        digestCounts = Map.fromListWith (+) [(digest spec, 1 :: Int) | spec <- ordered]
        (_, named) = foldl allocate (Map.empty, []) ordered
        allocate (seen, allocated) spec =
          let shortDigest = digest spec
              occurrence = Map.findWithDefault 0 shortDigest seen + 1
              suffix =
                shortDigest
                  <> if Map.findWithDefault 0 shortDigest digestCounts == 1
                    then ""
                    else tshow' occurrence
           in (Map.insert shortDigest occurrence seen, renameWithSuffix suffix spec : allocated)
    projectionIdentity spec = unCanonicalTypeId ((.canonical) spec) <> "#" <> (.pointer) spec
    renameWithSuffix suffix spec =
      StructuralProjection
        { tag = nameStem <> suffix <> "Projection",
          witness = lowerFirst nameStem <> suffix <> "Witness",
          getter = lowerFirst nameStem <> suffix <> "Get",
          rawGetter = (lowerFirst nameStem <> suffix <> "RawGet") <$ spec.rawGetter,
          pointer = spec.pointer,
          owner = spec.owner,
          result = spec.result,
          canonical = spec.canonical,
          binding = spec.binding,
          fixtures = spec.fixtures,
          terminalNominal = spec.terminalNominal,
          rootEnum = spec.rootEnum,
          selectors = spec.selectors
        }
      where
        nameStem = fromMaybe ((.tag) spec) (T.stripSuffix "Projection" ((.tag) spec))

projectionWitnessName :: TypeGraph -> MappedKey -> Text -> Maybe Text
projectionWitnessName graph owner pointer = do
  ResolvedStructural declaration _ <- Map.lookup owner ((.declarations) graph)
  (.witness)
    <$> find
      (\spec -> (.canonical) spec == (.canonical) declaration && (.pointer) spec == pointer)
      (projectionSpecs graph)

projectionRawGetterName :: TypeGraph -> MappedKey -> Text -> Maybe Text
projectionRawGetterName graph owner pointer = do
  ResolvedStructural declaration _ <- Map.lookup owner ((.declarations) graph)
  projection <-
    find
      (\spec -> (.canonical) spec == (.canonical) declaration && (.pointer) spec == pointer)
      (projectionSpecs graph)
  (.rawGetter) projection

emitStructuralProjections :: Context -> TypeGraph -> Text
emitStructuralProjections ctx graph =
  nl $
    renderGeneratedLanguagePragmas [ExtTypeFamilies | not (null specs)]
      <> [ generatedBanner,
           "-- Equality witnesses are emitted for Text, Int, Bool, Natural, and UTCTime.",
           "-- Nominal ID and enum leaves carry exact canonical-text domains.",
           "-- Int, Natural, and UTCTime belong to Keiki's ordered subset.",
           "module " <> moduleName,
           "  ( " <> T.intercalate "\n  , " (concatMap projectionExports specs),
           "  ) where",
           ""
         ]
      <> staticImports
      <> fieldScopeImports
      <> T.lines (renderPlannedImports importPlan)
      <> concatMap renderProjection specs
  where
    moduleName = structuralProjectionModule ctx
    specs = map (resolveProjectionModules ctx) (projectionSpecs graph)
    exactSpecs = filter isExactProjection specs
    nominalExactSpecs = [spec | spec <- exactSpecs, spec.rootEnum == Nothing]
    hasExact = not (null exactSpecs)
    hasExactId = any (maybe False projectionLeafIsId . (.terminalNominal)) exactSpecs
    hasExactEnum = any (\spec -> isJust spec.rootEnum || maybe False projectionLeafIsEnum spec.terminalNominal) exactSpecs
    hasExactConsumer = any (maybe False projectionLeafIsConsumer . (.terminalNominal)) exactSpecs
    resultTypes = Set.fromList (map (.result) specs)
    projectionExports spec = [(.witness) spec, (.getter) spec] <> maybeToList ((.rawGetter) spec)
    staticImports =
      ["import Data.Text (Text)" | "Text" `Set.member` resultTypes]
        <> ["import Data.Time (UTCTime)" | "UTCTime" `Set.member` resultTypes]
        <> ["import Numeric.Natural (Natural)" | "Natural" `Set.member` resultTypes]
        <> ["import Data.List.NonEmpty (NonEmpty (..))" | hasExactEnum]
        <> ["import Data.List.NonEmpty qualified as NonEmpty" | not (null nominalExactSpecs)]
        <> ["import Data.KindID qualified as KindID" | any (maybe False projectionLeafIsConsumerId . (.terminalNominal)) specs]
        <> [ "import Keiro.Codec.IdDomain (" <> T.intercalate ", " structuralProjectionIdImports <> ")"
           | hasExactId
           ]
        <> [ "import Keiro.Codec.Nominal (" <> T.intercalate ", " nominalCodecImports <> ")"
           | not (null nominalCodecImports)
           ]
        <> [ "import Keiro.Codec.Structural (" <> T.intercalate ", " structuralCodecImports <> ")"
           | not (null specs)
           ]
        <> ["import Keiki.Core (" <> T.intercalate ", " keikiCoreImports <> ")" | not (null specs)]
        <> [ "import Keiki.ProjectionDomain (" <> T.intercalate ", " projectionDomainImports <> ")"
           | hasExact
           ]
    nominalCodecImports =
      ["nominalToRepresentation" | any (maybe False projectionLeafIsConsumer . (.terminalNominal)) specs]
        <> ["nominalFromRepresentation" | hasExactConsumer]
    structuralCodecImports =
      ["bindingToShape"]
        <> ["bindingFromShape" | hasExact]
        <> ["fixtureCases" | not (null nominalExactSpecs)]
    keikiCoreImports =
      ["FieldProjection (..)", "FieldWitness"]
        <> (if hasExact then ["ExactFieldProjection (..)", "exactFieldWitness"] else [])
        <> ["fieldWitness" | length exactSpecs /= length specs]
    projectionDomainImports =
      ["finiteProjectionDomain" | hasExactEnum]
        <> if hasExactId then ["TextPattern", "textProjectionDomain"] else []
    structuralProjectionIdImports =
      nub $
        ["idDomainTextPattern"]
          <> idDomainParserImports exactConsumerIdAdmissions
          <> idDomainConstructorImports exactIdAdmissions
    exactIdAdmissions =
      [ admission
      | spec <- exactSpecs,
        Just NominalLeaf {kind = NominalIdLeaf _ admission} <- [(.terminalNominal) spec]
      ]
    exactConsumerIdAdmissions =
      [ admission
      | spec <- exactSpecs,
        Just NominalLeaf {kind = NominalIdLeaf _ admission, ownership = ConsumerLeaf {}} <- [(.terminalNominal) spec]
      ]
    fieldScopeImports =
      [ "import " <> shapeModuleName <> " (" <> lastSegment shapeModuleName <> "Shape(" <> T.intercalate ", " (Set.toAscList selectors) <> "))"
      | (shapeModuleName, selectors) <- Map.toAscList selectorsByModule
      ]
    selectorsByModule =
      Map.fromListWith
        Set.union
        [ (shapeModuleName, Set.singleton selector)
        | spec <- specs,
          (shapeModuleName, selector) <- (.selectors) spec
        ]
    importPlan =
      planImportsOrDie
        moduleName
        (Set.fromList (concatMap (\spec -> [(.tag) spec, (.witness) spec, (.getter) spec, projectionPatternName spec] <> maybeToList ((.rawGetter) spec)) specs))
        ( Set.fromList
            ( [haskellTypeReference ((.owner) spec) | spec <- specs]
                <> [qualifiedValueReference ((.binding) spec) | spec <- specs]
                <> [qualifiedValueReference ((.fixtures) spec) | spec <- nominalExactSpecs]
                <> [nominalLeafTypeReference ctx leaf | spec <- specs, Just leaf <- [(.terminalNominal) spec]]
                <> concatMap projectionConstructorReferences exactSpecs
                <> concatMap (maybe [] (projectionNominalReferences ctx) . (.terminalNominal)) specs
            )
        )
    renderProjection spec =
      [""]
        <> renderProjectionDomain spec
        <> [ "data " <> (.tag) spec,
             ""
           ]
        <> renderRawGetter spec
        <> [ (.getter) spec <> " :: " <> ownerType spec <> " -> " <> (.result) spec,
             (.getter) spec <> " owner = " <> renderProjectionGetter spec,
             "",
             "instance FieldProjection " <> (.tag) spec <> " where",
             "  type FieldName " <> (.tag) spec <> " = " <> tshow ((.pointer) spec),
             "  type FieldOwner " <> (.tag) spec <> " = " <> ownerType spec,
             "  type FieldResult " <> (.tag) spec <> " = " <> (.result) spec,
             "  fieldShapeId _ = " <> tshow (unCanonicalTypeId ((.canonical) spec)),
             "  projectFieldValue _ = " <> (.getter) spec
           ]
        <> renderExactProjection spec
        <> [ "",
             (.witness) spec <> " :: FieldWitness " <> (.tag) spec,
             (.witness) spec <> " = " <> witnessConstructor spec <> " @" <> (.tag) spec
           ]
    ownerType spec = renderReferenceOrDie importPlan (haskellTypeReference ((.owner) spec))
    renderRawGetter spec = case ((.rawGetter) spec, (.terminalNominal) spec) of
      (Just rawName, Just leaf) ->
        [ rawName <> " :: " <> ownerType spec <> " -> " <> renderReferenceOrDie importPlan (nominalLeafTypeReference ctx leaf),
          rawName <> " owner = " <> renderGetter spec,
          ""
        ]
      (Nothing, Nothing) -> []
      _ -> error "structural projection raw getter and terminal nominal disagree"
    witnessConstructor spec
      | isExactProjection spec = "exactFieldWitness"
      | otherwise = "fieldWitness"
    isExactProjection spec = isJust spec.rootEnum || maybe False projectionLeafHasExactDomain ((.terminalNominal) spec)
    renderProjectionDomain spec = case (.terminalNominal) spec of
      Just NominalLeaf {kind = NominalIdLeaf prefix admission} ->
        [ projectionPatternName spec <> " :: TextPattern",
          projectionPatternName spec <> " = either (error . show) id (idDomainTextPattern (" <> idDomainContractExpression admission prefix <> "))",
          ""
        ]
      _ -> []
    renderExactProjection spec
      | Just (shapeModule, entries) <- spec.rootEnum =
          [ "",
            "instance ExactFieldProjection " <> spec.tag <> " where",
            "  fieldProjectionDomain _ = finiteProjectionDomain (" <> renderNonEmpty (map (tshow . snd) entries) <> ")",
            "  reconstructFieldOwner _ value = case value of"
          ]
            <> ["    " <> tshow wire <> " -> Just (bindingFromShape " <> bindingValue spec <> " " <> renderedConstructor shapeModule constructor <> ")" | (constructor, wire) <- entries]
            <> ["    _ -> Nothing"]
    renderExactProjection spec = case (.terminalNominal) spec of
      Just leaf
        | projectionLeafHasExactDomain leaf ->
            [ "",
              "instance ExactFieldProjection " <> (.tag) spec <> " where",
              "  fieldProjectionDomain _ = " <> projectionDomain spec leaf,
              "  reconstructFieldOwner _ value = do"
            ]
              <> map ("    " <>) (projectionNominalDecoder ctx importPlan leaf)
              <> [ "    let baseShape = bindingToShape " <> bindingValue spec <> " (snd (NonEmpty.head (fixtureCases " <> fixturesValue spec <> ")))",
                   "    pure (bindingFromShape " <> bindingValue spec <> " " <> renderProjectionReconstruction spec <> ")"
                 ]
      _ -> []
    projectionDomain spec leaf = case (.kind) leaf of
      NominalIdLeaf {} -> "textProjectionDomain " <> projectionPatternName spec
      NominalEnumLeaf constructors -> "finiteProjectionDomain (" <> renderNonEmpty (map (tshow . snd) (NE.toList constructors)) <> ")"
      NominalScalarLeaf {} -> error "nominal scalar reached exact structural projection rendering"
    bindingValue spec = renderReferenceOrDie importPlan (qualifiedValueReference ((.binding) spec))
    fixturesValue spec = renderReferenceOrDie importPlan (qualifiedValueReference ((.fixtures) spec))
    renderedConstructor shapeModule constructor = renderReferenceOrDie importPlan (HaskellReference shapeModule constructor ConstructorNamespace RequireQualified)
    projectionConstructorReferences spec
      | Just (shapeModule, entries) <- spec.rootEnum =
          [HaskellReference shapeModule constructor ConstructorNamespace RequireQualified | (constructor, _) <- entries]
    projectionConstructorReferences spec =
      [ HaskellReference shapeModuleName constructor ConstructorNamespace RequireQualified
      | (shapeModuleName, _selector) <- (.selectors) spec,
        let (constructor, _fields) = projectionRecord shapeModuleName
      ]
    projectionRecord shapeModuleName = case Map.lookup (MappedKey (lastSegment shapeModuleName)) ((.declarations) graph) of
      Just (ResolvedStructural _ (RRecord constructor _ fields)) -> (constructor, fields)
      _ -> error "structural projection path owner is not a record"
    renderProjectionReconstruction spec = rebuild 0 "baseShape" ((.selectors) spec)
      where
        rebuild _ _ [] = error "cannot reconstruct an empty structural projection path"
        rebuild depth shape ((shapeModuleName, selected) : remaining) =
          "(case "
            <> shape
            <> " of "
            <> constructorName
            <> " "
            <> T.unwords patterns
            <> " -> "
            <> constructorName
            <> " "
            <> T.unwords arguments
            <> ")"
          where
            (constructor, fields) = projectionRecord shapeModuleName
            constructorName =
              renderReferenceOrDie importPlan (HaskellReference shapeModuleName constructor ConstructorNamespace RequireQualified)
            variables = ["projectionField" <> tshow' depth <> "_" <> tshow' index | index <- [0 .. length fields - 1]]
            selectedIndex = fromMaybe (error "structural projection selector disappeared") (findIndex ((== selected) . (.haskell)) fields)
            selectedVariable = variables !! selectedIndex
            patterns =
              [ if index == selectedIndex && null remaining then "_" else variable
              | (index, variable) <- zip [0 ..] variables
              ]
            replacement = case remaining of
              [] -> "fieldValue"
              _ -> rebuild (depth + 1) selectedVariable remaining
            arguments =
              [ if index == selectedIndex then replacement else variable
              | (index, variable) <- zip [0 ..] variables
              ]
    renderGetter spec =
      foldl
        ( \value (_shapeModuleName, selector) ->
            "(" <> value <> ")." <> selector
        )
        ("bindingToShape " <> renderReferenceOrDie importPlan (qualifiedValueReference ((.binding) spec)) <> " owner")
        ((.selectors) spec)
    renderProjectionGetter spec
      | Just (shapeModule, entries) <- spec.rootEnum =
          "case " <> renderGetter spec <> " of " <> T.intercalate "; " [renderedConstructor shapeModule constructor <> " -> " <> tshow wire | (constructor, wire) <- entries]
    renderProjectionGetter spec = case (.terminalNominal) spec of
      Nothing -> renderGetter spec
      Just leaf -> case (.rawGetter) spec of
        Just rawName -> projectionNominalEncoder ctx importPlan leaf <> " (" <> rawName <> " owner)"
        Nothing -> error "nominal structural projection has no raw getter"

projectionPatternName :: StructuralProjection -> Text
projectionPatternName spec = lowerFirst ((.tag) spec) <> "DomainPattern"

projectionLeafHasExactDomain :: NominalLeaf -> Bool
projectionLeafHasExactDomain leaf = projectionLeafIsId leaf || projectionLeafIsEnum leaf

projectionLeafIsId :: NominalLeaf -> Bool
projectionLeafIsId NominalLeaf {kind = NominalIdLeaf {}} = True
projectionLeafIsId _ = False

projectionLeafIsEnum :: NominalLeaf -> Bool
projectionLeafIsEnum NominalLeaf {kind = NominalEnumLeaf {}} = True
projectionLeafIsEnum _ = False

projectionLeafIsConsumer :: NominalLeaf -> Bool
projectionLeafIsConsumer NominalLeaf {ownership = ConsumerLeaf {}} = True
projectionLeafIsConsumer _ = False

projectionLeafIsConsumerId :: NominalLeaf -> Bool
projectionLeafIsConsumerId NominalLeaf {kind = NominalIdLeaf {}, ownership = ConsumerLeaf {}} = True
projectionLeafIsConsumerId _ = False

projectionNominalReferences :: Context -> NominalLeaf -> [HaskellReference]
projectionNominalReferences ctx leaf = case ((.kind) leaf, (.ownership) leaf) of
  (NominalIdLeaf {}, GeneratedLeaf) -> [generatedTextReference, generatedValueReference ("parse" <> (.name) leaf)]
  (NominalEnumLeaf constructors, GeneratedLeaf) ->
    generatedTextReference
      : [generatedConstructorReference constructor | (constructor, _) <- NE.toList constructors]
  (NominalIdLeaf {}, ConsumerLeaf binding) -> [qualifiedValueReference ((.binding) binding)]
  (NominalEnumLeaf constructors, ConsumerLeaf binding) ->
    [ qualifiedValueReference ((.binding) binding),
      nominalRepresentationEncoderReference ctx nominal
    ]
      <> [nominalRepresentationConstructorReference ctx nominal constructor | (constructor, _) <- NE.toList constructors]
  (NominalScalarLeaf {}, ConsumerLeaf binding) -> [qualifiedValueReference ((.binding) binding)]
  (NominalScalarLeaf {}, GeneratedLeaf) -> error "generated nominal scalar reached structural projection planning"
  where
    nominal = resolvedNominalFromLeaf leaf
    generatedTextReference = HaskellReference (generatedNominalModule ctx) (nominalTextName nominal) ValueNamespace RequireQualified
    generatedValueReference occurrence = HaskellReference (generatedNominalModule ctx) occurrence ValueNamespace RequireQualified
    generatedConstructorReference occurrence = HaskellReference (generatedNominalModule ctx) occurrence ConstructorNamespace RequireQualified

projectionNominalDecoder :: Context -> HaskellImportPlan -> NominalLeaf -> [Text]
projectionNominalDecoder ctx importPlan leaf = case ((.kind) leaf, (.ownership) leaf) of
  (NominalIdLeaf {}, GeneratedLeaf) ->
    [ "fieldValue <- either (const Nothing) Just (" <> rendered (generatedValueReference ("parse" <> (.name) leaf)) <> " value)"
    ]
  (NominalIdLeaf prefix admission, ConsumerLeaf binding) ->
    [ "representation <- either (const Nothing) Just (" <> parseKindIdTextCall admission prefix "value" <> ")",
      "let fieldValue = nominalFromRepresentation " <> rendered (qualifiedValueReference ((.binding) binding)) <> " representation"
    ]
  (NominalEnumLeaf constructors, GeneratedLeaf) ->
    ["fieldValue <- case value of"]
      <> [ "  " <> tshow wire <> " -> Just " <> rendered (generatedConstructorReference constructor)
         | (constructor, wire) <- NE.toList constructors
         ]
      <> ["  _ -> Nothing"]
  (NominalEnumLeaf constructors, ConsumerLeaf binding) ->
    ["fieldValue <- case value of"]
      <> [ "  "
             <> tshow wire
             <> " -> Just (nominalFromRepresentation "
             <> rendered (qualifiedValueReference ((.binding) binding))
             <> " "
             <> rendered (nominalRepresentationConstructorReference ctx nominal constructor)
             <> ")"
         | (constructor, wire) <- NE.toList constructors
         ]
      <> ["  _ -> Nothing"]
  (NominalScalarLeaf {}, _) -> error "nominal scalar reached exact structural projection decoding"
  where
    nominal = resolvedNominalFromLeaf leaf
    generatedValueReference occurrence = HaskellReference (generatedNominalModule ctx) occurrence ValueNamespace RequireQualified
    generatedConstructorReference occurrence = HaskellReference (generatedNominalModule ctx) occurrence ConstructorNamespace RequireQualified
    rendered = renderReferenceOrDie importPlan

projectionNominalEncoder :: Context -> HaskellImportPlan -> NominalLeaf -> Text
projectionNominalEncoder ctx importPlan leaf = case ((.kind) leaf, (.ownership) leaf) of
  (NominalIdLeaf {}, GeneratedLeaf) -> rendered generatedTextReference
  (NominalEnumLeaf {}, GeneratedLeaf) -> rendered generatedTextReference
  (NominalIdLeaf {}, ConsumerLeaf binding) ->
    "(KindID.toText . nominalToRepresentation " <> rendered (qualifiedValueReference ((.binding) binding)) <> ")"
  (NominalEnumLeaf {}, ConsumerLeaf binding) ->
    "("
      <> rendered (nominalRepresentationEncoderReference ctx nominal)
      <> " . nominalToRepresentation "
      <> rendered (qualifiedValueReference ((.binding) binding))
      <> ")"
  (NominalScalarLeaf {}, ConsumerLeaf binding) ->
    "(nominalToRepresentation " <> rendered (qualifiedValueReference ((.binding) binding)) <> ")"
  (NominalScalarLeaf {}, GeneratedLeaf) -> error "generated nominal scalar reached structural projection rendering"
  where
    nominal = resolvedNominalFromLeaf leaf
    generatedTextReference = HaskellReference (generatedNominalModule ctx) (nominalTextName nominal) ValueNamespace RequireQualified
    rendered = renderReferenceOrDie importPlan

resolveProjectionModules :: Context -> StructuralProjection -> StructuralProjection
resolveProjectionModules ctx spec =
  StructuralProjection
    { tag = spec.tag,
      witness = spec.witness,
      getter = spec.getter,
      rawGetter = spec.rawGetter,
      pointer = spec.pointer,
      owner = spec.owner,
      result = spec.result,
      canonical = spec.canonical,
      binding = spec.binding,
      fixtures = spec.fixtures,
      terminalNominal = spec.terminalNominal,
      rootEnum = fmap (\(marker, entries) -> (replaceModule marker, entries)) spec.rootEnum,
      selectors =
        [ (replaceModule marker, selector)
        | (marker, selector) <- spec.selectors
        ]
    }
  where
    replaceModule marker
      | Just name <- T.stripPrefix "__SHAPE__." marker = structuralShapeModule ctx name
      | otherwise = structuralShapeModule ctx (lastSegment marker)

haskellTypeReference :: HaskellSource -> HaskellReference
haskellTypeReference source =
  HaskellReference ((.moduleName) source) ((.valueType) source) TypeNamespace PreferUnqualified

qualifiedValueReference :: QualifiedValueName -> HaskellReference
qualifiedValueReference qualified =
  HaskellReference moduleName valueName ValueNamespace RequireQualified
  where
    (moduleName, valueName) = splitQualified (unQualifiedValueName qualified)

renderReferenceOrDie :: HaskellImportPlan -> HaskellReference -> Text
renderReferenceOrDie importPlan =
  either
    (error . ("validated Haskell reference failed: " <>) . show)
    id
    . renderPlannedReference importPlan

planImportsOrDie :: Text -> Set.Set Text -> Set.Set HaskellReference -> HaskellImportPlan
planImportsOrDie target localDeclarations =
  either
    (error . ("validated Haskell import planning failed: " <>) . show)
    id
    . planHaskellImports
      ImportEnvironment
        { targetModule = target,
          localNames = localDeclarations,
          reservedQualifiers = rendererReservedQualifiers
        }

rendererReservedQualifiers :: Set.Set Text
rendererReservedQualifiers =
  Set.fromList
    [ "Aeson",
      "AesonKey",
      "AesonKeyMap",
      "B",
      "GeneratedNominals",
      "Holes",
      "K",
      "Key",
      "KeyMap",
      "KindID",
      "Map",
      "NominalProjections",
      "NonEmpty",
      "S",
      "Set",
      "StructuralProjections",
      "T"
    ]

splitQualified :: Text -> (Text, Text)
splitQualified value =
  let (prefix, name) = T.breakOnEnd "." value
   in (T.dropEnd 1 prefix, name)

lastSegment :: Text -> Text
lastSegment = snd . T.breakOnEnd "."

-- | Emit all modules for one aggregate. The 'Spec' is needed for the shared
-- id\/enum declarations.
scaffoldAggregate :: Context -> Spec -> Aggregate -> [ScaffoldModule]
scaffoldAggregate ctx spec = scaffoldAggregateForService ctx (legacyCheckedService spec)

-- | Emit all modules for one aggregate after selecting the effective semantic
-- contract. This is the normal source/workspace generation entry point.
scaffoldAggregateForService :: Context -> CheckedService -> Aggregate -> [ScaffoldModule]
scaffoldAggregateForService ctx service agg =
  [ genModule a "Domain" (emitDomain a),
    genModule a "Codec" (emitCodec a)
  ]
    ++ ( if hasVersion2Ownership a
           then
             [ genModule a "Transducer" (emitGeneratedTransducer a),
               genModule a "BehaviorContract" (emitBehaviorContract a),
               behaviorHoleModule a
             ]
           else []
       )
    ++ [ genModule a "EventStream" (emitEventStream a),
         genModule a "Projection" (emitProjection a)
       ]
    ++ [holeModule a (emitHoles a) | aggregateNeedsHoleModule a]
  where
    a = resolveAggForService ctx service agg

aggregateNeedsHoleModule :: Agg -> Bool
aggregateNeedsHoleModule aggregate
  | hasVersion2Ownership aggregate = not (null (version2HoleExports aggregate))
  | otherwise = True

-- | The generated behavioral contract is deliberately separate from both the
-- authoritative transducer and the create-once witness list.  Regeneration can
-- replace this module freely while stale textual keys in @BehaviorHoles@ keep
-- compiling and are reported by reconciliation.
emitBehaviorContract :: Agg -> Text
emitBehaviorContract aggregate =
  nl $
    renderGeneratedLanguagePragmas [ExtOverloadedLabels | not (null ((.regs) aggregate))]
      <> [ generatedBanner,
           "module " <> (.genPrefix) aggregate <> ".BehaviorContract",
           "  ( BehaviorKey (..)",
           "  , unBehaviorKey",
           "  , ObligationKind (..)",
           "  , EvidenceLevel (..)",
           "  , GuardCoverage (..)",
           "  , BehaviorRequirement (..)",
           "  , RejectionClass (..)",
           "  , LiveExpectation (..)",
           "  , BehaviorWitness (..)",
           "  , BehaviorFailure (..)",
           "  , BehaviorConformanceReport (..)",
           "  , behaviorRequirements",
           "  , behaviorCoverageReport",
           "  , behaviorObligationReport",
           "  , behaviorConformancePassed",
           "  , behaviorConformancePassedWith",
           "  , renderBehaviorConformanceText",
           "  , behaviorConformanceRows",
           "  ) where",
           "",
           "import " <> (.genPrefix) aggregate <> ".Codec (encode" <> name <> "Event, parse" <> name <> "Event, " <> valueStem <> "Codec)",
           "import " <> (.genPrefix) aggregate <> ".Domain",
           "import " <> (.genPrefix) aggregate <> ".Transducer (" <> valueStem <> "Transducer)",
           "import " <> contextGeneratedPrefix ((.context) aggregate) <> ".BehaviorSourceMap qualified as BehaviorSourceMap"
         ]
      <> outcomeBehaviorImports
      <> [ "import Data.Aeson (ToJSON (..), object, (.=))",
           "import Data.List (sortOn)",
           "import Data.List.NonEmpty (NonEmpty)",
           "import Data.List.NonEmpty qualified as NonEmpty",
           "import Data.Map.Strict qualified as Map",
           "import Data.Text (Text)",
           "import Data.Text qualified as T",
           "import Keiki.Core qualified as K (" <> T.intercalate ", " behaviorCoreImports <> ")",
           "import Keiro.Codec qualified as Codec (Codec (eventType), EventType (..))",
           "",
           "newtype BehaviorKey = BehaviorKey { unBehaviorKey :: Text }",
           "  deriving stock (Eq, Ord, Show)",
           "",
           "unBehaviorKey :: BehaviorKey -> Text",
           "unBehaviorKey (BehaviorKey value) = value",
           "",
           "data ObligationKind = LiveTransition | RequiredRejection | ReplayTransition",
           "  deriving stock (Eq, Ord, Show)",
           "",
           "data EvidenceLevel = GeneratedAuthoritative | HoleWitnessed | LegacyRuntimeWitness",
           "  deriving stock (Eq, Ord, Show)",
           "",
           "data GuardCoverage = GuardTotal | GuardPartial | GuardUnknown | GuardNotApplicable",
           "  deriving stock (Eq, Ord, Show)",
           "",
           "data BehaviorRequirement = BehaviorRequirement",
           "  { requirementKey :: !BehaviorKey",
           "  , requirementKind :: !ObligationKind",
           "  , requirementEvidence :: !EvidenceLevel",
           "  , requirementGuardCoverage :: !GuardCoverage",
           "  , requirementSource :: !" <> (.vertexType) aggregate,
           "  , requirementCommandName :: !Text",
           "  , requirementExpectedEdge :: !(Maybe (K.EdgeRef " <> (.vertexType) aggregate <> "))",
           "  , requirementTarget :: !(Maybe " <> (.vertexType) aggregate <> ")",
           "  , requirementEventKinds :: ![Text]",
           "  }",
           "  deriving stock (Eq, Show)",
           "",
           "data RejectionClass = RejectNoOutgoingEdges | RejectNoMatchingEdge",
           "  deriving stock (Eq, Show)",
           "",
           "data LiveExpectation",
           "  = Emits (NonEmpty " <> name <> "Event)",
           "  | Rejects RejectionClass"
         ]
      <> outcomeExpectationConstructors
      <> [ "  | NoOp",
           "  deriving stock (Eq, Show)",
           "",
           "data BehaviorWitness",
           "  = Pending BehaviorKey",
           "  | LiveWitness",
           "      { witnessKey :: BehaviorKey",
           "      , witnessHistory :: [" <> name <> "Event]",
           "      , witnessCommand :: " <> name <> "Command",
           "      , witnessExpected :: LiveExpectation",
           "      }",
           "  | ReplayWitness",
           "      { witnessKey :: BehaviorKey",
           "      , witnessHistoryPrefix :: [" <> name <> "Event]",
           "      , witnessObservedChunk :: [" <> name <> "Event]",
           "      }",
           "  deriving stock (Eq, Show)",
           "",
           "data BehaviorFailure = BehaviorFailure",
           "  { failureKey :: !BehaviorKey",
           "  , failureSubject :: !Text",
           "  , failureCode :: !Text",
           "  , failureDetail :: !Text",
           "  }",
           "  deriving stock (Eq, Show)",
           "",
           "instance ToJSON BehaviorFailure where",
           "  toJSON behaviorFailure = object",
           "    [ \"key\" .= unBehaviorKey behaviorFailure.failureKey",
           "    , \"subject\" .= behaviorFailure.failureSubject",
           "    , \"code\" .= behaviorFailure.failureCode",
           "    , \"detail\" .= behaviorFailure.failureDetail",
           "    ]",
           "",
           "data BehaviorConformanceReport = BehaviorConformanceReport",
           "  { reportRequired :: ![BehaviorKey]",
           "  , reportFilled :: ![BehaviorKey]",
           "  , reportPending :: ![BehaviorKey]",
           "  , reportMissing :: ![BehaviorKey]",
           "  , reportDuplicate :: ![BehaviorKey]",
           "  , reportStale :: ![BehaviorKey]",
           "  , reportFailed :: ![BehaviorFailure]",
           "  , reportVerified :: ![BehaviorKey]",
           "  , reportUnverified :: ![BehaviorKey]",
           "  }",
           "  deriving stock (Eq, Show)",
           "",
           "instance ToJSON BehaviorConformanceReport where",
           "  toJSON report = object",
           "    [ \"schema\" .= (\"keiro/behavior-conformance/1\" :: Text)",
           "    , \"required\" .= keyTexts report.reportRequired",
           "    , \"filled\" .= keyTexts report.reportFilled",
           "    , \"pending\" .= keyTexts report.reportPending",
           "    , \"missing\" .= keyTexts report.reportMissing",
           "    , \"duplicate\" .= keyTexts report.reportDuplicate",
           "    , \"stale\" .= keyTexts report.reportStale",
           "    , \"failed\" .= report.reportFailed",
           "    , \"verified\" .= keyTexts report.reportVerified",
           "    , \"unverified\" .= keyTexts report.reportUnverified",
           "    ]",
           "",
           "behaviorRequirements :: [BehaviorRequirement]",
           "behaviorRequirements ="
         ]
      <> renderBehaviorRequirementList aggregate
      <> [ "",
           "behaviorCoverageReport :: [BehaviorWitness] -> BehaviorConformanceReport",
           "behaviorCoverageReport = coverageReportFor behaviorRequirements",
           "",
           "-- | Execute one required obligation and the witnesses carrying its key.",
           "-- Hole-owned initial harness probes use the consumer's history-backed evidence.",
           "behaviorObligationReport :: BehaviorKey -> [BehaviorWitness] -> BehaviorConformanceReport",
           "behaviorObligationReport key witnesses =",
           "  coverageReportFor",
           "    [requirement | requirement <- behaviorRequirements, requirement.requirementKey == key]",
           "    [witness | witness <- witnesses, behaviorWitnessKey witness == key]",
           "",
           "coverageReportFor :: [BehaviorRequirement] -> [BehaviorWitness] -> BehaviorConformanceReport",
           "coverageReportFor requirements witnesses =",
           "  BehaviorConformanceReport",
           "    { reportRequired = sortedKeys (Map.keys requiredByKey)",
           "    , reportFilled = sortedKeys [key | (key, [witness]) <- Map.toList witnessGroups, Map.member key requiredByKey, not (isPending witness)]",
           "    , reportPending = sortedKeys [key | (key, rows) <- Map.toList witnessGroups, Map.member key requiredByKey, any isPending rows]",
           "    , reportMissing = sortedKeys [key | key <- Map.keys requiredByKey, Map.notMember key witnessGroups]",
           "    , reportDuplicate = sortedKeys [key | (key, rows) <- Map.toList witnessGroups, length rows > 1]",
           "    , reportStale = sortedKeys [key | key <- Map.keys witnessGroups, Map.notMember key requiredByKey]",
           "    , reportFailed = sortOn (unBehaviorKey . (.failureKey)) failures",
           "    , reportVerified = sortedKeys [requirement.requirementKey | (requirement, Right ()) <- executions, proofStrength requirement]",
           "    , reportUnverified = sortedKeys [requirement.requirementKey | (requirement, Right ()) <- executions, not (proofStrength requirement)]",
           "    }",
           " where",
           "  requiredByKey = Map.fromList [(requirement.requirementKey, requirement) | requirement <- requirements]",
           "  witnessGroups = Map.fromListWith (flip (<>)) [(behaviorWitnessKey witness, [witness]) | witness <- witnesses]",
           "  executions =",
           "    [ (requirement, runWitness requirement witness)",
           "    | (key, [witness]) <- Map.toList witnessGroups",
           "    , not (isPending witness)",
           "    , Just requirement <- [Map.lookup key requiredByKey]",
           "    ]",
           "  failures = [behaviorFailure | (_, Left behaviorFailure) <- executions]",
           "",
           "behaviorConformancePassed :: BehaviorConformanceReport -> Bool",
           "behaviorConformancePassed = behaviorConformancePassedWith False",
           "",
           "behaviorConformancePassedWith :: Bool -> BehaviorConformanceReport -> Bool",
           "behaviorConformancePassedWith failOnUnverified report =",
           "  null report.reportPending",
           "    && null report.reportMissing",
           "    && null report.reportDuplicate",
           "    && null report.reportStale",
           "    && null report.reportFailed",
           "    && (not failOnUnverified || null report.reportUnverified)",
           "",
           "renderBehaviorConformanceText :: BehaviorConformanceReport -> Text",
           "renderBehaviorConformanceText report = T.unlines",
           "  [ \"behavior conformance: " <> name <> "\"",
           "  , \"schema: keiro/behavior-conformance/1\"",
           "  , countLine \"required\" report.reportRequired",
           "  , countLine \"filled\" report.reportFilled",
           "  , countLine \"pending\" report.reportPending",
           "  , countLine \"missing\" report.reportMissing",
           "  , countLine \"duplicate\" report.reportDuplicate",
           "  , countLine \"stale\" report.reportStale",
           "  , \"failed: \" <> tshow (length report.reportFailed)",
           "  , countLine \"verified\" report.reportVerified",
           "  , countLine \"unverified\" report.reportUnverified",
           "  ] <> T.unlines [\"FAIL \" <> unBehaviorKey behaviorFailure.failureKey <> \" \" <> behaviorFailure.failureSubject <> \" [\" <> behaviorFailure.failureCode <> \"] \" <> behaviorFailure.failureDetail | behaviorFailure <- report.reportFailed]",
           "",
           "-- | One single-line check row per pending, missing, duplicate, and stale key",
           "-- and per failed witness, then one summary row carrying the report policy.",
           "-- Unverified keys are not failures under 'behaviorConformancePassed'.",
           "behaviorConformanceRows :: BehaviorConformanceReport -> [(Text, Bool)]",
           "behaviorConformanceRows report =",
           "  keyRows \"pending\" report.reportPending",
           "    <> keyRows \"missing\" report.reportMissing",
           "    <> keyRows \"duplicate\" report.reportDuplicate",
           "    <> keyRows \"stale\" report.reportStale",
           "    <> [(\"failed/\" <> unBehaviorKey behaviorFailure.failureKey <> \" \" <> behaviorFailure.failureSubject <> \" [\" <> behaviorFailure.failureCode <> \"] \" <> behaviorFailure.failureDetail, False) | behaviorFailure <- report.reportFailed]",
           "    <> [(summary, behaviorConformancePassed report)]",
           " where",
           "  keyRows category keys = [(category <> \"/\" <> unBehaviorKey key, False) | key <- keys]",
           "  summary =",
           "    \"summary\"",
           "      <> countField \"required\" report.reportRequired",
           "      <> countField \"filled\" report.reportFilled",
           "      <> countField \"pending\" report.reportPending",
           "      <> countField \"missing\" report.reportMissing",
           "      <> countField \"duplicate\" report.reportDuplicate",
           "      <> countField \"stale\" report.reportStale",
           "      <> \" failed=\" <> tshow (length report.reportFailed)",
           "      <> countField \"verified\" report.reportVerified",
           "      <> countField \"unverified\" report.reportUnverified",
           "  countField label values = \" \" <> label <> \"=\" <> tshow (length values)",
           "",
           "runWitness :: BehaviorRequirement -> BehaviorWitness -> Either BehaviorFailure ()",
           "runWitness requirement witness = case witness of",
           "  Pending _ -> failure requirement \"pending\" \"witness is still Pending\"",
           "  LiveWitness _ history command expectation -> runLive requirement history command expectation",
           "  ReplayWitness _ prefix chunk -> runReplay requirement prefix chunk",
           "",
           "runLive :: BehaviorRequirement -> [" <> name <> "Event] -> " <> name <> "Command -> LiveExpectation -> Either BehaviorFailure ()",
           "runLive requirement history command expectation = do",
           "  settled <- settleHistory requirement \"history\" history",
           "  ensure requirement (K.replaySuccessState settled == requirement.requirementSource) \"history-wrong-source\" \"history does not settle at the required source vertex\"",
           "  ensure requirement (commandKind command == requirement.requirementCommandName) \"command-mismatch\" \"witness command constructor does not match the required state/command cell\"",
           "  case requirement.requirementKind of",
           "    ReplayTransition -> failure requirement \"witness-kind\" \"a replay-only requirement needs ReplayWitness\"",
           "    RequiredRejection -> runRejection requirement (K.replaySuccessState settled, K.replaySuccessRegs settled) command expectation",
           "    LiveTransition -> runAcceptance requirement (K.replaySuccessState settled, K.replaySuccessRegs settled) command expectation",
           "",
           "runRejection :: BehaviorRequirement -> (" <> (.vertexType) aggregate <> ", K.RegFile " <> name <> "Regs) -> " <> name <> "Command -> LiveExpectation -> Either BehaviorFailure ()",
           "runRejection requirement seed command expectation = case expectation of",
           "  Emits _ -> failure requirement \"expectation-kind\" \"a rejection requirement cannot expect emitted events\""
         ]
      <> outcomeGenericRejectionCases
      <> [ "  NoOp -> failure requirement \"expectation-kind\" \"a rejection requirement cannot expect an accepted no-op\"",
           "  Rejects expectedClass -> case K.stepDetailedEither " <> valueStem <> "Transducer seed command of",
           "    Left K.NoOutgoingEdges {} -> ensure requirement (expectedClass == RejectNoOutgoingEdges) \"rejection-class\" \"expected NoMatchingEdge but runtime returned NoOutgoingEdges\"",
           "    Left K.NoMatchingEdge {} -> ensure requirement (expectedClass == RejectNoMatchingEdge) \"rejection-class\" \"expected NoOutgoingEdges but runtime returned NoMatchingEdge\"",
           "    Left K.AmbiguousEdges {} -> failure requirement \"ambiguous-edges\" \"AmbiguousEdges can never satisfy a rejection witness\"",
           "    Right _ -> failure requirement \"unexpected-acceptance\" \"runtime accepted a command required to reject\"",
           "",
           "runAcceptance :: BehaviorRequirement -> (" <> (.vertexType) aggregate <> ", K.RegFile " <> name <> "Regs) -> " <> name <> "Command -> LiveExpectation -> Either BehaviorFailure ()",
           "runAcceptance requirement seed command expectation = case expectation of",
           "  Rejects _ -> failure requirement \"expectation-kind\" \"a live-transition requirement needs Emits or NoOp\""
         ]
      <> outcomeExactAcceptanceCases
      <> genericNoOpAcceptanceLines
      <> [ "  Emits expectedEvents -> case K.stepDetailedEither " <> valueStem <> "Transducer seed command of",
           "    Left stepFailure -> failure requirement \"unexpected-rejection\" (tshow stepFailure)",
           "    Right success -> do",
           "      checkAcceptedEnvelope requirement success",
           "      let expected = NonEmpty.toList expectedEvents",
           "          actual = K.stepSuccessOutputs success",
           "      ensure requirement (actual == expected) \"event-value-mismatch\" (\"runtime event values differ from the exact witness expectation; actual=\" <> tshow actual <> \" expected=\" <> tshow expected)",
           "      ensure requirement (map eventKind actual == requirement.requirementEventKinds) \"event-envelope-mismatch\" (\"runtime event kinds differ from the declared ordered envelope; actual=\" <> tshow (map eventKind actual) <> \" expected=\" <> tshow requirement.requirementEventKinds)",
           "      decoded <- either (failure requirement \"emitted-codec-decode\") Right (decodeEvents actual)",
           "      replayed <- case K.applyEventsDetailedEither " <> valueStem <> "Transducer seed decoded of",
           "        Left replayFailure -> failure requirement \"emitted-replay-failed\" (tshow replayFailure)",
           "        Right replaySuccess -> Right replaySuccess",
           "      ensure requirement (K.replaySuccessState replayed == K.stepSuccessState success) \"forward-replay-vertex\" \"decoded emissions replay to a different vertex\"",
           "      ensure requirement (regsEqual (K.replaySuccessRegs replayed) (K.stepSuccessRegs success)) \"forward-replay-registers\" \"decoded emissions replay to different registers\"",
           "      checkSingleAttribution requirement K.Live (length decoded) (K.replaySuccessTrace replayed)"
         ]
      <> outcomeSilentRunnerLines
      <> [ "",
           "checkAcceptedEnvelope :: BehaviorRequirement -> K.StepSuccess " <> name <> "Regs " <> (.vertexType) aggregate <> " " <> name <> "Event -> Either BehaviorFailure ()",
           "checkAcceptedEnvelope requirement success = do",
           "  ensure requirement (K.stepSuccessMode success == K.Live) \"forward-mode\" (\"forward execution selected a non-live edge; actual=\" <> tshow (K.stepSuccessMode success) <> \" expected=\" <> tshow K.Live)",
           "  ensure requirement (Just (K.stepSuccessEdge success) == requirement.requirementExpectedEdge) \"edge-attribution\" (\"runtime selected a different guarded sibling; actual=\" <> tshow (Just (K.stepSuccessEdge success)) <> \" expected=\" <> tshow requirement.requirementExpectedEdge)",
           "  ensure requirement (Just (K.stepSuccessState success) == requirement.requirementTarget) \"target-mismatch\" (\"runtime reached a different target vertex; actual=\" <> tshow (Just (K.stepSuccessState success)) <> \" expected=\" <> tshow requirement.requirementTarget)",
           "",
           "runReplay :: BehaviorRequirement -> [" <> name <> "Event] -> [" <> name <> "Event] -> Either BehaviorFailure ()",
           "runReplay requirement prefix chunk = case requirement.requirementKind of",
           "  ReplayTransition -> do",
           "    settled <- settleHistory requirement \"history-prefix\" prefix",
           "    ensure requirement (K.replaySuccessState settled == requirement.requirementSource) \"history-wrong-source\" \"history prefix does not settle at the replay edge source\"",
           "    ensure requirement (not (null chunk)) \"empty-replay-chunk\" \"a replay-only edge has no observable empty chunk\"",
           "    decoded <- either (failure requirement \"replay-chunk-codec-decode\") Right (decodeEvents chunk)",
           "    replayed <- case K.applyEventsDetailedEither " <> valueStem <> "Transducer (K.replaySuccessState settled, K.replaySuccessRegs settled) decoded of",
           "      Left replayFailure -> failure requirement \"replay-chunk-failed\" (tshow replayFailure)",
           "      Right replaySuccess -> Right replaySuccess",
           "    ensure requirement (Just (K.replaySuccessState replayed) == requirement.requirementTarget) \"target-mismatch\" (\"replay chunk reached a different target vertex; actual=\" <> tshow (Just (K.replaySuccessState replayed)) <> \" expected=\" <> tshow requirement.requirementTarget)",
           "    checkSingleAttribution requirement K.ReplayOnly (length decoded) (K.replaySuccessTrace replayed)",
           "  _ -> failure requirement \"witness-kind\" \"ReplayWitness supplied for a non-replay requirement\"",
           "",
           "checkSingleAttribution :: BehaviorRequirement -> K.EdgeMode -> Int -> [K.ReplayAttribution " <> (.vertexType) aggregate <> "] -> Either BehaviorFailure ()",
           "checkSingleAttribution requirement expectedMode eventCount trace = case trace of",
           "  [attribution] -> do",
           "    ensure requirement (Just (K.replayAttributionEdge attribution) == requirement.requirementExpectedEdge) \"replay-edge-attribution\" (\"replay selected a different edge; actual=\" <> tshow (Just (K.replayAttributionEdge attribution)) <> \" expected=\" <> tshow requirement.requirementExpectedEdge)",
           "    ensure requirement (K.replayAttributionMode attribution == expectedMode) \"replay-mode-attribution\" (\"replay selected the wrong live/replay-only phase; actual=\" <> tshow (K.replayAttributionMode attribution) <> \" expected=\" <> tshow expectedMode)",
           "    ensure requirement (K.replayAttributionSource attribution == requirement.requirementSource) \"replay-source-attribution\" (\"replay attribution starts at the wrong source; actual=\" <> tshow (K.replayAttributionSource attribution) <> \" expected=\" <> tshow requirement.requirementSource)",
           "    ensure requirement (Just (K.replayAttributionTarget attribution) == requirement.requirementTarget) \"replay-target-attribution\" (\"replay attribution ends at the wrong target; actual=\" <> tshow (Just (K.replayAttributionTarget attribution)) <> \" expected=\" <> tshow requirement.requirementTarget)",
           "    ensure requirement (K.replayAttributionSpan attribution == K.ReplayEventSpan 0 eventCount) \"replay-span-attribution\" (\"replay attribution did not consume the exact chunk; actual=\" <> tshow (K.replayAttributionSpan attribution) <> \" expected=\" <> tshow (K.ReplayEventSpan 0 eventCount))",
           "  _ -> failure requirement \"replay-trace-cardinality\" \"expected exactly one completed-edge attribution\"",
           "",
           "settleHistory :: BehaviorRequirement -> Text -> [" <> name <> "Event] -> Either BehaviorFailure (K.ReplaySuccess " <> name <> "Regs " <> (.vertexType) aggregate <> ")",
           "settleHistory requirement label history = do",
           "  decoded <- either (failure requirement (label <> \"-codec-decode\")) Right (decodeEvents history)",
           "  case K.applyEventsDetailedEither " <> valueStem <> "Transducer (" <> initialVertex aggregate <> ", initial" <> name <> "Regs) decoded of",
           "    Left replayFailure -> failure requirement (label <> \"-replay-failed\") (tshow replayFailure)",
           "    Right replaySuccess -> Right replaySuccess",
           "",
           "decodeEvents :: [" <> name <> "Event] -> Either Text [" <> name <> "Event]",
           "decodeEvents = traverse (\\event -> parse" <> name <> "Event (Codec.eventType " <> valueStem <> "Codec event) (encode" <> name <> "Event event))"
         ]
      <> renderCommandKind aggregate
      <> [ "",
           "eventKind :: " <> name <> "Event -> Text",
           "eventKind event = case Codec.eventType " <> valueStem <> "Codec event of Codec.EventType tag -> tag",
           "",
           "regsEqual :: K.RegFile " <> name <> "Regs -> K.RegFile " <> name <> "Regs -> Bool",
           regsEqualityExpression aggregate,
           "",
           "proofStrength :: BehaviorRequirement -> Bool",
           "proofStrength requirement =",
           "  requirement.requirementEvidence == GeneratedAuthoritative",
           "    && requirement.requirementGuardCoverage `elem` [GuardTotal, GuardNotApplicable]",
           "",
           "behaviorWitnessKey :: BehaviorWitness -> BehaviorKey",
           "behaviorWitnessKey witness = case witness of",
           "  Pending key -> key",
           "  LiveWitness { witnessKey = key } -> key",
           "  ReplayWitness { witnessKey = key } -> key",
           "",
           "isPending :: BehaviorWitness -> Bool",
           "isPending Pending {} = True",
           "isPending _ = False",
           "",
           "ensure :: BehaviorRequirement -> Bool -> Text -> Text -> Either BehaviorFailure ()",
           "ensure requirement condition code detail = if condition then Right () else failure requirement code detail",
           "failure :: BehaviorRequirement -> Text -> Text -> Either BehaviorFailure failed",
           "failure requirement code detail =",
           "  Left",
           "    ( BehaviorFailure",
           "        requirement.requirementKey",
           "        (tshow requirement.requirementSource <> \" x \" <> requirement.requirementCommandName <> \": \" <> kindPhrase <> \" (\" <> BehaviorSourceMap.renderBehaviorSourceLocation (unBehaviorKey requirement.requirementKey) <> \")\")",
           "        code",
           "        detail",
           "    )",
           " where",
           "  kindPhrase = case requirement.requirementKind of",
           "    LiveTransition -> \"live transition\"",
           "    RequiredRejection -> \"required rejection\"",
           "    ReplayTransition -> \"replay-only transition\"",
           "sortedKeys :: [BehaviorKey] -> [BehaviorKey]",
           "sortedKeys = sortOn unBehaviorKey",
           "keyTexts :: [BehaviorKey] -> [Text]",
           "keyTexts = map unBehaviorKey",
           "countLine :: Text -> [BehaviorKey] -> Text",
           "countLine label values = label <> \": \" <> tshow (length values)",
           "tshow :: Show value => value -> Text",
           "tshow = T.pack . show"
         ]
  where
    name = (.name) aggregate
    valueStem = lowerFirst name
    handlerName = valueStem <> "DomainCommandHandler"
    outcomeResultTypes = case (.domainOutcomeTypes) aggregate of
      Nothing -> []
      Just outcomeTypes -> [(.rejectionType) outcomeTypes, (.noOpType) outcomeTypes]
    outcomeImportPlan = eventStreamImportPlan aggregate outcomeResultTypes []
    outcomeGeneratedNominals = generatedNominalsInTypes outcomeResultTypes
    outcomeBehaviorImports = case (.domainOutcomeTypes) aggregate of
      Nothing -> []
      Just _ ->
        ["import " <> (.genPrefix) aggregate <> ".EventStream (" <> handlerName <> ")"]
          <> [ "import "
                 <> generatedNominalModule ((.context) aggregate)
                 <> " ("
                 <> T.intercalate ", " (map (.name) (stableNominals outcomeGeneratedNominals))
                 <> ")"
             | not (null outcomeGeneratedNominals)
             ]
          <> T.lines (renderPlannedImports outcomeImportPlan)
          <> ["import Keiro.Command (DomainCommandHandler (..), SilentCommandContext (..), SilentDomainDecision (..))"]
    outcomeExpectationConstructors = case (.domainOutcomeTypes) aggregate of
      Nothing -> []
      Just outcomeTypes ->
        [ "  | RejectedWith " <> renderDomainType outcomeImportPlan aggregate ((.rejectionType) outcomeTypes),
          "  | NoOpWith " <> renderDomainType outcomeImportPlan aggregate ((.noOpType) outcomeTypes)
        ]
    outcomeGenericRejectionCases = case (.domainOutcomeTypes) aggregate of
      Nothing -> []
      Just _ ->
        [ "  RejectedWith _ -> failure requirement \"expectation-kind\" \"an unmatched-command rejection cannot expect a selected domain rejection\"",
          "  NoOpWith _ -> failure requirement \"expectation-kind\" \"an unmatched-command rejection cannot expect a selected domain no-op\""
        ]
    genericNoOpAcceptanceLines = case (.domainOutcomeTypes) aggregate of
      Just _ -> ["  NoOp -> failure requirement \"expectation-kind\" \"an outcome-enabled transition requires RejectedWith or NoOpWith exact reason evidence\""]
      Nothing ->
        [ "  NoOp -> case K.stepDetailedEither " <> valueStem <> "Transducer seed command of",
          "    Left stepFailure -> failure requirement \"unexpected-rejection\" (tshow stepFailure)",
          "    Right success -> do",
          "      checkAcceptedEnvelope requirement success",
          "      ensure requirement (null (K.stepSuccessOutputs success)) \"noop-emitted\" \"NoOp emitted one or more events\"",
          "      ensure requirement (K.stepSuccessState success == fst seed) \"noop-vertex-change\" \"NoOp changed the control vertex\"",
          "      ensure requirement (regsEqual (K.stepSuccessRegs success) (snd seed)) \"noop-register-change\" \"NoOp changed one or more registers\""
        ]
    outcomeExactAcceptanceCases = case (.domainOutcomeTypes) aggregate of
      Nothing -> []
      Just _ ->
        [ "  RejectedWith expectedReason -> do",
          "    decision <- runSilentDecision requirement seed command",
          "    case decision of",
          "      SilentRejected actualReason -> ensure requirement (actualReason == expectedReason) \"domain-rejection-reason\" (\"selected rejection reason differs; actual=\" <> tshow actualReason <> \" expected=\" <> tshow expectedReason)",
          "      SilentNoOp actualReason -> failure requirement \"domain-outcome-kind\" (\"expected a selected rejection but classifier returned no-op \" <> tshow actualReason)",
          "  NoOpWith expectedReason -> do",
          "    decision <- runSilentDecision requirement seed command",
          "    case decision of",
          "      SilentRejected actualReason -> failure requirement \"domain-outcome-kind\" (\"expected a selected no-op but classifier returned rejection \" <> tshow actualReason)",
          "      SilentNoOp actualReason -> ensure requirement (actualReason == expectedReason) \"domain-noop-reason\" (\"selected no-op reason differs; actual=\" <> tshow actualReason <> \" expected=\" <> tshow expectedReason)"
        ]
    outcomeSilentRunnerLines = case (.domainOutcomeTypes) aggregate of
      Nothing -> []
      Just outcomeTypes ->
        [ "",
          "runSilentDecision",
          "  :: BehaviorRequirement",
          "  -> (" <> (.vertexType) aggregate <> ", K.RegFile " <> name <> "Regs)",
          "  -> " <> name <> "Command",
          "  -> Either BehaviorFailure (SilentDomainDecision " <> renderDomainType outcomeImportPlan aggregate ((.rejectionType) outcomeTypes) <> " " <> renderDomainType outcomeImportPlan aggregate ((.noOpType) outcomeTypes) <> ")",
          "runSilentDecision requirement seed command = case K.stepDetailedEither " <> valueStem <> "Transducer seed command of",
          "  Left stepFailure -> failure requirement \"unexpected-rejection\" (tshow stepFailure)",
          "  Right success -> do",
          "    checkAcceptedEnvelope requirement success",
          "    ensure requirement (null (K.stepSuccessOutputs success)) \"silent-emitted\" \"typed silent outcome emitted one or more events\"",
          "    ensure requirement (K.stepSuccessState success == fst seed) \"silent-vertex-change\" \"typed silent outcome changed the control vertex\"",
          "    ensure requirement (regsEqual (K.stepSuccessRegs success) (snd seed)) \"silent-register-change\" \"typed silent outcome changed one or more registers\"",
          "    case " <> handlerName <> " of",
          "      DomainCommandHandler _ classify ->",
          "        Right (classify (SilentCommandContext (fst seed) (snd seed) command (K.stepSuccessEdge success)))"
        ]
    behaviorCoreImports =
      [ "EdgeMode (..)",
        "EdgeRef (..)",
        "RegFile",
        "ReplayAttribution (..)",
        "ReplayEventSpan (..)",
        "ReplaySuccess (..)",
        "StepFailure (..)",
        "StepSuccess (..)",
        "applyEventsDetailedEither",
        "stepDetailedEither"
      ]
        <> ["(!)" | not (null ((.regs) aggregate))]

renderCommandKind :: Agg -> [Text]
renderCommandKind aggregate = case (.commands) aggregate of
  [] -> ["", "commandKind :: " <> (.name) aggregate <> "Command -> Text", "commandKind _ = \"\""]
  commands ->
    [ "",
      "commandKind :: " <> (.name) aggregate <> "Command -> Text",
      "commandKind command = case command of"
    ]
      <> ["  " <> (.name) command <> " _ -> " <> tshow ((.name) command) | command <- commands]

renderBehaviorRequirementList :: Agg -> [Text]
renderBehaviorRequirementList aggregate =
  case behaviorRequirementsFor aggregate of
    [] -> ["  []"]
    requirements ->
      concat
        [ render index requirement
        | (index, requirement) <- zip [0 ..] requirements
        ]
        <> ["  ]"]
  where
    render index requirement =
      [ (if index == (0 :: Int) then "  [ -- " else "  , -- ") <> behaviorRequirementLabel aggregate requirement,
        "    BehaviorRequirement",
        "      { requirementKey = BehaviorKey " <> tshow (Behavior.unBehaviorKey ((.key) requirement)),
        "      , requirementKind = " <> T.pack (show ((.kind) requirement)),
        "      , requirementEvidence = " <> T.pack (show ((.evidence) requirement)),
        "      , requirementGuardCoverage = " <> T.pack (show ((.guardCoverage) requirement)),
        "      , requirementSource = " <> vertexCtor aggregate ((.source) requirement),
        "      , requirementCommandName = " <> tshow ((.command) requirement),
        "      , requirementExpectedEdge = " <> edgeExpr aggregate requirement,
        "      , requirementTarget = " <> maybe "Nothing" (\target -> "Just " <> vertexCtor aggregate target) ((.target) requirement),
        "      , requirementEventKinds = " <> renderBehaviorTextList ((.events) requirement),
        "      }"
      ]

behaviorRequirementLabel :: Agg -> Behavior.BehaviorRequirement -> Text
behaviorRequirementLabel aggregate requirement =
  vertexCtor aggregate ((.source) requirement)
    <> " x "
    <> (.command) requirement
    <> ": "
    <> ( case (.kind) requirement of
           Behavior.LiveTransition -> "live transition"
           Behavior.RequiredRejection -> "required rejection"
           Behavior.ReplayTransition -> "replay-only transition"
       )

edgeExpr :: Agg -> Behavior.BehaviorRequirement -> Text
edgeExpr aggregate requirement = case (.kind) requirement of
  Behavior.RequiredRejection -> "Nothing"
  _ -> case behaviorEdgeIndex aggregate requirement of
    Nothing -> error ("required behavior transition missing from resolved aggregate: " <> T.unpack ((.canonical) requirement))
    Just edgeIndex ->
      "(Just (K.EdgeRef "
        <> vertexCtor aggregate ((.source) requirement)
        <> " "
        <> tshow' edgeIndex
        <> "))"

behaviorEdgeIndex :: Agg -> Behavior.BehaviorRequirement -> Maybe Int
behaviorEdgeIndex aggregate requirement = case (.origin) requirement of
  Behavior.RejectionRequirementOrigin {} -> Nothing
  Behavior.TransitionRequirementOrigin originAggregate (SourceIndex.TransitionOrdinal ordinal) -> do
    -- The keiki edge index is the shared layout rule the transducer builder
    -- and the topology export both use ('transitionLayout').
    entry <- case drop ordinal (transitionLayout ((.transitions) aggregate)) of
      candidate : _ -> Just candidate
      [] -> Nothing
    let transition = (.transition) entry
    if originAggregate == (.name) aggregate
      && (.source) transition == (.source) requirement
      && (.command) transition == (.command) requirement
      then Just ((.outgoingIndex) entry)
      else Nothing

behaviorRequirementsFor :: Agg -> [Behavior.BehaviorRequirement]
behaviorRequirementsFor aggregate =
  case Behavior.deriveAggregateBehaviorRequirements ((.spec) aggregate) ((.aggregate) aggregate) of
    Left derivationError -> error ("validated aggregate failed behavior derivation: " <> show derivationError)
    Right requirements -> sortOn (.key) requirements

renderBehaviorTextList :: [Text] -> Text
renderBehaviorTextList values = "[" <> T.intercalate ", " (map tshow values) <> "]"

regsEqualityExpression :: Agg -> Text
regsEqualityExpression aggregate = case (.regs) aggregate of
  [] -> "regsEqual _ _ = True"
  registers ->
    "regsEqual left right = "
      <> T.intercalate
        " && "
        [ "(left K.! #" <> (.name) register <> ") == (right K.! #" <> (.name) register <> ")"
        | register <- registers
        ]

behaviorHoleModule :: Agg -> ScaffoldModule
behaviorHoleModule aggregate =
  ScaffoldModule
    { path = T.unpack (T.replace "." "/" ((.holePrefix) aggregate) <> "/BehaviorHoles.hs"),
      text = emitBehaviorHoles aggregate,
      kind = HoleStub,
      origin = nodeOrigin "aggregate behavior witnesses" ((.name) aggregate) ((.loc) aggregate)
    }

emitBehaviorHoles :: Agg -> Text
emitBehaviorHoles aggregate =
  nl $
    [ "-- Consumer-owned behavioral witnesses. Created once; never overwritten.",
      "module " <> (.holePrefix) aggregate <> ".BehaviorHoles (behaviorWitnesses) where",
      "",
      "import " <> (.genPrefix) aggregate <> ".BehaviorContract",
      "",
      "behaviorWitnesses :: [BehaviorWitness]",
      "behaviorWitnesses ="
    ]
      <> case behaviorRequirementsFor aggregate of
        [] -> ["  []"]
        requirements ->
          [ (if index == (0 :: Int) then "  [ " else "  , ")
              <> "Pending (BehaviorKey "
              <> tshow (Behavior.unBehaviorKey ((.key) requirement))
              <> ") -- "
              <> behaviorRequirementLabel aggregate requirement
          | (index, requirement) <- zip [0 ..] requirements
          ]
            <> ["  ]"]

-- | Emit the context-wide replay-audit target assembly.
--
-- There is one existential target per aggregate declaration. Process saga
-- aggregates are ordinary aggregate nodes referenced by 'SagaRef', so they are
-- included by the same single source of truth rather than being duplicated from
-- the process declaration.
scaffoldReplayAudit :: Context -> Spec -> [ScaffoldModule]
scaffoldReplayAudit ctx spec
  | null aggregates = []
  | otherwise =
      [ ScaffoldModule
          { path = T.unpack (T.replace "." "/" moduleName <> ".hs"),
            text = emitReplayAudit,
            kind = Generated,
            origin = "context " <> (.context) spec <> " replay-audit assembly"
          }
      ]
  where
    aggregates = [aggregate | NAggregate aggregate <- (.nodes) spec]
    moduleName = contextGeneratedPrefix ctx <> ".ReplayAudit"
    emitReplayAudit =
      nl $
        renderGeneratedLanguagePragmas []
          <> [ generatedBanner,
               "--",
               "-- Deployment contract:",
               "--   * replay-neutral diff: no data audit is required;",
               "--   * affected diff: run AuditTargeted with the emitted affected set",
               "--     against a production copy under the candidate binary;",
               "--   * one-time runtime cutover: run AuditFull;",
               "--   * any non-zero audit exit blocks deployment.",
               "module " <> moduleName <> " (auditTargets) where",
               ""
             ]
          ++ [ "import " <> genPrefixFor ctx ((.name) aggregate) <> ".EventStream qualified as " <> (.name) aggregate
             | aggregate <- aggregates
             ]
          ++ [ "import Keiro.ReplayAudit (AuditTarget (..), SomeAuditTarget (..), streamInCategory)",
               "import Keiro.Stream qualified as Stream",
               "",
               "auditTargets :: [SomeAuditTarget]",
               "auditTargets ="
             ]
          ++ concat
            [ [ if index == (0 :: Int) then "  [ SomeAuditTarget" else "  , SomeAuditTarget",
                "      AuditTarget",
                "        { eventStream = " <> aggregateName <> "." <> lowerFirst aggregateName <> "EventStream",
                "        , category = Stream.categoryText " <> aggregateName <> "." <> lowerFirst aggregateName <> "Category",
                "        , mkStream = streamInCategory (Stream.categoryText " <> aggregateName <> "." <> lowerFirst aggregateName <> "Category)",
                "        }"
              ]
            | (index, aggregate) <- zip [0 ..] aggregates,
              let aggregateName = (.name) aggregate
            ]
          ++ ["  ]"]

-- | Emit the context-wide read-only inspection catalog: one aggregate
-- inspector per aggregate declaration (the same single source of truth as
-- 'scaffoldReplayAudit', so process saga aggregates are included), the
-- replay-audit targets, and the validated projection catalog.
--
-- The module exists whenever the context emits a ReplayAudit or a
-- ProjectionCatalog module. An absent section is an empty value rather than
-- 'Maybe', so every host mounts the surface with identical code. The state
-- display is read back from each definition's own @stateCodec@ field, which
-- the aggregate's snapshot clause decides, so it cannot drift from the codec
-- the event stream actually uses.
--
-- Library names are imported unqualified with explicit lists (aggregate
-- EventStream modules use single-segment aliases that could otherwise collide),
-- and the library 'aggregateInspectors' is reached through its full module
-- name because the export shares its name.
scaffoldInspection :: Context -> CheckedService -> [ScaffoldModule]
scaffoldInspection ctx service
  | null aggregates && not hasCatalog = []
  | otherwise =
      [ ScaffoldModule
          { path = T.unpack (T.replace "." "/" moduleName <> ".hs"),
            text = emitInspection,
            kind = Generated,
            origin = "context " <> (.context) spec <> " inspection catalog"
          }
      ]
  where
    spec = checkedSpec service
    aggregates = [aggregate | NAggregate aggregate <- (.nodes) spec]
    hasAggregates = not (null aggregates)
    hasCatalog = hasProjectionCatalog spec
    prefix = contextGeneratedPrefix ctx
    moduleName = prefix <> ".Inspection"
    inspectionImports =
      sort $
        [ "import Keiro.Inspection.Aggregate (AggregateInspectors, SomeAggregateInspector (..)"
            <> (if hasAggregates then ", aggregateInspector, displayViaStateCodec" else "")
            <> ")",
          "import Keiro.Inspection.Aggregate qualified",
          "import Keiro.ReplayAudit (SomeAuditTarget)"
        ]
          <> ( if hasCatalog
                 then
                   [ "import " <> prefix <> ".ProjectionCatalog (validatedProjectionCatalog)",
                     "import Keiro.Projection.Catalog (ValidatedProjectionCatalog)"
                   ]
                 else ["import Keiro.Projection.Catalog (ValidatedProjectionCatalog, Validation (..), emptyProjectionCatalog, validateProjectionCatalog)"]
             )
          <> ( if hasAggregates
                 then
                   [ "import Data.Aeson (Value, object, (.=))",
                     "import Data.Text (pack)",
                     "import " <> prefix <> ".ReplayAudit (auditTargets)",
                     "import Keiki.Core (RegFile)",
                     "import Keiro.EventStream (EventStream (..))",
                     "import Keiro.Stream (categoryText)"
                   ]
                     <> [ "import " <> genPrefixFor ctx ((.name) aggregate) <> ".EventStream qualified as " <> (.name) aggregate
                        | aggregate <- aggregates
                        ]
                 else []
             )
    inspectorLine index aggregate =
      let aggregateName = (.name) aggregate
          qualifiedBinding suffix = aggregateName <> "." <> lowerFirst aggregateName <> suffix
          category = qualifiedBinding "Category"
       in (if index == (0 :: Int) then "  [ " else "  , ")
            <> "SomeAggregateInspector (aggregateInspector (categoryText "
            <> category
            <> ") "
            <> qualifiedBinding "EventStream"
            <> " "
            <> category
            <> " (displayFoldedState "
            <> qualifiedBinding "EventStreamDef"
            <> "))"
    catalogLines
      | hasAggregates = "aggregateInspectorCatalog =" : zipWith inspectorLine [0 ..] aggregates <> ["  ]"]
      | otherwise = ["aggregateInspectorCatalog = []"]
    projectionCatalogLines
      | hasCatalog = ["inspectionProjectionCatalog = validatedProjectionCatalog"]
      | otherwise =
          [ "inspectionProjectionCatalog = case validateProjectionCatalog emptyProjectionCatalog of",
            "  Success catalog -> catalog",
            "  Failure diagnostics -> error (\"keiro-dsl generated an invalid empty projection catalog: \" <> show diagnostics)"
          ]
    displayLines
      | hasAggregates =
          [ "",
            "-- The aggregate's own state codec when its definition declares one (snapshot",
            "-- aggregates), otherwise the vertex label.",
            "displayFoldedState :: (Show s) => EventStream phi rs s ci co -> s -> RegFile rs -> Value",
            "displayFoldedState EventStream {stateCodec = Just codec} = displayViaStateCodec codec",
            "displayFoldedState EventStream {stateCodec = Nothing} = \\state _ -> object [\"state\" .= pack (show state)]"
          ]
      | otherwise = []
    emitInspection =
      nl $
        renderGeneratedLanguagePragmas []
          <> [ generatedBanner,
               "--",
               "-- The complete read-only inspection catalog for this service: one aggregate",
               "-- inspector per declared aggregate, the replay-audit targets and the projection",
               "-- catalog. Mount them through Keiro.Ops.AppHooks; see docs/user/operations.md.",
               "module " <> moduleName,
               "  ( aggregateInspectorCatalog",
               "  , aggregateInspectors",
               "  , inspectionAuditTargets",
               "  , inspectionProjectionCatalog",
               "  ) where",
               ""
             ]
          <> inspectionImports
          <> ["", "aggregateInspectorCatalog :: [SomeAggregateInspector]"]
          <> catalogLines
          <> [ "",
               "aggregateInspectors :: AggregateInspectors",
               "aggregateInspectors = case Keiro.Inspection.Aggregate.aggregateInspectors aggregateInspectorCatalog of",
               "  Right inspectors -> inspectors",
               "  Left message -> error (\"keiro-dsl generated an invalid aggregate inspector catalog: \" <> show message)",
               "",
               "inspectionAuditTargets :: [SomeAuditTarget]",
               "inspectionAuditTargets = " <> (if hasAggregates then "auditTargets" else "[]"),
               "",
               "inspectionProjectionCatalog :: ValidatedProjectionCatalog"
             ]
          <> projectionCatalogLines
          <> displayLines

-- | Whether the context emits a ProjectionCatalog module. Shared by the
-- catalog and inspection emitters so the two cannot disagree.
hasProjectionCatalog :: Spec -> Bool
hasProjectionCatalog spec = any isCatalogNode ((.nodes) spec)
  where
    isCatalogNode NProjectionTarget {} = True
    isCatalogNode NRebuildGroup {} = True
    isCatalogNode NProjectionRevision {} = True
    isCatalogNode NExternalRead {} = True
    isCatalogNode NProjectionOwner {} = True
    isCatalogNode _ = False

genModule :: Agg -> Text -> Text -> ScaffoldModule
genModule a name body =
  ScaffoldModule
    { path = T.unpack (T.replace "." "/" ((.genPrefix) a) <> "/" <> name <> ".hs"),
      text = body,
      kind = Generated,
      origin = nodeOrigin "aggregate" ((.name) a) ((.loc) a)
    }

holeModule :: Agg -> Text -> ScaffoldModule
holeModule a body =
  ScaffoldModule
    { path = T.unpack (T.replace "." "/" ((.holePrefix) a) <> "/" <> "Holes.hs"),
      text = body,
      kind = HoleStub,
      origin = nodeOrigin "aggregate" ((.name) a) ((.loc) a)
    }

--------------------------------------------------------------------------------
-- Integration contract (EP-4): a self-contained payload ADT + codec
--------------------------------------------------------------------------------

-- | Emit the deterministic, symbol-free contract layer: a payload ADT
-- (per-event records), the topic constants, the @messageType@ discriminator, and a
-- strict encode\/decode keyed by it. Self-contained (base\/text\/aeson), so it
-- compiles standalone — the cross-service schema both producer and consumer agree
-- on. No keiki symbolic operator (firewall holds).
scaffoldContract :: Context -> ContractNode -> [ScaffoldModule]
scaffoldContract ctx = scaffoldContractWithLanguage ctx (effectiveLanguageContract LegacyUnversioned) Map.empty

-- | Emit a contract under the checked service's released semantic contract.
-- Language versions 1 through 3 retain the legacy Text representation; only
-- runtime semantics 3 lowers declared TypeID fields to prefix-indexed KindIDs.
scaffoldContractForService :: Context -> CheckedService -> ContractNode -> [ScaffoldModule]
scaffoldContractForService ctx service =
  scaffoldContractWithLanguage ctx (checkedLanguageContract service) leaves
  where
    leaves = case checkedTypeGraph service of
      Left failures -> error ("checked contract type graph failed during scaffolding: " <> show failures)
      Right graph -> (.nominalLeaves) graph

scaffoldContractWithLanguage :: Context -> EffectiveLanguageContract -> Map.Map Name NominalLeaf -> ContractNode -> [ScaffoldModule]
scaffoldContractWithLanguage ctx languageContract nominalLeaves c =
  [ ScaffoldModule
      { path = T.unpack (T.replace "." "/" genPrefix <> "/Contract.hs"),
        text = emitContractGen ctx languageContract genPrefix nominalLeaves c,
        kind = Generated,
        origin = nodeOrigin "contract" ((.name) c) ((.loc) c)
      }
  ]
  where
    genPrefix = genPrefixFor ctx (pascal ((.name) c))

emitContractGen :: Context -> EffectiveLanguageContract -> Text -> Map.Map Name NominalLeaf -> ContractNode -> Text
emitContractGen ctx languageContract genPrefix nominalLeaves c =
  ( nl $
      pragmas
        ++ [generatedBanner]
        ++ moduleHeader
        ++ [ "",
             -- A typed-TypeID field decodes through explicitParseField, so a
             -- contract whose every field is one never uses (.:) and would warn
             -- under -Wunused-imports.
             "import Data.Aeson ("
               <> T.intercalate ", " (["Value", "object", "withObject"] <> ["withText" | isJust bodyDiscriminator] <> ["(.:)" | usesPlainFieldDecode] <> ["(.:?)" | usesPlainOptionalDecode] <> ["parseJSON" | hasListFields] <> ["(.=)" | usesEncodePair])
               <> ")",
             aesonTypesImport
           ]
        ++ ["import qualified Data.Aeson.Types as Aeson" | hasListFields]
        ++ typedKindIdImports
        ++ T.lines (renderPlannedImports importPlan)
        ++ [ "import Data.Text (Text)",
             "import qualified Data.Text as T"
           ]
        ++ ["import Keiro.Codec.IdDomain (parseKindIdV7Value)" | hasLiteralTypedTypeIds]
        ++ [ "",
             "-- topic constants"
           ]
        ++ topicConstants
        ++ [ "",
             "-- the closed payload set (discriminated by " <> maybe "the envelope's event type" tshow bodyDiscriminator <> ")"
           ]
        ++ [emitPayloadAdt languageContract contractValueType payloadTy ((.events) c)]
        ++ [ "",
             "messageTypeOf :: " <> payloadTy <> " -> Text",
             "messageTypeOf = \\case"
           ]
        ++ ["  " <> (.name) e <> " {} -> " <> tshow ((.name) e) | e <- (.events) c]
        ++ [ "",
             "encode" <> payloadTy <> " :: " <> payloadTy <> " -> Value",
             "encode" <> payloadTy <> " = \\case"
           ]
        ++ concatMap encodeArm ((.events) c)
        ++ [""]
        ++ ( case bodyDiscriminator of
               Just key ->
                 [ parseName <> " :: Value -> Either Text " <> payloadTy,
                   parseName <> " = mapLeftText . parseEither (withObject " <> tshow payloadTy <> " go)",
                   "  where",
                   "    go o = do",
                   "      kind <- explicitParseField (withText " <> tshow key <> " validateMessageType) o " <> tshow key
                 ]
               Nothing ->
                 [ parseName <> " :: Text -> Value -> Either Text " <> payloadTy,
                   parseName <> " eventType = mapLeftText . parseEither (withObject " <> tshow payloadTy <> " go)",
                   "  where",
                   "    go " <> (if any (not . null . (.fields)) ((.events) c) then "o" else "_") <> " = do",
                   "      kind <- validateMessageType eventType"
                 ]
           )
        ++ ["      case kind of"]
        ++ concatMap decodeArm ((.events) c)
        ++ [ "        _ -> fail \"validated message type was not handled\"",
             "",
             "mapLeftText :: Either String b -> Either Text b",
             "mapLeftText = either (Left . T.pack) Right",
             "",
             "validateMessageType :: Text -> Parser Text",
             "validateMessageType kind",
             "  | kind `elem` " <> renderTextList (map (.name) ((.events) c)) <> " = pure kind",
             "  | otherwise = " <> renderUnknownFailure "message type" "kind" (map (.name) ((.events) c))
           ]
        ++ (if hasListFields then listParserHelper else [])
  )
    <> if hasTypedTypeIds then "\n" else ""
  where
    payloadTy = pascal ((.name) c) <> "Payload"
    hasTypedTypeIds = any (any (isTypedTypeId . contractScalar . (.valueType)) . (.fields)) ((.events) c)
    hasLiteralTypedTypeIds = any (any (isLiteralTypedTypeId . contractScalar . (.valueType)) . (.fields)) ((.events) c)
    hasListFields = any (any (contractIsList . (.valueType)) . (.fields)) ((.events) c)
    usesPlainFieldDecode = any (any (isPlainScalar . (.valueType)) . (.fields)) ((.events) c)
    -- An encoder entry is either the body discriminator or a field, so an
    -- envelope-discriminated contract whose events are all fieldless encodes
    -- every event as `object []` and never uses (.=).
    usesEncodePair = isJust bodyDiscriminator || any (not . null . (.fields)) ((.events) c)
    isPlainScalar (CScalar scalar) = not (isTypedTypeId scalar)
    isPlainScalar CList {} = False
    isPlainScalar COptional {} = False
    usesPlainOptionalDecode = anyFieldType (\case COptional scalar -> not (isTypedTypeId scalar); _ -> False)
    usesTypedOptionalDecode = anyFieldType (\case COptional scalar -> isTypedTypeId scalar; _ -> False)
    -- The body discriminator is the only use of explicitParseField that does
    -- not come from a field, so an envelope-discriminated contract imports it
    -- only for typed required scalars and lists.
    usesExplicitParseField =
      isJust bodyDiscriminator
        || anyFieldType (\case CScalar scalar -> isTypedTypeId scalar; CList {} -> True; COptional {} -> False)
    anyFieldType predicate = any (any (predicate . (.valueType)) . (.fields)) ((.events) c)
    bodyDiscriminator = contractBodyDiscriminator c
    parseName = "parse" <> payloadTy <> maybe "As" (const "") bodyDiscriminator
    moduleName = genPrefix <> ".Contract"
    declaredLeaves =
      Map.fromList
        [ (name, declaredLeaf name)
        | event <- (.events) c,
          field <- (.fields) event,
          CDeclaredId name <- [contractScalar ((.valueType) field)]
        ]
    importPlan =
      planImportsOrDie
        moduleName
        Set.empty
        ( Set.fromList
            [ reference
            | leaf <- Map.elems declaredLeaves,
              reference <-
                [ nominalLeafTypeReference ctx leaf,
                  declaredLeafHelperReference "encode" leaf,
                  declaredLeafHelperReference "parse" leaf
                ]
            ]
        )
    declaredLeaf name = case Map.lookup name nominalLeaves of
      Just leaf@NominalLeaf {kind = NominalIdLeaf {}} -> leaf
      _ -> error ("checked contract declared ID is missing from the nominal leaf graph: " <> T.unpack name)
    declaredLeafHelperReference prefix leaf =
      HaskellReference
        (structuralNominalLeavesModule ctx)
        (prefix <> (.name) leaf <> "Leaf")
        ValueNamespace
        RequireQualified
    renderedDeclaredLeafHelper prefix name =
      renderReferenceOrDie importPlan (declaredLeafHelperReference prefix (declaredLeaf name))
    contractValueType (CScalar scalar) = contractScalarType scalar
    contractValueType (CList scalar) = "[" <> contractScalarType scalar <> "]"
    contractValueType (COptional scalar) = "(Maybe " <> contractScalarType scalar <> ")"
    contractScalarType CText = "Text"
    contractScalarType CInt = "Int"
    contractScalarType (CTypeId prefix)
      | isJust (contractIdDomainContractFor languageContract prefix) = "(KindID " <> tshow prefix <> ")"
      | otherwise = "Text"
    contractScalarType (CDeclaredId name) =
      renderReferenceOrDie importPlan (nominalLeafTypeReference ctx (declaredLeaf name))
    pragmas =
      renderGeneratedLanguagePragmas
        ( [ExtDuplicateRecordFields | contractNeedsDuplicateRecordFields c]
            <> [ExtOverloadedRecordDot | contractUsesRecordDot c]
        )
    typedKindIdImports
      | hasLiteralTypedTypeIds = ["import Data.KindID (KindID)", "import qualified Data.KindID as KindID"]
      | otherwise = []
    moduleHeader =
      [ "module " <> genPrefix <> ".Contract",
        "  ( " <> payloadTy <> " (..)"
      ]
        ++ ["  , " <> (.name) event <> "Data (..)" | event <- (.events) c]
        ++ ["  , " <> lowerFirst alias <> "Topic" | (alias, _) <- (.topics) c]
        ++ [ "  , messageTypeOf",
             "  , encode" <> payloadTy,
             "  , " <> parseName,
             "  ) where"
           ]
    topicConstants
      | hasTypedTypeIds =
          [ T.intercalate
              "\n\n"
              [lowerFirst alias <> "Topic :: Text\n" <> lowerFirst alias <> "Topic = " <> tshow topic | (alias, topic) <- (.topics) c]
          ]
      | otherwise = [lowerFirst alias <> "Topic :: Text\n" <> lowerFirst alias <> "Topic = " <> tshow topic | (alias, topic) <- (.topics) c]
    isTypedTypeId (CTypeId prefix) = isJust (contractIdDomainContractFor languageContract prefix)
    isTypedTypeId CDeclaredId {} = True
    isTypedTypeId _ = False
    isLiteralTypedTypeId (CTypeId prefix) = isJust (contractIdDomainContractFor languageContract prefix)
    isLiteralTypedTypeId _ = False
    aesonTypesImport =
      "import Data.Aeson.Types ("
        <> T.intercalate
          ", "
          ( ["Parser"]
              <> ["explicitParseField" | usesExplicitParseField]
              <> ["explicitParseFieldMaybe" | usesTypedOptionalDecode]
              <> ["parseEither"]
              <> ["(<?>)" | hasListFields]
          )
        <> ")"
    encodeArm e
      | null entries && null optionalFields = [armHead, "    object []"]
      | null optionalFields = [armHead, "    object"] ++ objectEntriesFor entries ++ ["      ]"]
      | otherwise =
          [armHead, "    object"]
            ++ ( case objectEntriesFor entries of
                   [] -> []
                   firstEntry : rest -> ("      ( " <> T.drop 6 firstEntry) : map ("  " <>) rest ++ ["        ]"]
               )
            ++ [ (if index == 0 && null entries then "      ( " else "          <> ") <> optionalEntry field
               | (index, field) <- zip [(0 :: Int) ..] optionalFields
               ]
            ++ ["      )"]
      where
        -- A fieldless event's encoder never reads its payload record.
        armHead = "  " <> (.name) e <> (if null ((.fields) e) then " _ ->" else " payload ->")
        optionalFields = filter (contractIsOptional . (.valueType)) ((.fields) e)
        discriminatorEntry = [tshow key <> " .= (" <> tshow ((.name) e) <> " :: Text)" | Just key <- [bodyDiscriminator]]
        entries = discriminatorEntry <> map encodeField (filter (not . contractIsOptional . (.valueType)) ((.fields) e))
    optionalEntry field =
      "["
        <> tshow ((.wireKey) identity)
        <> " .= "
        <> maybe "value" (<> " value") (elementEncoder (contractScalar ((.valueType) field)))
        <> " | Just value <- [payload."
        <> (.selector) identity
        <> "]]"
      where
        identity = resolveContractFieldIdentity field
    lead 0 kv = "      [ " <> kv
    lead _ kv = "      , " <> kv
    objectEntriesFor entries
      | hasTypedTypeIds =
          [ (if index == 0 then "      [ " else "        ")
              <> entry
              <> if index < length entries - 1 then "," else ""
          | (index, entry) <- zip [(0 :: Int) ..] entries
          ]
      | otherwise = [lead index entry | (index, entry) <- zip [(0 :: Int) ..] entries]
    decodeArm e =
      ["        " <> tshow ((.name) e) <> " ->"]
        ++ case (.fields) e of
          [] -> ["          pure (" <> (.name) e <> " " <> (.name) e <> "Data)"]
          fields ->
            [ "          " <> (.name) e,
              "            <$> ( " <> (.name) e <> "Data"
            ]
              ++ [ (if index == 0 then "                    <$> " else "                    <*> ") <> decodeField field
                 | (index, field) <- zip [(0 :: Int) ..] fields
                 ]
              ++ ["                )"]
    encodeField field =
      tshow ((.wireKey) identity) <> " .= " <> encoded
      where
        identity = resolveContractFieldIdentity field
        payloadField = "payload." <> (.selector) identity
        encoded = case elementEncoder (contractScalar ((.valueType) field)) of
          Nothing -> payloadField
          Just encoder -> (if contractIsList ((.valueType) field) then "map " else "") <> encoder <> " " <> payloadField
    elementEncoder (CTypeId prefix)
      | isJust (contractIdDomainContractFor languageContract prefix) = Just "KindID.toText"
    elementEncoder (CDeclaredId name) = Just (renderedDeclaredLeafHelper "encode" name)
    elementEncoder _ = Nothing
    decodeField field = case (.valueType) field of
      CList scalar -> "explicitParseField (parseContractList " <> elementParser scalar <> ") o " <> tshow wireKey
      COptional scalar
        | isTypedTypeId scalar -> "explicitParseFieldMaybe " <> elementParser scalar <> " o " <> tshow wireKey
        | otherwise -> "o .:? " <> tshow wireKey
      CScalar scalar -> case scalar of
        CTypeId prefix
          | isJust (contractIdDomainContractFor languageContract prefix) ->
              "explicitParseField (parseKindIdV7Value @" <> tshow prefix <> ") o " <> tshow wireKey
        CDeclaredId name -> "explicitParseField " <> renderedDeclaredLeafHelper "parse" name <> " o " <> tshow wireKey
        _ -> "o .: " <> tshow wireKey
      where
        wireKey = (.wireKey) (resolveContractFieldIdentity field)
    elementParser (CTypeId prefix)
      | isJust (contractIdDomainContractFor languageContract prefix) = "(parseKindIdV7Value @" <> tshow prefix <> ")"
    elementParser (CDeclaredId name) = renderedDeclaredLeafHelper "parse" name
    elementParser _ = "parseJSON"
    listParserHelper =
      [ "",
        "parseContractList :: (Value -> Parser a) -> Value -> Parser [a]",
        "parseContractList element value = do",
        "  items <- parseJSON value :: Parser [Value]",
        "  traverse (\\(index, item) -> element item <?> Aeson.Index index) (zip [0 :: Int ..] items)"
      ]

contractNeedsDuplicateRecordFields :: ContractNode -> Bool
contractNeedsDuplicateRecordFields = hasDuplicateNames . concatMap (map ((.selector) . resolveContractFieldIdentity) . (.fields)) . (.events)

contractUsesRecordDot :: ContractNode -> Bool
contractUsesRecordDot = any (not . null . (.fields)) . (.events)

emitPayloadAdt :: EffectiveLanguageContract -> (ContractType -> Text) -> Text -> [ContractEvent] -> Text
emitPayloadAdt languageContract valueType tyName events =
  sectionsOf [map dataRecord events, [sumDecl]]
  where
    hasTypedTypeIds = any (any (isTypedTypeId . contractScalar . (.valueType)) . (.fields)) events
    isTypedTypeId (CTypeId prefix) = isJust (contractIdDomainContractFor languageContract prefix)
    isTypedTypeId CDeclaredId {} = True
    isTypedTypeId _ = False
    dataRecord e =
      "data "
        <> (.name) e
        <> "Data = "
        <> (.name) e
        <> (if hasTypedTypeIds then "Data {" else "Data { ")
        <> T.intercalate ", " [(.selector) (resolveContractFieldIdentity f) <> " :: !" <> valueType ((.valueType) f) | f <- (.fields) e]
        <> (if hasTypedTypeIds then "}\n  deriving stock (Eq, Show)" else " }\n  deriving stock (Eq, Show)")
    arm e = (.name) e <> " !" <> (.name) e <> "Data"
    sumDecl = case events of
      [] -> "data " <> tyName <> " = " <> tyName <> "Empty\n  deriving stock (Eq, Show)"
      (e : es) ->
        nl
          ( (if hasTypedTypeIds then ["data " <> tyName, "  = " <> arm e] else ["data " <> tyName <> " = " <> arm e])
              ++ ["  | " <> arm e2 | e2 <- es]
              ++ ["  deriving stock (Eq, Show)"]
          )

--------------------------------------------------------------------------------
-- Integration intake (EP-4): inbox disposition vs the live Keiro.Inbox runtime
--------------------------------------------------------------------------------

-- | Emit the inbox node's deterministic disposition wiring compiled against the
-- LIVE @Keiro.Inbox.Types@: the dedupe policy (a real 'InboxDedupePolicy') and a
-- disposition function over the real @InboxResult@ (including handler
-- failures). This pins the dangerous inversions
-- (duplicate ⇒ ackOk, previouslyFailed ⇒ deadLetter) as compiled code over the
-- runtime types. The complete declared classification table is also available
-- to handler holes through a closed generated outcome type. Firewall holds (no
-- keiki symbolic operator).
scaffoldIntake :: Context -> IntakeNode -> [ScaffoldModule]
scaffoldIntake ctx i =
  [ ScaffoldModule
      { path = T.unpack (T.replace "." "/" genPrefix <> "/Inbox.hs"),
        text = emitIntakeGen genPrefix i,
        kind = Generated,
        origin = nodeOrigin "intake" ((.name) i) ((.loc) i)
      }
  ]
  where
    genPrefix = genPrefixFor ctx (pascal ((.name) i))

emitIntakeGen :: Text -> IntakeNode -> Text
emitIntakeGen genPrefix i =
  nl $
    renderGeneratedLanguagePragmas []
      <> [ generatedBanner,
           "module " <> genPrefix <> ".Inbox",
           "  ( InboxFailure (..)",
           "  , " <> outcomeType <> " (..)",
           "  , " <> dispositionType <> " (..)",
           "  , inboxDedupePolicy"
         ]
      ++ modeExports
      ++ [ "  , inboxDispositionFor",
           "  , inboxDisposition",
           "  ) where",
           "",
           "import Data.Text (Text)",
           modeImport,
           "",
           "-- The dedupe policy (hole-kind 4), lowered to the live InboxDedupePolicy.",
           "inboxDedupePolicy :: InboxDedupePolicy",
           "inboxDedupePolicy = " <> (.dedupePolicy) i,
           ""
         ]
      ++ modeDefinitions
      ++ [ "-- Runtime failure detail retained when the inbox wrapper reports a failed handler attempt.",
           "data InboxFailure = InboxFailure",
           "  { inboxFailureReason :: !Text",
           "  , inboxFailureAttempt :: !(Maybe Int)",
           "  }",
           "  deriving stock (Eq, Show)",
           "",
           "-- Every classification named by the spec. Keeping this closed makes the",
           "-- generated table exhaustive and gives handler holes typed inputs.",
           "data " <> outcomeType,
           "  = " <> T.intercalate "\n  | " outcomeConstructors,
           "  deriving stock (Eq, Show)",
           "",
           "-- The service's declared acknowledgement decision, including its details.",
           "data " <> dispositionType,
           "  = InboxAccept",
           "  | InboxRetryAfter !RetryDelay !(Maybe InboxFailure)",
           "  | InboxDeadLetter !(Maybe Text) !(Maybe InboxFailure)",
           "  deriving stock (Eq, Show)",
           "",
           "-- The complete disposition table (hole-kind 2).",
           "inboxDispositionFor :: " <> outcomeType <> " -> " <> dispositionType,
           "inboxDispositionFor outcome = case outcome of"
         ]
      ++ ["  " <> outcomeConstructor ((.outcome) row) <> " -> " <> actionExpression ((.action) row) | row <- (.disposition) i]
      ++ [ "",
           "-- Lower the LIVE Keiro.Inbox.Types.InboxResult without an open fallback.",
           "inboxDisposition :: InboxResult a -> " <> dispositionType,
           "inboxDisposition r = case r of",
           "  InboxProcessed _ -> inboxDispositionFor " <> outcomeConstructor "processed",
           "  InboxDuplicate -> inboxDispositionFor " <> outcomeConstructor "duplicate",
           "  InboxInProgress -> inboxDispositionFor " <> outcomeConstructor "inProgress",
           "  InboxPreviouslyFailed failureReason ->",
           "    maybe (inboxDispositionFor " <> outcomeConstructor "previouslyFailed" <> ")",
           "      (\\reason -> attachFailure (InboxFailure reason Nothing) (inboxDispositionFor " <> outcomeConstructor "previouslyFailed" <> "))",
           "      failureReason",
           "  InboxHandlerFailed reason attempts ->",
           "    attachFailure (InboxFailure reason (Just attempts)) (inboxDispositionFor " <> outcomeConstructor "storeFailed" <> ")",
           "",
           "attachFailure :: InboxFailure -> " <> dispositionType <> " -> " <> dispositionType,
           "attachFailure failure disposition = case disposition of",
           "  InboxRetryAfter delay _ -> InboxRetryAfter delay (Just failure)",
           "  InboxDeadLetter reason _ -> InboxDeadLetter reason (Just failure)",
           "  InboxAccept -> InboxAccept"
         ]
  where
    stem = pascal ((.name) i)
    outcomeType = stem <> "Outcome"
    dispositionType = stem <> "Disposition"
    outcomeConstructor = (stem <>) . pascal
    outcomeConstructors = map (outcomeConstructor . (.outcome)) ((.disposition) i)
    actionExpression IAckOk = "InboxAccept"
    actionExpression (IRetry win) = "InboxRetryAfter (RetryDelay " <> windowText win <> ") Nothing"
    actionExpression (IDeadLetter mr) = "InboxDeadLetter " <> maybe "Nothing" (\reason -> "(Just " <> tshow reason <> ")") mr <> " Nothing"
    persistenceCtor InkPersistFull = "PersistFullEnvelope"
    persistenceCtor InkPersistDedupeOnly = "PersistDedupeOnly"
    modeExports = case (.idempotence) i of
      IdemInboxTable -> ["  , inboxPersistence"]
      IdemDelegated -> ["  , inboxIdempotence", "  , runInboxIntake"]
    modeImport = case (.idempotence) i of
      IdemInboxTable -> "import Keiro.Inbox.Types (InboxDedupePolicy (..), InboxPersistence (..), InboxResult (..), RetryDelay (..))"
      IdemDelegated -> "import Effectful (Eff, IOE, (:>))\nimport Keiro.Inbox (runInboxDelegated)\nimport Keiro.Inbox.Types (DelegatedOutcome, InboxDedupePolicy (..), InboxError, InboxIdempotence (..), InboxResult (..), KafkaDeliveryRef, RetryDelay (..))\nimport Keiro.Integration.Event (IntegrationEvent)\nimport Keiro.Telemetry (KeiroMetrics)"
    modeDefinitions = case (.idempotence) i of
      IdemInboxTable ->
        [ "-- | Success-path envelope retention passed to runInboxTransactionWith.",
          "-- Failures always retain their full operator-facing dead-letter envelope.",
          "-- Dedupe-only success rows decode with an empty payload.",
          "inboxPersistence :: InboxPersistence",
          "inboxPersistence = " <> persistenceCtor ((.persist) i),
          ""
        ]
      IdemDelegated ->
        [ "-- | The downstream state machine owns the durable dedupe receipt.",
          "inboxIdempotence :: InboxIdempotence",
          "inboxIdempotence = IdempotenceDelegated",
          "",
          "-- | Run this intake without reading or writing the Keiro inbox table.",
          "runInboxIntake ::",
          "  IOE :> es =>",
          "  Maybe KeiroMetrics ->",
          "  IntegrationEvent ->",
          "  Maybe KafkaDeliveryRef ->",
          "  (Text -> IntegrationEvent -> Eff es (DelegatedOutcome a)) ->",
          "  Eff es (Either InboxError (InboxResult a))",
          "runInboxIntake metrics event delivery =",
          "  runInboxDelegated metrics inboxDedupePolicy event delivery",
          ""
        ]

--------------------------------------------------------------------------------
-- Integration publisher (EP-4): config vs the live Keiro.Outbox runtime
--------------------------------------------------------------------------------

-- | Emit the publisher's at-least-once policy compiled against the LIVE
-- @Keiro.Outbox.Types@: the ordering policy (a real 'OrderingPolicy'), the backoff
-- curve (a real 'BackoffSchedule'), and the max-attempts ceiling. Firewall holds.
scaffoldPublisher :: Context -> PublisherNode -> [ScaffoldModule]
scaffoldPublisher ctx pb =
  [ ScaffoldModule
      { path = T.unpack (T.replace "." "/" genPrefix <> "/Publisher.hs"),
        text = emitPublisherGen genPrefix pb,
        kind = Generated,
        origin = nodeOrigin "publisher" ((.name) pb) ((.loc) pb)
      }
  ]
  where
    genPrefix = genPrefixFor ctx (pascal ((.name) pb))

emitPublisherGen :: Text -> PublisherNode -> Text
emitPublisherGen genPrefix pb =
  nl
    [ generatedBanner,
      "module " <> genPrefix <> ".Publisher",
      "  ( publisherOrdering",
      "  , publisherBackoff",
      "  , publisherMaxAttempts",
      "  ) where",
      "",
      -- Only an exponential schedule mentions ExponentialBackoffOptions, and an
      -- unconditional import makes a constant-backoff publisher warn under
      -- -Wunused-imports. Generated code compiles under -Werror.
      "import Keiro.Outbox.Types (BackoffSchedule (..), OrderingPolicy (..)"
        <> (if (.kind) ((.backoff) pb) == "exponential" then ", ExponentialBackoffOptions (..)" else "")
        <> ")",
      "",
      "publisherOrdering :: OrderingPolicy",
      "publisherOrdering = " <> (.ordering) pb,
      "",
      "publisherBackoff :: BackoffSchedule",
      "publisherBackoff = " <> backoffExpr ((.backoff) pb),
      "",
      "publisherMaxAttempts :: Int",
      "publisherMaxAttempts = " <> tshow' ((.maxAttempts) pb)
    ]
  where
    backoffExpr b = case (.kind) b of
      "constant" -> "ConstantBackoff " <> windowText ((.window) b)
      "exponential" ->
        "ExponentialBackoff ExponentialBackoffOptions { initial = "
          <> windowText ((.window) b)
          <> ", maxDelay = "
          <> maybe "0" windowText ((.max) b)
          <> ", multiplier = "
          <> fromMaybe "0" ((.multiplier) b)
          <> " }"
      _ -> "error \"keiro-dsl: unlowerable backoff kind\""

--------------------------------------------------------------------------------
-- pgmq workqueue (EP-5): a self-contained Job payload record + codec
--------------------------------------------------------------------------------

-- | Emit the deterministic, symbol-free pgmq layer: the Job payload record, the
-- field→wire-name JSON codec, and the captured physical\/dlq\/table name constants.
-- Self-contained (base\/text\/aeson). The fan-out body and the raw-SQL dedup
-- predicate are holes (not emitted). Firewall holds.
scaffoldWorkqueue :: Context -> WorkqueueNode -> [ScaffoldModule]
scaffoldWorkqueue ctx w =
  scaffoldWorkqueueWithQueueText ctx w (emitWorkqueueGen genPrefix w)
  where
    genPrefix = genPrefixFor ctx (pascal ((.name) w))

-- | Service-aware workqueue generation resolves candidate type expressions
-- against the checked graph. Legacy scalar workqueues deliberately stay on
-- 'emitWorkqueueGen' so their generated bytes cannot drift.
scaffoldWorkqueueForService :: Context -> CheckedService -> WorkqueueNode -> [ScaffoldModule]
scaffoldWorkqueueForService ctx service workqueue =
  scaffoldWorkqueueWithQueueText ctx workqueue queueText
  where
    genPrefix = genPrefixFor ctx (pascal ((.name) workqueue))
    queueText
      | any isTypedQueueField ((.payload) workqueue) =
          case checkedTypeGraph service of
            Left errors -> error ("checked workqueue type graph failed: " <> show errors)
            Right graph -> emitMappedWorkqueueGen ctx genPrefix graph workqueue
      | otherwise = emitWorkqueueGen genPrefix workqueue

scaffoldWorkqueueWithQueueText :: Context -> WorkqueueNode -> Text -> [ScaffoldModule]
scaffoldWorkqueueWithQueueText ctx w queueText =
  [ ScaffoldModule
      { path = T.unpack (T.replace "." "/" genPrefix <> "/Queue.hs"),
        text = queueText,
        kind = Generated,
        origin = nodeOrigin "workqueue" ((.name) w) ((.loc) w)
      },
    ScaffoldModule
      { path = T.unpack (T.replace "." "/" genPrefix <> "/QueuePolicy.hs"),
        text = emitQueuePolicy genPrefix w,
        kind = Generated,
        origin = nodeOrigin "workqueue" ((.name) w) ((.loc) w)
      },
    ScaffoldModule
      { path = T.unpack (T.replace "." "/" genPrefix <> "/QueueCodec.hs"),
        text = emitQueueCodec genPrefix w,
        kind = Generated,
        origin = nodeOrigin "workqueue" ((.name) w) ((.loc) w)
      }
  ]
  where
    genPrefix = genPrefixFor ctx (pascal ((.name) w))

isTypedQueueField :: WqField -> Bool
isTypedQueueField field = case (.valueType) field of
  LegacyQueueScalar {} -> False
  TypedQueueExpression {} -> True

emitWorkqueueGen :: Text -> WorkqueueNode -> Text
emitWorkqueueGen genPrefix w =
  nl $
    renderGeneratedLanguagePragmas [ExtOverloadedRecordDot | workqueueUsesRecordDot w]
      <> [ generatedBanner,
           "module " <> genPrefix <> ".Queue",
           "  ( " <> payloadTy <> " (..)",
           "  , encode" <> payloadTy,
           "  , parse" <> payloadTy,
           "  , queuePhysical, queueDlq, queueTable",
           groupKeyExport,
           "  ) where",
           "",
           "import Data.Aeson (Value, object, withObject, (.:), (.=))",
           "import Data.Aeson.Types (parseEither)",
           "import Data.Text (Text)",
           "import qualified Data.Text as T",
           "",
           "queuePhysical, queueDlq, queueTable :: Text",
           "queuePhysical = " <> tshow ((.physical) w),
           "queueDlq = " <> tshow ((.dlq) w),
           "queueTable = " <> tshow ((.table) w),
           ""
         ]
      ++ groupKeyLines
      ++ [ "data " <> payloadTy <> " = " <> payloadTy,
           "  { " <> T.intercalate "\n  , " [(.name) f <> " :: !" <> payloadFieldType f | f <- (.payload) w],
           "  }",
           "  deriving stock (Eq, Show)",
           "",
           "encode" <> payloadTy <> " :: " <> payloadTy <> " -> Value",
           "encode" <> payloadTy <> " p =",
           "  object"
         ]
      ++ [lead i (tshow ((.wire) f) <> " .= p." <> (.name) f) | (i, f) <- zip [(0 :: Int) ..] ((.payload) w)]
      ++ [ "    ]",
           "",
           "parse" <> payloadTy <> " :: Value -> Either Text " <> payloadTy,
           "parse" <> payloadTy <> " = mapLeftText . parseEither (withObject " <> tshow payloadTy <> " go)",
           "  where",
           "    go o = " <> payloadTy <> fieldApps ((.payload) w),
           "",
           "mapLeftText :: Either String b -> Either Text b",
           "mapLeftText = either (Left . T.pack) Right"
         ]
  where
    payloadTy = (.payloadName) w
    payloadFieldType field = case (.valueType) field of
      LegacyQueueScalar scalar -> valueType (queueScalarName scalar)
      TypedQueueExpression _ -> error "keiro-dsl internal invariant: mapped queue lowering is pending"
    groupKeyExport = case (.groupKey) w of
      Nothing -> ""
      Just groupKey
        | (.via) groupKey == "raw" -> "  , groupKeyField, groupKeyFor"
        | otherwise -> "  , groupKeyField"
    groupKeyLines = case (.groupKey) w of
      Nothing -> []
      Just groupKey -> common <> derivationLines groupKey
        where
          common =
            [ "groupKeyField :: Text",
              "groupKeyField = " <> tshow ((.field) groupKey),
              ""
            ]
          derivationLines key
            | (.via) key == "raw" =
                [ "groupKeyFor :: " <> payloadTy <> " -> Text",
                  "groupKeyFor payload = payload." <> (.field) key,
                  ""
                ]
            | otherwise =
                [ "-- Opaque group-key derivation '" <> (.via) key <> "' remains hand-owned.",
                  "-- Captured fixture: " <> fromMaybe "<missing>" ((.fixture) key),
                  ""
                ]
    valueType "bool" = "Bool"
    valueType "int" = "Int"
    valueType _ = "Text"
    lead 0 kv = "    [ " <> kv
    lead _ kv = "    , " <> kv
    fieldApps [] = ""
    fieldApps fs = " <$> " <> T.intercalate " <*> " ["o .: " <> tshow ((.wire) f) | f <- fs]

data ResolvedQueueField = ResolvedQueueField
  { field :: !WqField,
    expression :: !(Maybe ResolvedTypeExpr),
    codecPlan :: !(Maybe MappedCodecPlan)
  }

emitMappedWorkqueueGen :: Context -> Text -> TypeGraph -> WorkqueueNode -> Text
emitMappedWorkqueueGen ctx genPrefix graph workqueue =
  nl $
    renderGeneratedLanguagePragmas [ExtOverloadedRecordDot | workqueueUsesRecordDot workqueue]
      <> [ generatedBanner,
           "module " <> genPrefix <> ".Queue",
           "  ( " <> payloadType <> " (..)",
           "  , encode" <> payloadType,
           "  , parse" <> payloadType
         ]
      <> concatMap mappedCodecExports structuralDeclarations
      <> [ "  , queuePhysical, queueDlq, queueTable",
           groupKeyExport,
           "  ) where",
           ""
         ]
      <> mappedQueueImports
      <> [ "",
           "queuePhysical, queueDlq, queueTable :: Text",
           "queuePhysical = " <> tshow ((.physical) workqueue),
           "queueDlq = " <> tshow ((.dlq) workqueue),
           "queueTable = " <> tshow ((.table) workqueue),
           ""
         ]
      <> groupKeyLines
      <> [ "data " <> payloadType <> " = " <> payloadType,
           "  { " <> T.intercalate "\n  , " [(.name) raw <> " :: " <> strictQueueFieldType (queueFieldType field) | field@ResolvedQueueField {field = raw} <- fields],
           "  }",
           "  deriving stock (Eq, Show)",
           ""
         ]
      <> (if hasStructural then [T.intercalate "\n\n" [emitStructuralCodec importPlan ctx graph declaration shape | ResolvedStructural declaration shape <- declarations], ""] else [])
      <> [ "encode" <> payloadType <> " :: " <> payloadType <> " -> Value",
           "encode" <> payloadType <> " payload =",
           "  object"
         ]
      <> [queueLead index (tshow ((.wire) raw) <> " .= " <> encodeQueueField field) | (index, field@ResolvedQueueField {field = raw}) <- zip [(0 :: Int) ..] fields]
      <> [ "    ]",
           "",
           "parse" <> payloadType <> " :: Value -> Either Text " <> payloadType,
           "parse" <> payloadType <> " = mapLeftText . parseEither (withObject " <> tshow payloadType <> " go)",
           "  where",
           "    go objectValue = " <> payloadType <> queueFieldApplications fields,
           "",
           "mapLeftText :: Either String b -> Either Text b",
           "mapLeftText = either (Left . T.pack) Right"
         ]
      <> optionalFieldHelper
      <> unknownFieldHelper
  where
    payloadType = (.payloadName) workqueue
    fields = map resolveField ((.payload) workqueue)
    resolveField raw = case (.valueType) raw of
      LegacyQueueScalar {} -> ResolvedQueueField raw Nothing Nothing
      TypedQueueExpression expression ->
        case resolveTypeExpression graph owner ((.loc) raw) expression of
          Left failure -> error ("checked queue expression failed: " <> show failure)
          Right resolved ->
            ResolvedQueueField raw (Just resolved) (Just (mappedCodecPlanOrDie graph resolved))
      where
        owner = "workqueue '" <> (.name) workqueue <> "' payload field '" <> (.name) raw <> "'"
    plans = [plan | ResolvedQueueField {codecPlan = Just plan} <- fields]
    rootExpressions = [expression | ResolvedQueueField {expression = Just expression} <- fields]
    selectedKeys = Set.unions (map ((.dependencies) . (.consumerType)) plans)
    selectedNominals = Set.unions (map ((.nominalDependencies) . (.consumerType)) plans)
    declarations = mapMaybe (`Map.lookup` (.declarations) graph) (Set.toAscList selectedKeys)
    structuralDeclarations = [(declaration, shape) | ResolvedStructural declaration shape <- declarations]
    mappedCodecExports (declaration, _) =
      [ "  , encode" <> (.name) declaration <> "Mapped",
        "  , decode" <> (.name) declaration <> "Mapped"
      ]
    hasStructural = not (null structuralDeclarations)
    allExpressions = rootExpressions <> concatMap (shapeTypeExpressions . snd) structuralDeclarations
    importsPlanReferences =
      Set.unions (map (consumerTypeReferences . (.consumerType)) plans)
        <> Set.fromList
          [ consumerNominalLeafTypeReference ctx leaf
          | expression <- rootExpressions,
            leaf@NominalLeaf {ownership = GeneratedLeaf} <- directNominalLeaves expression
          ]
        <> Set.fromList
          [ reference
          | (declaration, shape) <- structuralDeclarations,
            reference <-
              haskellTypeReference ((.haskell) declaration)
                : qualifiedValueReference ((.binding) declaration)
                : structuralShapeReferences ctx declaration shape
          ]
    importPlan =
      planImportsOrDie
        (genPrefix <> ".Queue")
        (Set.singleton payloadType)
        importsPlanReferences
    plannedModules = Set.map (.moduleName) importsPlanReferences
    opaqueInstanceImports =
      sort . nub $
        [ (.moduleName) ((.haskell) declaration) <> " ()"
        | ResolvedOpaque declaration <- declarations,
          Set.notMember ((.moduleName) ((.haskell) declaration)) plannedModules
        ]
    usesMap = any typeUsesMap allExpressions
    usesOptionalValue = any typeUsesOptional allExpressions
    usesNatural = any typeUsesNatural rootExpressions
    usesTime = any typeUsesTime rootExpressions
    usesDay = any typeUsesDay allExpressions
    usesTextSet = any typeUsesTextSet allExpressions
    usesBase16Bytes = any (\(_, shape) -> shape == RRefined Base16BytesV1) structuralDeclarations
    usesParseJson = any (typeUsesParseJson graph) allExpressions
    usesToJson = any (typeUsesToJson graph) allExpressions
    usesValueConstructors = usesOptionalValue || not (Set.null keyedMapNames) || any isEnumShape (map snd structuralDeclarations)
    usesWithText = any isTextShape (map snd structuralDeclarations)
    usesUnknownRejection = any rejectsUnknown (map snd structuralDeclarations)
    usesOptionalField = any hasOptionalField (map snd structuralDeclarations)
    usesLocatedContainers = any typeUsesLocatedContainer allExpressions
    keyedMapNames = Set.unions (map keyedMapNominalNames allExpressions)
    usesKeyMap = usesUnknownRejection || usesOptionalField || not (Set.null keyedMapNames)
    usesKeyModule = usesKeyMap || usesMap
    usesParser = hasStructural || any typeUsesParserAnnotation allExpressions
    usesLegacyDecoder = any isLegacy fields
    mappedQueueImports =
      ["import Control.Monad (unless)" | usesUnknownRejection]
        <> ["import Data.Aeson (" <> T.intercalate ", " aesonImports <> ")"]
        <> ["import Data.Aeson.Key qualified as Key" | usesKeyModule]
        <> ["import Data.Aeson.KeyMap qualified as KeyMap" | usesKeyMap]
        <> ["import Data.Aeson.Types (" <> T.intercalate ", " aesonTypesImports <> ")"]
        <> ["import Data.Map.Strict (Map)" | any typeUsesPlainMap allExpressions]
        <> ["import Data.Map.Strict qualified as Map" | usesMap]
        <> ["import Data.Set (Set)" | any typeUsesTextSet rootExpressions]
        <> ["import Numeric.Natural (Natural)" | usesNatural]
        <> ["import Data.Time (UTCTime)" | usesTime]
        <> ["import Data.Time.Calendar (Day)" | any typeUsesDay rootExpressions]
        <> [ "import Data.Text (Text)",
             "import qualified Data.Text as T"
           ]
        <> ["import Keiro.Codec.Structural (bindingFromShape, bindingToShape)" | hasStructural]
        <> ["import Keiro.Codec.CalendarDay (encodeCalendarDay, parseCalendarDay)" | usesDay]
        <> ["import Keiro.Codec.TextSet (encodeTextSet, parseTextSet)" | usesTextSet]
        <> ["import Keiro.Codec.Base16Bytes (encodeBase16Bytes, parseBase16Bytes)" | usesBase16Bytes]
        <> [nominalLeafCodecImport ctx selectedNominals | not (Set.null selectedNominals)]
        <> [nominalLeafKeyCodecImport ctx keyedMapNames | not (Set.null keyedMapNames)]
        <> map ("import " <>) opaqueInstanceImports
        <> T.lines (renderPlannedImports importPlan)
    aesonImports =
      [if usesValueConstructors then "Value (..)" else "Value", "object"]
        <> ["parseJSON" | usesParseJson]
        <> ["toJSON" | usesToJson]
        <> ["withObject"]
        <> ["withText" | usesWithText]
        <> ["(.:)" | usesLegacyDecoder]
        <> ["(.=)"]
    aesonTypesImports =
      ["Parser" | usesParser]
        <> (if usesLocatedContainers then ["JSONPathElement (..)", "(<?>)"] else [])
        <> ["explicitParseField", "parseEither"]
    queueFieldType ResolvedQueueField {field = raw, expression = Nothing} = legacyQueueType raw
    queueFieldType ResolvedQueueField {expression = Just expression} =
      unHaskellTypeOccurrence $
        either
          (error . ("validated queue consumer type rendering failed: " <>) . show)
          id
          (renderConsumerType (generatedNominalModule ctx) importPlan graph expression)
    strictQueueFieldType rendered
      | T.any (== ' ') rendered && not ("[" `T.isPrefixOf` rendered) = "!(" <> rendered <> ")"
      | otherwise = "!" <> rendered
    legacyQueueType raw = case (.valueType) raw of
      LegacyQueueScalar scalar -> case queueScalarName scalar of
        "bool" -> "Bool"
        "int" -> "Int"
        _ -> "Text"
      TypedQueueExpression {} -> error "typed queue field reached legacy type rendering"
    encodeQueueField ResolvedQueueField {field = raw, codecPlan = Nothing} = "payload." <> (.name) raw
    encodeQueueField ResolvedQueueField {field = raw, codecPlan = Just plan} =
      renderMappedEncode graph ConsumerValueBoundary plan ("payload." <> (.name) raw)
    decodeQueueField ResolvedQueueField {field = raw, codecPlan = Nothing} =
      "objectValue .: " <> tshow ((.wire) raw)
    decodeQueueField ResolvedQueueField {field = raw, codecPlan = Just plan} =
      "explicitParseField ("
        <> renderMappedParse graph ConsumerValueBoundary plan
        <> ") objectValue "
        <> tshow ((.wire) raw)
    queueFieldApplications [] = ""
    queueFieldApplications values = " <$> " <> T.intercalate " <*> " (map decodeQueueField values)
    groupKeyExport = case (.groupKey) workqueue of
      Nothing -> ""
      Just groupKey
        | (.via) groupKey == "raw" -> "  , groupKeyField, groupKeyFor"
        | otherwise -> "  , groupKeyField"
    groupKeyLines = case (.groupKey) workqueue of
      Nothing -> []
      Just groupKey ->
        [ "groupKeyField :: Text",
          "groupKeyField = " <> tshow ((.field) groupKey),
          ""
        ]
          <> if (.via) groupKey == "raw"
            then
              [ "groupKeyFor :: " <> payloadType <> " -> Text",
                "groupKeyFor payload = payload." <> (.field) groupKey,
                ""
              ]
            else
              [ "-- Opaque group-key derivation '" <> (.via) groupKey <> "' remains hand-owned.",
                "-- Captured fixture: " <> fromMaybe "<missing>" ((.fixture) groupKey),
                ""
              ]
    optionalFieldHelper =
      if usesOptionalField
        then
          [ "",
            "parseOptionalField :: Parser fieldValue -> (Value -> Parser fieldValue) -> KeyMap.KeyMap Value -> Key.Key -> Parser fieldValue",
            "parseOptionalField onMissing parseItem objectValue key =",
            "  case KeyMap.lookup key objectValue of",
            "    Nothing -> onMissing",
            "    Just _ -> explicitParseField parseItem objectValue key"
          ]
        else []
    unknownFieldHelper =
      if usesUnknownRejection
        then
          [ "",
            "rejectUnknownFields :: String -> [Text] -> KeyMap.KeyMap Value -> Parser ()",
            "rejectUnknownFields label allowed objectValue =",
            "  unless (null extras) (fail (label <> \" contains unknown fields: \" <> show extras))",
            "  where",
            "    extras = filter (`notElem` allowed) (map Key.toText (KeyMap.keys objectValue))"
          ]
        else []
    isLegacy ResolvedQueueField {codecPlan = Nothing} = True
    isLegacy ResolvedQueueField {codecPlan = Just _} = False
    isEnumShape REnum {} = True
    isEnumShape _ = False
    isTextShape REnum {} = True
    isTextShape RUnion {} = True
    isTextShape _ = False
    rejectsUnknown (RRecord _ RejectUnknown _) = True
    rejectsUnknown (RUnion encoding _) = (.unknownFields) encoding == RejectUnknown
    rejectsUnknown _ = False
    hasOptionalField (RRecord _ _ shapeFields) = any ((== POptional) . (.presence)) shapeFields
    hasOptionalField _ = False

queueLead :: Int -> Text -> Text
queueLead 0 keyValue = "    [ " <> keyValue
queueLead _ keyValue = "    , " <> keyValue

typeUsesNatural :: ResolvedTypeExpr -> Bool
typeUsesNatural = foldTypeExpr (TypeExprAlgebra False False False False True False False False False id id id (\_ -> id) (const False) (const False))

typeUsesTime :: ResolvedTypeExpr -> Bool
typeUsesTime = foldTypeExpr (TypeExprAlgebra False False False False False True False False False id id id (\_ -> id) (const False) (const False))

typeUsesDay :: ResolvedTypeExpr -> Bool
typeUsesDay = foldTypeExpr (TypeExprAlgebra False False False False False False True False False id id id (\_ -> id) (const False) (const False))

typeUsesTextSet :: ResolvedTypeExpr -> Bool
typeUsesTextSet = foldTypeExpr (TypeExprAlgebra False False False False False False False True False id id id (\_ -> id) (const False) (const False))

typeUsesText :: ResolvedTypeExpr -> Bool
typeUsesText = foldTypeExpr (TypeExprAlgebra True False False False False False False True False id id (const True) (\_ -> id) (const False) (const False))

typeUsesJson :: ResolvedTypeExpr -> Bool
typeUsesJson = foldTypeExpr (TypeExprAlgebra False False False False False False False False True id id id (\_ -> id) (const False) (const False))

typeUsesParserAnnotation :: ResolvedTypeExpr -> Bool
typeUsesParserAnnotation = foldTypeExpr (TypeExprAlgebra False False False False False False False False False id (const True) (const True) (\_ _ -> True) (const False) (const False))

typeUsesParseJson :: TypeGraph -> ResolvedTypeExpr -> Bool
typeUsesParseJson graph =
  foldTypeExpr
    TypeExprAlgebra
      { onText = True,
        onInt = True,
        onInteger = True,
        onBool = True,
        onNatural = True,
        onTime = True,
        onDay = False,
        onTextSet = False,
        onJson = False,
        onOptional = id,
        onList = const True,
        onMap = const True,
        onKeyedMap = \_ _ -> True,
        onRef = \key -> case Map.lookup key ((.declarations) graph) of
          Just ResolvedOpaque {} -> True
          _ -> False,
        onNominal = const False
      }

typeUsesToJson :: TypeGraph -> ResolvedTypeExpr -> Bool
typeUsesToJson = typeUsesParseJson

workqueueUsesRecordDot :: WorkqueueNode -> Bool
workqueueUsesRecordDot workqueue =
  not (null ((.payload) workqueue))
    || maybe False ((== "raw") . (.via)) ((.groupKey) workqueue)

-- | Emit the versioned PGMQ envelope adapter.  The payload record remains
-- symbol-free and dependency-light in Queue.hs; this runtime-facing module is
-- the opt-in assembly point applications import into their Job values.
emitQueueCodec :: Text -> WorkqueueNode -> Text
emitQueueCodec genPrefix w =
  nl
    [ generatedBanner,
      "-- | Versioned job payload envelope: @{\\\"v\\\",\\\"t\\\",\\\"data\\\"}@.",
      "--",
      "-- Deploy workers before producers when raising its schema version. Do not",
      "-- adopt this codec on a non-empty bare-payload queue without draining it",
      "-- (or supplying a transitional codec), or in-flight messages will",
      "-- dead-letter. This is telemetry-neutral:",
      "-- docs/adr/0001-keiro-pgmq-job-processing-telemetry-contract.md owns",
      "-- spans and acknowledgement vocabulary.",
      "module " <> genPrefix <> ".QueueCodec (" <> stem <> "PayloadCodec, " <> stem <> "JobCodec) where",
      "",
      "import Data.List.NonEmpty (NonEmpty (..))",
      "import Keiro.Codec (Codec (..), EventType (..))",
      "import Keiro.PGMQ.Codec (JobCodec, keiroJobCodec)",
      "import " <> genPrefix <> ".Queue (" <> payloadTy <> ", encode" <> payloadTy <> ", parse" <> payloadTy <> ")",
      "",
      stem <> "PayloadCodec :: Codec " <> payloadTy,
      stem <> "PayloadCodec =",
      "  Codec",
      "    { eventTypes = EventType " <> tshow payloadTy <> " :| []",
      "    , eventType = \\_ -> EventType " <> tshow payloadTy,
      "    , schemaVersion = 1",
      "    , encode = encode" <> payloadTy,
      "    , decode = \\_ -> parse" <> payloadTy,
      "    , upcasters = []",
      "    }",
      "",
      stem <> "JobCodec :: JobCodec " <> payloadTy,
      stem <> "JobCodec = keiroJobCodec " <> stem <> "PayloadCodec"
    ]
  where
    payloadTy = (.payloadName) w
    stem = lowerFirst (pascal ((.name) w))

-- | Emit the pgmq retry policy + JobOutcome disposition compiled against the
-- LIVE @Keiro.PGMQ.Job@ runtime (RetryPolicy / JobOutcome / RetryDelay). This pins
-- the dangerous inversions over the runtime types: storeFailure ⇒ Retry (transient)
-- and decodeFailure ⇒ Dead (poison).
emitQueuePolicy :: Text -> WorkqueueNode -> Text
emitQueuePolicy genPrefix w =
  nl $
    [ generatedBanner,
      "module " <> genPrefix <> ".QueuePolicy",
      "  ( " <> outcomeType <> " (..)",
      "  , retryPolicy, jobOutcomeFor",
      "  , jobOrdering, jobTuningFor, queueProvision",
      "  ) where",
      "",
      "import Keiro.PGMQ.Job (" <> T.intercalate ", " queuePolicyImports <> ")",
      "",
      "jobOrdering :: JobOrdering",
      "jobOrdering = " <> orderingCtor,
      "",
      "-- Deployment owns a positive batch size, visibility timeout, and polling; the spec owns ordering. Legacy FIFO modes reject batch sizes greater than one.",
      "jobTuningFor :: JobTuning -> JobTuning",
      "jobTuningFor = withOrdering jobOrdering",
      "",
      "-- Pass this to ensureJobQueueWith at worker startup. FIFO adds the required GIN index; the DLQ remains standard.",
      "queueProvision :: QueueProvision",
      "queueProvision = " <> provisionExpr,
      "",
      "retryPolicy :: RetryPolicy",
      "retryPolicy =",
      "  RetryPolicy",
      "    { maxRetries = " <> tshow' ((.maxRetries) w),
      "    , defaultRetryDelay = RetryDelay " <> windowText ((.delay) w),
      "    , useDeadLetter = " <> (if (.dlqOn) w then "True" else "False"),
      "    }",
      "",
      "-- The consumer JobOutcome disposition over the spec's named domain outcomes,",
      "-- lowered to the live Keiro.PGMQ.Job.JobOutcome.",
      "data " <> outcomeType,
      "  = " <> T.intercalate "\n  | " (map (pascal . (.outcome)) ((.disposition) w)),
      "  deriving stock (Eq, Show)",
      "",
      "jobOutcomeFor :: " <> outcomeType <> " -> JobOutcome",
      "jobOutcomeFor o = case o of"
    ]
      ++ ["  " <> pascal ((.outcome) r) <> " -> " <> outcome ((.action) r) | r <- (.disposition) w]
  where
    outcomeType = pascal ((.name) w) <> "Outcome"
    queuePolicyImports =
      [ "JobOrdering (..)",
        "JobOutcome (..)",
        "JobTuning",
        "QueueProvision",
        "RetryDelay (..)",
        "RetryPolicy (..)"
      ]
        <> ( case (.provision) w of
               WqStandard -> ["standardProvision"]
               WqUnlogged -> ["unloggedProvision"]
               WqPartitioned {} -> ["PartitionSpec (..)", "partitionedProvision"]
           )
        <> ["withFifoIndexProvision" | (.ordering) w /= WqUnordered]
        <> ["withOrdering"]
    orderingCtor = case (.ordering) w of
      WqUnordered -> "Unordered"
      WqFifoThroughput -> "FifoThroughput"
      WqFifoRoundRobin -> "FifoRoundRobin"
      WqFifoHeads -> "FifoHeads"
    provisionExpr = fifoWrap baseProvision
    fifoWrap expression = case (.ordering) w of
      WqUnordered -> expression
      _ -> "withFifoIndexProvision (" <> expression <> ")"
    baseProvision = case (.provision) w of
      WqStandard -> "standardProvision"
      WqUnlogged -> "unloggedProvision"
      WqPartitioned interval retention ->
        "partitionedProvision (PartitionSpec { partitionInterval = "
          <> tshow interval
          <> ", retentionInterval = "
          <> tshow retention
          <> " })"
    outcome IAckOk = "Done"
    outcome (IRetry win) = "Retry (RetryDelay " <> windowText win <> ")"
    outcome (IDeadLetter mr) = "Dead " <> tshow (fromMaybe "dead-lettered" mr)

--------------------------------------------------------------------------------
-- First-class read models (EP-107)
--------------------------------------------------------------------------------

-- | Emit an acyclic three-module read-model vertical. @ReadModelTable@ owns the
-- qualified-table constant shared by the hand-owned query and the generated
-- runtime record; @ReadModel@ re-exports it as part of the public surface.
scaffoldReadModel :: Context -> ReadModelNode -> [ScaffoldModule]
scaffoldReadModel ctx readModel =
  [ generated "ReadModelTable" (emitReadModelTable tableModule stem readModel),
    generated "ReadModel" (emitReadModelGen ctx readModelModule tableModule readModelHolePrefix stem readModel),
    ScaffoldModule
      { path = modulePathFor readModelHolePrefix "ReadModelHoles",
        text = emitReadModelHoles tableModule readModelHolePrefix stem readModel,
        kind = HoleStub,
        origin = readModelOrigin
      }
  ]
  where
    nodeSegment = pascal ((.name) readModel)
    stem = readModelStem readModel
    readModelModule = genPrefixFor ctx nodeSegment
    tableModule = readModelModule <> ".ReadModelTable"
    readModelHolePrefix = holePrefixFor ctx nodeSegment
    readModelOrigin = nodeOrigin "readmodel" ((.name) readModel) ((.loc) readModel)
    generated leaf body =
      ScaffoldModule
        { path = modulePathFor readModelModule leaf,
          text = body,
          kind = Generated,
          origin = readModelOrigin
        }

-- | Service-aware read-model generation adds a generated query contract only
-- for the candidate typed query pair. Legacy read models stay on
-- 'scaffoldReadModel' so their generated and create-once bytes remain exact.
scaffoldReadModelForService :: Context -> CheckedService -> ReadModelNode -> [ScaffoldModule]
scaffoldReadModelForService ctx service readModel = case (.queryTypes) readModel of
  Nothing ->
    [ generated "ReadModelTable" (emitReadModelTable tableModule stem readModel),
      generated "ReadModel" (emitReadModelGenWithContract ctx readModelModule tableModule readModelHolePrefix (ownerDerivedCursor service readModel) Nothing stem readModel),
      ScaffoldModule
        { path = modulePathFor readModelHolePrefix "ReadModelHoles",
          text = emitReadModelHoles tableModule readModelHolePrefix stem readModel,
          kind = HoleStub,
          origin = readModelOrigin
        }
    ]
  Just queryPair ->
    [ generated "ReadModelTable" (emitReadModelTable tableModule stem readModel),
      generated "QueryContract" (emitReadModelQueryContract ctx queryContractModule graph stem readModel queryPair),
      generated "ReadModel" (emitReadModelGenWithContract ctx readModelModule tableModule readModelHolePrefix (ownerDerivedCursor service readModel) (Just queryContractModule) stem readModel),
      ScaffoldModule
        { path = modulePathFor readModelHolePrefix "ReadModelHoles",
          text = emitTypedReadModelHoles tableModule queryContractModule readModelHolePrefix stem readModel,
          kind = HoleStub,
          origin = readModelOrigin
        }
    ]
  where
    nodeSegment = pascal ((.name) readModel)
    stem = readModelStem readModel
    readModelModule = genPrefixFor ctx nodeSegment
    tableModule = readModelModule <> ".ReadModelTable"
    queryContractModule = readModelModule <> ".QueryContract"
    readModelHolePrefix = holePrefixFor ctx nodeSegment
    readModelOrigin = nodeOrigin "readmodel" ((.name) readModel) ((.loc) readModel)
    graph = case checkedTypeGraph service of
      Left errors -> error ("checked read-model type graph failed: " <> show errors)
      Right value -> value
    generated leaf body =
      ScaffoldModule
        { path = modulePathFor readModelModule leaf,
          text = body,
          kind = Generated,
          origin = readModelOrigin
        }

ownerDerivedCursor :: CheckedService -> ReadModelNode -> Maybe Text
ownerDerivedCursor service readModel = do
  ownerName <- case [ (.projectionOwner) supply
                    | supply <- (.resolvedProjectionSupplies) (checkedProjectionSupplies service),
                      (.queryModel) supply == (.name) readModel
                    ] of
    [name] -> Just name
    _ -> Nothing
  owner <- case [candidate | NProjectionOwner candidate <- (.nodes) (checkedSpec service), (.name) candidate == ownerName] of
    [candidate] -> Just candidate
    _ -> Nothing
  case (.delivery) owner of
    DeliveryInline -> Nothing
    DeliverySubscription -> (.subscription) owner

-- | Resolve a catalog-bound read model's physical binding to its backing
-- target's coordinates, by name. An unbound or unresolvable model is returned
-- unchanged; validation rejects those forms before scaffolding.
resolveCatalogReadModel :: Spec -> ReadModelNode -> ReadModelNode
resolveCatalogReadModel spec readModel = case (.group) readModel of
  Nothing -> readModel
  Just _ ->
    let backingName = case (.backingTarget) readModel of
          Just name -> Just name
          Nothing -> case (.observedTargets) readModel of
            [single] -> Just single
            _ -> Nothing
     in case [target | NProjectionTarget target <- (.nodes) spec, Just ((.name) target) == backingName] of
          target : _ ->
            ReadModelNode
              { name = readModel.name,
                table = target.table,
                schema = target.schema,
                columns = readModel.columns,
                version = readModel.version,
                shape = readModel.shape,
                freshness = readModel.freshness,
                supply = readModel.supply,
                group = readModel.group,
                observedTargets = readModel.observedTargets,
                backingTarget = readModel.backingTarget,
                queryTypes = readModel.queryTypes,
                loc = readModel.loc
              }
          [] -> readModel

-- | Generate one service-level catalog facade and one create-once module that
-- owns application handler/decoder bodies. The checked DSL graph owns every
-- identity and relationship; the hole supplies only executable projection
-- sets, never a second inventory.
scaffoldProjectionCatalog :: Context -> Spec -> [ScaffoldModule]
scaffoldProjectionCatalog ctx spec =
  scaffoldProjectionCatalogWith
    (projectionAggregateSourceFingerprint spec)
    ctx
    spec
    (analyzeProjectionSupplies spec)

scaffoldProjectionCatalogForService :: Context -> CheckedService -> [ScaffoldModule]
scaffoldProjectionCatalogForService ctx service =
  scaffoldProjectionCatalogWith
    (projectionAggregateSourceFingerprintForService service)
    ctx
    (checkedSpec service)
    (checkedProjectionSupplies service)

scaffoldProjectionCatalogWith :: (Name -> Text) -> Context -> Spec -> ProjectionSupplyAnalysis -> [ScaffoldModule]
scaffoldProjectionCatalogWith aggregateFingerprint ctx spec supplyAnalysis
  | not (hasProjectionCatalog spec) = []
  | otherwise =
      [ ScaffoldModule
          { path = modulePathFor (contextGeneratedPrefix ctx) "ProjectionCatalog",
            text = emitProjectionCatalogWith aggregateFingerprint ctx spec supplyAnalysis,
            kind = Generated,
            origin = "projection-catalog " <> (.name) ctx
          },
        ScaffoldModule
          { path = modulePathFor (holePrefixFor ctx "ProjectionCatalog") "ProjectionCatalogHoles",
            text = emitProjectionCatalogHoles ctx spec owners revisions externalReads,
            kind = HoleStub,
            origin = "projection-catalog " <> (.name) ctx
          }
      ]
  where
    owners = sortOn (.order) [owner | NProjectionOwner owner <- (.nodes) spec]
    revisions = sortOn (.name) [revision | NProjectionRevision revision <- (.nodes) spec]
    externalReads = sortOn (\externalRead -> ((.name) externalRead, (.version) externalRead)) [externalRead | NExternalRead externalRead <- (.nodes) spec]

emitProjectionCatalogWith :: (Name -> Text) -> Context -> Spec -> ProjectionSupplyAnalysis -> Text
emitProjectionCatalogWith aggregateFingerprint ctx spec supplyAnalysis =
  nl $
    [ generatedBanner,
      "{-# LANGUAGE OverloadedStrings #-}",
      "module " <> moduleName,
      "  ( projectionCatalog",
      "  , validatedProjectionCatalog",
      "  , projectionCatalogInventory",
      "  , projectionCatalogRegistrations",
      "  , projectionCatalogAsyncRegistrations",
      "  , projectionCatalogQuerySupplies",
      "  , registerProjectionCatalog"
    ]
      ++ map (("  , " <>) . ownerSetName) owners
      ++ map (("  , " <>) . ownerInlineViewName) inlineOwners
      ++ map (("  , " <>) . aggregateInlineViewName . fst) aggregateInlineOwners
      ++ concatMap groupExports groups
      ++ [ "  ) where",
           "",
           "import Data.List.NonEmpty (NonEmpty (..))",
           "import Effectful (Eff, IOE, (:>))"
         ]
      ++ ["import Data.Map.Strict qualified as Map" | not (null revisions)]
      ++ concatMap aggregateImports aggregateSources
      ++ projectionImports
      ++ [ "import Keiro.Projection.Catalog qualified as Catalog",
           "import Keiro.ReadModel.Rebuild qualified as Rebuild",
           "import Kiroku.Store.Effect (Store)"
         ]
      ++ ["import Kiroku.Store.Types qualified as Kiroku" | any sourceUsesCategoryName sources]
      ++ ["import Kiroku.Store.Subscription.Types qualified as KirokuSubscription" | not (null asyncOwners)]
      ++ ["import " <> holesModule <> " qualified as Holes"]
      ++ map readModelImport readModels
      ++ [ "",
           "must :: Show error => Either error value -> value",
           "must = either (error . show) id"
         ]
      ++ concatMap ownerDefinition owners
      ++ concatMap aggregateInlineDefinition aggregateInlineOwners
      ++ [ "",
           "projectionCatalog :: Catalog.ProjectionCatalog",
           "projectionCatalog =",
           "  Catalog.ProjectionCatalog",
           "    " <> renderList sourceExpr sources,
           "    " <> renderList targetExpr targets,
           "    " <> renderList groupExpr groups,
           "    " <> renderList revisionExpr revisions,
           "    " <> renderList externalReadExpr externalReads,
           "    " <> renderList subscriptionExpr asyncOwners,
           "    " <> renderList dedupExpr asyncOwners,
           "    " <> renderList queryExpr boundReadModels,
           "    " <> renderList (("Catalog.SomeProjectionSet " <>) . ownerSetName) owners,
           "",
           "validatedProjectionCatalog :: Catalog.ValidatedProjectionCatalog",
           "validatedProjectionCatalog = case Catalog.validateProjectionCatalog projectionCatalog of",
           "  Catalog.Success catalog -> catalog",
           "  Catalog.Failure diagnostics -> error (\"keiro-dsl generated an invalid projection catalog: \" <> show diagnostics)",
           "",
           "projectionCatalogInventory :: Catalog.CatalogInventory",
           "projectionCatalogInventory = Catalog.catalogInventory validatedProjectionCatalog",
           "",
           "projectionCatalogRegistrations :: [Catalog.CatalogRegistration]",
           "projectionCatalogRegistrations = Catalog.catalogRegistrations validatedProjectionCatalog",
           "",
           "projectionCatalogAsyncRegistrations :: [Catalog.AsyncProjectionRegistration]",
           "projectionCatalogAsyncRegistrations = Catalog.asyncProjectionRegistrations validatedProjectionCatalog",
           "",
           "projectionCatalogQuerySupplies :: [Catalog.ResolvedQuerySupply]",
           "projectionCatalogQuerySupplies = Catalog.resolvedQuerySupplies validatedProjectionCatalog",
           "",
           "registerProjectionCatalog :: (Store :> es) => Eff es (Either Rebuild.CatalogRegistrationError [Rebuild.GroupRebuildMetadata])",
           "registerProjectionCatalog = Rebuild.registerProjectionCatalog validatedProjectionCatalog"
         ]
      ++ concatMap groupDefinitions groups
  where
    moduleName = contextGeneratedPrefix ctx <> ".ProjectionCatalog"
    holesModule = holePrefixFor ctx "ProjectionCatalog" <> ".ProjectionCatalogHoles"
    targets = [target | NProjectionTarget target <- (.nodes) spec]
    groups = [groupNode | NRebuildGroup groupNode <- (.nodes) spec]
    revisions = sortOn (.name) [revision | NProjectionRevision revision <- (.nodes) spec]
    externalReads = sortOn (\externalRead -> ((.name) externalRead, (.version) externalRead)) [externalRead | NExternalRead externalRead <- (.nodes) spec]
    -- The catalog's list order is the declared total handler order. Keeping the
    -- sort here (rather than in the runtime) makes generated inventory and replay
    -- behavior agree even when declarations are arranged for readability.
    owners = sortOn (.order) [owner | NProjectionOwner owner <- (.nodes) spec]
    inlineOwners = [owner | owner <- owners, (.delivery) owner == DeliveryInline]
    sources = nub (concatMap (.sources) owners)
    aggregateSources = nub [aggregateName | CatalogAggregate aggregateName <- sources]
    replayableAggregateSources =
      nub
        [ aggregateName
        | owner <- owners,
          (.replay) owner == ProjectionReplayExplicit,
          CatalogAggregate aggregateName <- (.sources) owner
        ]
    asyncOwners = [owner | owner <- owners, (.delivery) owner == DeliverySubscription]
    projectionImports = case (null asyncOwners, null inlineOwners) of
      (False, False) -> ["import Keiro.Projection (AsyncProjection (..), InlineProjection (..))"]
      (False, True) -> ["import Keiro.Projection (AsyncProjection (..))"]
      (True, False) -> ["import Keiro.Projection (InlineProjection (..))"]
      (True, True) -> []
    readModels = [readModel | NReadModel readModel <- (.nodes) spec]
    supplies = (.resolvedProjectionSupplies) supplyAnalysis
    boundReadModels =
      [ readModel
      | supply <- supplies,
        readModel <- readModels,
        (.name) readModel == (.queryModel) supply
      ]
    readModelAlias readModel = "RM" <> pascal ((.name) readModel)
    readModelImport readModel = "import " <> genPrefixFor ctx (pascal ((.name) readModel)) <> ".ReadModel qualified as " <> readModelAlias readModel
    aggregateImports aggregateName =
      [ "import " <> genPrefixFor ctx aggregateName <> ".Codec qualified as " <> aggregateCodecAlias aggregateName
      | aggregateName `elem` replayableAggregateSources
      ]
        <> ["import " <> genPrefixFor ctx aggregateName <> ".Domain qualified as " <> aggregateDomainAlias aggregateName]
    aggregateCodecAlias aggregateName = pascal aggregateName <> "Codec"
    aggregateDomainAlias aggregateName = pascal aggregateName <> "Domain"
    sourceExpr source =
      "Catalog.SourceDeclaration "
        <> smart "mkSourceId" (catalogSourceId source)
        <> " "
        <> sourceScope source
        <> " "
        <> tshow (sourceFingerprint source)
        <> " "
        <> claim ("source " <> catalogSourceId source)
    sourceScope CatalogAll = "Catalog.AllStreams"
    sourceScope (CatalogCategory categoryName) = "(Catalog.CategorySource (Kiroku.CategoryName " <> tshow categoryName <> "))"
    sourceScope (CatalogAggregate aggregateName) = "(Catalog.CategorySource (Kiroku.CategoryName " <> tshow (lowerFirst aggregateName) <> "))"
    sourceFingerprint CatalogAll = "all-streams/generated-codec/v1"
    sourceFingerprint (CatalogCategory categoryName) = "category:" <> categoryName <> "/application-decoder/v1"
    sourceFingerprint (CatalogAggregate aggregateName) = aggregateFingerprint aggregateName
    sourceUsesCategoryName CatalogAll = False
    sourceUsesCategoryName CatalogCategory {} = True
    sourceUsesCategoryName CatalogAggregate {} = True
    targetExpr target =
      "Catalog.TargetDeclaration "
        <> smart "mkTargetId" ((.name) target)
        <> " (Catalog.QualifiedTable "
        <> tshow ((.schema) target)
        <> " "
        <> tshow ((.table) target)
        <> ") "
        <> (case (.reset) target of TargetClear -> "Catalog.ClearBeforeReplay"; TargetPreserve -> "Catalog.PreserveAndReconcile")
        <> " "
        <> renderList (smart "mkTargetId") ((.dependsOn) target)
        <> " "
        <> claim ("target " <> (.name) target)
    groupExpr groupNode =
      "Catalog.RebuildGroupDeclaration "
        <> smart "mkRebuildGroupId" ((.name) groupNode)
        <> " "
        <> renderList (smart "mkTargetId") ((.order) groupNode)
        <> " [] "
        <> claim ("rebuild-group " <> (.name) groupNode)
    revisionExpr revision =
      "Catalog.ProjectionRevision "
        <> smart "mkProjectionRevisionId" ((.name) revision)
        <> " "
        <> smart "mkRebuildGroupId" ((.group) revision)
        <> " (Map.fromList "
        <> renderList (revisionTargetExpr revision) ((.targets) revision)
        <> ") "
        <> renderList (revisionLiveHandlerExpr revision) (revisionOwners revision)
        <> " "
        <> "[Catalog.RevisionReplayAdapter "
        <> tshow ((.name) revision <> "/replay")
        <> " 1 "
        <> revisionRequiredTargets revision
        <> " Holes."
        <> revisionReplayName revision
        <> "] "
        <> "[Catalog.RevisionVerification "
        <> tshow ((.name) revision <> "/verification")
        <> " 1 "
        <> revisionRequiredTargets revision
        <> " Holes."
        <> revisionVerificationName revision
        <> "] [] "
        <> claim ("projection-revision " <> (.name) revision)
    revisionOwners revision = [owner | owner <- owners, (.group) owner == (.group) revision]
    revisionLiveHandlerExpr revision owner =
      "Catalog.RevisionLiveHandler "
        <> tshow ((.name) revision <> "/" <> (.name) owner <> "/live")
        <> " 1 "
        <> revisionLiveDeliveryExpr owner
        <> " "
        <> renderList (smart "mkTargetId") ((.targets) owner)
        <> " Holes."
        <> revisionOwnerLiveName revision owner
    revisionLiveDeliveryExpr owner = case (.delivery) owner of
      DeliveryInline ->
        "(Catalog.RevisionInlineDelivery "
          <> smart "mkProjectionId" ((.name) owner)
          <> " "
          <> tshow ((.name) owner)
          <> ")"
      DeliverySubscription ->
        "(Catalog.RevisionSubscriptionDelivery "
          <> smart "mkProjectionId" ((.name) owner)
          <> " "
          <> smart "mkSubscriptionId" (fromMaybe "" ((.subscription) owner))
          <> " "
          <> smart "mkDedupKeyId" (fromMaybe "" ((.dedup) owner))
          <> ")"
    revisionTargetExpr revision target =
      "("
        <> smart "mkTargetId" ((.target) target)
        <> ", Catalog.TargetProvisioner "
        <> tshow ((.provisioner) target)
        <> " "
        <> T.pack (show ((.provisionerVersion) target))
        <> " (Catalog.TargetSchemaVersion "
        <> tshow ((.schemaVersion) target)
        <> ") "
        <> tshow ((.expectedShape) target)
        <> " Holes."
        <> revisionProvisionName revision target
        <> " "
        <> tshow ((.validator) target)
        <> " "
        <> T.pack (show ((.validatorVersion) target))
        <> " (Just Holes."
        <> revisionValidateName revision target
        <> ") "
        <> renderList promotionObjectExpr ((.promotionObjects) target)
        <> ")"
    externalReadExpr externalRead =
      "Catalog.AllRowsExternalRead "
        <> smart "mkExternalReadContractId" ((.name) externalRead)
        <> " (Catalog.ExternalReadContractVersion "
        <> T.pack (show ((.version) externalRead))
        <> ") "
        <> smart "mkQueryModelId" ((.queryModel) externalRead)
        <> " (Catalog.QualifiedSqlType "
        <> tshow ((.resultSchema) externalRead)
        <> " "
        <> tshow ((.resultType) externalRead)
        <> ") "
        <> tshow (externalReadShape externalRead)
        <> " "
        <> nonEmptyList (smart "mkProjectionRevisionId") ((.compatibleRevisions) externalRead)
        <> " "
        <> T.pack (show ((.surfaceGeneration) externalRead))
        <> " "
        <> claim ("external-read " <> (.name) externalRead <> " v" <> T.pack (show ((.version) externalRead)))
    externalReadShape externalRead = case [(.shape) readModel | readModel <- readModels, (.name) readModel == (.queryModel) externalRead] of
      shape : _ -> shape
      [] -> "keiro-dsl invariant: validated external read query is missing"
    promotionObjectExpr promotionObject =
      "Catalog.PromotionObjectName "
        <> ( case (.kind) promotionObject of
               PromotionIndexNode -> "Catalog.PromotionIndex"
               PromotionConstraintNode -> "Catalog.PromotionConstraint"
               PromotionOwnedSequenceNode -> "Catalog.PromotionOwnedSequence"
           )
        <> " "
        <> tshow ((.generationName) promotionObject)
        <> " "
        <> tshow ((.canonicalName) promotionObject)
    revisionRequiredTargets revision = renderList (smart "mkTargetId") (map (.target) ((.targets) revision))
    subscriptionExpr owner =
      "Catalog.SubscriptionDeclaration "
        <> smart "mkSubscriptionId" (fromMaybe "" ((.subscription) owner))
        <> " "
        <> tshow (fromMaybe "" ((.subscription) owner))
        <> " "
        <> smart "mkSourceId" (catalogSourceId (ownerPrimarySource owner))
        <> " "
        <> checkpointOnMissingExpr owner
        <> " "
        <> claim ("projection-owner " <> (.name) owner <> " subscription")
    dedupExpr owner =
      "Catalog.DedupKeyDeclaration "
        <> smart "mkDedupKeyId" (fromMaybe "" ((.dedup) owner))
        <> " "
        <> tshow (fromMaybe "" ((.dedup) owner))
        <> " "
        <> claim ("projection-owner " <> (.name) owner <> " dedup")
    queryExpr readModel =
      "Catalog.SomeQueryModelBinding (Catalog.QueryModelBinding "
        <> smart "mkQueryModelId" ((.name) readModel)
        <> " "
        <> readModelAlias readModel
        <> "."
        <> readModelStem readModel
        <> "ReadModel "
        <> smart "mkRebuildGroupId" (fromMaybe "" ((.group) readModel))
        <> " "
        <> renderList (smart "mkTargetId") (sort ((.observedTargets) readModel))
        <> " "
        <> claim ("readmodel " <> (.name) readModel)
        <> ")"
    ownerSetName owner = lowerFirst (pascal ((.name) owner)) <> "ProjectionSet"
    ownerInlineViewName owner = lowerFirst (pascal ((.name) owner)) <> "InlineProjections"
    aggregateInlineViewName aggregateName = lowerFirst (pascal aggregateName) <> "InlineProjections"
    aggregateInlineOwners =
      [ (aggregateName, matchingOwners)
      | aggregateName <- sort aggregateSources,
        let matchingOwners =
              [ owner
              | owner <- inlineOwners,
                ownerPrimarySource owner == CatalogAggregate aggregateName
              ],
        not (null matchingOwners)
      ]
    ownerEventType owner = case ownerPrimarySource owner of
      CatalogAggregate aggregateName -> aggregateDomainAlias aggregateName <> "." <> pascal aggregateName <> "Event"
      _ -> "Holes." <> pascal ((.name) owner) <> "Event"
    ownerDefinition owner =
      [ "",
        ownerSetName owner <> " :: Catalog.ProjectionSet " <> ownerEventType owner,
        ownerSetName owner <> " =",
        "  Catalog.ProjectionSet",
        "    " <> smart "mkSourceId" (catalogSourceId (ownerPrimarySource owner)),
        "    (Catalog.ProjectionDefinition",
        "      " <> smart "mkProjectionId" ((.name) owner),
        "      " <> smart "mkRebuildGroupId" ((.group) owner),
        "      " <> nonEmptyList (smart "mkTargetId") ((.targets) owner),
        "      " <> replayPolicyExpr owner,
        "      (" <> handlerExpr owner <> " :| [])",
        "      " <> claim ("projection-owner " <> (.name) owner),
        "      :| [])",
        "    " <> claim ("projection-owner " <> (.name) owner <> " source")
      ]
        ++ if (.delivery) owner == DeliveryInline
          then
            [ "",
              ownerInlineViewName owner <> " :: [InlineProjection " <> ownerEventType owner <> "]",
              ownerInlineViewName owner <> " = Catalog.typedInlineProjections validatedProjectionCatalog " <> ownerSetName owner
            ]
          else []
    aggregateInlineDefinition (aggregateName, sourceOwners) =
      [ "",
        aggregateInlineViewName aggregateName <> " :: [InlineProjection " <> aggregateDomainAlias aggregateName <> "." <> pascal aggregateName <> "Event]",
        aggregateInlineViewName aggregateName
          <> " = concat ["
          <> T.intercalate ", " (map ownerInlineViewName sourceOwners)
          <> "]"
      ]
    replayPolicyExpr owner = case (.replay) owner of
      ProjectionLiveOnly reason -> "(Catalog.LiveOnly (Catalog.LiveOnlyReason " <> tshow reason <> "))"
      ProjectionReplayExplicit -> case ownerPrimarySource owner of
        CatalogAggregate aggregateName ->
          "(Catalog.Replayable (Catalog.replayAdapterFromCodec "
            <> aggregateCodecAlias aggregateName
            <> "."
            <> lowerFirst aggregateName
            <> "Codec Holes."
            <> ownerReplayApplyName owner
            <> "))"
        _ ->
          "(Catalog.Replayable (Catalog.ReplayAdapter Holes."
            <> ownerReplayDecodeName owner
            <> " Holes."
            <> ownerReplayApplyName owner
            <> "))"
    handlerExpr owner = case (.delivery) owner of
      DeliveryInline ->
        "Catalog.InlineHandler (InlineProjection "
          <> tshow ((.name) owner)
          <> " Holes."
          <> ownerLiveApplyName owner
          <> ") "
          <> claim ("projection-owner " <> (.name) owner <> " inline-handler")
      DeliverySubscription ->
        "Catalog.AsyncHandler (AsyncProjection "
          <> tshow (fromMaybe "" ((.dedup) owner))
          <> " "
          <> tshow (ownerQueryRegistry owner)
          <> " "
          <> tshow (fromMaybe "" ((.subscription) owner))
          <> " Holes."
          <> ownerLiveApplyName owner
          <> " Holes."
          <> ownerIdempotencyName owner
          <> ") "
          <> smart "mkSubscriptionId" (fromMaybe "" ((.subscription) owner))
          <> " "
          <> smart "mkDedupKeyId" (fromMaybe "" ((.dedup) owner))
          <> " "
          <> claim ("projection-owner " <> (.name) owner <> " async-handler")
    ownerQueryRegistry owner = case matchingReadModels owner of
      readModel : _ -> registryNameFor ((.name) ctx) readModel
      [] -> ""
    matchingReadModels owner =
      [ readModel
      | supply <- supplies,
        (.projectionOwner) supply == (.name) owner,
        readModel <- boundReadModels,
        (.name) readModel == (.queryModel) supply
      ]
    ownerLiveApplyName owner = "apply" <> pascal ((.name) owner) <> "Live"
    ownerReplayApplyName owner = "apply" <> pascal ((.name) owner) <> "Replay"
    ownerReplayDecodeName owner = "decode" <> pascal ((.name) owner) <> "Replay"
    ownerIdempotencyName owner = lowerFirst (pascal ((.name) owner)) <> "IdempotencyKey"
    revisionProvisionName revision target = "provision" <> pascal ((.name) revision) <> pascal ((.target) target)
    revisionValidateName revision target = "validate" <> pascal ((.name) revision) <> pascal ((.target) target)
    revisionOwnerLiveName revision owner = "apply" <> pascal ((.name) revision) <> pascal ((.name) owner) <> "Live"
    revisionReplayName revision = "apply" <> pascal ((.name) revision) <> "Replay"
    revisionVerificationName revision = "verify" <> pascal ((.name) revision)
    groupIdName groupNode = lowerFirst (pascal ((.name) groupNode)) <> "RebuildGroupId"
    groupStartName groupNode = "start" <> pascal ((.name) groupNode) <> "Rebuild"
    groupExports groupNode = ["  , " <> groupIdName groupNode, "  , " <> groupStartName groupNode]
    groupDefinitions groupNode =
      [ "",
        groupIdName groupNode <> " :: Catalog.RebuildGroupId",
        groupIdName groupNode <> " = " <> smart "mkRebuildGroupId" ((.name) groupNode),
        "",
        groupStartName groupNode <> " :: (IOE :> es, Store :> es) => Rebuild.RebuildOptions -> Eff es (Either Rebuild.CatalogRebuildError Rebuild.RebuildRunReport)",
        groupStartName groupNode <> " = Rebuild.startCatalogRebuild validatedProjectionCatalog " <> groupIdName groupNode
      ]
    smart constructor value = "(must (Catalog." <> constructor <> " " <> tshow value <> "))"
    claim value = smart "mkClaimSite" value
    renderList render values = "[" <> T.intercalate ", " (map render values) <> "]"
    nonEmptyList _ [] = "error \"keiro-dsl invariant: validated projection owner has no targets\""
    nonEmptyList render (value : values) = "(" <> render value <> " :| " <> renderList render values <> ")"
    ownerPrimarySource owner = case (.sources) owner of
      source : _ -> source
      [] -> CatalogAll
    checkpointOnMissingExpr owner = case (.checkpointOnMissing) owner of
      [CheckpointFromBeginning] -> "KirokuSubscription.FromBeginning"
      [CheckpointFromCurrentHead] -> "KirokuSubscription.FromCurrentHead"
      [CheckpointFail] -> "KirokuSubscription.FailIfMissing"
      _ -> "error \"keiro-dsl invariant: validated subscription owner must declare exactly one checkpoint-on-missing policy\""

emitProjectionCatalogHoles :: Context -> Spec -> [ProjectionOwnerNode] -> [ProjectionRevisionNode] -> [ExternalReadNode] -> Text
emitProjectionCatalogHoles ctx spec owners revisions externalReads =
  nl $
    [ "-- This is a HAND-OWNED hole module. keiro-dsl creates it once and never overwrites it.",
      "module " <> moduleName,
      "  ( " <> T.intercalate "\n  , " exports,
      "  ) where",
      ""
    ]
      ++ ["import " <> genPrefixFor ctx aggregateName <> ".Domain (" <> pascal aggregateName <> "Event)" | aggregateName <- aggregateSources]
      ++ ["import Data.Text (Text)" | not (null revisions)]
      ++ ["import Data.List.NonEmpty (NonEmpty (..))" | not (null externalReads)]
      ++ [ "import Hasql.Transaction qualified as Tx",
           "import Keiro.Projection.Catalog qualified as Catalog",
           "import Kiroku.Store.Types (EventId, RecordedEvent)",
           ""
         ]
      ++ ( if null externalReads
             then []
             else
               [ "must :: Show error => Either error value -> value",
                 "must = either (error . show) id",
                 ""
               ]
         )
      ++ concatMap ownerStubs owners
      ++ concatMap revisionStubs revisions
      ++ concatMap externalReadStubs externalReads
  where
    moduleName = holePrefixFor ctx "ProjectionCatalog" <> ".ProjectionCatalogHoles"
    aggregateSources = nub [aggregateName | owner <- owners, CatalogAggregate aggregateName <- (.sources) owner]
    exports = concatMap ownerExports owners <> concatMap revisionExports revisions <> map externalReadKeyedName externalReads
    ownerExports owner =
      [pascal ((.name) owner) <> "Event" | not (isAggregateSource owner)]
        <> [ownerLiveApplyName owner]
        <> [ownerIdempotencyName owner | (.delivery) owner == DeliverySubscription]
        <> case (.replay) owner of
          ProjectionLiveOnly _ -> []
          ProjectionReplayExplicit -> [ownerReplayApplyName owner] <> [ownerReplayDecodeName owner | not (isAggregateSource owner)]
    ownerStubs owner =
      ["-- Projection owner " <> (.name) owner <> " (order " <> T.pack (show ((.order) owner)) <> ")."]
        <> ["data " <> ownerEventType owner <> " = " <> ownerEventType owner | not (isAggregateSource owner)]
        <> [ownerLiveSignature owner, ownerLiveApplyName owner <> " = error \"HOLE: fill " <> (.name) owner <> " live apply\""]
        <> ( if (.delivery) owner == DeliverySubscription
               then
                 [ ownerIdempotencyName owner <> " :: RecordedEvent -> EventId",
                   ownerIdempotencyName owner <> " = error \"HOLE: return the durable event id for " <> (.name) owner <> "\""
                 ]
               else []
           )
        <> replayStubs owner
        <> [""]
    revisionExports revision =
      concatMap (\target -> [revisionProvisionName revision target, revisionValidateName revision target]) ((.targets) revision)
        <> map (revisionOwnerLiveName revision) (revisionOwners revision)
        <> [revisionReplayName revision, revisionVerificationName revision]
    revisionStubs revision =
      ["-- Projection revision " <> (.name) revision <> "."]
        <> concatMap targetStubs ((.targets) revision)
        <> concatMap liveStubs (revisionOwners revision)
        <> [ revisionReplayName revision <> " :: Catalog.PhysicalTargets -> RecordedEvent -> Tx.Transaction (Either Catalog.ReplayDecodeError Bool)",
             revisionReplayName revision <> " = error \"HOLE: replay revision " <> (.name) revision <> " through PhysicalTargets\"",
             revisionVerificationName revision <> " :: Catalog.PhysicalTargets -> Tx.Transaction (Either Text ())",
             revisionVerificationName revision <> " = error \"HOLE: verify revision " <> (.name) revision <> " staging targets\"",
             ""
           ]
      where
        liveStubs owner =
          [ revisionOwnerLiveName revision owner <> " :: Catalog.PhysicalTargets -> RecordedEvent -> Tx.Transaction ()",
            revisionOwnerLiveName revision owner <> " = error \"HOLE: apply " <> (.name) owner <> " live events for revision " <> (.name) revision <> " through its owned PhysicalTargets\""
          ]
        targetStubs target =
          [ revisionProvisionName revision target <> " :: Catalog.TargetProvisioningContext -> Tx.Transaction ()",
            revisionProvisionName revision target <> " = error \"HOLE: provision target " <> (.target) target <> " for revision " <> (.name) revision <> "\"",
            revisionValidateName revision target <> " :: Catalog.TargetProvisioningContext -> Tx.Transaction (Either [Catalog.TargetSchemaViolation] Catalog.TargetSchemaEvidence)",
            revisionValidateName revision target <> " = error \"HOLE: validate target " <> (.target) target <> " for revision " <> (.name) revision <> "\""
          ]
    externalReadStubs externalRead =
      [ "-- Keyed alternative for external-read " <> (.name) externalRead <> " v" <> T.pack (show ((.version) externalRead)) <> ".",
        "-- Supply typed arguments plus an application-owned private SQL function; do not grant callers access to that inner function.",
        externalReadKeyedName externalRead <> " :: [Catalog.SqlFunctionArgument] -> Catalog.QualifiedFunction -> Int -> Catalog.ExternalReadContract",
        externalReadKeyedName externalRead <> " arguments privateImplementation privateImplementationVersion =",
        "  Catalog.KeyedExternalRead",
        "    " <> smart "mkExternalReadContractId" ((.name) externalRead),
        "    (Catalog.ExternalReadContractVersion " <> T.pack (show ((.version) externalRead)) <> ")",
        "    " <> smart "mkQueryModelId" ((.queryModel) externalRead),
        "    arguments",
        "    (Catalog.QualifiedSqlType " <> tshow ((.resultSchema) externalRead) <> " " <> tshow ((.resultType) externalRead) <> ")",
        "    privateImplementation",
        "    privateImplementationVersion",
        "    " <> tshow (externalReadShape externalRead),
        "    " <> nonEmptyList (smart "mkProjectionRevisionId") ((.compatibleRevisions) externalRead),
        "    " <> T.pack (show ((.surfaceGeneration) externalRead)),
        "    " <> smart "mkClaimSite" ("external-read " <> (.name) externalRead <> " v" <> T.pack (show ((.version) externalRead)) <> " keyed helper"),
        ""
      ]
    replayStubs owner = case (.replay) owner of
      ProjectionLiveOnly _ -> []
      ProjectionReplayExplicit ->
        ( if not (isAggregateSource owner)
            then
              [ ownerReplayDecodeName owner <> " :: RecordedEvent -> Catalog.ReplayDecodeResult " <> ownerEventType owner,
                ownerReplayDecodeName owner <> " = error \"HOLE: classify and decode every " <> (.name) owner <> " source event\""
              ]
            else []
        )
          <> [ ownerReplayApplyName owner <> " :: " <> ownerEventType owner <> " -> RecordedEvent -> Tx.Transaction ()",
               ownerReplayApplyName owner <> " = error \"HOLE: fill " <> (.name) owner <> " replay apply without live-only side effects\""
             ]
    ownerLiveSignature owner =
      ownerLiveApplyName owner <> " :: " <> case (.delivery) owner of
        DeliveryInline -> ownerEventType owner <> " -> RecordedEvent -> Tx.Transaction ()"
        DeliverySubscription -> "RecordedEvent -> Tx.Transaction ()"
    ownerEventType owner = case ownerPrimarySource owner of
      CatalogAggregate aggregateName -> pascal aggregateName <> "Event"
      _ -> pascal ((.name) owner) <> "Event"
    isAggregateSource owner = case ownerPrimarySource owner of CatalogAggregate {} -> True; _ -> False
    ownerPrimarySource owner = case (.sources) owner of source : _ -> source; [] -> CatalogAll
    ownerLiveApplyName owner = "apply" <> pascal ((.name) owner) <> "Live"
    ownerReplayApplyName owner = "apply" <> pascal ((.name) owner) <> "Replay"
    ownerReplayDecodeName owner = "decode" <> pascal ((.name) owner) <> "Replay"
    ownerIdempotencyName owner = lowerFirst (pascal ((.name) owner)) <> "IdempotencyKey"
    revisionProvisionName revision target = "provision" <> pascal ((.name) revision) <> pascal ((.target) target)
    revisionValidateName revision target = "validate" <> pascal ((.name) revision) <> pascal ((.target) target)
    revisionOwners revision = [owner | owner <- owners, (.group) owner == (.group) revision]
    revisionOwnerLiveName revision owner = "apply" <> pascal ((.name) revision) <> pascal ((.name) owner) <> "Live"
    revisionReplayName revision = "apply" <> pascal ((.name) revision) <> "Replay"
    revisionVerificationName revision = "verify" <> pascal ((.name) revision)
    externalReadKeyedName externalRead = lowerFirst (pascal ((.name) externalRead)) <> "V" <> T.pack (show ((.version) externalRead)) <> "KeyedExternalRead"
    externalReadShape externalRead = case [(.shape) readModel | NReadModel readModel <- (.nodes) spec, (.name) readModel == (.queryModel) externalRead] of
      shape : _ -> shape
      [] -> "keiro-dsl invariant: validated external read query is missing"
    smart constructor value = "(must (Catalog." <> constructor <> " " <> tshow value <> "))"
    nonEmptyList _ [] = "error \"keiro-dsl invariant: validated external read has no compatible revisions\""
    nonEmptyList render (value : values) = "(" <> render value <> " :| [" <> T.intercalate ", " (map render values) <> "])"

catalogSourceId :: CatalogSource -> Text
catalogSourceId CatalogAll = "all"
catalogSourceId (CatalogCategory categoryName) = "category:" <> categoryName
catalogSourceId (CatalogAggregate aggregateName) = "aggregate:" <> aggregateName

modulePathFor :: Text -> Text -> FilePath
modulePathFor prefix leaf = T.unpack (T.replace "." "/" prefix <> "/" <> leaf <> ".hs")

-- | The shared lowerCamel stem for a read model's declarations and imports.
-- Derive from the complete logical name so keyword segments remain capitalized.
readModelStem :: ReadModelNode -> Text
readModelStem = lowerFirst . pascal . (.name)

emitReadModelTable :: Text -> Text -> ReadModelNode -> Text
emitReadModelTable tableModule stem readModel =
  nl
    [ generatedBanner,
      "module " <> tableModule <> " (" <> qualifiedName <> ") where",
      "",
      "import Data.Text (Text)",
      "import Keiro.Connection (qualifyTable)",
      "",
      "-- The fully-qualified, double-quoted data-table reference.",
      qualifiedName <> " :: Text",
      qualifiedName <> " = qualifyTable " <> tshow ((.schema) readModel) <> " " <> tshow ((.table) readModel)
    ]
  where
    qualifiedName = stem <> "QualifiedTable"

emitReadModelQueryContract :: Context -> Text -> TypeGraph -> Text -> ReadModelNode -> ReadModelQueryTypes -> Text
emitReadModelQueryContract ctx queryContractModule graph stem readModel queryPair =
  nl $
    [ generatedBanner,
      "module " <> queryContractModule,
      "  ( " <> queryInputType,
      "  , " <> queryResultType,
      "  ) where",
      ""
    ]
      <> imports
      <> ["" | not (null imports)]
      <> [ "type " <> queryInputType <> " = " <> renderType inputExpression,
           "type " <> queryResultType <> " = " <> renderType resultExpression
         ]
  where
    queryInputType = pascal stem <> "QueryInput"
    queryResultType = pascal stem <> "QueryResult"
    inputExpression = resolve "input" ((.inputLoc) queryPair) ((.input) queryPair)
    resultExpression = resolve "result" ((.resultLoc) queryPair) ((.result) queryPair)
    expressions = [inputExpression, resultExpression]
    plans = map plan expressions
    references =
      Set.unions (map consumerTypeReferences plans)
        <> Set.fromList
          [ consumerNominalLeafTypeReference ctx leaf
          | expression <- expressions,
            leaf@NominalLeaf {ownership = GeneratedLeaf} <- directNominalLeaves expression
          ]
    reservedNames = Set.fromList [queryInputType, queryResultType, "Day", "Map", "Natural", "Text", "UTCTime", "Value"]
    importPlan = planImportsOrDie queryContractModule reservedNames references
    imports =
      ["import Data.Aeson (Value)" | any typeUsesJson expressions]
        <> ["import Data.Map.Strict (Map)" | any typeUsesMap expressions]
        <> ["import Data.Set (Set)" | any typeUsesTextSet expressions]
        <> ["import Data.Text (Text)" | any typeUsesText expressions]
        <> ["import Data.Time (UTCTime)" | any typeUsesTime expressions]
        <> ["import Data.Time.Calendar (Day)" | any typeUsesDay expressions]
        <> ["import Numeric.Natural (Natural)" | any typeUsesNatural expressions]
        <> T.lines (renderPlannedImports importPlan)
    resolve position location expression =
      either
        (\failure -> error ("checked read-model query " <> T.unpack position <> " failed: " <> show failure))
        id
        (resolveTypeExpression graph owner location expression)
      where
        owner = "readmodel '" <> (.name) readModel <> "' query " <> position
    plan expression =
      either
        (error . ("validated read-model consumer type planning failed: " <>) . show)
        id
        (planConsumerType graph expression)
    renderType expression =
      unHaskellTypeOccurrence $
        either
          (error . ("validated read-model consumer type rendering failed: " <>) . show)
          id
          (renderConsumerType (generatedNominalModule ctx) importPlan graph expression)

emitReadModelGen :: Context -> Text -> Text -> Text -> Text -> ReadModelNode -> Text
emitReadModelGen ctx readModelModule tableModule readModelHolePrefix stem readModel =
  emitReadModelGenWithContract ctx readModelModule tableModule readModelHolePrefix Nothing Nothing stem readModel

emitReadModelGenWithContract :: Context -> Text -> Text -> Text -> Maybe Text -> Maybe Text -> Text -> ReadModelNode -> Text
emitReadModelGenWithContract ctx readModelModule tableModule readModelHolePrefix resolvedCursor queryContractModule stem readModel =
  nl $
    renderGeneratedLanguagePragmas [ExtOverloadedRecordDot | emitsLegacyAsync]
      <> [ generatedBanner,
           "module " <> readModelModule <> ".ReadModel",
           "  ( " <> T.intercalate "\n  , " exports,
           "  ) where",
           ""
         ]
      ++ (if not catalogManaged then ["import Data.Functor (void)", "import Effectful (Eff, (:>))"] else [])
      ++ ["import " <> tableModule <> " (" <> qualifiedName <> ")"]
      ++ ["import " <> contractModule <> " (" <> queryInputType <> ", " <> queryResultType <> ")" | Just contractModule <- [queryContractModule]]
      ++ ["import " <> readModelHolePrefix <> ".ReadModelHoles (" <> T.intercalate ", " holeImports <> ")"]
      ++ asyncImports
      ++ [ "import Keiro.ReadModel (" <> readModelImports <> ")"
         ]
      ++ (if not catalogManaged then ["import Keiro.ReadModel.Rebuild qualified as Rebuild", "import Kiroku.Store.Effect (Store)", "import Kiroku.Store.Types (" <> kirokuTypes <> ")"] else [])
      ++ readModelDefinition
      ++ legacyLifecycleDefinitions
      ++ asyncDefinition
  where
    catalogManaged = (.group) readModel /= Nothing
    ownerDerived = (.supply) readModel == OwnerDerivedSupply
    emitsLegacyAsync = not ownerDerived && not catalogManaged && legacyReadModelFeed readModel == Just RmSubscription
    registryName = registryNameFor ((.name) ctx) readModel
    subscriptionName = subscriptionNameFor ((.name) ctx) readModel
    asyncName = registryName <> "-async"
    readModelName = stem <> "ReadModel"
    qualifiedName = stem <> "QualifiedTable"
    registerName = "register" <> pascal stem
    startName = "start" <> pascal stem <> "Rebuild"
    finishName = "finish" <> pascal stem <> "Rebuild"
    abandonName = "abandon" <> pascal stem <> "Rebuild"
    asyncValueName = stem <> "AsyncProjection"
    queryInputType = pascal stem <> "QueryInput"
    queryResultType = pascal stem <> "QueryResult"
    queryName = stem <> "Query"
    applyName = "apply" <> pascal stem
    exports =
      [ readModelName,
        qualifiedName
      ]
        ++ (if not catalogManaged then [registerName, startName, finishName, abandonName] else [])
        ++ [asyncValueName | emitsLegacyAsync]
    holeImports = (if queryContractModule == Nothing then [queryInputType, queryResultType] else []) ++ [queryName] ++ [applyName | emitsLegacyAsync]
    asyncImports = ["import Keiro.Projection (AsyncProjection (..))" | emitsLegacyAsync]
    readModelImports =
      if ownerDerived
        then
          T.intercalate
            ", "
            ( ["QueryCursorAuthority (..)", "ReadModel", "ReadModelBlueprint (..)"]
                <> ( case (.freshness) readModel of
                       FreshnessImmediate -> ["immediateReadModel"]
                       FreshnessWaitForHead {} -> ["HeadScope (..)", "headWaitingReadModel"]
                   )
                <> if not catalogManaged then ["ReadModelMetadata", "registerReadModel"] else []
            )
        else
          "ConsistencyMode (..), ReadModel (..)"
            <> if catalogManaged
              then ", StrongScope (..)"
              else ", ReadModelMetadata, StrongScope (..), registerReadModel"
    kirokuTypes = case legacyReadModelFeed readModel of
      Just RmSubscription -> "GlobalPosition, RecordedEvent (..)"
      _ -> "GlobalPosition"
    projectionNames = case legacyReadModelFeed readModel of
      Just RmSubscription -> "[" <> tshow asyncName <> "]"
      _ -> "[]"
    readModelDefinition =
      [ "",
        readModelName <> " :: ReadModel " <> queryInputType <> " " <> queryResultType,
        readModelName <> " ="
      ]
        <> if ownerDerived
          then truthfulDefinition
          else legacyDefinition
    truthfulDefinition =
      ( case (.freshness) readModel of
          FreshnessImmediate -> ["  immediateReadModel " <> readModelBlueprintName]
          FreshnessWaitForHead scope ->
            [ "  case headWaitingReadModel " <> headScopeExpr scope <> " " <> readModelBlueprintName <> " of",
              "    Left definitionError -> error (\"keiro-dsl generated an invalid waiting read model: \" <> show definitionError)",
              "    Right model -> model"
            ]
      )
        <> [ "",
             readModelBlueprintName <> " :: ReadModelBlueprint " <> queryInputType <> " " <> queryResultType,
             readModelBlueprintName <> " =",
             "  ReadModelBlueprint",
             "    { name = " <> tshow registryName,
             "    , tableName = " <> tshow ((.table) readModel),
             "    , schema = " <> tshow ((.schema) readModel),
             "    , version = " <> tshow' ((.version) readModel),
             "    , shapeHash = " <> tshow ((.shape) readModel),
             "    , cursorAuthority = " <> maybe "NoQueryCursor" (("DurableQueryCursor " <>) . tshow) resolvedCursor,
             "    , query = " <> queryName,
             "    }"
           ]
    legacyDefinition =
      [ "  ReadModel",
        "    { name = " <> tshow registryName,
        "    , tableName = " <> tshow ((.table) readModel),
        "    , schema = " <> tshow ((.schema) readModel),
        "    , subscriptionName = " <> tshow subscriptionName,
        "    , version = " <> tshow' ((.version) readModel),
        "    , shapeHash = " <> tshow ((.shape) readModel),
        "    , defaultConsistency = " <> consistencyExpr legacyConsistency,
        "    , strongScope = " <> scopeExpr legacyScope,
        "    , query = " <> queryName,
        "    }"
      ]
    readModelBlueprintName = stem <> "ReadModelBlueprint"
    legacyConsistency = fromMaybe Eventual (legacyReadModelConsistency readModel)
    legacyScope = legacyReadModelScope readModel
    headScopeExpr RmEntireLog = "EntireVisibleLog"
    headScopeExpr (RmCategory categoryName) = "(CategoryVisibleHead " <> tshow categoryName <> ")"
    legacyLifecycleDefinitions
      | not catalogManaged =
          [ "",
            "-- Call once at projection startup before serving queries.",
            registerName <> " :: (Store :> es) => Eff es ()",
            registerName <> " =",
            "  void (registerReadModel " <> tshow registryName <> " " <> tshow' ((.version) readModel) <> " " <> tshow ((.shape) readModel) <> ")",
            "",
            startName <> " :: (Store :> es) => GlobalPosition -> Eff es ReadModelMetadata",
            startName <> " =",
            "  Rebuild.startRebuild " <> readModelName <> " " <> projectionNames,
            "",
            finishName <> " :: (Store :> es) => GlobalPosition -> Eff es (Either Rebuild.RebuildError ReadModelMetadata)",
            finishName <> " =",
            "  Rebuild.finishRebuild " <> readModelName <> " " <> projectionNames,
            "",
            abandonName <> " :: (Store :> es) => Eff es ReadModelMetadata",
            abandonName <> " = Rebuild.abandonRebuild " <> readModelName
          ]
      | otherwise = []
    asyncDefinition
      | emitsLegacyAsync =
          [ "",
            asyncValueName <> " :: AsyncProjection",
            asyncValueName <> " =",
            "  AsyncProjection",
            "    { name = " <> tshow asyncName,
            "    , readModelName = " <> tshow registryName,
            "    , subscriptionName = " <> tshow subscriptionName,
            "    , applyRecorded = " <> applyName,
            "    , idempotencyKey = \\recorded -> recorded.eventId",
            "    }"
          ]
      | otherwise = []
    consistencyExpr Strong = "Strong"
    consistencyExpr Eventual = "Eventual"
    scopeExpr Nothing = "EntireLog"
    scopeExpr (Just RmEntireLog) = "EntireLog"
    scopeExpr (Just (RmCategory categoryName)) = "CategoryHead " <> tshow categoryName

emitReadModelHoles :: Text -> Text -> Text -> ReadModelNode -> Text
emitReadModelHoles tableModule readModelHolePrefix stem readModel =
  nl $
    [ "-- This is a HAND-OWNED hole module. keiro-dsl creates it once and never overwrites it.",
      "module " <> readModelHolePrefix <> ".ReadModelHoles",
      "  ( " <> T.intercalate "\n  , " exports,
      "  ) where",
      "",
      "import " <> tableModule <> " (" <> qualifiedName <> ")",
      "import Hasql.Transaction qualified as Tx"
    ]
      ++ ["import Kiroku.Store.Types (RecordedEvent(..))" | emitsLegacyAsync]
      ++ [ "",
           "-- HOLE: replace these aliases with the real query input and result types.",
           "type " <> queryInputType <> " = ()",
           "type " <> queryResultType <> " = ()",
           "",
           "-- HOLE: query " <> qualifiedTableLiteral readModel <> " via " <> qualifiedName <> "; never rely on search_path.",
           "-- Declared columns:"
         ]
      ++ map (("--   " <>) . readModelColumnDoc) ((.columns) readModel)
      ++ [ queryName <> " :: " <> queryInputType <> " -> Tx.Transaction " <> queryResultType,
           queryName <> " _input = " <> qualifiedName <> " `seq` error " <> tshow ("HOLE: fill " <> (.name) readModel <> " query")
         ]
      ++ applyStub
  where
    qualifiedName = stem <> "QualifiedTable"
    queryInputType = pascal stem <> "QueryInput"
    queryResultType = pascal stem <> "QueryResult"
    queryName = stem <> "Query"
    applyName = "apply" <> pascal stem
    emitsLegacyAsync = (.group) readModel == Nothing && legacyReadModelFeed readModel == Just RmSubscription
    exports = [queryInputType, queryResultType, queryName] ++ [applyName | emitsLegacyAsync]
    applyStub
      | emitsLegacyAsync =
          [ "",
            "-- HOLE: apply one recorded event; runtime deduplication makes redelivery safe.",
            applyName <> " :: RecordedEvent -> Tx.Transaction ()",
            applyName <> " _recorded = error " <> tshow ("HOLE: fill " <> (.name) readModel <> " async apply")
          ]
      | otherwise = []

emitTypedReadModelHoles :: Text -> Text -> Text -> Text -> ReadModelNode -> Text
emitTypedReadModelHoles tableModule queryContractModule readModelHolePrefix stem readModel =
  nl $
    [ "-- This is a HAND-OWNED hole module. keiro-dsl creates it once and never overwrites it.",
      "module " <> readModelHolePrefix <> ".ReadModelHoles",
      "  ( " <> T.intercalate "\n  , " exports,
      "  ) where",
      "",
      "import " <> tableModule <> " (" <> qualifiedName <> ")",
      "import " <> queryContractModule <> " (" <> queryInputType <> ", " <> queryResultType <> ")",
      "import Hasql.Transaction qualified as Tx"
    ]
      ++ ["import Kiroku.Store.Types (RecordedEvent(..))" | emitsLegacyAsync]
      ++ [ "",
           "-- HOLE: query " <> qualifiedTableLiteral readModel <> " via " <> qualifiedName <> "; never rely on search_path.",
           "-- The generated QueryContract owns query input/result type identity.",
           "-- Declared columns:"
         ]
      ++ map (("--   " <>) . readModelColumnDoc) ((.columns) readModel)
      ++ [ queryName <> " :: " <> queryInputType <> " -> Tx.Transaction " <> queryResultType,
           queryName <> " _input = " <> qualifiedName <> " `seq` error " <> tshow ("HOLE: fill " <> (.name) readModel <> " query")
         ]
      ++ applyStub
  where
    qualifiedName = stem <> "QualifiedTable"
    queryInputType = pascal stem <> "QueryInput"
    queryResultType = pascal stem <> "QueryResult"
    queryName = stem <> "Query"
    applyName = "apply" <> pascal stem
    emitsLegacyAsync = (.group) readModel == Nothing && legacyReadModelFeed readModel == Just RmSubscription
    exports = [queryName] ++ [applyName | emitsLegacyAsync]
    applyStub
      | emitsLegacyAsync =
          [ "",
            "-- HOLE: apply one recorded event; runtime deduplication makes redelivery safe.",
            applyName <> " :: RecordedEvent -> Tx.Transaction ()",
            applyName <> " _recorded = error " <> tshow ("HOLE: fill " <> (.name) readModel <> " async apply")
          ]
      | otherwise = []

qualifiedTableLiteral :: ReadModelNode -> Text
qualifiedTableLiteral readModel = quoteSqlIdentifier ((.schema) readModel) <> "." <> quoteSqlIdentifier ((.table) readModel)

quoteSqlIdentifier :: Text -> Text
quoteSqlIdentifier identifier = "\"" <> T.replace "\"" "\"\"" identifier <> "\""

readModelColumnDoc :: RmColumn -> Text
readModelColumnDoc columnDecl =
  (.rmcName) columnDecl
    <> " "
    <> (.rmcType) columnDecl
    <> if (.rmcRequired) columnDecl then " NOT NULL" else ""

--------------------------------------------------------------------------------
-- Router + shared worker-policy lowering (EP-108)
--------------------------------------------------------------------------------

scaffoldRouter :: Context -> RouterNode -> [ScaffoldModule]
scaffoldRouter ctx router =
  [ ScaffoldModule
      { path = modulePathFor genPrefix "Router",
        text = emitRouterGen genPrefix router,
        kind = Generated,
        origin = routerOrigin
      },
    ScaffoldModule
      { path = modulePathFor holePrefix "RouterHoles",
        text = emitRouterHoles holePrefix router,
        kind = HoleStub,
        origin = routerOrigin
      }
  ]
  where
    genPrefix = genPrefixFor ctx ((.id) router)
    holePrefix = holePrefixFor ctx ((.id) router)
    routerOrigin = nodeOrigin "router" ((.id) router) ((.loc) router)

-- | Service-aware router generation preserves the historical custom resolver
-- vertical byte-for-byte, while a checked declarative selection becomes one
-- fully generated module and owns no selection hole.
scaffoldRouterForService :: Context -> CheckedService -> RouterNode -> [ScaffoldModule]
scaffoldRouterForService ctx service router = case (.source) ((.resolve) router) of
  ResolveDeclarative {} ->
    [ ScaffoldModule
        { path = modulePathFor genPrefix "Router",
          text = emitDeclarativeRouterGen ctx graph selection readModel targetAggregate targetCommand genPrefix router,
          kind = Generated,
          origin = routerOrigin
        }
    ]
  _ -> scaffoldRouter ctx router
  where
    spec = checkedSpec service
    genPrefix = genPrefixFor ctx ((.id) router)
    routerOrigin = nodeOrigin "router" ((.id) router) ((.loc) router)
    graph = case checkedTypeGraph service of
      Left errors -> error ("checked declarative router type graph failed: " <> show errors)
      Right value -> value
    selection = case checkRouterSelection (checkedLanguageContract service) graph spec router of
      Left diagnostics -> error ("checked declarative router selection failed: " <> show diagnostics)
      Right value -> value
    readModel = case [value | NReadModel value <- (.nodes) spec, (.name) value == (.name) ((.query) selection)] of
      [value] -> value
      _ -> error "checked declarative router read model disappeared"
    targetAggregate = case [aggregate | NAggregate aggregate <- (.nodes) spec, (.name) aggregate == (.target) selection] of
      [aggregate] -> aggregate
      _ -> error "checked declarative router target aggregate disappeared"
    targetCommand = case [command | command <- (.commands) targetAggregate, (.name) command == (.command) selection] of
      [command] -> command
      _ -> error "checked declarative router target command disappeared"

emitRouterGen :: Text -> RouterNode -> Text
emitRouterGen genPrefix router =
  nl $
    [ generatedBanner,
      "module " <> genPrefix <> ".Router",
      "  ( " <> stem <> "Name",
      "  , " <> stem <> "WorkerOptions",
      "  ) where",
      "",
      "import Data.Text (Text)"
    ]
      ++ workerPolicyImports ((.poison) router)
      ++ [ "",
           "-- The STABLE router name. It participates in every target-keyed",
           "-- deterministicRouterCommandId; renaming it re-keys replayed dispatches.",
           stem <> "Name :: Text",
           stem <> "Name = " <> tshow ((.name) router),
           "",
           "-- Runtime-owned dispatch id inputs: (name, key, sourceEventId,",
           "-- targetStreamName, occurrence). Target-keyed, not positional.",
           "",
           "-- Node-level worker policy lowered from the spec. Pass this value to",
           "-- Keiro.Router.runRouterWorkerWith; do not silently use defaultWorkerOptions."
         ]
      ++ workerOptionsLines (stem <> "WorkerOptions") ((.rejected) router) ((.poison) router)
  where
    stem = lowerFirst ((.id) router)

emitDeclarativeRouterGen :: Context -> TypeGraph -> CheckedRouterSelection -> ReadModelNode -> Aggregate -> Command -> Text -> RouterNode -> Text
emitDeclarativeRouterGen ctx graph selection readModel targetAggregate targetCommand genPrefix router =
  nl $
    [ generatedBanner,
      "module " <> genPrefix <> ".Router",
      "  ( " <> stem <> "Name",
      "  , " <> stem <> "WorkerOptions",
      "  , " <> stem <> "SelectionFingerprint",
      "  , " <> stem <> "SelectionContract",
      "  , " <> stem <> "Select",
      "  , " <> stem,
      "  ) where",
      "",
      "import Data.Text (Text)",
      "import Effectful (Eff, IOE, (:>))",
      "import " <> structuralProjectionModule ctx <> " qualified as StructuralProjections",
      "import " <> queryContractModule <> " (" <> queryInputType <> ")",
      "import " <> readModelModule <> ".ReadModel qualified as SelectionQuery",
      "import " <> targetModule <> ".Domain qualified as TargetDomain",
      "import " <> targetModule <> ".EventStream qualified as TargetStream"
    ]
      <> ["import " <> targetModule <> ".Projection qualified as TargetProjection" | not (null ((.projections) router))]
      <> [ "import Keiki.Core (HsPred, fieldWitnessGet)",
           "import Keiro.ProcessManager (PMCommand (..), PoisonPolicy (..), RejectedCommandPolicy (..), WorkerOptions (..))",
           "import Keiro.ReadModel (runQuery)",
           "import Keiro.Router",
           "  ( DeclarativeRouter (..)",
           "  , EmptySelectionPolicy (..)",
           "  , PartialDispatchPolicy (..)",
           "  , RedeliveryPolicy (..)",
           "  , RouterSelectionContract (..)",
           "  , RouterSelectionFailure (..)",
           "  , SelectionDedupe (..)",
           "  , SelectionFailurePolicy (..)",
           "  , SelectionFingerprint (..)",
           "  , SelectionIdentity (..)",
           "  , SelectionOrder (..)",
           "  , mkRecipientLimit",
           "  , mkSelectionVersion",
           "  )",
           "import Keiro.Stream (entityStream)",
           "import Kiroku.Store.Effect (Store)",
           "import Shibuya.Core.Ack (RetryDelay (..))"
         ]
      <> ["import Shibuya.Core.Types (Envelope)" | (.poison) router /= PolHalt]
      <> [ "",
           "-- The STABLE router name. It remains part of every target-keyed",
           "-- deterministic router command id; selection metadata never re-keys dispatches.",
           stem <> "Name :: Text",
           stem <> "Name = " <> tshow ((.name) router),
           "",
           "-- SHA-256 of the checked selection semantics (locations and formatting excluded).",
           stem <> "SelectionFingerprint :: Text",
           stem <> "SelectionFingerprint = " <> tshow ((.fingerprint) selection),
           "",
           stem <> "SelectionContract :: RouterSelectionContract",
           stem <> "SelectionContract =",
           "  RouterSelectionContract",
           "    { identity = SelectionIdentity " <> tshow ((.identity) selection),
           "    , version = checkedSelectionVersion",
           "    , fingerprint = SelectionFingerprint " <> stem <> "SelectionFingerprint",
           "    , limit = checkedRecipientLimit",
           "    , order = OrderByTargetStream",
           "    , dedupe = DedupeByTargetStream",
           "    , emptyPolicy = " <> renderCheckedEmptyPolicy ((.emptyPolicy) selection),
           "    , failurePolicy = " <> renderCheckedFailurePolicy ((.failurePolicy) selection),
           "    , redeliveryPolicy = StableUnion",
           "    , partialPolicy = RetainSuccesses",
           "    }",
           "  where",
           "    checkedSelectionVersion = case mkSelectionVersion " <> T.pack (show ((.version) selection)) <> " of",
           "      Right value -> value",
           "      Left _ -> error \"keiro-dsl emitted a non-positive checked selection version\"",
           "    checkedRecipientLimit = case mkRecipientLimit " <> T.pack (show ((.limit) selection)) <> " of",
           "      Right value -> value",
           "      Left _ -> error \"keiro-dsl emitted a non-positive checked recipient limit\"",
           "",
           stem <> "Select ::",
           "  (IOE :> es, Store :> es) =>",
           "  " <> queryInputType <> " ->",
           "  Eff es (Either RouterSelectionFailure [PMCommand TargetDomain." <> targetName <> "Command])",
           stem <> "Select input = do",
           "  queryResult <- runQuery Nothing SelectionQuery." <> readModelValue <> " input",
           "  pure $ case queryResult of",
           "    Left _ -> Left (SelectionQueryFailed " <> tshow ("read-model " <> (.name) ((.query) selection) <> " query failed") <> ")",
           "    Right rows ->",
           "      Right",
           "        [ PMCommand",
           "            { target = entityStream TargetStream." <> targetCategory <> " (" <> renderCheckedScalar graph ((.recipient) selection) <> ")",
           "            , command = " <> renderSelectionCommand graph selection targetCommand,
           "            }",
           "        | row <- rows",
           "        , " <> renderCheckedScalar graph ((.predicate) selection),
           "        ]",
           "",
           stem <> " ::",
           "  (IOE :> es, Store :> es) =>",
           "  DeclarativeRouter",
           "    " <> queryInputType,
           "    (HsPred TargetDomain." <> targetName <> "Regs TargetDomain." <> targetName <> "Command)",
           "    TargetDomain." <> targetName <> "Regs",
           "    TargetDomain." <> targetName <> "Vertex",
           "    TargetDomain." <> targetName <> "Command",
           "    TargetDomain." <> targetName <> "Event",
           "    es",
           stem <> " =",
           "  DeclarativeRouter",
           "    { name = " <> stem <> "Name",
           "    , key = \\input -> " <> renderCheckedScalar graph ((.key) selection),
           "    , selectionContract = " <> stem <> "SelectionContract",
           "    , select = " <> stem <> "Select",
           "    , targetEventStream = TargetStream." <> targetEventStream,
           "    , targetProjections = const " <> renderTargetProjections ((.projections) router),
           "    }",
           "",
           "-- Node-level worker policy. Pair it with runDeclarativeRouterWorkerWith.",
           "-- Selection empty/failure policy remains in the generated selection contract."
         ]
      <> workerOptionsLines (stem <> "WorkerOptions") ((.rejected) router) ((.poison) router)
  where
    stem = lowerFirst ((.id) router)
    targetName = (.name) targetAggregate
    targetModule = genPrefixFor ctx targetName
    targetCategory = lowerFirst targetName <> "CommandCategory"
    targetEventStream = lowerFirst targetName <> "EventStream"
    readModelStemValue = readModelStem readModel
    queryInputType = pascal readModelStemValue <> "QueryInput"
    queryNodeSegment = pascal ((.name) readModel)
    queryContractModule = genPrefixFor ctx queryNodeSegment <> ".QueryContract"
    readModelModule = genPrefixFor ctx queryNodeSegment
    readModelValue = readModelStemValue <> "ReadModel"
    renderTargetProjections [] = "[]"
    renderTargetProjections names = "[" <> T.intercalate ", " ["TargetProjection." <> lowerFirst name <> "Projection" | name <- names] <> "]"

renderCheckedEmptyPolicy :: CheckedEmptySelectionPolicy -> Text
renderCheckedEmptyPolicy = \case
  CheckedEmptyAck -> "EmptyAck"
  CheckedEmptyRetry -> "EmptyRetry"
  CheckedEmptyDeadLetter -> "EmptyDeadLetter"
  CheckedEmptyHalt -> "EmptyHalt"

renderCheckedFailurePolicy :: CheckedSelectionFailurePolicy -> Text
renderCheckedFailurePolicy = \case
  CheckedFailureRetry -> "FailureRetry"
  CheckedFailureDeadLetter -> "FailureDeadLetter"
  CheckedFailureHalt -> "FailureHalt"

renderCheckedScalar :: TypeGraph -> CheckedScalarExpr -> Text
renderCheckedScalar graph expression = case (.node) expression of
  CheckedPath root segments ->
    "(fieldWitnessGet StructuralProjections."
      <> witnessName segments
      <> " "
      <> rootName root
      <> ")"
  CheckedTextLiteral value -> tshow value
  CheckedIntegralLiteral value -> T.pack (show value)
  CheckedBoolLiteral value -> if value then "True" else "False"
  CheckedIdLiteral _ value -> tshow value
  CheckedCompare operator left right ->
    "(" <> renderCheckedScalar graph left <> " " <> comparison operator <> " " <> renderCheckedScalar graph right <> ")"
  CheckedAnd left right -> "(" <> renderCheckedScalar graph left <> " && " <> renderCheckedScalar graph right <> ")"
  CheckedOr left right -> "(" <> renderCheckedScalar graph left <> " || " <> renderCheckedScalar graph right <> ")"
  where
    rootName SelectionInput = "input"
    rootName SelectionRow = "row"
    comparison OpEq = "=="
    comparison OpNeq = "/="
    comparison OpLt = "<"
    comparison OpLe = "<="
    comparison OpGt = ">"
    comparison OpGe = ">="
    witnessName [] = error "checked scalar path contained no fields"
    witnessName path@(first : _) =
      fromMaybe
        (error "checked scalar path has no generated structural witness")
        (projectionWitnessName graph ((.owner) first) pointer)
      where
        pointer = T.concat ["/" <> escapePointer ((.wireKey) segment) | segment <- path]

renderSelectionCommand :: TypeGraph -> CheckedRouterSelection -> Command -> Text
renderSelectionCommand graph selection command =
  "TargetDomain."
    <> (.name) command
    <> " (TargetDomain."
    <> (.name) command
    <> "Data"
    <> T.concat [" (" <> renderCheckedCommandScalar graph (commandExpression field) <> ")" | field <- (.fields) command]
    <> ")"
  where
    commandExpression field =
      fromMaybe
        (error "checked declarative router command field disappeared")
        (Map.lookup ((.name) field) ((.commandFields) selection))

renderCheckedCommandScalar :: TypeGraph -> CheckedScalarExpr -> Text
renderCheckedCommandScalar graph expression = case ((.valueType) expression, (.node) expression) of
  (SelectionNominal {}, CheckedPath root segments) ->
    "(StructuralProjections."
      <> rawGetterName segments
      <> " "
      <> rootName root
      <> ")"
  _ -> renderCheckedScalar graph expression
  where
    rootName SelectionInput = "input"
    rootName SelectionRow = "row"
    rawGetterName [] = error "checked nominal command path contained no fields"
    rawGetterName path@(first : _) =
      fromMaybe
        (error "checked nominal command path has no generated structural raw getter")
        (projectionRawGetterName graph ((.owner) first) pointer)
      where
        pointer = T.concat ["/" <> escapePointer ((.wireKey) segment) | segment <- path]

emitRouterHoles :: Text -> RouterNode -> Text
emitRouterHoles holePrefix router =
  nl
    [ "-- HAND-OWNED hole module for the router's behaviour-bearing bodies.",
      "-- keiro-dsl creates it once and never overwrites it.",
      "module " <> holePrefix <> ".RouterHoles () where",
      "",
      "-- HOLE resolve :: " <> (.name) ((.input) router) <> " -> Eff es [PMCommand targetCommand]",
      "--   Spec source: " <> resolveSourceText ((.source) ((.resolve) router)) <> ".",
      "--   The spec's 'stable' keyword acknowledges that retry attempts accumulate",
      "--   the UNION of resolved target identities. Keep the recipient set stable",
      "--   for a source event whenever an exact recipient set matters.",
      "-- HOLE router value: assemble Keiro.Router.Router with name = " <> lowerFirst ((.id) router) <> "Name,",
      "--   key, resolve, targetEventStream, and targetProjections; run it with",
      "--   runRouterWorkerWith " <> lowerFirst ((.id) router) <> "WorkerOptions.",
      "-- HOLE targetProjections: spec projections = " <> renderNames ((.projections) router) <> ".",
      "-- NOTE on-duplicate AckOk is sound because Keiro.Router confirms a duplicate",
      "--   event id against the TARGET stream via confirmBenignDuplicate before",
      "--   returning PMCommandDuplicate. Hand-rolled dispatch paths must do likewise."
    ]
  where
    renderNames names = "[" <> T.intercalate ", " names <> "]"

resolveSourceText :: ResolveSource -> Text
resolveSourceText (ResolveReadModel name) = "read-model " <> name <> " (typically Keiro.ReadModel.runQuery)"
resolveSourceText ResolveHole = "typed resolver hole"
resolveSourceText (ResolveDeclarative selection) = "declarative selection " <> (.identity) selection

workerPolicyImports :: PolicyChoice -> [Text]
workerPolicyImports poison =
  [ "import Keiro.ProcessManager (PoisonPolicy (..), RejectedCommandPolicy (..), WorkerOptions (..))",
    "import Shibuya.Core.Ack (RetryDelay (..))"
  ]
    ++ if poison == PolHalt
      then []
      else ["import Effectful (Eff)", "import Shibuya.Core.Types (Envelope)"]

workerOptionsLines :: Text -> PolicyChoice -> PolicyChoice -> [Text]
workerOptionsLines valueName rejected poison =
  [ valueName <> signature,
    valueName <> argument <> " =",
    "  WorkerOptions",
    "    { poisonPolicy = " <> poisonExpr <> ",",
    "      rejectedCommandPolicy = " <> rejectedExpr rejected <> ",",
    "      transientRetryDelay = RetryDelay 5, -- matches defaultWorkerOptions; runtime tuning",
    "      metrics = Nothing -- runtime configuration; install at call site",
    "    }"
  ]
  where
    signature = case poison of
      PolHalt -> " :: WorkerOptions es msg"
      _ -> " :: (Envelope msg -> Eff es ()) -> WorkerOptions es msg"
    argument = case poison of
      PolHalt -> ""
      _ -> " poisonCallback"
    poisonExpr = case poison of
      PolHalt -> "PoisonHalt"
      PolDeadLetter -> "PoisonDeadLetter poisonCallback"
      PolSkip -> "PoisonSkip poisonCallback"
    rejectedExpr = \case
      PolHalt -> "RejectedHalt"
      PolDeadLetter -> "RejectedDeadLetter"
      PolSkip -> "RejectedSkip"

--------------------------------------------------------------------------------
-- Process manager + durable timer (EP-3)
--------------------------------------------------------------------------------

-- | Emit the symbol-free deterministic wiring for a process manager + its timer
-- into a @Generated@ module, plus a create-if-absent @ProcessHoles@ module for the
-- behaviour-bearing bodies (the @handle@ reaction, the deadline window, and the
-- fire command). The @Generated@ module contains no keiki symbolic operator (the
-- saga's transducer is the separate aggregate hole), so the firewall invariant
-- holds. The timer worker uses the spec's @max-attempts@ ceiling, never the
-- dangerous @defaultTimerWorkerOptions@ (@Nothing@) default.
scaffoldProcess :: Context -> ProcessNode -> [ScaffoldModule]
scaffoldProcess ctx p = case (.body) p of
  ReactionProcessBody reaction -> scaffoldReactionProcess ctx Nothing p reaction
  LegacyProcessBody {} -> scaffoldLegacyProcess ctx p

scaffoldProcessForService :: Context -> CheckedService -> ProcessNode -> [ScaffoldModule]
scaffoldProcessForService ctx service p = case (.body) p of
  ReactionProcessBody reaction -> scaffoldReactionProcess ctx (Just graph) p reaction
  LegacyProcessBody {} -> scaffoldLegacyProcess ctx p
  where
    graph = case checkedTypeGraph service of
      Left errors -> error ("checked process type graph failed: " <> show errors)
      Right value -> value

scaffoldReactionProcess :: Context -> Maybe TypeGraph -> ProcessNode -> ReactionBody -> [ScaffoldModule]
scaffoldReactionProcess ctx typeGraph process reaction =
  [ ScaffoldModule
      { path = modulePath inputPrefix "Input",
        text = emitReactionInput ctx typeGraph inputPrefix process reaction,
        kind = Generated,
        origin = nodeOrigin "process input" ((.id) process) ((.loc) process)
      },
    ScaffoldModule
      { path = modulePath inputPrefix "Process",
        text = emitReactionProcessGen ctx inputPrefix holePrefix process reaction,
        kind = Generated,
        origin = nodeOrigin "process reaction" ((.id) process) ((.loc) process)
      },
    ScaffoldModule
      { path = T.unpack (T.replace "." "/" holePrefix <> "/ProcessHoles.hs"),
        text = emitReactionProcessHoles inputPrefix holePrefix process,
        kind = HoleStub,
        origin = nodeOrigin "process decoder" ((.id) process) ((.loc) process)
      }
  ]
  where
    inputPrefix = genPrefixFor ctx ((.id) process)
    holePrefix = holePrefixFor ctx ((.id) process)
    modulePath prefix leaf = T.unpack (T.replace "." "/" prefix <> "/" <> leaf <> ".hs")

emitReactionInput :: Context -> Maybe TypeGraph -> Text -> ProcessNode -> ReactionBody -> Text
emitReactionInput ctx maybeGraph genPrefix process reaction =
  nl $
    renderGeneratedLanguagePragmas [ExtDeriveAnyClass, ExtDuplicateRecordFields]
      <> [ generatedBanner,
           "module " <> genPrefix <> ".Input (" <> inputType <> " (..)) where",
           "",
           "import Data.Aeson (FromJSON, ToJSON)"
         ]
      <> ["import Data.Text (Text)" | usesType [Nothing, Just "Text"]]
      <> ["import Data.Time (UTCTime)" | usesType [Just "Time"]]
      <> [ "import GHC.Generics (Generic)"
         ]
      <> ["import Numeric.Natural (Natural)" | usesType [Just "Natural"]]
      <> ["import " <> contextGeneratedPrefix ctx <> ".Nominals qualified as N" | usesNominal]
      <> [renderPlannedImports mappedImportPlan | not (Set.null mappedReferences)]
      <> [ "",
           "data " <> inputType
         ]
      <> concat (zipWith renderCtor [0 :: Int ..] (NE.toList ((.inputs) reaction)))
      <> ["  deriving stock (Generic, Eq, Show)", "  deriving anyclass (FromJSON, ToJSON)"]
  where
    inputType = pascal ((.id) process) <> "Input"
    inputFields = concatMap (.fields) (NE.toList ((.inputs) reaction))
    usesType candidates = any ((`elem` candidates) . (.valueType)) inputFields
    renderCtor index input =
      [ (if index == 0 then "  = " else "  | ") <> (.name) input,
        "      { " <> T.intercalate "\n      , " [(.name) field <> " :: !" <> renderFieldType field | field <- (.fields) input],
        "      }"
      ]
    mappedDeclaration name = maybe Nothing (Map.lookup (MappedKey name) . (.declarations)) maybeGraph
    mappedSourceReference declaration = case declaration of
      ResolvedStructural value _ -> haskellTypeReference ((.haskell) value)
      ResolvedOpaque value -> haskellTypeReference ((.haskell) value)
    mappedReferences =
      Set.fromList
        [ mappedSourceReference declaration
        | field <- inputFields,
          Just name <- [(.valueType) field],
          Just declaration <- [mappedDeclaration name]
        ]
    mappedImportPlan = planImportsOrDie (genPrefix <> ".Input") (Set.singleton inputType) mappedReferences
    renderFieldType field = case (.valueType) field >>= mappedDeclaration of
      Just declaration -> renderReferenceOrDie mappedImportPlan (mappedSourceReference declaration)
      Nothing -> renderReactionFieldType field
    usesNominal =
      any
        ( \field -> case (.valueType) field of
            Just name -> name `notElem` ["Text", "Int", "Integer", "Bool", "Natural", "Time"] && isNothing (mappedDeclaration name)
            Nothing -> False
        )
        inputFields

renderReactionFieldType :: Field -> Text
renderReactionFieldType field = renderReactionTypeName ((.valueType) field)

renderReactionTypeName :: Maybe Name -> Text
renderReactionTypeName = \case
  Nothing -> "Text"
  Just "Text" -> "Text"
  Just "Int" -> "Int"
  Just "Integer" -> "Integer"
  Just "Bool" -> "Bool"
  Just "Natural" -> "Natural"
  Just "Time" -> "UTCTime"
  Just name -> "N." <> name

emitReactionProcessHoles :: Text -> Text -> ProcessNode -> Text
emitReactionProcessHoles genPrefix holePrefix process =
  nl
    [ "-- keiro-dsl process-hole contract v1",
      "-- HAND-OWNED typed decoder; created once and never overwritten.",
      "module " <> holePrefix <> ".ProcessHoles (decode" <> processType <> "Input) where",
      "",
      "import " <> genPrefix <> ".Input (" <> processType <> "Input)",
      "import Kiroku.Store.Types (RecordedEvent)",
      "",
      "decode" <> processType <> "Input :: RecordedEvent -> Maybe " <> processType <> "Input",
      "decode" <> processType <> "Input = error \"fill decode" <> processType <> "Input\""
    ]
  where
    processType = pascal ((.id) process)

emitReactionProcessGen :: Context -> Text -> Text -> ProcessNode -> ReactionBody -> Text
emitReactionProcessGen ctx genPrefix holePrefix process reaction =
  nl $
    renderGeneratedLanguagePragmas ([ExtDuplicateRecordFields, ExtOverloadedRecordDot] <> [ExtDeriveAnyClass | hasTimers])
      <> [ "{-# OPTIONS_GHC -Wno-missing-signatures #-}",
           generatedBanner,
           "module " <> genPrefix <> ".Process",
           "  ( " <> inputType <> " (..)",
           "  , " <> lo <> "ProcessName",
           "  , " <> lo <> "Category",
           "  , " <> lo <> "ProcessWorkerOptions",
           "  , " <> lo <> "ReactionVersion",
           "  , " <> lo <> "ReactionFingerprint",
           "  , " <> lo <> "React",
           "  , " <> lo <> "ProcessManager",
           "  , " <> lo <> "RunProcessWorker"
         ]
      <> concatMap timerExports timers
      <> (if hasTimers then ["  , " <> lo <> "TimerWorkerOptions", "  , " <> lo <> "FireTimer"] else [])
      <> [ "  ) where",
           "",
           "import Data.Text (Text)"
         ]
      <> ["import Data.Aeson (FromJSON, ToJSON)" | hasTimers]
      <> ["import Data.Aeson qualified as Aeson" | hasTimers]
      <> ["import Data.ByteString qualified as BS" | hasTimers]
      <> ["import Data.Text qualified as T" | processNeedsTextPack]
      <> ["import Data.Text.Encoding (encodeUtf8)" | hasTimers]
      <> ["import Data.Time (UTCTime, addUTCTime)" | hasTimers]
      <> ["import Data.UUID (UUID)" | hasTimers]
      <> ["import Data.UUID qualified as UUID" | any (any bindsTimerId . (.fields) . (.fire)) timers]
      <> ["import Data.UUID.V5 qualified as UUID.V5" | hasTimers]
      <> ["import GHC.Generics (Generic)" | hasTimers]
      <> [ "import Numeric.Natural (Natural)",
           "import " <> genPrefix <> ".Input (" <> inputType <> " (..))",
           "import " <> holePrefix <> ".ProcessHoles (decode" <> processType <> "Input)",
           "import " <> sagaPrefix <> ".Domain qualified as Saga",
           "import " <> sagaPrefix <> ".EventStream (" <> sagaStreamValue <> ", " <> sagaStreamType <> ")",
           "import " <> targetPrefix <> ".Domain qualified as Target",
           "import " <> targetPrefix <> ".EventStream (" <> T.intercalate ", " ([targetEventCategory | any ((== targetName) . timerTargetName) timers] <> [targetCategory | hasDispatches] <> [targetStreamValue]) <> ")"
         ]
      <> concat
        [ [ "import " <> genPrefixFor ctx timerTarget <> ".Domain qualified as " <> timerTargetAlias timerTarget,
            "import " <> genPrefixFor ctx timerTarget <> ".EventStream qualified as " <> timerTargetAlias timerTarget <> "Stream"
          ]
        | timerTarget <- nub (map timerTargetName timers),
          timerTarget /= sagaName,
          timerTarget /= targetName
        ]
      <> ["import " <> contextGeneratedPrefix ctx <> ".Nominals qualified as N" | processNeedsNominals]
      <> [ "import Keiro.Command (DomainCommandHandler (..), SilentDomainDecision (..))"
         ]
      <> ["import Keiro.Command (CommandError (..), RunCommandOptions (..), runCommand)" | hasTimers]
      <> ["import Keiro.ProcessManager (" <> T.intercalate ", " (["PMCommand (..)" | hasDispatches] <> ["confirmBenignDuplicate" | hasTimers]) <> ")" | hasDispatches || hasTimers]
      <> [ "import Keiro.ProcessManager.Reaction qualified as Reaction",
           "import Keiro.Stream qualified as Stream"
         ]
      <> ["import Keiro.DeterministicId (identitySeedBytes)" | hasTimers]
      <> ["import Keiro.Timer (TimerId (..), TimerRequest (..), TimerWorkerOptions (..))" | hasTimers]
      <> ["import Kiroku.Store.Types (EventId (..))" | hasTimers]
      <> workerPolicyImports ((.poison) process)
      <> concatMap renderTimerPayload timers
      <> [ "",
           lo <> "ProcessName :: Text",
           lo <> "ProcessName = " <> tshow ((.name) process),
           "",
           lo <> "Category :: Stream.StreamCategory " <> sagaStreamType,
           lo <> "Category = Stream.categoryUnsafe " <> tshow ((.category) ((.saga) process)),
           ""
         ]
      <> workerOptionsLines (lo <> "ProcessWorkerOptions") ((.rejected) process) ((.poison) process)
      <> renderTimerWorkerOptions
      <> [ "",
           lo <> "ReactionVersion :: Natural",
           lo <> "ReactionVersion = " <> T.pack (show ((.version) reaction)),
           "",
           lo <> "ReactionFingerprint :: Text",
           lo <> "ReactionFingerprint = " <> tshow (processReactionFingerprintFrom reaction),
           "",
           lo <> "Correlate :: " <> inputType <> " -> Text",
           lo <> "Correlate input = case input of"
         ]
      <> map ("  " <>) (map renderCorrelation (NE.toList ((.inputs) reaction)))
      <> [ "",
           lo <> "React :: " <> inputType <> " -> Reaction.ReactionPlan Saga." <> sagaCommandType <> " Target." <> targetCommandType,
           lo <> "React input = case input of"
         ]
      <> concatMap renderReaction (NE.toList ((.reactions) reaction))
      <> [ "",
           lo <> "ProcessManager =",
           "  Reaction.ReactiveProcessManager",
           "    { name = " <> lo <> "ProcessName",
           "    , correlate = " <> lo <> "Correlate",
           "    , sagaHandler = DomainCommandHandler { eventStream = " <> sagaStreamValue <> ", classifySilent = \\_ -> SilentNoOp () }",
           "    , streamFor = Stream.entityStream " <> lo <> "Category",
           "    , targetEventStream = " <> targetStreamValue,
           "    , targetProjections = const []",
           "    , react = " <> lo <> "React",
           "    }",
           "",
           lo <> "RunProcessWorker options adapter =",
           "  Reaction.runReactiveProcessManagerWorkerWith",
           "    " <> lo <> "ProcessWorkerOptions",
           "    options",
           "    " <> lo <> "ProcessManager",
           "    adapter",
           "    (\\event -> case decode" <> processType <> "Input event of Nothing -> Nothing; Just input -> Just (event, input))"
         ]
      <> renderFireTimer
  where
    processType = pascal ((.id) process)
    inputType = processType <> "Input"
    lo = lowerFirst ((.id) process)
    sagaName = pascal ((.agg) ((.saga) process))
    targetName = pascal ((.target) process)
    sagaPrefix = genPrefixFor ctx sagaName
    targetPrefix = genPrefixFor ctx targetName
    sagaStreamValue = lowerFirst sagaName <> "EventStream"
    sagaStreamType = sagaName <> "EventStreamDef"
    targetStreamValue = lowerFirst targetName <> "EventStream"
    targetEventCategory = lowerFirst targetName <> "Category"
    targetCategory = lowerFirst targetName <> "CommandCategory"
    sagaCommandType = sagaName <> "Command"
    targetCommandType = targetName <> "Command"
    timers = (.timers) reaction
    hasTimers = not (null timers)
    hasDispatches = any reactionNodeHasDispatch (NE.toList ((.reactions) reaction))
    reactionNodeHasDispatch node = any armHasDispatch (NE.toList ((.arms) node))
    armHasDispatch arm = case (.body) arm of
      NoAction -> False
      ArmActions {advance, followUps} -> any isDispatch followUps || maybe False (any isDispatch . fromMaybe [] . (.accepted)) advance
    isDispatch FollowDispatch {} = True
    isDispatch _ = False
    correlationInput = NE.head ((.inputs) reaction)
    correlationType = find ((== (.field) ((.correlate) process)) . (.name)) ((.fields) correlationInput) >>= (.valueType)
    processNeedsTextPack = hasTimers || maybe False (`elem` ["Int", "Integer", "Bool", "Natural", "Time"]) correlationType
    processNeedsNominals =
      maybe False (`notElem` ["Text", "Int", "Integer", "Bool", "Natural", "Time"]) correlationType
        || any reactionHasQualifiedLiteral (NE.toList ((.reactions) reaction))
        || any timerUsesNominal timers

    timerExports timer =
      [ "  , " <> timerPayloadType timer <> " (..)",
        "  , " <> timerRequestBuilder timer
      ]

    timerPayloadType timer = pascal ((.name) timer) <> "Payload"
    timerRequestBuilder timer = lo <> pascal ((.name) timer) <> "TimerRequest"
    payloadArgument field = "payload" <> pascal (payloadFieldName field)
    payloadFieldName = \case
      PayloadConstant name _ -> name
      PayloadTyped name _ -> name
    payloadFieldType = \case
      PayloadConstant {} -> "Text"
      PayloadTyped _ valueType -> renderReactionTypeName valueType
    timerUsesNominal timer = any payloadUsesNominal ((.payload) timer)
    payloadUsesNominal = \case
      PayloadConstant {} -> False
      PayloadTyped _ Nothing -> False
      PayloadTyped _ (Just valueType) -> valueType `notElem` ["Text", "Int", "Integer", "Bool", "Natural", "Time"]

    renderTimerPayload timer =
      [ "",
        "data " <> timerPayloadType timer <> " = " <> timerPayloadType timer,
        "  { " <> T.intercalate "\n  , " [payloadFieldName field <> " :: !" <> payloadFieldType field | field <- (.payload) timer],
        "  }",
        "  deriving stock (Generic, Eq, Show)",
        "  deriving anyclass (FromJSON, ToJSON)",
        "",
        timerRequestBuilder timer <> " :: " <> T.intercalate " -> " (["Text", "UTCTime"] <> map payloadFieldType dynamicFields <> ["TimerRequest"]),
        timerRequestBuilder timer <> " correlationId fireAtTime " <> T.unwords (map payloadArgument dynamicFields) <> " =",
        "  TimerRequest",
        "    { timerId = " <> timerIdExpression timer "correlationId",
        "    , traceContext = Nothing",
        "    , processManagerName = " <> lo <> "ProcessName",
        "    , correlationId = correlationId",
        "    , fireAt = fireAtTime",
        "    , payload = Aeson.toJSON (" <> timerPayloadType timer <> " { " <> T.intercalate ", " (map payloadAssignment ((.payload) timer)) <> " })",
        "    }"
      ]
      where
        dynamicFields = [field | field@PayloadTyped {} <- (.payload) timer]
        payloadAssignment field = case field of
          PayloadConstant name value -> name <> " = " <> tshow value
          PayloadTyped name _ -> name <> " = " <> payloadArgument field

    renderTimerWorkerOptions = case (.timerPolicy) reaction of
      Nothing -> []
      Just policy ->
        [ "",
          lo <> "TimerWorkerOptions :: TimerWorkerOptions",
          lo <> "TimerWorkerOptions =",
          "  TimerWorkerOptions",
          "    { maxAttempts = Just " <> T.pack (show ((.maxAttempts) policy)),
          "    , requeueStuckAfter = Just 300",
          "    , tracer = Nothing",
          "    }",
          "-- Operator dead-letter guidance: " <> tshow ((.deadLetter) policy)
        ]

    renderFireTimer
      | not hasTimers = []
      | otherwise =
          [ "",
            lo <> "FireTimer options timer"
          ]
            <> [ "  | timer.timerId == " <> timerIdExpression timer "timer.correlationId" <> " = " <> timerFireFunction timer <> " options timer"
               | timer <- timers
               ]
            <> [ "  | otherwise = pure Nothing"
               ]
            <> concatMap renderTimerFire timers
            <> [ "",
                 "reactionIdentity :: Text -> Text -> UUID",
                 "reactionIdentity prefix correlation =",
                 "  UUID.V5.generateNamed UUID.V5.namespaceURL (identitySeedBytes (T.concat (map field [prefix, correlation])))",
                 "  where",
                 "    field value = T.pack (show (BS.length (encodeUtf8 value))) <> \":\" <> value"
               ]

    timerFireFunction timer = lo <> pascal ((.name) timer) <> "Fire"
    timerIdExpression timer correlation = "TimerId (reactionIdentity " <> tshow ((.prefix) ((.id) timer)) <> " " <> correlation <> ")"
    timerTargetName timer = pascal ((.target) ((.fire) timer))
    timerTargetAlias name
      | name == targetName = "Target"
      | name == sagaName = "Saga"
      | otherwise = "TimerTarget" <> name

    timerTargetStream name
      | name == targetName = (targetEventCategory, targetStreamValue)
      | name == sagaName = (lo <> "Category", sagaStreamValue)
      | otherwise =
          let prefix = timerTargetAlias name <> "Stream." <> lowerFirst name
           in (prefix <> "Category", prefix <> "EventStream")

    renderTimerFire timer =
      [ "",
        timerFireFunction timer <> " options timer",
        "  | timer.processManagerName /= " <> lo <> "ProcessName = pure Nothing",
        "  | otherwise =",
        "      case (Aeson.fromJSON timer.payload :: Aeson.Result " <> timerPayloadType timer <> ") of",
        "        Aeson.Error _ -> pure Nothing",
        "        Aeson.Success decoded -> do",
        "          let firedId = EventId (reactionIdentity " <> tshow ((.prefix) ((.firedEventId) ((.fire) timer))) <> " timer.correlationId)",
        "              target = Stream.entityStream " <> category <> " " <> renderFireKey ((.key) ((.fire) timer)),
        "          result <-",
        "            runCommand",
        "              (options { eventIds = [firedId] })",
        "              " <> eventStream,
        "              target",
        "              (" <> renderFireCommand timer <> ")",
        "          case result of",
        "            Right {} -> pure (" <> renderFireOutcome "firedId" ((.onOk) disposition) <> ")",
        "            Left err -> do",
        "              benign <- confirmBenignDuplicate (Stream.streamName target) firedId err",
        "              pure $ if benign then Just firedId else case err of",
        "                CommandRejected -> " <> renderFireOutcome "firedId" ((.onReject) disposition),
        "                CommandAmbiguous _ -> " <> renderFireOutcome "firedId" ((.onAmbiguous) disposition),
        "                _ -> " <> renderFireOutcome "firedId" ((.onError) disposition)
      ]
      where
        disposition = (.disposition) ((.fire) timer)
        (category, eventStream) = timerTargetStream (timerTargetName timer)

    renderFireKey key
      | key == "correlationId" = "timer.correlationId"
      | otherwise = tshow key

    renderFireCommand timer =
      qualifier
        <> (.command) fire
        <> " ("
        <> qualifier
        <> (.command) fire
        <> "Data { "
        <> T.intercalate ", " [qualifier <> (.name) binding <> " = " <> renderFireBinding binding | binding <- (.fields) fire]
        <> " })"
      where
        fire = (.fire) timer
        qualifier = timerTargetAlias (timerTargetName timer) <> "."

    bindsTimerId binding = (.value) binding `elem` [Just "timer.id", Just "timerId"]
    renderFireBinding binding = case (.value) binding of
      Nothing -> "decoded." <> (.name) binding
      Just _ | bindsTimerId binding -> "(case timer.timerId of TimerId uuid -> UUID.toText uuid)"
      Just "correlationId" -> "timer.correlationId"
      Just value -> case T.stripPrefix "input." value of
        Just fieldName -> "decoded." <> fieldName
        Nothing -> "decoded." <> value

    renderFireOutcome firedId = \case
      OFired -> "Just " <> firedId
      ORetry -> "Nothing"

    renderCorrelation input =
      (.name) input <> " { " <> fieldName <> " } -> " <> renderTextField input fieldName
      where
        fieldName = (.field) ((.correlate) process)

    renderReaction reactionNode =
      case find ((== (.on) reactionNode) . (.name)) (NE.toList ((.inputs) reaction)) of
        Nothing -> error "checked reaction input disappeared during generation"
        Just input ->
          let armLines = renderArms input (NE.toList ((.arms) reactionNode))
           in ["  " <> renderReactionPattern input reactionNode armLines] <> armLines

    renderReactionPattern input reactionNode armLines
      | all ((== NoAction) . (.body)) (NE.toList ((.arms) reactionNode)) = (.name) input <> " {}"
      | otherwise = (.name) input <> " { " <> T.intercalate ", " (map renderField ((.fields) input)) <> " }"
      where
        usedNames = T.split (\character -> not (isAlphaNum character || character == '_')) (T.unlines armLines)
        renderField field
          | (.name) field `elem` usedNames = (.name) field
          | otherwise = (.name) field <> " = _" <> (.name) field

    renderArms input [arm] | (.guard) arm == UnconditionalArm = ["    -> " <> renderPlan input ((.body) arm)]
    renderArms input arms =
      [ "    | " <> renderReactionGuard ((.guard) arm) <> " -> " <> renderPlan input ((.body) arm)
      | arm <- arms
      ]

    renderPlan _ NoAction = "Reaction.NoAdvance []"
    renderPlan input ArmActions {advance = Nothing, followUps} = "Reaction.NoAdvance " <> renderFollowUps input followUps
    renderPlan input ArmActions {advance = Just advance, followUps} =
      "Reaction.AdvanceReaction { command = "
        <> renderCommand "Saga" ((.command) advance) ((.fields) advance)
        <> ", followUps = "
        <> renderFollowUps input followUps
        <> ", onAccepted = "
        <> renderFollowUps input (fromMaybe [] ((.accepted) advance))
        <> " }"

    renderFollowUps input = listText . map (renderFollowUp input)
    renderFollowUp input = \case
      FollowDispatch dispatch ->
        "Reaction.FollowDispatch (PMCommand (Stream.entityStream "
          <> targetCategory
          <> " "
          <> renderDispatchKey input ((.key) dispatch)
          <> ") ("
          <> renderCommand "Target" ((.command) dispatch) ((.fields) dispatch)
          <> "))"
      FollowSchedule schedule ->
        case find ((== (.timer) schedule) . (.name)) timers of
          Nothing -> error "checked reaction schedule disappeared during generation"
          Just timer ->
            "Reaction.FollowSchedule Reaction."
              <> (case (.mode) schedule of ScheduleRearm -> "Rearm"; ScheduleOnce -> "Once")
              <> " ("
              <> timerRequestBuilder timer
              <> " "
              <> renderTextField input ((.field) ((.correlate) process))
              <> " (addUTCTime "
              <> windowText ((.window) ((.fireAt) schedule))
              <> " "
              <> (.field) ((.fireAt) schedule)
              <> ")"
              <> T.concat [" " <> renderScheduleBinding schedule field | field@PayloadTyped {} <- (.payload) timer]
              <> ")"
      FollowCancel timerName _ ->
        case find ((== timerName) . (.name)) timers of
          Nothing -> error "checked reaction cancellation disappeared during generation"
          Just timer ->
            "Reaction.FollowCancel ("
              <> timerIdExpression timer (renderTextField input ((.field) ((.correlate) process)))
              <> ")"

    renderScheduleBinding schedule payloadField =
      case find ((== payloadFieldName payloadField) . (.name)) ((.bindings) schedule) of
        Nothing -> error "checked timer payload binding disappeared during generation"
        Just binding -> renderReactionBinding binding

    renderCommand qualifier command bindings =
      qualifier
        <> "."
        <> command
        <> " ("
        <> qualifier
        <> "."
        <> command
        <> "Data { "
        <> T.intercalate ", " [qualifier <> "." <> (.name) binding <> " = " <> renderReactionBinding binding | binding <- bindings]
        <> " })"

    renderReactionBinding binding = case (.value) binding of
      Nothing -> (.name) binding
      Just value -> fromMaybe value (T.stripPrefix "input." value)

    renderDispatchKey input key = case T.stripPrefix "input." key of
      Just fieldName -> renderTextField input fieldName
      Nothing -> key

    renderTextField input fieldName = case find ((== fieldName) . (.name)) ((.fields) input) >>= (.valueType) of
      Nothing -> fieldName
      Just "Text" -> fieldName
      Just typeName | typeName `elem` ["Int", "Integer", "Bool", "Natural", "Time"] -> "T.pack (show " <> fieldName <> ")"
      Just typeName -> "(N." <> lowerFirst typeName <> "Text " <> fieldName <> ")"

renderReactionGuard :: ArmGuard -> Text
renderReactionGuard UnconditionalArm = "otherwise"
renderReactionGuard OtherwiseArm = "otherwise"
renderReactionGuard (WhenArm expression) = renderGuardExpr expression

reactionHasQualifiedLiteral :: ReactionNode -> Bool
reactionHasQualifiedLiteral reactionNode = any armHasQualified (NE.toList ((.arms) reactionNode))
  where
    armHasQualified arm = case (.guard) arm of
      WhenArm expression -> exprHasQualified expression
      _ -> False
    exprHasQualified = \case
      EOr left right -> exprHasQualified left || exprHasQualified right
      EAnd left right -> exprHasQualified left || exprHasQualified right
      ECmp _ left right -> exprHasQualified left || exprHasQualified right
      EAdd _ left right -> exprHasQualified left || exprHasQualified right
      ESubtract _ left right -> exprHasQualified left || exprHasQualified right
      EMultiply _ left right -> exprHasQualified left || exprHasQualified right
      ELiteral _ LiteralQualified {} -> True
      _ -> False

renderGuardExpr :: Expr -> Text
renderGuardExpr = \case
  EOr left right -> binary "||" left right
  EAnd left right -> binary "&&" left right
  ECmp operator left right -> binary (renderCmp operator) left right
  EAdd _ left right -> binary "+" left right
  ESubtract _ left right -> binary "-" left right
  EMultiply _ left right -> binary "*" left right
  EPath _ UnqualifiedRoot ["input", field] -> field
  EWriteInitial {} -> error "write-only initial in selection"
  EWriteMapped {} -> error "write-only mapped construction in selection"
  EPath _ _ path -> T.intercalate "." path
  ELiteral _ literal -> case literal of
    LiteralText value -> tshow value
    LiteralIntegral value -> T.pack (show value)
    LiteralBool True -> "True"
    LiteralBool False -> "False"
    LiteralQualified _ constructor -> "N." <> constructor
    LiteralId typeName value -> "N.parse" <> typeName <> " " <> tshow value
  EAtom (AName name) -> name
  EAtom (ABool True) -> "True"
  EAtom (ABool False) -> "False"
  where
    binary operator left right = "(" <> renderGuardExpr left <> " " <> operator <> " " <> renderGuardExpr right <> ")"
    renderCmp = \case
      OpEq -> "=="
      OpNeq -> "/="
      OpLt -> "<"
      OpLe -> "<="
      OpGt -> ">"
      OpGe -> ">="

listText :: [Text] -> Text
listText values = "[" <> T.intercalate ", " values <> "]"

scaffoldLegacyProcess :: Context -> ProcessNode -> [ScaffoldModule]
scaffoldLegacyProcess ctx p =
  [ ScaffoldModule
      { path = T.unpack (T.replace "." "/" genPrefix <> "/Process.hs"),
        text = emitProcessGen sagaGenPrefix genPrefix holePrefix p,
        kind = Generated,
        origin = nodeOrigin "process" ((.id) p) ((.loc) p)
      },
    ScaffoldModule
      { path = T.unpack (T.replace "." "/" holePrefix <> "/ProcessHoles.hs"),
        text = emitProcessHoles genPrefix holePrefix p,
        kind = HoleStub,
        origin = nodeOrigin "process" ((.id) p) ((.loc) p)
      }
  ]
  where
    genPrefix = genPrefixFor ctx ((.id) p)
    holePrefix = holePrefixFor ctx ((.id) p)
    sagaGenPrefix = genPrefixFor ctx (pascal ((.agg) ((.saga) p)))

emitProcessGen :: Text -> Text -> Text -> ProcessNode -> Text
emitProcessGen sagaGenPrefix genPrefix _holePrefix p =
  nl $
    [ generatedBanner,
      "module " <> genPrefix <> ".Process",
      "  ( " <> lo <> "ProcessName",
      "  , " <> lo <> "Category",
      "  , " <> lo <> "ProcessWorkerOptions",
      "  , " <> lo <> "TimerRequest",
      "  , " <> lo <> "FireOutcome",
      "  ) where",
      "",
      "import Data.Aeson (Value, object, (.=))",
      "import Data.Text (Text)",
      "import qualified Data.Text as T",
      "import Data.Time (UTCTime)",
      "import Data.UUID (UUID)",
      "import qualified Data.UUID.V5 as UUID.V5",
      "import " <> sagaGenPrefix <> ".EventStream (" <> sagaEventStreamType <> ")",
      "import Keiro.Command (CommandError (..))",
      "import Keiro.Stream qualified as Stream",
      "import Keiro.Timer (TimerId (..), TimerRequest (..))"
    ]
      ++ workerPolicyImports ((.poison) p)
      ++ [ "",
           "-- The define-once ProcessManager name (hole-kind 5: referenced, never retyped).",
           lo <> "ProcessName :: Text",
           lo <> "ProcessName = " <> tshow ((.name) p),
           "",
           "-- The validated saga stream category (hole-kind 5: referenced, never retyped).",
           "-- Saga streams are '<category>-<correlationId>' via Keiro.Stream.entityStream.",
           "-- categoryUnsafe is safe here because keiro-dsl check proved the literal legal.",
           lo <> "Category :: Stream.StreamCategory " <> sagaEventStreamType,
           lo <> "Category = Stream.categoryUnsafe " <> tshow categoryName,
           "",
           "-- Node-level worker policy lowered from the spec. Pass this value to",
           "-- Keiro.ProcessManager.runProcessManagerWorkerWith."
         ]
      ++ workerOptionsLines (lo <> "ProcessWorkerOptions") ((.rejected) p) ((.poison) p)
      ++ [ "",
           "-- The deterministic timer-request builder: id derived from the correlation",
           "-- key (hole-kind 1), processManagerName referenced, payload from the spec.",
           "-- (timer id derived as uuidv5 of " <> tshow ((.prefix) ((.id) timer)) <> " <> correlationId)",
           lo <> "TimerRequest :: Text -> UTCTime -> TimerRequest",
           lo <> "TimerRequest correlationId fireAtTime =",
           "  TimerRequest",
           "    { timerId = TimerId (namedUuid (" <> tshow ((.prefix) ((.id) timer)) <> " <> correlationId))",
           "    , traceContext = Nothing",
           "    , processManagerName = " <> lo <> "ProcessName",
           "    , correlationId = correlationId",
           "    , fireAt = fireAtTime",
           "    , payload = " <> payloadExpr ((.payload) timer),
           "    }",
           "",
           "-- The timer-fire disposition table (hole-kind 2), derived from the spec.",
           "-- on-reject => " <> showOutcome ((.onReject) fd) <> " is the benign inversion.",
           "-- A duplicate append reaches on-error unless it is confirmed against the",
           "-- target stream. Use Keiro.ProcessManager.confirmBenignDuplicate:",
           "--   StreamName -> EventId -> CommandError -> Eff es Bool",
           "-- Fold True into the duplicate result and surface False as the failure.",
           lo <> "FireOutcome :: Either CommandError a -> Maybe ()",
           lo <> "FireOutcome result = case result of",
           "  Right{} -> " <> outcomeToMaybe ((.onOk) fd),
           "  Left CommandRejected -> " <> outcomeToMaybe ((.onReject) fd),
           "  Left (CommandAmbiguous _) -> " <> outcomeToMaybe ((.onAmbiguous) fd) <> "  -- explicit definition-bug arm",
           "  Left{} -> " <> outcomeToMaybe ((.onError) fd),
           "",
           "-- max-attempts = " <> tshow' ((.maxAttempts) timer) <> ", dead-letter = " <> tshow ((.deadLetter) timer),
           "-- (the timer worker must pass Just " <> tshow' ((.maxAttempts) timer) <> " to runTimerWorkerWith, never the",
           "--  defaultTimerWorkerOptions Nothing ceiling that retries forever).",
           "",
           "-- deterministic v5 UUID of a correlation-keyed string (hole-kind 1).",
           "namedUuid :: Text -> UUID",
           "namedUuid v = UUID.V5.generateNamed UUID.V5.namespaceURL (map (fromIntegral . fromEnum) (T.unpack v))"
         ]
  where
    lo = lowerFirst ((.id) p)
    sagaEventStreamType = pascal ((.agg) ((.saga) p)) <> "EventStreamDef"
    categoryName = staticCategory ("process " <> (.id) p) ((.category) ((.saga) p))
    timer = legacyProcessTimer p
    fd = (.disposition) ((.fire) timer)

-- | The timer payload, restricted to the spec's literal (@name=\"value\"@)
-- bindings so it compiles in the deterministic builder. Bare fields and
-- ref-valued bindings are input-driven (the agent-written hole), not emitted.
payloadExpr :: [FieldBinding] -> Text
payloadExpr fs = case [b | b <- fs, isLiteral b] of
  [] -> "object []"
  lits -> "object [ " <> T.intercalate ", " (map kv lits) <> " ]"
  where
    isLiteral b = maybe False (const True) ((.value) b >>= stripWrappingQuotes)
    kv b = tshow ((.name) b) <> " .= (" <> maybe "\"\"" tshow ((.value) b >>= stripWrappingQuotes) <> " :: Value)"
    stripWrappingQuotes value = T.stripPrefix "\"" value >>= T.stripSuffix "\""

showOutcome :: FireOutcome -> Text
showOutcome OFired = "Fired"
showOutcome ORetry = "Retry"

outcomeToMaybe :: FireOutcome -> Text
outcomeToMaybe OFired = "Just ()  -- Fired"
outcomeToMaybe ORetry = "Nothing  -- Retry"

emitProcessHoles :: Text -> Text -> ProcessNode -> Text
emitProcessHoles _genPrefix holePrefix p =
  nl
    [ "-- HAND-OWNED hole module for the process manager's behaviour-bearing bodies.",
      "-- keiro-dsl creates it once and never overwrites it.",
      "module " <> holePrefix <> ".ProcessHoles () where",
      "",
      "-- HOLE handle: build the ProcessManagerAction (the self-advance",
      "--   '" <> (.advCommand) ((.advance) (legacyProcessHandle p)) <> "', the dispatch(es), and the timer) from the input.",
      "-- HOLE streams: build streamFor with entityStream " <> lowerFirst ((.id) p) <> "Category;",
      "--   build target streams with entityStream " <> lowerFirst ((.target) p) <> "CommandCategory. Never concatenate raw stream names.",
      "-- HOLE window: the deadline policy, e.g. surgeWindow :: NominalDiffTime;",
      "--   surgeDeadline observedAt = addUTCTime surgeWindow observedAt  (TIME INJECTED).",
      "-- HOLE fire command: construct " <> (.command) ((.fire) (legacyProcessTimer p)) <> " for the timer fire,",
      "--   keyed by correlationId; the fired-event-id is the deterministic uuidv5 of",
      "--   " <> tshow ((.prefix) ((.firedEventId) ((.fire) (legacyProcessTimer p)))) <> " <> correlationId.",
      "-- NOTE on-duplicate AckOk is sound because the runtime confirms a duplicate",
      "--   event id against the TARGET stream via confirmBenignDuplicate before",
      "--   returning PMCommandDuplicate. Its effective signature is:",
      "--     StreamName -> EventId -> CommandError -> Eff es Bool",
      "--   Hand-rolled paths must call it with the target stream and attempted event id,",
      "--   fold True into the duplicate result, and surface False as the original failure.",
      "--   Never pattern-match DuplicateEvent as success: event ids are globally unique."
    ]

legacyProcessHandle :: ProcessNode -> HandleNode
legacyProcessHandle process = case (.body) process of
  LegacyProcessBody _ handle _ -> handle
  ReactionProcessBody {} -> error "keiro-dsl internal invariant: reaction process used by legacy generator"

legacyProcessTimer :: ProcessNode -> TimerNode
legacyProcessTimer process = case (.body) process of
  LegacyProcessBody _ _ timer -> timer
  ReactionProcessBody {} -> error "keiro-dsl internal invariant: reaction process used by legacy generator"

--------------------------------------------------------------------------------
-- Domain module
--------------------------------------------------------------------------------

emitDomain :: Agg -> Text
emitDomain a =
  nl $
    renderGeneratedLanguagePragmas
      ( [ExtDeriveAnyClass | hasSnapshot a]
          <> [ExtDuplicateRecordFields | domainNeedsDuplicateRecordFields a]
          <> [ExtTemplateHaskell]
      )
      ++ [ generatedBanner,
           "module " <> (.genPrefix) a <> ".Domain where",
           ""
         ]
      ++ ["import Data.Aeson (FromJSON, ToJSON)" | hasSnapshot a]
      ++ ["import Data.Proxy (Proxy (..))" | not (null ((.regs) a))]
      ++ ["import Data.Text (Text)" | AggregateText `elem` aggregateTypes a]
      ++ [ "import GHC.Generics (Generic)",
           "import Keiki.Core (RegFile (..))"
         ]
      ++ ["import Keiki.Shape (CanonicalStateShape, CanonicalTypeName)" | hasSnapshot a]
      ++ generatedNominalDomainImports a
      ++ map ("import " <>) (domainStaticImports a)
      ++ T.lines (renderPlannedImports importPlan)
      ++ [ "import Keiki.Generics.TH (deriveAggregateCtorsAll, deriveWireCtorsAll)",
           "",
           sectionsOf
             [ [emitVertex a],
               map (emitRecord importPlan a) ((.commands) a),
               [emitSum ((.name) a <> "Command") ((.commands) a)],
               map (emitRecord importPlan a) ((.events) a),
               [emitSum ((.name) a <> "Event") ((.events) a)],
               [emitRegsType importPlan a, emitInitialRegs importPlan a],
               [ "$(deriveAggregateCtorsAll ''" <> (.name) a <> "Command ''" <> (.name) a <> "Regs)",
                 "",
                 "$(deriveWireCtorsAll ''" <> (.name) a <> "Event)"
               ]
             ]
         ]
  where
    importPlan = domainImportPlan a

domainNeedsDuplicateRecordFields :: Agg -> Bool
domainNeedsDuplicateRecordFields aggregate = hasDuplicateNames selectorNames
  where
    commandSelectors = concatMap (map ((.selector) . fst) . (.fields)) ((.commands) aggregate)
    eventSelectors = concatMap (map ((.selector) . fst) . (.fields)) ((.events) aggregate)
    registerSelectors = map (.name) ((.regs) aggregate)
    -- deriveWireCtorsAll creates one event TermFields record that repeats each
    -- payload selector, so every field-bearing event contributes twice.
    selectorNames = commandSelectors <> eventSelectors <> eventSelectors <> registerSelectors

hasDuplicateNames :: [Text] -> Bool
hasDuplicateNames names = length names /= Set.size (Set.fromList names)

hasSnapshot :: Agg -> Bool
hasSnapshot = maybe False (const True) . (.snapshot)

emitVertex :: Agg -> Text
emitVertex a =
  nl $
    [ "data " <> (.vertexType) a <> " = " <> T.intercalate " | " (map (vertexCtor a . (.name)) ((.states) a)),
      "  deriving stock (Generic, Eq, Ord, Show, Enum, Bounded)"
    ]
      ++ ["  deriving anyclass (ToJSON, FromJSON)" | hasSnapshot a]
      ++ [ line
         | hasSnapshot a,
           line <-
             [ "instance CanonicalStateShape " <> (.vertexType) a,
               "instance CanonicalTypeName " <> (.vertexType) a
             ]
         ]

emitRecord :: HaskellImportPlan -> Agg -> ResolvedCtor -> Text
emitRecord importPlan a rc =
  nl $
    [ "data " <> (.name) rc <> "Data = " <> (.name) rc <> "Data"
    ]
      ++ recordFields [((.selector) identity, renderDomainType importPlan a valueType) | (identity, valueType) <- (.fields) rc]
      ++ ["  deriving stock (Generic, Eq, Show)"]

recordFields :: [(Text, Text)] -> [Text]
recordFields [] =
  ["  {"]
    <> ["  }"]
recordFields fs =
  [ lead i <> n <> " :: !" <> ty
  | (i, (n, ty)) <- zip [(0 :: Int) ..] fs
  ]
    ++ ["  }"]
  where
    lead 0 = "  { "
    lead _ = "  , "

emitSum :: Text -> [ResolvedCtor] -> Text
emitSum tyName ctors =
  nl $
    [firstLine] ++ restLines ++ ["  deriving stock (Generic, Eq, Show)"]
  where
    arm rc = rc' rc
    rc' rc = (.name) rc <> " !" <> (.name) rc <> "Data"
    (firstLine, restLines) = case ctors of
      [] -> ("data " <> tyName, [])
      (c : cs) ->
        ( "data " <> tyName <> " = " <> arm c,
          ["  | " <> arm c2 | c2 <- cs]
        )

emitRegsType :: HaskellImportPlan -> Agg -> Text
emitRegsType importPlan a =
  nl $
    ["type " <> (.name) a <> "Regs ="]
      ++ regListLines importPlan a ((.regs) a)

regListLines :: HaskellImportPlan -> Agg -> [ResolvedRegister] -> [Text]
regListLines _ _ [] = ["  '[]"]
regListLines importPlan a rs =
  [ lead i <> "'(" <> tshow ((.name) r) <> ", " <> renderDomainType importPlan a ((.valueType) r) <> ")"
  | (i, r) <- zip [(0 :: Int) ..] rs
  ]
    ++ ["   ]"]
  where
    lead 0 = "  '[ "
    lead _ = "   , "

emitInitialRegs :: HaskellImportPlan -> Agg -> Text
emitInitialRegs importPlan a =
  nl $
    [ "initial" <> (.name) a <> "Regs :: RegFile " <> (.name) a <> "Regs",
      "initial" <> (.name) a <> "Regs ="
    ]
      ++ chain ((.regs) a)
  where
    chain [] = ["  RNil"]
    chain rs =
      [ "  RCons (Proxy @" <> tshow ((.name) r) <> ") " <> regInitialValue importPlan a r <> " $"
      | r <- init rs
      ]
        ++ ["  RCons (Proxy @" <> tshow ((.name) lastR) <> ") " <> regInitialValue importPlan a lastR <> " RNil"]
      where
        lastR = last rs

-- | The Haskell initial value for a register, by the category of its type.
regInitialValue :: HaskellImportPlan -> Agg -> ResolvedRegister -> Text
regInitialValue importPlan aggregate register = case (.initial) register of
  InitialId name -> case find ((== name) . (.name)) ((.generatedNominals) aggregate) >>= generatedIdSampleHaskell aggregate of
    Just value -> value
    Nothing -> renderRegisterInitial ((.initial) register)
  InitialNominal _ value -> renderReferenceOrDie importPlan (qualifiedValueReference value)
  InitialMapped _ value -> renderReferenceOrDie importPlan (qualifiedValueReference value)
  _ -> renderRegisterInitial ((.initial) register)

domainImportPlan :: Agg -> HaskellImportPlan
domainImportPlan aggregate =
  planImportsOrDie
    ((.genPrefix) aggregate <> ".Domain")
    localDeclarations
    (Set.unions (map aggregateSourceReferences (domainAggregateSources aggregate)) <> initialReferences)
  where
    localDeclarations =
      Set.fromList
        ( [ (.vertexType) aggregate,
            (.name) aggregate <> "Command",
            (.name) aggregate <> "Event",
            (.name) aggregate <> "Regs"
          ]
            <> [(.name) constructor <> "Data" | constructor <- (.commands) aggregate <> (.events) aggregate]
            <> map (.name) ((.generatedNominals) aggregate)
        )
    initialReferences =
      Set.fromList
        ( [ qualifiedValueReference initialValue
          | declaration <- mappedUses aggregate,
            initialValue <- maybeToListText (mappedInitial declaration)
          ]
            <> [ qualifiedValueReference initialValue
               | resolvedType <- aggregateTypes aggregate,
                 AggregateNominal nominal <- [resolvedType],
                 ConsumerNominal binding <- [(.ownership) nominal],
                 initialValue <- maybeToListText ((.initial) binding)
               ]
        )

generatedNominalDomainImports :: Agg -> [Text]
generatedNominalDomainImports aggregate
  | null nominals = []
  | otherwise =
      [ "import "
          <> generatedNominalModule ((.context) aggregate)
          <> " ("
          <> T.intercalate ", " (concatMap importsFor nominals)
          <> ")"
      ]
  where
    nominals = stableNominals ((.generatedNominals) aggregate)
    importsFor nominal = case (.representation) nominal of
      IdRepresentation prefix _
        | Just _ <- idDomainContractFor ((.languageContract) aggregate) prefix ->
            (.name) nominal
              : ["parse" <> (.name) nominal | needsParser nominal]
      _ -> [(.name) nominal <> " (..)"]
    needsParser nominal =
      any
        (\register -> (.valueType) register == AggregateNominal nominal && case (.initial) register of InitialId {} -> True; _ -> False)
        ((.regs) aggregate)

domainStaticImports :: Agg -> [Text]
domainStaticImports aggregate =
  Set.toAscList (Set.delete timeTypeImport sourceImports <> Set.fromList timeImports)
  where
    sourceImports = Set.unions (map aggregateSourceStaticImports (domainAggregateSources aggregate))
    timeTypeImport = "Data.Time.Clock (UTCTime)"
    usesTimeType = AggregateTime `elem` aggregateTypes aggregate
    usesTimeLiteral = any (\register -> case (.initial) register of InitialTime {} -> True; _ -> False) ((.regs) aggregate)
    timeImports
      | usesTimeLiteral =
          [ "Data.Time.Calendar (fromGregorian)",
            "Data.Time.Clock (UTCTime (..), picosecondsToDiffTime)"
          ]
      | usesTimeType = [timeTypeImport]
      | otherwise = []

domainAggregateSources :: Agg -> [AggregateHaskellSource]
domainAggregateSources aggregate =
  map (aggregateConsumerHaskellSource ((.symbols) aggregate)) (aggregateTypes aggregate)

aggregateTypes :: Agg -> [ResolvedAggregateType]
aggregateTypes aggregate =
  map snd (concatMap (.fields) ((.commands) aggregate <> (.events) aggregate)) <> map (.valueType) ((.regs) aggregate)

mappedUses :: Agg -> [ResolvedMappedDecl]
mappedUses a =
  [ declaration
  | resolvedType <-
      map snd (concatMap (.fields) ((.commands) a <> (.events) a))
        <> map (.valueType) ((.regs) a),
    declaration <- maybeToListText (mappedDeclFor a resolvedType)
  ]

mappedDeclFor :: Agg -> ResolvedAggregateType -> Maybe ResolvedMappedDecl
mappedDeclFor a resolvedType = do
  key <- case resolvedType of
    AggregateMapped mappedKey -> Just mappedKey
    _ -> Nothing
  graph <- (.typeGraph) a
  Map.lookup key ((.declarations) graph)

mappedInitial :: ResolvedMappedDecl -> Maybe QualifiedValueName
mappedInitial (ResolvedStructural declaration _) = (.initial) declaration
mappedInitial (ResolvedOpaque declaration) = (.initial) declaration

renderDomainType :: HaskellImportPlan -> Agg -> ResolvedAggregateType -> Text
renderDomainType importPlan aggregate resolvedType =
  either
    (error . ("validated aggregate Haskell reference failed: " <>) . show)
    id
    (renderAggregateHaskellSource importPlan (aggregateConsumerHaskellSource ((.symbols) aggregate) resolvedType))

maybeToListText :: Maybe value -> [value]
maybeToListText = maybe [] pure

--------------------------------------------------------------------------------
-- Codec module
--------------------------------------------------------------------------------

emitCodec :: Agg -> Text
emitCodec a =
  nl $
    renderGeneratedLanguagePragmas [ExtOverloadedRecordDot | codecUsesRecordDot a]
      ++ [ generatedBanner,
           "module " <> (.genPrefix) a <> ".Codec (",
           "    " <> lowerFirst ((.name) a) <> "Codec,",
           "    parse" <> (.name) a <> "Event,",
           "    encode" <> (.name) a <> "Event,"
         ]
      ++ concatMap mappedExports (codecMappedDeclarations a)
      ++ [ ") where",
           "",
           "import " <> (.genPrefix) a <> ".Domain"
         ]
      ++ generatedNominalCodecImports (aggregateCheckedService a) ((.context) a) (codecGeneratedNominals a)
      ++ ["import Control.Monad (unless)" | codecUsesUnknownFieldRejection a]
      ++ [codecAesonImport a]
      ++ ["import Data.Aeson.Key qualified as Key" | codecUsesKeyMap a || codecUsesMap a]
      ++ ["import Data.Aeson.KeyMap qualified as KeyMap" | codecUsesKeyMap a]
      ++ [ "import Data.Aeson.Types (" <> T.intercalate ", " (codecAesonTypesImports a) <> ")",
           "import Data.List.NonEmpty (NonEmpty (..))",
           "import Data.List.NonEmpty qualified as NonEmpty"
         ]
      ++ ["import Data.Map.Strict (Map)" | codecUsesPlainMap a]
      ++ ["import Data.Map.Strict qualified as Map" | codecUsesMap a]
      ++ [ "import Data.Text (Text)",
           "import qualified Data.Text as T"
         ]
      ++ ["import Data.KindID qualified as KindID" | hasConsumerNominalIdCodec a]
      ++ [ "import Keiro.Codec.IdDomain (" <> T.intercalate ", " (idDomainConstructorImports (codecEnforcedConsumerIdAdmissions a) <> ["validateIdDomainText"]) <> ")"
         | hasEnforcedConsumerNominalIdCodec a
         ]
      ++ ["import Keiro.Codec.CalendarDay (encodeCalendarDay, parseCalendarDay)" | codecUsesDay a]
      ++ ["import Keiro.Codec.TextSet (encodeTextSet, parseTextSet)" | codecUsesTextSet a]
      ++ ["import Keiro.Codec.Base16Bytes (encodeBase16Bytes, parseBase16Bytes)" | codecUsesBase16Bytes a]
      ++ codecNominalRuntimeImports a
      ++ ["import Keiro.Codec.Structural (bindingFromShape, bindingToShape)" | hasStructuralMappedCodec a]
      ++ [ "import Keiro.Codec (Codec (..), EventType (..))",
           upcasterImport a
         ]
      ++ [nl (map ("import " <>) (codecMappedImports a)) | hasMappedCodec a]
      ++ [nl (map ("import " <>) (codecNominalImports a)) | hasConsumerNominalCodec a]
      ++ [nl (codecNominalLeafImports a) | not (null (codecNominalLeafImports a))]
      ++ T.lines (renderPlannedImports importPlan)
      ++ [ "",
           emitEnumParsers a,
           emitConsumerNominalParsers importPlan a
         ]
      ++ [emitMappedCodecs importPlan a | hasMappedCodec a]
      ++ [ "",
           emitEventTypes a,
           "",
           emitCodecValue a,
           "",
           emitEncode importPlan a,
           "",
           emitDecode importPlan a,
           "",
           "mapLeftText :: Either String b -> Either Text b",
           "mapLeftText = either (Left . T.pack) Right",
           "",
           "renderExpectedEventTypes :: NonEmpty EventType -> String",
           "renderExpectedEventTypes =",
           "  T.unpack",
           "    . T.intercalate \", \"",
           "    . map (\\(EventType eventTypeName) -> eventTypeName)",
           "    . NonEmpty.toList"
         ]
      ++ ( if codecUsesOptionalFieldHelper a
             then
               [ "",
                 "parseOptionalField :: Parser fieldValue -> (Value -> Parser fieldValue) -> KeyMap.KeyMap Value -> Key.Key -> Parser fieldValue",
                 "parseOptionalField onMissing parseItem objectValue key =",
                 "  case KeyMap.lookup key objectValue of",
                 "    Nothing -> onMissing",
                 "    Just _ -> explicitParseField parseItem objectValue key"
               ]
             else []
         )
      ++ ( if codecUsesUnknownFieldRejection a
             then
               [ "",
                 "rejectUnknownFields :: String -> [Text] -> KeyMap.KeyMap Value -> Parser ()",
                 "rejectUnknownFields label allowed objectValue =",
                 "  unless (null extras) (fail (label <> \" contains unknown fields: \" <> show extras))",
                 "  where",
                 "    extras = filter (`notElem` allowed) (map Key.toText (KeyMap.keys objectValue))"
               ]
             else []
         )
  where
    importPlan = codecImportPlan a
    mappedExports (ResolvedStructural declaration _) =
      [ "    encode" <> (.name) declaration <> "Mapped,",
        "    decode" <> (.name) declaration <> "Mapped,"
      ]
    mappedExports ResolvedOpaque {} = []

codecUsesRecordDot :: Agg -> Bool
codecUsesRecordDot = any (not . null . (.fields)) . (.events)

hasMappedCodec :: Agg -> Bool
hasMappedCodec = not . null . codecMappedDeclarations

hasStructuralMappedCodec :: Agg -> Bool
hasStructuralMappedCodec = any isStructural . codecMappedDeclarations
  where
    isStructural ResolvedStructural {} = True
    isStructural ResolvedOpaque {} = False

codecAesonImport :: Agg -> Text
codecAesonImport aggregate =
  "import Data.Aeson (" <> T.intercalate ", " imports <> ")"
  where
    imports =
      [if codecUsesValueConstructors aggregate then "Value (..)" else "Value"]
        <> ["object" | codecUsesObject aggregate]
        <> ["parseJSON" | codecUsesParseJSON aggregate]
        <> ["toJSON" | codecUsesToJSON aggregate]
        <> ["withObject"]
        <> ["withText" | codecUsesWithText aggregate]
        <> ["(.:)" | codecUsesDotColon aggregate]
        <> ["(.=)" | codecUsesObject aggregate]

codecUsesObject :: Agg -> Bool
codecUsesObject aggregate =
  not (null ((.events) aggregate)) || any structuralUsesObject (codecMappedDeclarations aggregate)
  where
    structuralUsesObject (ResolvedStructural _ shape) = case shape of REnum {} -> False; _ -> True
    structuralUsesObject ResolvedOpaque {} = False

codecAesonTypesImports :: Agg -> [Text]
codecAesonTypesImports aggregate =
  ["Parser" | codecUsesParserType aggregate]
    <> (if codecUsesLocatedContainers aggregate then ["JSONPathElement (..)", "(<?>)"] else [])
    <> ["explicitParseField" | codecUsesExplicitParseField aggregate]
    <> ["parseEither"]

codecUsesParserType :: Agg -> Bool
codecUsesParserType aggregate =
  codecUsesWithText aggregate || hasStructuralMappedCodec aggregate

codecUsesExplicitParseField :: Agg -> Bool
codecUsesExplicitParseField aggregate =
  codecUsesWithText aggregate
    || any structuralUsesExplicitParseField (codecMappedDeclarations aggregate)
    || any eventFieldUsesExplicitParseField (concatMap (.fields) ((.events) aggregate))
  where
    eventFieldUsesExplicitParseField (_, resolvedType) = case fieldCat aggregate resolvedType of
      MappedStructuralCat {} -> True
      _ -> False
    structuralUsesExplicitParseField (ResolvedStructural _ shape) = case shape of
      RRecord _ _ fields -> not (null fields)
      REnum {} -> False
      RUnion {} -> True
      RBare {} -> False
      RRefined {} -> False
    structuralUsesExplicitParseField ResolvedOpaque {} = False

codecUsesWithText :: Agg -> Bool
codecUsesWithText aggregate =
  any nominalUsesWithText (codecGeneratedNominals aggregate <> codecConsumerNominals aggregate)
    || any mappedUsesWithText (codecMappedDeclarations aggregate)
  where
    nominalUsesWithText nominal = case (.representation) nominal of
      EnumRepresentation {} -> True
      IdRepresentation {} -> case (.ownership) nominal of ConsumerNominal {} -> True; GeneratedNominal -> False
      ScalarRepresentation {} -> False
    mappedUsesWithText (ResolvedStructural _ shape) = case shape of
      REnum {} -> True
      RUnion {} -> True
      RRecord {} -> False
      RBare {} -> False
      RRefined {} -> False
    mappedUsesWithText ResolvedOpaque {} = False

codecUsesDotColon :: Agg -> Bool
codecUsesDotColon aggregate = any fieldUsesDotColon (concatMap (.fields) ((.events) aggregate))
  where
    fieldUsesDotColon (_, resolvedType) = case resolvedType of
      AggregateNominal nominal -> case ((.ownership) nominal, (.representation) nominal) of
        (GeneratedNominal, EnumRepresentation {}) -> False
        (ConsumerNominal {}, IdRepresentation {}) -> False
        (ConsumerNominal {}, EnumRepresentation {}) -> False
        _ -> True
      _ -> case fieldCat aggregate resolvedType of
        MappedStructuralCat {} -> False
        _ -> True

codecUsesKeyMap :: Agg -> Bool
codecUsesKeyMap aggregate =
  codecUsesOptionalFieldHelper aggregate
    || codecUsesUnknownFieldRejection aggregate
    || any declarationUsesKeyedMap (codecMappedDeclarations aggregate)
  where
    declarationUsesKeyedMap (ResolvedStructural _ shape) = any typeUsesKeyedMap (shapeTypeExpressions shape)
    declarationUsesKeyedMap ResolvedOpaque {} = False

codecUsesUnknownFieldRejection :: Agg -> Bool
codecUsesUnknownFieldRejection = any declarationRejectsUnknown . codecMappedDeclarations
  where
    declarationRejectsUnknown (ResolvedStructural _ shape) = case shape of
      RRecord _ RejectUnknown _ -> True
      RUnion encoding _ -> (.unknownFields) encoding == RejectUnknown
      _ -> False
    declarationRejectsUnknown ResolvedOpaque {} = False

codecUsesMap :: Agg -> Bool
codecUsesMap = any declarationUsesMap . codecMappedDeclarations
  where
    declarationUsesMap (ResolvedStructural _ shape) = any typeUsesMap (shapeTypeExpressions shape)
    declarationUsesMap ResolvedOpaque {} = False

codecUsesPlainMap :: Agg -> Bool
codecUsesPlainMap = any declarationUsesPlainMap . codecMappedDeclarations
  where
    declarationUsesPlainMap (ResolvedStructural _ shape) = any typeUsesPlainMap (shapeTypeExpressions shape)
    declarationUsesPlainMap ResolvedOpaque {} = False

codecUsesLocatedContainers :: Agg -> Bool
codecUsesLocatedContainers = any declarationUsesLocatedContainer . codecMappedDeclarations
  where
    declarationUsesLocatedContainer (ResolvedStructural _ shape) = any typeUsesLocatedContainer (shapeTypeExpressions shape)
    declarationUsesLocatedContainer ResolvedOpaque {} = False

codecUsesParseJSON :: Agg -> Bool
codecUsesParseJSON aggregate = any (declarationUsesAesonConversion aggregate) (codecMappedDeclarations aggregate)

codecUsesDay :: Agg -> Bool
codecUsesDay = any declarationUsesDay . codecMappedDeclarations
  where
    declarationUsesDay (ResolvedStructural _ shape) = any typeUsesDay (shapeTypeExpressions shape)
    declarationUsesDay ResolvedOpaque {} = False

codecUsesTextSet :: Agg -> Bool
codecUsesTextSet = any declarationUsesTextSet . codecMappedDeclarations
  where
    declarationUsesTextSet (ResolvedStructural _ shape) = any typeUsesTextSet (shapeTypeExpressions shape)
    declarationUsesTextSet ResolvedOpaque {} = False

codecUsesBase16Bytes :: Agg -> Bool
codecUsesBase16Bytes = any declarationUsesBase16Bytes . codecMappedDeclarations
  where
    declarationUsesBase16Bytes (ResolvedStructural _ (RRefined Base16BytesV1)) = True
    declarationUsesBase16Bytes ResolvedStructural {} = False
    declarationUsesBase16Bytes ResolvedOpaque {} = False

codecUsesToJSON :: Agg -> Bool
codecUsesToJSON aggregate =
  any directOpaqueField (concatMap (.fields) ((.events) aggregate))
    || any (declarationUsesAesonConversion aggregate) (codecMappedDeclarations aggregate)
  where
    directOpaqueField (_, resolvedType) = case fieldCat aggregate resolvedType of MappedOpaqueCat {} -> True; _ -> False

codecUsesValueConstructors :: Agg -> Bool
codecUsesValueConstructors = any declarationUsesConstructors . codecMappedDeclarations
  where
    declarationUsesConstructors (ResolvedStructural _ shape) =
      case shape of REnum {} -> True; _ -> any (\expression -> typeUsesOptional expression || typeUsesKeyedMap expression) (shapeTypeExpressions shape)
    declarationUsesConstructors ResolvedOpaque {} = False

declarationUsesAesonConversion :: Agg -> ResolvedMappedDecl -> Bool
declarationUsesAesonConversion aggregate (ResolvedStructural _ shape) =
  any (typeUsesAesonConversion aggregate) (shapeTypeExpressions shape)
declarationUsesAesonConversion _ ResolvedOpaque {} = False

shapeTypeExpressions :: ResolvedMappedShape -> [ResolvedTypeExpr]
shapeTypeExpressions = \case
  RRecord _ _ fields -> map (.valueType) fields
  REnum {} -> []
  RUnion _ arms -> mapMaybe (.payload) arms
  RBare expression -> [expression]
  RRefined {} -> []

typeUsesMap :: ResolvedTypeExpr -> Bool
typeUsesMap =
  foldTypeExpr
    TypeExprAlgebra
      { onText = False,
        onInt = False,
        onInteger = False,
        onBool = False,
        onNatural = False,
        onTime = False,
        onDay = False,
        onTextSet = False,
        onJson = False,
        onOptional = id,
        onList = id,
        onMap = const True,
        onKeyedMap = \_ _ -> True,
        onRef = const False,
        onNominal = const False
      }

-- A keyed map is encoded as an Aeson object and only needs qualified Map
-- operations. Plain text-keyed maps additionally mention @Map@ in generated
-- parser annotations.
typeUsesPlainMap :: ResolvedTypeExpr -> Bool
typeUsesPlainMap =
  foldTypeExpr
    TypeExprAlgebra
      { onText = False,
        onInt = False,
        onInteger = False,
        onBool = False,
        onNatural = False,
        onTime = False,
        onDay = False,
        onTextSet = False,
        onJson = False,
        onOptional = id,
        onList = id,
        onMap = const True,
        onKeyedMap = \_ value -> value,
        onRef = const False,
        onNominal = const False
      }

typeUsesKeyedMap :: ResolvedTypeExpr -> Bool
typeUsesKeyedMap = not . Set.null . keyedMapNominalNames

keyedMapNominalNames :: ResolvedTypeExpr -> Set.Set Name
keyedMapNominalNames =
  foldTypeExpr
    TypeExprAlgebra
      { onText = Set.empty,
        onInt = Set.empty,
        onInteger = Set.empty,
        onBool = Set.empty,
        onNatural = Set.empty,
        onTime = Set.empty,
        onDay = Set.empty,
        onTextSet = Set.empty,
        onJson = Set.empty,
        onOptional = id,
        onList = id,
        onMap = id,
        onKeyedMap = \key value -> Set.insert ((.name) key) value,
        onRef = const Set.empty,
        onNominal = const Set.empty
      }

typeUsesLocatedContainer :: ResolvedTypeExpr -> Bool
typeUsesLocatedContainer =
  foldTypeExpr
    TypeExprAlgebra
      { onText = False,
        onInt = False,
        onInteger = False,
        onBool = False,
        onNatural = False,
        onTime = False,
        onDay = False,
        onTextSet = False,
        onJson = False,
        onOptional = id,
        onList = const True,
        onMap = const True,
        onKeyedMap = \_ _ -> True,
        onRef = const False,
        onNominal = const False
      }

typeUsesOptional :: ResolvedTypeExpr -> Bool
typeUsesOptional =
  foldTypeExpr
    TypeExprAlgebra
      { onText = False,
        onInt = False,
        onInteger = False,
        onBool = False,
        onNatural = False,
        onTime = False,
        onDay = False,
        onTextSet = False,
        onJson = False,
        onOptional = const True,
        onList = id,
        onMap = id,
        onKeyedMap = \_ -> id,
        onRef = const False,
        onNominal = const False
      }

typeUsesAesonConversion :: Agg -> ResolvedTypeExpr -> Bool
typeUsesAesonConversion aggregate =
  foldTypeExpr
    TypeExprAlgebra
      { onText = True,
        onInt = True,
        onInteger = True,
        onBool = True,
        onNatural = True,
        onTime = True,
        onDay = False,
        onTextSet = False,
        onJson = False,
        onOptional = id,
        onList = const True,
        onMap = const True,
        onKeyedMap = \_ _ -> True,
        onRef = \key -> case (.typeGraph) aggregate >>= \graph -> Map.lookup key ((.declarations) graph) of
          Just ResolvedOpaque {} -> True
          _ -> False,
        onNominal = const False
      }

codecUsesOptionalFieldHelper :: Agg -> Bool
codecUsesOptionalFieldHelper aggregate =
  any structuralHasOptionalField (codecMappedDeclarations aggregate)
    || any (mappedEventFieldAcceptsMissing aggregate . snd) (concatMap (.fields) ((.events) aggregate))
  where
    structuralHasOptionalField (ResolvedStructural _ (RRecord _ _ fields)) =
      any ((== POptional) . (.presence)) fields
    structuralHasOptionalField (ResolvedStructural _ _) = False
    structuralHasOptionalField ResolvedOpaque {} = False

mappedEventFieldAcceptsMissing :: Agg -> ResolvedAggregateType -> Bool
mappedEventFieldAcceptsMissing aggregate = \case
  AggregateMapped key -> case (.typeGraph) aggregate >>= \graph -> Map.lookup key ((.declarations) graph) of
    Just (ResolvedStructural _ (RBare (ROptional _))) -> True
    _ -> False
  _ -> False

hasConsumerNominalCodec :: Agg -> Bool
hasConsumerNominalCodec = not . null . codecConsumerNominals

codecNominalRuntimeImports :: Agg -> [Text]
codecNominalRuntimeImports aggregate = case (hasConsumerNominalCodec aggregate, hasConsumerNominalDefault aggregate) of
  (True, _) -> ["import Keiro.Codec.Nominal (nominalFromRepresentation, nominalToRepresentation)"]
  (False, True) -> ["import Keiro.Codec.Nominal (nominalFromRepresentation)"]
  (False, False) -> []

hasConsumerNominalDefault :: Agg -> Bool
hasConsumerNominalDefault aggregate =
  any
    hasDefault
    [ field
    | ResolvedStructural _ (RRecord _ _ fields) <- codecMappedDeclarations aggregate,
      field <- fields
    ]
  where
    hasDefault field = case ((.valueType) field, (.onMissing) field) of
      (RNominal NominalLeaf {kind = NominalEnumLeaf {}, ownership = ConsumerLeaf {}}, Just OmCtor {}) -> True
      _ -> False

hasConsumerNominalIdCodec :: Agg -> Bool
hasConsumerNominalIdCodec aggregate =
  any
    (\nominal -> case (.representation) nominal of IdRepresentation {} -> True; _ -> False)
    (codecConsumerNominals aggregate)

hasEnforcedConsumerNominalIdCodec :: Agg -> Bool
hasEnforcedConsumerNominalIdCodec aggregate =
  any
    ( \nominal -> case (.representation) nominal of
        IdRepresentation prefix _ -> isJust (idDomainContractFor ((.languageContract) aggregate) prefix)
        _ -> False
    )
    (codecConsumerNominals aggregate)

codecEnforcedConsumerIdAdmissions :: Agg -> [IdAdmission]
codecEnforcedConsumerIdAdmissions aggregate =
  [ admission
  | nominal <- codecConsumerNominals aggregate,
    IdRepresentation prefix admission <- [(.representation) nominal],
    isJust (idDomainContractFor ((.languageContract) aggregate) prefix)
  ]

emitEnumParsers :: Agg -> Text
emitEnumParsers a =
  sectionsOf
    [ [emitEnumParser nominal | nominal <- codecGeneratedNominals a, EnumRepresentation {} <- [(.representation) nominal]]
    ]

emitEnumParser :: ResolvedNominalType -> Text
emitEnumParser nominal = case (.representation) nominal of
  EnumRepresentation constructors ->
    nl $
      [ "parse" <> name <> " :: Text -> Parser " <> name,
        "parse" <> name <> " = \\case"
      ]
        ++ ["  " <> tshow wire <> " -> pure " <> constructor | (constructor, wire) <- NE.toList constructors]
        ++ ["  tag -> " <> renderUnknownFailure name "tag" (map snd (NE.toList constructors))]
  _ -> error "non-enum reached generated enum parser emission"
  where
    name = (.name) nominal

emitConsumerNominalParsers :: HaskellImportPlan -> Agg -> Text
emitConsumerNominalParsers importPlan aggregate = sectionsOf [map emitParser (codecConsumerNominals aggregate)]
  where
    emitParser nominal = case ((.representation) nominal, (.ownership) nominal) of
      (IdRepresentation prefix admission, ConsumerNominal binding) ->
        nl $
          [ parserName nominal <> " :: Text -> Parser " <> renderReferenceOrDie importPlan (haskellTypeReference ((.haskell) binding))
          ]
            <> parserBody nominal prefix admission binding
      (EnumRepresentation constructors, ConsumerNominal binding) ->
        nl $
          [ parserName nominal <> " :: Text -> Parser " <> renderReferenceOrDie importPlan (haskellTypeReference ((.haskell) binding)),
            parserName nominal <> " = \\case"
          ]
            <> [ "  "
                   <> tshow wire
                   <> " -> pure (nominalFromRepresentation "
                   <> renderReferenceOrDie importPlan (qualifiedValueReference ((.binding) binding))
                   <> " "
                   <> renderReferenceOrDie importPlan (nominalRepresentationConstructorReference ((.context) aggregate) nominal constructor)
                   <> ")"
               | (constructor, wire) <- NE.toList constructors
               ]
            <> ["  tag -> " <> renderUnknownFailure ((.name) nominal <> " wire value") "tag" (map snd (NE.toList constructors))]
      _ -> ""
    parserName nominal = "parse" <> (.name) nominal <> "Nominal"
    parserBody nominal prefix admission binding = case idDomainContractFor ((.languageContract) aggregate) prefix of
      Nothing ->
        [ parserName nominal <> " input = case KindID.parseText @" <> tshow prefix <> " input of",
          "  Left reason -> fail (show reason)",
          "  Right representation -> pure (nominalFromRepresentation " <> renderReferenceOrDie importPlan (qualifiedValueReference ((.binding) binding)) <> " representation)"
        ]
      Just _ ->
        [ parserName nominal <> " input = case validateIdDomainText (" <> idDomainContractExpression admission prefix <> ") input of",
          "  Left reason -> fail (show reason)",
          "  Right () -> case KindID.parseText @" <> tshow prefix <> " input of",
          "    Left reason -> fail (show reason)",
          "    Right representation -> pure (nominalFromRepresentation " <> renderReferenceOrDie importPlan (qualifiedValueReference ((.binding) binding)) <> " representation)"
        ]

emitCodecValue :: Agg -> Text
emitCodecValue a =
  nl $
    [ lowerFirst ((.name) a) <> "Codec :: Codec " <> (.name) a <> "Event",
      lowerFirst ((.name) a) <> "Codec =",
      "  Codec",
      "    { eventTypes = " <> eventTypesName a,
      "    , eventType = \\case"
    ]
      ++ ["        " <> (.name) e <> "{} -> EventType " <> tshow ((.name) e) | e <- (.events) a]
      ++ [ "    , schemaVersion = " <> tshow' (maxEventVersion a),
           "    , encode = encode" <> (.name) a <> "Event",
           "    , decode = parse" <> (.name) a <> "Event",
           "    , upcasters = " <> upcastersExpr a,
           "    }"
         ]
      ++ upcasterRungDecls a

emitEventTypes :: Agg -> Text
emitEventTypes aggregate =
  nl
    [ eventTypesName aggregate <> " :: NonEmpty EventType",
      eventTypesName aggregate <> " = " <> eventTypesExpr
    ]
  where
    eventTypesExpr = case map (.name) ((.events) aggregate) of
      [] -> "error \"no events\""
      event : rest -> "EventType " <> tshow event <> " :| [" <> T.intercalate ", " (map (("EventType " <>) . tshow) rest) <> "]"

eventTypesName :: Agg -> Text
eventTypesName aggregate = lowerFirst ((.name) aggregate) <> "EventTypes"

-- | The codec's @schemaVersion@: the maximum declared event version (EP-2).
maxEventVersion :: Agg -> Int
maxEventVersion a = maximum (1 : map (.version) ((.events) a))

-- | One @(sourceVersion, upcasterName)@ entry per event that declares an
-- @upcast from@. The upcaster name is per-event (e.g. @upcastFooV1@) and its
-- body is a hole in the hand-owned Holes module.
upcasterEntries :: Agg -> [(Int, Text, Text)]
upcasterEntries a =
  [ (m, (.name) e, "upcast" <> (.name) e <> "V" <> tshow' m)
  | e <- (.events) a,
    Just m <- [(.upcastFrom) e]
  ]

upcastersExpr :: Agg -> Text
upcastersExpr a =
  "[" <> T.intercalate ", " ["(" <> tshow' m <> ", upcastRungV" <> tshow' m <> ")" | (m, _) <- upcasterRungs a] <> "]"

-- | Group event-specific holes into one migration rung per aggregate-global
-- source version.  Event metadata stamps every kind with the aggregate's
-- schema version, so a rung must explicitly pass foreign event kinds through.
upcasterRungs :: Agg -> [(Int, [(Text, Text)])]
upcasterRungs a =
  [ (source, [(eventName, fn) | (_, eventName, fn) <- entries])
  | entries@((source, _, _) : _) <- groupBy sameSource (sortOn firstSource (upcasterEntries a))
  ]
  where
    firstSource (source, _, _) = source
    sameSource (source, _, _) (otherSource, _, _) = source == otherSource

upcasterRungDecls :: Agg -> [Text]
upcasterRungDecls a = concatMap rung (upcasterRungs a)
  where
    rung (source, entries) =
      [ "",
        "upcastRungV" <> tshow' source <> " :: EventType -> Value -> Either Text Value"
      ]
        ++ [ "upcastRungV" <> tshow' source <> " (EventType " <> tshow eventName <> ") value = " <> fn <> " value"
           | (eventName, fn) <- entries
           ]
        ++ [ "-- Kinds whose shape did not change at this rung pass through unchanged; their",
             "-- stamped version is aggregate-global, not their own shape history.",
             "upcastRungV" <> tshow' source <> " _ value = Right value"
           ]

-- | When the codec references upcasters, it imports their (hole) definitions
-- from the hand-owned Holes module.
upcasterImport :: Agg -> Text
upcasterImport a = case upcasterEntries a of
  [] -> ""
  es -> "import " <> (.holePrefix) a <> ".Holes (" <> T.intercalate ", " [fn | (_, _, fn) <- es] <> ")"

emitEncode :: HaskellImportPlan -> Agg -> Text
emitEncode importPlan a =
  nl $
    [ "encode" <> (.name) a <> "Event :: " <> (.name) a <> "Event -> Value",
      "encode" <> (.name) a <> "Event = \\case"
    ]
      ++ concatMap encodeArm ((.events) a)
  where
    encodeArm e =
      [ "  " <> (.name) e <> " payload ->",
        "    object"
      ]
        ++ [ lead i <> kv
           | (i, kv) <- zip [(0 :: Int) ..] (("\"kind\" .= (" <> tshow ((.name) e) <> " :: Text)") : map encodeField ((.fields) e))
           ]
        ++ ["      ]"]
    lead 0 = "      [ "
    lead _ = "      , "
    encodeField (identity, ty) =
      tshow ((.wireKey) identity)
        <> " .= "
        <> encodeFieldValue ((.selector) identity) ty
    encodeFieldValue selector ty = case ty of
      AggregateNominal nominal -> encodeNominalValue nominal ("payload." <> selector)
      _ -> case fieldCat a ty of
        MappedStructuralCat {} -> encodeMapped ty ("payload." <> selector)
        MappedOpaqueCat {} -> encodeMapped ty ("payload." <> selector)
        _ -> "payload." <> selector
    encodeMapped (AggregateMapped key) value = case (.typeGraph) a of
      Nothing -> error "mapped aggregate field has no resolved type graph"
      Just graph ->
        renderMappedEncode graph ConsumerValueBoundary (mappedCodecPlanOrDie graph (RRef key)) value
    encodeMapped _ _ = error "non-mapped aggregate type reached mapped codec lowering"
    encodeNominalValue nominal value = case (.ownership) nominal of
      GeneratedNominal -> case (.representation) nominal of
        IdRepresentation {} -> lowerFirst ((.name) nominal) <> "Text " <> value
        EnumRepresentation {} -> lowerFirst ((.name) nominal) <> "Text " <> value
        ScalarRepresentation {} -> value
      ConsumerNominal binding -> case (.representation) nominal of
        IdRepresentation {} -> "KindID.toText (nominalToRepresentation " <> bindingName binding <> " " <> value <> ")"
        EnumRepresentation {} ->
          renderReferenceOrDie importPlan (nominalRepresentationEncoderReference ((.context) a) nominal)
            <> " (nominalToRepresentation "
            <> bindingName binding
            <> " "
            <> value
            <> ")"
        ScalarRepresentation {} -> "nominalToRepresentation " <> bindingName binding <> " " <> value
    bindingName = renderReferenceOrDie importPlan . qualifiedValueReference . (.binding)

emitDecode :: HaskellImportPlan -> Agg -> Text
emitDecode importPlan a =
  nl $
    [ "parse" <> (.name) a <> "Event :: EventType -> Value -> Either Text " <> (.name) a <> "Event",
      "parse" <> (.name) a <> "Event (EventType tag) = mapLeftText . parseEither (withObject " <> tshow ((.name) a <> "Event") <> " go)",
      "  where",
      "    go o = do",
      "      case tag of"
    ]
      ++ concatMap decodeArm ((.events) a)
      ++ ["        _ -> " <> renderUnknownEventTypeFailure a "tag"]
  where
    decodeArm e =
      ["        " <> tshow ((.name) e) <> " ->"]
        ++ case (.fields) e of
          [] -> ["          pure (" <> (.name) e <> " " <> (.name) e <> "Data)"]
          fields ->
            [ "          " <> (.name) e,
              "            <$> ( " <> (.name) e <> "Data"
            ]
              ++ [ (if index == 0 then "                    <$> " else "                    <*> ") <> decodeField field
                 | (index, field) <- zip [(0 :: Int) ..] fields
                 ]
              ++ ["                )"]
    decodeField (identity, ty) = case ty of
      AggregateNominal nominal -> decodeNominalField ((.wireKey) identity) nominal
      _ -> case fieldCat a ty of
        MappedStructuralCat {} -> decodeMapped ty ((.wireKey) identity)
        MappedOpaqueCat {} -> "o .: " <> tshow ((.wireKey) identity)
        _ -> "o .: " <> tshow ((.wireKey) identity)
    decodeMapped (AggregateMapped mappedKey) key = case (.typeGraph) a of
      Nothing -> error "mapped aggregate field has no resolved type graph"
      Just graph ->
        let parser = renderMappedParse graph ConsumerValueBoundary (mappedCodecPlanOrDie graph (RRef mappedKey))
         in if mappedEventFieldAcceptsMissing a (AggregateMapped mappedKey)
              then "parseOptionalField (" <> parser <> " Null) " <> parser <> " o " <> tshow key
              else "explicitParseField " <> parser <> " o " <> tshow key
    decodeMapped _ _ = error "non-mapped aggregate type reached mapped codec lowering"
    decodeNominalField name nominal = case (.ownership) nominal of
      GeneratedNominal -> case (.representation) nominal of
        IdRepresentation prefix _ -> case idDomainContractFor ((.languageContract) a) prefix of
          Nothing -> "(" <> (.name) nominal <> " <$> o .: " <> tshow name <> ")"
          Just _ -> "(" <> legacyNominalConstructorName nominal <> " <$> o .: " <> tshow name <> ")"
        EnumRepresentation {} ->
          "explicitParseField (withText "
            <> tshow ((.name) nominal)
            <> " parse"
            <> (.name) nominal
            <> ") o "
            <> tshow name
        ScalarRepresentation {} -> "o .: " <> tshow name
      ConsumerNominal binding -> case (.representation) nominal of
        IdRepresentation {} -> consumerNominalFieldParser name nominal
        EnumRepresentation {} -> consumerNominalFieldParser name nominal
        ScalarRepresentation {} -> "(nominalFromRepresentation " <> renderReferenceOrDie importPlan (qualifiedValueReference ((.binding) binding)) <> " <$> o .: " <> tshow name <> ")"
    consumerNominalFieldParser name nominal =
      "explicitParseField (withText "
        <> tshow ((.name) nominal)
        <> " parse"
        <> (.name) nominal
        <> "Nominal) o "
        <> tshow name

codecConsumerNominals :: Agg -> [ResolvedNominalType]
codecConsumerNominals aggregate =
  Map.elems . Map.fromList $
    [ ((.name) nominal, nominal)
    | event <- (.events) aggregate,
      (_, AggregateNominal nominal) <- (.fields) event,
      ConsumerNominal {} <- [(.ownership) nominal]
    ]

codecGeneratedNominals :: Agg -> [ResolvedNominalType]
codecGeneratedNominals aggregate =
  generatedNominalsInTypes
    [ resolvedType
    | event <- (.events) aggregate,
      (_, resolvedType) <- (.fields) event
    ]

codecImportPlan :: Agg -> HaskellImportPlan
codecImportPlan aggregate =
  planImportsOrDie
    ((.genPrefix) aggregate <> ".Codec")
    (Set.fromList [(.name) aggregate <> "Event"])
    (Set.fromList (nominalReferences <> mappedReferences <> nominalRepresentationReferences <> nominalDefaultReferences <> shapeReferences))
  where
    nominalReferences =
      [ reference
      | nominal <- codecConsumerNominals aggregate,
        ConsumerNominal binding <- [(.ownership) nominal],
        reference <- qualifiedValueReference ((.binding) binding) : nominalParserTypeReferences nominal binding
      ]
    nominalParserTypeReferences nominal binding = case (.representation) nominal of
      IdRepresentation {} -> [haskellTypeReference ((.haskell) binding)]
      EnumRepresentation {} -> [haskellTypeReference ((.haskell) binding)]
      ScalarRepresentation {} -> []
    mappedReferences =
      [ reference
      | ResolvedStructural declaration _ <- codecMappedDeclarations aggregate,
        reference <-
          [ haskellTypeReference ((.haskell) declaration),
            qualifiedValueReference ((.binding) declaration)
          ]
      ]
    nominalRepresentationReferences =
      [ reference
      | nominal <- codecConsumerNominals aggregate,
        EnumRepresentation constructors <- [(.representation) nominal],
        reference <-
          nominalRepresentationEncoderReference ((.context) aggregate) nominal
            : [ nominalRepresentationConstructorReference ((.context) aggregate) nominal constructor
              | (constructor, _) <- NE.toList constructors
              ]
      ]
    nominalDefaultReferences =
      [ reference
      | ResolvedStructural _ shape <- codecMappedDeclarations aggregate,
        field <- case shape of RRecord _ _ fields -> fields; REnum {} -> []; RUnion {} -> []; RBare {} -> []; RRefined {} -> [],
        Just (leaf, constructor) <- [nominalConstructorDefault field],
        reference <- case (.ownership) leaf of
          GeneratedLeaf ->
            [ HaskellReference
                (generatedNominalModule ((.context) aggregate))
                constructor
                ConstructorNamespace
                RequireQualified
            ]
          ConsumerLeaf binding ->
            [ qualifiedValueReference ((.binding) binding),
              nominalRepresentationConstructorReference ((.context) aggregate) (resolvedNominalFromLeaf leaf) constructor
            ]
      ]
    nominalConstructorDefault field = case ((.valueType) field, (.onMissing) field) of
      (RNominal leaf@NominalLeaf {kind = NominalEnumLeaf {}}, Just (OmCtor constructor)) -> Just (leaf, constructor)
      _ -> Nothing
    shapeReferences =
      [ reference
      | ResolvedStructural declaration shape <- codecMappedDeclarations aggregate,
        reference <- structuralShapeReferences ((.context) aggregate) declaration shape
      ]

codecNominalImports :: Agg -> [Text]
codecNominalImports _ = []

codecNominalLeafImports :: Agg -> [Text]
codecNominalLeafImports aggregate =
  [nominalLeafCodecImport ((.context) aggregate) names | not (Set.null names)]
    <> [nominalLeafKeyCodecImport ((.context) aggregate) keyNames | not (Set.null keyNames)]
  where
    names = case (.typeGraph) aggregate of
      Nothing -> Set.empty
      Just graph ->
        Set.unions
          [ Map.findWithDefault Set.empty (MappedKey ((.name) declaration)) ((.nominalReachability) graph)
          | ResolvedStructural declaration _ <- codecMappedDeclarations aggregate
          ]
    keyNames =
      Set.unions
        [ keyedMapNominalNames expression
        | ResolvedStructural _ shape <- codecMappedDeclarations aggregate,
          expression <- shapeTypeExpressions shape
        ]

codecMappedImports :: Agg -> [Text]
codecMappedImports a = case (.typeGraph) a of
  Nothing -> []
  Just graph ->
    sort . nub $
      [ (.moduleName) ((.haskell) declaration) <> " ()"
      | ResolvedOpaque declaration <- codecMappedDeclarations a
      ]
        <> [ (.moduleName) ((.haskell) declaration) <> " ()"
           | ResolvedStructural _ shape <- codecMappedDeclarations a,
             key <- directShapeRefs shape,
             Just (ResolvedOpaque declaration) <- [Map.lookup key ((.declarations) graph)]
           ]

codecMappedDeclarations :: Agg -> [ResolvedMappedDecl]
codecMappedDeclarations a = case (.typeGraph) a of
  Nothing -> []
  Just graph ->
    mapMaybe (\key -> Map.lookup key ((.declarations) graph)) (sort (Map.keys selected))
    where
      roots =
        [ key
        | event <- (.events) a,
          (_, AggregateMapped key) <- (.fields) event,
          Map.member key ((.declarations) graph)
        ]
      selected =
        Map.fromList
          [ (key, ())
          | root <- roots,
            key <- root : maybe [] (Map.keys . Map.fromSet (const ())) (Map.lookup root ((.reachability) graph))
          ]

directShapeRefs :: ResolvedMappedShape -> [MappedKey]
directShapeRefs =
  foldMappedShape
    MappedShapeAlgebra
      { onRecord = \_ _ fields -> concatMap (exprRefs . (.valueType)) fields,
        onEnum = const [],
        onUnion = \_ arms -> concatMap (maybe [] exprRefs . (.payload)) arms,
        onBare = exprRefs,
        onRefined = const []
      }

exprRefs :: ResolvedTypeExpr -> [MappedKey]
exprRefs =
  foldTypeExpr
    TypeExprAlgebra
      { onText = [],
        onInt = [],
        onInteger = [],
        onBool = [],
        onNatural = [],
        onTime = [],
        onDay = [],
        onTextSet = [],
        onJson = [],
        onOptional = id,
        onList = id,
        onMap = id,
        onKeyedMap = \_ -> id,
        onRef = pure,
        onNominal = const []
      }

emitMappedCodecs :: HaskellImportPlan -> Agg -> Text
emitMappedCodecs importPlan a = case (.typeGraph) a of
  Nothing -> ""
  Just graph ->
    T.intercalate
      "\n\n"
      [ emitStructuralCodec importPlan ((.context) a) graph declaration shape
      | ResolvedStructural declaration shape <- codecMappedDeclarations a
      ]

emitStructuralCodec :: HaskellImportPlan -> Context -> TypeGraph -> StructuralDecl -> ResolvedMappedShape -> Text
emitStructuralCodec importPlan ctx graph declaration shape =
  nl
    [ "encode" <> name <> "Mapped :: " <> consumerType <> " -> Value",
      "encode" <> name <> "Mapped = encode" <> name <> "Shape . bindingToShape " <> binding,
      "",
      "parse" <> name <> "Mapped :: Value -> Parser " <> consumerType,
      "parse" <> name <> "Mapped value = bindingFromShape " <> binding <> " <$> parse" <> name <> "Shape value",
      "",
      "decode" <> name <> "Mapped :: Value -> Either Text " <> consumerType,
      "decode" <> name <> "Mapped = mapLeftText . parseEither parse" <> name <> "Mapped",
      "",
      "encode" <> name <> "Shape :: " <> shapeType <> " -> Value",
      emitShapeEncoder importPlan ctx graph declaration shape,
      "",
      "parse" <> name <> "Shape :: Value -> Parser " <> shapeType,
      emitShapeDecoder importPlan ctx graph declaration shape
    ]
  where
    name = (.name) declaration
    consumerType = renderReferenceOrDie importPlan (haskellTypeReference ((.haskell) declaration))
    shapeType = renderReferenceOrDie importPlan (qualifiedTypeReference (structuralShapeModule ctx name) (name <> "Shape"))
    binding = renderReferenceOrDie importPlan (qualifiedValueReference ((.binding) declaration))

emitShapeEncoder :: HaskellImportPlan -> Context -> TypeGraph -> StructuralDecl -> ResolvedMappedShape -> Text
emitShapeEncoder importPlan ctx graph declaration =
  foldMappedShape
    MappedShapeAlgebra
      { onRecord = \_ _ fields ->
          nl $
            ["encode" <> name <> "Shape shape =", "  object"]
              <> objectEntries
                [ tshow ((.key) field)
                    <> " .= "
                    <> encodeShapeExpr graph ((.valueType) field) ("shape." <> (.haskell) field)
                | field <- fields
                ],
        onEnum = \entries ->
          nl $
            ["encode" <> name <> "Shape = \\case"]
              <> ["  " <> shapeConstructor ((.ctor) entry) <> " -> String " <> tshow ((.tag) entry) | entry <- entries],
        onUnion = \encoding arms ->
          nl $
            ["encode" <> name <> "Shape = \\case"]
              <> concatMap (unionEncodeArm encoding) arms,
        onBare = \expression ->
          "encode" <> name <> "Shape value = " <> encodeShapeExpr graph expression "value",
        onRefined = \case
          Base16BytesV1 -> "encode" <> name <> "Shape = encodeBase16Bytes"
      }
  where
    name = (.name) declaration
    shapeModuleName = structuralShapeModule ctx name
    shapeConstructor constructor = renderReferenceOrDie importPlan (constructorReference shapeModuleName constructor)
    unionEncodeArm encoding arm =
      [ "  " <> shapeConstructor ((.ctor) arm) <> payloadPattern <> " ->",
        "    object"
      ]
        <> objectEntries
          ( [tshow ((.tagField) encoding) <> " .= (" <> tshow ((.tag) arm) <> " :: Text)"]
              <> [ tshow ((.contentsField) encoding) <> " .= " <> encodeShapeExpr graph payload "payload"
                 | payload <- maybeToListText ((.payload) arm)
                 ]
          )
      where
        payloadPattern = maybe "" (const " payload") ((.payload) arm)

emitShapeDecoder :: HaskellImportPlan -> Context -> TypeGraph -> StructuralDecl -> ResolvedMappedShape -> Text
emitShapeDecoder importPlan ctx graph declaration =
  foldMappedShape
    MappedShapeAlgebra
      { onRecord = \constructor unknownFields fields ->
          nl $
            [ "parse" <> name <> "Shape = withObject " <> tshow (name <> "Shape") <> " $ \\objectValue -> do"
            ]
              <> rejectLine "  " unknownFields (map (.key) fields) "objectValue"
              <> [ "  " <> shapeConstructor constructor,
                   "    <$> " <> T.intercalate "\n    <*> " (map (decodeRecordField importPlan ctx graph) fields)
                 ],
        onEnum = \entries ->
          nl $
            [ "parse" <> name <> "Shape = withText " <> tshow (name <> "Shape") <> " $ \\tag -> case tag of"
            ]
              <> ["  " <> tshow ((.tag) entry) <> " -> pure " <> shapeConstructor ((.ctor) entry) | entry <- entries]
              <> ["  unknownTag -> " <> renderUnknownFailure (name <> " wire value") "unknownTag" (map (.tag) entries)],
        onUnion = \encoding arms ->
          nl $
            [ "parse" <> name <> "Shape = withObject " <> tshow (name <> "Shape") <> " $ \\objectValue -> do",
              "  tag <- explicitParseField (withText " <> tshow (name <> " tag") <> " validate" <> name <> "Tag) objectValue " <> tshow ((.tagField) encoding),
              "  case tag of"
            ]
              <> concatMap (unionDecodeArm encoding) arms
              <> [ "    _ -> fail \"validated union tag was not handled\"",
                   "",
                   "validate" <> name <> "Tag :: Text -> Parser Text",
                   "validate" <> name <> "Tag tag",
                   "  | tag `elem` " <> renderTextList (map (.tag) arms) <> " = pure tag",
                   "  | otherwise = " <> renderUnknownFailure (name <> " union tag") "tag" (map (.tag) arms)
                 ],
        onBare = \expression ->
          "parse" <> name <> "Shape = " <> decodeShapeExpr graph expression,
        onRefined = \case
          Base16BytesV1 -> "parse" <> name <> "Shape = parseBase16Bytes"
      }
  where
    name = (.name) declaration
    shapeModuleName = structuralShapeModule ctx name
    shapeConstructor constructor = renderReferenceOrDie importPlan (constructorReference shapeModuleName constructor)
    rejectLine _ IgnoreUnknown _ _ = []
    rejectLine indent RejectUnknown allowed objectName =
      [indent <> "rejectUnknownFields " <> tshow name <> " " <> renderTextList allowed <> " " <> objectName]
    unionDecodeArm encoding arm =
      ["    " <> tshow ((.tag) arm) <> " -> do"]
        <> rejectLine "      " ((.unknownFields) encoding) allowed "objectValue"
        <> [ case (.payload) arm of
               Nothing -> "      pure " <> shapeConstructor ((.ctor) arm)
               Just payload ->
                 "      "
                   <> shapeConstructor ((.ctor) arm)
                   <> " <$> explicitParseField ("
                   <> decodeShapeExpr graph payload
                   <> ") objectValue "
                   <> tshow ((.contentsField) encoding)
           ]
      where
        allowed = (.tagField) encoding : [(.contentsField) encoding | (.payload) arm /= Nothing]

decodeRecordField :: HaskellImportPlan -> Context -> TypeGraph -> ResolvedWireField -> Text
decodeRecordField importPlan ctx graph field = case (.presence) field of
  PRequired ->
    "explicitParseField (" <> decoder <> ") objectValue " <> key
  POptional ->
    "parseOptionalField ("
      <> missing
      <> ") ("
      <> decoder
      <> ") objectValue "
      <> key
  where
    key = tshow ((.key) field)
    decoder = decodeShapeExpr graph ((.valueType) field)
    missing = case (.onMissing) field of
      Nothing -> "fail " <> tshow ("missing optional field without default: " <> (.key) field)
      Just onMissing -> "pure " <> renderMissingDefault importPlan ctx graph ((.valueType) field) onMissing

encodeShapeExpr :: TypeGraph -> ResolvedTypeExpr -> Text -> Text
encodeShapeExpr graph expression =
  renderMappedEncode graph StructuralShapeBoundary (mappedCodecPlanOrDie graph expression)

decodeShapeExpr :: TypeGraph -> ResolvedTypeExpr -> Text
decodeShapeExpr graph expression =
  renderMappedParse graph StructuralShapeBoundary (mappedCodecPlanOrDie graph expression)

mappedCodecPlanOrDie :: TypeGraph -> ResolvedTypeExpr -> MappedCodecPlan
mappedCodecPlanOrDie graph expression =
  either
    (error . ("validated mapped codec plan failed: " <>) . show)
    id
    (planMappedCodec graph expression)

renderMissingDefault :: HaskellImportPlan -> Context -> TypeGraph -> ResolvedTypeExpr -> OnMissing -> Text
renderMissingDefault importPlan ctx graph expression = \case
  OmNull -> "Nothing"
  OmText value -> tshow value
  OmInt value -> T.pack (show value)
  OmBool value -> if value then "True" else "False"
  OmEmptyList -> "[]"
  OmEmptyMap -> "Map.empty"
  OmCtor constructor -> case expression of
    RRef key -> case Map.lookup key ((.declarations) graph) of
      Just (ResolvedStructural declaration _) -> renderReferenceOrDie importPlan (constructorReference (structuralShapeModule ctx ((.name) declaration)) constructor)
      _ -> constructor
    RNominal leaf@NominalLeaf {kind = NominalEnumLeaf {}} -> case (.ownership) leaf of
      GeneratedLeaf ->
        renderReferenceOrDie
          importPlan
          (HaskellReference (generatedNominalModule ctx) constructor ConstructorNamespace RequireQualified)
      ConsumerLeaf binding ->
        "(nominalFromRepresentation "
          <> renderReferenceOrDie importPlan (qualifiedValueReference ((.binding) binding))
          <> " "
          <> renderReferenceOrDie importPlan (nominalRepresentationConstructorReference ctx (resolvedNominalFromLeaf leaf) constructor)
          <> ")"
    _ -> constructor

objectEntries :: [Text] -> [Text]
objectEntries entries =
  [lead index <> entry | (index, entry) <- zip [(0 :: Int) ..] entries]
    <> ["      ]"]
  where
    lead 0 = "      [ "
    lead _ = "      , "

renderTextList :: [Text] -> Text
renderTextList values = "[" <> T.intercalate ", " (map tshow values) <> "]"

-- | Emit a parser failure that names the rejected runtime value and the full,
-- deterministic wire set accepted at that point.
renderUnknownFailure :: Text -> Text -> [Text] -> Text
renderUnknownFailure label variable expected =
  "fail ("
    <> tshow ("unknown " <> label <> " ")
    <> " <> show "
    <> variable
    <> " <> "
    <> tshow ("; expected one of: " <> expectedText)
    <> ")"
  where
    expectedText = case expected of
      [] -> "<none>"
      values -> T.intercalate ", " values

renderUnknownEventTypeFailure :: Agg -> Text -> Text
renderUnknownEventTypeFailure aggregate variable =
  "fail ("
    <> tshow "unknown event type "
    <> " <> show "
    <> variable
    <> " <> "
    <> tshow "; expected one of: "
    <> " <> renderExpectedEventTypes "
    <> eventTypesName aggregate
    <> ")"

--------------------------------------------------------------------------------
-- Authoritative version-2 expressions and transducer
--------------------------------------------------------------------------------

hasVersion2Ownership :: Agg -> Bool
hasVersion2Ownership = transitionsHaveVersion2Ownership . (.transitions)

-- | Whether 'scaffoldAggregateForService' emits @Generated.BehaviorContract@
-- and the create-once @BehaviorHoles@ module for this aggregate. The service
-- facade uses the same predicate so it never imports an ungenerated module.
aggregateHasBehaviorContract :: Aggregate -> Bool
aggregateHasBehaviorContract = transitionsHaveVersion2Ownership . (.transitions)

transitionsHaveVersion2Ownership :: [Transition] -> Bool
transitionsHaveVersion2Ownership = any ((/= LegacyHoleImplementation) . (.implementation))

transitionEntries :: Agg -> [(Int, Transition)]
transitionEntries aggregate =
  [ ((.declarationIndex) entry, (.transition) entry)
  | entry <- transitionLayout ((.transitions) aggregate)
  ]

transitionStem :: Int -> Transition -> Text
transitionStem index transition =
  "transition"
    <> tshow' index
    <> pascal ((.source) transition)
    <> pascal ((.command) transition)

guardFunctionName :: Int -> Transition -> Text
guardFunctionName index transition = transitionStem index transition <> "Guard"

writeFunctionName :: Int -> Transition -> Name -> Text
writeFunctionName index transition registerName =
  transitionStem index transition <> "Write" <> pascal registerName

holeFunctionName :: Int -> Transition -> Text
holeFunctionName index transition = transitionStem index transition <> "Hole"

holeFoldVersionName :: Int -> Transition -> Text
holeFoldVersionName index transition = holeFunctionName index transition <> "FoldVersion"

outputFunctionName :: Int -> Transition -> Int -> Name -> Text
outputFunctionName transitionIndex transition emitIndex eventName =
  transitionStem transitionIndex transition
    <> "Output"
    <> tshow' emitIndex
    <> pascal eventName

-- | Legacy create-once output-hook names made obsolete by authoritative
-- version-2 @fields(Command)@ generation.  Scaffolding reports these names as
-- safe-to-remove candidates without parsing or modifying consumer Haskell.
obsoleteGeneratedOutputHooks :: Spec -> [(Name, Text)]
obsoleteGeneratedOutputHooks spec = obsoleteGeneratedOutputHooksWith (eventOutputMapping spec) spec

obsoleteGeneratedOutputHooksForService :: CheckedService -> [(Name, Text)]
obsoleteGeneratedOutputHooksForService service =
  obsoleteGeneratedOutputHooksWith
    (eventOutputMappingFromGraphResult (checkedTypeGraph service) spec)
    spec
  where
    spec = checkedSpec service

obsoleteGeneratedOutputHooksWith :: (Aggregate -> Transition -> Int -> Name -> Either EventOutputError EventOutputMapping) -> Spec -> [(Name, Text)]
obsoleteGeneratedOutputHooksWith outputMapping spec =
  [ ( (.name) aggregate,
      outputFunctionName transitionIndex transition emitIndex eventName
    )
  | aggregate <- [value | NAggregate value <- (.nodes) spec],
    entry <- transitionLayout ((.transitions) aggregate),
    let transitionIndex = (.declarationIndex) entry
        transition = (.transition) entry,
    (emitIndex, eventName) <- zip [1 ..] ((.emits) transition),
    Right GeneratedCommandIdentity {} <- [outputMapping aggregate transition emitIndex eventName]
  ]

commandForTransition :: Agg -> Transition -> ResolvedCtor
commandForTransition aggregate transition =
  fromMaybe
    (error ("validated aggregate command disappeared: " <> T.unpack ((.command) transition)))
    (find ((== (.command) transition) . (.name)) ((.commands) aggregate))

eventForName :: Agg -> Name -> ResolvedCtor
eventForName aggregate eventName =
  fromMaybe
    (error ("validated aggregate event disappeared: " <> T.unpack eventName))
    (find ((== eventName) . (.name)) ((.events) aggregate))

commandFieldsType :: Transition -> Text
commandFieldsType transition = "RegFieldsOf " <> (.command) transition <> "Data"

payloadProjectionType :: Agg -> Transition -> Text
payloadProjectionType aggregate transition =
  "B.PayloadProj "
    <> (.name) aggregate
    <> "Regs "
    <> (.name) aggregate
    <> "Command ("
    <> commandFieldsType transition
    <> ")"

data ResolvedGeneratedTransition = ResolvedGeneratedTransition
  { index :: !Int,
    source :: !Transition,
    guard :: !(Maybe TypedScalarExpr),
    writes :: ![(Name, TypedScalarExpr)]
  }
  deriving stock (Eq, Show)

data SilentOutcomeKind = RejectedOutcome | NoOpOutcome
  deriving stock (Eq, Show)

data ResolvedSilentOutcome = ResolvedSilentOutcome
  { layout :: !TransitionLayoutEntry,
    kind :: !SilentOutcomeKind,
    reason :: !TypedScalarExpr
  }
  deriving stock (Eq, Show)

-- Resolve each generated-owned transition exactly once. Import analysis,
-- projection planning, and Haskell emission all consume this inventory.
resolvedGeneratedTransitions :: Agg -> [ResolvedGeneratedTransition]
resolvedGeneratedTransitions aggregate =
  [ ResolvedGeneratedTransition
      { index = index,
        source = transition,
        guard = resolvedGuard index transition <$> (.guard) transition,
        writes =
          [ (registerName, resolvedWrite index transition registerName expression)
          | (registerName, expression) <- (.writes) transition
          ]
      }
  | (index, transition) <- transitionEntries aggregate,
    (.implementation) transition == GeneratedImplementation
  ]
  where
    environment transition = expressionEnvironmentWith ((.symbols) aggregate) ((.typeGraph) aggregate) ((.spec) aggregate) ((.aggregate) aggregate) transition
    resolvedGuard index transition expression =
      expressionOrDie (guardFunctionName index transition) (resolveGuardExpr (environment transition) expression)
    resolvedWrite index transition registerName expression =
      expressionOrDie (writeFunctionName index transition registerName) (resolveWriteExpr (environment transition) registerName expression)

resolvedGeneratedExpressions :: Agg -> [TypedScalarExpr]
resolvedGeneratedExpressions = generatedTransitionExpressions . resolvedGeneratedTransitions

generatedTransitionExpressions :: [ResolvedGeneratedTransition] -> [TypedScalarExpr]
generatedTransitionExpressions = concatMap transitionExpressions
  where
    transitionExpressions resolved =
      maybe [] pure ((.guard) resolved)
        <> map snd ((.writes) resolved)

resolvedSilentOutcomes :: Agg -> [ResolvedSilentOutcome]
resolvedSilentOutcomes aggregate =
  [ ResolvedSilentOutcome
      { layout = entry,
        kind = kind,
        reason = resolveReason entry expected expression
      }
  | entry <- transitionLayout ((.transitions) aggregate),
    let transition = (.transition) entry,
    (.mode) transition == TmLive,
    (kind, expected, expression) <- outcomeReason transition
  ]
  where
    outcomeReason transition = case ((.domainOutcomeTypes) aggregate, (.outcome) transition) of
      (Just outcomeTypes, Just (OutcomeRejected expression _)) ->
        [(RejectedOutcome, (.rejectionType) outcomeTypes, expression)]
      (Just outcomeTypes, Just (OutcomeNoOp expression _)) ->
        [(NoOpOutcome, (.noOpType) outcomeTypes, expression)]
      _ -> []
    resolveReason entry expected expression =
      let transition = (.transition) entry
          owner = transitionStem ((.declarationIndex) entry) transition <> "OutcomeReason"
          environment = expressionEnvironmentWith ((.symbols) aggregate) ((.typeGraph) aggregate) ((.spec) aggregate) ((.aggregate) aggregate) transition
       in expressionOrDie owner (resolveScalarExpr environment (ExpectScalarType expected) expression)

resolvedOutcomeExpressions :: Agg -> [TypedScalarExpr]
resolvedOutcomeExpressions = map (.reason) . resolvedSilentOutcomes

-- | Guard expressions only.
--
-- A guard renders its operands as @K.Index … SomeType@ annotations and so needs
-- each operand type in scope. A write renders @B.slot \@"x" =: d.x@, whose type
-- is inferred — importing its source type adds an unused import, which is an
-- error under the generated-output @-Werror@. Literals name their type in either
-- position and are collected separately.
generatedTransitionGuards :: [ResolvedGeneratedTransition] -> [TypedScalarExpr]
generatedTransitionGuards = concatMap (maybe [] pure . (.guard))

-- | Every literal node in an expression tree.
typedExpressionLiterals :: TypedScalarExpr -> [TypedScalarExpr]
typedExpressionLiterals expression = own <> concatMap typedExpressionLiterals (typedExpressionChildren expression)
  where
    own = case (.node) expression of
      TypedLiteral {} -> [expression]
      _ -> []

-- | Types named by literal construction anywhere in an expression.
typedExpressionLiteralTypes :: TypedScalarExpr -> [ResolvedAggregateType]
typedExpressionLiteralTypes expression = own <> concatMap typedExpressionLiteralTypes (typedExpressionChildren expression)
  where
    own = case (.node) expression of
      TypedLiteral {} -> [(.valueType) expression]
      _ -> []

anyTypedExpression :: (TypedScalarExpr -> Bool) -> TypedScalarExpr -> Bool
anyTypedExpression predicate expression =
  predicate expression || any (anyTypedExpression predicate) (typedExpressionChildren expression)

typedExpressionChildren :: TypedScalarExpr -> [TypedScalarExpr]
typedExpressionChildren expression = case (.node) expression of
  TypedMappedLift _ _ child -> [child]
  TypedMappedInitial {} -> []
  TypedLiteral {} -> []
  TypedRoot {} -> []
  TypedProject {} -> []
  TypedAdd _ left right -> [left, right]
  TypedSubtract _ left right -> [left, right]
  TypedMultiply _ left right -> [left, right]
  TypedEqual left right -> [left, right]
  TypedNotEqual left right -> [left, right]
  TypedCompare _ left right -> [left, right]
  TypedAnd left right -> [left, right]
  TypedOr left right -> [left, right]

structuralEnumLiteral :: TypedScalarExpr -> Bool
structuralEnumLiteral expression = case (expression.valueType, expression.node) of
  (AggregateStructuralEnum {}, TypedLiteral ScalarEnumValue {}) -> True
  _ -> False

-- | Consumer nominal literals rendered through 'renderKeikiLiteral', which
-- needs the binding, the representation constructors and, for IDs, KindID. A
-- literal that is a direct comparison operand lowers to its canonical key text
-- instead; planning those names for it leaves them unused, which the
-- generated-output @-Werror@ rejects.
typedConsumerLiteralNominals :: TypedScalarExpr -> [ResolvedNominalType]
typedConsumerLiteralNominals expression = case (.node) expression of
  TypedEqual left right -> concatMap operand [left, right]
  TypedNotEqual left right -> concatMap operand [left, right]
  TypedCompare _ left right -> concatMap operand [left, right]
  _ -> own <> concatMap typedConsumerLiteralNominals (typedExpressionChildren expression)
  where
    operand child = case (.node) child of
      TypedLiteral {} -> []
      _ -> typedConsumerLiteralNominals child
    own = case ((.valueType) expression, (.node) expression) of
      (AggregateNominal nominal, TypedLiteral ScalarEnumValue {})
        | ConsumerNominal {} <- (.ownership) nominal -> [nominal]
      (AggregateNominal nominal, TypedLiteral ScalarIdValue {})
        | ConsumerNominal {} <- (.ownership) nominal -> [nominal]
      _ -> []

-- | Generated nominal literals rendered through 'renderKeikiLiteral', which
-- for an enforced ID calls @parse\<Name\>@. A literal that is a direct
-- comparison operand lowers to its wire text instead and names no parser, so
-- counting it imports @parse\<Name\>@ unused (BUG-17).
typedParsedLiteralNominals :: TypedScalarExpr -> [ResolvedNominalType]
typedParsedLiteralNominals expression = case (.node) expression of
  TypedEqual left right -> concatMap operand [left, right]
  TypedNotEqual left right -> concatMap operand [left, right]
  TypedCompare _ left right -> concatMap operand [left, right]
  _ -> own <> concatMap typedParsedLiteralNominals (typedExpressionChildren expression)
  where
    operand child = case ((.valueType) child, (.node) child) of
      (AggregateNominal _, TypedLiteral {}) -> []
      _ -> typedParsedLiteralNominals child
    own = case ((.valueType) expression, (.node) expression) of
      (AggregateNominal nominal, TypedLiteral {})
        | GeneratedNominal <- (.ownership) nominal -> [nominal]
      _ -> []

-- | Whether an alias reads a command field. Only those aliases are annotated
-- with @RegFieldsOf \<Command\>Data@; a register-rooted alias names the
-- register file instead (BUG-17).
commandRootedProjection :: ProjectionAliasTarget -> Bool
commandRootedProjection = \case
  StructuralProjectionAlias ScalarCommandRoot {} _ -> True
  NominalProjectionAlias _ ScalarCommandRoot {} -> True
  _ -> False

typedGeneratedNominals :: TypedScalarExpr -> [ResolvedNominalType]
typedGeneratedNominals expression = own <> concatMap typedGeneratedNominals (typedExpressionChildren expression)
  where
    own = case (.valueType) expression of
      AggregateNominal nominal
        | GeneratedNominal <- (.ownership) nominal -> [nominal]
      _ -> []

expressionOrDie :: Text -> Either (NonEmpty ExpressionDiagnostic) TypedScalarExpr -> TypedScalarExpr
expressionOrDie owner = either (error . (("validated expression disappeared for " <> T.unpack owner <> ": ") <>) . show) id

data ProjectionAliasTarget
  = StructuralProjectionAlias !ScalarRootProvenance !ResolvedScalarProjection
  | NominalProjectionAlias !ResolvedNominalType !ScalarRootProvenance
  deriving stock (Eq, Show)

data ProjectionAlias = ProjectionAlias
  { target :: !ProjectionAliasTarget,
    name :: !Text
  }
  deriving stock (Eq, Show)

projectionAliasesForTransition :: ResolvedGeneratedTransition -> [ProjectionAlias]
projectionAliasesForTransition resolved = allocateAliases targets
  where
    expressions =
      maybe [] pure ((.guard) resolved)
        <> map snd ((.writes) resolved)
    targets = nub (concatMap projectionAliasTargets expressions)

projectionAliasTargets :: TypedScalarExpr -> [ProjectionAliasTarget]
projectionAliasTargets expression = own <> comparisonTargets <> concatMap projectionAliasTargets children
  where
    children = typedExpressionChildren expression
    own = case (.node) expression of
      TypedProject provenance projection -> [StructuralProjectionAlias provenance projection]
      _ -> []
    comparisonTargets = case (.node) expression of
      TypedEqual left right -> mapMaybe nominalTarget [left, right]
      TypedNotEqual left right -> mapMaybe nominalTarget [left, right]
      _ -> []
    nominalTarget operand = case ((.valueType) operand, (.node) operand) of
      (AggregateStructuralEnum evidence, TypedRoot provenance) -> Just (StructuralProjectionAlias provenance (ResolvedScalarProjection evidence.key "" [] Nothing))
      (AggregateNominal nominal, TypedRoot provenance)
        | nominalComparisonProjection nominal -> Just (NominalProjectionAlias nominal provenance)
      _ -> Nothing

allocateAliases :: [ProjectionAliasTarget] -> [ProjectionAlias]
allocateAliases = snd . foldl allocate (Map.empty, [])
  where
    allocate (counts, aliases) target =
      let base = projectionAliasBase target
          occurrence = Map.findWithDefault 0 base counts + 1
          alias = if occurrence == 1 then base else base <> tshow' occurrence
       in (Map.insert base occurrence counts, aliases <> [ProjectionAlias target alias])

projectionAliasBase :: ProjectionAliasTarget -> Text
projectionAliasBase target = prefix <> pascal rootName <> pathSuffix
  where
    provenance = case target of
      StructuralProjectionAlias value _ -> value
      NominalProjectionAlias _ value -> value
    (prefix, rootName) = case provenance of
      ScalarRegisterRoot name _ -> ("register", name)
      ScalarCommandRoot name _ -> ("command", name)
    pathSuffix = case target of
      NominalProjectionAlias {} -> ""
      StructuralProjectionAlias _ projection ->
        T.concat
          [ normaliseAliasPart (unescapePointer segment)
          | segment <- filter (not . T.null) (T.splitOn "/" ((.pointer) projection))
          ]

normaliseAliasPart :: Text -> Text
normaliseAliasPart value = case filter (not . T.null) (T.split (not . isAlphaNum) value) of
  [] -> "Field"
  pieces -> T.concat (map pascal pieces)

unescapePointer :: Text -> Text
unescapePointer = T.replace "~0" "~" . T.replace "~1" "/"

projectionAliasFor :: [ProjectionAlias] -> ProjectionAliasTarget -> Text
projectionAliasFor aliases target =
  maybe
    (error ("resolved projection alias disappeared: " <> show target))
    (.name)
    (find ((== target) . (.target)) aliases)

data RenderAssociativity = RenderLeft | RenderRight | RenderNonAssociative
  deriving stock (Eq, Show)

data RenderOperandSide = RenderLeftOperand | RenderRightOperand
  deriving stock (Eq, Show)

data RenderedKeikiExpr = RenderedKeikiExpr
  { text :: !Text,
    precedence :: !Int
  }
  deriving stock (Eq, Show)

renderedAtom :: Text -> RenderedKeikiExpr
renderedAtom value = RenderedKeikiExpr value 10

renderedInfix :: Int -> RenderAssociativity -> Text -> RenderedKeikiExpr -> RenderedKeikiExpr -> RenderedKeikiExpr
renderedInfix precedence associativity operator left right =
  RenderedKeikiExpr
    ( renderInfixChild precedence associativity RenderLeftOperand left
        <> " "
        <> operator
        <> " "
        <> renderInfixChild precedence associativity RenderRightOperand right
    )
    precedence

renderInfixChild :: Int -> RenderAssociativity -> RenderOperandSide -> RenderedKeikiExpr -> Text
renderInfixChild parentPrecedence associativity side child
  | (.precedence) child > parentPrecedence = (.text) child
  | (.precedence) child < parentPrecedence = parenthesized
  | otherwise = case associativity of
      RenderLeft
        | side == RenderLeftOperand -> (.text) child
      RenderRight
        | side == RenderRightOperand -> (.text) child
      _ -> parenthesized
  where
    parenthesized = "(" <> (.text) child <> ")"

renderKeikiPredicate :: HaskellImportPlan -> [ProjectionAlias] -> Agg -> Transition -> TypedScalarExpr -> Text
renderKeikiPredicate importPlan aliases aggregate transition =
  (.text) . renderPredicate
  where
    renderPredicate expression = case (.node) expression of
      TypedEqual left right -> comparison ".==" left right
      TypedNotEqual left right -> comparison "./=" left right
      TypedCompare operator left right -> comparison (renderComparisonOperator operator) left right
      TypedAnd left right -> boolean 3 RenderRight ".&&" left right
      TypedOr left right -> boolean 2 RenderRight ".||" left right
      _ ->
        renderedInfix
          4
          RenderNonAssociative
          ".=="
          (renderKeikiTerm importPlan aliases aggregate transition expression)
          (renderedAtom "K.lit True")
    comparison operator left right =
      renderedInfix
        4
        RenderNonAssociative
        operator
        (renderComparisonTerm importPlan aliases aggregate transition left)
        (renderComparisonTerm importPlan aliases aggregate transition right)
    boolean precedence associativity operator left right =
      renderedInfix precedence associativity operator (renderPredicate left) (renderPredicate right)

renderComparisonOperator :: CmpOp -> Text
renderComparisonOperator = \case
  OpEq -> ".=="
  OpNeq -> "./="
  OpLt -> ".<"
  OpLe -> ".<="
  OpGt -> ".>"
  OpGe -> ".>="

renderComparisonTerm :: HaskellImportPlan -> [ProjectionAlias] -> Agg -> Transition -> TypedScalarExpr -> RenderedKeikiExpr
renderComparisonTerm importPlan aliases aggregate transition expression = case ((.valueType) expression, (.node) expression) of
  (AggregateStructuralEnum evidence, TypedRoot provenance) ->
    renderedAtom (projectionAliasFor aliases (StructuralProjectionAlias provenance (ResolvedScalarProjection evidence.key "" [] Nothing)))
  (AggregateStructuralEnum evidence, TypedLiteral (ScalarEnumValue _ constructor)) ->
    renderedAtom ("K.lit (" <> tshow (fromMaybe (error "checked structural enum constructor disappeared") (lookup constructor (NE.toList evidence.constructors))) <> " :: Text)")
  (AggregateNominal nominal, TypedRoot provenance)
    | nominalComparisonProjection nominal ->
        renderedAtom (projectionAliasFor aliases (NominalProjectionAlias nominal provenance))
  (AggregateNominal nominal, TypedLiteral (ScalarEnumValue _ constructor)) ->
    renderedAtom ("K.lit (" <> tshow (enumWireFor nominal constructor) <> " :: Text)")
  (AggregateNominal _, TypedLiteral (ScalarIdValue _ value)) ->
    renderedAtom ("K.lit (" <> tshow value <> " :: Text)")
  _ -> renderKeikiTerm importPlan aliases aggregate transition expression

nominalComparisonProjection :: ResolvedNominalType -> Bool
nominalComparisonProjection nominal = case (.representation) nominal of
  IdRepresentation {} -> True
  EnumRepresentation {} -> True
  ScalarRepresentation {} -> case (.ownership) nominal of
    ConsumerNominal {} -> True
    GeneratedNominal -> False

enumWireFor :: ResolvedNominalType -> Name -> Text
enumWireFor nominal constructor = case (.representation) nominal of
  EnumRepresentation constructors -> fromMaybe (error "validated enum literal lost its wire spelling") (lookup constructor (NE.toList constructors))
  _ -> error "validated enum literal lost its enum representation"

renderNominalProjectionTerm :: HaskellImportPlan -> Agg -> Transition -> ResolvedNominalType -> ScalarRootProvenance -> Text
renderNominalProjectionTerm importPlan aggregate transition nominal provenance = case provenance of
  ScalarRegisterRoot registerName ownerType ->
    "K.regProj "
      <> projectionQualifier
      <> "."
      <> witness
      <> " (#"
      <> registerName
      <> " :: K.Index "
      <> (.name) aggregate
      <> "Regs "
      <> renderDomainType importPlan aggregate ownerType
      <> ")"
  ScalarCommandRoot name ownerType ->
    "K.inpProj "
      <> projectionQualifier
      <> "."
      <> witness
      <> " inCtor"
      <> (.command) transition
      <> " (#"
      <> commandFieldSelector aggregate ((.command) transition) name
      <> " :: K.Index ("
      <> commandFieldsType transition
      <> ") "
      <> renderDomainType importPlan aggregate ownerType
      <> ")"
  where
    projectionQualifier = case (.ownership) nominal of
      GeneratedNominal -> "GeneratedNominals"
      ConsumerNominal {} -> "NominalProjections"
    witness = case (.representation) nominal of
      ScalarRepresentation {} -> lowerFirst ((.name) nominal) <> "Witness"
      IdRepresentation {} -> nominalEqualityWitnessName nominal
      EnumRepresentation {} -> nominalEqualityWitnessName nominal

renderKeikiTerm :: HaskellImportPlan -> [ProjectionAlias] -> Agg -> Transition -> TypedScalarExpr -> RenderedKeikiExpr
renderKeikiTerm importPlan aliases aggregate transition expression = case (.node) expression of
  TypedMappedLift _ lift child -> renderedAtom ("K.TApp1 " <> renderReferenceOrDie importPlan (qualifiedValueReference lift.function) <> " (" <> (.text) (renderKeikiTerm importPlan aliases aggregate transition child) <> ")")
  TypedMappedInitial _ value -> renderedAtom ("K.opaqueLit " <> renderReferenceOrDie importPlan (qualifiedValueReference value))
  TypedLiteral value -> renderedAtom (renderKeikiLiteral importPlan aggregate ((.valueType) expression) value)
  TypedRoot (ScalarRegisterRoot registerName _) -> renderedAtom ("B.reg @" <> tshow registerName)
  TypedRoot (ScalarCommandRoot name _) ->
    renderedAtom ("d." <> commandFieldSelector aggregate ((.command) transition) name)
  TypedProject provenance projection ->
    renderedAtom (projectionAliasFor aliases (StructuralProjectionAlias provenance projection))
  TypedAdd _ left right -> arithmetic 6 ".+" left right
  TypedSubtract _ left right -> arithmetic 6 ".-" left right
  TypedMultiply _ left right -> arithmetic 7 ".*" left right
  TypedEqual {} -> impossiblePredicate
  TypedNotEqual {} -> impossiblePredicate
  TypedCompare {} -> impossiblePredicate
  TypedAnd {} -> impossiblePredicate
  TypedOr {} -> impossiblePredicate
  where
    arithmetic precedence operator left right =
      renderedInfix
        precedence
        RenderLeft
        operator
        (renderKeikiTerm importPlan aliases aggregate transition left)
        (renderKeikiTerm importPlan aliases aggregate transition right)
    impossiblePredicate = error "predicate-valued Boolean expressions cannot be lowered as register terms"

renderOutcomeReasonEvaluation :: HaskellImportPlan -> Agg -> Transition -> TypedScalarExpr -> Text
renderOutcomeReasonEvaluation importPlan aggregate transition expression =
  evaluator
    <> " ("
    <> (.text) rendered
    <> ") registers command"
  where
    (evaluator, rendered) = case (.node) expression of
      TypedEqual {} -> ("K.evalPred", renderOutcomePredicate importPlan aggregate transition expression)
      TypedNotEqual {} -> ("K.evalPred", renderOutcomePredicate importPlan aggregate transition expression)
      TypedCompare {} -> ("K.evalPred", renderOutcomePredicate importPlan aggregate transition expression)
      TypedAnd {} -> ("K.evalPred", renderOutcomePredicate importPlan aggregate transition expression)
      TypedOr {} -> ("K.evalPred", renderOutcomePredicate importPlan aggregate transition expression)
      _ -> ("K.evalTerm", renderOutcomeKeikiTerm importPlan aggregate transition expression)

renderOutcomePredicate :: HaskellImportPlan -> Agg -> Transition -> TypedScalarExpr -> RenderedKeikiExpr
renderOutcomePredicate importPlan aggregate transition = renderPredicate
  where
    renderPredicate expression = case (.node) expression of
      TypedEqual left right -> comparison ".==" left right
      TypedNotEqual left right -> comparison "./=" left right
      TypedCompare operator left right -> comparison (renderComparisonOperator operator) left right
      TypedAnd left right -> boolean 3 RenderRight ".&&" left right
      TypedOr left right -> boolean 2 RenderRight ".||" left right
      _ ->
        renderedInfix
          4
          RenderNonAssociative
          ".=="
          (renderOutcomeKeikiTerm importPlan aggregate transition expression)
          (renderedAtom "K.lit True")
    comparison operator left right =
      renderedInfix
        4
        RenderNonAssociative
        operator
        (renderOutcomeComparisonTerm importPlan aggregate transition left)
        (renderOutcomeComparisonTerm importPlan aggregate transition right)
    boolean precedence associativity operator left right =
      renderedInfix precedence associativity operator (renderPredicate left) (renderPredicate right)

renderOutcomeComparisonTerm :: HaskellImportPlan -> Agg -> Transition -> TypedScalarExpr -> RenderedKeikiExpr
renderOutcomeComparisonTerm importPlan aggregate transition expression = case ((.valueType) expression, (.node) expression) of
  (AggregateNominal nominal, TypedRoot provenance)
    | nominalComparisonProjection nominal ->
        renderedAtom (renderNominalProjectionTerm importPlan aggregate transition nominal provenance)
  (AggregateNominal nominal, TypedLiteral (ScalarEnumValue _ constructor)) ->
    renderedAtom ("K.lit (" <> tshow (enumWireFor nominal constructor) <> " :: Text)")
  (AggregateNominal _, TypedLiteral (ScalarIdValue _ value)) ->
    renderedAtom ("K.lit (" <> tshow value <> " :: Text)")
  _ -> renderOutcomeKeikiTerm importPlan aggregate transition expression

renderOutcomeKeikiTerm :: HaskellImportPlan -> Agg -> Transition -> TypedScalarExpr -> RenderedKeikiExpr
renderOutcomeKeikiTerm importPlan aggregate transition expression = case (.node) expression of
  TypedMappedLift {} -> error "write-only mapped construction in outcome"
  TypedMappedInitial _ value -> renderedAtom ("K.opaqueLit " <> renderReferenceOrDie importPlan (qualifiedValueReference value))
  TypedLiteral value -> renderedAtom (renderKeikiLiteral importPlan aggregate ((.valueType) expression) value)
  TypedRoot (ScalarRegisterRoot registerName _) -> renderedAtom ("B.reg @" <> tshow registerName)
  TypedRoot (ScalarCommandRoot name ownerType) ->
    renderedAtom
      ( "K.inpCtor inCtor"
          <> (.command) transition
          <> " (#"
          <> commandFieldSelector aggregate ((.command) transition) name
          <> " :: K.Index ("
          <> commandFieldsType transition
          <> ") "
          <> renderDomainType importPlan aggregate ownerType
          <> ")"
      )
  TypedProject provenance projection ->
    renderedAtom (renderStructuralProjectionTerm importPlan aggregate transition provenance projection)
  TypedAdd _ left right -> arithmetic 6 ".+" left right
  TypedSubtract _ left right -> arithmetic 6 ".-" left right
  TypedMultiply _ left right -> arithmetic 7 ".*" left right
  TypedEqual {} -> impossiblePredicate
  TypedNotEqual {} -> impossiblePredicate
  TypedCompare {} -> impossiblePredicate
  TypedAnd {} -> impossiblePredicate
  TypedOr {} -> impossiblePredicate
  where
    arithmetic precedence operator left right =
      renderedInfix
        precedence
        RenderLeft
        operator
        (renderOutcomeKeikiTerm importPlan aggregate transition left)
        (renderOutcomeKeikiTerm importPlan aggregate transition right)
    impossiblePredicate = error "predicate-valued Boolean outcome cannot be lowered as a Keiki term"

renderStructuralProjectionTerm :: HaskellImportPlan -> Agg -> Transition -> ScalarRootProvenance -> ResolvedScalarProjection -> Text
renderStructuralProjectionTerm importPlan aggregate transition provenance projection = case provenance of
  ScalarRegisterRoot registerName ownerType ->
    "K.regProj StructuralProjections."
      <> witness
      <> " (#"
      <> registerName
      <> " :: K.Index "
      <> (.name) aggregate
      <> "Regs "
      <> renderDomainType importPlan aggregate ownerType
      <> ")"
  ScalarCommandRoot name ownerType ->
    "K.inpProj StructuralProjections."
      <> witness
      <> " inCtor"
      <> (.command) transition
      <> " (#"
      <> commandFieldSelector aggregate ((.command) transition) name
      <> " :: K.Index ("
      <> commandFieldsType transition
      <> ") "
      <> renderDomainType importPlan aggregate ownerType
      <> ")"
  where
    witness =
      fromMaybe
        (error ("resolved structural projection witness disappeared: " <> show projection))
        ((.typeGraph) aggregate >>= \graph -> projectionWitnessName graph ((.owner) projection) ((.pointer) projection))

renderKeikiLiteral :: HaskellImportPlan -> Agg -> ResolvedAggregateType -> ScalarValue -> Text
renderKeikiLiteral importPlan aggregate scalarType = \case
  ScalarTextValue value -> "K.lit (" <> tshow value <> " :: Text)"
  ScalarIntValue value -> "K.lit (" <> tshow' value <> " :: Int)"
  ScalarIntegerValue value -> "K.lit (" <> T.pack (show value) <> " :: Integer)"
  ScalarNaturalValue value -> "K.lit (" <> T.pack (show value) <> " :: Natural)"
  ScalarBoolValue value -> "K.lit " <> if value then "True" else "False"
  ScalarTimeValue value -> "K.lit " <> renderRegisterInitial (InitialTime value)
  ScalarEnumValue _typeName constructor -> case scalarType of
    AggregateStructuralEnum evidence ->
      "K.opaqueLit (case K.checkFieldProjectionKey StructuralProjections." <> fromMaybe (error "checked root enum witness disappeared") (aggregate.typeGraph >>= \graph -> projectionWitnessName graph evidence.key "") <> " " <> tshow (fromMaybe (error "checked constructor disappeared") (lookup constructor (NE.toList evidence.constructors))) <> " of Right owner -> owner; Left problem -> error (show problem))"
    AggregateNominal nominal -> case (.ownership) nominal of
      GeneratedNominal -> "K.lit " <> constructor
      ConsumerNominal binding ->
        "K.lit (nominalFromRepresentation "
          <> renderReferenceOrDie importPlan (qualifiedValueReference ((.binding) binding))
          <> " "
          <> renderReferenceOrDie importPlan (nominalRepresentationConstructorReference ((.context) aggregate) nominal constructor)
          <> ")"
    _ -> error "validated enum literal lost its nominal type"
  ScalarIdValue typeName value -> case scalarType of
    AggregateNominal nominal -> case (.ownership) nominal of
      GeneratedNominal -> case idDomainContractFor ((.languageContract) aggregate) =<< idPrefixOf nominal of
        Nothing -> "K.lit (" <> typeName <> " " <> tshow value <> ")"
        Just _ ->
          "K.lit (case parse"
            <> typeName
            <> " "
            <> tshow value
            <> " of Right parsed -> parsed; Left _ -> error \"validated ID literal failed to parse\")"
      ConsumerNominal binding -> case (.representation) nominal of
        IdRepresentation prefix _ ->
          "K.lit (nominalFromRepresentation "
            <> renderReferenceOrDie importPlan (qualifiedValueReference ((.binding) binding))
            <> " (case KindID.parseText @"
            <> tshow prefix
            <> " "
            <> tshow value
            <> " of Right parsed -> parsed; Left _ -> error \"validated ID literal failed to parse\"))"
        _ -> error "validated ID literal lost its ID representation"
    _ -> error "validated ID literal lost its nominal type"
  where
    idPrefixOf nominal = case (.representation) nominal of
      IdRepresentation prefix _ -> Just prefix
      _ -> Nothing

generatedIdSampleHaskell :: Agg -> ResolvedNominalType -> Maybe Text
generatedIdSampleHaskell aggregate nominal = do
  (prefix, admission) <- case (.representation) nominal of
    IdRepresentation value selectedAdmission -> Just (value, selectedAdmission)
    _ -> Nothing
  contract <- idDomainContractForAdmission ((.languageContract) aggregate) admission prefix
  let name = (.name) nominal
      sample = idDomainSampleText contract
  pure
    ( "(case parse"
        <> name
        <> " "
        <> tshow sample
        <> " of Right parsed -> parsed; Left _ -> error \"generated valid ID sample failed to parse\")"
    )

emitGeneratedTransducer :: Agg -> Text
emitGeneratedTransducer aggregate =
  nl $
    renderGeneratedLanguagePragmas
      ( [ExtBlockArguments, ExtQualifiedDo]
          <> [ExtOverloadedLabels | not (null projectionAliases)]
          <> [ExtOverloadedRecordDot | transducerUsesRecordDot aggregate]
      )
      ++ [ generatedBanner,
           "module " <> (.genPrefix) aggregate <> ".Transducer",
           "  ( " <> lowerFirst ((.name) aggregate) <> "Transducer",
           "  , " <> lowerFirst ((.name) aggregate) <> "FoldFingerprint",
           "  , BehaviorOwnership (..)",
           "  , " <> lowerFirst ((.name) aggregate) <> "PredicateVerifications",
           "  ) where",
           "",
           "import " <> (.genPrefix) aggregate <> ".Domain",
           "import Data.Text (Text)"
         ]
      ++ ["import Data.Time.Calendar (fromGregorian)" | expressionUsesTimeLiteral]
      ++ ["import Data.Time.Clock (UTCTime (..), picosecondsToDiffTime)" | expressionUsesTimeLiteral]
      ++ ["import Numeric.Natural (Natural)" | expressionUsesNaturalLiteral]
      ++ generatedNominalTypeImportsWithParsers
        (aggregateCheckedService aggregate)
        ((.context) aggregate)
        generatedImportedNominals
        generatedLiteralNominals
      ++ structuralProjectionImport
      ++ generatedNominalProjectionImport
      ++ consumerNominalProjectionImport
      ++ consumerImports
      ++ ["import Data.KindID qualified as KindID" | expressionUsesConsumerIdLiteral]
      ++ ["import Keiro.Codec.Nominal (nominalFromRepresentation)" | expressionUsesConsumerNominalLiteral]
      ++ [ "import Keiki.Builder qualified as B",
           "import Keiki.Core (" <> T.intercalate ", " keikiCoreImports <> ")",
           "import Keiki.Core qualified as K",
           "import Keiki.Symbolic qualified as S"
         ]
      ++ ["import " <> (.holePrefix) aggregate <> ".Holes qualified as Holes" | transducerUsesHoles aggregate]
      ++ ["import Data.Text qualified as T" | anyHoleOwned aggregate]
      ++ ["import Keiki.Builder ((=:))" | any (not . null . (.writes) . snd) (transitionEntries aggregate)]
      ++ ["import Keiki.Generics (RegFieldsOf)" | any commandRootedProjection projectionTargets]
      ++ ["import Keiro.Snapshot.Codec (FoldVersion (..))" | anyHoleOwned aggregate]
      ++ [ "",
           lowerFirst ((.name) aggregate) <> "Transducer",
           "  :: SymTransducer",
           "       (HsPred " <> (.name) aggregate <> "Regs " <> (.name) aggregate <> "Command)",
           "       " <> (.name) aggregate <> "Regs",
           "       " <> (.vertexType) aggregate,
           "       " <> (.name) aggregate <> "Command",
           "       " <> (.name) aggregate <> "Event",
           lowerFirst ((.name) aggregate) <> "Transducer =",
           "  B.buildTransducer " <> initialVertex aggregate <> " initial" <> (.name) aggregate <> "Regs isTerminal do",
           nl (concatMap (generatedFromBlock importPlan aggregate resolvedTransitions) (groupTransitionEntriesBySource aggregate)),
           " where",
           "  isTerminal = \\case",
           nl ["    " <> vertexCtor aggregate ((.name) state) <> " -> True" | state <- (.states) aggregate, (.terminal) state],
           "    _ -> False",
           "",
           lowerFirst ((.name) aggregate) <> "FoldFingerprint :: Text",
           lowerFirst ((.name) aggregate) <> "FoldFingerprint = " <> foldFingerprintExpression aggregate,
           "",
           "data BehaviorOwnership = GeneratedOwned | HoleOwned",
           "  deriving stock (Eq, Show)",
           "",
           "-- Every checked transition predicate is audited through Keiki's conservative",
           "-- symbolic verifier. Opaque Hole terms remain explicitly unverified.",
           lowerFirst ((.name) aggregate) <> "PredicateVerifications :: IO [(Text, BehaviorOwnership, S.PredicateVerification)]",
           lowerFirst ((.name) aggregate) <> "PredicateVerifications = sequence",
           nl (renderVerificationList aggregate),
           " where",
           "  verifyTransition label owner source edgeIndex =",
           "    case drop edgeIndex (K.edgesOut " <> lowerFirst ((.name) aggregate) <> "Transducer source) of",
           "      K.Edge predicate _ _ _ _ : _ -> (\\result -> (label, owner, result)) <$> S.verifyPredicate predicate",
           "      [] -> pure (label, owner, S.UnverifiedSolverFailure \"generated transition edge missing\")"
         ]
  where
    resolvedTransitions = resolvedGeneratedTransitions aggregate
    resolvedExpressions = generatedTransitionExpressions resolvedTransitions
    projectionAliases = concatMap projectionAliasesForTransition resolvedTransitions
    projectionTargets = map (.target) projectionAliases
    structuralProjectionImport =
      [ "import " <> structuralProjectionModule ((.context) aggregate) <> " qualified as StructuralProjections"
      | any isStructuralProjection projectionTargets || any (anyTypedExpression structuralEnumLiteral) resolvedExpressions
      ]
    generatedNominalProjectionImport =
      [ "import " <> generatedNominalModule ((.context) aggregate) <> " qualified as GeneratedNominals"
      | any isGeneratedNominalProjection projectionTargets
      ]
    consumerNominalProjectionImport =
      [ "import " <> nominalProjectionModule ((.context) aggregate) <> " qualified as NominalProjections"
      | any isConsumerNominalProjection projectionTargets
      ]
    consumerImports =
      T.lines (renderPlannedImports importPlan)
    expressionImportTypes =
      nub
        ( concatMap typedExpressionImportTypes (generatedTransitionGuards resolvedTransitions)
            <> concatMap typedExpressionLiteralTypes resolvedExpressions
        )
    consumerLiteralNominals = nub [nominal | expression <- resolvedExpressions, nominal <- typedConsumerLiteralNominals expression]
    importPlan = transducerImportPlan aggregate expressionImportTypes consumerLiteralNominals (concatMap typedWriteValueReferences resolvedExpressions)
    -- Only a parsed literal names `parse<Id>`; see 'typedParsedLiteralNominals'.
    generatedLiteralNominals =
      stableNominals (concatMap typedParsedLiteralNominals resolvedExpressions)
    generatedProjectedNominals =
      stableNominals
        [ nominal
        | ProjectionAlias {target = NominalProjectionAlias nominal _} <- projectionAliases,
          GeneratedNominal <- [(.ownership) nominal]
        ]
    generatedImportedNominals =
      stableNominals (generatedLiteralNominals <> generatedProjectedNominals)
    expressionUsesTimeLiteral = any (anyTypedExpression isTimeLiteral) resolvedExpressions
    expressionUsesNaturalLiteral = any (anyTypedExpression isNaturalLiteral) resolvedExpressions
    expressionUsesConsumerNominalLiteral = not (null consumerLiteralNominals)
    expressionUsesConsumerIdLiteral = any (isIdRepresentation . (.representation)) consumerLiteralNominals
    usedOperators = nub (concatMap generatedTransitionOperators resolvedTransitions)
    keikiCoreImports = ["HsPred", "SymTransducer"] <> ["(" <> operator <> ")" | operator <- expressionOperatorOrder, operator `elem` usedOperators]
    isTimeLiteral expression = case (.node) expression of
      TypedLiteral ScalarTimeValue {} -> True
      _ -> False
    isNaturalLiteral expression = case (.node) expression of
      TypedLiteral ScalarNaturalValue {} -> True
      _ -> False
    isIdRepresentation IdRepresentation {} = True
    isIdRepresentation _ = False

transducerUsesRecordDot :: Agg -> Bool
transducerUsesRecordDot aggregate =
  any expressionUsesCommandRoot (resolvedGeneratedExpressions aggregate)
    || any generatedOutputUsesCommandField generatedOutputs
  where
    generatedOutputs =
      [ outputMappingFor aggregate transitionIndex emitIndex
      | (transitionIndex, transition) <- transitionEntries aggregate,
        (.implementation) transition == GeneratedImplementation,
        emitIndex <- [1 .. length ((.emits) transition)]
      ]
    generatedOutputUsesCommandField (GeneratedCommandIdentity _ fields) = not (null fields)
    generatedOutputUsesCommandField HandOwnedEventOutput {} = False
    expressionUsesCommandRoot = anyTypedExpression isCommandRoot
    isCommandRoot expression = case (.node) expression of
      TypedRoot ScalarCommandRoot {} -> True
      _ -> False

transducerImportPlan :: Agg -> [ResolvedAggregateType] -> [ResolvedNominalType] -> [HaskellReference] -> HaskellImportPlan
transducerImportPlan aggregate importedTypes literalNominals writeReferences =
  planImportsOrDie
    ((.genPrefix) aggregate <> ".Transducer")
    (Set.fromList [(.name) aggregate <> "Regs", (.name) aggregate <> "Command", (.name) aggregate <> "Event"])
    ( Set.fromList writeReferences
        <> Set.unions
          [ aggregateSourceReferences (aggregateConsumerHaskellSource ((.symbols) aggregate) resolvedType)
          | resolvedType <- importedTypes
          ]
        <> Set.fromList
          [ reference
          | nominal <- literalNominals,
            ConsumerNominal binding <- [(.ownership) nominal],
            reference <-
              qualifiedValueReference ((.binding) binding)
                : case (.representation) nominal of
                  EnumRepresentation constructors ->
                    [ nominalRepresentationConstructorReference ((.context) aggregate) nominal constructor
                    | (constructor, _) <- NE.toList constructors
                    ]
                  _ -> []
          ]
    )

typedWriteValueReferences :: TypedScalarExpr -> [HaskellReference]
typedWriteValueReferences expression = own <> concatMap typedWriteValueReferences (typedExpressionChildren expression)
  where
    own = case (.node) expression of
      TypedMappedLift _ lift _ -> [qualifiedValueReference lift.function]
      TypedMappedInitial _ value -> [qualifiedValueReference value]
      _ -> []

typedExpressionImportTypes :: TypedScalarExpr -> [ResolvedAggregateType]
typedExpressionImportTypes expression = own <> concatMap typedExpressionImportTypes (typedExpressionChildren expression)
  where
    own = case (.node) expression of
      TypedLiteral {} -> [(.valueType) expression]
      TypedRoot provenance -> [scalarRootType provenance]
      TypedProject provenance _ -> [scalarRootType provenance]
      _ -> []

scalarRootType :: ScalarRootProvenance -> ResolvedAggregateType
scalarRootType = \case
  ScalarRegisterRoot _ resolvedType -> resolvedType
  ScalarCommandRoot _ resolvedType -> resolvedType

isStructuralProjection :: ProjectionAliasTarget -> Bool
isStructuralProjection StructuralProjectionAlias {} = True
isStructuralProjection NominalProjectionAlias {} = False

isGeneratedNominalProjection :: ProjectionAliasTarget -> Bool
isGeneratedNominalProjection (NominalProjectionAlias nominal _) = (.ownership) nominal == GeneratedNominal
isGeneratedNominalProjection StructuralProjectionAlias {} = False

isConsumerNominalProjection :: ProjectionAliasTarget -> Bool
isConsumerNominalProjection (NominalProjectionAlias nominal _) = case (.ownership) nominal of
  ConsumerNominal {} -> True
  GeneratedNominal -> False
isConsumerNominalProjection StructuralProjectionAlias {} = False

expressionOperatorOrder :: [Text]
expressionOperatorOrder = [".*", ".+", ".-", ".==", "./=", ".<", ".<=", ".>", ".>=", ".&&", ".||"]

generatedTransitionOperators :: ResolvedGeneratedTransition -> [Text]
generatedTransitionOperators resolved =
  maybe [] expressionPredicateOperators ((.guard) resolved)
    <> concatMap (expressionTermOperators . snd) ((.writes) resolved)

outcomeExpressionOperators :: TypedScalarExpr -> [Text]
outcomeExpressionOperators expression = case (.node) expression of
  TypedEqual {} -> expressionPredicateOperators expression
  TypedNotEqual {} -> expressionPredicateOperators expression
  TypedCompare {} -> expressionPredicateOperators expression
  TypedAnd {} -> expressionPredicateOperators expression
  TypedOr {} -> expressionPredicateOperators expression
  _ -> expressionTermOperators expression

expressionPredicateOperators :: TypedScalarExpr -> [Text]
expressionPredicateOperators expression = case (.node) expression of
  TypedEqual left right -> ".==" : expressionTermOperators left <> expressionTermOperators right
  TypedNotEqual left right -> "./=" : expressionTermOperators left <> expressionTermOperators right
  TypedCompare operator left right -> renderComparisonOperator operator : expressionTermOperators left <> expressionTermOperators right
  TypedAnd left right -> ".&&" : expressionPredicateOperators left <> expressionPredicateOperators right
  TypedOr left right -> ".||" : expressionPredicateOperators left <> expressionPredicateOperators right
  _ -> ".==" : expressionTermOperators expression

expressionTermOperators :: TypedScalarExpr -> [Text]
expressionTermOperators expression = case (.node) expression of
  TypedAdd _ left right -> ".+" : expressionTermOperators left <> expressionTermOperators right
  TypedSubtract _ left right -> ".-" : expressionTermOperators left <> expressionTermOperators right
  TypedMultiply _ left right -> ".*" : expressionTermOperators left <> expressionTermOperators right
  _ -> concatMap expressionTermOperators (typedExpressionChildren expression)

anyHoleOwned :: Agg -> Bool
anyHoleOwned = any ((== HoleImplementation) . (.implementation)) . (.transitions)

transducerUsesHoles :: Agg -> Bool
transducerUsesHoles aggregate =
  anyHoleOwned aggregate
    || any isHandOwned (Map.elems ((.outputMappings) aggregate))
  where
    isHandOwned HandOwnedEventOutput {} = True
    isHandOwned GeneratedCommandIdentity {} = False

renderVerificationList :: Agg -> [Text]
renderVerificationList aggregate =
  [ (if listIndex == (0 :: Int) then "  [ " else "  , ")
      <> "verifyTransition "
      <> tshow (transitionStem transitionIndex transition)
      <> " "
      <> ownership
      <> " "
      <> vertexCtor aggregate source
      <> " "
      <> tshow' edgeIndex
  | (listIndex, (source, edgeIndex, transitionIndex, transition)) <- zip [0 ..] entries,
    let ownership = case (.implementation) transition of
          GeneratedImplementation -> "GeneratedOwned"
          HoleImplementation -> "HoleOwned"
          LegacyHoleImplementation -> error "legacy transition reached version-2 verification generation"
  ]
    <> ["  ]"]
  where
    entries =
      [ (source, edgeIndex, transitionIndex, transition)
      | (source, transitions) <- groupTransitionLayoutBySource (transitionLayout ((.transitions) aggregate)),
        entry <- transitions,
        let edgeIndex = (.outgoingIndex) entry
            transitionIndex = (.declarationIndex) entry
            transition = (.transition) entry
      ]

foldFingerprintExpression :: Agg -> Text
foldFingerprintExpression aggregate = case holeVersions of
  [] -> tshow ((.foldFingerprint) aggregate)
  _ ->
    "T.intercalate \"|\" ("
      <> tshow ((.foldFingerprint) aggregate)
      <> " : [foldToken "
      <> T.intercalate ", foldToken " holeVersions
      <> "] ) where foldToken (FoldVersion token) = T.pack (show (T.length token)) <> \":\" <> token"
  where
    holeVersions =
      [ "Holes." <> holeFoldVersionName index transition
      | (index, transition) <- transitionEntries aggregate,
        (.implementation) transition == HoleImplementation
      ]

groupTransitionEntriesBySource :: Agg -> [(Text, [(Int, Transition)])]
groupTransitionEntriesBySource aggregate =
  [ ( source,
      [((.declarationIndex) entry, (.transition) entry) | entry <- entries]
    )
  | (source, entries) <- groupTransitionLayoutBySource (transitionLayout ((.transitions) aggregate))
  ]

generatedFromBlock :: HaskellImportPlan -> Agg -> [ResolvedGeneratedTransition] -> (Text, [(Int, Transition)]) -> [Text]
generatedFromBlock importPlan aggregate resolvedTransitions (source, transitions) =
  ["    B.from " <> vertexCtor aggregate source <> " do"]
    ++ concatMap (uncurry (generatedOnCmdBlock importPlan aggregate resolvedTransitions)) transitions

generatedOnCmdBlock :: HaskellImportPlan -> Agg -> [ResolvedGeneratedTransition] -> Int -> Transition -> [Text]
generatedOnCmdBlock importPlan aggregate resolvedTransitions index transition =
  ["      B.onCmd inCtor" <> (.command) transition <> " $ \\" <> payloadBinder <> " -> B.do"]
    ++ projectionBindingLines
    ++ ["        B.replayOnly" | (.mode) transition == TmReplayOnly]
    ++ generatedBehavior
    ++ outputLines
    ++ ["        B.noEmit" | null ((.emits) transition)]
    ++ ["        B.goto " <> vertexCtor aggregate ((.goto) transition)]
  where
    generatedBehavior = case (.implementation) transition of
      GeneratedImplementation ->
        maybe [] (renderGuardLines importPlan aliases aggregate transition) ((.guard) resolved)
          ++ [ "        B.slot @" <> tshow registerName <> " =: " <> renderAssignmentOperand (renderKeikiTerm importPlan aliases aggregate transition expression)
             | (registerName, expression) <- (.writes) resolved
             ]
      HoleImplementation -> ["        Holes." <> holeFunctionName index transition <> " d"]
      LegacyHoleImplementation -> error "legacy transition reached version-2 transducer generation"
    resolved =
      fromMaybe
        (error ("resolved generated transition disappeared: " <> show index))
        (find ((== index) . (.index)) resolvedTransitions)
    aliases
      | (.implementation) transition == GeneratedImplementation = projectionAliasesForTransition resolved
      | otherwise = []
    projectionBindingLines = case aliases of
      [] -> []
      firstAlias : remainingAliases ->
        ["        let " <> renderProjectionAliasBinding importPlan aggregate transition firstAlias]
          <> ["            " <> renderProjectionAliasBinding importPlan aggregate transition alias | alias <- remainingAliases]
    outputLines =
      concat
        [ generatedOutputLines aggregate index transition emitIndex eventName
        | (emitIndex, eventName) <- zip [1 ..] ((.emits) transition)
        ]
    payloadBinder
      | payloadIsUsed = "d"
      | otherwise = "_d"
    payloadIsUsed = case (.implementation) transition of
      GeneratedImplementation
        | any isConstruction (map snd resolved.writes) ->
            any (anyTypedExpression usesCommand) (maybe [] pure resolved.guard <> map snd resolved.writes)
              || any outputUsesPayload (zip [1 ..] transition.emits)
        | otherwise ->
            any readsPayloadBinder (maybe [] pure ((.guard) resolved) <> map snd ((.writes) resolved))
              || any outputUsesPayload (zip [1 ..] ((.emits) transition))
      HoleImplementation -> True
      LegacyHoleImplementation -> True
    isConstruction expression = case expression.node of
      TypedMappedInitial {} -> True
      TypedMappedLift {} -> True
      _ -> False
    usesCommand expression = case expression.node of
      TypedRoot ScalarCommandRoot {} -> True
      TypedProject ScalarCommandRoot {} _ -> True
      _ -> False
    outputUsesPayload (emitIndex, _) = case outputMappingFor aggregate index emitIndex of
      GeneratedCommandIdentity _ fields -> not (null fields)
      HandOwnedEventOutput {} -> True

-- | Whether a guard or write renders a direct read of the command payload
-- binder (@d.field@). This follows 'renderKeikiPredicate' and
-- 'renderKeikiTerm': a command field is read through the binder unless it is
-- a comparison operand that lowers to a projection alias, and a projected
-- field always goes through an alias. A guard or write that reads only
-- registers leaves the binder unused (BUG-19).
readsPayloadBinder :: TypedScalarExpr -> Bool
readsPayloadBinder expression = case (.node) expression of
  TypedEqual left right -> any operand [left, right]
  TypedNotEqual left right -> any operand [left, right]
  TypedCompare _ left right -> any operand [left, right]
  TypedRoot ScalarCommandRoot {} -> True
  _ -> any readsPayloadBinder (typedExpressionChildren expression)
  where
    operand child = case ((.valueType) child, (.node) child) of
      (AggregateStructuralEnum {}, TypedRoot {}) -> False
      (AggregateNominal nominal, TypedRoot {})
        | nominalComparisonProjection nominal -> False
      _ -> readsPayloadBinder child

renderProjectionAliasBinding :: HaskellImportPlan -> Agg -> Transition -> ProjectionAlias -> Text
renderProjectionAliasBinding importPlan aggregate transition alias =
  (.name) alias <> " = " <> case (.target) alias of
    StructuralProjectionAlias provenance projection -> renderStructuralProjectionTerm importPlan aggregate transition provenance projection
    NominalProjectionAlias nominal provenance -> renderNominalProjectionTerm importPlan aggregate transition nominal provenance

renderGuardLines :: HaskellImportPlan -> [ProjectionAlias] -> Agg -> Transition -> TypedScalarExpr -> [Text]
renderGuardLines importPlan aliases aggregate transition expression =
  ["        B.requireGuard $"]
    <> ["          " <> line | line <- T.lines readable]
  where
    readable =
      T.replace " .|| " "\n.|| "
        . T.replace " .&& " "\n.&& "
        $ renderKeikiPredicate importPlan aliases aggregate transition expression

renderAssignmentOperand :: RenderedKeikiExpr -> Text
renderAssignmentOperand expression
  | (.precedence) expression <= 6 = "(" <> (.text) expression <> ")"
  | otherwise = (.text) expression

generatedOutputLines :: Agg -> Int -> Transition -> Int -> Name -> [Text]
generatedOutputLines aggregate transitionIndex transition emitIndex eventName =
  case outputMappingFor aggregate transitionIndex emitIndex of
    GeneratedCommandIdentity sourceCommand fields -> case fields of
      [] -> ["        B.emit wire" <> eventName <> " B.oNil"]
      _ ->
        [ "        B.emit wire" <> eventName <> " (" <> eventName <> "TermFields"
        ]
          <> [ lead fieldIndex
                 <> resolvedSelector sourceCommand field
                 <> " = d."
                 <> resolvedSelector sourceCommand field
             | (fieldIndex, field) <- zip [0 :: Int ..] fields
             ]
          <> ["          })"]
    HandOwnedEventOutput {} ->
      [ "        B.emit wire"
          <> eventName
          <> " (Holes."
          <> outputFunctionName transitionIndex transition emitIndex eventName
          <> " d)"
      ]
  where
    lead 0 = "          { "
    lead _ = "          , "
    resolvedSelector sourceCommand copiedField =
      commandFieldSelector aggregate sourceCommand ((.outputSelector) copiedField)

commandFieldSelector :: Agg -> Name -> Name -> Text
commandFieldSelector aggregate commandName dslFieldName =
  case [ (.selector) identity
       | command <- (.commands) aggregate,
         (.name) command == commandName,
         (identity, _) <- (.fields) command,
         (.dslName) identity == dslFieldName
       ] of
    selector : _ -> selector
    [] -> error "validated generated command-field selector was not found"

outputMappingFor :: Agg -> Int -> Int -> EventOutputMapping
outputMappingFor aggregate transitionIndex emitIndex =
  fromMaybe
    (error ("missing checked event-output mapping for transition " <> show transitionIndex <> ", emit " <> show emitIndex))
    (Map.lookup (transitionIndex, emitIndex) ((.outputMappings) aggregate))

--------------------------------------------------------------------------------
-- EventStream module
--------------------------------------------------------------------------------

emitEventStream :: Agg -> Text
emitEventStream a =
  nl $
    renderGeneratedLanguagePragmas [ExtOverloadedLabels | outcomeUsesLabels]
      ++ [ generatedBanner,
           "module " <> (.genPrefix) a <> ".EventStream",
           "  ( " <> lowerFirst ((.name) a) <> "Category",
           "  , " <> lowerFirst ((.name) a) <> "CommandCategory",
           "  , " <> lowerFirst ((.name) a) <> "EventStream",
           "  , " <> lowerFirst ((.name) a) <> "EventStreamDef",
           "  , " <> (.name) a <> "EventStream",
           "  , " <> (.name) a <> "EventStreamDef"
         ]
      ++ ["  , " <> lowerFirst ((.name) a) <> "SnapshotFixture" | hasSnapshot a]
      ++ ["  , " <> lowerFirst ((.name) a) <> "DomainCommandHandler" | outcomeEnabled]
      ++ [ "  ) where",
           "",
           "import " <> (.genPrefix) a <> ".Domain",
           "import " <> (.genPrefix) a <> ".Codec (" <> lowerFirst ((.name) a) <> "Codec)",
           transducerImport a
         ]
      ++ generatedOutcomeNominalImports
      ++ structuralProjectionImports
      ++ generatedNominalProjectionImports
      ++ consumerNominalProjectionImports
      ++ consumerImports
      ++ ["import Data.KindID qualified as KindID" | outcomeUsesConsumerIdLiteral]
      ++ ["import Keiro.Codec.Nominal (nominalFromRepresentation)" | outcomeUsesConsumerNominalLiteral]
      ++ ["import Keiki.Builder qualified as B" | outcomeUsesRegisterRoot]
      ++ [keikiCoreImport]
      ++ ["import Keiki.Core qualified as K" | outcomeEnabled]
      ++ ["import Keiki.Generics (RegFieldsOf)" | outcomeUsesCommandRoot]
      ++ ["import Keiro.Command (DomainCommandHandler (..), SilentCommandContext (..), SilentDomainDecision (..))" | outcomeEnabled]
      ++ [ "import Keiro.EventStream (EventStream (..), SnapshotPolicy (..))",
           "import Keiro.EventStream.Validate (ValidatedEventStream, mkEventStreamOrThrow)"
         ]
      ++ ["import Data.Text (Text)" | hasSnapshot a || outcomeUsesText]
      ++ ["import Data.Time.Calendar (fromGregorian)" | outcomeUsesTimeLiteral]
      ++ ["import Data.Time.Clock (UTCTime (..), picosecondsToDiffTime)" | outcomeUsesTimeLiteral]
      ++ ["import Data.Time.Clock (UTCTime)" | outcomeUsesTimeType && not outcomeUsesTimeLiteral]
      ++ ["import Numeric.Natural (Natural)" | outcomeUsesNaturalType]
      ++ ["import Keiro.Snapshot.Codec (defaultStateCodec, withFoldFingerprint)" | hasSnapshot a]
      ++ [ "import Keiro.Stream qualified as Stream",
           "",
           "-- The validated aggregate stream category (hole-kind 5: referenced, never retyped).",
           "-- Entity streams are '<category>-<id>' via Keiro.Stream.entityStream.",
           "-- categoryUnsafe is safe here because this generated literal passed the DSL category proof.",
           lowerFirst ((.name) a) <> "Category :: Stream.StreamCategory " <> (.name) a <> "EventStreamDef",
           lowerFirst ((.name) a) <> "Category = Stream.categoryUnsafe " <> tshow categoryName,
           "",
           "-- The same category text, typed for command envelopes such as PMCommand.",
           lowerFirst ((.name) a) <> "CommandCategory :: Stream.StreamCategory " <> (.name) a <> "Command",
           lowerFirst ((.name) a) <> "CommandCategory = Stream.categoryUnsafe " <> tshow categoryName,
           "",
           "type " <> (.name) a <> "EventStreamDef =",
           "  EventStream (HsPred " <> (.name) a <> "Regs " <> (.name) a <> "Command) " <> (.name) a <> "Regs " <> (.vertexType) a <> " " <> (.name) a <> "Command " <> (.name) a <> "Event",
           "",
           "type " <> (.name) a <> "EventStream =",
           "  ValidatedEventStream (HsPred " <> (.name) a <> "Regs " <> (.name) a <> "Command) " <> (.name) a <> "Regs " <> (.vertexType) a <> " " <> (.name) a <> "Command " <> (.name) a <> "Event",
           "",
           lowerFirst ((.name) a) <> "EventStreamDef :: " <> (.name) a <> "EventStreamDef",
           lowerFirst ((.name) a) <> "EventStreamDef =",
           "  EventStream",
           "    { transducer = " <> lowerFirst ((.name) a) <> "Transducer,",
           "      initialState = " <> initialVertex a <> ",",
           "      initialRegisters = initial" <> (.name) a <> "Regs,",
           "      eventCodec = " <> lowerFirst ((.name) a) <> "Codec,",
           "      resolveStreamName = Stream.streamName,",
           "      snapshotPolicy = " <> snapshotPolicyExpr a <> ","
         ]
      ++ stateCodecFieldLines a
      ++ [ "    }",
           ""
         ]
      ++ snapshotFixtureLines a
      ++ [ lowerFirst ((.name) a) <> "EventStream :: " <> (.name) a <> "EventStream",
           lowerFirst ((.name) a) <> "EventStream =",
           "  mkEventStreamOrThrow " <> tshow ((.name) a) <> " " <> lowerFirst ((.name) a) <> "EventStreamDef"
         ]
      ++ outcomeHandlerLines importPlan a silentOutcomes
  where
    categoryName = aggregateStreamCategory ((.name) a)
    outcomeEnabled = isJust ((.domainOutcomeTypes) a)
    silentOutcomes = resolvedSilentOutcomes a
    outcomeExpressions = map (.reason) silentOutcomes
    outcomeResultTypes = case (.domainOutcomeTypes) a of
      Nothing -> []
      Just outcomeTypes -> [(.rejectionType) outcomeTypes, (.noOpType) outcomeTypes]
    outcomeImportTypes =
      nub
        ( outcomeResultTypes
            <> concatMap typedExpressionImportTypes outcomeExpressions
            <> concatMap typedExpressionLiteralTypes outcomeExpressions
        )
    consumerLiteralNominals = nub [nominal | expression <- outcomeExpressions, nominal <- typedConsumerLiteralNominals expression]
    importPlan = eventStreamImportPlan a outcomeImportTypes consumerLiteralNominals
    consumerImports = T.lines (renderPlannedImports importPlan)
    generatedOutcomeNominals =
      stableNominals
        ( generatedNominalsInTypes outcomeResultTypes
            <> [nominal | expression <- outcomeExpressions, nominal <- typedGeneratedNominals expression]
        )
    generatedLiteralNominals =
      stableNominals (concatMap typedParsedLiteralNominals outcomeExpressions)
    generatedOutcomeNominalImports =
      generatedNominalTypeImportsWithParsers
        (aggregateCheckedService a)
        ((.context) a)
        generatedOutcomeNominals
        generatedLiteralNominals
    projectionTargets = nub (concatMap projectionAliasTargets outcomeExpressions)
    structuralProjectionImports =
      [ "import " <> structuralProjectionModule ((.context) a) <> " qualified as StructuralProjections"
      | any isStructuralProjection projectionTargets || any (anyTypedExpression structuralEnumLiteral) outcomeExpressions
      ]
    generatedNominalProjectionImports =
      [ "import " <> generatedNominalModule ((.context) a) <> " qualified as GeneratedNominals"
      | any isGeneratedNominalProjection projectionTargets
      ]
    consumerNominalProjectionImports =
      [ "import " <> nominalProjectionModule ((.context) a) <> " qualified as NominalProjections"
      | any isConsumerNominalProjection projectionTargets
      ]
    outcomeUsesRegisterRoot = any (anyTypedExpression usesRegisterRoot) outcomeExpressions
    outcomeUsesCommandRoot = any (anyTypedExpression usesCommandRoot) outcomeExpressions
    outcomeUsesLabels = outcomeUsesCommandRoot || not (null projectionTargets)
    outcomeUsesText =
      AggregateText `elem` outcomeImportTypes
        || any (anyTypedExpression isTextLiteral) outcomeExpressions
        || any isNominalProjection projectionTargets
    outcomeUsesTimeLiteral = any (anyTypedExpression isTimeLiteral) outcomeExpressions
    outcomeUsesTimeType = AggregateTime `elem` outcomeImportTypes
    outcomeUsesNaturalType = AggregateNatural `elem` outcomeImportTypes
    outcomeUsesConsumerNominalLiteral = not (null consumerLiteralNominals)
    outcomeUsesConsumerIdLiteral = any (isIdRepresentation . (.representation)) consumerLiteralNominals
    usedOperators = nub (concatMap outcomeExpressionOperators outcomeExpressions)
    keikiCoreImport
      | not outcomeEnabled = "import Keiki.Core (HsPred)"
      | otherwise =
          "import Keiki.Core (EdgeRef (..), HsPred"
            <> T.concat [", (" <> operator <> ")" | operator <- expressionOperatorOrder, operator `elem` usedOperators]
            <> ")"
    usesRegisterRoot expression = case (.node) expression of
      TypedRoot ScalarRegisterRoot {} -> True
      TypedProject provenance _ -> case provenance of
        ScalarRegisterRoot {} -> True
        ScalarCommandRoot {} -> False
      _ -> False
    usesCommandRoot expression = case (.node) expression of
      TypedRoot ScalarCommandRoot {} -> True
      TypedProject provenance _ -> case provenance of
        ScalarCommandRoot {} -> True
        ScalarRegisterRoot {} -> False
      _ -> False
    isTextLiteral expression = case (.node) expression of
      TypedLiteral ScalarTextValue {} -> True
      _ -> False
    isTimeLiteral expression = case (.node) expression of
      TypedLiteral ScalarTimeValue {} -> True
      _ -> False
    isNominalProjection NominalProjectionAlias {} = True
    isNominalProjection StructuralProjectionAlias {} = False
    isIdRepresentation IdRepresentation {} = True
    isIdRepresentation _ = False

outcomeHandlerLines :: HaskellImportPlan -> Agg -> [ResolvedSilentOutcome] -> [Text]
outcomeHandlerLines importPlan aggregate silentOutcomes = case (.domainOutcomeTypes) aggregate of
  Nothing -> []
  Just outcomeTypes ->
    [ "",
      handlerName,
      "  :: DomainCommandHandler",
      "       (HsPred " <> (.name) aggregate <> "Regs " <> (.name) aggregate <> "Command)",
      "       " <> (.name) aggregate <> "Regs",
      "       " <> (.vertexType) aggregate,
      "       " <> (.name) aggregate <> "Command",
      "       " <> (.name) aggregate <> "Event",
      "       " <> renderDomainType importPlan aggregate ((.rejectionType) outcomeTypes),
      "       " <> renderDomainType importPlan aggregate ((.noOpType) outcomeTypes),
      handlerName <> " =",
      "  DomainCommandHandler " <> lowerFirst ((.name) aggregate) <> "EventStream " <> classifierName,
      "",
      classifierName,
      "  :: SilentCommandContext " <> (.name) aggregate <> "Regs " <> (.vertexType) aggregate <> " " <> (.name) aggregate <> "Command",
      "  -> SilentDomainDecision",
      "       " <> renderDomainType importPlan aggregate ((.rejectionType) outcomeTypes),
      "       " <> renderDomainType importPlan aggregate ((.noOpType) outcomeTypes),
      classifierName <> " (SilentCommandContext _ registers command (EdgeRef edgeSource edgeIndex)) =",
      "  case edgeSource of"
    ]
      ++ concatMap renderSourceGroup sourceGroups
      ++ ["    _ -> outcomeInvariant edgeSource edgeIndex" | any ((`notElem` coveredSources) . (.name)) ((.states) aggregate)]
      ++ [ " where",
           "  outcomeInvariant source index =",
           "    error ("
             <> tshow ("generated domain outcome invariant failed for aggregate " <> (.name) aggregate <> " edge ")
             <> " <> show source <> \"#\" <> show index)"
         ]
  where
    handlerName = lowerFirst ((.name) aggregate) <> "DomainCommandHandler"
    classifierName = lowerFirst ((.name) aggregate) <> "SilentDecision"
    coveredSources = nub (map ((.source) . (.transition) . (.layout)) silentOutcomes)
    sourceGroups =
      [ (source, filter ((== source) . (.source) . (.transition) . (.layout)) silentOutcomes)
      | source <- coveredSources
      ]
    renderSourceGroup (source, outcomes) =
      [ "    " <> vertexCtor aggregate source <> " ->",
        "      case edgeIndex of"
      ]
        ++ map renderArm outcomes
        ++ ["        _ -> outcomeInvariant edgeSource edgeIndex"]
    renderArm outcome =
      let entry = (.layout) outcome
          transition = (.transition) entry
          constructor = case (.kind) outcome of
            RejectedOutcome -> "SilentRejected"
            NoOpOutcome -> "SilentNoOp"
       in "        "
            <> tshow' ((.outgoingIndex) entry)
            <> " -> "
            <> constructor
            <> " ("
            <> renderOutcomeReasonEvaluation importPlan aggregate transition ((.reason) outcome)
            <> ")"

eventStreamImportPlan :: Agg -> [ResolvedAggregateType] -> [ResolvedNominalType] -> HaskellImportPlan
eventStreamImportPlan aggregate importedTypes literalNominals =
  planImportsOrDie
    ((.genPrefix) aggregate <> ".EventStream")
    localDeclarations
    ( Set.unions
        [ aggregateSourceReferences (aggregateConsumerHaskellSource ((.symbols) aggregate) resolvedType)
        | resolvedType <- importedTypes
        ]
        <> Set.fromList
          [ reference
          | nominal <- literalNominals,
            ConsumerNominal binding <- [(.ownership) nominal],
            reference <-
              qualifiedValueReference ((.binding) binding)
                : case (.representation) nominal of
                  EnumRepresentation constructors ->
                    [ nominalRepresentationConstructorReference ((.context) aggregate) nominal constructor
                    | (constructor, _) <- NE.toList constructors
                    ]
                  _ -> []
          ]
    )
  where
    localDeclarations =
      Set.fromList
        ( [ (.vertexType) aggregate,
            (.name) aggregate <> "Command",
            (.name) aggregate <> "Event",
            (.name) aggregate <> "Regs",
            (.name) aggregate <> "EventStream",
            (.name) aggregate <> "EventStreamDef"
          ]
            <> map (.name) ((.generatedNominals) aggregate)
            <> [ (.name) nominal
               | resolvedType <- importedTypes,
                 AggregateNominal nominal <- [resolvedType],
                 GeneratedNominal <- [(.ownership) nominal]
               ]
        )

snapshotPolicyExpr :: Agg -> Text
snapshotPolicyExpr aggregate = case (.snapshot) aggregate of
  Nothing -> "Never"
  Just snapshot -> case (.policy) snapshot of
    SnapEvery interval -> "Every " <> tshow' interval
    SnapOnTerminal -> "OnTerminal"

stateCodecExpr :: Agg -> Text
stateCodecExpr aggregate = case (.snapshot) aggregate of
  Nothing -> "Nothing"
  Just snapshot ->
    "Just (withFoldFingerprint "
      <> foldFingerprintValue aggregate
      <> " (defaultStateCodec "
      <> tshow' ((.codecVersion) snapshot)
      <> "))"

transducerImport :: Agg -> Text
transducerImport aggregate
  | hasVersion2Ownership aggregate =
      "import "
        <> (.genPrefix) aggregate
        <> ".Transducer ("
        <> (if hasSnapshot aggregate then lowerFirst ((.name) aggregate) <> "FoldFingerprint, " else "")
        <> lowerFirst ((.name) aggregate)
        <> "Transducer)"
  | otherwise =
      "import "
        <> (.holePrefix) aggregate
        <> ".Holes ("
        <> lowerFirst ((.name) aggregate)
        <> "Transducer)"

foldFingerprintValue :: Agg -> Text
foldFingerprintValue aggregate
  | hasVersion2Ownership aggregate = lowerFirst ((.name) aggregate) <> "FoldFingerprint"
  | otherwise = tshow ((.foldFingerprint) aggregate)

stateCodecFieldLines :: Agg -> [Text]
stateCodecFieldLines aggregate = case (.snapshot) aggregate of
  Nothing -> ["      stateCodec = Nothing"]
  Just _
    | hasVersion2Ownership aggregate ->
        [ "      -- The snapshot discriminator composes: the spec's state-codec version (bump it",
          "      -- in the spec's `state-codec version=` clause), keiki's register and",
          "      -- control-state shape hashes, and this fold fingerprint derived from the",
          "      -- spec's transition surface (guards, writes, emits, states, register",
          "      -- initials, referenced rules). Spec-visible fold changes invalidate old",
          "      -- snapshots automatically. Version-2 Hole-owned transitions additionally",
          "      -- compose their explicit hand-owned FoldVersion tokens here; bump the",
          "      -- corresponding token whenever that Hole behavior changes.",
          "      stateCodec = " <> stateCodecExpr aggregate
        ]
    | otherwise ->
        [ "      -- The snapshot discriminator composes: the spec's state-codec version (bump it",
          "      -- in the spec's `state-codec version=` clause), keiki's register and",
          "      -- control-state shape hashes, and this fold fingerprint derived from the",
          "      -- spec's transition surface (guards, writes, emits, states, register",
          "      -- initials, referenced rules). Spec-visible fold changes invalidate old",
          "      -- snapshots automatically. Fold changes made ONLY in the hand-owned Holes",
          "      -- module are invisible here: bump `state-codec version=` manually or old",
          "      -- snapshots will be served stale.",
          "      stateCodec = " <> stateCodecExpr aggregate
        ]

snapshotFixtureLines :: Agg -> [Text]
snapshotFixtureLines aggregate = case (.snapshot) aggregate of
  Nothing -> []
  Just snapshot ->
    [ lowerFirst ((.name) aggregate) <> "SnapshotFixture :: (Int, Text)",
      lowerFirst ((.name) aggregate) <> "SnapshotFixture = (" <> tshow' ((.codecVersion) snapshot) <> ", " <> tshow ((.shapeHash) snapshot) <> ")",
      ""
    ]

--------------------------------------------------------------------------------
-- Projection module
--------------------------------------------------------------------------------

emitProjection :: Agg -> Text
emitProjection a = case (.projection) a of
  Nothing ->
    nl
      ( renderGeneratedLanguagePragmas []
          <> [ generatedBanner,
               "module " <> (.genPrefix) a <> ".Projection () where",
               "",
               "-- No projection declarations are present; this module keeps the generated manifest inventory total."
             ]
      )
  Just p ->
    nl
      [ generatedBanner,
        "module " <> (.genPrefix) a <> ".Projection",
        "  ( " <> lowerFirst ((.table) p) <> "Projection",
        "  , " <> lowerFirst ((.table) p) <> "StatusFor",
        "  ) where",
        "",
        "import " <> (.genPrefix) a <> ".Domain",
        "import " <> (.holePrefix) a <> ".Holes (apply" <> pascal ((.table) p) <> ")",
        "import Data.Text (Text)",
        "import Keiro.Projection (InlineProjection (..))",
        "",
        "-- The deterministic event->status mapping (hole-kind 3, /mapping/), derived",
        "-- from the spec's status-map. The read-model SQL that consumes it lives in",
        "-- the hand-owned Holes module (a DB-coupled hole, delegated to codd).",
        projectionTableComment a p,
        lowerFirst ((.table) p) <> "StatusFor :: " <> (.name) a <> "Event -> Maybe Text",
        lowerFirst ((.table) p) <> "StatusFor = \\case",
        nl (statusArms a p),
        "",
        lowerFirst ((.table) p) <> "Projection :: InlineProjection " <> (.name) a <> "Event",
        lowerFirst ((.table) p) <> "Projection =",
        "  InlineProjection",
        "    { name = " <> tshow (contextNameToProjName a p),
        "    , apply = apply" <> pascal ((.table) p),
        "    }"
      ]

statusArms :: Agg -> ProjectionSpec -> [Text]
statusArms a p =
  [ "  " <> (.name) e <> " {} -> " <> statusFor e
  | e <- (.events) a
  ]
    ++ ["  _ -> Nothing" | hasWildcard]
  where
    pairs = maybe [] (.pairs) ((.statusMap) p)
    statusFor e = case lookup ((.name) e) pairs of
      Just value -> "Just " <> tshow value
      Nothing -> "Nothing"
    -- A wildcard is only needed if some event is uncovered; otherwise every arm
    -- is explicit and a wildcard would be redundant (and -Wall would warn).
    hasWildcard = False

contextNameToProjName :: Agg -> ProjectionSpec -> Text
contextNameToProjName a p = contextKebab a <> "-" <> (.table) p <> "-inline"

contextKebab :: Agg -> Text
contextKebab = kebabFromPascal . (.ctxPascal)

projectionReadModel :: Agg -> Maybe ReadModelNode
projectionReadModel aggregate = do
  projection <- (.projection) aggregate
  find ((== (.table) projection) . (.name)) ((.readModels) aggregate)

projectionTableComment :: Agg -> ProjectionSpec -> Text
projectionTableComment aggregate projection = case projectionReadModel aggregate of
  Nothing ->
    "-- WARNING: no readmodel node declares '"
      <> (.table) projection
      <> "'; unqualified SQL depends on search_path."
  Just readModel ->
    "-- Qualified table "
      <> qualifiedTableLiteral readModel
      <> "; use "
      <> genPrefixFor ((.context) aggregate) (pascal ((.name) readModel))
      <> ".ReadModelTable."
      <> readModelStem readModel
      <> "QualifiedTable."

--------------------------------------------------------------------------------
-- Holes module (create-if-absent)
--------------------------------------------------------------------------------

emitHoles :: Agg -> Text
emitHoles aggregate
  | hasVersion2Ownership aggregate = emitVersion2Holes aggregate
  | otherwise = emitLegacyHoles aggregate

emitLegacyHoles :: Agg -> Text
emitLegacyHoles a =
  nl
    [ "{-# LANGUAGE BlockArguments #-}",
      "{-# LANGUAGE DataKinds #-}",
      "{-# LANGUAGE OverloadedRecordDot #-}",
      "{-# LANGUAGE QualifiedDo #-}",
      "{-# LANGUAGE TypeApplications #-}",
      "-- This is a HAND-OWNED hole module. keiro-dsl creates it once and never",
      "-- overwrites it. Fill the transducer body (and any other holes) against the",
      "-- generated signatures, then run the harness to confirm behaviour.",
      "module " <> (.holePrefix) a <> ".Holes",
      "  ( " <> lowerFirst ((.name) a) <> "Transducer",
      holeProjectionExport a,
      holeUpcasterExports a,
      "  ) where",
      "",
      "import " <> (.genPrefix) a <> ".Domain",
      "import Keiki.Builder ((=:))",
      "import qualified Keiki.Builder as B",
      "import Keiki.Core (HsPred, RegFile, SymTransducer, lit, (.==), (./=), (.||))",
      holeUpcasterImports a,
      holeProjectionImports a,
      "",
      "-- HOLE: the transducer body. Reproduce the structure below, replacing each",
      "-- `-- HOLE` line with the keiki symbolic operators it describes.",
      lowerFirst ((.name) a) <> "Transducer",
      "  :: SymTransducer",
      "       (HsPred " <> (.name) a <> "Regs " <> (.name) a <> "Command)",
      "       " <> (.name) a <> "Regs",
      "       " <> (.vertexType) a,
      "       " <> (.name) a <> "Command",
      "       " <> (.name) a <> "Event",
      lowerFirst ((.name) a) <> "Transducer =",
      "  B.buildTransducer " <> initialVertex a <> " initial" <> (.name) a <> "Regs isTerminal do",
      nl (concatMap (fromBlock a) (groupBySource a)),
      " where",
      "  isTerminal = \\case",
      nl ["    " <> vertexCtor a ((.name) s) <> " -> True" | s <- (.states) a, (.terminal) s],
      "    _ -> False",
      holeProjectionStub a,
      holeUpcasterStubs a
    ]

emitVersion2Holes :: Agg -> Text
emitVersion2Holes aggregate =
  nl $
    [ "{-# LANGUAGE BlockArguments #-}",
      "{-# LANGUAGE DataKinds #-}",
      "{-# LANGUAGE DuplicateRecordFields #-}",
      "{-# LANGUAGE OverloadedRecordDot #-}",
      "{-# LANGUAGE QualifiedDo #-}",
      "{-# LANGUAGE TypeApplications #-}",
      "-- This is a HAND-OWNED version-2 hook module. keiro-dsl creates it once",
      "-- and never overwrites it. Generated code owns every transition envelope",
      "-- and every declared guard/write. This module supplies explicit event-field",
      "-- mappings and explicitly selected Hole behavior only; fields(Command)",
      "-- identity mappings are generated directly and have no hook."
    ]
      ++ version2HoleModuleDeclaration aggregate
      ++ [ "",
           "import " <> (.genPrefix) aggregate <> ".Domain",
           "import Keiki.Builder qualified as B",
           "import Keiki.Generics (RegFieldsOf)",
           holeUpcasterImports aggregate,
           holeProjectionImports aggregate
         ]
      ++ ["import Keiki.Core qualified as K" | anyHoleOwned aggregate || anyZeroFieldOutput aggregate]
      ++ ["import Keiro.Snapshot.Codec (FoldVersion (..))" | anyHoleOwned aggregate]
      ++ concatMap (uncurry (emitOutputHooks aggregate)) (transitionEntries aggregate)
      ++ concatMap (uncurry (emitHoleImplementation aggregate)) (transitionEntries aggregate)
      ++ [holeProjectionStub aggregate, holeUpcasterStubs aggregate]

anyZeroFieldOutput :: Agg -> Bool
anyZeroFieldOutput aggregate =
  or
    [ isHandOwned (outputMappingFor aggregate transitionIndex emitIndex)
        && null ((.fields) (eventForName aggregate eventName))
    | (transitionIndex, transition) <- transitionEntries aggregate,
      (emitIndex, eventName) <- zip [1 ..] ((.emits) transition)
    ]
  where
    isHandOwned HandOwnedEventOutput {} = True
    isHandOwned GeneratedCommandIdentity {} = False

version2HoleModuleDeclaration :: Agg -> [Text]
version2HoleModuleDeclaration aggregate = case version2HoleExports aggregate of
  [] -> ["module " <> (.holePrefix) aggregate <> ".Holes () where"]
  firstExport : rest ->
    [ "module " <> (.holePrefix) aggregate <> ".Holes",
      "  ( " <> firstExport
    ]
      ++ ["  , " <> value | value <- rest]
      ++ ["  ) where"]

version2HoleExports :: Agg -> [Text]
version2HoleExports aggregate =
  outputExports
    <> holeExports
    <> projectionExports
    <> [functionName | (_, _, functionName) <- upcasterEntries aggregate]
  where
    outputExports =
      [ outputFunctionName transitionIndex transition emitIndex eventName
      | (transitionIndex, transition) <- transitionEntries aggregate,
        (emitIndex, eventName) <- zip [1 ..] ((.emits) transition),
        HandOwnedEventOutput {} <- [outputMappingFor aggregate transitionIndex emitIndex]
      ]
    holeExports =
      concat
        [ [holeFunctionName index transition, holeFoldVersionName index transition]
        | (index, transition) <- transitionEntries aggregate,
          (.implementation) transition == HoleImplementation
        ]
    projectionExports = case (.projection) aggregate of
      Nothing -> []
      Just projection -> ["apply" <> pascal ((.table) projection)]

emitOutputHooks :: Agg -> Int -> Transition -> [Text]
emitOutputHooks aggregate transitionIndex transition =
  concat
    [ emitOutputHook aggregate transitionIndex transition emitIndex (eventForName aggregate eventName)
    | (emitIndex, eventName) <- zip [1 ..] ((.emits) transition),
      HandOwnedEventOutput {} <- [outputMappingFor aggregate transitionIndex emitIndex]
    ]

emitOutputHook :: Agg -> Int -> Transition -> Int -> ResolvedCtor -> [Text]
emitOutputHook aggregate transitionIndex transition emitIndex event =
  [ "",
    "-- Hand-owned event-field hook inside the generated transition envelope.",
    functionName
      <> " :: "
      <> payloadProjectionType aggregate transition
      <> " -> "
      <> outputType,
    functionName <> " d = " <> outputValue
  ]
  where
    functionName = outputFunctionName transitionIndex transition emitIndex ((.name) event)
    inputFields = "(" <> commandFieldsType transition <> ")"
    outputType
      | null ((.fields) event) =
          "K.OutFields "
            <> (.name) aggregate
            <> "Regs "
            <> (.name) aggregate
            <> "Command "
            <> inputFields
            <> " ()"
      | otherwise =
          (.name) event
            <> "TermFields "
            <> (.name) aggregate
            <> "Regs "
            <> (.name) aggregate
            <> "Command "
            <> inputFields
    outputValue
      | null ((.fields) event) = "B.oNil"
      | otherwise =
          (.name) event
            <> "TermFields\n"
            <> nl
              ( valueRecord
                  [ ((.selector) identity, outputFieldValue identity valueType)
                  | (identity, valueType) <- (.fields) event
                  ]
              )
    command = commandForTransition aggregate transition
    outputFieldValue identity valueType
      | Just (commandIdentity, commandType) <- find ((== (.dslName) identity) . (.dslName) . fst) ((.fields) command),
        commandType == valueType =
          "d." <> (.selector) commandIdentity
      | Just register <- find ((== (.dslName) identity) . (.name)) ((.regs) aggregate),
        (.valueType) register == valueType =
          "B.reg @" <> tshow ((.dslName) identity)
      | otherwise = "error " <> tshow ("HOLE: fill output field " <> (.name) event <> "." <> (.dslName) identity)
    valueRecord fields =
      [ lead fieldIndex <> name <> " = " <> fieldValue
      | (fieldIndex, (name, fieldValue)) <- zip [0 :: Int ..] fields
      ]
        ++ ["  }"]
    lead 0 = "  { "
    lead _ = "  , "

emitHoleImplementation :: Agg -> Int -> Transition -> [Text]
emitHoleImplementation aggregate index transition
  | (.implementation) transition /= HoleImplementation = []
  | otherwise =
      [ "",
        "-- HOLE: add the predicate and ordered register updates for this transition.",
        "-- The generated transducer still owns command matching, mode, emits, and goto.",
        holeFunctionName index transition
          <> " :: "
          <> payloadProjectionType aggregate transition
          <> " -> B.EdgeBuilder "
          <> (.name) aggregate
          <> "Regs "
          <> (.name) aggregate
          <> "Command "
          <> (.name) aggregate
          <> "Event "
          <> (.vertexType) aggregate
          <> " ('Just ("
          <> commandFieldsType transition
          <> ")) writes writes ()",
        holeFunctionName index transition <> " _d = B.requireGuard K.PTop",
        "",
        "-- Bump this token whenever the Hole predicate or updates change.",
        holeFoldVersionName index transition <> " :: FoldVersion",
        holeFoldVersionName index transition <> " = FoldVersion " <> tshow (transitionStem index transition <> "-fold-v1")
      ]

-- | Export, import, and stub the per-event upcaster holes (EP-2 evolution).
holeUpcasterExports :: Agg -> Text
holeUpcasterExports a = case upcasterEntries a of
  [] -> ""
  es -> nl ["  , " <> fn | (_, _, fn) <- es]

holeUpcasterImports :: Agg -> Text
holeUpcasterImports a = case upcasterEntries a of
  [] -> ""
  _ -> nl ["import Data.Aeson (Value)", "import Data.Text (Text)"]

holeUpcasterStubs :: Agg -> Text
holeUpcasterStubs a = case upcasterEntries a of
  [] -> ""
  es ->
    nl $
      concat
        [ [ "",
            "-- HOLE upcaster: this hole receives ONLY " <> eventName <> " payloads stored at",
            "-- aggregate schema version " <> tshow' source <> "; other event kinds pass through the",
            "-- generated rung dispatch automatically. Bring this payload up one version and decide",
            "-- the default/derivation for any field added at the new version here.",
            fn <> " :: Value -> Either Text Value",
            fn <> " _ = Left \"HOLE: upcaster not implemented\""
          ]
        | (source, eventName, fn) <- es
        ]

holeProjectionExport :: Agg -> Text
holeProjectionExport a = case (.projection) a of
  Nothing -> "  -- (no projection)"
  Just p -> "  , apply" <> pascal ((.table) p)

holeProjectionImports :: Agg -> Text
holeProjectionImports aggregate = case projectionReadModel aggregate of
  Nothing -> ""
  Just readModel ->
    "import "
      <> genPrefixFor ((.context) aggregate) (pascal ((.name) readModel))
      <> ".ReadModelTable ("
      <> readModelStem readModel
      <> "QualifiedTable)"

holeProjectionStub :: Agg -> Text
holeProjectionStub a = case (.projection) a of
  Nothing -> ""
  Just p ->
    nl
      ( [ "",
          "-- HOLE: the read-model SQL for the projection (a DB-coupled hole; the",
          "-- pure event->status mapping is generated as " <> lowerFirst ((.table) p) <> "StatusFor)."
        ]
          ++ projectionGuidance
          ++ [ "apply" <> pascal ((.table) p) <> " :: " <> (.name) a <> "Event -> recorded -> txn ()",
               "apply" <> pascal ((.table) p) <> " _event _recorded = " <> projectionTableUse <> "error \"HOLE: fill " <> (.table) p <> " projection apply\""
             ]
      )
    where
      projectionGuidance = case projectionReadModel a of
        Nothing ->
          ["-- WARNING: no readmodel node declares this table's schema; unqualified SQL depends on search_path."]
        Just readModel ->
          [ "-- Table: " <> qualifiedTableLiteral readModel <> ". Use " <> readModelStem readModel <> "QualifiedTable; never rely on search_path.",
            "-- Declared columns:"
          ]
            ++ map (("--   " <>) . readModelColumnDoc) ((.columns) readModel)
      projectionTableUse = case projectionReadModel a of
        Nothing -> ""
        Just readModel -> readModelStem readModel <> "QualifiedTable `seq` "

-- Group transitions by source state, preserving order, for the B.from blocks.
groupBySource :: Agg -> [(Text, [Transition])]
groupBySource a =
  [ (source, map (.transition) entries)
  | (source, entries) <- groupTransitionLayoutBySource (transitionLayout (transitionsOf a))
  ]

-- We don't keep the original Aggregate around in Agg, so reconstruct
-- transitions from a stored field. (Filled in resolveAgg via aTransitions.)
transitionsOf :: Agg -> [Transition]
transitionsOf = (.transitions)

fromBlock :: Agg -> (Text, [Transition]) -> [Text]
fromBlock a (src, ts) =
  [ "    B.from " <> vertexCtor a src <> " do"
  ]
    ++ concatMap (onCmdBlock a) ts

onCmdBlock :: Agg -> Transition -> [Text]
onCmdBlock a t =
  [ "      B.onCmd inCtor" <> (.command) t <> " $ \\d -> B.do"
  ]
    -- Plan 143: the mode is structural, not hole-owned — a replay-only
    -- transition lowers to B.replayOnly (keiki ReplayOnly edge).
    ++ ["        B.replayOnly" | (.mode) t == TmReplayOnly]
    ++ maybe [] (\g -> ["        -- HOLE guard: " <> renderGuard g]) ((.guard) t)
    ++ ["        -- HOLE write " <> r <> " := " <> renderGuard e | (r, e) <- (.writes) t]
    ++ ["        -- HOLE emit " <> ev <> " (B.emit wire" <> ev <> " ...)" | ev <- (.emits) t]
    ++ ["        B.goto " <> vertexCtor a ((.goto) t)]

--------------------------------------------------------------------------------
-- Field categories and shared helpers
--------------------------------------------------------------------------------

data FieldCat
  = IdCat
  | EnumCat
  | MappedStructuralCat !StructuralDecl !ResolvedMappedShape
  | MappedOpaqueCat !OpaqueDecl
  | OtherCat
  deriving stock (Eq, Show)

fieldCat :: Agg -> ResolvedAggregateType -> FieldCat
fieldCat a ty
  | AggregateNominal nominal <- ty,
    IdRepresentation {} <- (.representation) nominal =
      IdCat
  | AggregateNominal nominal <- ty,
    EnumRepresentation {} <- (.representation) nominal =
      EnumCat
  | Just (ResolvedStructural declaration shape) <- mappedDeclFor a ty = MappedStructuralCat declaration shape
  | Just (ResolvedOpaque declaration) <- mappedDeclFor a ty = MappedOpaqueCat declaration
  | otherwise = OtherCat

-- | The first constructor of a declared enum, used to build sample values.
firstEnumCtor :: Agg -> Text -> Maybe Text
firstEnumCtor a ty =
  case [c | e <- (.enums) a, (.name) e == ty, (c, _) <- take 1 ((.ctors) e)] of
    (c : _) -> Just c
    [] -> Nothing

vertexCtor :: Agg -> Text -> Text
vertexCtor a s = (.name) a <> s

initialVertex :: Agg -> Text
initialVertex a = case (.states) a of
  (s : _) -> vertexCtor a ((.name) s)
  [] -> (.name) a <> "Init"

generatedBanner :: Text
generatedBanner = "-- @generated by keiro-dsl; do not edit. Regenerated from the .keiro spec."

-- | The provenance line written by a concrete scaffold plan. The package
-- version comes from Cabal's build metadata, while the language and origin come
-- from the checked semantic input and the emitted module respectively.
generatedBannerFor :: EffectiveLanguageContract -> Text -> Text
generatedBannerFor languageContract sourceOrigin =
  "-- @generated by keiro-dsl "
    <> T.pack (showVersion Package.version)
    <> " (language keiro-dsl "
    <> languageVersionText ((.contractLanguageVersion) languageContract)
    <> ") from "
    <> stableBannerOrigin sourceOrigin
    <> "; do not edit."

-- Source line numbers are useful refusal metadata but are not stable ownership:
-- moving an unchanged node within or between workspace members must not rewrite
-- every Generated file. The node kind and name remain the banner authority.
stableBannerOrigin :: Text -> Text
stableBannerOrigin sourceOrigin =
  case T.breakOnEnd " (line " withoutMemberPath of
    (prefixWithMarker, lineWithClose)
      | not (T.null prefixWithMarker),
        Just lineNumber <- T.stripSuffix ")" lineWithClose,
        not (T.null lineNumber),
        T.all isDigit lineNumber ->
          T.dropEnd (T.length " (line ") prefixWithMarker
    _ -> withoutMemberPath
  where
    withoutMemberPath = case T.breakOn ": " sourceOrigin of
      (path, attributedOrigin)
        | ".keiro" `T.isSuffixOf` path,
          not (T.null attributedOrigin) ->
            T.drop 2 attributedOrigin
      _ -> sourceOrigin

-- | Recognize the exact historical banner or the frozen stamped format. This
-- intentionally rejects arbitrary comments that merely start with
-- @-- \@generated@.
isGeneratedBannerLine :: Text -> Bool
isGeneratedBannerLine line =
  line == generatedBanner
    || ( stampedPrefix `T.isPrefixOf` line
           && " (language keiro-dsl " `T.isInfixOf` line
           && ") from " `T.isInfixOf` line
           && "; do not edit." `T.isSuffixOf` line
       )
  where
    stampedPrefix = "-- @generated by keiro-dsl "

-- | Replace an emitter's legacy placeholder (or an earlier stamp) with the
-- provenance for this plan. A Generated module with a specialized banner gets
-- the standard stamp prepended, so every planned Generated file is covered.
stampGeneratedModule :: EffectiveLanguageContract -> ScaffoldModule -> ScaffoldModule
stampGeneratedModule languageContract moduleValue
  | modernized.kind == HoleStub = modernized
  | otherwise = ScaffoldModule modernized.path stampedText modernized.kind modernized.origin
  where
    modernized = modernizeScaffoldModule moduleValue
    banner = generatedBannerFor languageContract modernized.origin
    sourceLines = T.splitOn "\n" modernized.text
    stampedText = case replaceFirstGeneratedBanner banner sourceLines of
      Nothing -> banner <> "\n" <> modernized.text
      Just linesWithStamp -> T.intercalate "\n" linesWithStamp

modernizeScaffoldModule :: ScaffoldModule -> ScaffoldModule
modernizeScaffoldModule (ScaffoldModule path source kind origin) =
  ScaffoldModule path (modernizeGeneratedHaskellSource source) kind origin

stampGeneratedModules :: EffectiveLanguageContract -> [ScaffoldModule] -> [ScaffoldModule]
stampGeneratedModules languageContract = map (stampGeneratedModule languageContract)

replaceFirstGeneratedBanner :: Text -> [Text] -> Maybe [Text]
replaceFirstGeneratedBanner _ [] = Nothing
replaceFirstGeneratedBanner replacement (line : rest)
  | isGeneratedBannerLine line = Just (replacement : rest)
  | otherwise = (line :) <$> replaceFirstGeneratedBanner replacement rest

nodeOrigin :: Text -> Text -> Loc -> Text
nodeOrigin nodeKind nodeName loc =
  nodeKind <> " " <> nodeName <> case unLoc loc of
    0 -> ""
    line -> " (line " <> tshow' line <> ")"

-- | Conditions that the deterministic emitters cannot lower faithfully. The
-- pre-write scaffold pipeline treats each returned message as a refusal. The
-- list is extended alongside the policy and type lowering milestones.
scaffoldRefusals :: Spec -> [Text]
scaffoldRefusals spec = scaffoldRefusalsWithSymbols (aggregateSymbols spec) spec

scaffoldRefusalsForService :: CheckedService -> [Text]
scaffoldRefusalsForService service =
  scaffoldRefusalsWithSymbols
    (aggregateSymbolsFromGraphResult (checkedTypeGraph service) spec)
    spec
  where
    spec = checkedSpec service

scaffoldRefusalsWithSymbols :: AggregateSymbols -> Spec -> [Text]
scaffoldRefusalsWithSymbols symbols spec =
  concatMap aggregateRefusals aggregates
    <> concatMap contractRefusals contracts
    <> concatMap publisherRefusals publishers
  where
    aggregates = [aggregate | NAggregate aggregate <- (.nodes) spec]
    contracts = [contract | NContract contract <- (.nodes) spec]
    publishers = [publisher | NPublisher publisher <- (.nodes) spec]
    aggregateRefusals aggregate =
      [ "AggregateEmpty: aggregate '" <> (.name) aggregate <> "' must declare at least one command, event, and transition"
      | null ((.commands) aggregate) || null ((.events) aggregate) || null ((.transitions) aggregate)
      ]
        <> concatMap (registerRefusals aggregate) ((.regs) aggregate)
        <> concatMap (fieldRefusals aggregate CommandFieldUse) (concatMap (.fields) ((.commands) aggregate))
        <> concatMap (fieldRefusals aggregate EventFieldUse) [field | event <- (.events) aggregate, EventFields fields <- [(.body) event], field <- fields]
    fieldRefusals aggregate useSite field = case inferAggregateFieldType symbols aggregate useSite field of
      Right _ -> []
      Left _ ->
        [ "FieldTypeUnrepresentable: aggregate '"
            <> (.name) aggregate
            <> "' field '"
            <> (.name) field
            <> "' has unsupported explicit type '"
            <> maybe "(inferred)" typeExprCanonicalName ((.valueType) field)
            <> "'"
        ]
    registerRefusals aggregate register =
      case resolveAggregateType symbols ((.loc) register) RegisterUse ((.valueType) register) of
        Left _ ->
          [ "RegTypeUnsupported: aggregate '"
              <> (.name) aggregate
              <> "' register '"
              <> (.name) register
              <> "' has unsupported type '"
              <> typeExprCanonicalName ((.valueType) register)
              <> "'"
          ]
        Right resolved -> case resolveRegisterInitial symbols ((.loc) register) resolved ((.initial) register) of
          Right _ -> []
          Left _ -> [initialRefusal aggregate register resolved]
    initialRefusal aggregate register resolved = case resolved of
      AggregateText -> label "RegTextInitialNotQuoted" "must use a quoted Text initial"
      AggregateNominal nominal
        | EnumRepresentation {} <- (.representation) nominal ->
            label "RegInitialNotEnumCtor" ("must start at the declaration-owned initial for enum '" <> (.name) nominal <> "'")
      AggregateMapped {} -> label "MappedRegisterInitialMissing" "requires the mapped declaration's initial symbol"
      _ -> label "RegInitialInvalidLiteral" ("has an invalid " <> aggregateCanonicalName resolved <> " initial")
      where
        label codeName detail = codeName <> ": aggregate '" <> (.name) aggregate <> "' register '" <> (.name) register <> "' " <> detail
    contractRefusals contract =
      [ "ContractEmpty: contract '" <> (.name) contract <> "' must declare at least one event"
      | null ((.events) contract)
      ]
    publisherRefusals publisher =
      let backoff = (.backoff) publisher
          label message = message <> ": publisher '" <> (.name) publisher <> "'"
       in case (.kind) backoff of
            "constant" -> []
            "exponential" -> case ((.max) backoff, (.multiplier) backoff) of
              (Just maximumWindow, Just multiplierText) ->
                case (windowSeconds ((.window) backoff), windowSeconds maximumWindow, readMaybe (T.unpack multiplierText) :: Maybe Double) of
                  (Right initialSeconds, Right maximumSeconds, Just multiplier)
                    | initialSeconds > 0 && maximumSeconds >= initialSeconds && multiplier >= 1 -> []
                  _ -> [label "BackoffInvalidExponential"]
              _ -> [label "BackoffExponentialIncomplete"]
            other -> [label ("BackoffUnknownKind '" <> other <> "'")]

windowSeconds :: Text -> Either Text Int
windowSeconds window = case T.unsnoc window of
  Just (digits, unit)
    | not (T.null digits),
      Just amount <- readMaybe (T.unpack digits) -> case unit of
        's' -> Right amount
        'm' -> Right (amount * 60)
        'h' -> Right (amount * 3600)
        _ -> Left invalid
  _ -> Left invalid
  where
    invalid = "invalid window '" <> window <> "' (expected digits followed by s, m, or h)"

windowText :: Text -> Text
windowText = either (const "0") tshow' . windowSeconds

-- | Render an Expr back to source-ish text for a hole annotation.
renderGuard :: Expr -> Text
renderGuard = renderExpr

--------------------------------------------------------------------------------
-- Text helpers
--------------------------------------------------------------------------------

nl :: [Text] -> Text
nl = T.intercalate "\n"

-- | Join groups of declarations, blank-line-separated, dropping empties.
sectionsOf :: [[Text]] -> Text
sectionsOf = T.intercalate "\n\n" . filter (not . T.null) . map (T.intercalate "\n\n")

lowerFirst :: Text -> Text
lowerFirst = generatedCase HaskellName.LogicalIdentifier False

-- | The stream category an aggregate's generated EventStream module declares
-- (@<aggregate>Category@). The generated inspector catalog mounts the
-- aggregate under this text, and the service topology exports it as the
-- aggregate node's @category@. A saga aggregate gets its own aggregate
-- category here, not the process's declared saga category.
aggregateStreamCategory :: Name -> Text
aggregateStreamCategory name = staticCategory ("aggregate " <> name) (lowerFirst name)

-- | Assert the shared category proof at emission time as a belt-and-braces
-- guard for callers that bypass the CLI's normal validate-before-scaffold path.
staticCategory :: Text -> Text -> Text
staticCategory owner value = case sagaCategoryError value of
  Nothing -> value
  Just reason -> error (T.unpack ("keiro-dsl scaffold: illegal " <> owner <> " category " <> tshow value <> " " <> reason))

pascal :: Text -> Text
pascal = generatedCase HaskellName.LogicalIdentifier True

pascalFromKebab :: Text -> Text
pascalFromKebab = generatedCase HaskellName.LogicalWireWord True

generatedCase :: HaskellName.NameSourceKind -> Bool -> Text -> Text
generatedCase source upper name
  | upper = case HaskellName.deriveUpperCamelName source site of
      Right derived -> HaskellName.renderUpperCamelName derived
      Left _ -> name
  | otherwise = case HaskellName.deriveHaskellName source site of
      Right derived -> HaskellName.renderLowerCamelName ((.lowerCamel) derived)
      Left _ -> name
  where
    site =
      HaskellName.NameSite
        { HaskellName.kind = HaskellName.GeneratedHelperSite,
          HaskellName.logicalName = name,
          HaskellName.owner = "scaffold-renderer",
          HaskellName.line = 0
        }

kebabFromPascal :: Text -> Text
kebabFromPascal = T.intercalate "-" . map T.toLower . splitCamel

-- | Split CamelCase into its words (best-effort, for the projection name).
splitCamel :: Text -> [Text]
splitCamel = go . T.unpack
  where
    go [] = []
    go (c : cs) =
      let (rest, more) = break' cs
       in T.pack (c : rest) : go more
    break' [] = ([], [])
    break' (x : xs)
      | x `elem` ['A' .. 'Z'] = ([], x : xs)
      | otherwise = let (r, m) = break' xs in (x : r, m)

tshow :: Text -> Text
tshow t = T.pack (show t)

tshow' :: Int -> Text
tshow' = T.pack . show
