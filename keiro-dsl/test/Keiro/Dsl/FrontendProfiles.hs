module Keiro.Dsl.FrontendProfiles (frontendProfilesSpec) where

import Control.Monad (forM_)
import Data.List (tails)
import Data.List.NonEmpty qualified as NE
import Data.Text (Text)
import Data.Text qualified as T
import Keiro.Dsl.ConformanceBaseline (readRepoText)
import Keiro.Dsl.Frontend
import Keiro.Dsl.LanguageVersion
import Keiro.Dsl.Parser (parseSource)
import Keiro.Dsl.SemanticContract
import Keiro.Dsl.Source
import Keiro.Dsl.Syntax
import Test.Hspec
import Prelude hiding (span)

frontendProfilesSpec :: SpecWith ()
frontendProfilesSpec = do
  describe "FrontendProfiles: released language profiles" $ do
    it "pins each released syntax profile, predecessor, and runtime contract explicitly" $ do
      map definitionRow (NE.toList languageRegistry)
        `shouldBe` [ (1, Nothing, "keiro-dsl/syntax-profile/1", "keiro-dsl/runtime-semantics/1"),
                     (2, Just 1, "keiro-dsl/syntax-profile/2", "keiro-dsl/runtime-semantics/1"),
                     (3, Just 2, "keiro-dsl/syntax-profile/2", "keiro-dsl/runtime-semantics/2"),
                     (4, Just 3, "keiro-dsl/syntax-profile/3", "keiro-dsl/runtime-semantics/3"),
                     (5, Just 4, "keiro-dsl/syntax-profile/4", "keiro-dsl/runtime-semantics/4"),
                     (6, Just 5, "keiro-dsl/syntax-profile/5", "keiro-dsl/runtime-semantics/5")
                   ]
      map definitionCapabilities (NE.toList languageRegistry)
        `shouldBe` [ [],
                     [],
                     [GeneratedIdDomainTypeIdV7, NominalEqualityV2],
                     [GeneratedIdDomainTypeIdV7, NominalEqualityV2, ContractIdDomainTypeIdV7, StrictSpecSurfaceValidation],
                     [GeneratedIdDomainTypeIdV7, NominalEqualityV2, ContractIdDomainTypeIdV7, StrictSpecSurfaceValidation, ProjectionCatalogRuntime, TypedDomainCommandOutcomes, SeparatedProjectionQueryPolicy],
                     [GeneratedIdDomainTypeIdV7, NominalEqualityV2, ContractIdDomainTypeIdV7, StrictSpecSurfaceValidation, ProjectionCatalogRuntime, TypedDomainCommandOutcomes, SeparatedProjectionQueryPolicy, DelegatedInboxRuntime, StructuralNominalLeaves, BareStructuralMappings, CalendarDayMappings, TextSetMappings, RefinedBase16Mappings, ExplicitIdAdmissionDomains, StructuralEnumEqualityGuards]
                   ]
      map (runtimeProfileFoldSegments . (.runtimeSemanticsProfile)) (NE.toList languageRegistry)
        `shouldBe` [ [],
                     [],
                     ["semantic-contract:keiro-dsl/runtime-semantics/2"],
                     ["semantic-contract:keiro-dsl/runtime-semantics/2"],
                     ["semantic-contract:keiro-dsl/projection-catalog/1", "semantic-contract:keiro-dsl/runtime-semantics/2"],
                     ["semantic-contract:keiro-dsl/projection-catalog/1", "semantic-contract:keiro-dsl/runtime-semantics/2"]
                   ]
      map (.support) (NE.toList languageRegistry)
        `shouldBe` [CompatibilityOnly, CompatibilityOnly, CompatibilityOnly, CompatibilityOnly, CompatibilityOnly, Stable]
      map (.maturity) (NE.toList languageRegistry)
        `shouldBe` [PublishedLanguage, PublishedLanguage, PublishedLanguage, PublishedLanguage, PublishedLanguage, PublishedLanguage]
      map (.lifecycle) (NE.toList languageRegistry)
        `shouldBe` [DeprecatedLanguage, DeprecatedLanguage, DeprecatedLanguage, DeprecatedLanguage, DeprecatedLanguage, CurrentLanguage]
      currentStableLanguageVersion `shouldBe` version 6
      currentAuthoringLanguageVersion `shouldBe` version 6
      languageSupportForVersion (version 1) `shouldBe` Just CompatibilityOnly
      languageSupportForVersion (version 2) `shouldBe` Just CompatibilityOnly
      languageSupportForVersion (version 3) `shouldBe` Just CompatibilityOnly
      languageSupportForVersion (version 4) `shouldBe` Just CompatibilityOnly
      languageSupportForVersion (version 5) `shouldBe` Just CompatibilityOnly
      languageSupportForVersion (version 6) `shouldBe` Just Stable
      languageSupportForVersion (version 999999) `shouldBe` Nothing
      [definition.version | definition <- NE.toList languageRegistry, (.support) definition == Stable]
        `shouldBe` [currentStableLanguageVersion]
      [definition.version | definition <- NE.toList languageRegistry, (.support) definition == Candidate]
        `shouldBe` []
      (NE.last languageRegistry).version `shouldBe` currentAuthoringLanguageVersion
      (.predecessor) (NE.last languageRegistry) `shouldBe` Just (version 5)
      forM_ (adjacent (NE.toList languageRegistry)) $ \(predecessor, successor) ->
        forM_ allRuntimeCapabilities $ \capability ->
          runtimeProfileHasCapability ((.runtimeSemanticsProfile) predecessor) capability
            `shouldSatisfy` \wasSupported ->
              not wasSupported
                || runtimeProfileHasCapability ((.runtimeSemanticsProfile) successor) capability
      forM_ allFeatures $ \feature -> do
        let minimumVersion = case feature of
              ProjectionCatalogSyntax -> version 5
              ExternalReadContractSyntax -> version 5
              MappedConsumerSurfaceSyntax -> version 5
              DomainCommandOutcomeSyntax -> version 5
              DeclarativeRouterSelectionSyntax -> version 5
              SeparatedProjectionQueryPolicySyntax -> version 5
              MappedRegisterConstructionSyntax -> version 6
              DelegatedInboxSyntax -> version 6
              ProcessReactionSyntax -> version 6
              InputSourceSyntax -> version 6
              WorkflowFragmentSyntax -> version 6
              WorkqueueFifoHeadsSyntax -> version 6
              ContractDeclaredIdSyntax -> version 6
              ContractListFieldSyntax -> version 6
              ContractOptionalFieldSyntax -> version 6
              ContractEnvelopeDiscriminatorSyntax -> version 6
              GroupedReadModelSyntax -> version 6
              KeyedMapSyntax -> version 6
              BareStructuralMappingSyntax -> version 6
              CalendarDaySyntax -> version 6
              TextSetSyntax -> version 6
              RefinedBase16Syntax -> version 6
              ExplicitIdAdmissionDomainSyntax -> version 6
              FieldAliasSyntax -> version 4
              _ -> version 2
        languageFeatureMinimumVersion feature `shouldBe` minimumVersion
        forM_ [1, 2, 3, 4, 5, 6] $ \versionNumber ->
          languageSupportsFeature (version versionNumber) feature
            `shouldBe` (version versionNumber >= minimumVersion)

    it "requires reactions and a projection group only in Language 6" $ do
      let cases =
            [ ("language-6-process-reactions-required.keiro", ProcessReactionsRequired),
              ("language-6-readmodel-group-required.keiro", ReadModelGroupRequired)
            ]
      forM_ cases $ \(fixture, expectedCode) -> do
        source <- readRepoText ("keiro-dsl/test/fixtures/" <> fixture)
        case parseSurfaceSource fixture source of
          Left failure -> do
            failure.code `shouldBe` SourceLanguageError expectedCode
            failure.phase `shouldBe` BodyParsingPhase
            startLine failure.span `shouldBe` 4
          Right _ -> expectationFailure ("expected refusal for " <> fixture)
        parseSource fixture (T.replace "language keiro-dsl 6" "language keiro-dsl 5" source)
          `shouldSatisfy` either (const False) (const True)

    it "does not infer a profile or runtime contract for an unregistered sentinel" $ do
      lookupLanguageDefinition (version 999999) `shouldBe` Nothing
      effectiveLanguageContractForVersion (version 999999) `shouldBe` Nothing
      forM_ allFeatures $ \feature -> languageSupportsFeature (version 999999) feature `shouldBe` False
      languageVersionPolicy <- readRepoText "keiro-dsl/src/Keiro/Dsl/LanguageVersion.hs"
      semanticPolicy <- readRepoText "keiro-dsl/src/Keiro/Dsl/SemanticContract.hs"
      languageVersionPolicy `shouldNotSatisfy` T.isInfixOf "version >="
      semanticPolicy `shouldNotSatisfy` T.isInfixOf "version >="

    it "keeps runtime identifier strings out of semantic gates" $ do
      forM_
        [ "keiro-dsl/src/Keiro/Dsl/IdDomain.hs",
          "keiro-dsl/src/Keiro/Dsl/NominalType.hs",
          "keiro-dsl/src/Keiro/Dsl/Validate.hs"
        ]
        $ \path -> do
          policy <- readRepoText path
          policy `shouldNotSatisfy` T.isInfixOf "keiro-dsl/runtime-semantics/"

    it "parses every supported feature marker under the current profile" $ do
      forM_ featureCases $ \FeatureCase {feature, marker, body} -> do
        languageSupportsFeature currentStableLanguageVersion feature `shouldBe` True
        case parseSurfaceSource "current-profile.keiro" (preamble 6 <> body) of
          Left failure -> expectationFailure (T.unpack (marker <> ": " <> renderFrontendFailure failure))
          Right _ -> pure ()

    it "checks every real feature marker against the predecessor profiles" $ do
      forM_ featureCases $ \FeatureCase {feature, marker, body} ->
        forM_ [1, 2, 3, 4, 5] $ \versionNumber -> do
          let sourceName = "profile-" <> show versionNumber <> ".keiro"
              source = preamble versionNumber <> body
          case (languageSupportsFeature (version versionNumber) feature, parseSurfaceSource sourceName source) of
            (False, Left FrontendFailure {phase, code, span, supportedVersions}) -> do
              phase `shouldBe` BodyParsingPhase
              code `shouldBe` SourceLanguageError LanguageFeatureRequiresVersion
              spanText source span `shouldBe` marker
              supportedVersions `shouldBe` languageVersionsSupportingFeature feature
              languageSupportsFeature (version versionNumber) feature `shouldBe` False
            (False, result) -> expectationFailure ("expected feature refusal, got " <> show result)
            (True, Right _) -> languageSupportsFeature (version versionNumber) feature `shouldBe` True
            (True, Left failure) -> expectationFailure (T.unpack (renderFrontendFailure failure))

    it "keeps feature spellings inert in comments, strings, wire keys, and identifiers" $ do
      inertBody <- readRepoText "keiro-dsl/test/fixtures/language-identifier-v1.keiro"
      forM_ [1, 2, 3, 4, 5, 6] $ \versionNumber ->
        parseSurfaceSource ("inert-" <> show versionNumber <> ".keiro") (preamble versionNumber <> inertBody)
          `shouldSatisfy` isRight

  describe "FrontendProfiles: frontend diagnostics" $ do
    it "classifies malformed and unsupported preambles at source selection with exact spans" $ do
      assertSourceSelection InvalidLanguageVersion "language keiro-dsl nope\ncontext malformed\n" "language keiro-dsl nope"
      assertSourceSelection UnsupportedLanguageVersion "language keiro-dsl 999999\ncontext unregistered\n" "language keiro-dsl 999999"

    it "reports ordinary body syntax with expected items and a point span" $ do
      let source = "language keiro-dsl 6\ncontext body\nlayout\n"
      case parseSurfaceSource "body.keiro" source of
        Left FrontendFailure {phase, code, span = SourceSpan {start, end}, message, expected} -> do
          phase `shouldBe` BodyParsingPhase
          code `shouldBe` BodySyntaxError
          start `shouldBe` end
          message `shouldSatisfy` T.isInfixOf "unexpected end of input"
          expected `shouldSatisfy` (not . null)
        other -> expectationFailure ("expected structured body failure, got " <> show other)

    it "reports an incomplete typed expression before the next transition clause" $ do
      case parseSurfaceSource "expression.keiro" invalidExpressionSource of
        Left failure -> do
          failure.code `shouldBe` BodySyntaxError
          startLine failure.span `shouldBe` 10
          failure.message `shouldSatisfy` T.isInfixOf "unexpected reserved word goto"
        Right _ -> expectationFailure "expected a body syntax failure"

    it "converts lowering refusals into the common phase/code/span model" $ do
      surface <- parseRight "owned.keiro" "language keiro-dsl 6\ncontext owned\n"
      let corrupted = case surface of
            SurfaceSource {source, language, preamble = sourcePreamble, spec = Located {span = SourceSpan {start, end}, value}} ->
              SurfaceSource
                { source,
                  language,
                  preamble = sourcePreamble,
                  spec = Located {span = SourceSpan {source = "other.keiro", start, end}, value}
                }
      case lowerSurfaceSource corrupted of
        Left lowering@LoweringFailure {span = loweringSpan} ->
          case frontendFailureFromLowering lowering of
            FrontendFailure {phase, code, span} -> do
              phase `shouldBe` LoweringPhase
              code `shouldBe` LoweringError SourceNameMismatch
              span `shouldBe` loweringSpan
        Right _ -> expectationFailure "expected lowering refusal"

    it "keeps structured and public parse failure rendering byte-identical" $ do
      forM_
        [ "language keiro-dsl nope\ncontext malformed\n",
          "language keiro-dsl 999999\ncontext unregistered\n",
          preamble 1 <> featureBody TypedAggregateExpressionSyntax,
          "language keiro-dsl 6\ncontext\n"
        ]
        $ \source -> case (parseSurfaceSource "compat.keiro" source, parseSource "compat.keiro" source) of
          (Left frontendFailure, Left compatibilityFailure) ->
            renderFrontendFailure frontendFailure `shouldBe` renderParseFailure compatibilityFailure
          other -> expectationFailure ("expected matching failures, got " <> show other)

