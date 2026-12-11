-- | Declarations parse in any order (plan 358, milestone M2; BUG-21).
--
-- Several parsers read identifiers until they cannot: an aggregate's @states@
-- line and its transitions, and a query operation's result type. A top-level
-- declaration whose first word is not reserved (@target@, @fragment@,
-- @rebuild-group@, @external-read@, a later @language@ preamble) used to be
-- read into the block before it. These examples parse every ordered pair of
-- declaration kinds, including the ways an aggregate or an operation can end.
module Keiro.Dsl.DeclarationOrderSpec (declarationOrderSpec) where

import Control.Monad (forM_)
import Data.List (sort, sortOn)
import Data.Text (Text)
import Data.Text qualified as T
import Keiro.Dsl.Grammar qualified as G
import Keiro.Dsl.LanguageVersion (ParsedSource (..), SourceLanguageDiagnostic (..), SourceLanguageErrorCode (..))
import Keiro.Dsl.Parser (ParseFailure (..), parseSource, renderParseFailure)
import Keiro.Dsl.SemanticContract (checkedSource)
import Keiro.Dsl.Validate (Diagnostic (..), validateService)
import Keiro.Dsl.Workspace (relocateLocs)
import Test.Hspec
import Test.Hspec.QuickCheck (modifyMaxSuccess)
import Test.QuickCheck (counterexample, forAll, ioProperty, shuffle, (===))

declarationOrderSpec :: Spec
declarationOrderSpec = describe "declaration order" $ do
  it "parses every ordered pair of declaration kinds" $ do
    singles <- traverse (\(label, block) -> (label,) <$> parseBlocks label [block]) declarationBlocks
    let pairs =
          [ (firstLabel <> " then " <> secondLabel, firstBlock, secondBlock, appendSpecs first.spec second.spec)
          | ((firstLabel, firstBlock), (_, first)) <- zip declarationBlocks singles,
            ((secondLabel, secondBlock), (_, second)) <- zip declarationBlocks singles,
            firstLabel /= secondLabel
          ]
        pairFailure (label, firstBlock, secondBlock, expected) =
          case parseSource "declaration-order.keiro" (sourceOf [firstBlock, secondBlock]) of
            Left _ -> Just (label <> ": does not parse")
            Right pair
              | normalized pair.spec == normalized expected -> Nothing
              | otherwise -> Just (label <> ": parses to a different specification")
    -- Every failing pair is listed, so a regression names its whole extent.
    [failure | Just failure <- map pairFailure pairs] `shouldBe` []

  it "parses every rotation of the declaration kinds to the same specification" $ do
    original <- parseBlocks "original order" (map snd declarationBlocks)
    forM_ [1 .. length declarationBlocks - 1] $ \offset -> do
      let (front, back) = splitAt offset declarationBlocks
          label = "rotation " <> show offset
      rotated <- parseBlocks label (map snd (back <> front))
      (label, orderFree rotated) `shouldBe` (label, orderFree original)

  modifyMaxSuccess (const 200) $
    it "parses every shuffle of the declaration kinds to the same specification" $
      forAll (shuffle [0 .. length declarationBlocks - 1]) $ \order ->
        let shuffled = map (declarationBlocks !!) order
         in counterexample (unwords (map fst shuffled)) $
              ioProperty $ do
                original <- parseBlocks "original order" (map snd declarationBlocks)
                reordered <- parseBlocks "shuffle" (map snd shuffled)
                pure (orderFree reordered === orderFree original)

  it "reports a later preamble as DuplicateLanguagePreamble after every declaration kind" $
    forM_ declarationBlocks $ \(label, block) ->
      case parseSource "later-preamble.keiro" (sourceOf [block, "language keiro-dsl 6\n"]) of
        Left (SourceLanguageFailure diagnostic) -> (label, diagnostic.errorCode) `shouldBe` (label, DuplicateLanguagePreamble)
        Left failure -> expectationFailure (label <> ": " <> T.unpack (renderParseFailure failure))
        Right _ -> expectationFailure (label <> ": a later preamble parsed")

  it "keeps declaration words usable as identifiers"
    $ forM_
      [ "test/fixtures/language-identifier-language6.keiro",
        "test/fixtures/workflow-fragments/contextual-identifiers.keiro",
        "test/fixtures/contextual-declaration-words.keiro"
      ]
    $ \path -> do
      content <- readFileText path
      case parseSource path content of
        Left failure -> expectationFailure (path <> ": " <> T.unpack (renderParseFailure failure))
        Right parsed -> (path, map (.code) (validateService (checkedSource parsed))) `shouldBe` (path, [])
  where
    readFileText path = T.pack <$> readFile path

