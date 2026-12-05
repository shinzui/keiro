-- This is a HAND-OWNED hole module. keiro-dsl creates it once and never overwrites it.
module Skel6Workqueue.MyService.ProjectionCatalog.ProjectionCatalogHoles
  ( AcceptedTransferNeedsWriterEvent (..)
  , applyAcceptedTransferNeedsWriterLive
  , acceptedTransferNeedsWriterIdempotencyKey
  , applyAcceptedTransferNeedsWriterReplay
  , decodeAcceptedTransferNeedsWriterReplay
  , TransferDecisionsWriterEvent (..)
  , applyTransferDecisionsWriterLive
  , transferDecisionsWriterIdempotencyKey
  , applyTransferDecisionsWriterReplay
  , decodeTransferDecisionsWriterReplay
  ) where

import Hasql.Transaction qualified as Tx
import Keiro.Projection.Catalog qualified as Catalog
import Kiroku.Store.Types (EventId, RecordedEvent)

-- Projection owner accepted_transfer_needs_writer (order 10).
data AcceptedTransferNeedsWriterEvent = AcceptedTransferNeedsWriterEvent
applyAcceptedTransferNeedsWriterLive :: RecordedEvent -> Tx.Transaction ()
applyAcceptedTransferNeedsWriterLive = error "HOLE: fill accepted_transfer_needs_writer live apply"
acceptedTransferNeedsWriterIdempotencyKey :: RecordedEvent -> EventId
acceptedTransferNeedsWriterIdempotencyKey = error "HOLE: return the durable event id for accepted_transfer_needs_writer"
decodeAcceptedTransferNeedsWriterReplay :: RecordedEvent -> Catalog.ReplayDecodeResult AcceptedTransferNeedsWriterEvent
decodeAcceptedTransferNeedsWriterReplay = error "HOLE: classify and decode every accepted_transfer_needs_writer source event"
applyAcceptedTransferNeedsWriterReplay :: AcceptedTransferNeedsWriterEvent -> RecordedEvent -> Tx.Transaction ()
applyAcceptedTransferNeedsWriterReplay = error "HOLE: fill accepted_transfer_needs_writer replay apply without live-only side effects"

-- Projection owner transfer_decisions_writer (order 20).
data TransferDecisionsWriterEvent = TransferDecisionsWriterEvent
applyTransferDecisionsWriterLive :: RecordedEvent -> Tx.Transaction ()
applyTransferDecisionsWriterLive = error "HOLE: fill transfer_decisions_writer live apply"
transferDecisionsWriterIdempotencyKey :: RecordedEvent -> EventId
transferDecisionsWriterIdempotencyKey = error "HOLE: return the durable event id for transfer_decisions_writer"
decodeTransferDecisionsWriterReplay :: RecordedEvent -> Catalog.ReplayDecodeResult TransferDecisionsWriterEvent
decodeTransferDecisionsWriterReplay = error "HOLE: classify and decode every transfer_decisions_writer source event"
applyTransferDecisionsWriterReplay :: TransferDecisionsWriterEvent -> RecordedEvent -> Tx.Transaction ()
applyTransferDecisionsWriterReplay = error "HOLE: fill transfer_decisions_writer replay apply without live-only side effects"
