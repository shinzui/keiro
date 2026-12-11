-- This is a HAND-OWNED hole module. keiro-dsl creates it once and never overwrites it.
module Skel6Readmodel.MyService.ProjectionCatalog.ProjectionCatalogHoles
  ( ReservationsWriterEvent (..)
  , applyReservationsWriterLive
  , reservationsWriterIdempotencyKey
  , applyReservationsWriterReplay
  , decodeReservationsWriterReplay
  ) where

import Hasql.Transaction qualified as Tx
import Keiro.Projection.Catalog qualified as Catalog
import Kiroku.Store.Types (EventId, RecordedEvent)

-- Projection owner reservations_writer (order 10).
data ReservationsWriterEvent = ReservationsWriterEvent
applyReservationsWriterLive :: RecordedEvent -> Tx.Transaction ()
applyReservationsWriterLive = error "HOLE: fill reservations_writer live apply"
reservationsWriterIdempotencyKey :: RecordedEvent -> EventId
reservationsWriterIdempotencyKey = error "HOLE: return the durable event id for reservations_writer"
decodeReservationsWriterReplay :: RecordedEvent -> Catalog.ReplayDecodeResult ReservationsWriterEvent
decodeReservationsWriterReplay = error "HOLE: classify and decode every reservations_writer source event"
applyReservationsWriterReplay :: ReservationsWriterEvent -> RecordedEvent -> Tx.Transaction ()
applyReservationsWriterReplay = error "HOLE: fill reservations_writer replay apply without live-only side effects"
