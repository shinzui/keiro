-- | Stored-data replay impact for a specification diff.
--
-- The ordinary differ classifies compatibility across every persisted surface.
-- This module answers a narrower deployment question: can the candidate binary
-- interpret an already-stored aggregate log differently?
--
-- The result is deliberately conservative. New aggregates, events, and
-- transitions are replay-neutral because no old log depends on them. A removed
-- or changed old transition affects the event types emitted by either side, and
-- a decode-surface change affects that event type directly. Snapshot-bearing
-- streams are included whenever the fold itself can change.
--
-- This module is internal to keiro-dsl and not covered by the package versioning policy; see the package description for the supported modules.
module Keiro.Dsl.ReplayImpact
  ( AggregateImpact (..),
    ReplayImpact (..),
    CatalogReplayImpact (..),
    replayImpactServices,
    catalogReplayImpactServices,
    renderReplayImpact,
  )
where

import Data.Aeson (ToJSON (..), object, (.=))
import Data.Foldable (traverse_)
import Data.List (delete, sortOn)
import Data.List.NonEmpty qualified as NE
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (mapMaybe)
import Data.Set (Set)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as Text
import Keiro.Codec.IdDomain (v5OrV7IdDomainVersion)
import Keiro.Dsl.AggregateType
import Keiro.Dsl.CanonicalEncoding (canonicalExpr, canonicalTransition)
import Keiro.Dsl.FieldIdentity (ResolvedFieldIdentity (..), resolveAggregateFieldIdentity)
import Keiro.Dsl.FoldEvidence (BodyEvidence (..), FoldEvidence (..), aggregateFoldEvidenceForService)
import Keiro.Dsl.FoldFingerprint (FoldSurfaceError, aggregateFoldSurfaceForService)
import Keiro.Dsl.Grammar
import Keiro.Dsl.NominalType
import Keiro.Dsl.ProjectionMappedImpact qualified as ProjectionImpact
import Keiro.Dsl.SemanticContract (CheckedService, checkedSpec, checkedTypeGraph)
import Keiro.Dsl.SemanticImpact (semanticImpact)
import Keiro.Dsl.TransitionFamily
  ( ReplayBodyDelta (..),
    ReplayBodyStatus (..),
    TransitionFamilyDelta (..),
    TransitionFamilyKey (..),
    guardImplies,
    replayBodyDeltas,
    transitionFamilyDeltas,
  )
import Keiro.Dsl.TypeGraph (BindingVersion (..), CanonicalTypeId (..), DerivedMappedConsumer (..), MappedKey (..), QualifiedValueName (..), TypeGraph (..), TypeGraphError, wireFingerprint)

-- | The smallest conservative audit input for one aggregate.
data AggregateImpact = AggregateImpact
  { eventTypes :: !(Set Name),
    includeSnapshotStreams :: !Bool
  }
  deriving stock (Eq, Show)

-- | A deploy either preserves replay or carries per-aggregate audit inputs.
data ReplayImpact
  = ReplayNeutral
  | ReplayAffected !(Map Name AggregateImpact)
  deriving stock (Eq, Show)

-- | Projection-catalog replay impact is reported beside aggregate-fold impact
-- so existing aggregate audit consumers retain their released JSON shape.
data CatalogReplayImpact
  = CatalogReplayNeutral
  | CatalogReplayAffected
      { affectedGroups :: !(Set Name),
        affectedTargets :: !(Set Name),
        affectedSources :: !(Set Text),
        affectedAdapters :: !(Set Name),
        invalidatesRunningFingerprint :: !Bool
      }
  deriving stock (Eq, Show)

instance ToJSON AggregateImpact where
  toJSON impact =
    object
      [ "eventTypes" .= Set.toAscList ((.eventTypes) impact),
        "includeSnapshotStreams" .= (.includeSnapshotStreams) impact
      ]

