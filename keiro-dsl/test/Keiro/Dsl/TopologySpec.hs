-- | Tests for the service topology export (@keiro-dsl topology@,
-- @keiro-dsl/service-topology/1@).
module Keiro.Dsl.TopologySpec (topologySpec) where

import Control.Exception (bracket)
import Control.Monad (filterM, forM, forM_)
import Data.Aeson (Value (..))
import Data.Aeson qualified as Aeson
import Data.Aeson.Key qualified as Key
import Data.Aeson.KeyMap qualified as KeyMap
import Data.ByteString qualified as BS
import Data.ByteString.Char8 qualified as BS8
import Data.Char (isSpace)
import Data.Foldable (toList)
import Data.List (isPrefixOf, sort)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Vector qualified as Vector
import Data.Version (showVersion)
import Keiro.Dsl.Grammar (Aggregate, Node (..))

-- Brings the grammar record fields into scope for record-dot access.
import Keiro.Dsl.Grammar qualified as Grammar
import Keiro.Dsl.LanguageVersion (ParsedSource (..))
import Keiro.Dsl.Parser (parseSourceDocument, renderParseFailure)
import Keiro.Dsl.SourceIndex (ParsedSourceDocument (..))
import Keiro.Dsl.Topology
import Keiro.Dsl.Workspace (WorkspaceSpec, oneMemberParsedDocumentWorkspace)
import Paths_keiro_dsl qualified as Package
import System.Directory (createDirectory, createDirectoryIfMissing, doesFileExist, doesPathExist, getTemporaryDirectory, listDirectory, makeAbsolute, removeFile, removePathForcibly)
import System.Environment (lookupEnv)
import System.Exit (ExitCode (..))
import System.FilePath (takeDirectory, takeFileName, (</>))
import System.IO (hClose, openTempFile)
import System.Process (CreateProcess (..), proc, readCreateProcessWithExitCode)
import Test.Hspec

topologySpec :: Spec
topologySpec = describe "service topology" $ do
  libraryTests
  commandTests
  catalogTests
  stabilityTests
  scaffoldExportTests
  freshnessCheckTests
  machineTests
  feedsTests
  fragmentTests
  liveJoinTests

--------------------------------------------------------------------------------
-- Milestone 1: the library
--------------------------------------------------------------------------------

libraryTests :: Spec
libraryTests = do
  it "spells the closed node-kind and relation sets" $ do
    map nodeKindText allNodeKinds
      `shouldBe` [ "aggregate",
                   "process",
                   "workflow",
                   "router",
                   "contract",
                   "intake",
                   "emit",
                   "publisher",
                   "workqueue",
                   "dispatch",
                   "read-model",
                   "operation",
                   "projection-target",
                   "rebuild-group",
                   "projection-owner",
                   "projection-revision",
                   "external-read",
                   "workflow-fragment"
                 ]
    map relationText allRelations
      `shouldBe` [ "dispatches",
                   "saga",
                   "reads",
                   "projects",
                   "publishes",
                   "subscribes",
                   "delivers",
                   "enqueues",
                   "commands",
                   "queries",
                   "signals",
                   "runs",
                   "depends-on",
                   "groups",
                   "consumes",
                   "writes",
                   "member-of",
                   "revises",
                   "observes",
                   "backed-by",
                   "exposes",
                   "compatible-with",
                   "feeds",
                   "extends"
                 ]

  it "digests the exact member bytes" $
    memberDigest "abc" `shouldBe` "sha256:ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"

  it "records each node's owning member, line and context" $ do
    topology <- inlineTopology "reaction.keiro" reactionSource
    [(nodeKindText node.kind, node.name, node.member, node.line, node.context) | node <- topology.nodes]
      `shouldBe` [ ("aggregate", "Incident", "reaction.keiro", 31, "topology-reaction"),
                   ("aggregate", "IncidentSaga", "reaction.keiro", 24, "topology-reaction"),
                   ("process", "IncidentReaction", "reaction.keiro", 6, "topology-reaction")
                 ]
    topologySchemaId topology `shouldBe` "keiro-dsl/service-topology/1"
    topology.service `shouldBe` "reaction"
    topology.source `shouldBe` TopologySource {kind = TopologySingleSource, path = "reaction.keiro"}

  it "collects dispatches from reaction arms and accepted follow-ups, once each" $ do
    topology <- inlineTopology "reaction.keiro" reactionSource
    edgeSummaries topology
      `shouldBe` [ ("process", "IncidentReaction", "dispatches", "aggregate", "Incident", [("command", String "EscalateIncident")]),
                   ("process", "IncidentReaction", "saga", "aggregate", "IncidentSaga", [("category", String "incidentSaga")])
                 ]

  it "resolves projections to the aggregate owning the projection table" $ do
    topology <- inlineTopology "projects.keiro" projectsSource
    [summary | summary@(_, _, "projects", _, _, _) <- edgeSummaries topology]
      `shouldBe` [("process", "IncidentReaction", "projects", "aggregate", "Incident", [("table", String "incident_board")])]

  it "writes a null discriminator for an envelope-discriminated contract" $ do
    source <- TE.decodeUtf8 <$> BS.readFile "test/fixtures/contract-foreign-event.keiro"
    topology <- inlineTopology "contract-foreign-event.keiro" source
    [(node.name, KeyMap.lookup "discriminator" node.details) | node <- topology.nodes, nodeKindText node.kind == "contract"]
      `shouldBe` [("audit", Just (String "messageType")), ("registration", Just Null), ("signals", Just Null)]

  it "emits one edge per operation form" $ do
    topology <- inlineTopology "operations.keiro" operationsSource
    [(fromName, relation, toKind, toName, attributes) | ("operation", fromName, relation, toKind, toName, attributes) <- edgeSummaries topology]
      `shouldBe` [ ("OpenTicket", "commands", "aggregate", "Ticket", []),
                   ("QueryTickets", "queries", "read-model", "ticket_board", []),
                   ("RunTriage", "runs", "workflow", "TicketTriage", []),
                   ("SignalTriage", "signals", "workflow", "TicketTriage", [("label", String "triage-decision")])
                 ]

  it "sorts nodes by kind and name and edges by their identity" $ do
    topology <- inlineTopology "operations.keiro" operationsSource
    let nodeKeys = [(nodeKindText node.kind, node.name) | node <- topology.nodes]
        edgeKeys = [(fromKind, fromName, relation, toKind, toName) | (fromKind, fromName, relation, toKind, toName, _) <- edgeSummaries topology]
    nodeKeys `shouldBe` sort nodeKeys
    edgeKeys `shouldBe` sort edgeKeys

  it "refuses an edge whose endpoint names no node" $ do
    case parseInline "dangling.keiro" danglingSource of
      Left message -> expectationFailure (T.unpack message)
      Right workspace ->
        buildServiceTopology TopologySingleSource "dangling.keiro" workspace [("dangling.keiro", memberDigest "")]
          `shouldSatisfy` \case
            Left (TopologyDanglingEdge _ Dispatches (NodeRef AggregateKind "Missing")) -> True
            _ -> False

  it "refuses a member without a digest" $
    case parseInline "reaction.keiro" reactionSource of
      Left message -> expectationFailure (T.unpack message)
      Right workspace ->
        buildServiceTopology TopologySingleSource "reaction.keiro" workspace []
          `shouldBe` Left (TopologyMissingDigest "reaction.keiro")

  it "encodes canonical bytes followed by exactly one newline" $ do
    topology <- inlineTopology "reaction.keiro" reactionSource
    let bytes = encodeServiceTopology topology
    BS8.last bytes `shouldBe` '\n'
    BS8.count '\n' bytes `shouldBe` 1
    BS.isPrefixOf "{\"edges\":[" bytes `shouldBe` True

