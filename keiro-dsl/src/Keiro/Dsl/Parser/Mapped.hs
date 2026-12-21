-- | Consumer-owned mapped and nominal type syntax.
module Keiro.Dsl.Parser.Mapped
  ( pMappedTopItem,
    pMappedTypeExpr,
    pUsingNominalBinding,
  )
where

import Data.Maybe (mapMaybe)
import Data.Text (Text)
import Keiro.Dsl.Frontend.Internal (FrontendContext)
import Keiro.Dsl.Grammar
import Keiro.Dsl.LanguageVersion
import Keiro.Dsl.Parser.Core
import Keiro.Dsl.Syntax (SurfaceTopItem (..))
import Text.Megaparsec

-- Consumer-owned mapped and nominal types
--------------------------------------------------------------------------------

data MappedKind = MappedRecord | MappedEnum | MappedUnion | MappedBare

data MappedClause
  = MCHaskell HaskellSource
  | MCBinding Text
  | MCBindingVersion Text
  | MCCanonical Text
  | MCFixtures Text
  | MCWriteLift MappedWriteLiftDecl
  | MCNaturalArithmetic MappedNaturalArithmeticDecl
  | MCInitial Text
  | MCCodec Text
  | MCCodecVersion Text
  | MCShape MappedShape
  | MCRefinedPolicy RefinedWirePolicy

pMappedTopItem :: FrontendContext -> P SurfaceTopItem
pMappedTopItem context = do
  loc <- getLoc
  keyword "mapped"
  choice
    [ SurfaceNominalScalar <$> pNominalScalarAfterMapped loc,
      SurfaceMapped <$> pMappedStructural context loc,
      SurfaceMapped <$> pMappedRefined context loc,
      SurfaceMapped <$> pMappedOpaque context loc
    ]

pMappedStructural :: FrontendContext -> Loc -> P MappedDecl
pMappedStructural context loc = do
  keyword "structural"
  kind <-
    choice
      [ MappedRecord <$ keyword "record",
        MappedEnum <$ keyword "enum",
        MappedUnion <$ keyword "union",
        MappedBare <$ languageFeatureKeyword context BareStructuralMappingSyntax "value"
      ]
  name <- ident
  clauses <- braces (many (pStructuralClause context kind))
  hs <- oneClause "haskell" (\case MCHaskell value -> Just value; _ -> Nothing) clauses
  binding <- oneClause "binding" (\case MCBinding value -> Just value; _ -> Nothing) clauses
  bindingVersion <- oneClause "binding-version" (\case MCBindingVersion value -> Just value; _ -> Nothing) clauses
  canonical <- oneClause "canonical-type" (\case MCCanonical value -> Just value; _ -> Nothing) clauses
  fixtures <- oneClause "fixtures" (\case MCFixtures value -> Just value; _ -> Nothing) clauses
  initial <- oneClause "initial" (\case MCInitial value -> Just value; _ -> Nothing) clauses
  writeLift <- oneClause "write-lift" (\case MCWriteLift value -> Just value; _ -> Nothing) clauses
  naturalArithmetic <- oneClause "natural-arithmetic" (\case MCNaturalArithmetic value -> Just value; _ -> Nothing) clauses
  shape <- requiredClause "wire" (\case MCShape value -> Just value; _ -> Nothing) clauses
  pure
    MappedStructural
      { msName = name,
        msHaskell = hs,
        msBinding = binding,
        msBindingVersion = bindingVersion,
        msCanonical = canonical,
        msFixtures = fixtures,
        msInitial = initial,
        msWriteLift = writeLift,
        msNaturalArithmetic = naturalArithmetic,
        msShape = shape,
        msLoc = loc
      }

pMappedOpaque :: FrontendContext -> Loc -> P MappedDecl
pMappedOpaque context loc = do
  keyword "opaque"
  name <- ident
  clauses <- braces (many (pOpaqueClause context))
  hs <- oneClause "haskell" (\case MCHaskell value -> Just value; _ -> Nothing) clauses
  codec <- oneClause "codec" (\case MCCodec value -> Just value; _ -> Nothing) clauses
  version <- oneClause "version" (\case MCCodecVersion value -> Just value; _ -> Nothing) clauses
  fixtures <- oneClause "fixtures" (\case MCFixtures value -> Just value; _ -> Nothing) clauses
  initial <- oneClause "initial" (\case MCInitial value -> Just value; _ -> Nothing) clauses
  writeLift <- oneClause "write-lift" (\case MCWriteLift value -> Just value; _ -> Nothing) clauses
  pure
    MappedOpaque
      { moName = name,
        moHaskell = hs,
        moCodecId = codec,
        moCodecVersion = version,
        moFixtures = fixtures,
        moInitial = initial,
        moWriteLift = writeLift,
        moLoc = loc
      }

