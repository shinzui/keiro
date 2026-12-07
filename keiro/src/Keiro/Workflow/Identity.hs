-- | Package-private representation of workflow identities.
module Keiro.Workflow.Identity
  ( WorkflowName (WorkflowName),
    WorkflowId (WorkflowId),
    unWorkflowName,
    unWorkflowId,
    WorkflowIdentityError (..),
    mkWorkflowDefinitionName,
    mkWorkflowName,
    mkWorkflowId,
    mkWorkflowIdentity,
  )
where

import Data.Char (isControl, isSpace)
import Data.Text (Text)
import Data.Text qualified as Text
import GHC.Generics (Generic)

newtype WorkflowName = WorkflowName Text
  deriving stock (Eq, Ord, Show)

newtype WorkflowId = WorkflowId Text
  deriving stock (Eq, Ord, Show)

unWorkflowName :: WorkflowName -> Text
unWorkflowName (WorkflowName name) = name

unWorkflowId :: WorkflowId -> Text
unWorkflowId (WorkflowId identifier) = identifier

data WorkflowIdentityError
  = WorkflowNameEmpty
  | WorkflowNameInvalidChar !Char !Text
  | WorkflowNameReserved !Text
  | WorkflowIdEmpty
  | WorkflowIdInvalidChar !Char !Text
  deriving stock (Eq, Show, Generic)

-- | Validated constructor for workflow names.
--
-- Rejects empty names and the structural separators @:@ (stream prefix), @-@
-- (name/id boundary), and @#@ (generation suffix). Prefer camelCase compound
-- names such as @"orderFulfillment"@.
mkWorkflowName :: Text -> Either WorkflowIdentityError WorkflowName
mkWorkflowName raw
  | Text.null raw = Left WorkflowNameEmpty
  | Just c <- Text.find (`elem` ([':', '-', '#'] :: [Char])) raw =
      Left (WorkflowNameInvalidChar c raw)
  | otherwise = Right (WorkflowName raw)

-- | Check a stable name from a workflow declaration. Published declarations
-- admit hyphens and hashes. Keeping those characters intact preserves the
-- definition's existing journal and deterministic step identities.
mkWorkflowDefinitionName :: Text -> Either WorkflowIdentityError WorkflowName
mkWorkflowDefinitionName raw
  | Text.null raw = Left WorkflowNameEmpty
  | raw == "$all" = Left (WorkflowNameReserved raw)
  | Just character <- Text.find (\c -> c == ':' || isSpace c || isControl c) raw =
      Left (WorkflowNameInvalidChar character raw)
  | otherwise = Right (WorkflowName raw)

-- | Validated constructor for workflow ids.
--
-- Rejects empty ids and the structural separators @:@ and @#@. The @-@ character
-- is permitted so UUID-style ids remain valid; with a validated, hyphen-free
-- workflow name, the @wf:\<name\>-\<id\>@ boundary is the first @-@.
mkWorkflowId :: Text -> Either WorkflowIdentityError WorkflowId
mkWorkflowId raw
  | Text.null raw = Left WorkflowIdEmpty
  | Just c <- Text.find (`elem` ([':', '#'] :: [Char])) raw =
      Left (WorkflowIdInvalidChar c raw)
  | otherwise = Right (WorkflowId raw)

-- | Check a pair of coordinates from a workflow row or an operator request.
-- Names admitted by either workflow-name constructor are valid here.
mkWorkflowIdentity :: Text -> Text -> Either WorkflowIdentityError (WorkflowName, WorkflowId)
mkWorkflowIdentity name identifier =
  (,) <$> checkedName <*> mkWorkflowId identifier
  where
    checkedName = case mkWorkflowName name of
      Right checked -> Right checked
      Left _ -> mkWorkflowDefinitionName name