-- | One small block per alternative of the top-level declaration parser, with
-- every distinct way an aggregate or an operation can end. Names are distinct
-- so that any two blocks form a source.
declarationBlocks :: [(String, Text)]
declarationBlocks =
  [ ("id", "id WidgetId prefix=widget\n"),
    ("enum", "enum Shade { Light=light Dark=dark }\n"),
    ("rule", "rule isDark : Shade -> Bool\n  ex Light => false ; Dark => true\n"),
    ( "mapped",
      T.unlines
        [ "mapped opaque OrderPayload {",
          "  haskell package=keiro-dsl module=CatalogDemo.MappedDomain type=OrderPayload",
          "  codec = \"catalog-demo.order-payload.json\"",
          "  version = \"1\"",
          "  fixtures = \"CatalogDemo.MappedBindings.orderPayloadCases\"",
          "}"
        ]
    ),
    ( "router",
      T.unlines
        [ "router PagingRouter",
          "  name \"paging-router\"",
          "  input IncidentRaised { incidentId service }",
          "  key input.incidentId via idText",
          "  resolve stable via hole row { responderId }",
          "  target Page",
          "  projections [ ]",
          "  dispatch-each SendPage { incidentId=input.incidentId responderId=resolved.responderId }",
          "    on-appended AckOk ; on-duplicate AckOk ; on-failed Retry",
          "  dispatch-id strategy=uuidv5 from=(name, key, sourceEventId, targetStreamName, occurrence)",
          "  rejected => halt",
          "  poison => halt"
        ]
    ),
    ( "process",
      T.unlines
        [ "process IncidentProcess",
          "  name \"incident-process\"",
          "  reactions version 1",
          "  input IncidentInput { incidentId:Text observedAt:Time }",
          "  correlate input.incidentId via idText",
          "  saga IncidentSaga category \"incidentSaga\"",
          "  target Incident",
          "  projections [ ]",
          "",
          "  on IncidentInput",
          "    no-action",
          "",
          "  dispatch-id strategy=uuidv5 from=(name, correlationId, sourceEventId, targetStreamName, occurrence)",
          "  rejected => halt",
          "  poison => halt"
        ]
    ),
    ( "contract",
      T.unlines
        [ "contract myContract {",
          "  schemaVersion 1",
          "  discriminator messageType",
          "  topic events \"my-service.events\"",
          "  event ThingHappened on events {",
          "    thingId: typeid \"thing\"",
          "  }",
          "}"
        ]
    ),
    ( "intake",
      T.unlines
        [ "intake thingInbox {",
          "  contract myContract",
          "  topic events",
          "  accept ThingHappened",
          "  bind messageId from header \"keiro-message-id\"",
          "  dedupe key messageId policy PreferIntegrationMessageId",
          "  decode {",
          "    envelope strict-required lenient-optional",
          "    body strict schemaVersion == 1",
          "  }",
          "  disposition {",
          "    processed => ackOk",
          "    duplicate => ackOk",
          "    inProgress => retry 5s",
          "    previouslyFailed => deadLetter \"previous inbox failure\"",
          "    decodeFailed => deadLetter",
          "    dedupeFailed => deadLetter",
          "    storeFailed => retry 5s",
          "  }",
          "}"
        ]
    ),
    ( "emit",
      T.unlines
        [ "emit thingResponse {",
          "  contract myContract",
          "  topic events",
          "  source \"my-service\"",
          "  key thingId",
          "  map status {",
          "    \"accepted\" => ThingHappened",
          "    _ => skip",
          "  }",
          "  messageId derive \"msg\" hole",
          "  idempotencyKey derive hole",
          "}"
        ]
    ),
    ( "publisher",
      T.unlines
        [ "publisher thingPublisher {",
          "  emit thingResponse",
          "  ordering PerKeyHeadOfLine",
          "  maxAttempts 10",
          "  backoff constant 2s",
          "  outboxId stable from messageId",
          "}"
        ]
    ),
    ( "workqueue",
      T.unlines
        [ "workqueue reservationWork {",
          "  queue logical = \"my_service.reservation_work\"",
          "  derive physical = \"my_service_reservation_work\"",
          "         dlq = \"my_service_reservation_work_dlq\"",
          "         table = \"pgmq.q_my_service_reservation_work\"",
          "  payload ReservationWorkItem {",
          "    reservationId -> \"reservation_id\" text required",
          "  }",
          "  retry maxRetries = 3 delay = 5s dlq = on",
          "  disposition {",
          "    storeFailure -> retry 5s",
          "    commandRejected -> deadLetter",
          "    decodeFailure -> deadLetter",
          "    onCodecReject -> deadLetter",
          "  }",
          "}"
        ]
    ),
    ( "dispatch",
      T.unlines
        [ "dispatch reservationWorkDispatch {",
          "  source readModel = acceptedTransferNeeds key = reservationId",
          "  fanout body = resolveTransferCandidates",
          "  dedup key = reservationId",
          "        seenIn readModel = acceptedTransferNeeds field = reservation_id",
          "        seenIn queue = reservationWork field = reservation_id",
          "  enqueue to = reservationWork",
          "}"
        ]
    ),
    ( "readmodel",
      T.unlines
        [ "readmodel acceptedTransferNeeds {",
          "  columns {",
          "    reservation_id text required",
          "  }",
          "  version = 1",
          "  shape = \"fnv1a:5c91c3c0a3a2c01b\"",
          "  freshness = immediate",
          "  group = transfer_dispatch",
          "  targets = [ accepted_transfer_needs_rows ]",
          "}"
        ]
    ),
    ( "target",
      T.unlines
        [ "target accepted_transfer_needs_rows {",
          "  schema = \"my_service\"",
          "  table = \"accepted_transfer_needs\"",
          "  reset = clear",
          "}"
        ]
    ),
    ( "rebuild-group",
      T.unlines
        [ "rebuild-group transfer_dispatch {",
          "  targets = [ accepted_transfer_needs_rows ]",
          "  order = [ accepted_transfer_needs_rows ]",
          "}"
        ]
    ),
    ( "projection-revision",
      T.unlines
        [ "projection-revision transfer_v1 {",
          "  group = transfer_dispatch",
          "  target accepted_transfer_needs_rows {",
          "    schema-version = \"v1\"",
          "    provisioner = \"transfer-v1-needs\"",
          "    provisioner-version = 1",
          "    expected-shape = \"transfer-needs-v1\"",
          "    validator = \"transfer-v1-needs-validator\"",
          "    validator-version = 1",
          "  }",
          "}"
        ]
    ),
    ( "external-read",
      T.unlines
        [ "external-read needs_reader {",
          "  version = 1",
          "  query = acceptedTransferNeeds",
          "  result-schema = \"app_contract\"",
          "  result-type = \"needs_row_v1\"",
          "  compatible-revisions = [ transfer_v1 ]",
          "  surface-generation = 1",
          "}"
        ]
    ),
    ( "projection-owner",
      T.unlines
        [ "projection-owner accepted_transfer_needs_writer {",
          "  source = category \"acceptedTransferNeeds\"",
          "  delivery = subscription",
          "  group = transfer_dispatch",
          "  targets = [ accepted_transfer_needs_rows ]",
          "  order = 10",
          "  subscription = \"accepted-transfer-needs\"",
          "  dedup = \"accepted-transfer-needs-v1\"",
          "  checkpoint-on-missing = from-beginning",
          "  replay = explicit",
          "}"
        ]
    ),
    ( "workflow",
      T.unlines
        [ "workflow HospitalTransferReservation",
          "  name \"hospital-transfer-reservation\"",
          "  in ReservationWorkflowInput { reservationId:Id hospitalId:Id }",
          "  out ReservationWorkflowSummary",
          "  id from input.reservationId via idText",
          "  body",
          "    step create-transfer-hold -> ReservationHold",
          "    await reservation-confirmation -> ReservationConfirmation"
        ]
    ),
    ( "fragment",
      T.unlines
        [ "fragment ExamplesFlows",
          "  name \"examples\"",
          "  of \"fixture.agent-run\" at flows",
          "  body",
          "    step examples-classify -> Classification"
        ]
    ),
    ("operation command", "operation ConfirmThing\n  command on Widget\n    stream from thingId via thingStream\n"),
    ("operation command project", "operation ProjectThing\n  command on Widget\n    stream from thingId via thingStream\n    project [ thingTable ]\n"),
    ("operation query", "operation QueryThing\n  query acceptedTransferNeeds\n    input WidgetId\n    result Maybe Thing\n"),
    ("operation query consistency", "operation QueryThingStrong\n  query acceptedTransferNeeds\n    input WidgetId\n    result Maybe Thing\n    consistency Strong\n"),
    ("operation signal", "operation SignalConfirmation\n  signal reservation-confirmation of HospitalTransferReservation\n    key from reservationId via reservationWorkflowId\n    value ReservationConfirmation\n"),
    ("operation run", "operation RunReservation\n  run HospitalTransferReservation\n    input ReservationWorkflowInput\n    outcome -> ReservationWorkflowRun\n"),
    ( "aggregate ending in wire",
      T.unlines
        [ "aggregate Widget",
          "  regs",
          "  states Pending Done!",
          "  command Finish { note:Text }",
          "  event Finished = fields(Finish)",
          "  Pending -- Finish --> emit Finished ; goto Done",
          "  wire kind=ctorName fields=camelCase schemaVersion=1"
        ]
    ),
    ( "aggregate ending in a transition",
      T.unlines
        [ "aggregate Gadget",
          "  regs",
          "  states Open Closed!",
          "  command Close { note:Text }",
          "  event Closed = fields(Close)",
          "  Open -- Close -->",
          "    emit Closed",
          "    goto Closed"
        ]
    ),
    ("aggregate ending at its states line", "aggregate Gizmo\n  regs\n  states Idle Busy\n"),
    ("aggregate with an empty states line", "aggregate Doohickey\n  regs\n  states\n"),
    ( "aggregate ending in an event",
      T.unlines
        [ "aggregate Contraption",
          "  regs",
          "  states Ready",
          "  command Start { note:Text }",
          "  event Started = fields(Start)"
        ]
    )
  ]