instance ToJSON ReplayImpact where
  toJSON ReplayNeutral = object ["verdict" .= ("replay-neutral" :: Text)]
  toJSON (ReplayAffected aggregates) =
    object
      [ "verdict" .= ("affected" :: Text),
        "aggregates" .= aggregates
      ]

instance ToJSON CatalogReplayImpact where
  toJSON CatalogReplayNeutral = object ["verdict" .= ("catalog-replay-neutral" :: Text)]
  toJSON impact@CatalogReplayAffected {} =
    object
      [ "verdict" .= ("catalog-replay-affected" :: Text),
        "groups" .= Set.toAscList ((.affectedGroups) impact),
        "targets" .= Set.toAscList ((.affectedTargets) impact),
        "sources" .= Set.toAscList ((.affectedSources) impact),
        "adapters" .= Set.toAscList ((.affectedAdapters) impact),
        "invalidatesRunningFingerprint" .= (.invalidatesRunningFingerprint) impact
      ]

catalogReplayImpactServices :: CheckedService -> CheckedService -> CatalogReplayImpact
catalogReplayImpactServices oldService newService
  | Set.null groups && Set.null targets && Set.null sources && Set.null adapters = CatalogReplayNeutral
  | otherwise =
      CatalogReplayAffected
        { affectedGroups = groups,
          affectedTargets = targets,
          affectedSources = sources,
          affectedAdapters = adapters,
          invalidatesRunningFingerprint = True
        }
  where
    oldSpec = checkedSpec oldService
    newSpec = checkedSpec newService
    oldTargets = Map.fromList [((.name) target, target) | NProjectionTarget target <- (.nodes) oldSpec]
    newTargets = Map.fromList [((.name) target, target) | NProjectionTarget target <- (.nodes) newSpec]
    oldGroups = Map.fromList [((.name) groupNode, groupNode) | NRebuildGroup groupNode <- (.nodes) oldSpec]
    newGroups = Map.fromList [((.name) groupNode, groupNode) | NRebuildGroup groupNode <- (.nodes) newSpec]
    oldOwners = Map.fromList [((.name) owner, owner) | NProjectionOwner owner <- (.nodes) oldSpec]
    newOwners = Map.fromList [((.name) owner, owner) | NProjectionOwner owner <- (.nodes) newSpec]
    changedTargetNames = changedKeys oldTargets newTargets
    changedGroupNames = changedKeys oldGroups newGroups
    changedOwnerNames = changedKeys oldOwners newOwners
    changedOwners = mapMaybe (`Map.lookup` oldOwners) (Set.toList changedOwnerNames) <> mapMaybe (`Map.lookup` newOwners) (Set.toList changedOwnerNames)
    changedGroups = mapMaybe (`Map.lookup` oldGroups) (Set.toList changedGroupNames) <> mapMaybe (`Map.lookup` newGroups) (Set.toList changedGroupNames)
    groups = changedGroupNames <> Set.fromList (map (.group) changedOwners) <> groupsContainingChangedTargets <> inheritedGroups
    targets = changedTargetNames <> Set.fromList (concatMap (.targets) changedOwners <> concatMap (.targets) changedGroups) <> inheritedTargets
    sources = Set.fromList (map renderSource (concatMap (.sources) changedOwners)) <> inheritedSources
    adapters = changedOwnerNames <> inheritedAdapters
    groupsContainingChangedTargets =
      Set.fromList
        [ (.name) groupNode
        | groupNode <- Map.elems oldGroups <> Map.elems newGroups,
          any (`Set.member` changedTargetNames) ((.targets) groupNode)
        ]
    changedKeys oldMap newMap =
      Set.fromList
        [ key
        | key <- Set.toList (Map.keysSet oldMap <> Map.keysSet newMap),
          Map.lookup key oldMap /= Map.lookup key newMap
        ]
    renderSource CatalogAll = "all"
    renderSource (CatalogCategory categoryName) = "category:" <> categoryName
    renderSource (CatalogAggregate aggregateName) = "aggregate:" <> aggregateName

    -- A mapped wire change below an aggregate event changes the generated
    -- aggregate-source fingerprint even when the catalog declarations are
    -- byte-identical. Only explicitly replayable aggregate owners invalidate
    -- catalog replay state; live-only owners remain operationally visible in
    -- projection reporting but are excluded from this replay audit.
    (inheritedGroups, inheritedTargets, inheritedSources, inheritedAdapters) =
      foldMap mappedSourceImpact changedMappedCatalogConsumers
    changedMappedCatalogConsumers =
      [ (derived, oldOperation, newOperation)
      | derived@CatalogProjectionConsumer {} <- Set.toAscList (Map.keysSet oldMappedOperations <> Map.keysSet newMappedOperations),
        let oldOperation = Map.lookup derived oldMappedOperations,
        let newOperation = Map.lookup derived newMappedOperations,
        operationFingerprint oldOperation /= operationFingerprint newOperation,
        maybe False operationReplayable oldOperation || maybe False operationReplayable newOperation
      ]
    oldMappedOperations = maybe Map.empty (.operations) (projectionImpactFor oldService)
    newMappedOperations = maybe Map.empty (.operations) (projectionImpactFor newService)
    projectionImpactFor service = case checkedTypeGraph service of
      Left _ -> Nothing
      Right graph -> Just (ProjectionImpact.projectionMappedImpact service (semanticImpact graph))
    operationFingerprint = fmap (\(ProjectionImpact.ProjectionOperationalImpact _ _ _ _ _ fingerprint) -> fingerprint)
    operationReplayable (ProjectionImpact.ProjectionOperationalImpact _ _ _ _ canReplay _) = canReplay
    mappedSourceImpact
      ( CatalogProjectionConsumer owner aggregate,
        oldOperation,
        newOperation
        ) =
        ( groupsFor oldOperation <> groupsFor newOperation,
          targetsFor oldOperation <> targetsFor newOperation,
          Set.singleton ("aggregate:" <> aggregate),
          Set.singleton owner
        )
    mappedSourceImpact (AggregateInlineProjectionConsumer {}, _, _) = mempty
    groupsFor = maybe Set.empty (maybe Set.empty Set.singleton . operationGroup)
    targetsFor = maybe Set.empty operationTargets
    operationGroup (ProjectionImpact.ProjectionOperationalImpact _ groupName _ _ _ _) = groupName
    operationTargets (ProjectionImpact.ProjectionOperationalImpact _ _ targetNames _ _ _) = targetNames