invalidExpressionSource :: Text
invalidExpressionSource =
  T.unlines
    [ "language keiro-dsl 6",
      "context svc",
      "aggregate Thing",
      "  regs",
      "    value Int = 0",
      "  states Open",
      "  command Move { amount:Int }",
      "  Open -- Move -->",
      "    guard cmd.amount +",
      "    goto Open"
    ]

data FeatureCase = FeatureCase
  { feature :: !LanguageFeature,
    marker :: !Text,
    body :: !Text
  }

featureCases :: [FeatureCase]
featureCases =
  [ FeatureCase ExplicitIdAdmissionDomainSyntax "domain" (featureBody ExplicitIdAdmissionDomainSyntax),
    FeatureCase NominalBindingSyntax "using" (featureBody NominalBindingSyntax),
    FeatureCase IntegerScalarSyntax "Integer" (featureBody IntegerScalarSyntax),
    FeatureCase TypedAggregateExpressionSyntax "cmd." (featureBody TypedAggregateExpressionSyntax),
    FeatureCase ExplicitTransitionImplementationSyntax "implementation hole" (featureBody ExplicitTransitionImplementationSyntax),
    FeatureCase FieldAliasSyntax "haskell" (featureBody FieldAliasSyntax),
    FeatureCase ProjectionCatalogSyntax "target" (featureBody ProjectionCatalogSyntax),
    FeatureCase ExternalReadContractSyntax "external-read" (featureBody ExternalReadContractSyntax),
    FeatureCase DomainCommandOutcomeSyntax "domain-outcomes" (featureBody DomainCommandOutcomeSyntax),
    FeatureCase DomainCommandOutcomeSyntax "outcome" domainOutcomeClauseFeatureBody,
    FeatureCase MappedConsumerSurfaceSyntax ":" mappedQueueFeatureBody,
    FeatureCase MappedConsumerSurfaceSyntax "query" mappedQueryFeatureBody,
    FeatureCase DeclarativeRouterSelectionSyntax "declarative" declarativeRouterFeatureBody,
    FeatureCase SeparatedProjectionQueryPolicySyntax "freshness" separatedProjectionQueryPolicyBody,
    FeatureCase DelegatedInboxSyntax "idempotence" delegatedInboxFeatureBody,
    FeatureCase ProcessReactionSyntax "reactions" processReactionFeatureBody,
    FeatureCase InputSourceSyntax "from" (featureBody InputSourceSyntax),
    FeatureCase WorkflowFragmentSyntax "fragment" (featureBody WorkflowFragmentSyntax),
    FeatureCase WorkflowFragmentSyntax "extension" extensionFeatureBody,
    FeatureCase WorkqueueFifoHeadsSyntax "fifo-heads" (featureBody WorkqueueFifoHeadsSyntax),
    FeatureCase ContractDeclaredIdSyntax "ProfileId" (featureBody ContractDeclaredIdSyntax),
    FeatureCase ContractListFieldSyntax "List" (featureBody ContractListFieldSyntax),
    FeatureCase ContractOptionalFieldSyntax "Optional" (featureBody ContractOptionalFieldSyntax),
    FeatureCase ContractEnvelopeDiscriminatorSyntax "from" (featureBody ContractEnvelopeDiscriminatorSyntax),
    FeatureCase BareStructuralMappingSyntax "value" (featureBody BareStructuralMappingSyntax),
    FeatureCase CalendarDaySyntax "Day" (featureBody CalendarDaySyntax),
    FeatureCase TextSetSyntax "Set" (featureBody TextSetSyntax),
    FeatureCase RefinedBase16Syntax "refined" (featureBody RefinedBase16Syntax)
  ]