--------------------------------------------------------------------------------
-- Milestone 2: the command and golden documents
--------------------------------------------------------------------------------

goldenCases :: [(FilePath, FilePath)]
goldenCases =
  [ ("test/fixtures/topology/hospital-capacity.keiro", "test/fixtures/topology/hospital-capacity.topology.golden.json"),
    ("test/fixtures/topology/incident-command.keiro", "test/fixtures/topology/incident-command.topology.golden.json"),
    ("test/fixtures/topology/workspace/service.keiro-workspace", "test/fixtures/topology/workspace/service.topology.golden.json"),
    ("test/fixtures/topology/projection-catalog.keiro", "test/fixtures/topology/projection-catalog.topology.golden.json"),
    ("test/fixtures/topology/incident-command-sourced.keiro", "test/fixtures/topology/incident-command-sourced.topology.golden.json")
  ]

commandTests :: Spec
commandTests = do
  forM_ goldenCases $ \(source, golden) ->
    it ("exports " <> takeFileName source <> " byte-for-byte as its golden document") $ do
      (exitCode, stdoutBytes, stderrText) <- runTopology [source, "--format", "json"]
      stderrText `shouldBe` ""
      exitCode `shouldBe` ExitSuccess
      assertMatchesByteGolden golden (withVersionPlaceholder stdoutBytes)

  it "golden documents are closed: unique node identities and resolvable edge endpoints" $
    forM_ goldenCases $ \(_, golden) -> do
      document <- readGolden golden
      let identities = nodeIdentities document
      length identities `shouldBe` Set.size (Set.fromList identities)
      forM_ (edgeObjects document) $ \edgeObject -> do
        endpoint "from" edgeObject `shouldSatisfy` (`elem` identities)
        endpoint "to" edgeObject `shouldSatisfy` (`elem` identities)

  it "hospital-capacity declares every non-catalog node kind" $ do
    document <- readGolden "test/fixtures/topology/hospital-capacity.topology.golden.json"
    let kinds = Set.fromList (map fst (nodeIdentities document))
    forM_ (take 12 (map nodeKindText allNodeKinds)) $ \kind ->
      kinds `shouldSatisfy` Set.member kind

  it "hospital-capacity carries an edge of every relation its declarations support" $ do
    document <- readGolden "test/fixtures/topology/hospital-capacity.topology.golden.json"
    Set.fromList (map relationOf (edgeObjects document))
      `shouldBe` Set.fromList
        [ "dispatches",
          "saga",
          "reads",
          "publishes",
          "subscribes",
          "delivers",
          "enqueues",
          "signals",
          "runs",
          "groups",
          "consumes",
          "writes",
          "member-of",
          "observes"
        ]

  it "the two services publish and subscribe the same physical topics" $ do
    hospital <- readGolden "test/fixtures/topology/hospital-capacity.topology.golden.json"
    incident <- readGolden "test/fixtures/topology/incident-command.topology.golden.json"
    let topics relation document = Set.fromList [topic | edgeObject <- edgeObjects document, relationOf edgeObject == relation, Just (String topic) <- [attribute "topic" edgeObject]]
    topics "publishes" hospital `shouldBe` Set.fromList ["emergency.hospital.events"]
    topics "subscribes" hospital `shouldBe` Set.fromList ["emergency.incident.events"]
    topics "publishes" incident `shouldBe` Set.fromList ["emergency.incident.events"]
    topics "subscribes" incident `shouldBe` Set.fromList ["emergency.hospital.events"]

  it "refuses a source with a validation error and prints nothing on stdout" $ do
    (exitCode, stdoutBytes, stderrText) <- runTopology ["test/fixtures/readmodel-query-unresolved.keiro"]
    exitCode `shouldSatisfy` (/= ExitSuccess)
    stdoutBytes `shouldBe` ""
    stderrText `shouldSatisfy` T.isInfixOf "error["

--------------------------------------------------------------------------------
-- Milestone 3: the projection catalog
--------------------------------------------------------------------------------