-- | Compute replay impact for every aggregate that existed under the old
-- effective semantic contract.
replayImpactServices :: CheckedService -> CheckedService -> Either FoldSurfaceError ReplayImpact
replayImpactServices oldService newService = do
  traverse_ (aggregateFoldSurfaceForService oldService . snd) oldAggregates
  traverse_ (aggregateFoldSurfaceForService newService . snd) (Map.toList newAggregates)
  resolvedImpacts <-
    traverse
      (\(name, oldAggregate) -> fmap ((,) name) (maybe (pure (removedAggregateImpact oldAggregate)) (matchedAggregateImpact oldService newService oldContext newContext oldAggregate) (Map.lookup name newAggregates)))
      oldAggregates
  pure $ case Map.filter hasImpact (Map.fromList resolvedImpacts) of
    filtered
      | Map.null filtered -> ReplayNeutral
      | otherwise -> ReplayAffected filtered
  where
    oldSpec = checkedSpec oldService
    newSpec = checkedSpec newService
    oldGraphResult = checkedTypeGraph oldService
    newGraphResult = checkedTypeGraph newService
    oldSymbols = aggregateSymbolsFromGraphResult oldGraphResult oldSpec
    newSymbols = aggregateSymbolsFromGraphResult newGraphResult newSpec
    oldContext = ReplaySurfaceContext oldSpec oldGraphResult oldSymbols
    newContext = ReplaySurfaceContext newSpec newGraphResult newSymbols
    oldAggregates = [((.name) aggregate, aggregate) | NAggregate aggregate <- (.nodes) ((.spec) oldContext)]
    newAggregates = Map.fromList [((.name) aggregate, aggregate) | NAggregate aggregate <- (.nodes) ((.spec) newContext)]

