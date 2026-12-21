-- | Typed scalar expression syntax.
module Keiro.Dsl.Parser.Expression
  ( pExpr,
    pWriteExpr,
  )
where

import Control.Monad.Combinators.Expr (Operator (..), makeExprParser)
import Data.Char (isUpper)
import Data.Text qualified as T
import Keiro.Dsl.Frontend.Internal (FrontendContext)
import Keiro.Dsl.Grammar
import Keiro.Dsl.LanguageVersion
import Keiro.Dsl.Parser.Core
import Text.Megaparsec
import Text.Megaparsec.Char (upperChar)

-- Expr sublanguage
--------------------------------------------------------------------------------

-- Construction is contextual only at a complete write RHS. Continuations retain
-- their ordinary expression meaning, including an unqualified initial root.
pWriteExpr :: FrontendContext -> P Expr
pWriteExpr context = mappedWrite <|> typedWrite <|> initialWrite
  where
    -- @as@ stays an ordinary name: only a complete @as Type(@ is the marker.
    typedWrite = do
      loc <- getLoc
      marker <- withOwnedSpan (try (keyword "as" <* lookAhead (typeName *> symbol "(")))
      requireLanguageFeatureAt context NaturalWrapperSyntax (spanOf marker)
      EWriteAs loc <$> typeName <*> parens (pExpr context)
    typeName = lookAhead upperChar *> ident
    mappedWrite = do
      loc <- getLoc
      marker <- withOwnedSpan (try (keyword "mapped" <* lookAhead (symbol "(")))
      requireLanguageFeatureAt context MappedRegisterConstructionSyntax (spanOf marker)
      EWriteMapped loc <$> parens (pExpr context)
    initialWrite = do
      expression <- pExpr context
      pure $ case expression of
        EPath loc UnqualifiedRoot ["initial"] -> EWriteInitial loc
        _ -> expression

pExpr :: FrontendContext -> P Expr
pExpr context = makeExprParser (pScalarTerm context) scalarOperatorTable

pScalarTerm :: FrontendContext -> P Expr
pScalarTerm context =
  choice
    [ parens (pExpr context),
      collectionTermUnsupported,
      try pIdLiteral,
      do
        loc <- getLoc
        ELiteral loc . LiteralBool <$> (True <$ keyword "true" <|> False <$ keyword "false"),
      do
        loc <- getLoc
        ELiteral loc . LiteralText <$> stringLit,
      try $ do
        loc <- getLoc
        ELiteral loc . LiteralIntegral <$> integerLiteral,
      pScalarPath
    ]

pIdLiteral :: P Expr
pIdLiteral = do
  loc <- getLoc
  constructor <- ident
  value <- parens stringLit
  pure (ELiteral loc (LiteralId constructor value))

pScalarPath :: P Expr
pScalarPath = do
  loc <- getLoc
  firstName <- ident
  rest <- many (symbol "." *> ident)
  pure $ case (firstName, rest) of
    ("reg", name : path) -> EPath loc RegisterRoot (name : path)
    ("cmd", name : path) -> EPath loc CommandRoot (name : path)
    (_, [constructor]) | startsUpper firstName -> ELiteral loc (LiteralQualified firstName constructor)
    _ -> EPath loc UnqualifiedRoot (firstName : rest)
  where
    startsUpper value = maybe False (isUpper . fst) (T.uncons value)

collectionTermUnsupported :: P Expr
collectionTermUnsupported = do
  offset <- getOffset
  choice
    [ () <$ symbol "[",
      () <$ symbol "{",
      () <$ keyword "keys",
      () <$ keyword "values",
      () <$ keyword "any",
      () <$ keyword "all"
    ]
  failAt offset collectionExpressionMessage

collectionExpressionMessage :: String
collectionExpressionMessage = "CollectionExpressionUnsupported: collection expressions are reserved for plan 166"

scalarOperatorTable :: [[Operator P Expr]]
scalarOperatorTable =
  [ [InfixL (op "*" *> located EMultiply)],
    [ InfixL (op "+" *> located EAdd),
      InfixL (op "-" *> located ESubtract),
      InfixL scalarArithmeticUnsupported
    ],
    [ InfixN (ECmp OpLe <$ op "<="),
      InfixN (ECmp OpGe <$ op ">="),
      InfixN (ECmp OpEq <$ op "=="),
      InfixN (ECmp OpNeq <$ op "!="),
      InfixN (ECmp OpLt <$ op "<"),
      InfixN (ECmp OpGt <$ op ">"),
      InfixN collectionOperatorUnsupported
    ],
    [InfixL (EAnd <$ op "&&")],
    [InfixL (EOr <$ op "||")]
  ]
  where
    op value = symbol value
    located constructor = do
      loc <- getLoc
      pure (constructor loc)
    scalarArithmeticUnsupported = do
      offset <- getOffset
      operator <- lexeme (oneOf ['/', '%'])
      failAt offset ("aggregate arithmetic operator '" <> [operator] <> "' is unsupported")
    collectionOperatorUnsupported = do
      offset <- getOffset
      _ <- try (keyword "not" *> keyword "in") <|> keyword "in"
      failAt offset collectionExpressionMessage

--------------------------------------------------------------------------------
