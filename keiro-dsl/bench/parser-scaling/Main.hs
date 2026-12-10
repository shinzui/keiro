module Main (main) where

import Control.DeepSeq (force)
import Control.Exception (evaluate)
import Control.Monad (forM_, unless)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import Keiro.Dsl.Frontend (parseSurfaceSource, renderFrontendFailure)
import Keiro.Dsl.Grammar (Node (..), Spec (..))
import Keiro.Dsl.LanguageVersion (ParsedSource (..))
import Keiro.Dsl.Parser (parseSource, renderParseFailure)
import Keiro.Dsl.Scaffold (ScaffoldModule (..), defaultContext, firewallBreaches, scaffoldAggregateForService)
import Keiro.Dsl.ScaffoldRun (scaffoldServiceModules)
import Keiro.Dsl.SemanticContract (checkedSource)
import Keiro.Dsl.Syntax (SurfaceSource)
import Keiro.Dsl.Validate (validateService)
import Keiro.Dsl.Workspace
  ( ContentSource (..),
    WorkspaceSpec,
    loadWorkspace,
    renderWorkspaceFailure,
  )
import Test.Tasty.Bench (Benchmark, bench, bgroup, defaultMain, whnf, whnfIO)

data SourceFixture = SourceFixture
  { fixtureAggregateCount :: !Int,
    fixtureConstructCount :: !Int,
    fixtureSource :: !Text
  }

-- | A source fixture parsed once before timing, so the @source-check@ group
-- measures validation of a guard-heavy source and nothing else.
data CheckFixture = CheckFixture
  { checkSourceFixture :: !SourceFixture,
    checkParsed :: !ParsedSource
  }

data WorkspaceFixture = WorkspaceFixture
  { fixtureMemberCount :: !Int,
    fixtureAggregateCount :: !Int,
    fixtureTotalConstructCount :: !Int,
    fixtureManifestPath :: !FilePath,
    fixtureContents :: !(Map FilePath Text)
  }

data OutcomeFixture = OutcomeFixture
  { fixtureSilentEdgeCount :: !Int,
    fixtureOutcomeSource :: !Text
  }

data TypeGraphFixture = TypeGraphFixture
  { fixtureMappedCount :: !Int,
    fixtureRouterCount :: !Int,
    fixtureTypeGraphParsed :: !ParsedSource
  }

main :: IO ()
main = do
  let sourceFixtures = map (uncurry sourceFixture) sourceShapes
      outcomeFixtures = map outcomeFixture outcomeShapes
      typeGraphFixtures = map (uncurry typeGraphFixture) typeGraphShapes
      checkFixtures = map checkFixture sourceFixtures
      workspaceFixtures =
        [ workspaceFixture memberCount aggregateCount transitionsPerAggregate
        | (memberCount, aggregateCount, transitionsPerAggregate) <- workspaceShapes
        ]
  -- Build and force immutable inputs directly before registering benchmarks.
  -- tasty-bench's env accessor is deliberately unnecessary here and would
  -- reintroduce a lazy resource thunk around these already prepared values.
  forceFixtures sourceFixtures workspaceFixtures outcomeFixtures typeGraphFixtures
  forM_ checkFixtures $ \CheckFixture {checkParsed} -> evaluate checkParsed
  preflightFixtures sourceFixtures workspaceFixtures outcomeFixtures typeGraphFixtures
  forM_ checkFixtures $ \fixture -> evaluate (checkSourceOrFail fixture)
  defaultMain (benchmarks sourceFixtures workspaceFixtures checkFixtures outcomeFixtures typeGraphFixtures)

sourceShapes :: [(Int, Int)]
sourceShapes = [(8, 4), (8, 8), (8, 16), (8, 32)]

workspaceShapes :: [(Int, Int, Int)]
workspaceShapes = [(1, 8, 16), (2, 8, 16), (4, 8, 16), (8, 8, 16)]

outcomeShapes :: [Int]
outcomeShapes = [8, 32, 128, 512]

typeGraphShapes :: [(Int, Int)]
typeGraphShapes = [(16, 2), (32, 4), (64, 8), (64, 16)]