extensionFeatureBody :: Text
extensionFeatureBody =
  T.unlines
    [ "context profile",
      "workflow Host",
      "  name \"profile.host\"",
      "  in Input",
      "  out Output",
      "  id from input via inputId",
      "  body",
      "    extension main"
    ]

featureBody :: LanguageFeature -> Text
featureBody = \case
  GroupedReadModelSyntax -> featureBody SeparatedProjectionQueryPolicySyntax
  MappedRegisterConstructionSyntax -> T.unlines ["context profile", "aggregate Counter", "  regs count Int = 0", "  states Open", "  command Add { amount:Int }", "  event Added = fields(Add)", "  Open -- Add --> write count := mapped(cmd.amount) ; emit Added ; goto Open"]
  ExplicitIdAdmissionDomainSyntax -> T.unlines ["context profile", "id ProfileId prefix=profile domain=typeid-v5-or-v7"]
  NominalBindingSyntax -> T.unlines ["context profile", "id ProfileId prefix=profile using {}"]
  IntegerScalarSyntax -> T.unlines ["context profile", "aggregate Counter", "  regs", "    count Integer = 0", "  states Open"]
  TypedAggregateExpressionSyntax ->
    T.unlines
      [ "context profile",
        "aggregate Counter",
        "  regs",
        "    count Int = 0",
        "  states Open",
        "  command Add { amount:Int }",
        "  event Added = fields(Add)",
        "  Open -- Add --> guard cmd.amount == reg.count ; emit Added ; goto Open"
      ]
  ExplicitTransitionImplementationSyntax ->
    T.unlines
      [ "context profile",
        "aggregate Counter",
        "  regs",
        "  states Open",
        "  command Tick {}",
        "  event Ticked = fields(Tick)",
        "  Open -- Tick --> implementation hole ; emit Ticked ; goto Open"
      ]
  FieldAliasSyntax ->
    T.unlines
      [ "context profile",
        "aggregate Profile",
        "  regs",
        "  states Open",
        "  command Rename { type haskell payloadType as \"type\":Text }"
      ]
  ProjectionCatalogSyntax ->
    T.unlines
      [ "context profile",
        "target profile_view {",
        "  schema = \"public\"",
        "  table = \"profile_view\"",
        "  reset = preserve",
        "}"
      ]
  ExternalReadContractSyntax ->
    T.unlines
      [ "context profile",
        "external-read profile_reader {",
        "  version = 1",
        "  query = profiles",
        "  result-schema = \"app_contract\"",
        "  result-type = \"profile_row_v1\"",
        "  compatible-revisions = [ profiles_v1 ]",
        "  surface-generation = 1",
        "}"
      ]
  MappedConsumerSurfaceSyntax -> mappedQueueFeatureBody
  DomainCommandOutcomeSyntax ->
    T.unlines
      [ "context profile",
        "aggregate Profile",
        "  domain-outcomes rejection=ProfileRejection no-op=ProfileNoOp",
        "  regs",
        "  states Open"
      ]
  DeclarativeRouterSelectionSyntax -> declarativeRouterFeatureBody
  SeparatedProjectionQueryPolicySyntax -> separatedProjectionQueryPolicyBody
  DelegatedInboxSyntax -> delegatedInboxFeatureBody
  ProcessReactionSyntax -> processReactionFeatureBody
  InputSourceSyntax -> T.replace "input ProfileInput :" "input ProfileInput from intake profilesInbox event ProfileChanged :" declarativeRouterFeatureBody
  WorkflowFragmentSyntax -> T.unlines ["context profile", "fragment Pack", "  name \"pack\"", "  of \"profile.host\" at main", "  body", "    step inspect -> Result"]
  WorkqueueFifoHeadsSyntax ->
    T.unlines
      [ "context profile",
        "workqueue profile_jobs {",
        "  queue logical = \"profile.jobs\"",
        "  derive physical = \"profile_jobs\" dlq = \"profile_jobs_dlq\" table = \"pgmq.q_profile_jobs\"",
        "  ordering fifo-heads",
        "  group key from profileId via raw",
        "  payload ProfileJob { profileId -> \"profile_id\" text required }",
        "  retry maxRetries = 3 delay = 5s dlq = on",
        "  disposition { storeFailure -> retry 5s commandRejected -> deadLetter decodeFailure -> deadLetter onCodecReject -> deadLetter }",
        "}"
      ]
  ContractListFieldSyntax -> T.replace "profileId: ProfileId" "profileIds: List ProfileId" (featureBody ContractDeclaredIdSyntax)
  -- Literal scalars only, so the declared-ID gate cannot fire first.
  ContractOptionalFieldSyntax -> T.replace "id ProfileId prefix=profile\n" "" (T.replace "profileId: ProfileId" "note: Optional text" (featureBody ContractDeclaredIdSyntax))
  ContractEnvelopeDiscriminatorSyntax -> T.replace "id ProfileId prefix=profile\n" "" (T.replace "profileId: ProfileId" "profileId: typeid \"profile\"" (T.replace "discriminator kind" "discriminator from envelope" (featureBody ContractDeclaredIdSyntax)))
  ContractDeclaredIdSyntax ->
    T.unlines
      [ "context profile",
        "id ProfileId prefix=profile",
        "contract profiles {",
        "  schemaVersion 1",
        "  discriminator kind",
        "  topic events \"profiles.events\"",
        "  event ProfileChanged on events { profileId: ProfileId }",
        "}"
      ]
  BareStructuralMappingSyntax ->
    T.unlines
      [ "context profile",
        "mapped structural value OptionalLabel {",
        "  haskell package=profile module=Example.Profile type=OptionalLabel",
        "  binding = \"Example.Profile.optionalLabelBinding\"",
        "  binding-version = \"1\"",
        "  canonical-type = \"example.OptionalLabel.v1\"",
        "  fixtures = \"Example.Profile.optionalLabelFixtures\"",
        "  wire Optional Text",
        "}"
      ]
  CalendarDaySyntax ->
    T.unlines
      [ "context profile",
        "mapped structural record ProfileDay {",
        "  haskell package=profile module=Example.Profile type=ProfileDay",
        "  binding = \"Example.Profile.profileDayBinding\"",
        "  binding-version = \"1\"",
        "  canonical-type = \"example.ProfileDay.v1\"",
        "  fixtures = \"Example.Profile.profileDayFixtures\"",
        "  wire object constructor=ProfileDay unknown-fields=reject {",
        "    day as \"day\" : Day required",
        "  }",
        "}"
      ]
  TextSetSyntax ->
    T.unlines
      [ "context profile",
        "mapped structural record ProfileLabels {",
        "  haskell package=profile module=Example.Profile type=ProfileLabels",
        "  binding = \"Example.Profile.profileLabelsBinding\"",
        "  binding-version = \"1\"",
        "  canonical-type = \"example.ProfileLabels.v1\"",
        "  fixtures = \"Example.Profile.profileLabelsFixtures\"",
        "  wire object constructor=ProfileLabels unknown-fields=reject {",
        "    labels as \"labels\" : Set Text required",
        "  }",
        "}"
      ]
  RefinedBase16Syntax ->
    T.unlines
      [ "context profile",
        "mapped refined ProfileHash {",
        "  haskell package=profile module=Example.Profile type=ProfileHash",
        "  binding = \"Example.Profile.profileHashBinding\"",
        "  binding-version = \"1\"",
        "  canonical-type = \"example.ProfileHash.v1\"",
        "  fixtures = \"Example.Profile.profileHashFixtures\"",
        "  wire base16-bytes",
        "}"
      ]
  KeyedMapSyntax ->
    T.unlines
      [ "context profile",
        "id ProfileId prefix=profile",
        "mapped structural record ProfileMap {",
        "  haskell Example.ProfileMap ProfileMap",
        "  binding Example.ProfileMap.profileMapBinding version=1",
        "  canonical example.ProfileMap.v1",
        "  fixtures Example.ProfileMap.profileMapFixtures",
        "  entries as \"entries\" : Map[ProfileId] Text required",
        "}"
      ]

