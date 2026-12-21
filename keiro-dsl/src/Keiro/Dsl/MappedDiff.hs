{-# OPTIONS_GHC -Werror=incomplete-patterns #-}

-- | Recursive, wire-aware differences for consumer-owned mapped types.
--
-- This module deliberately returns mapped findings rather than importing the
-- ordinary 'Change' type: 'Keiro.Dsl.Diff' owns compatibility vectors and turns
-- each complete mapped use path into the appropriate event, snapshot, or build
-- finding. Keeping that seam acyclic also makes the recursive comparison usable
-- by mutation coverage without rendering a report.
--
-- This module is internal to keiro-dsl and not covered by the package versioning policy; see the package description for the supported modules.
module Keiro.Dsl.MappedDiff
  ( MappedFinding (..),
    diffMapped,
    renderMappedSubject,
  )
where

import Data.List (find, nubBy, sortOn)
import Data.Map.Strict qualified as Map
import Data.Maybe (isNothing)
import Data.Text (Text)
import Data.Text qualified as T
import Keiro.Dsl.Grammar
import Keiro.Dsl.HaskellName qualified as HaskellName
import Keiro.Dsl.TypeGraph
import Keiro.Dsl.Validate (DiagnosticCode (..))

data MappedFinding = MappedFinding
  { declaration :: !Name,
    leaf :: !Text,
    code :: !DiagnosticCode,
    detail :: !Text,
    usePaths :: ![UsePath],
    oldUnknownFields :: !(Maybe UnknownFields)
  }
  deriving stock (Eq, Show)

-- | Compare valid old/new mapped graphs. A spec that cannot resolve has
-- already failed @check@; the ordinary differ therefore emits no speculative
-- mapped compatibility claim for it.
diffMapped :: Spec -> Spec -> [MappedFinding]
diffMapped oldSpec newSpec = case (resolveTypeGraph oldSpec, resolveTypeGraph newSpec) of
  (Right oldGraph, Right newGraph) ->
    concatMap (uncurry (diffDeclaration oldGraph newGraph)) matched
      ++ map (addedDeclaration newGraph) added
      ++ map (removedDeclaration oldGraph) removed
    where
      oldDeclarations = (.declarations) oldGraph
      newDeclarations = (.declarations) newGraph
      matched =
        [ (oldDeclaration, newDeclaration)
        | (key, newDeclaration) <- Map.toList newDeclarations,
          oldDeclaration <- maybeToList (Map.lookup key oldDeclarations)
        ]
      added =
        [ (key, declaration)
        | (key, declaration) <- Map.toList newDeclarations,
          Map.notMember key oldDeclarations
        ]
      removed =
        [ (key, declaration)
        | (key, declaration) <- Map.toList oldDeclarations,
          Map.notMember key newDeclarations
        ]
  _ -> []

renderMappedSubject :: UsePath -> Text -> Text
renderMappedSubject path leaf =
  renderUsePath path <> if T.null leaf then "" else " " <> leaf

data DeclView
  = StructuralView !StructuralDecl !ShapeView
  | OpaqueView !OpaqueDecl

data ShapeView
  = RecordView !Name !UnknownFields ![ResolvedWireField]
  | EnumView ![WireEnum]
  | UnionView !UnionEncoding ![ResolvedWireArm]
  | BareView !ExprView
  | RefinedView !RefinedWirePolicy

data ExprView
  = ExprText
  | ExprInt
  | ExprInteger
  | ExprBool
  | ExprNatural
  | ExprTime
  | ExprDay
  | ExprTextSet
  | ExprJson
  | ExprOptional !ExprView
  | ExprList !ExprView
  | ExprMap !ExprView
  | ExprKeyedMap !Name !ExprView
  | ExprRef !MappedKey
  | ExprNominal !Name
  deriving stock (Eq, Show)

declView :: ResolvedMappedDecl -> DeclView
declView =
  foldMappedDecl
    MappedDeclAlgebra
      { onStructuralDecl = \declaration shape -> StructuralView declaration (shapeView shape),
        onOpaqueDecl = OpaqueView
      }

shapeView :: ResolvedMappedShape -> ShapeView
shapeView =
  foldMappedShape
    MappedShapeAlgebra
      { onRecord = RecordView,
        onEnum = EnumView,
        onUnion = UnionView,
        onBare = BareView . exprView,
        onRefined = RefinedView
      }

exprView :: ResolvedTypeExpr -> ExprView
exprView =
  foldTypeExpr
    TypeExprAlgebra
      { onText = ExprText,
        onInt = ExprInt,
        onInteger = ExprInteger,
        onBool = ExprBool,
        onNatural = ExprNatural,
        onTime = ExprTime,
        onDay = ExprDay,
        onTextSet = ExprTextSet,
        onJson = ExprJson,
        onOptional = ExprOptional,
        onList = ExprList,
        onMap = ExprMap,
        onKeyedMap = \key -> ExprKeyedMap ((.name) key),
        onRef = ExprRef,
        onNominal = ExprNominal . (.name)
      }

diffDeclaration :: TypeGraph -> TypeGraph -> ResolvedMappedDecl -> ResolvedMappedDecl -> [MappedFinding]
diffDeclaration oldGraph newGraph oldResolved newResolved =
  case (declView oldResolved, declView newResolved) of
    (StructuralView oldDeclaration oldShape, StructuralView newDeclaration newShape) ->
      liftDiff paths name oldDeclaration.writeLift newDeclaration.writeLift
        ++ naturalArithmeticDiff paths name oldDeclaration.naturalArithmetic newDeclaration.naturalArithmetic
        ++ metadataDiff paths oldDeclaration newDeclaration
        ++ diffShape paths name oldShape newShape
    (OpaqueView oldDeclaration, OpaqueView newDeclaration) ->
      liftDiff paths name oldDeclaration.writeLift newDeclaration.writeLift
        ++ opaqueMetadataDiff paths oldDeclaration newDeclaration
    _ ->
      [ finding
          paths
          name
          ""
          MappedModeCrossed
          "mapped declaration crossed the structural/opaque boundary; no structural proof can establish codec parity"
      ]
  where
    name = resolvedName newResolved
    paths = pathsFor oldGraph newGraph name

liftDiff :: [UsePath] -> Name -> Maybe MappedWriteLift -> Maybe MappedWriteLift -> [MappedFinding]
liftDiff paths name old new =
  [ finding paths name "write-lift" MappedWriteLiftChanged "write-lift source, function, or version changed; rebuild consumers and run conformance; used lifts independently change the aggregate fold"
  | execution old /= execution new
  ]
    <> [ finding paths name "write-lift.fixtures" MappedWriteLiftFixturesChanged "write-lift cases symbol changed; run conformance"
       | fmap (.fixtures) old /= fmap (.fixtures) new
       ]
  where
    execution = fmap (\lift -> (lift.source, lift.function, lift.version))

naturalArithmeticDiff :: [UsePath] -> Name -> Maybe NaturalArithmetic -> Maybe NaturalArithmetic -> [MappedFinding]
naturalArithmeticDiff paths name old new =
  [ finding paths name "natural-arithmetic" MappedNaturalArithmeticChanged "natural-arithmetic witness changed; rebuild consumers and run conformance; writes that use it independently change the aggregate fold"
  | fmap (.witness) old /= fmap (.witness) new
  ]

metadataDiff :: [UsePath] -> StructuralDecl -> StructuralDecl -> [MappedFinding]
metadataDiff paths oldDeclaration newDeclaration =
  [ finding
      paths
      name
      "haskell"
      MappedHaskellSourceChanged
      "consumer package, module, or type changed without changing declared wire identity; recompile every affected consumer"
  | (.haskell) oldDeclaration /= (.haskell) newDeclaration
  ]
    ++ [ finding
           paths
           name
           "binding"
           MappedBindingChanged
           "binding symbol or binding-version changed; diff cannot inspect binding behavior, so run the two-law, codec, and historical-fixture conformance suite"
       | ((.binding) oldDeclaration, (.bindingVersion) oldDeclaration)
           /= ((.binding) newDeclaration, (.bindingVersion) newDeclaration)
       ]
    ++ [ finding
           paths
           name
           "fixtures"
           MappedFixturesChanged
           "fixture evidence symbol changed; runtime wire policy is unchanged, but the complete conformance suite must run"
       | (.fixtures) oldDeclaration /= (.fixtures) newDeclaration
       ]
    ++ [ finding
           paths
           name
           "initial"
           MappedInitialChanged
           "mapped initial symbol changed; new streams and snapshot fingerprints may change while historical event decoding does not"
       | (.initial) oldDeclaration /= (.initial) newDeclaration
       ]
    ++ [ finding
           paths
           name
           "canonical-type"
           MappedCanonicalTypeChanged
           "canonical type identity changed; rebuild generated projections and invalidate mapped snapshots while declared event bytes remain unchanged"
       | (.canonical) oldDeclaration /= (.canonical) newDeclaration
       ]
  where
    name = (.name) newDeclaration

opaqueMetadataDiff :: [UsePath] -> OpaqueDecl -> OpaqueDecl -> [MappedFinding]
opaqueMetadataDiff paths oldDeclaration newDeclaration =
  [ finding
      paths
      name
      "haskell"
      MappedHaskellSourceChanged
      "consumer package, module, or type changed without changing the opaque codec claim; recompile every affected consumer"
  | (.haskell) oldDeclaration /= (.haskell) newDeclaration
  ]
    ++ [ finding
           paths
           name
           "codec"
           MappedOpaqueCodecChanged
           "opaque codec identity or version changed; Keiro cannot inspect the codec and historical payload compatibility is unproven"
       | ((.codecIdentity) oldDeclaration, (.codecVersion) oldDeclaration)
           /= ((.codecIdentity) newDeclaration, (.codecVersion) newDeclaration)
       ]
    ++ [ finding
           paths
           name
           "fixtures"
           MappedFixturesChanged
           "fixture evidence symbol changed; runtime codec identity is unchanged, but the complete conformance suite must run"
       | (.fixtures) oldDeclaration /= (.fixtures) newDeclaration
       ]
    ++ [ finding
           paths
           name
           "initial"
           MappedInitialChanged
           "mapped initial symbol changed; new streams and snapshot fingerprints may change while historical event decoding does not"
       | (.initial) oldDeclaration /= (.initial) newDeclaration
       ]
  where
    name = (.name) newDeclaration

diffShape :: [UsePath] -> Name -> ShapeView -> ShapeView -> [MappedFinding]
diffShape paths declaration oldShape newShape = case (oldShape, newShape) of
  (RecordView oldConstructor oldUnknown oldFields, RecordView newConstructor newUnknown newFields) ->
    [ finding
        paths
        declaration
        "constructor"
        MappedRecordConstructorChanged
        "record constructor changed without changing the JSON wire identity; recompile affected consumers"
    | oldConstructor /= newConstructor
    ]
      ++ [ finding
             paths
             declaration
             "unknown-fields"
             MappedUnionEncodingChanged
             "record unknown-fields policy changed; historical and mixed-version decoding posture is no longer the same"
         | oldUnknown /= newUnknown
         ]
      ++ diffRecord paths declaration oldUnknown oldFields newFields
  (EnumView oldEntries, EnumView newEntries) -> diffEnum paths declaration oldEntries newEntries
  (UnionView oldEncoding oldArms, UnionView newEncoding newArms) ->
    [ finding
        paths
        declaration
        "encoding"
        MappedUnionEncodingChanged
        "tagged-object encoding changed; version and upcast every affected private event root"
    | oldEncoding /= newEncoding
    ]
      ++ diffUnion paths declaration oldArms newArms
  (BareView oldExpression, BareView newExpression) ->
    diffExprViews paths declaration "value" oldExpression newExpression
  (RefinedView oldPolicy, RefinedView newPolicy)
    | oldPolicy == newPolicy -> []
    | otherwise ->
        [ finding
            paths
            declaration
            "value"
            MappedFieldTypeChanged
            "refined wire policy changed; retain the old reader and version every affected persisted surface"
        ]
  _ ->
    [ finding
        paths
        declaration
        "shape"
        MappedUnionEncodingChanged
        "structural shape kind changed; version and upcast every affected private event root"
    ]

diffRecord :: [UsePath] -> Name -> UnknownFields -> [ResolvedWireField] -> [ResolvedWireField] -> [MappedFinding]
diffRecord paths declaration oldUnknown oldFields newFields =
  concatMap (uncurry (diffField paths declaration)) matched
    ++ map addedFinding added
    ++ map removedFinding removed
  where
    (matched, added, removed) = pairFields oldFields newFields
    addedFinding field =
      (findingWithUnknown paths declaration (fieldLeaf field) code detail (Just oldUnknown))
      where
        hasDefault = isJustValue ((.onMissing) field)
        code
          | hasDefault = MappedFieldAddedWithDefault
          | otherwise = MappedFieldAddedNoDefault
        oldPolicy = case oldUnknown of RejectUnknown -> "reject"; IgnoreUnknown -> "ignore"
        detail
          | hasDefault =
              "field added with an explicit on-missing default; new readers preserve old meaning, while old readers use unknown-fields="
                <> oldPolicy
          | otherwise =
              "field added without an on-missing default; old payloads do not contain it, so version and upcast every affected private event root"
    removedFinding field =
      finding
        paths
        declaration
        (fieldLeaf field)
        MappedFieldRemoved
        "field removed; replay-relevant removal remains breaking even when a tolerant decoder would ignore the historical key"

pairFields :: [ResolvedWireField] -> [ResolvedWireField] -> ([(ResolvedWireField, ResolvedWireField)], [ResolvedWireField], [ResolvedWireField])
pairFields oldFields newFields = (exact <> fallback, added, removed)
  where
    exact =
      [ (oldField, newField)
      | newField <- newFields,
        oldField <- maybeToList (find ((== (.haskell) newField) . (.haskell)) oldFields)
      ]
    matchedOld = map ((.haskell) . fst) exact
    matchedNew = map ((.haskell) . snd) exact
    unmatchedOld = [field | field <- oldFields, (.haskell) field `notElem` matchedOld]
    unmatchedNew = [field | field <- newFields, (.haskell) field `notElem` matchedNew]
    fallback =
      [ (oldField, newField)
      | newField <- unmatchedNew,
        oldField <- maybeToList (find ((== (.key) newField) . (.key)) unmatchedOld)
      ]
    fallbackOld = map ((.haskell) . fst) fallback
    fallbackNew = map ((.haskell) . snd) fallback
    removed = [field | field <- unmatchedOld, (.haskell) field `notElem` fallbackOld]
    added = [field | field <- unmatchedNew, (.haskell) field `notElem` fallbackNew]

diffField :: [UsePath] -> Name -> ResolvedWireField -> ResolvedWireField -> [MappedFinding]
diffField paths declaration oldField newField =
  [ finding
      paths
      declaration
      leaf
      GeneratedHaskellNameChanged
      ( "generated record selector changed '"
          <> normalizedGeneratedLower ((.haskell) oldField)
          <> "' -> '"
          <> normalizedGeneratedLower ((.haskell) newField)
          <> "' while wire key '"
          <> (.key) newField
          <> "' remains unchanged; re-scaffold and recompile consumers"
      )
  | (.key) oldField == (.key) newField,
    normalizedGeneratedLower ((.haskell) oldField) /= normalizedGeneratedLower ((.haskell) newField)
  ]
    ++ [ finding
           paths
           declaration
           leaf
           MappedWireKeyChanged
           ("wire key changed '" <> (.key) oldField <> "' -> '" <> (.key) newField <> "'; version and upcast every affected private event root")
       | (.key) oldField /= (.key) newField
       ]
    ++ [ finding
           paths
           declaration
           leaf
           MappedPresenceChanged
           "field presence changed between required and optional; historical decode policy changed"
       | (.presence) oldField /= (.presence) newField
       ]
    ++ defaultChanges
    ++ diffExpr paths declaration (leaf <> ".type") ((.valueType) oldField) ((.valueType) newField)
  where
    leaf = fieldLeaf newField
    defaultChanges = case ((.onMissing) oldField, (.onMissing) newField) of
      (Just _, Nothing) ->
        [ finding
            paths
            declaration
            leaf
            MappedDefaultRemoved
            "on-missing default was removed; old payloads may no longer decode with preserved meaning"
        ]
      (oldDefault, newDefault)
        | oldDefault /= newDefault ->
            [ finding
                paths
                declaration
                leaf
                MappedDefaultChanged
                "on-missing default changed; the same historical bytes now construct a different consumer value"
            ]
      _ -> []

normalizedGeneratedLower :: Text -> Text
normalizedGeneratedLower logicalName =
  case HaskellName.deriveHaskellName HaskellName.LogicalIdentifier site of
    Right derived -> HaskellName.renderLowerCamelName ((.lowerCamel) derived)
    Left _ -> logicalName
  where
    site =
      HaskellName.NameSite
        { HaskellName.kind = HaskellName.GeneratedFieldSite,
          HaskellName.logicalName = logicalName,
          HaskellName.owner = "mapped-diff",
          HaskellName.line = 0
        }

diffExpr :: [UsePath] -> Name -> Text -> ResolvedTypeExpr -> ResolvedTypeExpr -> [MappedFinding]
diffExpr paths declaration leaf oldExpression newExpression =
  case (exprView oldExpression, exprView newExpression) of
    (oldView, newView)
      | oldView == newView -> []
    (ExprOptional oldValue, ExprOptional newValue) -> recurse ".optional" oldValue newValue
    (ExprList oldValue, ExprList newValue) -> recurse "[]" oldValue newValue
    (ExprMap oldValue, ExprMap newValue) -> recurse "{}" oldValue newValue
    (ExprOptional _, _) -> nullability
    (_, ExprOptional _) -> nullability
    _ ->
      [ finding
          paths
          declaration
          leaf
          MappedFieldTypeChanged
          "wire type changed; version and upcast every affected private event root"
      ]
  where
    recurse suffix oldView newView = diffExprViews paths declaration (leaf <> suffix) oldView newView
    nullability =
      [ finding
          paths
          declaration
          leaf
          MappedNullabilityChanged
          "Optional nullability changed; historical null and non-null meanings are no longer stable"
      ]

diffExprViews :: [UsePath] -> Name -> Text -> ExprView -> ExprView -> [MappedFinding]
diffExprViews paths declaration leaf oldView newView = case (oldView, newView) of
  _ | oldView == newView -> []
  (ExprOptional oldValue, ExprOptional newValue) -> diffExprViews paths declaration (leaf <> ".optional") oldValue newValue
  (ExprList oldValue, ExprList newValue) -> diffExprViews paths declaration (leaf <> "[]") oldValue newValue
  (ExprMap oldValue, ExprMap newValue) -> diffExprViews paths declaration (leaf <> "{}") oldValue newValue
  (ExprOptional _, _) -> nullability
  (_, ExprOptional _) -> nullability
  _ -> [finding paths declaration leaf MappedFieldTypeChanged "wire type changed; version and upcast every affected private event root"]
  where
    nullability = [finding paths declaration leaf MappedNullabilityChanged "Optional nullability changed; historical null and non-null meanings are no longer stable"]

diffEnum :: [UsePath] -> Name -> [WireEnum] -> [WireEnum] -> [MappedFinding]
diffEnum paths declaration oldEntries newEntries =
  [ finding
      paths
      declaration
      (enumLeaf newEntry)
      MappedEnumSpellingChanged
      ("enum wire spelling changed '" <> (.tag) oldEntry <> "' -> '" <> (.tag) newEntry <> "'")
  | newEntry <- newEntries,
    oldEntry <- maybeToList (find ((== (.ctor) newEntry) . (.ctor)) oldEntries),
    (.tag) oldEntry /= (.tag) newEntry
  ]
    ++ [ finding
           paths
           declaration
           (enumLeaf entry)
           MappedEnumValueAdded
           "enum value added; existing history remains readable, but deploy readers before writers emit the new spelling; a future public surface exposing this closed enum would classify the addition as consumer-breaking"
       | entry <- newEntries,
         isNothing (find ((== (.ctor) entry) . (.ctor)) oldEntries)
       ]
    ++ [ finding
           paths
           declaration
           (enumLeaf entry)
           MappedEnumValueRemoved
           "enum value removed; historical payloads carrying its wire spelling no longer decode"
       | entry <- oldEntries,
         isNothing (find ((== (.ctor) entry) . (.ctor)) newEntries)
       ]

diffUnion :: [UsePath] -> Name -> [ResolvedWireArm] -> [ResolvedWireArm] -> [MappedFinding]
diffUnion paths declaration oldArms newArms =
  concatMap (uncurry pairedArm) matched
    ++ map addedArm added
    ++ map removedArm removed
  where
    (matched, added, removed) = pairArms oldArms newArms
    pairedArm oldArm newArm =
      [ finding
          paths
          declaration
          (armLeaf newArm)
          MappedArmTagChanged
          ("union arm tag changed '" <> (.tag) oldArm <> "' -> '" <> (.tag) newArm <> "'")
      | (.tag) oldArm /= (.tag) newArm
      ]
        ++ case ((.payload) oldArm, (.payload) newArm) of
          (Nothing, Nothing) -> []
          (Just oldPayload, Just newPayload) -> diffExpr paths declaration (armLeaf newArm <> ".payload") oldPayload newPayload
          _ -> [finding paths declaration (armLeaf newArm) MappedFieldTypeChanged "union arm payload presence changed; historical tagged objects no longer share one wire shape"]
    addedArm arm = finding paths declaration (armLeaf arm) MappedArmAdded "union arm added; existing history remains readable, but older binaries cannot read the new arm once emitted, so deploy readers before writers; a future public surface exposing this closed union would classify the addition as consumer-breaking"
    removedArm arm = finding paths declaration (armLeaf arm) MappedArmRemoved "union arm removed; historical tagged objects carrying that tag no longer decode"

pairArms :: [ResolvedWireArm] -> [ResolvedWireArm] -> ([(ResolvedWireArm, ResolvedWireArm)], [ResolvedWireArm], [ResolvedWireArm])
pairArms oldArms newArms = (exact <> fallback, added, removed)
  where
    exact =
      [ (oldArm, newArm)
      | newArm <- newArms,
        oldArm <- maybeToList (find ((== (.ctor) newArm) . (.ctor)) oldArms)
      ]
    matchedOld = map ((.ctor) . fst) exact
    matchedNew = map ((.ctor) . snd) exact
    unmatchedOld = [arm | arm <- oldArms, (.ctor) arm `notElem` matchedOld]
    unmatchedNew = [arm | arm <- newArms, (.ctor) arm `notElem` matchedNew]
    fallback =
      [ (oldArm, newArm)
      | newArm <- unmatchedNew,
        oldArm <- maybeToList (find ((== (.tag) newArm) . (.tag)) unmatchedOld)
      ]
    fallbackOld = map ((.ctor) . fst) fallback
    fallbackNew = map ((.ctor) . snd) fallback
    removed = [arm | arm <- unmatchedOld, (.ctor) arm `notElem` fallbackOld]
    added = [arm | arm <- unmatchedNew, (.ctor) arm `notElem` fallbackNew]

addedDeclaration :: TypeGraph -> (MappedKey, ResolvedMappedDecl) -> MappedFinding
addedDeclaration _ (key, _) =
  finding
    []
    (unMappedKey key)
    ""
    MappedDeclAdded
    "new mapped declaration; use-site changes retain their own compatibility classification"

removedDeclaration :: TypeGraph -> (MappedKey, ResolvedMappedDecl) -> MappedFinding
removedDeclaration graph (key, _) =
  finding
    (usePaths graph (unMappedKey key))
    (unMappedKey key)
    ""
    MappedDeclRemoved
    "mapped declaration removed; persisted roots using its historical decoder require migration, while an unused source-only declaration requires consumer rebuild only"

pathsFor :: TypeGraph -> TypeGraph -> Name -> [UsePath]
pathsFor oldGraph newGraph name =
  nubBy sameRendered . sortOn renderUsePath $ usePaths oldGraph name <> usePaths newGraph name
  where
    sameRendered left right = renderUsePath left == renderUsePath right

resolvedName :: ResolvedMappedDecl -> Name
resolvedName =
  foldMappedDecl
    MappedDeclAlgebra
      { onStructuralDecl = \declaration _ -> (.name) declaration,
        onOpaqueDecl = (.name)
      }

fieldLeaf :: ResolvedWireField -> Text
fieldLeaf field = ".field " <> (.haskell) field <> "[\"" <> (.key) field <> "\"]"

armLeaf :: ResolvedWireArm -> Text
armLeaf arm = ".arm " <> (.ctor) arm <> "[\"" <> (.tag) arm <> "\"]"

enumLeaf :: WireEnum -> Text
enumLeaf entry = ".enum " <> (.ctor) entry <> "[\"" <> (.tag) entry <> "\"]"

finding :: [UsePath] -> Name -> Text -> DiagnosticCode -> Text -> MappedFinding
finding paths declaration leaf code detail =
  findingWithUnknown paths declaration leaf code detail Nothing

findingWithUnknown :: [UsePath] -> Name -> Text -> DiagnosticCode -> Text -> Maybe UnknownFields -> MappedFinding
findingWithUnknown paths declaration leaf code detail unknownFields =
  MappedFinding
    { declaration = declaration,
      leaf = leaf,
      code = code,
      detail = detail,
      usePaths = paths,
      oldUnknownFields = unknownFields
    }

isJustValue :: Maybe a -> Bool
isJustValue = not . isNothing

maybeToList :: Maybe a -> [a]
maybeToList = maybe [] pure
