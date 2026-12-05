{-# LANGUAGE BlockArguments #-}
{-# LANGUAGE DataKinds #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE OverloadedRecordDot #-}
{-# LANGUAGE QualifiedDo #-}
{-# LANGUAGE TypeApplications #-}
-- This is a HAND-OWNED version-2 hook module. keiro-dsl creates it once
-- and never overwrites it. Generated code owns every transition envelope
-- and every declared guard/write. This module supplies explicit event-field
-- mappings and explicitly selected Hole behavior only; fields(Command)
-- identity mappings are generated directly and have no hook.
module Skel6Aggregate.MyService.Thing.Holes
  ( transition1PendingDoThingOutput1ThingCompleted
  ) where

import Skel6Aggregate.Generated.MyService.Thing.Domain
import Keiki.Builder qualified as B
import Keiki.Generics (RegFieldsOf)



-- Hand-owned event-field hook inside the generated transition envelope.
transition1PendingDoThingOutput1ThingCompleted :: B.PayloadProj ThingRegs ThingCommand (RegFieldsOf DoThingData) -> ThingCompletedTermFields ThingRegs ThingCommand (RegFieldsOf DoThingData)
transition1PendingDoThingOutput1ThingCompleted d = ThingCompletedTermFields
  { thingId = d.thingId
  , attempt = d.attempt
  }