forceFixtures :: [SourceFixture] -> [WorkspaceFixture] -> [OutcomeFixture] -> [TypeGraphFixture] -> IO ()
forceFixtures sourceFixtures workspaceFixtures outcomeFixtures typeGraphFixtures = do
  forM_ sourceFixtures $ \SourceFixture {fixtureSource} ->
    evaluate (force fixtureSource)
  forM_ workspaceFixtures $ \WorkspaceFixture {fixtureContents} ->
    evaluate (force fixtureContents)
  forM_ outcomeFixtures $ \OutcomeFixture {fixtureOutcomeSource} ->
    evaluate (force fixtureOutcomeSource)
  forM_ typeGraphFixtures $ \TypeGraphFixture {fixtureTypeGraphParsed} ->
    evaluate fixtureTypeGraphParsed

preflightFixtures :: [SourceFixture] -> [WorkspaceFixture] -> [OutcomeFixture] -> [TypeGraphFixture] -> IO ()
preflightFixtures sourceFixtures workspaceFixtures outcomeFixtures typeGraphFixtures = do
  forM_ sourceFixtures $ \fixture@SourceFixture {fixtureSource} -> do
    _ <- evaluate (parseSurfaceOrFail (sourcePath fixture) fixtureSource)
    _ <- evaluate (parseCompatibilityOrFail (sourcePath fixture) fixtureSource)
    pure ()
  forM_ workspaceFixtures loadWorkspaceOrFail
  forM_ outcomeFixtures $ \fixture -> do
    _ <- evaluate (checkOutcomeOrFail fixture)
    let modules = generateOutcomeModulesOrFail fixture
        eventStream = outcomeEventStreamOrFail modules
        armCount = T.count " -> SilentRejected" eventStream + T.count " -> SilentNoOp" eventStream
    _ <- evaluate (sum (map (T.length . (.text)) modules))
    unless (armCount == (.fixtureSilentEdgeCount) fixture) $
      error ("outcome classifier arm count mismatch for " <> outcomeLabel fixture)
    unless (firewallBreaches modules == []) $
      error ("outcome fixture breached generated symbolic firewall for " <> outcomeLabel fixture)
    forM_ ["Data.Map", "lookup", "find", "edgesOut"] $ \forbidden ->
      unless (not (forbidden `T.isInfixOf` eventStream)) $
        error ("outcome classifier contains forbidden dispatch token " <> T.unpack forbidden)
    pure ()
  forM_ (zip outcomeFixtures (drop 1 outcomeFixtures)) $ \(smaller, larger) -> do
    let smallerBytes = generateOutcomeBytesOrFail smaller
        largerBytes = generateOutcomeBytesOrFail larger
    unless (largerBytes <= 6 * smallerBytes) $
      error
        ( "outcome generated source grew by more than sixfold across a fourfold edge increase: "
            <> show smallerBytes
            <> " -> "
            <> show largerBytes
        )
  forM_ typeGraphFixtures $ \fixture -> do
    _ <- evaluate (checkTypeGraphOrFail fixture)
    _ <- evaluate (scaffoldTypeGraphBytes fixture)
    pure ()

benchmarks :: [SourceFixture] -> [WorkspaceFixture] -> [CheckFixture] -> [OutcomeFixture] -> [TypeGraphFixture] -> [Benchmark]
benchmarks sourceFixtures workspaceFixtures checkFixtures outcomeFixtures typeGraphFixtures =
  -- Weak-head evaluation is sufficient: producing the outer Right requires
  -- each Megaparsec route to consume its explicit eof, and loadWorkspace does
  -- all member reads, parses, and composition before returning its Either.
  -- The public parse results intentionally have no NFData instance.
  [ bgroup "surface-source" (map surfaceBenchmark sourceFixtures),
    bgroup "compatibility-source" (map compatibilityBenchmark sourceFixtures),
    bgroup "workspace" (map workspaceBenchmark workspaceFixtures),
    bgroup "source-check" (map sourceCheckBenchmark checkFixtures),
    bgroup
      "domain-outcomes"
      [ bgroup "check" (map outcomeCheckBenchmark outcomeFixtures),
        bgroup "generate" (map outcomeGenerationBenchmark outcomeFixtures)
      ],
    bgroup
      "type-graph"
      [ bgroup "service-check" (map typeGraphCheckBenchmark typeGraphFixtures),
        bgroup "service-scaffold-plan" (map typeGraphScaffoldBenchmark typeGraphFixtures)
      ]
  ]

