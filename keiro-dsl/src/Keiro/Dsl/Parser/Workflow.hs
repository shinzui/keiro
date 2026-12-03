-- | Durable workflow and operation syntax.
module Keiro.Dsl.Parser.Workflow
  ( pWorkflow,
    pFragment,
    pOperation,
  )
where

import Data.Char (isAsciiLower, isAsciiUpper, isDigit)
import Data.Text qualified as T
import Keiro.Dsl.Frontend.Internal (FrontendContext)
import Keiro.Dsl.Grammar
import Keiro.Dsl.LanguageVersion (LanguageFeature (WorkflowFragmentSyntax))
import Keiro.Dsl.Parser.Core
import Text.Megaparsec

pWorkflow :: FrontendContext -> P WorkflowNode
pWorkflow context = do
  loc <- getLoc
  keyword "workflow"
  wid <- ident
  keyword "name"
  nm <- stringLit
  keyword "in"
  inTy <- ident
  fields <- option [] (braces (many pField))
  keyword "out"
  outTy <- ident
  keyword "id"
  keyword "from"
  keyword "input"
  idField <- optional (symbol "." *> ident)
  keyword "via"
  idVia <- ident
  keyword "body"
  body <- many (pWfBodyItem context)
  pure
    WorkflowNode
      { id = wid,
        stable = nm,
        input = inTy,
        inputFields = fields,
        output = outTy,
        idField = idField,
        idVia = idVia,
        body = body,
        loc = loc
      }

pFragment :: FrontendContext -> P FragmentNode
pFragment context = do
  loc <- getLoc
  fragmentKeyword context "fragment"
  ident' <- ident
  keyword "name"
  stable <- stringLit
  case T.uncons stable of
    Just (first, rest)
      | alphanumeric first && T.all (\c -> alphanumeric c || c == '-' || c == '_') rest -> pure ()
    _ -> fail "fragment stable name must be a wire word"
  host <- keyword "of" *> stringLit
  point <- keyword "at" *> ident
  body <- keyword "body" *> many (pWfBodyItem context)
  pure FragmentNode {id = ident', stable, host, point, body, loc}
  where
    alphanumeric c = isAsciiLower c || isAsciiUpper c || isDigit c

fragmentKeyword :: FrontendContext -> T.Text -> P ()
fragmentKeyword context marker = do
  located <- withOwnedSpan (keyword marker)
  requireLanguageFeatureAt context WorkflowFragmentSyntax (spanOf located)

pWfBodyItem :: FrontendContext -> P WfBodyItem
pWfBodyItem context =
  choice
    [ do
        loc <- getLoc
        WfStep <$> (keyword "step" *> wireWord) <*> (symbol "->" *> ident) <*> pure loc,
      do
        loc <- getLoc
        WfAwait <$> (keyword "await" *> wireWord) <*> (symbol "->" *> ident) <*> pure loc,
      do
        loc <- getLoc
        WfSleep <$> (keyword "sleep" *> wireWord) <*> (keyword "after" *> ident) <*> pure loc,
      do
        loc <- getLoc
        WfChild
          <$> (keyword "child" *> wireWord)
          <*> (keyword "id" *> keyword "input" *> keyword "via" *> ident)
          <*> (symbol "->" *> ident)
          <*> pure loc,
      do
        loc <- getLoc
        WfPatch
          <$> (keyword "patch" *> patchIdWord)
          <*> braces (many (pWfBodyItem context))
          <*> pure loc,
      do
        loc <- getLoc
        WfContinueAsNew <$> (keyword "continueAsNew" *> ident) <*> pure loc,
      do
        loc <- getLoc
        fragmentKeyword context "extension"
        point <- ident
        rule <- option ExtensionOpen (ExtensionPrefixed <$ keyword "prefixed")
        pure (WfExtension point rule loc)
    ]

pOperation :: P OperationNode
pOperation = do
  loc <- getLoc
  keyword "operation"
  nm <- ident
  shape <-
    choice
      [ pCommandOp,
        pQueryOp,
        pSignalOp,
        pRunOp
      ]
  pure OperationNode {name = nm, shape = shape, loc = loc}
  where
    pCommandOp = do
      keyword "command"
      keyword "on"
      agg <- ident
      _ <- keyword "stream" *> keyword "from"
      sf <- ident
      keyword "via"
      sv <- ident
      proj <- option [] (keyword "project" *> brackets (many ident))
      pure (CommandOp agg sf sv proj)
    pQueryOp = do
      keyword "query"
      rm <- ident
      keyword "input"
      inp <- ident
      keyword "result"
      res <- pTypeExpr
      cons <- option "Strong" (keyword "consistency" *> ident)
      pure (QueryOp rm inp res cons)
    pSignalOp = do
      keyword "signal"
      lbl <- wireWord
      keyword "of"
      wf <- ident
      _ <- keyword "key" *> keyword "from"
      kf <- ident
      keyword "via"
      kv <- ident
      keyword "value"
      val <- ident
      pure (SignalOp lbl wf kf kv val)
    pRunOp = do
      keyword "run"
      wf <- ident
      keyword "input"
      inp <- ident
      _ <- keyword "outcome" *> symbol "->"
      oc <- ident
      pure (RunOp wf inp oc)
    -- A result type expression, possibly multi-word like @Maybe TransferDecision@.
    pTypeExpr = do
      ws <- some (notFollowedBy fragmentHeader *> ident)
      pure (T.unwords ws)
    -- A full declaration header ends the type expression. The words remain
    -- available as identifiers even in documents using the candidate language.
    fragmentHeader = keyword "fragment" *> ident *> keyword "name" *> stringLit

--------------------------------------------------------------------------------
