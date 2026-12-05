-- This is a HAND-OWNED hole module. keiro-dsl creates it once and never overwrites it.
module Skel6Workqueue.MyService.AcceptedTransferNeeds.ReadModelHoles
  ( AcceptedTransferNeedsQueryInput
  , AcceptedTransferNeedsQueryResult
  , acceptedTransferNeedsQuery
  ) where

import Skel6Workqueue.Generated.MyService.AcceptedTransferNeeds.ReadModelTable (acceptedTransferNeedsQualifiedTable)
import Hasql.Transaction qualified as Tx

-- HOLE: replace these aliases with the real query input and result types.
type AcceptedTransferNeedsQueryInput = ()
type AcceptedTransferNeedsQueryResult = ()

-- HOLE: query "my_service"."accepted_transfer_needs" via acceptedTransferNeedsQualifiedTable; never rely on search_path.
-- Declared columns:
--   reservation_id text NOT NULL
--   hospital_id text NOT NULL
acceptedTransferNeedsQuery :: AcceptedTransferNeedsQueryInput -> Tx.Transaction AcceptedTransferNeedsQueryResult
acceptedTransferNeedsQuery _input = acceptedTransferNeedsQualifiedTable `seq` error "HOLE: fill acceptedTransferNeeds query"