pMappedRefined :: FrontendContext -> Loc -> P MappedDecl
pMappedRefined context loc = do
  languageFeatureKeyword context RefinedBase16Syntax "refined"
  name <- ident
  clauses <- braces (many pRefinedClause)
  hs <- oneClause "haskell" (\case MCHaskell value -> Just value; _ -> Nothing) clauses
  binding <- oneClause "binding" (\case MCBinding value -> Just value; _ -> Nothing) clauses
  bindingVersion <- oneClause "binding-version" (\case MCBindingVersion value -> Just value; _ -> Nothing) clauses
  canonical <- oneClause "canonical-type" (\case MCCanonical value -> Just value; _ -> Nothing) clauses
  fixtures <- oneClause "fixtures" (\case MCFixtures value -> Just value; _ -> Nothing) clauses
  initial <- oneClause "initial" (\case MCInitial value -> Just value; _ -> Nothing) clauses
  policy <- requiredClause "wire" (\case MCRefinedPolicy value -> Just value; _ -> Nothing) clauses
  pure
    MappedRefined
      { mrName = name,
        mrHaskell = hs,
        mrBinding = binding,
        mrBindingVersion = bindingVersion,
        mrCanonical = canonical,
        mrFixtures = fixtures,
        mrInitial = initial,
        mrPolicy = policy,
        mrLoc = loc
      }

pNominalScalarAfterMapped :: Loc -> P NominalScalarDecl
pNominalScalarAfterMapped loc = do
  keyword "nominal"
  name <- ident
  _ <- symbol ":"
  representation <- ident
  binding <- pNominalBindingBlock loc
  pure
    NominalScalarDecl
      { name = name,
        representation = representation,
        binding = binding,
        loc = loc
      }

pUsingNominalBinding :: P NominalBindingDecl
pUsingNominalBinding = do
  keyword "using"
  loc <- getLoc
  pNominalBindingBlock loc

pNominalBindingBlock :: Loc -> P NominalBindingDecl
pNominalBindingBlock loc = do
  clauses <- braces (many pNominalClause)
  hs <- oneClause "haskell" (\case MCHaskell value -> Just value; _ -> Nothing) clauses
  binding <- oneClause "binding" (\case MCBinding value -> Just value; _ -> Nothing) clauses
  bindingVersion <- oneClause "binding-version" (\case MCBindingVersion value -> Just value; _ -> Nothing) clauses
  canonical <- oneClause "canonical-type" (\case MCCanonical value -> Just value; _ -> Nothing) clauses
  fixtures <- oneClause "fixtures" (\case MCFixtures value -> Just value; _ -> Nothing) clauses
  initial <- oneClause "initial" (\case MCInitial value -> Just value; _ -> Nothing) clauses
  pure
    NominalBindingDecl
      { haskell = hs,
        binding = binding,
        bindingVersion = bindingVersion,
        canonicalType = canonical,
        fixtures = fixtures,
        initial = initial,
        loc = loc
      }

pNominalClause :: P MappedClause
pNominalClause =
  choice
    [ MCHaskell <$> pHaskellSource,
      MCBindingVersion <$> pQuotedFact "binding-version",
      MCBinding <$> pQuotedFact "binding",
      MCCanonical <$> pQuotedFact "canonical-type",
      MCFixtures <$> pQuotedFact "fixtures",
      MCInitial <$> pQuotedFact "initial"
    ]

pStructuralClause :: FrontendContext -> MappedKind -> P MappedClause
pStructuralClause context kind =
  choice
    [ MCHaskell <$> pHaskellSource,
      MCBindingVersion <$> pQuotedFact "binding-version",
      MCBinding <$> pQuotedFact "binding",
      MCCanonical <$> pQuotedFact "canonical-type",
      MCFixtures <$> pQuotedFact "fixtures",
      MCInitial <$> pQuotedFact "initial",
      MCWriteLift <$> pWriteLift context,
      MCNaturalArithmetic <$> pNaturalArithmetic context,
      MCShape <$> pMappedShape context kind
    ]

