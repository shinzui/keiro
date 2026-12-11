-- This is a HAND-OWNED hole module. keiro-dsl creates it once and never overwrites it.
module Skel6Readmodel.MyService.Reservations.ReadModelHoles
  ( ReservationsQueryInput
  , ReservationsQueryResult
  , reservationsQuery
  ) where

import Skel6Readmodel.Generated.MyService.Reservations.ReadModelTable (reservationsQualifiedTable)
import Hasql.Transaction qualified as Tx

-- HOLE: replace these aliases with the real query input and result types.
type ReservationsQueryInput = ()
type ReservationsQueryResult = ()

-- HOLE: query "my_service"."reservations" via reservationsQualifiedTable; never rely on search_path.
-- Declared columns:
--   reservation_id text NOT NULL
--   hospital_id text NOT NULL
reservationsQuery :: ReservationsQueryInput -> Tx.Transaction ReservationsQueryResult
reservationsQuery _input = reservationsQualifiedTable `seq` error "HOLE: fill reservations query"