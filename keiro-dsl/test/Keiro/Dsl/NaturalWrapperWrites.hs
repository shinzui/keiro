-- | Checked arithmetic on opted-in Natural wrappers: the opt-in, what the
-- checker refuses, and what the opt-in adds to generated code, obligations and
-- fold identity. The compiled suite @conformance-natural-wrapper-writes@
-- proves the runtime behaviour.
module Keiro.Dsl.NaturalWrapperWrites (naturalWrapperWritesSpec) where

import Control.Exception (bracket)
import Control.Monad (forM, forM_)
import Data.Aeson qualified as Aeson
import Data.ByteString.Lazy qualified as LazyBytes
import Data.List (findIndex)
import Data.List.NonEmpty qualified as NE
import Data.Map.Strict qualified as Map
import Data.Maybe (isJust)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as T (decodeUtf8)
import Data.Text.IO qualified as TIO
import Keiro.Dsl.CanonicalEncoding (canonicalExpr)
import Keiro.Dsl.Diff qualified as Diff
import Keiro.Dsl.ExplainBindings
import Keiro.Dsl.FoldFingerprint
import Keiro.Dsl.Grammar hiding (Spec)
import Keiro.Dsl.LanguageVersion
import Keiro.Dsl.MappedConsumer
import Keiro.Dsl.Parser
import Keiro.Dsl.PrettyPrint
import Keiro.Dsl.ReplayImpact
import Keiro.Dsl.Scaffold
import Keiro.Dsl.ScaffoldRun (scaffoldServiceModules)
import Keiro.Dsl.SemanticContract
import Keiro.Dsl.Validate
import Keiro.Dsl.Workspace qualified as W
import System.Directory (createDirectory, doesDirectoryExist, getTemporaryDirectory, removeDirectoryRecursive, removeFile)
import System.Exit (ExitCode (..))
import System.FilePath ((</>))
import System.IO (hClose, openTempFile)
import System.Process (readProcessWithExitCode)
import Test.Hspec

