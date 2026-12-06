-- | The supported offline read-model rebuild lifecycle.
--
-- New applications register a 'Keiro.Projection.Catalog.ValidatedProjectionCatalog'
-- with 'registerProjectionCatalog', call 'beginGroupRebuild' for one atomic
-- target group, replay through the dedicated catalog runner, and promote only
-- with its opaque 'GroupCompletionToken'. Preparation derives target reset,
-- dedup, and subscription state from the catalog; abandonment records evidence
-- and keeps the group fenced.
--
-- Schema-changing reconstruction keeps the serving revision live while replay
-- populates candidate generations, then promotes the complete group atomically.
module Keiro.ReadModel.Rebuild
  ( -- * Catalog rebuild groups
    preCanonicalRunSliceSentinel,
    RebuildRunId,
    mkRebuildRunId,
    rebuildRunIdText,
    RebuildRequest (..),
    RebuildFailure (..),
    GroupLifecycleStatus (..),
    GroupRebuildMetadata (..),
    CatalogRegistrationError (..),
    GroupAdoptionClass (..),
    RegistrationAdoptionAction (..),
    RegistrationAdoption (..),
    OrphanedRegistration (..),
    CatalogAdoptionPlan (..),
    CatalogAdoptionResult (..),
    CatalogAdoptionError (..),
    RebuildStartError (..),
    GroupTransitionError (..),
    ProjectionWriteFence (..),
    GroupPreparation (..),
    GroupRebuildHandle,
    groupRebuildHandleGroup,
    groupRebuildHandleRun,
    groupRebuildHandleSliceFingerprint,
    groupRebuildHandlePreparation,
    groupRebuildHandleResetCheckpointKeys,
    GroupCompletionToken,
    registerProjectionCatalog,
    previewCatalogAdoption,
    adoptCatalogGroups,
    lookupProjectionRebuildGroup,
    ServingPositionBasis (..),
    ProjectionGroupStatusV1 (..),
    listProjectionGroupStatuses,
    lookupProjectionGroupStatus,
    ProjectionStatusPageRequest (..),
    ProjectionStatusReadError (..),
    ProjectionStatusPage (..),
    ProjectionGroupStatusRow (..),
    projectionGroupsCursorKind,
    validateProjectionStatusRequest,
    listProjectionGroupStatusesPage,
    beginGroupRebuild,
    resetDeclaredSubscriptions,
    insertProjectionDedupBatchStmt,
    finishGroupRebuild,
    abandonGroupRebuild,

    -- * Schema-versioned target lifecycle
    VersionedTargetMode (..),
    VersionedRebuildRequest (..),
    VersionedRebuildError (..),
    VersionedGenerationLifecycle (..),
    VersionedTargetGeneration (..),
    VersionedLeaseEvidence (..),
    VersionedRebuildHandle (..),
    VersionedRebuildPhase (..),
    VersionedSourceProgress (..),
    VersionedRebuildReport (..),
    VersionedAbandonResult (..),
    VersionedRetiredGenerationPreview (..),
    VersionedRetiredDropResult (..),
    beginVersionedRebuild,
    applyVersionedReplayEvent,
    verifyVersionedCandidate,
    resumeVersionedRebuild,
    inspectVersionedRebuild,
    abandonVersionedRebuild,
    listVersionedRetiredGenerations,
    previewVersionedRetiredDrop,
    dropVersionedRetiredGeneration,

    -- * Targeted stream reprojection
    StreamReprojectionRequest (..),
    StreamReprojectionError (..),
    StreamReprojectionReport (..),
    reprojectStream,

    -- * Catalog history runner
    RebuildOptions (..),
    defaultRebuildOptions,
    CatalogRebuildError (..),
    RebuildRunStatus (..),
    RebuildFailureEvidence (..),
    RebuildSourceProgress (..),
    RebuildAdapterProgress (..),
    RebuildVerificationProgress (..),
    RebuildRunReport (..),
    AsyncDedupBackfill (..),
    collectAsyncDedupBackfill,
    startCatalogRebuild,
    resumeCatalogRebuild,
    inspectCatalogRebuild,
    abandonCatalogRebuild,
  )
where

import Keiro.ReadModel.Rebuild.Group
import Keiro.ReadModel.Rebuild.Runner
import Keiro.ReadModel.Rebuild.Status
import Keiro.ReadModel.Rebuild.Stream
import Keiro.ReadModel.Rebuild.Versioned
