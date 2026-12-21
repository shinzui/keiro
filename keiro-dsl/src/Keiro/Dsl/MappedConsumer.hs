-- | One checked projection of mapped declarations for every scaffold
-- integration surface. Keeping dependency requirements and persisted identities
-- together prevents the manifest, preflight report, and scaffold record from
-- silently disagreeing.
--
-- This module is internal to keiro-dsl and not covered by the package versioning policy; see the package description for the supported modules.
module Keiro.Dsl.MappedConsumer
  ( ConsumerPlan (..),
    MappingIdentity (..),
    WriteLiftIdentity (..),
    consumerPlanForService,
  )
where

import Data.Aeson (FromJSON (..), ToJSON (..), object, withObject, (.:), (.:?), (.=))
import Data.List (nub, sort)
import Data.List.NonEmpty qualified as NE
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import Keiro.Codec.IdDomain (v5OrV7IdDomainVersion)
import Keiro.Dsl.Grammar (HaskellSource (..), IdAdmission (..), Spec)
import Keiro.Dsl.NominalType
import Keiro.Dsl.SemanticContract (CheckedService, checkedSpec, checkedTypeGraph)
import Keiro.Dsl.TypeGraph

data ConsumerPlan = ConsumerPlan
  { packages :: ![Text],
    modules :: ![Text],
    mappings :: ![MappingIdentity]
  }
  deriving stock (Eq, Show)

data WriteLiftIdentity = WriteLiftIdentity
  { sourceType :: !Text,
    function :: !Text,
    version :: !Text,
    fixtures :: !Text
  }
  deriving stock (Eq, Show)

instance ToJSON WriteLiftIdentity where
  toJSON lift = object ["sourceType" .= lift.sourceType, "function" .= lift.function, "version" .= lift.version, "fixtures" .= lift.fixtures]

instance FromJSON WriteLiftIdentity where
  parseJSON = withObject "mapped write-lift identity" $ \value ->
    WriteLiftIdentity <$> value .: "sourceType" <*> value .: "function" <*> value .: "version" <*> value .: "fixtures"

writeLiftIdentity :: MappedWriteLift -> WriteLiftIdentity
writeLiftIdentity lift = WriteLiftIdentity (liftSourceName lift.source) (unQualifiedValueName lift.function) (unLiftVersion lift.version) (unQualifiedValueName lift.fixtures)

liftModules :: Maybe MappedWriteLift -> [Text]
liftModules = maybe [] (\lift -> map qualifiedModule [lift.function, lift.fixtures])

data MappingIdentity
  = StructuralMapping
      { specName :: !Text,
        canonicalType :: !Text,
        package :: !Text,
        moduleName :: !Text,
        valueType :: !Text,
        bindingSymbol :: !Text,
        bindingVersion :: !Text,
        writeLift :: !(Maybe WriteLiftIdentity),
        naturalArithmetic :: !(Maybe Text)
      }
  | OpaqueMapping
      { specName :: !Text,
        package :: !Text,
        moduleName :: !Text,
        valueType :: !Text,
        codecIdentity :: !Text,
        codecVersion :: !Text,
        writeLift :: !(Maybe WriteLiftIdentity)
      }
  | NominalMapping
      { specName :: !Text,
        nominalCategory :: !Text,
        nominalRepresentation :: !Text,
        canonicalType :: !Text,
        package :: !Text,
        moduleName :: !Text,
        valueType :: !Text,
        bindingSymbol :: !Text,
        bindingVersion :: !Text,
        fixtureSymbol :: !Text,
        initialSymbol :: !(Maybe Text)
      }
  deriving stock (Eq, Show)

