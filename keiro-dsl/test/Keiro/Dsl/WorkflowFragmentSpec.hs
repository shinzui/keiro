module Keiro.Dsl.WorkflowFragmentSpec (workflowFragmentSpec) where

import Control.Monad (forM_)
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.IO qualified as TIO
import Keiro.Dsl.Composition qualified as Composition
import Keiro.Dsl.Diff (Change (..), ChangeKind (..), Label (..), diffSources)
import Keiro.Dsl.Grammar qualified as G
import Keiro.Dsl.LanguageVersion (ParsedSource (..), SourceLanguageDiagnostic (..), SourceLanguageErrorCode (..))
import Keiro.Dsl.Parser (ParseFailure (..), parseSource, renderParseFailure)
import Keiro.Dsl.PrettyPrint (renderSource)
import Keiro.Dsl.SemanticContract (checkedSource)
import Keiro.Dsl.Validate (Diagnostic (..), DiagnosticCode (..), validateService)
import Keiro.Dsl.Workspace (ContentSource (..), WorkspaceDiagnostic (..), fileContentSource, loadWorkspace, relocateLocs, renderWorkspaceDiagnostic)
import Keiro.Dsl.WorkspaceDiff (diffWorkspaces, renderWorkspaceFinding)
import System.FilePath ((</>))
import Test.Hspec