naturalWrapperWritesSpec :: Spec
naturalWrapperWritesSpec = describe "natural wrapper writes" $ do
  it "adds one syntax feature and no profile, capability or identifier" $ do
    languageVersionsSupportingFeature NaturalWrapperSyntax `shouldBe` [currentStableLanguageVersion]
    syntaxProfileIdentifier ((NE.last languageRegistry).syntaxProfile) `shouldBe` "keiro-dsl/syntax-profile/5"
    runtimeProfileIdentifier ((NE.last languageRegistry).runtimeSemanticsProfile) `shouldBe` "keiro-dsl/runtime-semantics/5"

  it "round-trips the opt-in and the writes through the pretty printer" $ do
    service <- fixture >>= parseChecked
    errors service `shouldBe` []
    let printed = renderSpec (checkedSpec service)
    printed `shouldSatisfy` T.isInfixOf "natural-arithmetic = \"Wrapper.Domain.countWitness\""
    reparsed <- parseChecked ("language keiro-dsl 6\n" <> printed)
    renderSpec (checkedSpec reparsed) `shouldBe` printed
    fingerprint reparsed `shouldBe` fingerprint service

  it "generates checked terms on the named witness only" $ do
    service <- fixture >>= parseChecked
    let transducer = moduleText "Criteria/Transducer.hs" service
    transducer `shouldSatisfy` T.isInfixOf "B.slot @\"criterionCount\" =: K.addNatural Domain.countWitness (B.reg @\"criterionCount\") (K.buildNatural Domain.countWitness (K.lit 1))"
    forM_ ["TApp1", "TApp2", "K.tadd", ".+"] $ \token -> transducer `shouldSatisfy` (not . T.isInfixOf token)

  it "generates no unused import or binder for a wrapper that only a register uses" $ do
    service <- parseChecked (machine [count] ["count Count = initial"] "actor:Text" ["write count := reg.count + 1"])
    errors service `shouldBe` []
    let harness = moduleText "Box/Harness.hs" service
    harness `shouldSatisfy` (not . T.isInfixOf "FixtureCases")
    harness `shouldSatisfy` (not . T.isInfixOf "Wrapper.Bindings")
    sampled <- parseChecked (machine [count] ["count Count = initial"] "more:Count" ["write count := reg.count + cmd.more"])
    let sampledHarness = moduleText "Box/Harness.hs" sampled
    sampledHarness `shouldSatisfy` T.isInfixOf "import Wrapper.Bindings qualified as Bindings"
    sampledHarness `shouldSatisfy` (not . T.isInfixOf "Wrapper.Domain")
    unused <- parseChecked (machine [count] ["count Count = initial"] "" ["write count := reg.count + 1"])
    moduleText "Box/Transducer.hs" unused `shouldSatisfy` T.isInfixOf "\\_d ->"

  it "accepts every operand order and nests both operators" $
    forM_ ["reg.count + 1", "1 + reg.count", "reg.count + cmd.more", "cmd.more + 1 + reg.count", "2 + (cmd.more + 0)", "cmd.more - reg.count", "reg.count - 1", "10 - reg.count", "cmd.more - (reg.count - 1) + 2"] $ \rhs -> do
      service <- parseChecked (machine [count] ["count Count = initial"] "more:Count" ["write count := " <> rhs])
      errors service `shouldBe` []

  it "keeps today's diagnostics when the clause is absent" $
    forM_ [("reg.count + 1", AggregateExpressionWriteTypeMismatch), ("cmd.more - reg.count", AggregateExpressionOperatorUnsupported)] $ \(rhs, wanted) -> do
      service <- parseChecked (T.replace "  natural-arithmetic = \"Wrapper.Domain.countWitness\"\n" "" (machine [count] ["count Count = initial"] "more:Count" ["write count := " <> rhs]))
      codes service `shouldBe` [wanted]

  it "never treats two names over one Haskell type as one domain" $ do
    let twin = T.replace "type=Revision" "type=Count" revision
    forM_ ["reg.count + cmd.revision", "cmd.revision - reg.count"] $ \rhs -> do
      service <- parseChecked (machine [count, twin] ["count Count = initial"] "revision:Revision" ["write count := " <> rhs])
      codes service `shouldBe` [MappedImportConflict, AggregateExpressionWriteTypeMismatch]

  it "distinguishes the operator and the operand order in fold identity" $ do
    identities <- forM ["cmd.more + reg.count", "cmd.more - reg.count", "reg.count - cmd.more", "reg.count + cmd.more"] $ \rhs ->
      fingerprint <$> parseChecked (machine [count] ["count Count = initial"] "more:Count" ["write count := " <> rhs])
    Set.size (Set.fromList (map show identities)) `shouldBe` 4

  it "refuses every other operand at the offending line" $
    forM_ refusedWrites $ \(rhs, wanted) -> do
      let source = machine [count, revision, plain, twoFields] ["count Count = initial", "natural Natural = 0", "plain Plain = initial"] "more:Count revision:Revision number:Natural plain:Plain two:Two" ["write count := " <> rhs]
      service <- parseChecked source
      (rhs, Set.fromList [(diagnosticCodeText diagnostic.code, diagnosticLine diagnostic) | diagnostic <- errors service])
        `shouldBe` (rhs, Set.singleton (diagnosticCodeText wanted, lineOf "write count" source))

  it "builds a floored difference as a named second type" $ do
    let source = gapMachine "as Gap(cmd.target - reg.level)"
    service <- parseChecked source
    errors service `shouldBe` []
    moduleText "Box/Transducer.hs" service `shouldSatisfy` T.isInfixOf "B.slot @\"gap\" =: K.buildNatural Domain.gapWitness (K.tsub (K.readNatural Domain.levelWitness d.target) (K.readNatural Domain.levelWitness (B.reg @\"level\")))"
    let printed = renderSpec (checkedSpec service)
    printed `shouldSatisfy` T.isInfixOf "write gap := as Gap(cmd.target - reg.level)"
    reparsed <- parseChecked ("language keiro-dsl 6\n" <> printed)
    renderSpec (checkedSpec reparsed) `shouldBe` printed
    map (canonicalExpr . snd) (concatMap (.writes) (aggregate service).transitions) `shouldBe` ["as Gap(cmd.target - reg.level)"]

  it "refuses every other use of the result form at the offending line" $ do
    forM_ refusedGaps $ \(rhs, wanted) -> do
      let source = gapMachine rhs
      service <- parseChecked source
      (rhs, Set.fromList [(diagnosticCodeText diagnostic.code, diagnosticLine diagnostic) | diagnostic <- errors service])
        `shouldBe` (rhs, Set.singleton (diagnosticCodeText wanted, lineOf "write gap" source))
    forM_ ["as Gap(as Level(cmd.target - reg.level) - reg.level)", "1 + as Gap(cmd.target - reg.level)", "mapped(as Gap(cmd.target - reg.level))", "as Gap", "as Gap()", "as gap(cmd.target - reg.level)"] $ \rhs ->
      (rhs, isJust (parseFailure (gapMachine rhs))) `shouldBe` (rhs, True)
    guarded <- pure (T.replace "    write gap" "    guard as Gap(cmd.target - reg.level)\n    write gap" (gapMachine "reg.gap"))
    parseFailure guarded `shouldSatisfy` isJust

  it "refuses the result form unless both types opt in" $ do
    let source = gapMachine "as Gap(cmd.target - reg.level)"
        without lower = T.replace ("  natural-arithmetic = \"Wrapper.Domain." <> lower <> "Witness\"\n") "" source
    forM_ [("gap", AggregateExpressionWriteTypeMismatch), ("level", AggregateExpressionOperandTypeMismatch)] $ \(lower, wanted) -> do
      service <- parseChecked (without lower)
      [(diagnostic.code, diagnosticLine diagnostic) | diagnostic <- errors service] `shouldBe` [(wanted, lineOf "write gap" (without lower))]

  it "keeps as usable as a register, field and bare name in writes"
    $ forM_
      [ (register, field, rhs)
      | (register, field, forms) <- [("as", "actor", ["reg.as", "as", "as + 1", "reg.as - as"]), ("others", "as", ["cmd.as", "as", "1 + as"])],
        rhs <- forms
      ]
    $ \(register, field, rhs) -> do
      let payload = field <> if field == "as" then ":Natural" else ":Text"
      service <- parseChecked (machine [count] ["other Natural = 0", register <> " Natural = 0"] payload ["write other := " <> rhs])
      (rhs, codes service) `shouldBe` (rhs, [])

  it "versions both witnesses of the result form in fold identity and impact" $ do
    let source = gapMachine "as Gap(cmd.target - cmd.target)"
    old <- parseChecked source
    forM_ ["gap", "level"] $ \lower -> do
      new <- parseChecked (T.replace (lower <> "Witness") (lower <> "WitnessV2") source)
      errors new `shouldBe` []
      fingerprint new `shouldNotBe` fingerprint old
      replayImpactServices old new `shouldBe` Right (ReplayAffected (Map.singleton "Box" (AggregateImpact (Set.singleton "Moved") True)))
    sameType <- parseChecked (gapMachine "reg.gap - reg.gap")
    fingerprint sameType `shouldNotBe` fingerprint old

  it "opts in no guard and no lift input" $ do
    let guarded = machine [count] ["count Count = initial"] "actor:Text" ["guard reg.count + 1 == reg.count", "write count := reg.count"]
    optedIn <- parseChecked guarded
    without <- parseChecked (T.replace "  natural-arithmetic = \"Wrapper.Domain.countWitness\"\n" "" guarded)
    codes optedIn `shouldBe` [AggregateExpressionOperandTypeMismatch]
    codes optedIn `shouldBe` codes without
    projected <- parseChecked (T.replace "    write count" "    guard reg.count.value + 1 >= 1\n    write count" (machine [count] ["count Count = initial"] "actor:Text" ["write count := reg.count + 1"]))
    errors projected `shouldBe` []

  it "keeps a scalar lift and its projection refusal on an opted-in type" $ do
    let lifted = T.replace "  natural-arithmetic" "  write-lift from Natural { function = \"Wrapper.Lift.count\" version = \"1\" fixtures = \"Wrapper.Lift.countCases\" }\n  natural-arithmetic" count
    forM_
      [ ("mapped(cmd.number + 1)", []),
        ("mapped(reg.count.value + 1)", [AggregateExpressionMappedLiftProjectionUnsupported]),
        ("mapped(reg.count + 1)", [AggregateExpressionOperandTypeMismatch]),
        ("reg.count + 1", [])
      ]
      $ \(rhs, wanted) -> do
        service <- parseChecked (machine [lifted] ["count Count = initial"] "number:Natural" ["write count := " <> rhs])
        (rhs, codes service) `shouldBe` (rhs, wanted)

  it "checks the whole example with its declarations and machine in separate members" $ do
    (declarations, body) <- T.breakOn "aggregate Criteria" <$> fixture
    let members = [("00-types.keiro", declarations), ("10-machine.keiro", "language keiro-dsl 6\ncontext natural-wrapper-writes\n" <> body)]
        manifest = either (error . show) id (W.parseWorkspaceManifest "service.keiro-workspace" "service wrappers\nspec 00-types.keiro\nspec 10-machine.keiro\n")
        document path text = either (error . show) id (parseSourceDocument path text)
        workspace = either (error . show) id (W.composeWorkspace "service.keiro-workspace" manifest [(path, text, document path text) | (path, text) <- members])
    [diagnostic.code | diagnostic <- W.checkWorkspace workspace] `shouldBe` []

  it "leaves scalar arithmetic as it was" $
    forM_ [("Integer", "- 1", []), ("Natural", "- 1", []), ("Natural", "+ 1", []), ("Int", "+ 1", [AggregateExpressionOperatorUnsupported])] $ \(scalar, suffix, wanted) -> do
      service <- parseChecked (machine [count] ["count Count = initial", "scalar " <> scalar <> " = 0"] "actor:Text" ["write scalar := reg.scalar " <> suffix])
      codes service `shouldBe` wanted

  it "admits only a record with one required Natural field" $
    forM_ ineligibleShapes $ \shape -> do
      let source = T.replace "value as \"value\" : Natural required" shape (machine [count] ["count Count = initial"] "actor:Text" ["write count := reg.count"])
      service <- parseChecked source
      (shape, [(diagnostic.code, diagnosticLine diagnostic) | diagnostic <- errors service, diagnostic.code == MappedNaturalArithmeticInvalid])
        `shouldBe` (shape, [(MappedNaturalArithmeticInvalid, lineOf "natural-arithmetic" source)])

  it "refuses the clause on every other mapped form" $ do
    let clause = "  natural-arithmetic = \"Wrapper.Domain.countWitness\"\n"
        structural kind wire = T.replace "mapped structural record Count" ("mapped structural " <> kind <> " Count") (T.replace countWire wire count)
    forM_ [structural "enum" "  wire string { One as \"one\" }\n", structural "value" "  wire Natural\n"] $ \declaration -> do
      service <- parseChecked (machine [declaration] ["count Text = \"\""] "actor:Text" ["write count := cmd.actor"])
      codes service `shouldContain` [MappedNaturalArithmeticInvalid]
    forM_
      [ "mapped opaque Vendor {\n  haskell package=keiro-dsl module=Wrapper.Domain type=Vendor\n  codec = \"vendor\"\n  version = \"1\"\n  fixtures = \"Wrapper.Bindings.vendorCases\"\n" <> clause <> "}\n",
        "mapped refined Digest {\n  haskell package=keiro-dsl module=Wrapper.Domain type=Digest\n  binding = \"Wrapper.Bindings.digestBinding\"\n  binding-version = \"1\"\n  canonical-type = \"wrapper.Digest.v1\"\n  fixtures = \"Wrapper.Bindings.digestCases\"\n" <> clause <> "  wire base16-bytes\n}\n"
      ]
      $ \declaration -> parseFailure (machine [declaration] ["count Text = \"\""] "actor:Text" ["write count := cmd.actor"]) `shouldSatisfy` maybe False (T.isInfixOf "natural-arithmetic")

  it "checks the witness symbol and refuses a repeated clause" $ do
    let source = machine [count] ["count Count = initial"] "actor:Text" ["write count := reg.count + 1"]
        malformed = T.replace "Wrapper.Domain.countWitness" "Wrapper.Domain.CountWitness" source
    service <- parseChecked malformed
    [(diagnostic.code, diagnosticLine diagnostic) | diagnostic <- errors service] `shouldBe` [(MappedInvalidHaskellName, lineOf "natural-arithmetic" malformed)]
    let clause = "  natural-arithmetic = \"Wrapper.Domain.countWitness\"\n"
    parseFailure (T.replace clause (clause <> clause) source) `shouldSatisfy` maybe False (T.isInfixOf "duplicate natural-arithmetic")

  it "keeps the clause words available as ordinary names" $ do
    service <- parseChecked (machine [count] ["as Natural = 0", "natural Natural = 0", "arithmetic Natural = 0"] "as:Natural" ["write as := reg.as + cmd.as", "write natural := reg.natural - reg.arithmetic"])
    errors service `shouldBe` []

  it "records the witness obligation whether or not a write uses it" $ do
    forM_ ["write count := reg.count + 1", "write count := reg.count"] $ \write -> do
      service <- parseChecked (machine [count] ["count Count = initial"] "actor:Text" [write])
      let obligations = either (error . show) id (bindingObligationsForService service)
          witnesses = [obligation | obligation <- obligations, obligation.kind == NaturalWitnessValue]
      map (.symbol) witnesses `shouldBe` ["countWitness"]
      map (.signature) witnesses `shouldBe` ["countWitness :: NaturalWitness Wrapper.Domain.Count"]
      Aeson.eitherDecode (Aeson.encode obligations) `shouldBe` Right obligations
      (consumerPlanForService service).modules `shouldContain` ["Wrapper.Domain"]
    plainService <- parseChecked (machine [plain] ["plain Plain = initial"] "actor:Text" ["write plain := reg.plain"])
    let plainObligations = either (error . show) id (bindingObligationsForService plainService)
    [obligation.symbol | obligation <- plainObligations, obligation.kind == NaturalWitnessValue] `shouldBe` []

  it "plans a witness skeleton only in a module that cannot define the type" $ do
    let elsewhere = T.replace "Wrapper.Domain.countWitness" "Wrapper.Witness.countWitness"
        source = machine [count] ["count Count = initial"] "actor:Text" ["write count := reg.count + 1"]
        holes service = [(entry.path, entry.text) | entry <- modulesOf service, entry.kind == HoleStub]
    inDomain <- parseChecked source
    map fst (holes inDomain) `shouldSatisfy` (not . any (T.isSuffixOf "Wrapper/Domain.hs" . T.pack))
    separate <- parseChecked (elsewhere source)
    case [text | (path, text) <- holes separate, "Wrapper/Witness.hs" `T.isSuffixOf` T.pack path] of
      [text] -> do
        text `shouldSatisfy` T.isInfixOf "import Keiki.Core (NaturalWitness)"
        text `shouldSatisfy` T.isInfixOf "countWitness :: NaturalWitness Count\ncountWitness = error \"HOLE: fill Count natural witness\""
      found -> expectationFailure ("expected one witness skeleton, found " <> show (length found))

  it "versions a used witness and binding in fold identity, and ignores unused ones" $ do
    let used = machine [count] ["count Count = initial"] "actor:Text" ["write count := reg.count + 1"]
        unused = machine [count] ["count Count = initial"] "actor:Text" ["write count := reg.count"]
        changes =
          [ T.replace "Wrapper.Domain.countWitness" "Wrapper.Domain.otherWitness",
            T.replace "binding-version = \"1\"" "binding-version = \"2\""
          ]
    usedOld <- parseChecked used
    forM_ changes $ \change -> do
      new <- parseChecked (change used)
      errors new `shouldBe` []
      fingerprint new `shouldNotBe` fingerprint usedOld
    surface usedOld `shouldSatisfy` T.isInfixOf "natural-wrapper-writes=[\"keiro-dsl/natural-wrapper-arithmetic/1\""
    unusedOld <- parseChecked unused
    unusedWitness <- parseChecked (T.replace "Wrapper.Domain.countWitness" "Wrapper.Domain.otherWitness" unused)
    fingerprint unusedWitness `shouldBe` fingerprint unusedOld
    surface unusedOld `shouldSatisfy` (not . T.isInfixOf "natural-wrapper-writes")

  it "gives an unused opt-in the fold identity of a source without it" $ do
    let source = machine [count] ["count Count = initial"] "actor:Text" ["write count := reg.count"]
    optedIn <- parseChecked source
    without <- parseChecked (T.replace "  natural-arithmetic = \"Wrapper.Domain.countWitness\"\n" "" source)
    fingerprint optedIn `shouldBe` fingerprint without

  it "distinguishes a command-only operand's witness in fold identity" $ do
    let source = machine [count] ["count Count = initial"] "more:Count" ["write count := cmd.more + 1"]
    old <- parseChecked source
    new <- parseChecked (T.replace "Wrapper.Domain.countWitness" "Wrapper.Domain.otherWitness" source)
    fingerprint new `shouldNotBe` fingerprint old

  it "selects histories and snapshots for a used witness change only" $ do
    let othersWitness = T.replace "Wrapper.Domain.countWitness" "Wrapper.Domain.otherWitness"
        affected = ReplayAffected (Map.singleton "Box" (AggregateImpact (Set.singleton "Moved") True))
        ordinary = machine [count] ["count Count = initial"] "more:Count" ["write count := reg.count + 1"]
        commandOnly = machine [count] ["count Count = initial"] "more:Count" ["write count := cmd.more + 1"]
        differenceOnly = machine [count] ["count Count = initial"] "more:Count" ["write count := cmd.more - 1"]
        -- An initial write selects the separate whole-surface comparison.
        construction = machine [count] ["count Count = initial", "again Count = initial"] "more:Count" ["write count := reg.count + 1", "write again := initial"]
        copied = machine [count] ["count Count = initial"] "more:Count" ["write count := cmd.more"]
        impact source change = do
          old <- parseChecked source
          new <- parseChecked (change source)
          errors new `shouldBe` []
          pure (replayImpactServices old new)
    forM_ [ordinary, commandOnly, differenceOnly, construction] $ \source -> do
      impact source othersWitness `shouldReturn` Right affected
      impact source id `shouldReturn` Right ReplayNeutral
    impact copied othersWitness `shouldReturn` Right ReplayNeutral
    -- No register has the operands' type here, so no register segment can carry
    -- it to the fold: only the evidence of the write itself selects the change.
    let commandLevels = machine [wrapper "Level" "level", wrapper "Gap" "gap"] ["gap Gap = initial"] "target:Level high:Level" ["write gap := as Gap(cmd.target - cmd.high)"]
        levelWitness = T.replace "Wrapper.Domain.levelWitness" "Wrapper.Domain.otherWitness"
    impact commandLevels levelWitness `shouldReturn` Right affected
    impact commandLevels id `shouldReturn` Right ReplayNeutral

  it "leaves the generated codec and shapes unchanged when a witness changes" $ do
    let source = machine [count] ["count Count = initial"] "more:Count" ["write count := reg.count + cmd.more"]
    old <- parseChecked source
    new <- parseChecked (T.replace "Wrapper.Domain.countWitness" "Wrapper.Domain.otherWitness" source)
    moduleText "Box/Transducer.hs" new `shouldNotBe` moduleText "Box/Transducer.hs" old
    forM_ ["Box/Codec.hs", "Shape/Count.hs"] $ \suffix -> do
      moduleText suffix old `shouldSatisfy` (not . T.null)
      moduleText suffix new `shouldBe` moduleText suffix old

  it "reports a witness change as a consumer build with its own fold finding" $ do
    let othersWitness = T.replace "Wrapper.Domain.countWitness" "Wrapper.Domain.otherWitness"
        change write = do
          old <- parseChecked (machine [count] ["count Count = initial"] "more:Count" [write])
          new <- parseChecked (othersWitness (machine [count] ["count Count = initial"] "more:Count" [write]))
          pure [value | changed <- either (error . show) id (Diff.diffServices old new), value <- case changed of Diff.Additive value -> [value]; Diff.Advisory value -> [value]; Diff.Breaking value -> [value]]
    used <- change "write count := reg.count + 1"
    map (.code) used `shouldMatchList` [MappedNaturalArithmeticChanged, AggFoldSurfaceChanged]
    unused <- change "write count := cmd.more"
    map (.code) unused `shouldBe` [MappedNaturalArithmeticChanged]
    map (.facet) unused `shouldBe` ["mapped-build"]
    map (.vector) unused `shouldBe` [Diff.CompatibilityVector Diff.VCompatible Diff.VCompatible Diff.VNotApplicable Diff.VNotApplicable Diff.VNotApplicable Diff.VAdvisory Set.empty]

  it "writes the witness to mapping metadata only when it is declared" $ do
    optedIn <- parseChecked (machine [count] ["count Count = initial"] "actor:Text" ["write count := reg.count"])
    without <- parseChecked (machine [plain] ["plain Plain = initial"] "actor:Text" ["write plain := reg.plain"])
    let mappings service = (consumerPlanForService service).mappings
        encoded service = T.decodeUtf8 (LazyBytes.toStrict (Aeson.encode (mappings service)))
    encoded optedIn `shouldSatisfy` T.isInfixOf "\"naturalArithmetic\":\"Wrapper.Domain.countWitness\""
    encoded without `shouldSatisfy` (not . T.isInfixOf "naturalArithmetic")
    forM_ [optedIn, without] $ \service -> Aeson.eitherDecode (Aeson.encode (mappings service)) `shouldBe` Right (mappings service)

  it "locates clause and write diagnostics in their workspace members" $ do
    let types body = T.unlines ["language keiro-dsl 6", "context box"] <> body
        source write = T.replace count "" (machine [count] ["count Count = initial"] "actor:Text" [write])
        check typesText machineText =
          let manifest = either (error . show) id (W.parseWorkspaceManifest "service.keiro-workspace" "service box\nspec 00-types.keiro\nspec 10-machine.keiro\n")
              document path text = either (error . show) id (parseSourceDocument path text)
              workspace = either (error . show) id (W.composeWorkspace "service.keiro-workspace" manifest [("00-types.keiro", typesText, document "00-types.keiro" typesText), ("10-machine.keiro", machineText, document "10-machine.keiro" machineText)])
           in [(diagnostic.code, location.file, location.line) | diagnostic <- W.checkWorkspace workspace, diagnostic.severity == Error, let location = NE.head diagnostic.locations]
        ineligible = T.replace "Natural required" "Integer required" (types count)
        negative = source "write count := reg.count + -1"
    check (types count) (source "write count := reg.count + 1") `shouldBe` []
    check ineligible (source "write count := reg.count") `shouldContain` [(MappedNaturalArithmeticInvalid, W.WorkspaceMemberFile "00-types.keiro", lineOf "natural-arithmetic" ineligible)]
    check (types count) negative `shouldBe` [(AggregateExpressionLiteralInvalid, W.WorkspaceMemberFile "10-machine.keiro", lineOf "write count" negative)]

  it "exits nonzero and writes nothing when a scaffold is refused" $ withScratch $ \directory -> do
    let source = machine [count, revision] ["count Count = initial"] "revision:Revision" ["write count := reg.count + cmd.revision"]
        path = directory </> "refused.keiro"
        out = directory </> "out"
    TIO.writeFile path source
    (status, _, stderrText) <- readProcessWithExitCode "keiro-dsl" ["scaffold", path, "--out", out] ""
    status `shouldNotBe` ExitSuccess
    stderrText `shouldContain` (path <> ":" <> show (lineOf "write count" source) <> ": error[AggregateExpressionWriteTypeMismatch]")
    doesDirectoryExist out `shouldReturn` False