instance ToJSON MappingIdentity where
  toJSON StructuralMapping {specName, canonicalType, package, moduleName, valueType, bindingSymbol, bindingVersion, writeLift, naturalArithmetic} =
    object $
      [ "schema" .= (1 :: Int),
        "mode" .= ("structural" :: Text),
        "specName" .= specName,
        "canonicalType" .= canonicalType,
        "package" .= package,
        "module" .= moduleName,
        "type" .= valueType,
        "bindingSymbol" .= bindingSymbol,
        "bindingVersion" .= bindingVersion
      ]
        <> maybe [] (\lift -> ["writeLift" .= lift]) writeLift
        <> maybe [] (\witness -> ["naturalArithmetic" .= witness]) naturalArithmetic
  toJSON OpaqueMapping {specName, package, moduleName, valueType, codecIdentity, codecVersion, writeLift} =
    object $
      [ "schema" .= (1 :: Int),
        "mode" .= ("opaque" :: Text),
        "specName" .= specName,
        "package" .= package,
        "module" .= moduleName,
        "type" .= valueType,
        "codecIdentity" .= codecIdentity,
        "codecVersion" .= codecVersion
      ]
        <> maybe [] (\lift -> ["writeLift" .= lift]) writeLift
  toJSON NominalMapping {specName, nominalCategory = resolvedNominalCategory, nominalRepresentation, canonicalType, package, moduleName, valueType, bindingSymbol, bindingVersion, fixtureSymbol, initialSymbol} =
    object
      [ "schema" .= (1 :: Int),
        "mode" .= ("nominal" :: Text),
        "specName" .= specName,
        "category" .= resolvedNominalCategory,
        "representation" .= nominalRepresentation,
        "canonicalType" .= canonicalType,
        "package" .= package,
        "module" .= moduleName,
        "type" .= valueType,
        "bindingSymbol" .= bindingSymbol,
        "bindingVersion" .= bindingVersion,
        "fixtureSymbol" .= fixtureSymbol,
        "initialSymbol" .= initialSymbol
      ]

instance FromJSON MappingIdentity where
  parseJSON = withObject "keiro-dsl mapping identity" $ \value -> do
    schema <- value .: "schema"
    if schema /= (1 :: Int)
      then fail "unsupported mapping identity schema"
      else do
        mode <- value .: "mode"
        case (mode :: Text) of
          "structural" ->
            StructuralMapping
              <$> value .: "specName"
              <*> value .: "canonicalType"
              <*> value .: "package"
              <*> value .: "module"
              <*> value .: "type"
              <*> value .: "bindingSymbol"
              <*> value .: "bindingVersion"
              <*> value .:? "writeLift"
              <*> value .:? "naturalArithmetic"
          "opaque" ->
            OpaqueMapping
              <$> value .: "specName"
              <*> value .: "package"
              <*> value .: "module"
              <*> value .: "type"
              <*> value .: "codecIdentity"
              <*> value .: "codecVersion"
              <*> value .:? "writeLift"
          "nominal" ->
            NominalMapping
              <$> value .: "specName"
              <*> value .: "category"
              <*> value .: "representation"
              <*> value .: "canonicalType"
              <*> value .: "package"
              <*> value .: "module"
              <*> value .: "type"
              <*> value .: "bindingSymbol"
              <*> value .: "bindingVersion"
              <*> value .: "fixtureSymbol"
              <*> value .: "initialSymbol"
          _ -> fail "unknown mapping identity mode"

consumerPlanForService :: CheckedService -> ConsumerPlan
consumerPlanForService service = case (checkedTypeGraph service, resolveNominalTypes spec) of
  (Right graph, Right nominalRegistry) ->
    ConsumerPlan
      { packages = uniqueSorted ([(.package) (mappedSource declaration) | declaration <- declarations] <> map nominalPackage nominalBindings),
        modules = uniqueSorted (concatMap mappedModules declarations <> concatMap nominalModules nominalBindings),
        mappings = sortMappings (map mappingIdentity declarations <> map nominalMappingIdentity nominalBindings)
      }
    where
      declarations = Map.elems ((.declarations) graph)
      nominalBindings =
        [ (nominal, binding)
        | nominal <- Map.elems (nominalTypes nominalRegistry),
          ConsumerNominal binding <- [(.ownership) nominal]
        ]
  _ -> ConsumerPlan [] [] []
  where
    spec = checkedSpec service

mappedSource :: ResolvedMappedDecl -> HaskellSource
mappedSource (ResolvedStructural declaration _) = (.haskell) declaration
mappedSource (ResolvedOpaque declaration) = (.haskell) declaration

mappedModules :: ResolvedMappedDecl -> [Text]
mappedModules (ResolvedStructural declaration _) =
  (.moduleName) ((.haskell) declaration)
    : qualifiedModule ((.binding) declaration)
    : qualifiedModule ((.fixtures) declaration)
    : ( maybe [] (pure . qualifiedModule) ((.initial) declaration)
          <> liftModules declaration.writeLift
          <> maybe [] (pure . qualifiedModule . (.witness)) declaration.naturalArithmetic
      )
