-- | Read-model syntax.
module Keiro.Dsl.Parser.ReadModel
  ( pReadModel,
  )
where

import Keiro.Dsl.Frontend.Internal (FrontendContext)
import Keiro.Dsl.Grammar
import Keiro.Dsl.LanguageVersion (LanguageFeature (MappedConsumerSurfaceSyntax), SourceLanguageErrorCode (ReadModelGroupRequired))
import Keiro.Dsl.Parser.Core
import Keiro.Dsl.Parser.Mapped (pMappedTypeExpr)
import Text.Megaparsec

pReadModel :: FrontendContext -> P ReadModelNode
pReadModel context = do
  loc <- getLoc
  modelKeyword <- withOwnedSpan (keyword "readmodel")
  name <- ident
  _ <- symbol "{"
  (table, schema) <- option ("", "") $ try $ do
    _ <- symbol "table" *> symbol "="
    table <- stringLit
    _ <- symbol "schema" *> symbol "="
    schema <- stringLit
    pure (table, schema)
  _ <- symbol "columns"
  columns <- braces (many pColumn)
  queryTypes <- optionalLanguageFeature context MappedConsumerSurfaceSyntax "query" pQueryTypes
  _ <- symbol "version" *> symbol "="
  version <- boundedDecimal
  _ <- symbol "shape" *> symbol "="
  shape <- stringLit
  freshness <- pFreshness
  marker <- optional (lookAhead (keyword "group"))
  group <- case marker of
    Just () -> symbol "group" *> symbol "=" *> ident
    Nothing -> contextualFailureAt (spanOf modelKeyword) ReadModelGroupRequired
  observedTargets <- symbol "targets" *> symbol "=" *> brackets (many ident)
  backingTarget <- optional (symbol "backing" *> symbol "=" *> ident)
  _ <- symbol "}"
  pure
    ReadModelNode
      { name = name,
        table = table,
        schema = schema,
        columns = columns,
        version = version,
        shape = shape,
        freshness = freshness,
        supply = OwnerDerivedSupply,
        group = Just group,
        observedTargets = observedTargets,
        backingTarget = backingTarget,
        queryTypes,
        loc = loc
      }
  where
    pColumn =
      RmColumn
        <$> wireWord
        <*> ident
        <*> option False (True <$ keyword "required")
    pScope =
      choice
        [ RmEntireLog <$ keyword "entire-log",
          RmCategory <$> (keyword "category" *> stringLit)
        ]
    pFreshness = do
      rejectLegacyPolicyClause
      _ <- symbol "freshness" *> symbol "="
      freshness <-
        choice
          [ FreshnessImmediate <$ keyword "immediate",
            FreshnessWaitForHead <$> (keyword "wait-for-head" *> pScope)
          ]
      rejectLegacyPolicyClause
      pure freshness
    rejectLegacyPolicyClause = do
      startOffset <- getOffset
      legacyClause <-
        optional
          ( lookAhead
              ( choice
                  [ "consistency" <$ keyword "consistency",
                    "scope" <$ keyword "scope",
                    "feed" <$ keyword "feed",
                    "subscription" <$ keyword "subscription"
                  ]
              )
          )
      case legacyClause of
        Nothing -> pure ()
        Just clauseName ->
          failAt
            startOffset
            ( "Language 6 readmodel policy is `freshness = immediate | wait-for-head ...`; remove legacy `"
                <> clauseName
                <> "` and derive delivery/subscription from its projection-owner"
            )
    pQueryTypes = do
      inputLoc <- getLoc
      keyword "query"
      _ <- symbol "input" *> symbol "="
      input <- pMappedTypeExpr context
      resultLoc <- getLoc
      keyword "query"
      _ <- symbol "result" *> symbol "="
      result <- pMappedTypeExpr context
      pure ReadModelQueryTypes {input, result, inputLoc, resultLoc}
