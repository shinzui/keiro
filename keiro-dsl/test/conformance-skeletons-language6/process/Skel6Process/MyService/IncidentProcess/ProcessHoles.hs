-- keiro-dsl process-hole contract v1
-- HAND-OWNED typed decoder; created once and never overwritten.
module Skel6Process.MyService.IncidentProcess.ProcessHoles (decodeIncidentProcessInput) where

import Skel6Process.Generated.MyService.IncidentProcess.Input (IncidentProcessInput)
import Kiroku.Store.Types (RecordedEvent)

decodeIncidentProcessInput :: RecordedEvent -> Maybe IncidentProcessInput
decodeIncidentProcessInput = error "fill decodeIncidentProcessInput"