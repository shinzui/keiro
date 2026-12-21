{-# OPTIONS_GHC -Werror=incomplete-patterns #-}

-- | The authoritative version-2 aggregate scalar-expression resolver.
--
-- The parser records syntax and exact rows. This module resolves every root,
-- required structural path, literal, and operator once, retaining the evidence
-- needed by generated Keiki lowering. It deliberately has no evaluator: Keiki's
-- structural term tree remains the one production meaning for concrete and
-- symbolic execution.
module Keiro.Dsl.Expression
  ( ExpressionEnvironment,
    expressionEnvironment,
    expressionEnvironmentFromGraph,
    expressionEnvironmentFromGraphResult,
    expressionEnvironmentWith,
    ExpectedScalarType (..),
    ScalarRootProvenance (..),
    ResolvedScalarProjection (..),
    ArithmeticEvidence (..),
    NaturalWrapper (..),
    usesNaturalWrapper,
    ScalarValue (..),
    TypedScalarNode (..),
    TypedScalarExpr (..),
    ExpressionDiagnosticCode (..),
    ExpressionDiagnostic (..),
    resolveScalarExpr,
    resolveGuardExpr,
    resolveWriteExpr,
  )
where

import Data.List (find)
import Data.List.NonEmpty (NonEmpty (..))
import Data.List.NonEmpty qualified as NE
import Data.Map.Strict qualified as Map
import Data.Maybe (isJust)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Time.Clock (UTCTime)
import Data.Time.Format.ISO8601 (iso8601ParseM)
import Data.TypeID qualified as TypeID
import Keiro.Dsl.AggregateType
import Keiro.Dsl.Grammar
import Keiro.Dsl.NominalType
import Keiro.Dsl.TypeGraph
import Numeric.Natural (Natural)

data ExpressionEnvironment = ExpressionEnvironment
  { spec :: !Spec,
    aggregate :: !Aggregate,
    transition :: !Transition,
    symbols :: !AggregateSymbols,
    typeGraph :: !(Maybe TypeGraph)
  }

expressionEnvironment :: Spec -> Aggregate -> Transition -> ExpressionEnvironment
expressionEnvironment spec = expressionEnvironmentFromGraphResult (resolveTypeGraph spec) spec

expressionEnvironmentFromGraph :: TypeGraph -> Spec -> Aggregate -> Transition -> ExpressionEnvironment
expressionEnvironmentFromGraph graph = expressionEnvironmentFromGraphResult (Right graph)

expressionEnvironmentFromGraphResult :: Either (NonEmpty TypeGraphError) TypeGraph -> Spec -> Aggregate -> Transition -> ExpressionEnvironment
expressionEnvironmentFromGraphResult typeGraphResult spec aggregate transition =
  expressionEnvironmentWith
    (aggregateSymbolsFromGraphResult typeGraphResult spec)
    (either (const Nothing) Just typeGraphResult)
    spec
    aggregate
    transition

expressionEnvironmentWith :: AggregateSymbols -> Maybe TypeGraph -> Spec -> Aggregate -> Transition -> ExpressionEnvironment
expressionEnvironmentWith symbols graph spec aggregate transition =
  ExpressionEnvironment
    { spec = spec,
      aggregate = aggregate,
      transition = transition,
      symbols = symbols,
      typeGraph = graph
    }

data ExpectedScalarType
  = InferScalarType
  | ExpectScalarType !ResolvedAggregateType
  deriving stock (Eq, Show)

data ScalarRootProvenance
  = ScalarRegisterRoot !Name !ResolvedAggregateType
  | ScalarCommandRoot !Name !ResolvedAggregateType
  deriving stock (Eq, Show)

data ResolvedScalarProjection = ResolvedScalarProjection
  { owner :: !MappedKey,
    pointer :: !Text,
    fields :: ![Name],
    terminalNominal :: !(Maybe NominalLeaf)
  }
  deriving stock (Eq, Show)

data ArithmeticEvidence
  = ExactIntegerArithmetic
  | TotalNaturalArithmetic
  deriving stock (Eq, Ord, Show)

-- | Everything that decides what checked arithmetic on one opted-in wrapper
-- means: the declaration, its wire identity, its binding and its witness. Two
-- wrappers over the same Haskell representation stay different here.
data NaturalWrapper = NaturalWrapper
  { key :: !MappedKey,
    canonical :: !CanonicalTypeId,
    binding :: !QualifiedValueName,
    bindingVersion :: !BindingVersion,
    witness :: !QualifiedValueName
  }
  deriving stock (Eq, Show)

data ScalarValue
  = ScalarTextValue !Text
  | ScalarIntValue !Int
  | ScalarIntegerValue !Integer
  | ScalarNaturalValue !Integer
  | ScalarBoolValue !Bool
  | ScalarTimeValue !UTCTime
  | ScalarEnumValue !Name !Name
  | ScalarIdValue !Name !Text
  deriving stock (Eq, Show)

data TypedScalarNode
  = TypedLiteral !ScalarValue
  | TypedMappedLift !Name !MappedWriteLift !TypedScalarExpr
  | TypedMappedInitial !Name !QualifiedValueName
  | -- | A nonnegative literal at an opted-in wrapper type. Writes only.
    TypedWrapperLiteral !NaturalWrapper !Natural
  | -- | Exact addition on one opted-in wrapper type. Writes only.
    TypedWrapperAdd !NaturalWrapper !TypedScalarExpr !TypedScalarExpr
  | -- | A difference on one opted-in wrapper type, floored at zero. Writes only.
    TypedWrapperSubtract !NaturalWrapper !TypedScalarExpr !TypedScalarExpr
  | -- | A floored difference of two roots of the second wrapper, built as the
    -- first. The operand type never becomes the result type implicitly.
    TypedWrapperAs !NaturalWrapper !NaturalWrapper !TypedScalarExpr !TypedScalarExpr
  | TypedRoot !ScalarRootProvenance
  | TypedProject !ScalarRootProvenance !ResolvedScalarProjection
  | TypedAdd !ArithmeticEvidence !TypedScalarExpr !TypedScalarExpr
  | TypedSubtract !ArithmeticEvidence !TypedScalarExpr !TypedScalarExpr
  | TypedMultiply !ArithmeticEvidence !TypedScalarExpr !TypedScalarExpr
  | TypedEqual !TypedScalarExpr !TypedScalarExpr
  | TypedNotEqual !TypedScalarExpr !TypedScalarExpr
  | TypedCompare !CmpOp !TypedScalarExpr !TypedScalarExpr
  | TypedAnd !TypedScalarExpr !TypedScalarExpr
  | TypedOr !TypedScalarExpr !TypedScalarExpr
  deriving stock (Eq, Show)

data TypedScalarExpr = TypedScalarExpr
  { valueType :: !ResolvedAggregateType,
    loc :: !Loc,
    node :: !TypedScalarNode
  }
  deriving stock (Eq, Show)

data ExpressionDiagnosticCode
  = ScalarRootUnknown
  | ScalarRootAmbiguous
  | ScalarPathInvalid
  | ScalarPathUnsupported
  | ScalarLiteralNeedsType
  | ScalarLiteralInvalid
  | ScalarOperandTypeMismatch
  | ScalarNominalTypeMismatch
  | ScalarOperatorUnsupported
  | ScalarNominalOperatorUnsupported
  | ScalarBooleanOperandRequired
  | ScalarGuardBoolRequired
  | ScalarWriteTargetUnknown
  | ScalarMappedLiftUnsupported
  | ScalarMappedLiftProjectionUnsupported
  | ScalarWriteProjectionUnsupported
  | ScalarWriteInitialUnsupported
  | ScalarWriteInitialShadowed
  | ScalarWriteTypeMismatch
  deriving stock (Eq, Ord, Show)

data ExpressionDiagnostic = ExpressionDiagnostic
  { loc :: !Loc,
    code :: !ExpressionDiagnosticCode,
    message :: !Text
  }
  deriving stock (Eq, Show)

resolveScalarExpr :: ExpressionEnvironment -> ExpectedScalarType -> Expr -> Either (NonEmpty ExpressionDiagnostic) TypedScalarExpr
resolveScalarExpr environment expected expression =
  checkExpected expected =<< resolve expression expected
  where
    resolve syntax wanted = case syntax of
      EOr left right -> resolveBoolean TypedOr left right
      EAnd left right -> resolveBoolean TypedAnd left right
      ECmp operator left right -> resolveComparison operator left right
      EAdd loc left right -> resolveArithmetic loc TypedAdd left right wanted
      ESubtract loc left right -> resolveArithmetic loc TypedSubtract left right wanted
      EMultiply loc left right -> resolveArithmetic loc TypedMultiply left right wanted
      EWriteMapped loc _ -> failure loc ScalarMappedLiftUnsupported "mapped construction is supported only as a complete write"
      EWriteAs loc _ _ -> failure loc ScalarOperatorUnsupported "as Type(...) is supported only as a complete write"
      EWriteInitial loc -> failure loc ScalarWriteInitialUnsupported "initial is supported only as a complete mapped write"
      EPath loc root path -> resolvePath environment loc root path
      ELiteral loc literal -> resolveLiteral environment loc wanted literal

    resolveBoolean constructor left right = do
      (resolvedLeft, resolvedRight) <- resolveBoth (resolve left (ExpectScalarType AggregateBool)) (resolve right (ExpectScalarType AggregateBool))
      pure
        TypedScalarExpr
          { valueType = AggregateBool,
            loc = expressionLoc left right,
            node = constructor resolvedLeft resolvedRight
          }

    resolveComparison operator left right = do
      (resolvedLeft, resolvedRight) <- resolvePair left right
      requireSameType resolvedLeft resolvedRight
      requireComparisonCapability operator resolvedLeft
      pure
        TypedScalarExpr
          { valueType = AggregateBool,
            loc = expressionLoc left right,
            node = case operator of
              OpEq -> TypedEqual resolvedLeft resolvedRight
              OpNeq -> TypedNotEqual resolvedLeft resolvedRight
              OpLt -> TypedCompare OpLt resolvedLeft resolvedRight
              OpLe -> TypedCompare OpLe resolvedLeft resolvedRight
              OpGt -> TypedCompare OpGt resolvedLeft resolvedRight
              OpGe -> TypedCompare OpGe resolvedLeft resolvedRight
          }

    resolveArithmetic loc constructor left right wanted = do
      pair <- case wanted of
        ExpectScalarType scalarType
          | scalarType `elem` [AggregateInteger, AggregateNatural] ->
              resolveBoth (resolve left wanted) (resolve right wanted)
        _ -> resolvePair left right
      let (resolvedLeft, resolvedRight) = pair
      requireSameType resolvedLeft resolvedRight
      evidence <- arithmeticEvidence loc ((.valueType) resolvedLeft)
      pure
        TypedScalarExpr
          { valueType = (.valueType) resolvedLeft,
            loc = loc,
            node = constructor evidence resolvedLeft resolvedRight
          }

    resolvePair left right
      | contextualLiteral left && not (contextualLiteral right) = do
          resolvedRight <- resolve right InferScalarType
          resolvedLeft <- resolve left (ExpectScalarType ((.valueType) resolvedRight))
          pure (resolvedLeft, resolvedRight)
      | contextualLiteral right && not (contextualLiteral left) = do
          resolvedLeft <- resolve left InferScalarType
          resolvedRight <- resolve right (ExpectScalarType ((.valueType) resolvedLeft))
          pure (resolvedLeft, resolvedRight)
      | otherwise = case (resolve left InferScalarType, resolve right InferScalarType) of
          (Right resolvedLeft, Right resolvedRight) -> Right (resolvedLeft, resolvedRight)
          (Left _, Right resolvedRight) -> do
            resolvedLeft <- resolve left (ExpectScalarType ((.valueType) resolvedRight))
            pure (resolvedLeft, resolvedRight)
          (Right resolvedLeft, Left _) -> do
            resolvedRight <- resolve right (ExpectScalarType ((.valueType) resolvedLeft))
            pure (resolvedLeft, resolvedRight)
          (Left leftErrors, Left rightErrors) -> Left (leftErrors <> rightErrors)

    resolveBoth left right = case (left, right) of
      (Right resolvedLeft, Right resolvedRight) -> Right (resolvedLeft, resolvedRight)
      (Left leftErrors, Left rightErrors) -> Left (leftErrors <> rightErrors)
      (Left errors, _) -> Left errors
      (_, Left errors) -> Left errors

    requireSameType left right
      | (.valueType) left == (.valueType) right = Right ()
      | otherwise =
          failure
            ((.loc) right)
            (nominalMismatchCode ((.valueType) left) ((.valueType) right))
            ( "expression operands have different scalar types '"
                <> aggregateCanonicalName ((.valueType) left)
                <> "' and '"
                <> aggregateCanonicalName ((.valueType) right)
                <> "'; numeric coercion is not supported"
            )

    requireComparisonCapability operator operand =
      let useSite = case operator of
            OpEq -> EqualityGuardUse
            OpNeq -> EqualityGuardUse
            OpLt -> OrderingGuardUse
            OpLe -> OrderingGuardUse
            OpGt -> OrderingGuardUse
            OpGe -> OrderingGuardUse
       in case aggregateCapability useSite ((.valueType) operand) of
            SolverVisible -> Right ()
            OpaqueOnly -> unsupported useSite
            Unsupported -> unsupported useSite
      where
        unsupported useSite =
          failure
            ((.loc) operand)
            (case (.valueType) operand of AggregateNominal {} -> ScalarNominalOperatorUnsupported; _ -> ScalarOperatorUnsupported)
            ( renderUseSite useSite
                <> " is unsupported for scalar type '"
                <> aggregateCanonicalName ((.valueType) operand)
                <> "'"
            )

    checkExpected InferScalarType resolved = Right resolved
    checkExpected (ExpectScalarType wanted) resolved
      | wanted == (.valueType) resolved = Right resolved
      | wanted == AggregateBool =
          failure
            ((.loc) resolved)
            ScalarBooleanOperandRequired
            ("Boolean expression requires Bool, found '" <> aggregateCanonicalName ((.valueType) resolved) <> "'")
      | otherwise =
          failure
            ((.loc) resolved)
            (nominalMismatchCode wanted ((.valueType) resolved))
            ( "expected scalar type '"
                <> aggregateCanonicalName wanted
                <> "', found '"
                <> aggregateCanonicalName ((.valueType) resolved)
                <> "'"
            )

resolveGuardExpr :: ExpressionEnvironment -> Expr -> Either (NonEmpty ExpressionDiagnostic) TypedScalarExpr
resolveGuardExpr environment expression =
  case resolveScalarExpr environment (ExpectScalarType AggregateBool) expression of
    Left diagnostics
      | all ((== ScalarBooleanOperandRequired) . (.code)) (NE.toList diagnostics) ->
          Left
            ( fmap
                ( \diagnostic ->
                    replaceExpressionDiagnostic
                      ScalarGuardBoolRequired
                      ("aggregate guard must resolve to Bool; " <> diagnostic.message)
                      diagnostic
                )
                diagnostics
            )
    other -> other

resolveWriteExpr :: ExpressionEnvironment -> Name -> Expr -> Either (NonEmpty ExpressionDiagnostic) TypedScalarExpr
resolveWriteExpr environment registerName expression =
  case find ((== registerName) . (.name)) ((.regs) ((.aggregate) environment)) of
    Nothing ->
      failure
        (exprLoc expression)
        ScalarWriteTargetUnknown
        ("write target '" <> registerName <> "' is not an aggregate register")
    Just register -> case resolveAggregateType ((.symbols) environment) ((.loc) register) RegisterUse ((.valueType) register) of
      Left _ -> Right unresolvedSentinel
      Right expected -> case expression of
        EWriteMapped loc child -> case expected of
          AggregateMapped key -> case mappedLiftFor key of
            Nothing -> failure loc ScalarMappedLiftUnsupported "mapped target must declare a write-lift"
            Just lift -> do
              input <- resolveScalarExpr environment (ExpectScalarType (liftSourceType lift.source)) child
              validateLiftChild input
              Right (TypedScalarExpr expected loc (TypedMappedLift (unMappedKey key) lift input))
          _ -> failure loc ScalarMappedLiftUnsupported "mapped construction requires a mapped target"
        EWriteAs loc typeName child -> resolveWrapperAs environment registerName expected loc typeName child
        EWriteInitial loc
          | shadowed -> failure loc ScalarWriteInitialShadowed "bare initial shadows an existing root; use reg.initial or cmd.initial explicitly"
          | otherwise -> case expected of
              AggregateMapped _ -> case resolveRegisterInitial ((.symbols) environment) loc expected (RegInitBare "initial") of
                Right (InitialMapped key value) -> Right (TypedScalarExpr expected loc (TypedMappedInitial (unMappedKey key) value))
                _ -> failure loc ScalarWriteInitialUnsupported "mapped target must declare an initial symbol"
              _ -> failure loc ScalarWriteInitialUnsupported "initial writes require a mapped target; direct and nominal targets are unsupported"
        _ | Just wrapper <- naturalWrapperWrite environment registerName expression -> resolveWrapperWrite environment registerName expected wrapper expression
        _ -> resolveOrdinary expected
        where
          mappedLiftFor key = do
            graph <- environment.typeGraph
            declaration <- Map.lookup key graph.declarations
            case declaration of
              ResolvedStructural value _ -> value.writeLift
              ResolvedOpaque value -> value.writeLift
          shadowed =
            any ((== "initial") . (.name)) ((.regs) ((.aggregate) environment))
              || any
                ((== "initial") . (.name))
                [field | command <- (.commands) ((.aggregate) environment), (.name) command == (.command) ((.transition) environment), field <- (.fields) command]
          resolveOrdinary expected = case resolveScalarExpr environment (ExpectScalarType expected) expression of
            Left diagnostics -> Left (fmap writeDiagnostic diagnostics)
            Right resolved
              | predicateValued resolved ->
                  failure
                    ((.loc) resolved)
                    ScalarOperatorUnsupported
                    "comparison and Boolean operators are guard predicates and cannot be written as scalar terms"
              | otherwise -> resolved <$ validateWriteTerm resolved
          writeDiagnostic diagnostic
            | (.code) diagnostic `elem` [ScalarOperandTypeMismatch, ScalarNominalTypeMismatch] =
                replaceExpressionDiagnostic
                  ScalarWriteTypeMismatch
                  ( "write to register '"
                      <> registerName
                      <> "' has the wrong scalar type; "
                      <> diagnostic.message
                  )
                  diagnostic
            | otherwise = diagnostic
  where
    -- The aggregate type validator reports the primary type error first. This
    -- value is never scaffolded because any error prevents generation.
    unresolvedSentinel = TypedScalarExpr AggregateBool noLoc (TypedLiteral (ScalarBoolValue False))

-- | Whether checked wrapper arithmetic decides a write, so that its meaning
-- needs the resolved declarations and not only its source text.
usesNaturalWrapper :: ExpressionEnvironment -> Name -> Expr -> Bool
usesNaturalWrapper environment registerName expression = case expression of
  EWriteAs {} -> True
  _ -> isJust (naturalWrapperWrite environment registerName expression)

-- | The wrapper whose checked arithmetic decides a write, when the target
-- register's declaration opted in and the write is arithmetic. Every other
-- write keeps the ordinary scalar path and its diagnostics.
naturalWrapperWrite :: ExpressionEnvironment -> Name -> Expr -> Maybe NaturalWrapper
naturalWrapperWrite environment registerName expression = case expression of
  EAdd {} -> targetWrapper
  ESubtract {} -> targetWrapper
  -- Resolved here only to name the operator in the refusal.
  EMultiply {} -> targetWrapper
  _ -> Nothing
  where
    targetWrapper = do
      register <- find ((== registerName) . (.name)) environment.aggregate.regs
      case resolveAggregateType environment.symbols register.loc RegisterUse register.valueType of
        Right (AggregateMapped key) -> naturalWrapperFor environment key
        _ -> Nothing

naturalWrapperFor :: ExpressionEnvironment -> MappedKey -> Maybe NaturalWrapper
naturalWrapperFor environment key = do
  graph <- environment.typeGraph
  Map.lookup key graph.declarations >>= \case
    ResolvedStructural declaration _ -> do
      claim <- declaration.naturalArithmetic
      pure
        NaturalWrapper
          { key,
            canonical = declaration.canonical,
            binding = declaration.binding,
            bindingVersion = declaration.bindingVersion,
            witness = claim.witness
          }
    ResolvedOpaque {} -> Nothing

-- | Resolve arithmetic on one wrapper type. Every root must have exactly the
-- target's declared type, and a literal takes its type from the wrapper beside
-- it, so at least one root is required. This path is separate from
-- 'arithmeticEvidence' on purpose: opting in grants no arithmetic to guards,
-- outcomes or lift inputs.
resolveWrapperWrite :: ExpressionEnvironment -> Name -> ResolvedAggregateType -> NaturalWrapper -> Expr -> Either (NonEmpty ExpressionDiagnostic) TypedScalarExpr
resolveWrapperWrite environment registerName expected wrapper expression = do
  resolved <- operand expression
  if hasRoot resolved
    then pure resolved
    else mismatch (exprLoc expression) ("arithmetic on '" <> typeName <> "' needs at least one register or command field of that type")
  where
    typeName = unMappedKey wrapper.key
    operand syntax = case syntax of
      EAdd loc left right -> operation loc TypedWrapperAdd left right
      ESubtract loc left right -> operation loc TypedWrapperSubtract left right
      EMultiply loc _ _ -> failure loc ScalarOperatorUnsupported ("multiplication is unsupported for wrapper type '" <> typeName <> "'")
      ELiteral loc (LiteralIntegral value)
        | value >= 0 -> pure (TypedScalarExpr expected loc (TypedWrapperLiteral wrapper (fromInteger value)))
        | otherwise -> failure loc ScalarLiteralInvalid ("a literal of type '" <> typeName <> "' must be non-negative")
      EPath loc root path -> do
        resolved <- resolvePath environment loc root path
        validateWriteTerm resolved
        if resolved.valueType == expected
          then pure resolved
          else wrongType loc resolved.valueType
      _ -> do
        resolved <- either (Left . fmap asWriteMismatch) Right (resolveScalarExpr environment (ExpectScalarType expected) syntax)
        wrongType resolved.loc resolved.valueType
    operation loc node left right = do
      (resolvedLeft, resolvedRight) <- both (operand left) (operand right)
      pure (TypedScalarExpr expected loc (node wrapper resolvedLeft resolvedRight))
    both left right = case (left, right) of
      (Right resolvedLeft, Right resolvedRight) -> Right (resolvedLeft, resolvedRight)
      (Left leftErrors, Left rightErrors) -> Left (leftErrors <> rightErrors)
      (Left errors, _) -> Left errors
      (_, Left errors) -> Left errors
    hasRoot resolved = case resolved.node of
      TypedRoot {} -> True
      TypedWrapperAdd _ left right -> hasRoot left || hasRoot right
      TypedWrapperSubtract _ left right -> hasRoot left || hasRoot right
      _ -> False
    wrongType loc actual =
      mismatch loc ("operand has type '" <> aggregateCanonicalName actual <> "', but arithmetic here requires '" <> typeName <> "'; wrapper types are never converted implicitly")
    mismatch loc detail = failure loc ScalarWriteTypeMismatch ("write to register '" <> registerName <> "' has the wrong scalar type; " <> detail)
    asWriteMismatch diagnostic
      | diagnostic.code `elem` [ScalarOperandTypeMismatch, ScalarNominalTypeMismatch] =
          replaceExpressionDiagnostic ScalarWriteTypeMismatch ("write to register '" <> registerName <> "' has the wrong scalar type; " <> diagnostic.message) diagnostic
      | otherwise = diagnostic

-- | Resolve @as Type(left - right)@. The operands fix their own type first,
-- without looking at the result; then the named type must be the register's.
resolveWrapperAs :: ExpressionEnvironment -> Name -> ResolvedAggregateType -> Loc -> Name -> Expr -> Either (NonEmpty ExpressionDiagnostic) TypedScalarExpr
resolveWrapperAs environment registerName expected loc typeName child = case child of
  ESubtract _ left@EPath {} right@EPath {} -> do
    resolvedLeft <- root left
    resolvedRight <- root right
    operand <- case resolvedLeft.valueType of
      AggregateMapped key | Just wrapper <- naturalWrapperFor environment key -> pure wrapper
      actual -> failure resolvedLeft.loc ScalarOperandTypeMismatch ("operand type '" <> aggregateCanonicalName actual <> "' does not declare natural-arithmetic")
    if resolvedRight.valueType == resolvedLeft.valueType
      then pure ()
      else failure resolvedRight.loc ScalarOperandTypeMismatch ("both operands of as " <> typeName <> "(...) must have type '" <> unMappedKey operand.key <> "', found '" <> aggregateCanonicalName resolvedRight.valueType <> "'")
    result <- case naturalWrapperFor environment (MappedKey typeName) of
      Just wrapper -> pure wrapper
      Nothing -> mismatch ("'" <> typeName <> "' is not a mapped type that declares natural-arithmetic")
    if expected == AggregateMapped result.key
      then pure (TypedScalarExpr expected loc (TypedWrapperAs result operand resolvedLeft resolvedRight))
      else mismatch ("the write names '" <> typeName <> "' but the register has type '" <> aggregateCanonicalName expected <> "'")
  _ -> failure loc ScalarOperatorUnsupported "as Type(...) takes exactly one difference of two register or command fields"
  where
    root syntax = case syntax of
      EPath pathLoc provenance path -> do
        resolved <- resolvePath environment pathLoc provenance path
        resolved <$ validateWriteTerm resolved
      _ -> failure (exprLoc syntax) ScalarOperatorUnsupported "as Type(...) operands must be register or command fields"
    mismatch :: Text -> Either (NonEmpty ExpressionDiagnostic) value
    mismatch detail = failure loc ScalarWriteTypeMismatch ("write to register '" <> registerName <> "' has the wrong scalar type; " <> detail)

liftSourceType :: LiftSource -> ResolvedAggregateType
liftSourceType = \case
  LiftText -> AggregateText
  LiftInt -> AggregateInt
  LiftInteger -> AggregateInteger
  LiftBool -> AggregateBool
  LiftNatural -> AggregateNatural
  LiftTime -> AggregateTime

validateLiftChild :: TypedScalarExpr -> Either (NonEmpty ExpressionDiagnostic) ()
validateLiftChild expression = case expression.node of
  TypedProject {} -> failure expression.loc ScalarMappedLiftProjectionUnsupported "write-lift inputs cannot contain mapped or nominal projections; use a direct scalar command or register root"
  TypedLiteral {} -> pure ()
  TypedRoot {} -> pure ()
  TypedAdd _ left right -> recurse left right
  TypedSubtract _ left right -> recurse left right
  TypedMultiply _ left right -> recurse left right
  TypedEqual {} -> predicate
  TypedNotEqual {} -> predicate
  TypedCompare {} -> predicate
  TypedAnd {} -> predicate
  TypedOr {} -> predicate
  TypedMappedInitial {} -> predicate
  TypedMappedLift {} -> predicate
  TypedWrapperLiteral {} -> predicate
  TypedWrapperAdd {} -> predicate
  TypedWrapperSubtract {} -> predicate
  TypedWrapperAs {} -> predicate
  where
    recurse left right = validateLiftChild left >> validateLiftChild right
    predicate = failure expression.loc ScalarOperatorUnsupported "comparison and Boolean operators are guard predicates and cannot be written as scalar terms"

-- | Keiki admits field projections in guards only: its default validation
-- reports @ProjectionOutsideGuard@ for a projection in an edge update, so the
-- generated aggregate would be refused after scaffolding (BUG-16). Refuse the
-- source here, at the projection, including one hidden under arithmetic.
validateWriteTerm :: TypedScalarExpr -> Either (NonEmpty ExpressionDiagnostic) ()
validateWriteTerm expression = case expression.node of
  TypedProject {} ->
    failure
      expression.loc
      ScalarWriteProjectionUnsupported
      "write expressions cannot read a projected field; projections are supported only in guards. Write from a direct scalar command field or register instead"
  TypedAdd _ left right -> validateWriteTerm left >> validateWriteTerm right
  TypedSubtract _ left right -> validateWriteTerm left >> validateWriteTerm right
  TypedMultiply _ left right -> validateWriteTerm left >> validateWriteTerm right
  _ -> pure ()

replaceExpressionDiagnostic :: ExpressionDiagnosticCode -> Text -> ExpressionDiagnostic -> ExpressionDiagnostic
replaceExpressionDiagnostic code message diagnostic =
  ExpressionDiagnostic
    { loc = diagnostic.loc,
      code,
      message
    }

resolvePath :: ExpressionEnvironment -> Loc -> ExprRoot -> [Name] -> Either (NonEmpty ExpressionDiagnostic) TypedScalarExpr
resolvePath environment loc root path = case path of
  [] -> failure loc ScalarRootUnknown "scalar path is empty"
  rootName : fields -> do
    provenance <- resolveRoot environment loc root rootName
    case fields of
      [] -> pure (rootExpr loc provenance)
      _ -> resolveProjectionPath environment loc provenance fields

resolveRoot :: ExpressionEnvironment -> Loc -> ExprRoot -> Name -> Either (NonEmpty ExpressionDiagnostic) ScalarRootProvenance
resolveRoot environment loc root name = case root of
  RegisterRoot -> maybe unknown (Right . registerRoot) register
  CommandRoot -> maybe unknown (Right . commandRoot) commandField
  UnqualifiedRoot -> case (register, commandField) of
    (Just _, Just _) ->
      failure
        loc
        ScalarRootAmbiguous
        ("unqualified scalar root '" <> name <> "' matches both a register and command field; use reg." <> name <> " or cmd." <> name)
    (Just value, Nothing) -> Right (registerRoot value)
    (Nothing, Just value) -> Right (commandRoot value)
    (Nothing, Nothing) -> unknown
  where
    aggregate = (.aggregate) environment
    transition = (.transition) environment
    symbols = (.symbols) environment
    register = find ((== name) . (.name)) ((.regs) aggregate)
    commandField = do
      matchedCommand <- find ((== (.command) transition) . (.name)) ((.commands) aggregate)
      find ((== name) . (.name)) ((.fields) matchedCommand)
    registerRoot value =
      ScalarRegisterRoot name (resolvedOrUnknown (resolveAggregateType symbols ((.loc) value) RegisterUse ((.valueType) value)))
    commandRoot value =
      ScalarCommandRoot name (resolvedOrUnknown (inferAggregateFieldType symbols aggregate CommandFieldUse value))
    resolvedOrUnknown = either (const (AggregateMapped (MappedKey "<invalid>"))) id
    unknown =
      failure
        loc
        ScalarRootUnknown
        ( "scalar root '"
            <> name
            <> "' resolves to no register or field of command '"
            <> (.command) transition
            <> "'; qualify enum values as Type.Constructor"
        )

resolveProjectionPath :: ExpressionEnvironment -> Loc -> ScalarRootProvenance -> [Name] -> Either (NonEmpty ExpressionDiagnostic) TypedScalarExpr
resolveProjectionPath environment loc provenance fields = do
  owner <- case rootType provenance of
    AggregateMapped key -> Right key
    other ->
      failure
        loc
        ScalarPathInvalid
        ("cannot project fields through scalar type '" <> aggregateCanonicalName other <> "'")
  graph <- maybe (failure loc ScalarPathUnsupported "mapped structural graph is unavailable") Right ((.typeGraph) environment)
  (resolvedType, terminalNominal, wireKeys) <- walk graph owner fields
  if scalarLeaf resolvedType
    then
      pure
        TypedScalarExpr
          { valueType = resolvedType,
            loc = loc,
            node =
              TypedProject
                provenance
                ResolvedScalarProjection
                  { owner = owner,
                    pointer = T.concat ["/" <> escapePointer key | key <- wireKeys],
                    fields = fields,
                    terminalNominal = terminalNominal
                  }
          }
    else
      failure
        loc
        ScalarPathUnsupported
        ("path ends at unsupported non-scalar type '" <> aggregateCanonicalName resolvedType <> "'")
  where
    walk graph ownerKey remaining = case Map.lookup ownerKey ((.declarations) graph) of
      Just (ResolvedStructural _ (RRecord _ _ recordFields)) -> selectField graph recordFields remaining
      Just ResolvedStructural {} -> failure loc ScalarPathUnsupported "scalar paths may cross required structural records only"
      Just ResolvedOpaque {} -> failure loc ScalarPathUnsupported "scalar paths cannot cross an opaque mapped declaration"
      Nothing -> failure loc ScalarPathInvalid ("unknown mapped path owner '" <> unMappedKey ownerKey <> "'")

    selectField _ _ [] = failure loc ScalarPathInvalid "scalar path is empty"
    selectField graph recordFields (name : rest) = case find ((== name) . (.haskell)) recordFields of
      Nothing -> failure loc ScalarPathInvalid ("required structural field '" <> name <> "' does not exist")
      Just field
        | (.presence) field /= PRequired -> failure loc ScalarPathUnsupported ("field '" <> name <> "' is optional; scalar paths must be total")
        | null rest -> do
            (leafType, nominal) <- resolvedLeaf ((.valueType) field)
            pure (leafType, nominal, [(.key) field])
        | RRef nextOwner <- (.valueType) field -> do
            (leafType, nominal, keys) <- walk graph nextOwner rest
            pure (leafType, nominal, (.key) field : keys)
        | otherwise -> failure loc ScalarPathUnsupported ("field '" <> name <> "' is not a required structural record")

    resolvedLeaf = \case
      RText -> Right (AggregateText, Nothing)
      RInt -> Right (AggregateInt, Nothing)
      RInteger -> Right (AggregateInteger, Nothing)
      RBool -> Right (AggregateBool, Nothing)
      RNatural -> Right (AggregateNatural, Nothing)
      RTime -> Right (AggregateTime, Nothing)
      RDay -> unsupported "Day"
      RTextSet -> unsupported "Set Text"
      RJson -> unsupported "Json"
      ROptional {} -> unsupported "Optional"
      RList {} -> unsupported "List"
      RMap {} -> unsupported "Map"
      RKeyedMap {} -> unsupported "Map"
      RRef key -> Right (AggregateMapped key, Nothing)
      RNominal leaf -> case lookupAggregateNominal ((.name) leaf) ((.symbols) environment) of
        Just nominal -> Right (AggregateNominal nominal, Just leaf)
        Nothing -> failure loc ScalarPathInvalid ("nominal leaf '" <> (.name) leaf <> "' has no checked aggregate nominal declaration")
    unsupported name = failure loc ScalarPathUnsupported (name <> " is not a supported scalar path leaf")

resolveLiteral :: ExpressionEnvironment -> Loc -> ExpectedScalarType -> ScalarLiteral -> Either (NonEmpty ExpressionDiagnostic) TypedScalarExpr
resolveLiteral environment loc expected literal = case literal of
  LiteralBool value -> pure (literalExpr loc AggregateBool (ScalarBoolValue value))
  LiteralText value -> case expected of
    ExpectScalarType AggregateTime -> case iso8601ParseM (T.unpack value) of
      Just parsed -> pure (literalExpr loc AggregateTime (ScalarTimeValue parsed))
      Nothing -> invalid "Time literal must be a valid ISO-8601 UTC timestamp"
    ExpectScalarType AggregateText -> pure (literalExpr loc AggregateText (ScalarTextValue value))
    InferScalarType -> pure (literalExpr loc AggregateText (ScalarTextValue value))
    ExpectScalarType other -> mismatch other "quoted Text/Time"
  LiteralIntegral value -> case expected of
    ExpectScalarType AggregateInt
      | value >= fromIntegral (minBound :: Int) && value <= fromIntegral (maxBound :: Int) ->
          pure (literalExpr loc AggregateInt (ScalarIntValue (fromInteger value)))
      | otherwise -> invalid "Int literal is outside the Haskell Int range"
    ExpectScalarType AggregateInteger -> pure (literalExpr loc AggregateInteger (ScalarIntegerValue value))
    ExpectScalarType AggregateNatural
      | value >= 0 -> pure (literalExpr loc AggregateNatural (ScalarNaturalValue value))
      | otherwise -> invalid "Natural literal must be non-negative"
    InferScalarType -> failure loc ScalarLiteralNeedsType "integral literal needs an expected Int, Integer, or Natural type"
    ExpectScalarType other -> mismatch other "integral"
  LiteralQualified typeName constructor -> resolveEnumLiteral environment loc expected typeName constructor
  LiteralId typeName value -> resolveIdLiteral environment loc expected typeName value
  where
    invalid :: Text -> Either (NonEmpty ExpressionDiagnostic) a
    invalid message = failure loc ScalarLiteralInvalid message
    mismatch other syntax =
      failure
        loc
        (case other of AggregateNominal {} -> ScalarNominalTypeMismatch; _ -> ScalarOperandTypeMismatch)
        (syntax <> " literal cannot inhabit scalar type '" <> aggregateCanonicalName other <> "'")

resolveEnumLiteral :: ExpressionEnvironment -> Loc -> ExpectedScalarType -> Name -> Name -> Either (NonEmpty ExpressionDiagnostic) TypedScalarExpr
resolveEnumLiteral environment loc expected typeName constructor = do
  resolved <- case resolveAggregateType environment.symbols loc WholeValueWriteUse (TRef typeName) of
    Right value -> Right value
    Left _ -> invalid ("unknown enum literal type '" <> typeName <> "'")
  constructors <- case resolved of
    AggregateStructuralEnum evidence -> Right (map fst (NE.toList evidence.constructors))
    AggregateNominal nominal -> case nominal.representation of
      EnumRepresentation entries -> Right (map fst (NE.toList entries))
      _ -> invalid ("unknown enum literal type '" <> typeName <> "'")
    _ -> invalid ("unknown enum literal type '" <> typeName <> "'")
  if constructor `elem` constructors
    then pure ()
    else invalid ("enum '" <> typeName <> "' has no constructor '" <> constructor <> "'")
  case expected of
    InferScalarType -> pure ()
    ExpectScalarType wanted
      | wanted == resolved -> pure ()
      | otherwise -> failure loc (nominalMismatchCode resolved wanted) ("enum literal has type '" <> aggregateCanonicalName resolved <> "', expected '" <> aggregateCanonicalName wanted <> "'")
  pure (literalExpr loc resolved (ScalarEnumValue typeName constructor))
  where
    invalid :: Text -> Either (NonEmpty ExpressionDiagnostic) a
    invalid message = failure loc ScalarLiteralInvalid message

resolveIdLiteral :: ExpressionEnvironment -> Loc -> ExpectedScalarType -> Name -> Text -> Either (NonEmpty ExpressionDiagnostic) TypedScalarExpr
resolveIdLiteral environment loc expected typeName value = case find ((== typeName) . (.name)) ((.ids) ((.spec) environment)) of
  Nothing -> failure loc ScalarLiteralInvalid ("unknown ID literal type '" <> typeName <> "'")
  Just declaration -> case TypeID.parseText value of
    Left parseError -> failure loc ScalarLiteralInvalid ("invalid " <> typeName <> " literal: " <> T.pack (show parseError))
    Right parsed
      | TypeID.getPrefix parsed /= (.prefix) declaration ->
          failure loc ScalarLiteralInvalid ("ID literal prefix must be '" <> (.prefix) declaration <> "'")
      | otherwise -> do
          resolved <- case resolveAggregateType ((.symbols) environment) loc WholeValueWriteUse (TRef typeName) of
            Left _ -> failure loc ScalarLiteralInvalid ("ID type '" <> typeName <> "' is not available at this aggregate use")
            Right valueType -> Right valueType
          case expected of
            InferScalarType -> pure ()
            ExpectScalarType wanted
              | wanted == resolved -> pure ()
              | otherwise -> failure loc (nominalMismatchCode resolved wanted) ("ID literal has type '" <> aggregateCanonicalName resolved <> "', expected '" <> aggregateCanonicalName wanted <> "'")
          pure (literalExpr loc resolved (ScalarIdValue typeName value))

nominalMismatchCode :: ResolvedAggregateType -> ResolvedAggregateType -> ExpressionDiagnosticCode
nominalMismatchCode left right = case (left, right) of
  (AggregateNominal {}, _) -> ScalarNominalTypeMismatch
  (_, AggregateNominal {}) -> ScalarNominalTypeMismatch
  _ -> ScalarOperandTypeMismatch

arithmeticEvidence :: Loc -> ResolvedAggregateType -> Either (NonEmpty ExpressionDiagnostic) ArithmeticEvidence
arithmeticEvidence _ AggregateInteger = Right ExactIntegerArithmetic
arithmeticEvidence _ AggregateNatural = Right TotalNaturalArithmetic
arithmeticEvidence loc scalarType =
  failure
    loc
    ScalarOperatorUnsupported
    ( "arithmetic is unsupported for scalar type '"
        <> aggregateCanonicalName scalarType
        <> "'; only exact Integer and total Natural arithmetic are admitted"
    )

rootType :: ScalarRootProvenance -> ResolvedAggregateType
rootType (ScalarRegisterRoot _ scalarType) = scalarType
rootType (ScalarCommandRoot _ scalarType) = scalarType

rootExpr :: Loc -> ScalarRootProvenance -> TypedScalarExpr
rootExpr loc provenance = TypedScalarExpr (rootType provenance) loc (TypedRoot provenance)

literalExpr :: Loc -> ResolvedAggregateType -> ScalarValue -> TypedScalarExpr
literalExpr loc scalarType value = TypedScalarExpr scalarType loc (TypedLiteral value)

scalarLeaf :: ResolvedAggregateType -> Bool
scalarLeaf = \case
  AggregateText -> True
  AggregateInt -> True
  AggregateInteger -> True
  AggregateBool -> True
  AggregateTime -> True
  AggregateNatural -> True
  AggregateNominal {} -> True
  AggregateVertex {} -> False
  AggregateMapped {} -> False

predicateValued :: TypedScalarExpr -> Bool
predicateValued expression = case (.node) expression of
  TypedMappedInitial {} -> False
  TypedMappedLift {} -> False
  TypedWrapperLiteral {} -> False
  TypedWrapperAdd {} -> False
  TypedWrapperSubtract {} -> False
  TypedWrapperAs {} -> False
  TypedEqual {} -> True
  TypedNotEqual {} -> True
  TypedCompare {} -> True
  TypedAnd {} -> True
  TypedOr {} -> True
  TypedLiteral {} -> False
  TypedRoot {} -> False
  TypedProject {} -> False
  TypedAdd {} -> False
  TypedSubtract {} -> False
  TypedMultiply {} -> False

contextualLiteral :: Expr -> Bool
contextualLiteral = \case
  ELiteral _ LiteralIntegral {} -> True
  ELiteral _ LiteralText {} -> True
  _ -> False

expressionLoc :: Expr -> Expr -> Loc
expressionLoc left right = case exprLoc left of
  Loc 0 -> exprLoc right
  loc -> loc

escapePointer :: Text -> Text
escapePointer = T.replace "/" "~1" . T.replace "~" "~0"

renderUseSite :: AggregateUseSite -> Text
renderUseSite = \case
  EqualityGuardUse -> "equality"
  OrderingGuardUse -> "ordering"
  CommandFieldUse -> "command field"
  EventFieldUse -> "event field"
  RegisterUse -> "register"
  WholeValueWriteUse -> "whole-value write"
  CodecUse -> "JSON codec"
  SnapshotUse -> "snapshot"
  HarnessSampleUse -> "harness sample"
  HaskellLoweringUse -> "Haskell lowering"

failure :: Loc -> ExpressionDiagnosticCode -> Text -> Either (NonEmpty ExpressionDiagnostic) a
failure loc diagnosticCode diagnosticMessage =
  Left
    ( ExpressionDiagnostic
        { loc = loc,
          code = diagnosticCode,
          message = diagnosticMessage
        }
        :| []
    )