refusedWrites :: [(Text, DiagnosticCode)]
refusedWrites =
  [ ("reg.count + cmd.revision", AggregateExpressionWriteTypeMismatch),
    ("cmd.revision + 1", AggregateExpressionWriteTypeMismatch),
    ("reg.count + reg.natural", AggregateExpressionWriteTypeMismatch),
    ("cmd.number + reg.count", AggregateExpressionWriteTypeMismatch),
    ("reg.count + reg.plain", AggregateExpressionWriteTypeMismatch),
    ("reg.count + cmd.two", AggregateExpressionWriteTypeMismatch),
    ("reg.count + true", AggregateExpressionWriteTypeMismatch),
    ("reg.count + (reg.natural + 1)", AggregateExpressionWriteTypeMismatch),
    ("1 + 2", AggregateExpressionWriteTypeMismatch),
    ("reg.count + -1", AggregateExpressionLiteralInvalid),
    ("-1 + reg.count", AggregateExpressionLiteralInvalid),
    ("reg.count + reg.count.value", AggregateExpressionWriteProjectionUnsupported),
    ("(1 + cmd.more.value) + reg.count", AggregateExpressionWriteProjectionUnsupported),
    ("reg.count + reg.count * cmd.more", AggregateExpressionOperatorUnsupported),
    ("reg.count * 2", AggregateExpressionOperatorUnsupported),
    ("reg.count - cmd.revision", AggregateExpressionWriteTypeMismatch),
    ("cmd.revision - reg.count", AggregateExpressionWriteTypeMismatch),
    ("cmd.revision - cmd.revision", AggregateExpressionWriteTypeMismatch),
    ("reg.count - cmd.number", AggregateExpressionWriteTypeMismatch),
    ("reg.count - cmd.plain", AggregateExpressionWriteTypeMismatch),
    ("3 - 2", AggregateExpressionWriteTypeMismatch),
    ("reg.count - -1", AggregateExpressionLiteralInvalid),
    ("-1 - reg.count", AggregateExpressionLiteralInvalid),
    ("cmd.more - reg.count.value", AggregateExpressionWriteProjectionUnsupported),
    ("reg.count - (cmd.more * 2)", AggregateExpressionOperatorUnsupported)
  ]