data ReplaySurfaceContext = ReplaySurfaceContext
  { spec :: !Spec,
    graphResult :: Either (NE.NonEmpty TypeGraphError) TypeGraph,
    symbols :: AggregateSymbols
  }

hasImpact :: AggregateImpact -> Bool
hasImpact impact =
  not (Set.null ((.eventTypes) impact))
    || (.includeSnapshotStreams) impact

removedAggregateImpact :: Aggregate -> AggregateImpact
removedAggregateImpact aggregate =
  AggregateImpact
    { eventTypes = Set.fromList ((.name) <$> (.events) aggregate),
      includeSnapshotStreams = True
    }

matchedAggregateImpact :: CheckedService -> CheckedService -> ReplaySurfaceContext -> ReplaySurfaceContext -> Aggregate -> Aggregate -> Either FoldSurfaceError AggregateImpact
matchedAggregateImpact oldService newService oldContext newContext oldAggregate newAggregate
  | usesConstruction oldAggregate || usesConstruction newAggregate = do
      oldSurface <- aggregateFoldSurfaceForService oldService oldAggregate
      newSurface <- aggregateFoldSurfaceForService newService newAggregate
      let (transitionEvents, transitionChanged) = changedTransitionEvents oldAggregate.transitions newAggregate.transitions
          foldChanged = oldSurface /= newSurface
      pure
        AggregateImpact
          { eventTypes =
              decodeSurfaceAffected oldContext newContext oldAggregate newAggregate
                <> if foldChanged then Set.fromList (map (.name) oldAggregate.events) else transitionEvents,
            includeSnapshotStreams = foldChanged || transitionChanged
          }
  | otherwise = matchedOrdinaryAggregateImpact oldService newService oldContext newContext oldAggregate newAggregate

usesConstruction :: Aggregate -> Bool
usesConstruction aggregate = any (any (construction . snd) . (.writes)) aggregate.transitions
  where
    construction EWriteInitial {} = True
    construction EWriteMapped {} = True
    construction _ = False

matchedOrdinaryAggregateImpact :: CheckedService -> CheckedService -> ReplaySurfaceContext -> ReplaySurfaceContext -> Aggregate -> Aggregate -> Either FoldSurfaceError AggregateImpact
matchedOrdinaryAggregateImpact oldService newService oldContext newContext oldAggregate newAggregate = do
  oldEvidence <- aggregateFoldEvidenceForService oldService oldAggregate
  newEvidence <- aggregateFoldEvidenceForService newService newAggregate
  let nonTransitionFoldChanged = oldEvidence.aggregateSegments /= newEvidence.aggregateSegments
      eventDependencyAffected = Map.keysSet (Map.filter id (Map.intersectionWith (/=) oldEvidence.eventSegments newEvidence.eventSegments))
      changedBodies = Map.elems (Map.intersectionWith changedBody oldEvidence.bodySegments newEvidence.bodySegments)
      dependencyAffected = Set.unions [events | (True, events) <- changedBodies]
      dependencyFoldChanged = not (Set.null eventDependencyAffected) || any fst changedBodies
  pure
    AggregateImpact
      { eventTypes =
          decodeAffected
            <> eventDependencyAffected
            <> dependencyAffected
            <> transitionAffected
            <> if nonTransitionFoldChanged then oldEventTypes else Set.empty,
        includeSnapshotStreams = transitionFoldChanged || dependencyFoldChanged || nonTransitionFoldChanged || mappedRegisterChanged
      }
  where
    -- Only retained bodies can inherit changed dependencies. Added bodies
    -- have no old history; removed bodies are already selected structurally.
    -- Guard loosening may drop dependencies, so compare shared rule/equality
    -- names rather than treating their absence as changed replay semantics.
    changedBody old new =
      ( old.outputSegments /= new.outputSegments
          || or (Map.elems (Map.intersectionWith (/=) old.ruleSegments new.ruleSegments))
          || or (Map.elems (Map.intersectionWith (/=) old.equalitySegments new.equalitySegments))
          || or (Map.elems (Map.intersectionWith (/=) old.guardEqualitySegments new.guardEqualitySegments))
          -- A body key includes its writes, so both sides hold the same uses.
          || old.naturalWrapperWriteSegments /= new.naturalWrapperWriteSegments,
        old.emittedEvents <> new.emittedEvents
      )
    oldEventTypes = Set.fromList ((.name) <$> (.events) oldAggregate)
    decodeAffected = decodeSurfaceAffected oldContext newContext oldAggregate newAggregate
    mappedRegisterChanged =
      mappedRegisterSurface oldContext oldAggregate
        /= mappedRegisterSurface newContext newAggregate
    (transitionAffected, transitionFoldChanged) =
      changedTransitionEvents ((.transitions) oldAggregate) ((.transitions) newAggregate)