surfaceBenchmark :: SourceFixture -> Benchmark
surfaceBenchmark fixture@SourceFixture {fixtureSource} =
  bench (sourceLabel fixture) $
    whnf (parseSurfaceSource (sourcePath fixture)) fixtureSource

compatibilityBenchmark :: SourceFixture -> Benchmark
compatibilityBenchmark fixture@SourceFixture {fixtureSource} =
  bench (sourceLabel fixture) $
    whnf (parseSource (sourcePath fixture)) fixtureSource

workspaceBenchmark :: WorkspaceFixture -> Benchmark
workspaceBenchmark fixture@WorkspaceFixture {fixtureMemberCount, fixtureAggregateCount, fixtureTotalConstructCount, fixtureContents} =
  bench
    ( "members-"
        <> show fixtureMemberCount
        <> "-aggregates-"
        <> show fixtureAggregateCount
        <> "-transitions-"
        <> show fixtureTotalConstructCount
        <> "-chars-"
        <> show (sum (map T.length (Map.elems fixtureContents)))
    )
    (whnfIO (loadWorkspaceOrFail fixture))

sourceCheckBenchmark :: CheckFixture -> Benchmark
sourceCheckBenchmark CheckFixture {checkSourceFixture, checkParsed} =
  bench (sourceLabel checkSourceFixture) $
    whnf (length . validateService . checkedSource) checkParsed

outcomeCheckBenchmark :: OutcomeFixture -> Benchmark
outcomeCheckBenchmark fixture =
  bench (outcomeLabel fixture) $ whnf checkOutcomeOrFail fixture

outcomeGenerationBenchmark :: OutcomeFixture -> Benchmark
outcomeGenerationBenchmark fixture =
  bench (outcomeLabel fixture) $ whnf generateOutcomeBytesOrFail fixture

typeGraphCheckBenchmark :: TypeGraphFixture -> Benchmark
typeGraphCheckBenchmark fixture =
  bench (typeGraphLabel fixture) $ whnf checkTypeGraphOrFail fixture

typeGraphScaffoldBenchmark :: TypeGraphFixture -> Benchmark
typeGraphScaffoldBenchmark fixture =
  bench (typeGraphLabel fixture) $ whnf scaffoldTypeGraphBytes fixture

sourceFixture :: Int -> Int -> SourceFixture
sourceFixture fixtureAggregateCount fixtureTransitionsPerAggregate =
  SourceFixture
    { fixtureAggregateCount,
      fixtureConstructCount = fixtureAggregateCount * fixtureTransitionsPerAggregate,
      fixtureSource = nestedSpecification "parser-bench" 0 fixtureAggregateCount fixtureTransitionsPerAggregate
    }

checkFixture :: SourceFixture -> CheckFixture
checkFixture fixture@SourceFixture {fixtureSource} =
  CheckFixture
    { checkSourceFixture = fixture,
      checkParsed = parseCompatibilityOrFail (sourcePath fixture) fixtureSource
    }

-- | The guard-heavy source fixtures are valid Language 6; a diagnostic here
-- means the fixture text drifted and the timing would measure an error path.
checkSourceOrFail :: CheckFixture -> Int
checkSourceOrFail CheckFixture {checkSourceFixture, checkParsed} =
  case validateService (checkedSource checkParsed) of
    [] -> (.fixtureConstructCount) checkSourceFixture
    diagnostics -> error ("source-check benchmark validation failed: " <> show diagnostics)

sourceLabel :: SourceFixture -> String
sourceLabel SourceFixture {fixtureAggregateCount, fixtureConstructCount, fixtureSource} =
  "aggregates-"
    <> show fixtureAggregateCount
    <> "-transitions-"
    <> show fixtureConstructCount
    <> "-chars-"
    <> show (T.length fixtureSource)

sourcePath :: SourceFixture -> FilePath
sourcePath SourceFixture {fixtureConstructCount} = "parser-bench-" <> show fixtureConstructCount <> ".keiro"