refusedGaps :: [(Text, DiagnosticCode)]
refusedGaps =
  [ -- A difference never changes type without the explicit form.
    ("cmd.target - reg.level", AggregateExpressionWriteTypeMismatch),
    ("as Level(cmd.target - reg.level)", AggregateExpressionWriteTypeMismatch),
    ("as Plain(cmd.target - reg.level)", AggregateExpressionWriteTypeMismatch),
    ("as Missing(cmd.target - reg.level)", AggregateExpressionWriteTypeMismatch),
    ("as Gap(cmd.target)", AggregateExpressionOperatorUnsupported),
    ("as Gap(cmd.target + reg.level)", AggregateExpressionOperatorUnsupported),
    ("as Gap(cmd.target * reg.level)", AggregateExpressionOperatorUnsupported),
    ("as Gap(cmd.target - reg.level - reg.level)", AggregateExpressionOperatorUnsupported),
    ("as Gap(cmd.target - 1)", AggregateExpressionOperatorUnsupported),
    ("as Gap(cmd.target == reg.level)", AggregateExpressionOperatorUnsupported),
    ("as Gap(cmd.target - reg.gap)", AggregateExpressionOperandTypeMismatch),
    ("as Gap(cmd.number - cmd.number)", AggregateExpressionOperandTypeMismatch),
    ("as Gap(cmd.target - cmd.number)", AggregateExpressionOperandTypeMismatch),
    ("as Gap(cmd.plain - cmd.plain)", AggregateExpressionOperandTypeMismatch),
    ("as Gap(cmd.target - reg.level.value)", AggregateExpressionWriteProjectionUnsupported),
    ("as Gap(cmd.target.value - reg.level)", AggregateExpressionWriteProjectionUnsupported)
  ]