decodeSurfaceAffected :: ReplaySurfaceContext -> ReplaySurfaceContext -> Aggregate -> Aggregate -> Set Name
decodeSurfaceAffected oldContext newContext oldAggregate newAggregate =
  removedOrChanged <> wireAffected
  where
    newEvents = Map.fromList [((.name) event, event) | event <- (.events) newAggregate]
    removedOrChanged =
      Set.fromList
        [ (.name) oldEvent
        | oldEvent <- (.events) oldAggregate,
          maybe True ((/= eventSurface oldContext oldAggregate oldEvent) . eventSurface newContext newAggregate) (Map.lookup ((.name) oldEvent) newEvents)
        ]
    wireAffected
      | (.wire) oldAggregate == (.wire) newAggregate = Set.empty
      | otherwise = Set.fromList ((.name) <$> (.events) oldAggregate)

eventDecodeSurface :: Aggregate -> Event -> (Int, Maybe (Int, Hole), [(Name, Text, Maybe TypeExpr)])
eventDecodeSurface aggregate event =
  ( (.version) event,
    (.upcastFrom) event,
    [ ((.dslName) identity, (.wireKey) identity, (.valueType) field)
    | field <- eventFields aggregate event,
      let identity = resolveAggregateFieldIdentity field
    ]
  )

eventSurface :: ReplaySurfaceContext -> Aggregate -> Event -> ((Int, Maybe (Int, Hole), [(Name, Text, Maybe TypeExpr)]), [(Name, Text)])
eventSurface context aggregate event =
  (eventDecodeSurface aggregate event, mappedFieldSurface context aggregate event)

mappedFieldSurface :: ReplaySurfaceContext -> Aggregate -> Event -> [(Name, Text)]
mappedFieldSurface context aggregate event = mapped <> nominal
  where
    mapped = case (.graphResult) context of
      Left _ -> []
      Right graph ->
        [ ((.name) field, wireFingerprint graph typeName)
        | field <- eventFields aggregate event,
          TRef typeName <- maybeToList ((.valueType) field),
          Map.member (MappedKey typeName) ((.declarations) graph)
        ]
    symbols = (.symbols) context
    nominal =
      [ ((.name) field, nominalSurface resolved)
      | field <- eventFields aggregate event,
        Right (AggregateNominal resolved) <- [inferAggregateFieldType symbols aggregate EventFieldUse field]
      ]

