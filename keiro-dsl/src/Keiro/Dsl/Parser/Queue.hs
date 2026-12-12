-- | Workqueue and pgmq-dispatch syntax.
module Keiro.Dsl.Parser.Queue
  ( pWorkqueue,
    pPgmqDispatch,
  )
where

import Keiro.Dsl.Frontend.Internal (FrontendContext)
import Keiro.Dsl.Grammar
import Keiro.Dsl.LanguageVersion (LanguageFeature (MappedConsumerSurfaceSyntax, WorkqueueFifoHeadsSyntax))
import Keiro.Dsl.Parser.Core
import Keiro.Dsl.Parser.Mapped (pMappedTypeExpr)
import Text.Megaparsec

pWorkqueue :: FrontendContext -> P WorkqueueNode
pWorkqueue context = do
  loc <- getLoc
  keyword "workqueue"
  nm <- ident
  _ <- symbol "{"
  keyword "queue"
  _ <- symbol "logical" *> symbol "="
  logical <- stringLit
  keyword "derive"
  _ <- symbol "physical" *> symbol "="
  phys <- stringLit
  _ <- symbol "dlq" *> symbol "="
  dlqName <- stringLit
  _ <- symbol "table" *> symbol "="
  tbl <- stringLit
  ordering <- option WqUnordered pOrdering
  groupKey <- optional pGroupKey
  provision <- option WqStandard pProvision
  keyword "payload"
  pn <- ident
  fields <- braces (many pWqField)
  keyword "retry"
  _ <- symbol "maxRetries" *> symbol "="
  mr <- boundedDecimal
  _ <- symbol "delay" *> symbol "="
  dl <- pWindow
  _ <- symbol "dlq" *> symbol "="
  dlqOn <- (True <$ keyword "on") <|> (False <$ keyword "off")
  keyword "disposition"
  disp <- braces (many pWqDispRow)
  _ <- symbol "}"
  pure
    WorkqueueNode
      { name = nm,
        logical = logical,
        physical = phys,
        dlq = dlqName,
        table = tbl,
        ordering = ordering,
        groupKey = groupKey,
        provision = provision,
        payloadName = pn,
        payload = fields,
        maxRetries = mr,
        delay = dl,
        dlqOn = dlqOn,
        disposition = disp,
        loc = loc
      }
  where
    pOrdering = do
      _ <- symbol "ordering"
      choice
        [ WqUnordered <$ symbol "unordered",
          WqFifoThroughput <$ symbol "fifo-throughput",
          WqFifoRoundRobin <$ symbol "fifo-roundrobin",
          do
            marker <- withOwnedSpan (symbol "fifo-heads")
            requireLanguageFeatureAt context WorkqueueFifoHeadsSyntax (spanOf marker)
            pure WqFifoHeads
        ]
    pGroupKey = do
      _ <- symbol "group" *> symbol "key" *> symbol "from"
      field <- ident
      _ <- symbol "via"
      via <- ident
      fixture <- optional (symbol "fixture" *> stringLit)
      pure WqGroupKey {field = field, via = via, fixture = fixture}
    pProvision = do
      _ <- symbol "provision"
      choice
        [ WqStandard <$ symbol "standard",
          WqUnlogged <$ symbol "unlogged",
          do
            _ <- symbol "partitioned" *> symbol "("
            _ <- symbol "interval" *> symbol "="
            interval <- stringLit
            _ <- symbol "," *> symbol "retention" *> symbol "="
            retention <- stringLit
            _ <- symbol ")"
            pure (WqPartitioned interval retention)
        ]
    pWqField = do
      loc <- getLoc
      n <- ident
      _ <- symbol "->"
      w <- stringLit
      ty <- pTypedPayload <|> pScalarPayload
      -- Every payload field is required: generated decoders use `o .:` for all
      -- of them. The keyword stays accepted so existing sources still parse, but
      -- it selects nothing, so it is not retained. See ExecPlan 199.
      _ <- optional (keyword "required")
      pure WqField {name = n, wire = w, valueType = ty, loc = loc}
    pTypedPayload = do
      marker <- withOwnedSpan (symbol ":")
      requireLanguageFeatureAt context MappedConsumerSurfaceSyntax (spanOf marker)
      TypedQueueExpression <$> pMappedTypeExpr context
    pScalarPayload =
      ScalarQueuePayload
        <$> choice
          [ QueueText <$ keyword "text",
            QueueInt <$ keyword "int",
            QueueBool <$ keyword "bool",
            QueueOther <$> ident
          ]
    pWqDispRow = do
      loc <- getLoc
      o <- ident
      _ <- symbol "->"
      act <- choice [IAckOk <$ keyword "ackOk", IRetry <$> (keyword "retry" *> pWindow), IDeadLetter <$> (keyword "deadLetter" *> optional stringLit)]
      pure WqDispRow {outcome = o, action = act, loc = loc}

pPgmqDispatch :: P PgmqDispatchNode
pPgmqDispatch = do
  loc <- getLoc
  keyword "dispatch"
  nm <- ident
  _ <- symbol "{"
  keyword "source"
  _ <- symbol "readModel" *> symbol "="
  srm <- ident
  _ <- symbol "key" *> symbol "="
  sk <- ident
  keyword "fanout"
  _ <- symbol "body" *> symbol "="
  fb <- ident
  keyword "dedup"
  _ <- symbol "key" *> symbol "="
  dk <- ident
  _ <- keyword "seenIn" *> symbol "readModel" *> symbol "="
  drm <- ident
  _ <- symbol "field" *> symbol "="
  drmf <- ident
  _ <- keyword "seenIn" *> symbol "queue" *> symbol "="
  dq <- ident
  _ <- symbol "field" *> symbol "="
  dqf <- ident
  keyword "enqueue"
  _ <- symbol "to" *> symbol "="
  enq <- ident
  _ <- symbol "}"
  pure
    PgmqDispatchNode
      { name = nm,
        sourceReadModel = srm,
        sourceKey = sk,
        fanoutBody = fb,
        dedupKey = dk,
        dedupReadModel = drm,
        dedupReadModelField = drmf,
        dedupQueue = dq,
        dedupQueueField = dqf,
        enqueueTo = enq,
        loc = loc
      }