gapMachine :: Text -> Text
gapMachine rhs =
  machine
    [wrapper "Level" "level", wrapper "Gap" "gap", plain]
    ["level Level = initial", "gap Gap = initial"]
    "target:Level number:Natural plain:Plain"
    ["write gap := " <> rhs]

ineligibleShapes :: [Text]
ineligibleShapes =
  [ "value as \"value\" : Optional Natural required",
    "value as \"value\" : Integer required",
    "value as \"value\" : Int required",
    "value as \"value\" : List Natural required",
    "value as \"value\" : Natural optional",
    "value as \"value\" : Natural required\n    other as \"other\" : Natural required"
  ]

-- A one-transition aggregate, so that one write decides each check.
machine :: [Text] -> [Text] -> Text -> [Text] -> Text
machine declarations registers payload writes =
  T.unlines ["language keiro-dsl 6", "context box"]
    <> T.concat declarations
    <> T.unlines
      ( ["aggregate Box", "  regs"]
          <> map ("    " <>) registers
          <> ["  states Open", "  command Move { " <> payload <> " }", "  event Moved = fields(Move)", "  Open -- Move -->"]
          <> map ("    " <>) writes
          <> ["    emit Moved", "    goto Open", "  wire kind=ctorName fields=camelCase schemaVersion=1"]
      )