mappedRegisterSurface :: ReplaySurfaceContext -> Aggregate -> [(Name, Name, Text)]
mappedRegisterSurface context aggregate = mapped <> nominal
  where
    mapped = case (.graphResult) context of
      Left _ -> []
      Right graph ->
        [ ((.name) register, typeName, wireFingerprint graph typeName)
        | register <- (.regs) aggregate,
          TRef typeName <- [(.valueType) register],
          Map.member (MappedKey typeName) ((.declarations) graph)
        ]
    symbols = (.symbols) context
    nominal =
      [ ((.name) register, (.name) resolved, nominalSurface resolved)
      | register <- (.regs) aggregate,
        Right (AggregateNominal resolved) <- [resolveAggregateType symbols ((.loc) register) RegisterUse ((.valueType) register)]
      ]

nominalSurface :: ResolvedNominalType -> Text
nominalSurface nominal =
  nominalRepresentationSurface ((.representation) nominal)
    <> case (.ownership) nominal of
      GeneratedNominal -> "|ownership=generated"
      ConsumerNominal binding ->
        Text.concat
          [ "|ownership=consumer",
            "|canonical=" <> (.unCanonicalTypeId) ((.canonical) binding),
            "|binding=" <> (.unQualifiedValueName) ((.binding) binding),
            "|binding-version=" <> (.unBindingVersion) ((.bindingVersion) binding),
            "|initial=" <> maybe "(none)" (.unQualifiedValueName) ((.initial) binding)
          ]

nominalRepresentationSurface :: NominalRepresentation -> Text
nominalRepresentationSurface representation = case representation of
  IdRepresentation prefix TypeIdV7 -> "id:" <> prefix
  IdRepresentation prefix TypeIdV5OrV7 -> "id:" <> prefix <> ";domain=" <> v5OrV7IdDomainVersion
  EnumRepresentation constructors -> "enum:" <> Text.intercalate "," [constructor <> "=" <> wire | (constructor, wire) <- NE.toList constructors]
  ScalarRepresentation scalar -> case scalar of
    NominalText -> "scalar:Text"
    NominalInt -> "scalar:Int"
    NominalNatural -> "scalar:Natural"
    NominalBool -> "scalar:Bool"
    NominalTime -> "scalar:Time"

eventFields :: Aggregate -> Event -> [AggregateField]
eventFields aggregate event = case (.body) event of
  EventFields fields -> fields
  EventFromCommand commandName ->
    concat [(.fields) command | command <- (.commands) aggregate, (.name) command == commandName]

maybeToList :: Maybe a -> [a]
maybeToList = maybe [] pure

changedTransitionEvents :: [Transition] -> [Transition] -> (Set Name, Bool)
changedTransitionEvents oldTransitions newTransitions =
  foldl'
    combine
    (Set.empty, False)
    (liveBodyImpacts <> nonBodyImpacts)
  where
    combine (affected, changed) (groupAffected, groupChanged) =
      (affected <> groupAffected, changed || groupChanged)

    liveBodyImpacts = map compareLiveBodies (Map.elems liveBodyGroups)
    liveBodyGroups =
      Map.fromListWith
        (flip (<>))
        [ ((.bodyFamilyKey) bodyDelta, [bodyDelta])
        | bodyDelta <- replayBodyDeltas oldTransitions newTransitions,
          (.familyMode) ((.bodyFamilyKey) bodyDelta) == TmLive
        ]

    compareLiveBodies bodyDeltas
      | any bodyCanChangeReplay bodyDeltas =
          ( Set.unions
              [ emittedBy transition
              | bodyDelta <- bodyDeltas,
                transition <- (.oldBodyMembers) bodyDelta <> (.newBodyMembers) bodyDelta
              ],
            True
          )
      | otherwise = (Set.empty, False)

    bodyCanChangeReplay bodyDelta =
      (.bodyStatus) bodyDelta `elem` [ReplayBodyChanged, ReplayBodyRemoved]
        || any ((== HoleImplementation) . (.implementation)) ((.oldBodyMembers) bodyDelta)

    nonBodyImpacts =
      [ compareRemainder oldRelevant newRelevant
      | delta <- transitionFamilyDeltas oldTransitions newTransitions,
        let mode = (.familyMode) ((.familyKey) delta),
        let select = if mode == TmReplayOnly then const True else null . (.emits),
        let oldRelevant = filter select ((.oldRemainder) delta),
        let newRelevant = filter select ((.newRemainder) delta),
        not (null oldRelevant && null newRelevant)
      ]

    compareRemainder oldRemainder newRemainder =
      let (remainingOld, remainingNew) = cancelLoosenings oldRemainder newRemainder
          sortedOld = sortOn transitionSortKey remainingOld
          sortedNew = sortOn transitionSortKey remainingNew
          (pairedOld, unpairedOld) = splitAt (length sortedNew) sortedOld
          pairedNew = take (length pairedOld) sortedNew
          pairedEvents = Set.unions [emittedBy old <> emittedBy new | (old, new) <- zip pairedOld pairedNew]
          removedEvents = Set.unions (map emittedBy unpairedOld)
          changed = not (null pairedOld) || not (null unpairedOld)
       in (pairedEvents <> removedEvents, changed)

    transitionSortKey transition =
      (maybe "" canonicalExpr ((.guard) transition), canonicalTransition transition)
    emittedBy = Set.fromList . (.emits)

