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
    StoredIdentityProblem (..),
    storedIdentityProblem,
    renderStoredIdentityProblem,
    readStoredWorkflowIdentity,
    storedWorkflowCoordinates,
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
--
-- Because the name may contain @-@, the journal stream @wf:\<name\>-\<id\>@ does
-- not determine the pair: @(order-fulfillment, x)@ and @(order, fulfillment-x)@
-- name one stream. This constructor does not prevent that; the database does.
-- The unique index @keiro_workflows_stream_key@ admits one live identity per
-- stream, and a second start fails with
-- 'Keiro.Workflow.Types.WorkflowStreamShared'.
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
-- workflow name, the @wf:\<name\>-\<id\>@ boundary is the first @-@. With a
-- definition name that contains @-@ the boundary is ambiguous, and the unique
-- index @keiro_workflows_stream_key@ (migration @0035@) keeps a second identity
-- from starting on a stream another identity holds.
mkWorkflowId :: Text -> Either WorkflowIdentityError WorkflowId
mkWorkflowId raw
  | Text.null raw = Left WorkflowIdEmpty
  | Just c <- Text.find (`elem` ([':', '#'] :: [Char])) raw =
      Left (WorkflowIdInvalidChar c raw)
  | otherwise = Right (WorkflowId raw)

-- | Check a pair of new coordinates, such as an operator request. Names
-- admitted by either workflow-name constructor are valid here. Stored rows are
-- read with 'readStoredWorkflowIdentity' instead: an earlier release may have
-- written coordinates this check refuses, and their derived identities are
-- still exact unless 'storedIdentityProblem' finds them ambiguous.
mkWorkflowIdentity :: Text -> Text -> Either WorkflowIdentityError (WorkflowName, WorkflowId)
mkWorkflowIdentity name identifier =
  (,) <$> checkedName <*> mkWorkflowId identifier
  where
    checkedName = case mkWorkflowName name of
      Right checked -> Right checked
      Left _ -> mkWorkflowDefinitionName name

-- | Why a stored pair of coordinates cannot be replayed safely. Each shape
-- makes a derived identity (stream name, journal or timer id, child step)
-- collide with another instance's, so the row is parked instead of run.
data StoredIdentityProblem
  = StoredNameEmpty
  | StoredIdEmpty
  | StoredNameContainsColon
  | StoredIdContainsColon
  | -- | The id ends in @#@ followed by ASCII digits, the generation suffix of
    -- a rotated stream.
    StoredIdGenerationSuffix
  deriving stock (Eq, Show)

-- | 'Nothing' when every identity derived from the stored pair is
-- unambiguous. Nothing 'mkWorkflowIdentity' accepts is reported. The
-- generation-suffix test is the SQL @workflow_id ~ '#[0-9]+$'@.
storedIdentityProblem :: Text -> Text -> Maybe StoredIdentityProblem
storedIdentityProblem name identifier
  | Text.null name = Just StoredNameEmpty
  | Text.null identifier = Just StoredIdEmpty
  | Text.any (== ':') name = Just StoredNameContainsColon
  | Text.any (== ':') identifier = Just StoredIdContainsColon
  | generationSuffix = Just StoredIdGenerationSuffix
  | otherwise = Nothing
  where
    digits = Text.takeWhileEnd (\c -> c >= '0' && c <= '9') identifier
    generationSuffix =
      not (Text.null digits)
        && Text.isSuffixOf "#" (Text.dropEnd (Text.length digits) identifier)

-- | Text stored as @last_error@ and shown to operators; begins with
-- @"parked: "@.
renderStoredIdentityProblem :: StoredIdentityProblem -> Text
renderStoredIdentityProblem problem =
  "parked: " <> case problem of
    StoredNameEmpty -> "workflow name is empty"
    StoredIdEmpty -> "workflow id is empty"
    StoredNameContainsColon -> "workflow name contains ':'"
    StoredIdContainsColon -> "workflow id contains ':'"
    StoredIdGenerationSuffix -> "workflow id ends in '#<digits>', the generation suffix"

-- | Row decoders only. Never validates beyond 'storedIdentityProblem';
-- 'Left' means the row is parked.
readStoredWorkflowIdentity :: Text -> Text -> Either StoredIdentityProblem (WorkflowName, WorkflowId)
readStoredWorkflowIdentity name identifier =
  maybe (Right (storedWorkflowCoordinates name identifier)) Left (storedIdentityProblem name identifier)

-- | Exact-key reads and deletes of an existing row only; derives nothing new.
storedWorkflowCoordinates :: Text -> Text -> (WorkflowName, WorkflowId)
storedWorkflowCoordinates name identifier = (WorkflowName name, WorkflowId identifier)
