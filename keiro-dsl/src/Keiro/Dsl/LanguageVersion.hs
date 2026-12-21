{-# OPTIONS_GHC -Werror=incomplete-patterns #-}

-- | The language contract selected by a @.keiro@ source.
--
-- Keiro DSL executes one language, Language 6. Every source declares it with
-- @language keiro-dsl 6@, and the registry holds its one definition: a syntax
-- profile and a runtime profile. Source-language provenance wraps the semantic
-- 'Spec' rather than becoming part of it, so a workspace merges its members'
-- graphs without inventing one declaration for the merged graph.
module Keiro.Dsl.LanguageVersion
  ( LanguageVersion,
    languageVersion,
    languageVersionNumber,
    languageVersionText,
    SourceLanguage (..),
    declaredSourceForm,
    effectiveLanguageVersion,
    SyntaxProfile,
    syntaxProfileIdentifier,
    syntaxProfileSupportsFeature,
    RuntimeSemanticsProfile,
    runtimeProfileIdentifier,
    runtimeProfileHasCapability,
    runtimeProfileFoldSegments,
    RuntimeCapability (..),
    capabilityFoldSegment,
    language6RuntimeCapabilities,
    LanguageSupport (..),
    languageSupportText,
    LanguageDefinition (..),
    definitionRuntimeSemantics,
    languageRegistry,
    supportedLanguageVersions,
    currentStableLanguageVersion,
    languageSupportForVersion,
    lookupLanguageDefinition,
    LanguageFeature (..),
    languageVersionsSupportingFeature,
    languageSupportsFeature,
    SourceLanguageErrorCode (..),
    sourceLanguageErrorCodeText,
    SourceLanguageDiagnostic (..),
    sourceLanguageDiagnosticMessage,
    renderSourceLanguageDiagnostic,
    ParsedSource (..),
    ParseFailure (..),
    renderParseFailure,
  )
where

import Data.Aeson (FromJSON (..), ToJSON (..), object, withObject, (.:), (.:?), (.=))
import Data.List (find)
import Data.List.NonEmpty (NonEmpty (..))
import Data.List.NonEmpty qualified as NE
import Data.Set (Set)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import GHC.Generics (Generic)
import Keiro.Dsl.Grammar (Loc (..), Spec, noLoc)
import Numeric.Natural (Natural)

-- | A positive registered Keiro DSL language version.
newtype LanguageVersion = LanguageVersion Natural
  deriving stock (Eq, Ord)

instance Show LanguageVersion where
  show = T.unpack . languageVersionText

instance ToJSON LanguageVersion where
  toJSON = toJSON . languageVersionNumber

instance FromJSON LanguageVersion where
  parseJSON value = do
    raw <- parseJSON value
    maybe (fail "language version must be a positive decimal") pure (languageVersion raw)

-- | Construct a version, rejecting zero because released versions are positive.
languageVersion :: Natural -> Maybe LanguageVersion
languageVersion 0 = Nothing
languageVersion value = Just (LanguageVersion value)

-- | Extract the positive decimal value.
languageVersionNumber :: LanguageVersion -> Natural
languageVersionNumber (LanguageVersion value) = value

languageVersionText :: LanguageVersion -> Text
languageVersionText = T.pack . show . languageVersionNumber

-- | The location of the supported language declaration in one source file.
newtype SourceLanguage = DeclaredLanguage {languageVersionLoc :: Loc}
  deriving stock (Eq, Show)

-- | The serialized form of every accepted source: it declares its language.
-- Ledgers, check reports and topology members record it as @sourceForm@.
declaredSourceForm :: Text
declaredSourceForm = "declared"

-- | An immutable, explicitly named set of source-language capabilities.
-- Constructors stay private so a released profile can only be selected from
-- the authoritative registry rather than widened ad hoc by parser callers.
data SyntaxProfile = SyntaxProfile
  { identifier :: !Text,
    features :: !(Set LanguageFeature)
  }
  deriving stock (Eq, Show, Generic)

syntaxProfileIdentifier :: SyntaxProfile -> Text
syntaxProfileIdentifier SyntaxProfile {identifier} = identifier

syntaxProfileSupportsFeature :: SyntaxProfile -> LanguageFeature -> Bool
syntaxProfileSupportsFeature SyntaxProfile {features} feature = Set.member feature features

-- | One independently selectable runtime behavior in a registered language
-- contract. Constructors shipped in a release are append-only; the active
-- pre-release candidate may be corrected in place before that boundary.
-- 'capabilityFoldSegment' must make an explicit fingerprint decision for every
-- new constructor.
data RuntimeCapability
  = GeneratedIdDomainTypeIdV7
  | NominalEqualityV2
  | ContractIdDomainTypeIdV7
  | StrictSpecSurfaceValidation
  | ProjectionCatalogRuntime
  | TypedDomainCommandOutcomes
  | SeparatedProjectionQueryPolicy
  | DelegatedInboxRuntime
  | StructuralNominalLeaves
  | BareStructuralMappings
  | CalendarDayMappings
  | TextSetMappings
  | RefinedBase16Mappings
  | ExplicitIdAdmissionDomains
  | StructuralEnumEqualityGuards
  deriving stock (Eq, Ord, Show, Enum, Bounded)

-- | An immutable, explicitly named set of runtime capabilities.  The
-- constructor stays private so callers select only an authoritative registry
-- profile rather than widening runtime behavior ad hoc.
data RuntimeSemanticsProfile = RuntimeSemanticsProfile
  { identifier :: !Text,
    capabilities :: !(Set RuntimeCapability)
  }
  deriving stock (Eq, Ord, Show, Generic)

runtimeProfileIdentifier :: RuntimeSemanticsProfile -> Text
runtimeProfileIdentifier RuntimeSemanticsProfile {identifier} = identifier

runtimeProfileHasCapability :: RuntimeSemanticsProfile -> RuntimeCapability -> Bool
runtimeProfileHasCapability RuntimeSemanticsProfile {capabilities} capability =
  Set.member capability capabilities

-- | Optional replay-fold identity contributed by one capability.  Duplicate
-- tokens intentionally collapse at the profile boundary so the two coupled
-- language-3 behaviors preserve their historical single segment.
capabilityFoldSegment :: RuntimeCapability -> Maybe Text
capabilityFoldSegment GeneratedIdDomainTypeIdV7 = Just "semantic-contract:keiro-dsl/runtime-semantics/2"
capabilityFoldSegment NominalEqualityV2 = Just "semantic-contract:keiro-dsl/runtime-semantics/2"
capabilityFoldSegment ContractIdDomainTypeIdV7 = Nothing
capabilityFoldSegment StrictSpecSurfaceValidation = Nothing
capabilityFoldSegment ProjectionCatalogRuntime = Just "semantic-contract:keiro-dsl/projection-catalog/1"
capabilityFoldSegment TypedDomainCommandOutcomes = Nothing
capabilityFoldSegment SeparatedProjectionQueryPolicy = Nothing
capabilityFoldSegment DelegatedInboxRuntime = Nothing
-- Structural nominal leaves change generated codecs, not transition/fold semantics.
capabilityFoldSegment StructuralNominalLeaves = Nothing
-- Bare structural mappings change generated codecs, not transition/fold semantics.
capabilityFoldSegment BareStructuralMappings = Nothing
-- Calendar-day mappings change generated codecs, not transition/fold semantics.
capabilityFoldSegment CalendarDayMappings = Nothing
-- Text-set mappings change generated codecs, not transition/fold semantics.
capabilityFoldSegment TextSetMappings = Nothing
-- Refined base16 mappings change generated codecs, not transition/fold semantics.
capabilityFoldSegment RefinedBase16Mappings = Nothing
-- Admission identity is declaration-scoped so unrelated candidate services
-- retain their existing fold fingerprints.
capabilityFoldSegment ExplicitIdAdmissionDomains = Nothing
-- Equality contributes declaration-scoped identity only at actual use sites.
capabilityFoldSegment StructuralEnumEqualityGuards = Nothing

runtimeProfileFoldSegments :: RuntimeSemanticsProfile -> [Text]
runtimeProfileFoldSegments RuntimeSemanticsProfile {capabilities} =
  Set.toAscList
    ( Set.fromList
        [ segment
        | capability <- Set.toAscList capabilities,
          Just segment <- [capabilityFoldSegment capability]
        ]
    )

-- | The support level a ledger and a check report record for a language.
-- Language 6 is the only registered language, and it is stable; the type is
-- kept so the serialized @languageSupport@ field keeps its bytes.
data LanguageSupport
  = Stable
  deriving stock (Eq, Ord, Show, Enum, Bounded)

languageSupportText :: LanguageSupport -> Text
languageSupportText Stable = "stable"

-- | The registry entry for one language.
data LanguageDefinition = LanguageDefinition
  { version :: !LanguageVersion,
    syntaxProfile :: !SyntaxProfile,
    runtimeSemanticsProfile :: !RuntimeSemanticsProfile,
    support :: !LanguageSupport
  }
  deriving stock (Eq, Show, Generic)

-- | Stable compatibility projection used by serialized records and diagnostic
-- text.  Runtime behavior must query 'definitionRuntimeSemanticsProfile'.
definitionRuntimeSemantics :: LanguageDefinition -> Text
definitionRuntimeSemantics = runtimeProfileIdentifier . (.runtimeSemanticsProfile)

version6 :: LanguageVersion
version6 = LanguageVersion 6

-- | The one executable language.
languageRegistry :: NonEmpty LanguageDefinition
languageRegistry =
  registeredLanguage version6 currentSyntaxProfile currentRuntimeProfile :| []

-- | Build a registry entry, refusing a runtime profile that lacks any
-- capability of the Language 6 floor. Generators, validators and fold
-- evidence assume every capability in 'language6RuntimeCapabilities' is
-- present, so a profile below the floor would silently change generated
-- behaviour.
registeredLanguage :: LanguageVersion -> SyntaxProfile -> RuntimeSemanticsProfile -> LanguageDefinition
registeredLanguage version syntax runtime@RuntimeSemanticsProfile {identifier, capabilities}
  | language6RuntimeCapabilities `Set.isSubsetOf` capabilities = LanguageDefinition version syntax runtime Stable
  | otherwise =
      error
        ( "keiro-dsl internal invariant: runtime profile "
            <> T.unpack identifier
            <> " lacks Language 6 capabilities "
            <> show (Set.toAscList (language6RuntimeCapabilities `Set.difference` capabilities))
        )

-- | The Language 6 capability floor: the capabilities every registered
-- runtime profile contains. It is listed separately from
-- 'currentRuntimeProfile' so removing a capability from the profile fails
-- registration instead of lowering the floor with it.
language6RuntimeCapabilities :: Set RuntimeCapability
language6RuntimeCapabilities =
  Set.fromList
    [ GeneratedIdDomainTypeIdV7,
      NominalEqualityV2,
      ContractIdDomainTypeIdV7,
      StrictSpecSurfaceValidation,
      ProjectionCatalogRuntime,
      TypedDomainCommandOutcomes,
      SeparatedProjectionQueryPolicy,
      DelegatedInboxRuntime,
      StructuralNominalLeaves,
      BareStructuralMappings,
      CalendarDayMappings,
      TextSetMappings,
      RefinedBase16Mappings,
      ExplicitIdAdmissionDomains,
      StructuralEnumEqualityGuards
    ]

-- The identifier ends in @/5@ because it names the fifth syntax profile, not
-- a language number; it is recorded in ledgers and must keep its bytes.
currentSyntaxProfile :: SyntaxProfile
currentSyntaxProfile =
  SyntaxProfile
    "keiro-dsl/syntax-profile/5"
    ( Set.fromList
        [ NominalBindingSyntax,
          IntegerScalarSyntax,
          TypedAggregateExpressionSyntax,
          ExplicitTransitionImplementationSyntax,
          FieldAliasSyntax,
          ProjectionCatalogSyntax,
          ExternalReadContractSyntax,
          MappedConsumerSurfaceSyntax,
          DomainCommandOutcomeSyntax,
          DeclarativeRouterSelectionSyntax,
          SeparatedProjectionQueryPolicySyntax,
          GroupedReadModelSyntax,
          WorkflowFragmentSyntax,
          ContractEnvelopeDiscriminatorSyntax,
          ContractOptionalFieldSyntax,
          InputSourceSyntax,
          MappedRegisterConstructionSyntax,
          NaturalWrapperSyntax,
          ContractListFieldSyntax,
          ExplicitIdAdmissionDomainSyntax,
          RefinedBase16Syntax,
          TextSetSyntax,
          CalendarDaySyntax,
          BareStructuralMappingSyntax,
          WorkqueueFifoHeadsSyntax,
          KeyedMapSyntax,
          ContractDeclaredIdSyntax,
          ProcessReactionSyntax,
          DelegatedInboxSyntax
        ]
    )

-- The identifier ends in @/5@ because it names the fifth runtime-semantics
-- profile, not a language number; ledgers, check reports and the
-- @semantic-contract@ row record it, so it must keep its bytes.
currentRuntimeProfile :: RuntimeSemanticsProfile
currentRuntimeProfile =
  RuntimeSemanticsProfile
    "keiro-dsl/runtime-semantics/5"
    ( Set.fromList
        [ GeneratedIdDomainTypeIdV7,
          NominalEqualityV2,
          ContractIdDomainTypeIdV7,
          StrictSpecSurfaceValidation,
          ProjectionCatalogRuntime,
          TypedDomainCommandOutcomes,
          SeparatedProjectionQueryPolicy,
          DelegatedInboxRuntime,
          StructuralNominalLeaves,
          BareStructuralMappings,
          CalendarDayMappings,
          TextSetMappings,
          RefinedBase16Mappings,
          ExplicitIdAdmissionDomains,
          StructuralEnumEqualityGuards
        ]
    )

-- | Source versions accepted by the current frontend.
supportedLanguageVersions :: NonEmpty LanguageVersion
supportedLanguageVersions = (.version) <$> languageRegistry

-- | The one registered language.
currentStableLanguageVersion :: LanguageVersion
currentStableLanguageVersion = (.version) (NE.head languageRegistry)

languageSupportForVersion :: LanguageVersion -> Maybe LanguageSupport
languageSupportForVersion version = (.support) <$> lookupLanguageDefinition version

lookupLanguageDefinition :: LanguageVersion -> Maybe LanguageDefinition
lookupLanguageDefinition version =
  find ((== version) . (.version)) (NE.toList languageRegistry)

-- | Grammar-owned syntax introduced after the frozen version-1 contract.
-- Keeping these gates beside the released-language registry prevents the
-- parser from growing an independent list of textual spellings.
data LanguageFeature
  = NominalBindingSyntax
  | IntegerScalarSyntax
  | TypedAggregateExpressionSyntax
  | ExplicitTransitionImplementationSyntax
  | FieldAliasSyntax
  | ProjectionCatalogSyntax
  | ExternalReadContractSyntax
  | MappedConsumerSurfaceSyntax
  | DomainCommandOutcomeSyntax
  | DeclarativeRouterSelectionSyntax
  | SeparatedProjectionQueryPolicySyntax
  | DelegatedInboxSyntax
  | ProcessReactionSyntax
  | WorkqueueFifoHeadsSyntax
  | ContractDeclaredIdSyntax
  | KeyedMapSyntax
  | BareStructuralMappingSyntax
  | CalendarDaySyntax
  | TextSetSyntax
  | RefinedBase16Syntax
  | ExplicitIdAdmissionDomainSyntax
  | MappedRegisterConstructionSyntax
  | ContractListFieldSyntax
  | InputSourceSyntax
  | WorkflowFragmentSyntax
  | ContractOptionalFieldSyntax
  | ContractEnvelopeDiscriminatorSyntax
  | GroupedReadModelSyntax
  | NaturalWrapperSyntax
  deriving stock (Eq, Ord, Show)

languageVersionsSupportingFeature :: LanguageFeature -> [LanguageVersion]
languageVersionsSupportingFeature feature =
  [ (.version) definition
  | definition <- NE.toList languageRegistry,
    syntaxProfileSupportsFeature ((.syntaxProfile) definition) feature
  ]

languageSupportsFeature :: LanguageVersion -> LanguageFeature -> Bool
languageSupportsFeature version feature =
  maybe False (\definition -> syntaxProfileSupportsFeature ((.syntaxProfile) definition) feature) (lookupLanguageDefinition version)

effectiveLanguageVersion :: SourceLanguage -> LanguageVersion
effectiveLanguageVersion _ = currentStableLanguageVersion

instance ToJSON SourceLanguage where
  toJSON sourceLanguage =
    object
      [ "sourceForm" .= declaredSourceForm,
        "declaredLanguageVersion" .= Just (effectiveLanguageVersion sourceLanguage),
        "effectiveLanguageVersion" .= effectiveLanguageVersion sourceLanguage
      ]

instance FromJSON SourceLanguage where
  parseJSON = withObject "SourceLanguage" $ \fields -> do
    sourceForm <- fields .: "sourceForm"
    declared <- fields .:? "declaredLanguageVersion"
    effective <- fields .: "effectiveLanguageVersion"
    case (sourceForm :: Text, declared) of
      ("legacy-unversioned", _) -> fail retiredLedgerLanguage
      ("declared", Just version)
        | effective /= version -> fail "declared and effective language versions must match"
        | version /= currentStableLanguageVersion -> fail retiredLedgerLanguage
        | otherwise -> pure (DeclaredLanguage noLoc)
      ("declared", Nothing) -> fail "declared source must include declaredLanguageVersion"
      (other, _) -> fail ("unknown source form: " <> T.unpack other)

retiredLedgerLanguage :: String
retiredLedgerLanguage =
  "unsupported source language in ledger; use keiro-dsl 0.27.0.0 to migrate the ledger before regenerating"

-- | Stable codes for language selection and language-specific syntax failures.
data SourceLanguageErrorCode
  = InvalidLanguageVersion
  | UnsupportedLanguageVersion
  | RetiredLanguageVersion
  | MissingLanguageDeclaration
  | DuplicateLanguagePreamble
  | MisplacedLanguagePreamble
  | LanguageFeatureRequiresVersion
  | ProcessReactionsRequired
  | ReadModelGroupRequired
  deriving stock (Eq, Ord, Show)

sourceLanguageErrorCodeText :: SourceLanguageErrorCode -> Text
sourceLanguageErrorCodeText = T.pack . show

-- | A source-selection failure with the original member-local source line.
data SourceLanguageDiagnostic = SourceLanguageDiagnostic
  { errorCode :: !SourceLanguageErrorCode,
    source :: !FilePath,
    loc :: !Loc,
    token :: !(Maybe Text),
    declaredVersion :: !(Maybe LanguageVersion),
    supportedVersions :: !(NonEmpty LanguageVersion)
  }
  deriving stock (Eq, Show)

renderSourceLanguageDiagnostic :: SourceLanguageDiagnostic -> Text
renderSourceLanguageDiagnostic diagnostic =
  T.pack ((.source) diagnostic)
    <> ":"
    <> T.pack (show line)
    <> ":1: error ["
    <> sourceLanguageErrorCodeText code
    <> "]: "
    <> sourceLanguageDiagnosticMessage diagnostic
  where
    Loc line = (.loc) diagnostic
    code = (.errorCode) diagnostic

sourceLanguageDiagnosticMessage :: SourceLanguageDiagnostic -> Text
sourceLanguageDiagnosticMessage diagnostic = detail
  where
    code = (.errorCode) diagnostic
    supported = T.intercalate ", " (map languageVersionText (NE.toList ((.supportedVersions) diagnostic)))
    token = maybe "<missing>" id ((.token) diagnostic)
    detail = case code of
      InvalidLanguageVersion ->
        "invalid language preamble; expected `language keiro-dsl <positive-decimal>`, found `"
          <> token
          <> "`"
      UnsupportedLanguageVersion ->
        "declared keiro-dsl language version "
          <> maybe token languageVersionText ((.declaredVersion) diagnostic)
          <> " is unsupported; supported versions: "
          <> supported
      RetiredLanguageVersion ->
        "keiro-dsl language version "
          <> token
          <> " is retired. Use keiro-dsl 0.27.0.0 to compare and migrate the source to `language keiro-dsl 6` before retrying"
      MissingLanguageDeclaration ->
        "source must start with `language keiro-dsl 6`. Use keiro-dsl 0.27.0.0 to migrate an unversioned source before retrying"
      DuplicateLanguagePreamble ->
        "duplicate language preamble; exactly one may appear before `context`"
      MisplacedLanguagePreamble ->
        "misplaced language preamble; it must be the first significant clause before `context`"
      ProcessReactionsRequired ->
        "this language requires a `reactions` block for every process"
      ReadModelGroupRequired ->
        "this language requires `group =` for every readmodel"
      LanguageFeatureRequiresVersion ->
        "selected syntax requires keiro-dsl language version "
          <> languageVersionText requiredVersion
          <> "; selected version "
          <> maybe token languageVersionText ((.declaredVersion) diagnostic)
        where
          requiredVersion = NE.head ((.supportedVersions) diagnostic)

-- | A parsed document with its source declaration preserved beside its graph.
data ParsedSource = ParsedSource
  { sourceLanguage :: !SourceLanguage,
    spec :: !Spec
  }
  deriving stock (Eq, Show)

-- | The parse boundary distinguishes source selection from body grammar errors.
data ParseFailure
  = SourceLanguageFailure !SourceLanguageDiagnostic
  | BodyGrammarFailure !Text
  deriving stock (Eq, Show)

renderParseFailure :: ParseFailure -> Text
renderParseFailure (SourceLanguageFailure diagnostic) = renderSourceLanguageDiagnostic diagnostic
renderParseFailure (BodyGrammarFailure message) = message