catalogTests :: Spec
catalogTests = do
  it "the projection-catalog document carries every catalog kind and relation" $ do
    document <- readGolden "test/fixtures/topology/projection-catalog.topology.golden.json"
    let kinds = Set.fromList (map fst (nodeIdentities document))
        relations = Set.fromList (map relationOf (edgeObjects document))
    forM_ ["projection-target", "rebuild-group", "projection-owner", "projection-revision", "external-read"] $ \kind ->
      kinds `shouldSatisfy` Set.member kind
    forM_ ["depends-on", "groups", "consumes", "writes", "member-of", "revises", "observes", "backed-by", "exposes", "compatible-with"] $ \relation ->
      relations `shouldSatisfy` Set.member relation

  it "traces an aggregate through its projection owner and target to a read model" $ do
    document <- readGolden "test/fixtures/topology/projection-catalog.topology.golden.json"
    let edgesOf relation = [(endpoint "from" e, endpoint "to" e) | e <- edgeObjects document, relationOf e == relation]
        traces =
          [ (aggregate, readModel)
          | (owner, aggregate) <- edgesOf "consumes",
            (owner', target) <- edgesOf "writes",
            owner == owner',
            (readModel, target') <- edgesOf "observes" <> edgesOf "backed-by",
            target == target'
          ]
    traces `shouldSatisfy` elem (("aggregate", "Orders"), ("read-model", "order_inline"))

--------------------------------------------------------------------------------
-- Milestone 4: byte stability
--------------------------------------------------------------------------------

stabilityTests :: Spec
stabilityTests = do
  it "two runs produce identical bytes" $
    forM_ goldenCases $ \(source, _) -> do
      (_, first, _) <- runTopology [source]
      (_, second, _) <- runTopology [source]
      first `shouldBe` second

  it "the output does not depend on the working directory or path spelling" $ do
    source <- resolveTestPath "test/fixtures/topology/hospital-capacity.keiro" >>= makeAbsolute
    (exitAbsolute, fromAbsolute, _) <- runTopologyIn Nothing [source]
    (exitRelative, fromRelative, _) <- runTopologyIn (Just (takeDirectory source)) [takeFileName source]
    exitAbsolute `shouldBe` ExitSuccess
    exitRelative `shouldBe` ExitSuccess
    fromAbsolute `shouldBe` fromRelative

  it "reordering top-level declarations changes only member digests and node lines" $ do
    source <- resolveTestPath "test/fixtures/topology/hospital-capacity.keiro"
    original <- BS.readFile source
    let reordered = reverseNodeDeclarations original
    reordered `shouldNotBe` original
    withTempDirectory "keiro-dsl-topology-reorder" $ \directory -> do
      let copy = directory </> takeFileName source
      BS.writeFile copy reordered
      (exitOriginal, fromOriginal, _) <- runTopology [source]
      (exitReordered, fromReordered, stderrReordered) <- runTopology [copy]
      exitOriginal `shouldBe` ExitSuccess
      stderrReordered `shouldBe` ""
      exitReordered `shouldBe` ExitSuccess
      fromReordered `shouldNotBe` fromOriginal
      fmap withoutPositions (decodeDocument fromReordered) `shouldBe` fmap withoutPositions (decodeDocument fromOriginal)

--------------------------------------------------------------------------------
-- EP-2: scaffold --topology-out and topology --check
--------------------------------------------------------------------------------

scaffoldExportTests :: Spec
scaffoldExportTests = do
  forM_
    [ "test/fixtures/topology/hospital-capacity.keiro",
      "test/fixtures/topology/workspace/service.keiro-workspace"
    ]
    $ \source ->
      it ("scaffold --topology-out writes the topology command's bytes for " <> takeFileName source) $
        withTempDirectory "keiro-dsl-topology-scaffold" $ \directory -> do
          resolved <- resolveTestPath source >>= makeAbsolute
          let exportPath = directory </> "exports" </> "topology.json"
          (scaffoldExit, _, _) <- runCli Nothing ["scaffold", resolved, "--out", directory </> "out", "--topology-out", exportPath]
          scaffoldExit `shouldBe` ExitSuccess
          (topologyExit, expected, _) <- runCli Nothing ["topology", resolved]
          topologyExit `shouldBe` ExitSuccess
          BS.readFile exportPath >>= (`shouldBe` expected)

  it "a refused scaffold writes no topology file" $
    withTempDirectory "keiro-dsl-topology-refused" $ \directory -> do
      resolved <- resolveTestPath "test/fixtures/readmodel-query-unresolved.keiro"
      let exportPath = directory </> "topology.json"
      (exitCode, _, _) <- runCli Nothing ["scaffold", resolved, "--out", directory </> "out", "--topology-out", exportPath]
      exitCode `shouldSatisfy` (/= ExitSuccess)
      doesFileExist exportPath `shouldReturn` False

  it "refuses an export path that names an input or a scaffold record, changing no byte" $
    withTempDirectory "keiro-dsl-topology-alias" $ \directory -> do
      original <- resolveTestPath "test/fixtures/topology/hospital-capacity.keiro"
      let source = directory </> "hospital-capacity.keiro"
          out = directory </> "out"
          ledger = out </> "keiro-dsl-ledger.context.hospital-capacity.txt"
      BS.readFile original >>= BS.writeFile source
      (firstExit, _, _) <- runCli Nothing ["scaffold", source, "--out", out]
      firstExit `shouldBe` ExitSuccess
      sourceBytes <- BS.readFile source
      ledgerBytes <- BS.readFile ledger
      forM_ [source, ledger] $ \alias -> do
        (exitCode, _, stderrText) <- runCli Nothing ["scaffold", source, "--out", out, "--topology-out", alias]
        exitCode `shouldSatisfy` (/= ExitSuccess)
        stderrText `shouldSatisfy` T.isInfixOf "--topology-out"
      BS.readFile source `shouldReturn` sourceBytes
      BS.readFile ledger `shouldReturn` ledgerBytes

  it "refuses an export path that is a directory before the scaffold writes anything" $
    withTempDirectory "keiro-dsl-topology-directory" $ \directory -> do
      source <- resolveTestPath "test/fixtures/topology/hospital-capacity.keiro" >>= makeAbsolute
      let out = directory </> "out"
          existing = directory </> "exports"
      createDirectory existing
      forM_ [(existing, "it is a directory"), (out, "it is a directory the scaffold creates")] $ \(target, reason) -> do
        (exitCode, _, stderrText) <- runCli Nothing ["scaffold", source, "--out", out, "--topology-out", target]
        exitCode `shouldBe` ExitFailure 1
        stderrText `shouldSatisfy` T.isInfixOf ("scaffold: --topology-out " <> T.pack target <> " cannot be written: " <> reason <> "; nothing was written")
        doesPathExist out `shouldReturn` False
      listDirectory directory `shouldReturn` ["exports"]
      listDirectory existing `shouldReturn` []

  it "a successful export and a refused scaffold both leave no temporary file" $
    withTempDirectory "keiro-dsl-topology-temporary" $ \directory -> do
      original <- resolveTestPath "test/fixtures/topology/hospital-capacity.keiro"
      let source = directory </> "hospital-capacity.keiro"
          out = directory </> "out"
          exports = directory </> "exports"
      BS.readFile original >>= BS.writeFile source
      (exitCode, _, _) <- runCli Nothing ["scaffold", source, "--out", out, "--topology-out", exports </> "topology.json"]
      exitCode `shouldBe` ExitSuccess
      listDirectory exports `shouldReturn` ["topology.json"]
      -- A hand-written file at a generated path refuses the scaffold after the
      -- export was prepared; the temporary file and its new directory go away.
      BS.writeFile (out </> "HospitalCapacity/Surge/Generated/EventStream.hs") "module Hand where\n"
      (refusedExit, _, _) <- runCli Nothing ["scaffold", source, "--out", out, "--topology-out", directory </> "fresh" </> "topology.json"]
      refusedExit `shouldBe` ExitFailure 1
      doesPathExist (directory </> "fresh") `shouldReturn` False

  -- plan 358, F9: the comparison module is planned apart from the scaffold
  -- modules, and its preflight reads an existing file that may not decode.
  let comparisonArgs out comparison =
        ["--codec-comparison", "ArtifactInfo", "--comparison-out", comparison, "--out", out]
      comparisonPath out = out </> "Generated/ConsumerDemo/Structural/CodecCompare/ArtifactInfo.hs"

  it "refuses an export path equal to --comparison-out, writing nothing" $
    withTempDirectory "keiro-dsl-topology-comparison" $ \directory -> do
      source <- resolveTestPath "test/fixtures/consumer-types.keiro" >>= makeAbsolute
      let out = directory </> "out"
          comparison = comparisonPath out
      (exitCode, _, stderrText) <- runCli Nothing (["scaffold", source] <> comparisonArgs out comparison <> ["--topology-out", comparison])
      exitCode `shouldBe` ExitFailure 1
      stderrText `shouldSatisfy` T.isInfixOf "the --comparison-out file"
      stderrText `shouldSatisfy` T.isInfixOf "nothing was written"
      doesPathExist out `shouldReturn` False

  it "a comparison target that cannot be read leaves no temporary topology file" $
    withTempDirectory "keiro-dsl-topology-comparison-preflight" $ \directory -> do
      source <- resolveTestPath "test/fixtures/consumer-types.keiro" >>= makeAbsolute
      let out = directory </> "out"
          comparison = comparisonPath out
          exportPath = directory </> "topology.json"
      createDirectoryIfMissing True (takeDirectory comparison)
      BS.writeFile comparison "\xff\xfe not utf-8"
      forM_ [1 :: Int, 2] $ \_ -> do
        (exitCode, _, stderrText) <- runCli Nothing (["scaffold", source] <> comparisonArgs out comparison <> ["--topology-out", exportPath])
        exitCode `shouldSatisfy` (/= ExitSuccess)
        stderrText `shouldSatisfy` (not . T.isInfixOf "already exists")
        listDirectory directory `shouldReturn` ["out"]

freshnessCheckTests :: Spec
freshnessCheckTests = do
  it "topology --check passes silently on fresh sources and names an edited member" $
    withTempDirectory "keiro-dsl-topology-check" $ \directory -> do
      original <- resolveTestPath "test/fixtures/topology/hospital-capacity.keiro"
      let source = directory </> "hospital-capacity.keiro"
          committed = directory </> "topology.json"
      BS.readFile original >>= BS.writeFile source
      (_, document, _) <- runCli Nothing ["topology", source]
      BS.writeFile committed document
      runCli Nothing ["topology", source, "--check", committed] `shouldReturn` (ExitSuccess, "", "")
      BS.appendFile source "# edited\n"
      (exitCode, stdoutBytes, stderrText) <- runCli Nothing ["topology", source, "--check", committed]
      exitCode `shouldBe` ExitFailure 1
      stdoutBytes `shouldBe` ""
      stderrText `shouldSatisfy` T.isPrefixOf "topology stale: member 'hospital-capacity.keiro' changed (recorded sha256:"

  it "topology --check names new and removed workspace members" $
    withTempDirectory "keiro-dsl-topology-check-members" $ \directory -> do
      manifest <- resolveTestPath "test/fixtures/topology/workspace/service.keiro-workspace"
      let committed = directory </> "topology.json"
      (_, document, _) <- runCli Nothing ["topology", manifest]
      let renamed = replaceBytes "\"path\":\"domain/incident.keiro\"" "\"path\":\"domain/legacy.keiro\"" document
      BS.writeFile committed renamed
      (exitCode, _, stderrText) <- runCli Nothing ["topology", manifest, "--check", committed]
      exitCode `shouldBe` ExitFailure 1
      T.lines stderrText
        `shouldBe` [ "topology stale: member 'domain/incident.keiro' is not recorded in " <> T.pack committed,
                     "topology stale: recorded member 'domain/legacy.keiro' is no longer a source member"
                   ]

  it "topology --check reports a difference with unchanged sources, such as a tool upgrade" $
    withTempDirectory "keiro-dsl-topology-check-version" $ \directory -> do
      source <- resolveTestPath "test/fixtures/topology/hospital-capacity.keiro"
      let committed = directory </> "topology.json"
          currentVersion = BS8.pack (showVersion Package.version)
      (_, document, _) <- runCli Nothing ["topology", source]
      BS.writeFile committed (replaceBytes ("\"version\":\"" <> currentVersion <> "\"") "\"version\":\"0.0.0.1\"" document)
      (exitCode, _, stderrText) <- runCli Nothing ["topology", source, "--check", committed]
      exitCode `shouldBe` ExitFailure 1
      stderrText
        `shouldBe` ( "topology stale: document differs with unchanged sources (generated by keiro-dsl 0.0.0.1, current keiro-dsl "
                       <> T.pack (showVersion Package.version)
                       <> "); regenerate it\n"
                   )

  it "topology --check blames a renamed workspace service, not the keiro-dsl version" $
    withTempDirectory "keiro-dsl-topology-check-service" $ \directory -> do
      manifest <- copyWorkspaceFixture directory
      let committed = directory </> "topology.json"
      (_, document, _) <- runCli Nothing ["topology", manifest]
      BS.writeFile committed document
      manifestBytes <- BS.readFile manifest
      BS.writeFile manifest (replaceBytes "service incident-reaction" "service incident-response" manifestBytes)
      (exitCode, _, stderrText) <- runCli Nothing ["topology", manifest, "--check", committed]
      exitCode `shouldBe` ExitFailure 1
      stderrText
        `shouldBe` "topology stale: the service or manifest changed (recorded service 'incident-reaction', current 'incident-response'); regenerate it\n"
      stderrText `shouldNotSatisfy` T.isInfixOf "keiro-dsl"
      BS.writeFile manifest manifestBytes
      BS.appendFile (directory </> "domain" </> "incident.keiro") "# edited\n"
      (memberExit, _, memberErr) <- runCli Nothing ["topology", manifest, "--check", committed]
      memberExit `shouldBe` ExitFailure 1
      memberErr `shouldSatisfy` T.isPrefixOf "topology stale: member 'domain/incident.keiro' changed (recorded sha256:"
      memberErr `shouldSatisfy` T.isInfixOf ", current sha256:"

  it "topology --check falls back honestly when nothing it compares differs" $
    withTempDirectory "keiro-dsl-topology-check-fallback" $ \directory -> do
      source <- resolveTestPath "test/fixtures/topology/hospital-capacity.keiro"
      let committed = directory </> "topology.json"
      (_, document, _) <- runCli Nothing ["topology", source]
      BS.writeFile committed (replaceBytes "\"line\":" "\"line\":1" document)
      (exitCode, _, stderrText) <- runCli Nothing ["topology", source, "--check", committed]
      exitCode `shouldBe` ExitFailure 1
      stderrText `shouldBe` "topology stale: document differs with unchanged sources and the same keiro-dsl version; regenerate it\n"

  it "topology --check refuses a file that is not a topology document" $
    withTempDirectory "keiro-dsl-topology-check-invalid" $ \directory -> do
      source <- resolveTestPath "test/fixtures/topology/hospital-capacity.keiro"
      let committed = directory </> "topology.json"
      BS.writeFile committed "{}"
      (exitCode, _, stderrText) <- runCli Nothing ["topology", source, "--check", committed]
      exitCode `shouldBe` ExitFailure 1
      stderrText `shouldBe` ("topology check: cannot read '" <> T.pack committed <> "' as a keiro-dsl service-topology document\n")
      (missingExit, _, _) <- runCli Nothing ["topology", source, "--check", directory </> "missing.json"]
      missingExit `shouldBe` ExitFailure 1

--------------------------------------------------------------------------------
-- EP-3: aggregate machines
--------------------------------------------------------------------------------

machineTests :: Spec
machineTests = do
  it "exports an aggregate machine in keiki's edge order, per source state" $ do
    machine <- fixtureMachine "test/fixtures/topology-machine.keiro" "Order"
    machine.ownership `shouldBe` MachineGenerated
    machine.initial `shouldBe` "Draft"
    [(state.name, state.terminal) | state <- machine.states]
      `shouldBe` [("Draft", False), ("Open", False), ("InTransit", False), ("Done", True)]
    [(e.source, e.edgeIndex, e.target, e.mode, e.command, e.events) | e <- machine.edges]
      `shouldBe` [ ("Draft", 0, "Open", MachineLive, "PlaceOrder", ["OrderPlaced"]),
                   ("Draft", 1, "Draft", MachineLive, "NoteOrder", ["OrderNoted"]),
                   ("Open", 0, "Open", MachineLive, "AmendOrder", ["OrderAmended"]),
                   ("Open", 1, "InTransit", MachineLive, "ShipOrder", ["OrderShipped", "ShipmentLabelled"]),
                   ("Open", 2, "Done", MachineReplayOnly, "CloseOrder", ["OrderClosed"]),
                   ("InTransit", 0, "Done", MachineLive, "CloseOrder", ["OrderClosed"])
                 ]

  it "carries the machine inside each aggregate node's details" $ do
    document <- readGolden "test/fixtures/topology/hospital-capacity.topology.golden.json"
    let aggregates = [node | node <- listField "nodes" document, textField "kind" node == "aggregate"]
    aggregates `shouldSatisfy` (not . null)
    forM_ aggregates $ \node ->
      (field "details" node >>= field "machine" >>= field "ownership") `shouldBe` Just (String "generated")

--------------------------------------------------------------------------------
-- EP-4: the feeds relation and schema id /2
--------------------------------------------------------------------------------

feedsTests :: Spec
feedsTests = do
  it "a declared source becomes one feeds edge under schema id /2; unsourced documents stay /1" $ do
    sourced <- readGolden "test/fixtures/topology/incident-command-sourced.topology.golden.json"
    field "schema" sourced `shouldBe` Just (String "keiro-dsl/service-topology/2")
    [ (endpoint "from" e, endpoint "to" e, attribute "input" e, attribute "events" e)
      | e <- edgeObjects sourced,
        relationOf e == "feeds"
      ]
      `shouldBe` [ ( ("intake", "hospitalInbox"),
                     ("router", "CapacityChangeRouter"),
                     Just (String "AcceptedHospitalCapacitySnapshot"),
                     Just (Aeson.toJSON ["HospitalCapacitySnapshotPublished" :: Text])
                   )
                 ]
    forM_ [golden | (source, golden) <- goldenCases, not ("-sourced" `T.isInfixOf` T.pack source)] $ \golden -> do
      document <- readGolden golden
      field "schema" document `shouldBe` Just (String "keiro-dsl/service-topology/1")

  it "the sourced document differs from the unsourced one only by schema, the feeds edge, and its member digest" $
    withTempDirectory "keiro-dsl-topology-feeds" $ \directory -> do
      documents <- forM ["incident-command-sourced.keiro", "incident-command.keiro"] $ \fixture -> do
        original <- resolveTestPath ("test/fixtures/topology/" <> fixture)
        let variantDirectory = directory </> takeWhile (/= '.') fixture
            copy = variantDirectory </> "incident-command.keiro"
        createDirectory variantDirectory
        BS.readFile original >>= BS.writeFile copy
        (exitCode, bytes, _) <- runTopology [copy]
        exitCode `shouldBe` ExitSuccess
        maybe (fail "topology output is not JSON") pure (decodeDocument bytes)
      case documents of
        [sourced, unsourced] -> do
          let normalize = withoutPositions . withoutFeeds . setField "schema" (String "keiro-dsl/service-topology/1")
          normalize sourced `shouldBe` withoutPositions unsourced
          length (edgeObjects sourced) `shouldBe` length (edgeObjects unsourced) + 1
        _ -> expectationFailure "expected two documents"

fragmentTests :: Spec
fragmentTests = do
  forM_ ["workflow-fragments", "workflow-fragment-only"] $ \fixture ->
    it ("exports " <> fixture <> " with the schema /3 golden bytes") $ do
      let base = "test/fixtures/topology/" <> fixture
      (exitCode, bytes, stderrText) <- runTopology [base <> ".keiro"]
      stderrText `shouldBe` ""
      exitCode `shouldBe` ExitSuccess
      assertMatchesByteGolden (base <> ".topology.golden.json") (withVersionPlaceholder bytes)
      document <- maybe (fail "invalid topology JSON") pure (decodeDocument bytes)
      field "schema" document `shouldBe` Just (String "keiro-dsl/service-topology/3")
      let extensions = filter ((== "extends") . relationOf) (edgeObjects document)
      if fixture == "workflow-fragments"
        then
          map (\edge -> (endpoint "from" edge, endpoint "to" edge, attribute "point" edge)) extensions
            `shouldBe` [(("workflow-fragment", "ExamplesFlows"), ("workflow", "AgentRun"), Just (String "flows"))]
        else extensions `shouldBe` []

  it "uses /3 for extension points alone and keeps the extension rule" $ do
    source <- resolveTestPath "test/fixtures/topology/workflow-fragments.keiro" >>= BS.readFile
    let host = fst (T.breakOn "\nfragment " (TE.decodeUtf8 source))
    topology <- inlineTopology "workflow-fragments.keiro" host
    topologySchemaId topology `shouldBe` "keiro-dsl/service-topology/3"
    [ (textField "label" item, textField "rule" item)
      | node <- topology.nodes,
        item <- listField "steps" (Object node.details),
        textField "form" item == "extension"
      ]
      `shouldBe` [("flows", "prefixed"), ("openFlows", "open")]

  it "preserves feeds when a service also declares a fragment" $ do
    sourced <- resolveTestPath "test/fixtures/topology/incident-command-sourced.keiro" >>= BS.readFile
    fragment <- resolveTestPath "test/fixtures/topology/workflow-fragment-only.keiro" >>= BS.readFile
    let combined = TE.decodeUtf8 sourced <> "\n" <> T.unlines (drop 3 (T.lines (TE.decodeUtf8 fragment)))
    topology <- inlineTopology "incident-command-sourced.keiro" combined
    topologySchemaId topology `shouldBe` "keiro-dsl/service-topology/3"
    length (filter ((== Feeds) . (.relation)) topology.edges) `shouldBe` 1

  it "ignores declaration order apart from positions and the member digest" $ do
    source <- resolveTestPath "test/fixtures/topology/workflow-fragments.keiro" >>= BS.readFile
    let (preamble, declarations) = T.breakOn "\nworkflow " (TE.decodeUtf8 source)
        (workflow, fragment) = T.breakOn "\nfragment " declarations
    original <- inlineTopology "workflow-fragments.keiro" (TE.decodeUtf8 source)
    reordered <- inlineTopology "workflow-fragments.keiro" (preamble <> fragment <> workflow)
    withoutPositions (serviceTopologyValue reordered) `shouldBe` withoutPositions (serviceTopologyValue original)

--------------------------------------------------------------------------------
-- Plan 343: fields a consumer joins to live data
--------------------------------------------------------------------------------

liveJoinTests :: Spec
liveJoinTests = do
  it "each aggregate's category is the category its generated inspector is mounted under" $
    withTempDirectory "keiro-dsl-topology-inspector" $ \directory -> do
      source <- resolveTestPath "test/fixtures/topology/hospital-capacity.keiro" >>= makeAbsolute
      let out = directory </> "out"
      (scaffoldExit, _, _) <- runCli Nothing ["scaffold", source, "--out", out]
      scaffoldExit `shouldBe` ExitSuccess
      inspectorCategories <- scaffoldedInspectorCategories out (out </> "HospitalCapacity/Generated/Inspection.hs")
      length inspectorCategories `shouldBe` 5
      (topologyExit, bytes, _) <- runCli Nothing ["topology", source]
      topologyExit `shouldBe` ExitSuccess
      document <- maybe (fail "topology output is not JSON") pure (decodeDocument bytes)
      let exported =
            [ (textField "name" node, category)
            | node <- listField "nodes" document,
              textField "kind" node == "aggregate",
              Just (String category) <- [field "details" node >>= field "category"]
            ]
      length exported `shouldBe` length [() | node <- listField "nodes" document, textField "kind" node == "aggregate"]
      Set.fromList (map snd exported) `shouldBe` Set.fromList inspectorCategories
      -- The saga aggregate is mounted under its own category, not the
      -- process's saga category.
      lookup "Surge" exported `shouldBe` Just "surge"

  it "each dispatch node names its dedupe read model, the target of its dedupe reads edge" $
    forM_ goldenCases $ \(_, golden) -> do
      document <- readGolden golden
      let dedupeTargets name =
            [ snd (endpoint "to" e)
            | e <- edgeObjects document,
              relationOf e == "reads",
              endpoint "from" e == ("dispatch", name),
              attribute "role" e == Just (String "dedupe")
            ]
      forM_ [node | node <- listField "nodes" document, textField "kind" node == "dispatch"] $ \node -> do
        let name = textField "name" node
        [dedupe | Just (String dedupe) <- [field "details" node >>= field "dedupReadModel"]] `shouldBe` dedupeTargets name

-- | The category text of every inspector in a scaffolded @Inspection@ module:
-- each @categoryText Alias.binding@ is resolved through the module's
-- @import M qualified as Alias@ to the literal @binding@ is defined as in M.
scaffoldedInspectorCategories :: FilePath -> FilePath -> IO [Text]
scaffoldedInspectorCategories out inspectionPath = do
  inspection <- TE.decodeUtf8 <$> BS.readFile inspectionPath
  let inspectionLines = T.lines inspection
      aliases =
        [ (alias, moduleName)
        | line <- inspectionLines,
          ["import", moduleName, "qualified", "as", alias] <- [T.words line]
        ]
      references =
        [ reference
        | line <- inspectionLines,
          (_, rest) <- [T.breakOn "(categoryText " line],
          not (T.null rest),
          reference <- take 1 (T.words (T.takeWhile (/= ')') (T.drop (T.length "(categoryText ") rest)))
        ]
  forM references $ \reference -> do
    let (alias, binding) = fmap (T.drop 1) (T.breakOn "." reference)
    moduleName <- maybe (fail ("no import for " <> T.unpack alias)) pure (lookup alias aliases)
    moduleText <- TE.decodeUtf8 <$> BS.readFile (out </> T.unpack (T.replace "." "/" moduleName <> ".hs"))
    case [ T.takeWhile (/= '"') (T.drop 1 (T.dropWhile (/= '"') line))
         | line <- T.lines moduleText,
           (binding <> " = Stream.categoryUnsafe ") `T.isPrefixOf` line
         ] of
      category : _ -> pure category
      [] -> fail ("no category literal for " <> T.unpack reference)

withoutFeeds :: Value -> Value
withoutFeeds = \case
  Object document -> Object (KeyMap.mapWithKey (\key value -> if Key.toText key == "edges" then dropFeeds value else value) document)
  other -> other
  where
    dropFeeds = \case
      Array edges -> Array (Vector.filter ((/= "feeds") . relationOf) edges)
      other -> other

setField :: Text -> Value -> Value -> Value
setField name value = \case
  Object document -> Object (KeyMap.insert (Key.fromText name) value document)
  other -> other

fixtureMachine :: FilePath -> Text -> IO MachineTopology
fixtureMachine path aggregateName = do
  resolved <- resolveTestPath path
  source <- TE.decodeUtf8 <$> BS.readFile resolved
  case parseSourceDocument resolved source of
    Left failure -> fail (T.unpack (renderParseFailure failure))
    Right document ->
      case [aggregate | NAggregate aggregate <- document.parsedSource.spec.nodes, aggregateNamed aggregate] of
        aggregate : _ -> pure (aggregateMachine aggregate)
        [] -> fail ("no aggregate " <> T.unpack aggregateName)
  where
    aggregateNamed :: Aggregate -> Bool
    aggregateNamed aggregate = aggregate.name == aggregateName

-- | Copy the topology workspace fixture into a directory and return the
-- manifest path of the copy.
copyWorkspaceFixture :: FilePath -> IO FilePath
copyWorkspaceFixture directory = do
  forM_ ["service.keiro-workspace", "domain/incident.keiro", "coordination/reaction.keiro"] $ \relative -> do
    original <- resolveTestPath ("test/fixtures/topology/workspace/" <> relative)
    createDirectoryIfMissing True (takeDirectory (directory </> relative))
    BS.readFile original >>= BS.writeFile (directory </> relative)
  pure (directory </> "service.keiro-workspace")

replaceBytes :: BS.ByteString -> BS.ByteString -> BS.ByteString -> BS.ByteString
replaceBytes needle replacement haystack =
  let (prefix, suffix) = BS.breakSubstring needle haystack
   in if BS.null suffix then haystack else prefix <> replacement <> BS.drop (BS.length needle) suffix

-- | Reverse the order of top-level node declarations, keeping the preamble
-- (language, context, layout, ids and enums) in place. Only whole
-- declarations move; nothing inside one is reordered.
reverseNodeDeclarations :: BS.ByteString -> BS.ByteString
reverseNodeDeclarations bytes =
  BS8.unlines (preamble <> concatMap terminate (reverse blocks))
  where
    sourceLines = BS8.lines bytes
    (preamble, rest) = break startsNode sourceLines
    blocks = splitBlocks rest
    splitBlocks [] = []
    splitBlocks (header : remaining) =
      let (body, next) = break startsNode remaining
       in (header : body) : splitBlocks next
    terminate block = reverse (dropWhile (BS8.all isSpace) (reverse block)) <> [""]
    startsNode line = any (\keyword -> (keyword <> " ") `BS.isPrefixOf` line) nodeKeywords
    nodeKeywords =
      [ "aggregate",
        "process",
        "router",
        "workflow",
        "operation",
        "contract",
        "intake",
        "emit",
        "publisher",
        "workqueue",
        "dispatch",
        "readmodel",
        "target",
        "rebuild-group",
        "projection-owner",
        "projection-revision",
        "external-read"
      ]

withoutPositions :: Value -> Value
withoutPositions = \case
  Object document -> Object (KeyMap.mapWithKey strip document)
  other -> other
  where
    strip key value = case (Key.toText key, value) of
      ("members", Array members) -> Array (fmap (dropField "sha256") members)
      ("nodes", Array nodes) -> Array (fmap (dropField "line") nodes)
      _ -> value
    dropField name = \case
      Object fields -> Object (KeyMap.delete (Key.fromText name) fields)
      other -> other

--------------------------------------------------------------------------------
-- Inline sources
--------------------------------------------------------------------------------

reactionSource :: Text
reactionSource =
  T.unlines
    [ "language keiro-dsl 6",
      "context topology-reaction",
      "",
      "id IncidentId prefix=inc",
      "",
      "process IncidentReaction",
      "  name \"incident-reaction\"",
      "  reactions version 1",
      "  input IncidentReported { incidentId:IncidentId }",
      "  correlate input.incidentId via idText",
      "  saga IncidentSaga category \"incidentSaga\"",
      "  target Incident",
      "  projections [ ]",
      "  on IncidentReported",
      "    advance RecordIncident { incidentId }",
      "      accepted",
      "        dispatch Incident@input.incidentId EscalateIncident { incidentId }",
      "          on-appended AckOk ; on-duplicate AckOk ; on-failed Retry",
      "      silent no-action",
      "  dispatch-id strategy=uuidv5 from=(name, correlationId, sourceEventId, targetStreamName, occurrence)",
      "  rejected => halt",
      "  poison => halt",
      "",
      "aggregate IncidentSaga",
      "  regs",
      "  states Open",
      "  command RecordIncident { incidentId }",
      "  event IncidentRecorded = fields(RecordIncident)",
      "  Open -- RecordIncident --> emit IncidentRecorded ; goto Open",
      "",
      "aggregate Incident",
      "  regs",
      "  states Open",
      "  command EscalateIncident { incidentId }",
      "  event IncidentEscalated = fields(EscalateIncident)",
      "  Open -- EscalateIncident --> emit IncidentEscalated ; goto Open"
    ]

projectsSource :: Text
projectsSource =
  T.replace
    "  projections [ ]"
    "  projections [ incident_board ]"
    ( T.replace
        "  Open -- EscalateIncident --> emit IncidentEscalated ; goto Open"
        "  Open -- EscalateIncident --> emit IncidentEscalated ; goto Open\n  projection incident_board key=incidentId"
        reactionSource
    )

danglingSource :: Text
danglingSource =
  T.replace "dispatch Incident@input.incidentId" "dispatch Missing@input.incidentId" reactionSource

operationsSource :: Text
operationsSource =
  T.unlines
    [ "language keiro-dsl 6",
      "context topology-operations",
      "",
      "id TicketId prefix=tkt",
      "",
      "target ticket_board_target {",
      "  schema = \"tickets\"",
      "  table = \"ticket_board\"",
      "  reset = clear",
      "}",
      "",
      "rebuild-group ticket_queries {",
      "  targets = [ ticket_board_target ]",
      "  order = [ ticket_board_target ]",
      "}",
      "",
      "readmodel ticket_board {",
      "  columns {",
      "    ticket_id text required",
      "  }",
      "  version = 1",
      "  shape = \"fnv1a:0000000000000000\"",
      "  freshness = immediate",
      "  group = ticket_queries",
      "  targets = [ ticket_board_target ]",
      "}",
      "",
      "aggregate Ticket",
      "  regs",
      "  states Open",
      "  command OpenTicketCommand { ticketId }",
      "  event TicketOpened = fields(OpenTicketCommand)",
      "  Open -- OpenTicketCommand --> emit TicketOpened ; goto Open",
      "",
      "workflow TicketTriage",
      "  name \"ticket-triage\"",
      "  in TriageInput { ticketId:Id }",
      "  out TriageSummary",
      "  id from input.ticketId via idText",
      "  body",
      "    await triage-decision -> TriageDecision",
      "",
      "operation OpenTicket",
      "  command on Ticket",
      "    stream from ticketId via ticketStream",
      "    project [ ticket_board ]",
      "",
      "operation QueryTickets",
      "  query ticket_board",
      "    input TicketId",
      "    result Maybe TicketRow",
      "",
      "operation SignalTriage",
      "  signal triage-decision of TicketTriage",
      "    key from ticketId via triageWorkflowId",
      "    value TriageDecision",
      "",
      "operation RunTriage",
      "  run TicketTriage",
      "    input TriageInput",
      "    outcome -> TriageRun"
    ]

parseInline :: FilePath -> Text -> Either Text WorkspaceSpec
parseInline path source = case parseSourceDocument path source of
  Left failure -> Left (renderParseFailure failure)
  Right document -> either (Left . T.pack . show) Right (oneMemberParsedDocumentWorkspace path document)

inlineTopology :: FilePath -> Text -> IO ServiceTopology
inlineTopology path source = case parseInline path source of
  Left message -> fail (T.unpack message)
  Right workspace ->
    case buildServiceTopology TopologySingleSource path workspace [(path, memberDigest (TE.encodeUtf8 source))] of
      Left topologyError -> fail (T.unpack (renderTopologyError topologyError))
      Right topology -> pure topology

edgeSummaries :: ServiceTopology -> [(Text, Text, Text, Text, Text, [(Text, Value)])]
edgeSummaries topology =
  [ ( nodeKindText topologyEdge.from.kind,
      topologyEdge.from.name,
      relationText topologyEdge.relation,
      nodeKindText topologyEdge.to.kind,
      topologyEdge.to.name,
      [(Key.toText key, value) | (key, value) <- KeyMap.toList topologyEdge.attributes]
    )
  | topologyEdge <- topology.edges
  ]

--------------------------------------------------------------------------------
-- Decoded documents
--------------------------------------------------------------------------------

decodeDocument :: BS.ByteString -> Maybe Value
decodeDocument = Aeson.decodeStrict

readGolden :: FilePath -> IO Value
readGolden path = do
  resolved <- resolveTestPath path
  bytes <- BS.readFile resolved
  maybe (fail ("golden is not JSON: " <> path)) pure (decodeDocument bytes)

field :: Text -> Value -> Maybe Value
field name = \case
  Object fields -> KeyMap.lookup (Key.fromText name) fields
  _ -> Nothing

textField :: Text -> Value -> Text
textField name value = case field name value of
  Just (String text) -> text
  _ -> ""

listField :: Text -> Value -> [Value]
listField name value = case field name value of
  Just (Array values) -> toList values
  _ -> []

nodeIdentities :: Value -> [(Text, Text)]
nodeIdentities document = [(textField "kind" node, textField "name" node) | node <- listField "nodes" document]

edgeObjects :: Value -> [Value]
edgeObjects = listField "edges"

endpoint :: Text -> Value -> (Text, Text)
endpoint side edgeObject = case field side edgeObject of
  Just ref -> (textField "kind" ref, textField "name" ref)
  Nothing -> ("", "")

relationOf :: Value -> Text
relationOf = textField "relation"

attribute :: Text -> Value -> Maybe Value
attribute name edgeObject = field "attributes" edgeObject >>= field name

--------------------------------------------------------------------------------
-- Running the executable
--------------------------------------------------------------------------------

runTopology :: [FilePath] -> IO (ExitCode, BS.ByteString, Text)
runTopology = runTopologyIn Nothing

-- | Run @keiro-dsl topology@ with the raw stdout bytes. Fixture arguments are
-- resolved against the package or repository root unless a working directory
-- is given.
runTopologyIn :: Maybe FilePath -> [FilePath] -> IO (ExitCode, BS.ByteString, Text)
runTopologyIn workingDirectory arguments = do
  resolved <- case workingDirectory of
    Just _ -> pure arguments
    Nothing -> traverse resolveArgument arguments
  runCli workingDirectory ("topology" : resolved)
  where
    resolveArgument argument
      | "test/fixtures/" `isPrefixOf` argument = resolveTestPath argument
      | otherwise = pure argument

-- | Run the packaged @keiro-dsl@ executable with raw stdout bytes.
runCli :: Maybe FilePath -> [String] -> IO (ExitCode, BS.ByteString, Text)
runCli workingDirectory arguments = do
  (exitCode, stdoutText, stderrText) <-
    readCreateProcessWithExitCode ((proc "keiro-dsl" arguments) {cwd = workingDirectory}) ""
  pure (exitCode, TE.encodeUtf8 (T.pack stdoutText), T.pack stderrText)

-- | The generator version changes on every release; goldens store a
-- placeholder so a version bump does not rewrite every document.
withVersionPlaceholder :: BS.ByteString -> BS.ByteString
withVersionPlaceholder bytes =
  let (prefix, suffix) = BS.breakSubstring needle bytes
   in if BS.null suffix then bytes else prefix <> placeholder <> BS.drop (BS.length needle) suffix
  where
    needle = "\"generator\":{\"tool\":\"keiro-dsl\",\"version\":\"" <> BS8.pack (showVersion Package.version) <> "\"}"
    placeholder = "\"generator\":{\"tool\":\"keiro-dsl\",\"version\":\"<version>\"}"

assertMatchesByteGolden :: FilePath -> BS.ByteString -> IO ()
assertMatchesByteGolden path actual = do
  update <- lookupEnv "KEIRO_DSL_UPDATE_GOLDENS"
  if update == Just "1"
    then do
      resolved <- resolveGoldenWritePath path
      BS.writeFile resolved actual
    else do
      resolved <- resolveTestPath path
      BS.readFile resolved >>= (`shouldBe` actual)

-- | Where a golden should be written when it may not exist yet: beside the
-- fixture directory that does exist.
resolveGoldenWritePath :: FilePath -> IO FilePath
resolveGoldenWritePath path = do
  existing <- filterM doesFileExist [path, "keiro-dsl" </> path]
  case existing of
    found : _ -> pure found
    [] -> do
      fixtureDirectories <- filterM (doesFileExist . (</> "hospital-capacity.keiro")) ["test/fixtures/topology", "keiro-dsl/test/fixtures/topology"]
      case fixtureDirectories of
        directory : _ -> pure (takeDirectory directory </> dropPrefix "test/fixtures/" path)
        [] -> fail ("cannot locate the topology fixture directory for " <> path)
  where
    dropPrefix prefix value = if prefix `isPrefixOf` value then drop (length prefix) value else value

-- | Locate a repo file regardless of the test process's current directory.
resolveTestPath :: FilePath -> IO FilePath
resolveTestPath rel = do
  override <- lookupEnv "KEIRO_DSL_TEST_ROOT"
  let candidates = [rel, "keiro-dsl" </> rel] <> maybe [] (\root -> [root </> rel]) override
  existing <- filterM doesFileExist candidates
  case existing of
    path : _ -> pure path
    [] -> fail ("unable to locate keiro-dsl test file " <> show rel <> "; tried " <> show candidates)

withTempDirectory :: String -> (FilePath -> IO a) -> IO a
withTempDirectory template = bracket acquire removePathForcibly
  where
    acquire = do
      base <- getTemporaryDirectory
      (path, handle) <- openTempFile base template
      hClose handle
      removeFile path
      createDirectory path
      pure path
