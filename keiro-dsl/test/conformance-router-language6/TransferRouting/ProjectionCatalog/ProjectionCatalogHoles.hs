-- This is a HAND-OWNED hole module. keiro-dsl creates it once and never overwrites it.
module TransferRouting.ProjectionCatalog.ProjectionCatalogHoles
  ( HospitalLoadWriterEvent
  , applyHospitalLoadWriterLive
  , hospitalLoadWriterIdempotencyKey
  , applyHospitalLoadWriterReplay
  , decodeHospitalLoadWriterReplay
  ) where

import Hasql.Transaction qualified as Tx
import Keiro.Projection.Catalog qualified as Catalog
import Kiroku.Store.Types (EventId, RecordedEvent (..))

-- The test loads hospital availability directly into the owned table.
type HospitalLoadWriterEvent = ()
applyHospitalLoadWriterLive :: RecordedEvent -> Tx.Transaction ()
applyHospitalLoadWriterLive _ = pure ()
hospitalLoadWriterIdempotencyKey :: RecordedEvent -> EventId
hospitalLoadWriterIdempotencyKey recorded = recorded.eventId
decodeHospitalLoadWriterReplay :: RecordedEvent -> Catalog.ReplayDecodeResult HospitalLoadWriterEvent
decodeHospitalLoadWriterReplay _ = Catalog.ReplayIrrelevant
applyHospitalLoadWriterReplay :: HospitalLoadWriterEvent -> RecordedEvent -> Tx.Transaction ()
applyHospitalLoadWriterReplay _ _ = pure ()