-- | Deterministically cancel every provable guard-only loosening. At each step
-- the lexicographically smallest canonical pair wins, so ambiguous siblings do
-- not inherit declaration-order semantics.
cancelLoosenings :: [Transition] -> [Transition] -> ([Transition], [Transition])
cancelLoosenings oldTransitions newTransitions =
  case sortOn looseningPairKey candidates of
    [] -> (oldTransitions, newTransitions)
    (oldTransition, newTransition) : _ ->
      cancelLoosenings (delete oldTransition oldTransitions) (delete newTransition newTransitions)
  where
    candidates =
      [ (oldTransition, newTransition)
      | oldTransition <- oldTransitions,
        newTransition <- newTransitions,
        guardOnlyLoosening oldTransition newTransition
      ]
    looseningPairKey (oldTransition, newTransition) =
      ( maybe "" canonicalExpr ((.guard) oldTransition),
        canonicalTransition oldTransition,
        maybe "" canonicalExpr ((.guard) newTransition),
        canonicalTransition newTransition
      )

-- | A syntactically provable loosening preserves every old transition match.
--
-- Unknown shapes return 'False', deliberately over-approximating impact. The
-- recognized fragment proves @old => new@ through equality, true/false,
-- conjunction elimination, and disjunction introduction.
guardOnlyLoosening :: Transition -> Transition -> Bool
guardOnlyLoosening oldTransition newTransition =
  replaceTransitionGuard newTransition.guard oldTransition == newTransition
    && guardImplies oldTransition.guard newTransition.guard

replaceTransitionGuard :: Maybe Expr -> Transition -> Transition
replaceTransitionGuard guard transition =
  Transition
    { source = transition.source,
      command = transition.command,
      implementation = transition.implementation,
      guard,
      writes = transition.writes,
      emits = transition.emits,
      outcome = transition.outcome,
      outcomeDuplicateLocs = transition.outcomeDuplicateLocs,
      goto = transition.goto,
      mode = transition.mode,
      loc = transition.loc
    }

renderReplayImpact :: ReplayImpact -> Text
renderReplayImpact ReplayNeutral =
  "replay-neutral: stored-data replay is unchanged by this diff"
renderReplayImpact (ReplayAffected aggregates) =
  "replay-affected: run the candidate binary's targeted replay audit for "
    <> Text.intercalate
      "; "
      [ aggregateName
          <> " events=["
          <> Text.intercalate "," (Set.toAscList ((.eventTypes) impact))
          <> "] snapshots="
          <> if (.includeSnapshotStreams) impact then "yes" else "no"
      | (aggregateName, impact) <- Map.toAscList aggregates
      ]