allFeatures :: [LanguageFeature]
allFeatures = [GroupedReadModelSyntax, InputSourceSyntax, WorkflowFragmentSyntax, MappedRegisterConstructionSyntax, ContractListFieldSyntax, ContractOptionalFieldSyntax, ContractEnvelopeDiscriminatorSyntax, ExplicitIdAdmissionDomainSyntax, NominalBindingSyntax, IntegerScalarSyntax, TypedAggregateExpressionSyntax, ExplicitTransitionImplementationSyntax, FieldAliasSyntax, ProjectionCatalogSyntax, ExternalReadContractSyntax, MappedConsumerSurfaceSyntax, DomainCommandOutcomeSyntax, DeclarativeRouterSelectionSyntax, SeparatedProjectionQueryPolicySyntax, DelegatedInboxSyntax, ProcessReactionSyntax, WorkqueueFifoHeadsSyntax, ContractDeclaredIdSyntax, KeyedMapSyntax, BareStructuralMappingSyntax, CalendarDaySyntax, TextSetSyntax, RefinedBase16Syntax]

processReactionFeatureBody :: Text
processReactionFeatureBody =
  T.unlines
    [ "context profile",
      "process ProfileReaction",
      "  name \"profile-reaction\"",
      "  reactions version 1",
      "  input ProfileChanged { profileId:Text }",
      "  correlate input.profileId via idText",
      "  saga ProfileSaga category \"profileSaga\"",
      "  target Profile",
      "  projections [ ]",
      "  on ProfileChanged",
      "    no-action",
      "  dispatch-id strategy=uuidv5 from=(name, correlationId, sourceEventId, targetStreamName, occurrence)",
      "  rejected => halt",
      "  poison => halt"
    ]