workflowFragmentSpec :: Spec
workflowFragmentSpec = describe "workflow fragments" $ do
  describe "syntax and validation" $ do
    forM_ ["in-spec.keiro", "pack-a/examples.keiro", "host/agent-run.keiro", "contextual-identifiers.keiro"] $ \path ->
      it ("accepts and round-trips " <> path) $ do
        parsed <- readFixture path
        validateService (checkedSource parsed) `shouldBe` []
        reparsed <- parse path (renderSource parsed)
        relocateLocs (const 0) reparsed.spec `shouldBe` relocateLocs (const 0) parsed.spec
        renderSource reparsed `shouldBe` renderSource parsed

    it "recognizes a fragment after a multi-word query operation result" $ do
      input <- readText "pack-a/examples.keiro"
      let fragment = T.unlines (drop 3 (T.lines input))
      parsed <-
        parse "query.keiro" $
          "language keiro-dsl 6\ncontext examples-pack\noperation get query View input Input result Maybe fragment\n" <> fragment
      case parsed.spec.nodes of
        [G.NOperation operation, G.NFragment declared] -> do
          operation.shape `shouldBe` G.QueryOp "View" "Input" "Maybe fragment" "Strong"
          declared.id `shouldBe` "ExamplesFlows"
        nodes -> expectationFailure (show nodes)

    forM_
      [ ("duplicates-extension.keiro", WorkflowExtensionDuplicate, 12),
        ("nested-extension.keiro", WorkflowExtensionNotTopLevel, 13),
        ("fragment-continue.keiro", FragmentItemNotAllowed, 13),
        ("duplicate-fragment.keiro", FragmentDuplicateName, 14),
        ("missing-point.keiro", FragmentExtensionPointUnresolved, 15),
        ("label-collision.keiro", FragmentLabelCollision, 19),
        ("patch-collision.keiro", FragmentPatchCollision, 31),
        ("prefix-required.keiro", FragmentLabelPrefixRequired, 19)
      ]
      $ \(path, expected, lineNumber) -> it ("rejects " <> path) $ do
        parsed <- readFixture path
        [(diagnostic.code, diagnostic.line) | diagnostic <- validateService (checkedSource parsed)]
          `shouldBe` [(expected, lineNumber)]

    it "explains a signal that names a fragment's await (plan 358, F6)" $ do
      parsed <- readFixture "signal-fragment-await.keiro"
      [(diagnostic.code, diagnostic.message) | diagnostic <- validateService (checkedSource parsed)]
        `shouldBe` [ ( AwaitSignalMismatch,
                       "signal 'examples-review' of AgentRun names an await declared by fragment 'ExamplesFlows'; a signal operation can target only an await in the host workflow body, and the composing executable signals fragment awaits in application code"
                     )
                   ]
      -- Without the fragment in the unit, an extension point still explains
      -- where such an await would come from.
      input <- readText "signal-fragment-await.keiro"
      let sourceLines = T.lines input
          hostOnly = T.unlines (takeWhile (not . T.isPrefixOf "fragment") sourceLines <> dropWhile (not . T.isPrefixOf "operation") sourceLines)
      hostParsed <- parse "host-only.keiro" hostOnly
      [(diagnostic.code, "application code, not by a signal operation" `T.isSuffixOf` diagnostic.message) | diagnostic <- validateService (checkedSource hostParsed)]
        `shouldBe` [(AwaitSignalMismatch, True)]

    it "checks a fragment's sleep field against the host inputs when present" $ do
      host <- readText "host/agent-run.keiro"
      source <- readText "pack-a/examples.keiro"
      let fragment = T.unlines (drop 3 (T.lines source)) <> "    sleep examples-pause after waitTime\n"
      local <- parse "fragment.keiro" ("language keiro-dsl 6\ncontext examples-pack\n" <> fragment)
      validateService (checkedSource local) `shouldBe` []
      combined <- parse "combined.keiro" (host <> "\n" <> fragment)
      map (.code) (validateService (checkedSource combined)) `shouldBe` [WorkflowSleepDelayUnresolved]
      withDelay <- parse "combined.keiro" (host <> "\n" <> T.replace "waitTime" "delay" fragment)
      validateService (checkedSource withDelay) `shouldBe` []

  describe "evolution" $ do
    let edits =
          [ ("renamed", editFirst (\label result loc -> G.WfStep (label <> "-renamed") result loc)),
            ("removed", drop 1),
            ("reordered", \items -> reverse (take 2 items) ++ drop 2 items),
            ("retyped", editFirst (\label _ loc -> G.WfStep label "NewResult" loc)),
            ("added", (++ [G.WfStep "new" "Result" (G.Loc 0)]))
          ]
    forM_ edits $ \(label, edit) -> it ("gives " <> label <> " fragment steps the host verdict") $ do
      source <- readFixture "in-spec.keiro"
      let appendSibling spec = spec {G.nodes = spec.nodes ++ [G.NFragment (G.FragmentNode "Sibling" "sibling" "fixture.agent-run" "flows" [] (G.Loc 0))]}
          baseline = source {spec = appendSibling source.spec}
          hostEdit = editWorkflow edit baseline
          fragmentEdit = editFragment edit baseline
      frag <- verdicts baseline fragmentEdit
      host <- verdicts baseline hostEdit
      frag `shouldBe` [(LabelBreaking, WorkflowBodyChanged, "ExamplesFlows")]
      host `shouldBe` [(LabelBreaking, WorkflowBodyChanged, "AgentRun")]

    it "reuses the patch evolution classifications" $ do
      source <- readFixture "in-spec.keiro"
      let added = editFragment (++ [G.WfPatch "examples-next" [G.WfStep "examples-next-step" "Result" (G.Loc 0)] (G.Loc 0)]) source
      verdicts source added `shouldReturn` [(LabelAdditive, WorkflowEvolutionGuardAdded, "ExamplesFlows")]
      verdicts added source `shouldReturn` [(LabelBreaking, WorkflowPatchRemoved, "ExamplesFlows")]

    it "classifies extension additions, removals, moves, and rule changes" $ do
      source <- readFixture "in-spec.keiro"
      let added = editWorkflow (++ [G.WfExtension "next" G.ExtensionOpen (G.Loc 0)]) source
          moved = editWorkflow reverse source
          prefixed = editWorkflow (map prefixPoint) source
          extraStep = editWorkflow (++ [G.WfStep "new" "Result" (G.Loc 0)]) added
          withoutFragment = source {spec = source.spec {G.nodes = [node | node@G.NWorkflow {} <- source.spec.nodes]}}
      verdicts source added `shouldReturn` [(LabelAdditive, WorkflowExtensionPointAdded, "AgentRun")]
      verdicts added source `shouldReturn` [(LabelBreaking, WorkflowExtensionPointRemoved, "AgentRun")]
      verdicts source moved `shouldReturn` [(LabelBreaking, WorkflowBodyChanged, "AgentRun")]
      verdicts source prefixed `shouldReturn` [(LabelAdvisory, WorkflowExtensionRuleChanged, "AgentRun")]
      verdicts source extraStep
        `shouldReturn` [(LabelBreaking, WorkflowBodyChanged, "AgentRun"), (LabelAdditive, WorkflowExtensionPointAdded, "AgentRun")]
      verdicts withoutFragment source `shouldReturn` [(LabelAdditive, DeclarationAdded, "ExamplesFlows")]
      verdicts source withoutFragment `shouldReturn` [(LabelBreaking, WorkflowBodyChanged, "ExamplesFlows")]

    it "attributes fragment edits and removals to their owner even with an identically named workflow" $ do
      baseline <- readText "pack-a/examples.keiro"
      host <- readText "host/agent-run.keiro"
      let shared = T.replace "AgentRun" "ExamplesFlows" $ T.replace "fixture-agent" "examples-pack" host
          manifest = "service examples-pack\nspec host.keiro\nspec fragment.keiro\n"
          workspace fragment =
            loadWorkspace
              (memorySource [("service.keiro-workspace", manifest), ("host.keiro", shared), ("fragment.keiro", fragment)])
              "service.keiro-workspace"
              >>= either (fail . show) pure
      before <- workspace baseline
      forM_ [T.replace "examples-classify" "examples-renamed" baseline, "language keiro-dsl 6\ncontext examples-pack\n"] $ \fragment -> do
        after <- workspace fragment
        findings <- either (fail . show) pure (diffWorkspaces before after)
        map renderWorkspaceFinding findings `shouldSatisfy` any (T.isInfixOf "declared: fragment.keiro:4")

  describe "composition" $ do
    it "canonicalizes paths and duplicate fragment entries" $ do
      let manifest = "composition example\nhost host.keiro\nfragments packs/../b.keiro\nfragments a.keiro\nfragments b.keiro\n"
      Composition.parseCompositionManifest "example.KEIRO-COMPOSITION" manifest
        `shouldBe` Right (Composition.CompositionManifest "example" "host.keiro" ["a.keiro", "b.keiro"])
      Composition.isCompositionPath "example.KEIRO-COMPOSITION" `shouldBe` True
      Composition.parseCompositionManifest "invalid" "composition example\nhost /host.keiro\n"
        `shouldSatisfy` either (const True) (const False)

    it "checks a host workspace and external units" $ do
      comp <- loadFixture "agent.keiro-composition"
      Composition.checkComposition comp `shouldBe` []

    forM_
      [ ("agent-collision.keiro-composition", FragmentLabelCollision),
        ("agent-host-collision.keiro-composition", FragmentLabelCollision),
        ("agent-missing-point.keiro-composition", FragmentExtensionPointUnresolved),
        ("agent-unprefixed.keiro-composition", FragmentLabelPrefixRequired),
        ("agent-unresolved-host.keiro-composition", FragmentHostUnresolved)
      ]
      $ \(path, expected) -> it ("reports " <> path) $ do
        comp <- loadFixture path
        map (.code) (Composition.checkComposition comp) `shouldBe` [expected]

    it "resolves equal local lines through their individual units" $ do
      host <- readText "host/agent-run.keiro"
      pack <- readText "pack-a/examples.keiro"
      let first = T.replace "at flows" "at openFlows" pack
          second = T.replace "ExamplesFlows" "OtherFlows" $ T.replace "\"examples\"" "\"other\"" first
          manifest = "composition example\nhost ../host.keiro\nfragments a/pack.keiro-workspace\nfragments b/member.keiro\n"
          files = [("test.keiro-composition", manifest), ("../host.keiro", host), ("a/pack.keiro-workspace", "service examples-pack\nspec member.keiro\n"), ("a/member.keiro", first), ("b/member.keiro", second)]
      comp <- Composition.loadComposition (memorySource files) "test.keiro-composition" >>= either (fail . show) pure
      let rendered = T.unlines (map (renderWorkspaceDiagnostic "test.keiro-composition") (Composition.checkComposition comp))
      rendered `shouldSatisfy` T.isInfixOf "b/member.keiro:8: error[FragmentLabelCollision]"
      rendered `shouldSatisfy` T.isInfixOf "a/member.keiro:8: note: also declared here"

    it "compares a moved host's body and treats selecting a pack as membership" $ do
      host <- readText "host/agent-run.keiro"
      pack <- readText "pack-a/examples.keiro"
      let path = "deploy/agent.keiro-composition"
          make files manifest = Composition.loadComposition (memorySource (("agent.keiro-composition", manifest) : files)) path >>= either (fail . show) pure
      old <- make [("../host.keiro", host)] "composition example\nhost ../host.keiro\n"
      new <-
        make
          [("../new-host.keiro", T.replace "open-session" "open-renamed" host), ("../pack.keiro", pack)]
          "composition example\nhost ../new-host.keiro\nfragments ../pack.keiro\n"
      findings <- either (fail . show) pure (Composition.diffCompositions old new)
      let outputs = map renderWorkspaceFinding findings
      length (filter (T.isInfixOf "[CompositionMembershipChanged]") outputs) `shouldBe` 2
      outputs `shouldSatisfy` any (T.isInfixOf "[WorkflowBodyChanged]")
      outputs `shouldSatisfy` any (T.isInfixOf "new-host.keiro:4")