pOpaqueClause :: FrontendContext -> P MappedClause
pOpaqueClause context =
  choice
    [ MCHaskell <$> pHaskellSource,
      MCWriteLift <$> pWriteLift context,
      MCCodec <$> pQuotedFact "codec",
      MCCodecVersion <$> pQuotedFact "version",
      MCFixtures <$> pQuotedFact "fixtures",
      MCInitial <$> pQuotedFact "initial"
    ]

pNaturalArithmetic :: FrontendContext -> P MappedNaturalArithmeticDecl
pNaturalArithmetic context = do
  loc <- getLoc
  languageFeatureKeyword context NaturalWrapperSyntax "natural-arithmetic"
  witness <- symbol "=" *> stringLit
  pure MappedNaturalArithmeticDecl {witness, loc}

pWriteLift :: FrontendContext -> P MappedWriteLiftDecl
pWriteLift context = do
  loc <- getLoc
  languageFeatureKeyword context MappedRegisterConstructionSyntax "write-lift"
  keyword "from"
  source <- pMappedTypeExpr context
  facts <-
    braces
      ( many
          ( choice
              [ ("function",) <$> pQuotedFact "function",
                ("version",) <$> pQuotedFact "version",
                ("fixtures",) <$> pQuotedFact "fixtures"
              ]
          )
      )
  let fact key = case [value | (name, value) <- facts, name == key] of
        [] -> pure Nothing
        [value] -> pure (Just value)
        _ -> fail ("duplicate " <> key <> " in write-lift")
  function <- fact "function"
  version <- fact "version"
  fixtures <- fact "fixtures"
  pure MappedWriteLiftDecl {source, function, version, fixtures, loc}

pRefinedClause :: P MappedClause
pRefinedClause =
  choice
    [ MCHaskell <$> pHaskellSource,
      MCBindingVersion <$> pQuotedFact "binding-version",
      MCBinding <$> pQuotedFact "binding",
      MCCanonical <$> pQuotedFact "canonical-type",
      MCFixtures <$> pQuotedFact "fixtures",
      MCInitial <$> pQuotedFact "initial",
      MCRefinedPolicy Base16BytesV1 <$ (keyword "wire" *> keyword "base16-bytes")
    ]

pHaskellSource :: P HaskellSource
pHaskellSource = do
  keyword "haskell"
  keyword "package"
  _ <- symbol "="
  packageName <- wireWord
  keyword "module"
  _ <- symbol "="
  moduleName <- pModulePrefix
  keyword "type"
  _ <- symbol "="
  typeName <- ident
  pure HaskellSource {package = packageName, moduleName = moduleName, valueType = typeName}

pQuotedFact :: Text -> P Text
pQuotedFact factName = keyword factName *> symbol "=" *> stringLit

pMappedShape :: FrontendContext -> MappedKind -> P MappedShape
pMappedShape context kind = do
  keyword "wire"
  case kind of
    MappedRecord -> do
      keyword "object"
      keyword "constructor"
      _ <- symbol "="
      constructor <- ident
      unknownFields <- pUnknownFieldsFact
      fields <- braces (many (pWireField context))
      pure (ShapeRecord constructor unknownFields fields)
    MappedEnum -> do
      keyword "string"
      ShapeEnum <$> braces (many pWireEnum)
    MappedUnion -> do
      keyword "tagged-object"
      keyword "tag"
      _ <- symbol "="
      tagField <- stringLit
      keyword "contents"
      _ <- symbol "="
      contentsField <- stringLit
      unknownFields <- pUnknownFieldsFact
      arms <- braces (many (pWireArm context))
      pure (ShapeUnion (TaggedObject tagField contentsField unknownFields) arms)
    MappedBare -> ShapeBare <$> pMappedTypeExpr context

pUnknownFieldsFact :: P UnknownFields
pUnknownFieldsFact = do
  keyword "unknown-fields"
  _ <- symbol "="
  choice [RejectUnknown <$ keyword "reject", IgnoreUnknown <$ keyword "ignore"]