nestedSpecification :: Text -> Int -> Int -> Int -> Text
nestedSpecification contextName firstAggregate aggregateCount transitionsPerAggregate =
  T.unlines
    [ "language keiro-dsl 6",
      "context " <> contextName
    ]
    <> T.concat
      [ aggregateDefinition index transitionsPerAggregate
      | index <- [firstAggregate .. firstAggregate + aggregateCount - 1]
      ]

aggregateDefinition :: Int -> Int -> Text
aggregateDefinition index transitionCount =
  T.unlines
    ( [ "",
        "aggregate " <> aggregateName,
        "  regs",
        "    count Natural = 0",
        "    limit Natural = 100",
        "    label Text = \"ready # literal\"",
        "  states " <> T.unwords [stateName stateIndex <> terminalMarker stateIndex | stateIndex <- [0 .. transitionCount]]
      ]
        <> concatMap commandAndEvent transitionIndexes
        <> concatMap transition transitionIndexes
    )
  where
    aggregateName = "BenchAggregate" <> paddedDecimal index
    transitionIndexes = [0 .. transitionCount - 1]
    stateName stateIndex = "State" <> paddedDecimal stateIndex
    terminalMarker stateIndex
      | stateIndex == transitionCount = "!"
      | otherwise = ""
    commandName transitionIndex = "Advance" <> paddedDecimal transitionIndex
    eventName transitionIndex = "Advanced" <> paddedDecimal transitionIndex
    commandAndEvent transitionIndex =
      [ "  command " <> commandName transitionIndex <> " { amount:Natural delta:Natural note:Text }",
        "  event " <> eventName transitionIndex <> " = fields(" <> commandName transitionIndex <> ")"
      ]
    transition transitionIndex =
      [ "  " <> stateName transitionIndex <> " -- " <> commandName transitionIndex <> " -->",
        "    guard cmd.amount + cmd.delta > reg.count && reg.limit >= cmd.amount",
        "    write count := reg.count + cmd.amount",
        "    write limit := reg.limit + cmd.delta",
        "    write label := cmd.note",
        "    emit " <> eventName transitionIndex,
        "    goto " <> stateName (transitionIndex + 1)
      ]

paddedDecimal :: Int -> Text
paddedDecimal number =
  let rendered = T.pack (show number)
   in T.replicate (6 - T.length rendered) "0" <> rendered

outcomeFixture :: Int -> OutcomeFixture
outcomeFixture fixtureSilentEdgeCount =
  OutcomeFixture
    { fixtureSilentEdgeCount,
      fixtureOutcomeSource = outcomeSpecification fixtureSilentEdgeCount
    }

outcomeLabel :: OutcomeFixture -> String
outcomeLabel fixture@OutcomeFixture {fixtureSilentEdgeCount, fixtureOutcomeSource} =
  "silent-edges-"
    <> show fixtureSilentEdgeCount
    <> "-chars-"
    <> show (T.length fixtureOutcomeSource)
    <> "-generated-bytes-"
    <> show (generateOutcomeBytesOrFail fixture)

outcomePath :: OutcomeFixture -> FilePath
outcomePath OutcomeFixture {fixtureSilentEdgeCount} =
  "domain-outcomes-" <> show fixtureSilentEdgeCount <> ".keiro"

outcomeSpecification :: Int -> Text
outcomeSpecification silentEdgeCount =
  T.unlines
    [ "language keiro-dsl 6",
      "context domain-outcome-bench",
      "",
      "enum BenchRejection { Rejected=rejected }",
      "enum BenchNoOp { Duplicate=duplicate }",
      "",
      "aggregate BenchOutcome",
      "  domain-outcomes rejection=BenchRejection no-op=BenchNoOp",
      "  regs",
      "    marker Text = \"ready\"",
      "  states Ready",
      "",
      "  command Accept { token:Text }",
      "  event Accepted = fields(Accept)"
    ]
    <> T.concat
      [ T.unlines
          [ "  command Silent" <> paddedDecimal edgeIndex <> " { token:Text }"
          ]
      | edgeIndex <- [0 .. silentEdgeCount - 1]
      ]
    <> T.unlines
      [ "",
        "  Ready -- Accept -->",
        "    outcome accepted",
        "    emit Accepted",
        "    goto Ready"
      ]
    <> T.concat
      [ T.unlines
          [ "",
            "  Ready -- Silent" <> paddedDecimal edgeIndex <> " -->",
            if even edgeIndex
              then "    outcome rejected BenchRejection.Rejected"
              else "    outcome no-op BenchNoOp.Duplicate",
            "    goto Ready"
          ]
      | edgeIndex <- [0 .. silentEdgeCount - 1]
      ]