delegatedInboxFeatureBody :: Text
delegatedInboxFeatureBody =
  T.unlines
    [ "context profile",
      "intake ProfileInbox {",
      "  contract ProfileContract",
      "  topic profiles",
      "  accept ProfileChanged",
      "  dedupe key messageId policy PreferIntegrationMessageId",
      "  idempotence delegated",
      "  decode { envelope strict-required lenient-optional body strict schemaVersion == 1 }",
      "  disposition { }",
      "}"
    ]

separatedProjectionQueryPolicyBody :: Text
separatedProjectionQueryPolicyBody =
  T.unlines
    [ "context profile",
      "readmodel profiles {",
      "  table = \"profiles\"",
      "  schema = \"public\"",
      "  columns {}",
      "  version = 1",
      "  shape = \"fixture\"",
      "  freshness = immediate",
      "  group = profile_group",
      "  targets = [ profile_view ]",
      "}"
    ]

declarativeRouterFeatureBody :: Text
declarativeRouterFeatureBody =
  T.unlines
    [ "context profile",
      "router ProfileRouter",
      "  name \"profile-router\"",
      "  input ProfileInput : ProfileInput",
      "  key input.profileId",
      "  resolve declarative {",
      "    identity = \"profile-selection\"",
      "    version = 1",
      "    query = read-model profiles with input",
      "    where = row.enabled == true",
      "    recipient = row.profileId",
      "    order = target-stream",
      "    dedupe = target-stream",
      "    max-recipients = 1",
      "    empty => ack",
      "    failure => retry",
      "    redelivery = stable-union",
      "    partial = retain-successes",
      "  }",
      "  target Profile",
      "  projections []",
      "  dispatch-each RefreshProfile { profileId=row.profileId }",
      "    on-appended AckOk ; on-duplicate AckOk ; on-failed Retry",
      "  dispatch-id strategy=uuidv5 from=(name, key, sourceEventId, targetStreamName, occurrence)",
      "  rejected => deadLetter",
      "  poison => halt"
    ]