mappedModules (ResolvedOpaque declaration) =
  (.moduleName) ((.haskell) declaration)
    : qualifiedModule ((.fixtures) declaration)
    : (maybe [] (pure . qualifiedModule) ((.initial) declaration) <> liftModules declaration.writeLift)

mappingIdentity :: ResolvedMappedDecl -> MappingIdentity
mappingIdentity (ResolvedStructural declaration _) =
  StructuralMapping
    { specName = (.name) declaration,
      canonicalType = unCanonicalTypeId ((.canonical) declaration),
      package = (.package) ((.haskell) declaration),
      moduleName = (.moduleName) ((.haskell) declaration),
      valueType = (.valueType) ((.haskell) declaration),
      bindingSymbol = unQualifiedValueName ((.binding) declaration),
      bindingVersion = unBindingVersion ((.bindingVersion) declaration),
      writeLift = writeLiftIdentity <$> declaration.writeLift,
      naturalArithmetic = unQualifiedValueName . (.witness) <$> declaration.naturalArithmetic
    }
mappingIdentity (ResolvedOpaque declaration) =
  OpaqueMapping
    { specName = (.name) declaration,
      package = (.package) ((.haskell) declaration),
      moduleName = (.moduleName) ((.haskell) declaration),
      valueType = (.valueType) ((.haskell) declaration),
      codecIdentity = unCodecIdentity ((.codecIdentity) declaration),
      codecVersion = unCodecVersion ((.codecVersion) declaration),
      writeLift = writeLiftIdentity <$> declaration.writeLift
    }

nominalMappingIdentity :: (ResolvedNominalType, ConsumerNominalBinding) -> MappingIdentity
nominalMappingIdentity (nominal, binding) =
  NominalMapping
    { specName = (.name) nominal,
      nominalCategory = nominalCategory nominal,
      nominalRepresentation = nominalRepresentationIdentity nominal,
      canonicalType = unCanonicalTypeId ((.canonical) binding),
      package = (.package) source,
      moduleName = (.moduleName) source,
      valueType = (.valueType) source,
      bindingSymbol = unQualifiedValueName ((.binding) binding),
      bindingVersion = unBindingVersion ((.bindingVersion) binding),
      fixtureSymbol = unQualifiedValueName ((.fixtures) binding),
      initialSymbol = unQualifiedValueName <$> (.initial) binding
    }
  where
    source = (.haskell) binding

nominalPackage :: (ResolvedNominalType, ConsumerNominalBinding) -> Text
nominalPackage (_, binding) = (.package) ((.haskell) binding)

nominalModules :: (ResolvedNominalType, ConsumerNominalBinding) -> [Text]
nominalModules (_, binding) =
  (.moduleName) ((.haskell) binding)
    : qualifiedModule ((.binding) binding)
    : qualifiedModule ((.fixtures) binding)
    : maybe [] (pure . qualifiedModule) ((.initial) binding)

nominalCategory :: ResolvedNominalType -> Text
nominalCategory nominal = case (.representation) nominal of
  IdRepresentation {} -> "id"
  EnumRepresentation {} -> "enum"
  ScalarRepresentation {} -> "scalar"

nominalRepresentationIdentity :: ResolvedNominalType -> Text
nominalRepresentationIdentity nominal = case (.representation) nominal of
  IdRepresentation prefix TypeIdV7 -> "KindID:" <> prefix
  IdRepresentation prefix TypeIdV5OrV7 -> "KindID:" <> prefix <> ":" <> v5OrV7IdDomainVersion
  EnumRepresentation constructors ->
    "enum:" <> T.intercalate "," [constructor <> "=" <> wire | (constructor, wire) <- NE.toList constructors]
  ScalarRepresentation representation -> case representation of
    NominalText -> "Text"
    NominalInt -> "Int"
    NominalNatural -> "Natural"
    NominalBool -> "Bool"
    NominalTime -> "Time"

qualifiedModule :: QualifiedValueName -> Text
qualifiedModule qualified = T.dropEnd 1 (fst (T.breakOnEnd "." (unQualifiedValueName qualified)))

sortMappings :: [MappingIdentity] -> [MappingIdentity]
sortMappings = sortOnName
  where
    sortOnName [] = []
    sortOnName mappings =
      [ mapping
      | name <- sort (map (.specName) mappings),
        mapping <- mappings,
        (.specName) mapping == name
      ]

uniqueSorted :: [Text] -> [Text]
uniqueSorted = sort . nub