checkOutcomeOrFail :: OutcomeFixture -> Int
checkOutcomeOrFail fixture =
  case parseSource (outcomePath fixture) ((.fixtureOutcomeSource) fixture) of
    Left failure -> error (T.unpack (renderParseFailure failure))
    Right parsed -> case validateService (checkedSource parsed) of
      [] -> (.fixtureSilentEdgeCount) fixture
      diagnostics -> error ("outcome benchmark validation failed: " <> show diagnostics)

generateOutcomeBytesOrFail :: OutcomeFixture -> Int
generateOutcomeBytesOrFail = sum . map (T.length . (.text)) . generateOutcomeModulesOrFail

generateOutcomeModulesOrFail :: OutcomeFixture -> [ScaffoldModule]
generateOutcomeModulesOrFail fixture =
  case parseSource (outcomePath fixture) ((.fixtureOutcomeSource) fixture) of
    Left failure -> error (T.unpack (renderParseFailure failure))
    Right parsed -> case [aggregate | NAggregate aggregate <- (.nodes) ((.spec) parsed)] of
      [aggregate] ->
        scaffoldAggregateForService
          (defaultContext ((.context) ((.spec) parsed)))
          (checkedSource parsed)
          aggregate
      aggregates -> error ("outcome benchmark expected one aggregate, got " <> show (length aggregates))

outcomeEventStreamOrFail :: [ScaffoldModule] -> Text
outcomeEventStreamOrFail modules =
  case [ (.text) scaffoldModule
       | scaffoldModule <- modules,
         "/EventStream.hs" `T.isSuffixOf` T.pack ((.path) scaffoldModule)
       ] of
    [eventStream] -> eventStream
    eventStreams -> error ("outcome benchmark expected one event-stream module, got " <> show (length eventStreams))

typeGraphFixture :: Int -> Int -> TypeGraphFixture
typeGraphFixture fixtureMappedCount fixtureRouterCount =
  TypeGraphFixture
    { fixtureMappedCount,
      fixtureRouterCount,
      fixtureTypeGraphParsed =
        parseCompatibilityOrFail
          ("type-graph-" <> show fixtureMappedCount <> "-" <> show fixtureRouterCount <> ".keiro")
          (typeGraphSpecification fixtureMappedCount fixtureRouterCount)
    }

typeGraphLabel :: TypeGraphFixture -> String
typeGraphLabel TypeGraphFixture {fixtureMappedCount, fixtureRouterCount} =
  "m" <> show fixtureMappedCount <> "-r" <> show fixtureRouterCount

checkTypeGraphOrFail :: TypeGraphFixture -> Int
checkTypeGraphOrFail fixture@TypeGraphFixture {fixtureTypeGraphParsed} =
  case validateService (checkedSource fixtureTypeGraphParsed) of
    [] -> (.fixtureMappedCount) fixture + (.fixtureRouterCount) fixture
    diagnostics -> error ("type-graph benchmark validation failed: " <> show diagnostics)

scaffoldTypeGraphBytes :: TypeGraphFixture -> Int
scaffoldTypeGraphBytes TypeGraphFixture {fixtureTypeGraphParsed} =
  let spec = (.spec) fixtureTypeGraphParsed
      service = checkedSource fixtureTypeGraphParsed
   in sum
        ( map
            (T.length . (.text))
            (scaffoldServiceModules (defaultContext ((.context) spec)) service)
        )

typeGraphSpecification :: Int -> Int -> Text
typeGraphSpecification mappedCount routerCount
  | mappedCount < 2 = error "type-graph fixture needs at least two mapped declarations"
  | routerCount < 1 = error "type-graph fixture needs at least one router"
  | otherwise =
      T.unlines
        [ "language keiro-dsl 6",
          "context type-graph-bench",
          ""
        ]
        <> T.concat (map chainedMappedDefinition [0 .. mappedCount - 3])
        <> routeInputDefinition
        <> routeRowDefinition
        <> typeGraphServiceDefinition
        <> T.concat (map routerDefinition [0 .. routerCount - 1])