domainOutcomeClauseFeatureBody :: Text
domainOutcomeClauseFeatureBody =
  T.unlines
    [ "context profile",
      "aggregate Profile",
      "  regs",
      "  states Open",
      "  command Touch {}",
      "  event Touched = fields(Touch)",
      "  Open -- Touch --> outcome accepted ; emit Touched ; goto Open"
    ]

mappedQueueFeatureBody :: Text
mappedQueueFeatureBody =
  T.unlines
    [ "context profile",
      "workqueue jobs {",
      "  queue logical = \"profile-jobs\"",
      "  derive physical = \"profile-jobs\"",
      "    dlq = \"profile-jobs_dlq\"",
      "    table = \"q_profile-jobs\"",
      "  payload JobPayload {",
      "    jobData -> \"payload\" : JobPayload",
      "  }",
      "  retry maxRetries = 3 delay = 1s dlq = on",
      "  disposition {",
      "    storeFailure -> retry 1s",
      "    commandRejected -> ackOk",
      "    decodeFailure -> deadLetter",
      "    onCodecReject -> deadLetter",
      "  }",
      "}"
    ]

mappedQueryFeatureBody :: Text
mappedQueryFeatureBody =
  T.unlines
    [ "context profile",
      "readmodel profiles {",
      "  table = \"profiles\"",
      "  schema = \"public\"",
      "  columns {}",
      "  query input = ProfileLookup",
      "  query result = Optional ProfileSummary",
      "  version = 1",
      "  shape = \"fixture\"",
      "  freshness = immediate",
      "  group = profile_group",
      "  targets = [ profile_view ]",
      "}"
    ]