sourceOf :: [Text] -> Text
sourceOf blocks = "language keiro-dsl 6\ncontext declaration-order\n\n" <> T.intercalate "\n" blocks

parseBlocks :: String -> [Text] -> IO ParsedSource
parseBlocks label blocks = case parseSource "declaration-order.keiro" (sourceOf blocks) of
  Left failure -> expectationFailure (label <> ":\n" <> T.unpack (renderParseFailure failure)) >> error "unreachable"
  Right parsed -> pure parsed

normalized :: G.Spec -> G.Spec
normalized = relocateLocs (const 0)

appendSpecs :: G.Spec -> G.Spec -> G.Spec
appendSpecs first second =
  first
    { G.ids = first.ids <> second.ids,
      G.enums = first.enums <> second.enums,
      G.rules = first.rules <> second.rules,
      G.nominalScalars = first.nominalScalars <> second.nominalScalars,
      G.mapped = first.mapped <> second.mapped,
      G.nodes = first.nodes <> second.nodes
    }

-- | The specification with locations zeroed and every declaration list sorted,
-- and the sorted validator codes: what must not depend on declaration order.
orderFree :: ParsedSource -> (G.Spec, [String])
orderFree parsed =
  ( spec
      { G.ids = sortOn show spec.ids,
        G.enums = sortOn show spec.enums,
        G.rules = sortOn show spec.rules,
        G.nominalScalars = sortOn show spec.nominalScalars,
        G.mapped = sortOn show spec.mapped,
        G.nodes = sortOn show spec.nodes
      },
    sort [show diagnostic.code | diagnostic <- validateService (checkedSource parsed)]
  )
  where
    spec = normalized parsed.spec