wrapper :: Text -> Text -> Text
wrapper name lower =
  T.unlines
    [ "mapped structural record " <> name <> " {",
      "  haskell package=keiro-dsl module=Wrapper.Domain type=" <> name,
      "  binding = \"Wrapper.Bindings." <> lower <> "Binding\"",
      "  binding-version = \"1\"",
      "  canonical-type = \"wrapper." <> name <> ".v1\"",
      "  fixtures = \"Wrapper.Bindings." <> lower <> "Cases\"",
      "  initial = \"Wrapper.Domain.zero" <> name <> "\"",
      "  natural-arithmetic = \"Wrapper.Domain." <> lower <> "Witness\""
    ]
    <> wireFor name
    <> "}\n"

wireFor :: Text -> Text
wireFor name = "  wire object constructor=" <> name <> " unknown-fields=reject {\n    value as \"value\" : Natural required\n  }\n"

count, countWire, revision, plain, twoFields :: Text
count = wrapper "Count" "count"
countWire = wireFor "Count"
revision = wrapper "Revision" "revision"
plain = T.replace "  natural-arithmetic = \"Wrapper.Domain.plainWitness\"\n" "" (wrapper "Plain" "plain")
twoFields =
  T.replace "  natural-arithmetic = \"Wrapper.Domain.twoWitness\"\n" "" $
    T.replace "Natural required\n" "Natural required\n    other as \"other\" : Natural required\n" (wrapper "Two" "two")

