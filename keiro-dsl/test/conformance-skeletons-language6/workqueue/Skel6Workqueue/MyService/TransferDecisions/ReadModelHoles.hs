-- This is a HAND-OWNED hole module. keiro-dsl creates it once and never overwrites it.
module Skel6Workqueue.MyService.TransferDecisions.ReadModelHoles
  ( TransferDecisionsQueryInput
  , TransferDecisionsQueryResult
  , transferDecisionsQuery
  ) where

import Skel6Workqueue.Generated.MyService.TransferDecisions.ReadModelTable (transferDecisionsQualifiedTable)
import Hasql.Transaction qualified as Tx

-- HOLE: replace these aliases with the real query input and result types.
type TransferDecisionsQueryInput = ()
type TransferDecisionsQueryResult = ()

-- HOLE: query "my_service"."transfer_decisions" via transferDecisionsQualifiedTable; never rely on search_path.
-- Declared columns:
--   reservation_id text NOT NULL
transferDecisionsQuery :: TransferDecisionsQueryInput -> Tx.Transaction TransferDecisionsQueryResult
transferDecisionsQuery _input = transferDecisionsQualifiedTable `seq` error "HOLE: fill transferDecisions query"