pWireField :: FrontendContext -> P WireField
pWireField context = do
  loc <- getLoc
  haskellName <- ident
  keyword "as"
  wireKey <- stringLit
  _ <- symbol ":"
  valueType <- pMappedTypeExpr context
  presence <- choice [PRequired <$ keyword "required", POptional <$ keyword "optional"]
  onMissing <- optional (keyword "on-missing" *> symbol "=" *> pOnMissing)
  pure
    WireField
      { haskell = haskellName,
        key = wireKey,
        valueType = valueType,
        presence = presence,
        onMissing = onMissing,
        loc = loc
      }

pWireEnum :: P WireEnum
pWireEnum = do
  loc <- getLoc
  constructor <- ident
  keyword "as"
  wireTag <- stringLit
  pure WireEnum {ctor = constructor, tag = wireTag, loc = loc}

pWireArm :: FrontendContext -> P WireArm
pWireArm context = do
  loc <- getLoc
  constructor <- ident
  keyword "as"
  wireTag <- stringLit
  payload <- optional (symbol ":" *> pMappedTypeExpr context)
  pure WireArm {ctor = constructor, tag = wireTag, payload = payload, loc = loc}

pMappedTypeExpr :: FrontendContext -> P TypeExpr
pMappedTypeExpr context =
  choice
    [ TOptional <$> (keyword "Optional" *> pTypeArgument),
      TList <$> (keyword "List" *> pTypeArgument),
      keyword "Map" *> pMapType,
      TText <$ keyword "Text",
      TInt <$ keyword "Int",
      TInteger <$ languageFeatureKeyword context IntegerScalarSyntax "Integer",
      TBool <$ keyword "Bool",
      TNatural <$ keyword "Natural",
      TTime <$ (keyword "Time" <|> keyword "UTCTime"),
      TDay <$ languageFeatureKeyword context CalendarDaySyntax "Day",
      TTextSet <$ pTextSet,
      TJson <$ keyword "Json",
      TRef <$> ident
    ]
  where
    pMapType = do
      keyed <- optional (withOwnedSpan (symbol "[" *> ident <* symbol "]"))
      case keyed of
        Nothing -> TMap <$> pTypeArgument
        Just locatedKey -> do
          requireLanguageFeatureAt context KeyedMapSyntax (spanOf locatedKey)
          TKeyedMap (locatedValue locatedKey) <$> pTypeArgument
    pTypeArgument = parens (pMappedTypeExpr context) <|> pTypeAtom
    pTypeAtom =
      choice
        [ TText <$ keyword "Text",
          TInt <$ keyword "Int",
          TInteger <$ languageFeatureKeyword context IntegerScalarSyntax "Integer",
          TBool <$ keyword "Bool",
          TNatural <$ keyword "Natural",
          TTime <$ (keyword "Time" <|> keyword "UTCTime"),
          TDay <$ languageFeatureKeyword context CalendarDaySyntax "Day",
          TTextSet <$ pTextSet,
          TJson <$ keyword "Json",
          TRef <$> ident
        ]
    pTextSet = do
      languageFeatureKeyword context TextSetSyntax "Set"
      keyword "Text"

languageFeatureKeyword :: FrontendContext -> LanguageFeature -> Text -> P ()
languageFeatureKeyword context feature spelling = do
  marker <- withOwnedSpan (keyword spelling)
  requireLanguageFeatureAt context feature (spanOf marker)

pOnMissing :: P OnMissing
pOnMissing =
  choice
    [ OmNull <$ keyword "null",
      OmEmptyList <$ (symbol "[" *> symbol "]"),
      OmEmptyMap <$ (symbol "{" *> symbol "}"),
      OmBool True <$ keyword "true",
      OmBool False <$ keyword "false",
      OmText <$> stringLit,
      OmInt <$> integerLiteral,
      OmCtor <$> ident
    ]

oneClause :: String -> (MappedClause -> Maybe a) -> [MappedClause] -> P (Maybe a)
oneClause clauseName select clauses =
  case mapMaybe select clauses of
    [] -> pure Nothing
    [value] -> pure (Just value)
    _ -> fail ("duplicate " <> clauseName <> " clause in mapped declaration")

requiredClause :: String -> (MappedClause -> Maybe a) -> [MappedClause] -> P a
requiredClause clauseName select clauses = do
  found <- oneClause clauseName select clauses
  maybe (fail ("missing " <> clauseName <> " clause in mapped structural declaration")) pure found

--------------------------------------------------------------------------------