allRuntimeCapabilities :: [RuntimeCapability]
allRuntimeCapabilities = [minBound .. maxBound]

definitionCapabilities :: LanguageDefinition -> [RuntimeCapability]
definitionCapabilities definition =
  [ capability
  | capability <- allRuntimeCapabilities,
    runtimeProfileHasCapability ((.runtimeSemanticsProfile) definition) capability
  ]

adjacent :: [a] -> [(a, a)]
adjacent values = [(left, right) | left : right : _ <- tails values]

preamble :: Int -> Text
preamble versionNumber = "language keiro-dsl " <> T.pack (show versionNumber) <> "\n"

version :: Int -> LanguageVersion
version number = maybe (error "invalid test language version") id (languageVersion (fromIntegral number))

definitionRow :: LanguageDefinition -> (Integer, Maybe Integer, Text, Text)
definitionRow definition =
  ( fromIntegral (languageVersionNumber definition.version),
    fromIntegral . languageVersionNumber <$> (.predecessor) definition,
    syntaxProfileIdentifier ((.syntaxProfile) definition),
    definitionRuntimeSemantics definition
  )

assertSourceSelection :: SourceLanguageErrorCode -> Text -> Text -> Expectation
assertSourceSelection expectedCode source expectedSpan =
  case parseSurfaceSource "selection.keiro" source of
    Left FrontendFailure {phase, code, span} -> do
      phase `shouldBe` SourceSelectionPhase
      code `shouldBe` SourceLanguageError expectedCode
      spanText source span `shouldBe` expectedSpan
    other -> expectationFailure ("expected structured source-selection failure, got " <> show other)

parseRight :: FilePath -> Text -> IO SurfaceSource
parseRight sourceName source =
  case parseSurfaceSource sourceName source of
    Left failure -> expectationFailure (T.unpack (renderFrontendFailure failure)) >> fail "unreachable"
    Right value -> pure value

spanText :: Text -> SourceSpan -> Text
spanText source SourceSpan {start = SourcePoint {offset = startOffset}, end = SourcePoint {offset = endOffset}} =
  T.take (endOffset - startOffset) (T.drop startOffset source)

isRight :: Either a b -> Bool
isRight (Right _) = True
isRight (Left _) = False