fixture :: IO Text
fixture = TIO.readFile "test/fixtures/natural-wrapper-writes.keiro"

parseChecked :: Text -> IO CheckedService
parseChecked source = case parseSource "wrapper.keiro" source of
  Left failure -> expectationFailure (T.unpack (renderParseFailure failure)) >> error "parse failed"
  Right parsed -> pure (checkedSource parsed)

parseFailure :: Text -> Maybe Text
parseFailure = either (Just . renderParseFailure) (const Nothing) . parseSource "wrapper.keiro"

errors :: CheckedService -> [Diagnostic]
errors = filter ((== Error) . (.severity)) . validateService

codes :: CheckedService -> [DiagnosticCode]
codes = map (.code) . errors

diagnosticLine :: Diagnostic -> Int
diagnosticLine diagnostic = diagnostic.line

lineOf :: Text -> Text -> Int
lineOf marker source = maybe (error "marker missing") (+ 1) (findIndex (T.isInfixOf marker) (T.lines source))

aggregate :: CheckedService -> Aggregate
aggregate service = case [value | NAggregate value <- (checkedSpec service).nodes] of
  value : _ -> value
  [] -> error "source has no aggregate"

fingerprint :: CheckedService -> Either FoldSurfaceError Text
fingerprint service = aggregateFoldFingerprintForService service (aggregate service)

surface :: CheckedService -> Text
surface service = either (error . show) id (aggregateFoldSurfaceForService service (aggregate service))

modulesOf :: CheckedService -> [ScaffoldModule]
modulesOf service = scaffoldServiceModules (defaultContext (checkedSpec service).context) service

moduleText :: Text -> CheckedService -> Text
moduleText suffix service = T.unlines [entry.text | entry <- modulesOf service, suffix `T.isSuffixOf` T.pack entry.path]

withScratch :: (FilePath -> IO a) -> IO a
withScratch = bracket acquire removeDirectoryRecursive
  where
    acquire = do
      root <- getTemporaryDirectory
      (path, handle) <- openTempFile root "keiro-natural-wrapper"
      hClose handle
      removeFile path
      createDirectory path
      pure path
