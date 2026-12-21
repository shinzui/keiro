-- Consumer-owned behavioral witnesses. Created once; never overwritten.
module NaturalWrapperWrites.Criteria.BehaviorHoles (behaviorWitnesses) where

import Data.List.NonEmpty (NonEmpty (..))
import Generated.NaturalWrapperWrites.Criteria.BehaviorContract
import Generated.NaturalWrapperWrites.Criteria.Domain
import Wrapper.Domain (level)

behaviorWitnesses :: [BehaviorWitness]
behaviorWitnesses = map witness behaviorRequirements
  where
    created = Created (CreatedData "author")
    witness requirement =
      LiveWitness
        { key = requirement.key,
          history = case requirement.source of
            CriteriaEmpty -> []
            CriteriaDrafting -> [created, Incremented (IncrementedData "author")]
            CriteriaPublished -> [created, Incremented (IncrementedData "author"), WasPublished (WasPublishedData "author")],
          command = commandFor requirement.commandName,
          expected = case requirement.kind of
            RequiredRejection -> Rejects (if requirement.source == CriteriaPublished then RejectNoOutgoingEdges else RejectNoMatchingEdge)
            LiveTransition -> Emits (eventFor requirement.commandName :| [])
            ReplayTransition -> error "fixture has no replay-only transitions"
        }
    commandFor "Create" = Create (CreateData "author")
    commandFor "Increment" = Increment (IncrementData "author")
    commandFor "Assess" = Assess (AssessData (level 5))
    commandFor "Reset" = Reset (ResetData "author")
    commandFor "Publish" = Publish (PublishData "author")
    commandFor _ = error "unknown fixture command"
    eventFor "Create" = created
    eventFor "Increment" = Incremented (IncrementedData "author")
    eventFor "Assess" = Assessed (AssessedData (level 5))
    eventFor "Reset" = WasReset (WasResetData "author")
    eventFor "Publish" = WasPublished (WasPublishedData "author")
    eventFor _ = error "unknown fixture event"
