-- This is a HAND-OWNED hole module. keiro-dsl creates it once and never overwrites it.
module Proof.WorkspaceProof.ProjectionCatalog.ProjectionCatalogHoles
  ( applyAlphaViewWriterLive
  , alphaViewWriterIdempotencyKey
  , applyAlphaViewWriterReplay
  , applyBetaViewWriterLive
  , betaViewWriterIdempotencyKey
  , applyBetaViewWriterReplay
  ) where

import Proof.WorkspaceProof.Alpha.Generated.Domain (AlphaEvent)
import Proof.WorkspaceProof.Beta.Generated.Domain (BetaEvent)
import Hasql.Transaction qualified as Tx
import Kiroku.Store.Types (EventId, RecordedEvent (eventId))

-- The service-package runner checks catalog wiring without creating projection tables.
-- Row writes and recovery are exercised in the compiled projection corpus.
applyAlphaViewWriterLive :: RecordedEvent -> Tx.Transaction ()
applyAlphaViewWriterLive _ = pure ()
alphaViewWriterIdempotencyKey :: RecordedEvent -> EventId
alphaViewWriterIdempotencyKey = (.eventId)
applyAlphaViewWriterReplay :: AlphaEvent -> RecordedEvent -> Tx.Transaction ()
applyAlphaViewWriterReplay _ _ = pure ()

-- Projection owner beta_view_writer (order 10).
applyBetaViewWriterLive :: RecordedEvent -> Tx.Transaction ()
applyBetaViewWriterLive _ = pure ()
betaViewWriterIdempotencyKey :: RecordedEvent -> EventId
betaViewWriterIdempotencyKey = (.eventId)
applyBetaViewWriterReplay :: BetaEvent -> RecordedEvent -> Tx.Transaction ()
applyBetaViewWriterReplay _ _ = pure ()