chainedMappedDefinition :: Int -> Text
chainedMappedDefinition index =
  T.unlines
    [ "mapped structural record " <> typeName <> " {",
      "  haskell package=keiro-dsl module=Benchmark.TypeGraph.Domain type=" <> typeName,
      "  binding = \"Benchmark.TypeGraph.Bindings." <> lowerName <> "Binding\"",
      "  binding-version = \"1\"",
      "  canonical-type = \"benchmark.type-graph." <> typeName <> ".v1\"",
      "  fixtures = \"Benchmark.TypeGraph.Bindings." <> lowerName <> "Cases\"",
      "  wire object constructor=" <> typeName <> " unknown-fields=reject {",
      "    value as \"value\" : " <> fieldType <> " required",
      "  }",
      "}",
      ""
    ]
  where
    typeName = "BenchMapped" <> paddedDecimal index
    lowerName = "benchMapped" <> paddedDecimal index
    fieldType
      | index == 0 = "Text"
      | otherwise = "BenchMapped" <> paddedDecimal (index - 1)

routeInputDefinition :: Text
routeInputDefinition =
  T.unlines
    [ "mapped structural record BenchRouteInput {",
      "  haskell package=keiro-dsl module=Benchmark.TypeGraph.Domain type=BenchRouteInput",
      "  binding = \"Benchmark.TypeGraph.Bindings.benchRouteInputBinding\"",
      "  binding-version = \"1\"",
      "  canonical-type = \"benchmark.type-graph.BenchRouteInput.v1\"",
      "  fixtures = \"Benchmark.TypeGraph.Bindings.benchRouteInputCases\"",
      "  wire object constructor=BenchRouteInput unknown-fields=reject {",
      "    transferNeedId as \"transfer_need_id\" : Text required",
      "    region as \"region\" : Text required",
      "  }",
      "}",
      ""
    ]

routeRowDefinition :: Text
routeRowDefinition =
  T.unlines
    [ "mapped structural record BenchRouteRow {",
      "  haskell package=keiro-dsl module=Benchmark.TypeGraph.Domain type=BenchRouteRow",
      "  binding = \"Benchmark.TypeGraph.Bindings.benchRouteRowBinding\"",
      "  binding-version = \"1\"",
      "  canonical-type = \"benchmark.type-graph.BenchRouteRow.v1\"",
      "  fixtures = \"Benchmark.TypeGraph.Bindings.benchRouteRowCases\"",
      "  wire object constructor=BenchRouteRow unknown-fields=reject {",
      "    hospitalId as \"hospital_id\" : Text required",
      "    region as \"region\" : Text required",
      "    availableBeds as \"available_beds\" : Int required",
      "  }",
      "}",
      ""
    ]

typeGraphServiceDefinition :: Text
typeGraphServiceDefinition =
  T.unlines
    [ "target bench_route_table {",
      "  schema = \"public\"",
      "  table = \"bench_route\"",
      "  reset = clear",
      "}",
      "",
      "rebuild-group reporting {",
      "  targets = [ bench_route_table ]",
      "  order = [ bench_route_table ]",
      "}",
      "",
      "projection-owner bench_route_writer {",
      "  source = category \"benchRoute\"",
      "  delivery = subscription",
      "  group = reporting",
      "  targets = [ bench_route_table ]",
      "  order = 10",
      "  subscription = \"type-graph-bench-route\"",
      "  dedup = \"type-graph-bench-route-v1\"",
      "  checkpoint-on-missing = fail",
      "  replay = explicit",
      "}",
      "",
      "readmodel bench_route {",
      "  columns {}",
      "  query input = BenchRouteInput",
      "  query result = List BenchRouteRow",
      "  version = 1",
      "  shape = \"fnv1a:3c07a19c552c3547\"",
      "  freshness = immediate",
      "  group = reporting",
      "  targets = [ bench_route_table ]",
      "}",
      "",
      "aggregate BenchHospital",
      "  regs",
      "    routed Bool = False",
      "  states Open Routed!",
      "",
      "  command RouteAcceptedTransferNeed { transferNeedId:Text hospitalId:Text }",
      "  event TransferNeedRouted = fields(RouteAcceptedTransferNeed)",
      "",
      "  Open -- RouteAcceptedTransferNeed --> write routed := true ; emit TransferNeedRouted ; goto Routed",
      "",
      "  wire kind=ctorName fields=camelCase schemaVersion=1",
      ""
    ]