editFirst :: (Text -> Text -> G.Loc -> G.WfBodyItem) -> [G.WfBodyItem] -> [G.WfBodyItem]
editFirst edit (G.WfStep label result loc : rest) = edit label result loc : rest
editFirst _ items = items

fixtureRoot :: FilePath
fixtureRoot = "test/fixtures/workflow-fragments"

readText :: FilePath -> IO Text
readText path = TIO.readFile (fixtureRoot </> path)

readFixture :: FilePath -> IO ParsedSource
readFixture path = readText path >>= parse path

parse :: FilePath -> Text -> IO ParsedSource
parse path content = either (fail . T.unpack . renderParseFailure) pure (parseSource path content)

loadFixture :: FilePath -> IO Composition.Composition
loadFixture path = Composition.loadComposition (fileContentSource fixtureRoot) (fixtureRoot </> path) >>= either (fail . show) pure

memorySource :: [(FilePath, Text)] -> ContentSource
memorySource files = ContentSource (pure . maybe (Left "missing file") Right . flip Map.lookup (Map.fromList files))

editWorkflow :: ([G.WfBodyItem] -> [G.WfBodyItem]) -> ParsedSource -> ParsedSource
editWorkflow edit source = source {spec = source.spec {G.nodes = map update source.spec.nodes}}
  where
    update (G.NWorkflow workflow) = G.NWorkflow workflow {G.body = edit workflow.body}
    update other = other

editFragment :: ([G.WfBodyItem] -> [G.WfBodyItem]) -> ParsedSource -> ParsedSource
editFragment edit source = source {spec = source.spec {G.nodes = map update source.spec.nodes}}
  where
    update (G.NFragment fragment) | fragment.id == "ExamplesFlows" = G.NFragment fragment {G.body = edit fragment.body}
    update other = other

prefixPoint :: G.WfBodyItem -> G.WfBodyItem
prefixPoint (G.WfExtension "openFlows" _ loc) = G.WfExtension "openFlows" G.ExtensionPrefixed loc
prefixPoint item = item

verdicts :: ParsedSource -> ParsedSource -> IO [(Label, DiagnosticCode, Text)]
verdicts before after = map describeChange <$> either (fail . show) pure (diffSources before after)
  where
    label :: Label -> ChangeKind -> (Label, DiagnosticCode, Text)
    label severity kind = (severity, kind.code, kind.node)
    describeChange (Breaking kind) = label LabelBreaking kind
    describeChange (Additive kind) = label LabelAdditive kind
    describeChange (Advisory kind) = label LabelAdvisory kind