routerDefinition :: Int -> Text
routerDefinition index =
  T.unlines
    [ "router BenchRouter" <> suffix,
      "  name \"bench-router-" <> suffix <> "\"",
      "  input AcceptedHospitalTransferNeed" <> suffix <> " : BenchRouteInput",
      "  key input.transferNeedId",
      "  resolve declarative {",
      "    identity = \"bench-route-selection-" <> suffix <> "\"",
      "    version = 1",
      "    query = read-model bench_route with input",
      "    where = row.region == input.region && row.availableBeds > 0",
      "    recipient = row.hospitalId",
      "    order = target-stream",
      "    dedupe = target-stream",
      "    max-recipients = 64",
      "    empty => ack",
      "    failure => retry",
      "    redelivery = stable-union",
      "    partial = retain-successes",
      "  }",
      "  target BenchHospital",
      "  projections []",
      "  dispatch-each RouteAcceptedTransferNeed {",
      "    transferNeedId=input.transferNeedId",
      "    hospitalId=row.hospitalId",
      "  }",
      "    on-appended AckOk ; on-duplicate Retry ; on-failed Retry",
      "  dispatch-id strategy=uuidv5 from=(name, key, sourceEventId, targetStreamName, occurrence)",
      "  rejected => halt",
      "  poison => halt",
      ""
    ]
  where
    suffix = paddedDecimal index

workspaceFixture :: Int -> Int -> Int -> WorkspaceFixture
workspaceFixture memberCount aggregateCount transitionsPerAggregate
  | aggregateCount `mod` memberCount /= 0 =
      error "workspace fixture aggregate count must divide evenly across members"
  | otherwise =
      WorkspaceFixture
        { fixtureMemberCount = memberCount,
          fixtureAggregateCount = aggregateCount,
          fixtureTotalConstructCount = aggregateCount * transitionsPerAggregate,
          fixtureManifestPath = manifestPath,
          fixtureContents = Map.insert manifestPath manifest members
        }
  where
    manifestPath = "service.keiro-workspace"
    aggregatesPerMember = aggregateCount `div` memberCount
    memberRows =
      [ ( memberPath memberIndex,
          nestedSpecification
            "parser-bench-workspace"
            (memberIndex * aggregatesPerMember)
            aggregatesPerMember
            transitionsPerAggregate
        )
      | memberIndex <- [0 .. memberCount - 1]
      ]
    members = Map.fromList memberRows
    manifest =
      T.unlines
        ( "service parser-bench-workspace"
            : ["spec " <> T.pack path | (path, _) <- memberRows]
        )

memberPath :: Int -> FilePath
memberPath memberIndex = "member-" <> T.unpack (paddedDecimal memberIndex) <> ".keiro"

parseSurfaceOrFail :: FilePath -> Text -> SurfaceSource
parseSurfaceOrFail path source =
  case parseSurfaceSource path source of
    Left failure -> error (T.unpack (renderFrontendFailure failure))
    Right parsed -> parsed

parseCompatibilityOrFail :: FilePath -> Text -> ParsedSource
parseCompatibilityOrFail path source =
  case parseSource path source of
    Left failure -> error (T.unpack (renderParseFailure failure))
    Right parsed -> parsed

loadWorkspaceOrFail :: WorkspaceFixture -> IO WorkspaceSpec
loadWorkspaceOrFail WorkspaceFixture {fixtureManifestPath, fixtureContents} = do
  result <- loadWorkspace contentSource fixtureManifestPath
  case result of
    Left failure -> error (T.unpack (T.unlines (renderWorkspaceFailure fixtureManifestPath failure)))
    Right workspace -> pure workspace
  where
    contentSource =
      ContentSource
        { csRead = \path ->
            pure $
              maybe
                (Left ("missing in-memory benchmark fixture: " <> T.pack path))
                Right
                (Map.lookup path fixtureContents)
        }
