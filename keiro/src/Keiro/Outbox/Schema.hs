{-# LANGUAGE ApplicativeDo #-}
{-# LANGUAGE OverloadedRecordDot #-}

-- | Hasql-level storage for the durable integration-event outbox.
--
-- This module owns the SQL surface that publishers call into. Higher-level
-- helpers ('Keiro.Outbox') and transport adapters
-- ('Keiro.Outbox.Kafka') consume these primitives.
module Keiro.Outbox.Schema
  ( enqueueOutboxTx,
    enqueueProducerOutboxTx,
    claimOutboxBatch,
    requeueStuckOutbox,
    OutboxClaim (..),
    outboxClaim,
    markOutboxSent,
    markOutboxSentBatch,
    markOutboxSentBatchTx,
    markOutboxRejectedTx,
    markOutboxFailedTx,
    markOutboxSkippedTx,
    lookupOutbox,
    listOutbox,
    OutboxPage (..),
    listOutboxPage,
    listStuckOutbox,
    listSentOutboxGcCandidates,
    countOutboxBacklog,
    garbageCollectSent,
  )
where

import Contravariant.Extras (contrazip2, contrazip3, contrazip4, contrazip5)
import Data.ByteString (ByteString)
import Data.Functor.Contravariant ((>$<))
import Data.List.NonEmpty qualified as NE
import Data.Time.Clock (NominalDiffTime, addUTCTime)
import Data.UUID (UUID)
import Effectful (Eff, (:>))
import Hasql.Decoders qualified as D
import Hasql.Encoders qualified as E
import Hasql.Statement (Statement, preparable)
import Keiro.Integration.Event
  ( IntegrationContentType (..),
    IntegrationEvent (..),
    SchemaReference (..),
    TraceContext (..),
    contentTypeText,
  )
import Keiro.Outbox.Identity
import Keiro.Outbox.Rejection (PublishRejection (..))
import Keiro.Outbox.Types
import Keiro.Prelude
import Kiroku.Store.Effect (Store)
import Kiroku.Store.Transaction (runTransaction)
import Kiroku.Store.Types (EventId (..), GlobalPosition (..))
import "hasql-transaction" Hasql.Transaction qualified as Tx

-- | Enqueue one integration event inside an existing transaction.
--
-- The @(source, message_id)@ unique constraint catches duplicate retries
-- from a saga/process-manager. Callers that mint a fresh @messageId@ per
-- attempt should also mint a fresh @outboxId@; callers that want
-- idempotent retries should reuse both.
--
-- PostgreSQL assigns an enqueue sequence at insertion. Serialize concurrent
-- transactions writing to the same ordered group when commit order matters.
enqueueOutboxTx :: OutboxMessage -> Tx.Transaction ()
enqueueOutboxTx message =
  Tx.statement (toEncodedRow message) enqueueOutboxStmt

-- | Insert or compare both unique identities without mutating a retained row.
-- A separate statement sees a concurrent winner at READ COMMITTED. Higher
-- isolation levels require the caller's normal serialization retry policy.
enqueueProducerOutboxTx :: ProducerIdentity -> IntegrationEvent -> Tx.Transaction ProducerEnqueueOutcome
enqueueProducerOutboxTx identity event = do
  inserted <- Tx.statement (toEncodedRow (OutboxMessage (identity ^. #outboxId) event)) enqueueProducerStmt
  if inserted
    then pure (ProducerInserted identity)
    else do
      rows <- Tx.statement (unOutboxId (identity ^. #outboxId), event ^. #source, event ^. #messageId) producerConflictStmt
      case rows of
        [] -> enqueueProducerOutboxTx identity event -- GC won between insert and read.
        _ -> case NE.nonEmpty (concatMap differences rows) of
          Nothing -> pure (ProducerDuplicateIdentical identity)
          Just fields -> pure (ProducerIdentityConflict identity fields)
  where
    differences row =
      [IdentityField | row ^. #outboxId /= identity ^. #outboxId]
        <> differingContentFields event (row ^. #event)

producerConflictStmt :: Statement (UUID, Text, Text) [OutboxRow]
producerConflictStmt =
  preparable
    (selectAllSql <> " WHERE outbox_id = $1 OR (source = $2 AND message_id = $3) ORDER BY outbox_id FOR UPDATE")
    (contrazip3 (E.param (E.nonNullable E.uuid)) (E.param (E.nonNullable E.text)) (E.param (E.nonNullable E.text)))
    (D.rowList outboxRowDecoder)

-- | Read a single outbox row by id. Used by tests and inspection tooling.
lookupOutbox :: (Store :> es) => OutboxId -> Eff es (Maybe OutboxRow)
lookupOutbox outboxId =
  runTransaction $
    Tx.statement (unOutboxId outboxId) lookupOutboxStmt

-- | List every outbox row of a source, ordered by enqueue sequence. It loads
-- the whole source, so it is for tests and benchmarks; operator listings use
-- 'listOutboxPage'.
listOutbox :: (Store :> es) => Text -> Eff es [OutboxRow]
listOutbox source =
  runTransaction $
    Tx.statement source listOutboxStmt

-- | One page of a source's outbox rows in enqueue order.
--
-- [@after@] continue after this sequence (exclusive); 'Nothing' starts at the
--   beginning, because sequences start at 1. The next page's @after@ is the
--   last row's 'enqueueSeq'.
-- [@status@], [@destination@] optional filters.
-- [@limit@] the most rows returned; a non-positive limit returns none.
data OutboxPage = OutboxPage
  { source :: !Text,
    after :: !(Maybe EnqueueSeq),
    status :: !(Maybe OutboxStatus),
    destination :: !(Maybe Text),
    limit :: !Int
  }
  deriving stock (Eq, Show, Generic)

-- | Run one bounded page query. With a status of @pending@, @publishing@ or
-- @failed@ the partial index @keiro_outbox_source_order_idx@ is already in
-- @(source, enqueue_seq)@ order, so the scan stops after @limit@ matches.
-- Otherwise PostgreSQL reads the source's retained rows and keeps the best
-- @limit@ in a bounded top-N sort: transferred rows and memory are bounded by
-- the limit; rows examined by what @outbox gc-sent@ retains.
listOutboxPage :: (Store :> es) => OutboxPage -> Eff es [OutboxRow]
listOutboxPage OutboxPage {source, after, status, destination, limit} =
  runTransaction $
    Tx.statement
      (source, maybe 0 unEnqueueSeq after, destination, fromIntegral (max 0 limit))
      (listOutboxPageStmt status)

-- | List rows a stale-publisher recovery pass would consider, oldest first.
-- This is a read-only operator preview for 'requeueStuckOutbox'.
listStuckOutbox ::
  (Store :> es) =>
  NominalDiffTime ->
  UTCTime ->
  Eff es [OutboxRow]
listStuckOutbox olderThan now =
  runTransaction $
    Tx.statement (addUTCTime (negate olderThan) now) listStuckOutboxStmt

-- | List sent rows a retention pass would delete, oldest first.
-- This is a read-only operator preview for 'garbageCollectSent'.
listSentOutboxGcCandidates ::
  (Store :> es) =>
  NominalDiffTime ->
  UTCTime ->
  Eff es [OutboxRow]
listSentOutboxGcCandidates keepFor now =
  runTransaction $
    Tx.statement (addUTCTime (negate keepFor) now) listSentOutboxGcCandidatesStmt

-- | Count outbox rows awaiting publish (backlog gauge source).
--
-- Backlog = rows in a claimable, non-terminal state. Mirrors the claim
-- query's @status IN ('pending','failed')@ predicate so the gauge measures
-- exactly the rows a publisher still has to drain (rows held mid-pass in
-- @publishing@, and the terminal @sent@/@dead@ rows, are excluded).
countOutboxBacklog :: (Store :> es) => Eff es Int
countOutboxBacklog =
  runTransaction (Tx.statement () countBacklogStmt)

-- | Delete @sent@ rows whose @published_at@ is older than @keepFor@ before
-- @now@.
--
-- Returns the number of rows deleted. @dead@ rows are never deleted: they are
-- operator action items proving an event was not published. The retention window
-- only bounds how long successful publish history remains queryable; consumer
-- dedupe lives in the inbox, not here.
garbageCollectSent ::
  (Store :> es) =>
  NominalDiffTime ->
  UTCTime ->
  Eff es Int
garbageCollectSent keepFor now = do
  let cutoff = addUTCTime (negate keepFor) now
  result <-
    runTransaction $
      Tx.statement cutoff gcSentStmt
  pure (fromIntegral result)

-- | Claim up to @limit@ rows ready for publish.
--
-- Rows in @pending@ or @failed@ status whose @next_attempt_at@ has passed
-- become candidates. The selection is filtered by 'OrderingPolicy':
--
-- * 'PerKeyHeadOfLine' — a row is claimed only if every earlier
--   non-terminal row with the same @(source, message_key)@ is also claimed
--   by the same statement. Rows with @message_key IS NULL@ bypass the
--   per-key check.
-- * 'PerSourceStream' — a row is claimed only if every earlier
--   non-terminal row in the same @source@ is also claimed by the same
--   statement, regardless of key.
-- * 'StopTheLine' — same as 'PerKeyHeadOfLine' at claim time; the worker
--   halts on the first failure (decided at the worker level).
-- * 'BestEffort' — no head-of-line predicate.
--
-- The returned list preserves enqueue sequence order. Per-key and
-- per-source subsequences are therefore gapless ordered runs. The @LIMIT@
-- applies to the locked candidate set before the post-filter; under
-- concurrent claimers or a limit cut through the middle of a run, a pass
-- can return fewer than @limit@ rows even when more rows are ready.
--
-- Claimed rows are transitioned to @publishing@ and have their
-- @attempt_count@ incremented atomically.
claimOutboxBatch ::
  (Store :> es) =>
  OrderingPolicy ->
  Int ->
  UTCTime ->
  Eff es [OutboxRow]
claimOutboxBatch policy limit now =
  runTransaction $
    Tx.statement (fromIntegral limit, now) (claimStmt policy)

-- | Reclaim rows stranded in @publishing@ longer than @olderThan@.
--
-- Rows whose claim already consumed the attempt budget are dead-lettered; the
-- rest return to @failed@ so the regular claim query can retry them. Returns
-- @(requeued, deadLettered)@.
requeueStuckOutbox ::
  (Store :> es) =>
  Int ->
  NominalDiffTime ->
  UTCTime ->
  Eff es (Int, Int)
requeueStuckOutbox maxAttempts olderThan now =
  runTransaction $ do
    let cutoff = addUTCTime (negate olderThan) now
    dead <- Tx.statement (cutoff, fromIntegral maxAttempts, now) deadLetterStuckStmt
    requeued <- Tx.statement (cutoff, fromIntegral maxAttempts, now) requeueStuckStmt
    pure (fromIntegral requeued, fromIntegral dead)

-- | What a publisher holds for one claimed row: its id and the
-- @attempt_count@ the claim returned. Every finalization is fenced on both.
--
-- A claim increments @attempt_count@, and only a claim or the fenced skip
-- writes it. So a publisher whose row was reclaimed by
-- 'requeueStuckOutbox' and claimed again holds a smaller count than the row
-- now has, and its late finalization changes nothing. Without the count, a
-- stale publisher could mark another publisher's in-flight claim sent,
-- failed, dead or rejected (BUG-5).
data OutboxClaim = OutboxClaim
  { outboxId :: !OutboxId,
    attempt :: !Int
  }
  deriving stock (Eq, Show, Generic)

-- | The claim a row returned by 'claimOutboxBatch' represents.
outboxClaim :: OutboxRow -> OutboxClaim
outboxClaim row = OutboxClaim {outboxId = row.outboxId, attempt = row.attemptCount}

-- | Mark a claimed row as successfully published. Sets @published_at@ and
-- clears @last_error@. Returns 'False' unless the row is still @publishing@
-- under this claim's attempt: a stale-row sweeper, an operator or another
-- publisher's later claim changed it while the transport publish was in
-- flight. The publish may still have happened; callers must treat this as
-- at-least-once delivery.
markOutboxSent :: (Store :> es) => OutboxClaim -> UTCTime -> Eff es Bool
markOutboxSent claim now =
  runTransaction $
    Tx.statement (claimParams claim, now) markSentStmt

-- | Mark many claimed rows as successfully published in one statement.
--
-- Only rows still @publishing@ under their claim's attempt transition. Returns
-- how many rows changed; callers treat a shortfall as benign because delivery
-- is already at-least-once.
markOutboxSentBatch :: (Store :> es) => [OutboxClaim] -> UTCTime -> Eff es Int
markOutboxSentBatch claims now =
  runTransaction (markOutboxSentBatchTx claims now)

-- | Transactional form of 'markOutboxSentBatch' for atomic batch finalization.
markOutboxSentBatchTx :: [OutboxClaim] -> UTCTime -> Tx.Transaction Int
markOutboxSentBatchTx [] _ = pure 0
markOutboxSentBatchTx claims now =
  fromIntegral
    <$> Tx.statement
      (map (unOutboxId . (.outboxId)) claims, map (fromIntegral . (.attempt)) claims, now)
      markSentBatchStmt

claimParams :: OutboxClaim -> (UUID, Int64)
claimParams claim = (unOutboxId claim.outboxId, fromIntegral claim.attempt)

-- | Permanently reject a claimed row and retain bounded audit data.
--
-- The transition matches only a row still @publishing@ under this claim's
-- attempt. Repeating it, losing a race to recovery or to a later claim, or
-- attempting to overwrite another terminal state returns 'False' without
-- changing the row.
markOutboxRejectedTx ::
  OutboxClaim ->
  PublishRejection ->
  UTCTime ->
  Tx.Transaction Bool
markOutboxRejectedTx claim rejection now =
  Tx.statement
    ( claimParams claim,
      publishRejectionCode rejection,
      publishRejectionDetail rejection,
      now
    )
    markRejectedStmt

-- | Mark a claimed row as failed and decide whether it is retryable or dead.
--
-- If the claim's attempt is greater than or equal to @maxAttempts@, the row
-- transitions to 'OutboxDead'. Otherwise it transitions to 'OutboxFailed' with
-- @next_attempt_at = now + delay@. Returns the resulting status when a row
-- changed so the worker can update its summary counters from committed work.
--
-- Only a row still @publishing@ under this claim's attempt is updated: if the
-- row outlived 'publishingTimeout', 'outboxMaintenancePass' requeued it and
-- another worker claimed it, the original worker's late failure mark returns
-- 'Nothing' and leaves the new claim in flight.
markOutboxFailedTx ::
  OutboxClaim ->
  Text ->
  Int ->
  NominalDiffTime ->
  UTCTime ->
  Tx.Transaction (Maybe OutboxStatus)
markOutboxFailedTx claim errMsg maxAttempts delay now = do
  let nextStatus = if claim.attempt >= maxAttempts then OutboxDead else OutboxFailed
      nextAttempt = addUTCTime delay now
  changed <-
    Tx.statement
      (claimParams claim, statusText nextStatus, errMsg, nextAttempt, now)
      markFailedStmt
  pure (nextStatus <$ guard changed)

-- | Return a claimed row to @failed@ without consuming an attempt: the claim's
-- increment is undone. Fenced like every finalization, so only the claim that
-- made the increment can undo it.
--
-- Used for rows skipped because an earlier row in the same ordered group failed
-- inside the same publish batch.
markOutboxSkippedTx :: OutboxClaim -> Text -> UTCTime -> Tx.Transaction Bool
markOutboxSkippedTx claim errMsg now =
  Tx.statement (claimParams claim, errMsg, now) markSkippedStmt

-- ---------------------------------------------------------------------------
-- Encoder support
-- ---------------------------------------------------------------------------

-- | Flattened row used as the encoder input. Field order is locked to
-- the INSERT statement; the encoder threads each field through a separate
-- 'E.Params' fragment joined by 'mconcat'.
data EncodedRow = EncodedRow
  { outboxId :: !UUID,
    messageId :: !Text,
    source :: !Text,
    destination :: !Text,
    messageKey :: !(Maybe Text),
    eventType :: !Text,
    schemaVersion :: !Int64,
    contentType :: !Text,
    schemaRegistry :: !(Maybe Text),
    schemaSubject :: !(Maybe Text),
    schemaVersionRef :: !(Maybe Int64),
    schemaId :: !(Maybe Int64),
    schemaFingerprint :: !(Maybe Text),
    sourceEventId :: !(Maybe UUID),
    sourceGlobalPosition :: !(Maybe Int64),
    causationId :: !(Maybe UUID),
    correlationId :: !(Maybe UUID),
    traceparent :: !(Maybe Text),
    tracestate :: !(Maybe Text),
    payloadBytes :: !ByteString,
    attributes :: !(Maybe Value),
    occurredAt :: !UTCTime
  }
  deriving stock (Generic)

toEncodedRow :: OutboxMessage -> EncodedRow
toEncodedRow message =
  let event = message ^. #event
      mref = event ^. #schemaReference
      mtrace = event ^. #traceContext
   in EncodedRow
        { outboxId = unOutboxId (message ^. #outboxId),
          messageId = event ^. #messageId,
          source = event ^. #source,
          destination = event ^. #destination,
          messageKey = event ^. #key,
          eventType = event ^. #eventType,
          schemaVersion = fromIntegral (event ^. #schemaVersion),
          contentType = contentTypeText (event ^. #contentType),
          schemaRegistry = mref >>= (^. #registry),
          schemaSubject = mref >>= (^. #subject),
          schemaVersionRef = fmap fromIntegral (mref >>= (^. #version)),
          schemaId = mref >>= (^. #schemaId),
          schemaFingerprint = mref >>= (^. #fingerprint),
          sourceEventId = fmap unEventId (event ^. #sourceEventId),
          sourceGlobalPosition = fmap unGlobalPosition (event ^. #sourceGlobalPosition),
          causationId = fmap unEventId (event ^. #causationId),
          correlationId = fmap unEventId (event ^. #correlationId),
          traceparent = fmap (^. #traceparent) mtrace,
          tracestate = mtrace >>= (^. #tracestate),
          payloadBytes = event ^. #payloadBytes,
          attributes = event ^. #attributes,
          occurredAt = event ^. #occurredAt
        }

unEventId :: EventId -> UUID
unEventId (EventId u) = u

unGlobalPosition :: GlobalPosition -> Int64
unGlobalPosition (GlobalPosition i) = i

encodedRowEncoder :: E.Params EncodedRow
encodedRowEncoder =
  mconcat
    [ view #outboxId >$< E.param (E.nonNullable E.uuid),
      view #messageId >$< E.param (E.nonNullable E.text),
      view #source >$< E.param (E.nonNullable E.text),
      view #destination >$< E.param (E.nonNullable E.text),
      view #messageKey >$< E.param (E.nullable E.text),
      view #eventType >$< E.param (E.nonNullable E.text),
      view #schemaVersion >$< E.param (E.nonNullable E.int8),
      view #contentType >$< E.param (E.nonNullable E.text),
      view #schemaRegistry >$< E.param (E.nullable E.text),
      view #schemaSubject >$< E.param (E.nullable E.text),
      view #schemaVersionRef >$< E.param (E.nullable E.int8),
      view #schemaId >$< E.param (E.nullable E.int8),
      view #schemaFingerprint >$< E.param (E.nullable E.text),
      view #sourceEventId >$< E.param (E.nullable E.uuid),
      view #sourceGlobalPosition >$< E.param (E.nullable E.int8),
      view #causationId >$< E.param (E.nullable E.uuid),
      view #correlationId >$< E.param (E.nullable E.uuid),
      view #traceparent >$< E.param (E.nullable E.text),
      view #tracestate >$< E.param (E.nullable E.text),
      view #payloadBytes >$< E.param (E.nonNullable E.bytea),
      view #attributes >$< E.param (E.nullable E.jsonb),
      view #occurredAt >$< E.param (E.nonNullable E.timestamptz)
    ]

-- ---------------------------------------------------------------------------
-- Statements
-- ---------------------------------------------------------------------------

enqueueOutboxStmt :: Statement EncodedRow ()
enqueueOutboxStmt = preparable (enqueueOutboxSql <> " ON CONFLICT (source, message_id) DO NOTHING") encodedRowEncoder D.noResult

enqueueProducerStmt :: Statement EncodedRow Bool
enqueueProducerStmt = preparable (enqueueOutboxSql <> " ON CONFLICT DO NOTHING") encodedRowEncoder ((> 0) <$> D.rowsAffected)

enqueueOutboxSql :: Text
enqueueOutboxSql =
  """
  INSERT INTO keiro.keiro_outbox
    ( outbox_id
    , message_id
    , source
    , destination
    , message_key
    , event_type
    , schema_version
    , content_type
    , schema_registry
    , schema_subject
    , schema_version_ref
    , schema_id
    , schema_fingerprint
    , source_event_id
    , source_global_position
    , causation_id
    , correlation_id
    , traceparent
    , tracestate
    , payload_bytes
    , attributes
    , occurred_at
    )
  VALUES
    ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, $13, $14, $15, $16, $17, $18, $19, $20, $21, $22)
  """

claimStmt :: OrderingPolicy -> Statement (Int64, UTCTime) [OutboxRow]
claimStmt policy =
  preparable
    (claimSql (policyPredicates policy))
    ( contrazip2
        (E.param (E.nonNullable E.int8))
        (E.param (E.nonNullable E.timestamptz))
    )
    (D.rowList claimResultDecoder)

data PolicyPredicates = PolicyPredicates
  { preFilter :: !Text,
    postFilter :: !Text
  }
  deriving stock (Generic)

policyPredicates :: OrderingPolicy -> PolicyPredicates
policyPredicates = \case
  PerKeyHeadOfLine -> perKeyPredicates
  PerSourceStream -> perSourcePredicates
  StopTheLine -> perKeyPredicates
  BestEffort -> PolicyPredicates {preFilter = "TRUE", postFilter = "TRUE"}

perKeyPredicates :: PolicyPredicates
perKeyPredicates =
  PolicyPredicates
    { preFilter =
        """
        ( r.message_key IS NULL OR NOT EXISTS (
            SELECT 1 FROM keiro.keiro_outbox earlier
            WHERE earlier.source = r.source
              AND earlier.message_key = r.message_key
              AND earlier.enqueue_seq < r.enqueue_seq
              AND earlier.status NOT IN ('sent', 'dead', 'rejected')
              AND NOT (earlier.status IN ('pending', 'failed') AND earlier.next_attempt_at <= $2) ) )
        """,
      postFilter =
        """
        ( c.message_key IS NULL OR NOT EXISTS (
            SELECT 1 FROM keiro.keiro_outbox earlier
            WHERE earlier.source = c.source
              AND earlier.message_key = c.message_key
              AND earlier.enqueue_seq < c.enqueue_seq
              AND earlier.status NOT IN ('sent', 'dead', 'rejected')
              AND NOT EXISTS (
                SELECT 1 FROM candidate c2
                WHERE c2.outbox_id = earlier.outbox_id ) ) )
        """
    }

perSourcePredicates :: PolicyPredicates
perSourcePredicates =
  PolicyPredicates
    { preFilter =
        """
        NOT EXISTS (
          SELECT 1 FROM keiro.keiro_outbox earlier
          WHERE earlier.source = r.source
            AND earlier.enqueue_seq < r.enqueue_seq
            AND earlier.status NOT IN ('sent', 'dead', 'rejected')
            AND NOT (earlier.status IN ('pending', 'failed') AND earlier.next_attempt_at <= $2) )
        """,
      postFilter =
        """
        NOT EXISTS (
          SELECT 1 FROM keiro.keiro_outbox earlier
          WHERE earlier.source = c.source
            AND earlier.enqueue_seq < c.enqueue_seq
            AND earlier.status NOT IN ('sent', 'dead', 'rejected')
            AND NOT EXISTS (
              SELECT 1 FROM candidate c2
              WHERE c2.outbox_id = earlier.outbox_id ) )
        """
    }

claimSql :: PolicyPredicates -> Text
claimSql PolicyPredicates {preFilter, postFilter} =
  """
  WITH candidate AS (
    SELECT r.outbox_id, r.source, r.message_key, r.enqueue_seq
    FROM keiro.keiro_outbox r
    WHERE r.status IN ('pending', 'failed')
      AND r.next_attempt_at <= $2
      AND (
  """
    <> preFilter
    <> """

       )
         ORDER BY r.enqueue_seq
         LIMIT $1
         FOR UPDATE SKIP LOCKED
       ),
       ready AS (
       SELECT c.outbox_id
       FROM candidate c
       WHERE (
       """
    <> postFilter
    <> """

       )
       ),
       updated AS (
       UPDATE keiro.keiro_outbox kt
       SET status = 'publishing', attempt_count = kt.attempt_count + 1, updated_at = $2
       FROM ready
       WHERE kt.outbox_id = ready.outbox_id
       RETURNING

       """
    <> rowColumns
    <> """

       )
       SELECT

       """
    <> unqualifiedRowColumns
    <> """

       FROM updated
       ORDER BY enqueue_seq
       """

rowColumns :: Text
rowColumns =
  """
  kt.outbox_id, kt.message_id, kt.source, kt.destination, kt.message_key,
  kt.event_type, kt.schema_version, kt.content_type, kt.schema_registry,
  kt.schema_subject, kt.schema_version_ref, kt.schema_id, kt.schema_fingerprint,
  kt.source_event_id, kt.source_global_position, kt.causation_id,
  kt.correlation_id, kt.traceparent, kt.tracestate, kt.payload_bytes,
  kt.attributes, kt.occurred_at, kt.status, kt.attempt_count,
  kt.next_attempt_at, kt.last_error, kt.published_at, kt.rejected_at,
  kt.rejection_code, kt.rejection_detail, kt.created_at, kt.updated_at, kt.enqueue_seq
  """

unqualifiedRowColumns :: Text
unqualifiedRowColumns =
  """
  outbox_id, message_id, source, destination, message_key,
  event_type, schema_version, content_type, schema_registry,
  schema_subject, schema_version_ref, schema_id, schema_fingerprint,
  source_event_id, source_global_position, causation_id,
  correlation_id, traceparent, tracestate, payload_bytes,
  attributes, occurred_at, status, attempt_count,
  next_attempt_at, last_error, published_at, rejected_at,
  rejection_code, rejection_detail, created_at, updated_at, enqueue_seq
  """

claimResultDecoder :: D.Row OutboxRow
claimResultDecoder = outboxRowDecoder

countBacklogStmt :: Statement () Int
countBacklogStmt =
  preparable
    "SELECT COUNT(*)::bigint FROM keiro.keiro_outbox WHERE status IN ('pending', 'failed')"
    E.noParams
    (fmap fromIntegral (D.singleRow (D.column (D.nonNullable D.int8))))

gcSentStmt :: Statement UTCTime Int64
gcSentStmt =
  preparable
    """
    WITH deleted AS (
      DELETE FROM keiro.keiro_outbox
      WHERE status = 'sent' AND published_at < $1
      RETURNING 1
    )
    SELECT COALESCE(COUNT(*), 0)::bigint FROM deleted
    """
    (E.param (E.nonNullable E.timestamptz))
    (D.singleRow (D.column (D.nonNullable D.int8)))

deadLetterStuckStmt :: Statement (UTCTime, Int64, UTCTime) Int64
deadLetterStuckStmt =
  preparable
    """
    UPDATE keiro.keiro_outbox
    SET status = 'dead',
        last_error = COALESCE(last_error, 'reclaimed: publisher crashed mid-publish'),
        updated_at = $3
    WHERE status = 'publishing'
      AND updated_at <= $1
      AND attempt_count >= $2
    """
    ( contrazip3
        (E.param (E.nonNullable E.timestamptz))
        (E.param (E.nonNullable E.int8))
        (E.param (E.nonNullable E.timestamptz))
    )
    D.rowsAffected

requeueStuckStmt :: Statement (UTCTime, Int64, UTCTime) Int64
requeueStuckStmt =
  preparable
    """
    UPDATE keiro.keiro_outbox
    SET status = 'failed',
        updated_at = $3
    WHERE status = 'publishing'
      AND updated_at <= $1
      AND attempt_count < $2
    """
    ( contrazip3
        (E.param (E.nonNullable E.timestamptz))
        (E.param (E.nonNullable E.int8))
        (E.param (E.nonNullable E.timestamptz))
    )
    D.rowsAffected

-- The finalize statements below are fenced on the claim: $1 is the row id and

-- $2 the attempt_count the claim returned (see 'OutboxClaim').

claimEncoder :: E.Params (UUID, Int64)
claimEncoder = (contrazip2 (E.param (E.nonNullable E.uuid)) (E.param (E.nonNullable E.int8)))

markSentStmt :: Statement ((UUID, Int64), UTCTime) Bool
markSentStmt =
  preparable
    """
    UPDATE keiro.keiro_outbox
    SET status = 'sent',
        published_at = $3,
        last_error = NULL,
        updated_at = $3
    WHERE outbox_id = $1
      AND attempt_count = $2
      AND status = 'publishing'
    """
    ( contrazip2
        claimEncoder
        (E.param (E.nonNullable E.timestamptz))
    )
    ((> 0) <$> D.rowsAffected)

-- | A join against the claims, each probing @keiro_outbox_pkey@ once.
markSentBatchStmt :: Statement ([UUID], [Int64], UTCTime) Int64
markSentBatchStmt =
  preparable
    """
    UPDATE keiro.keiro_outbox AS o
    SET status = 'sent',
        published_at = $3,
        last_error = NULL,
        updated_at = $3
    FROM unnest($1::uuid[], $2::bigint[]) AS claim(outbox_id, attempt_count)
    WHERE o.outbox_id = claim.outbox_id
      AND o.attempt_count = claim.attempt_count
      AND o.status = 'publishing'
    """
    ( contrazip3
        (E.param (E.nonNullable (E.foldableArray (E.nonNullable E.uuid))))
        (E.param (E.nonNullable (E.foldableArray (E.nonNullable E.int8))))
        (E.param (E.nonNullable E.timestamptz))
    )
    D.rowsAffected

markRejectedStmt :: Statement ((UUID, Int64), Text, Maybe Text, UTCTime) Bool
markRejectedStmt =
  preparable
    """
    UPDATE keiro.keiro_outbox
    SET status = 'rejected',
        rejected_at = $5,
        rejection_code = $3,
        rejection_detail = $4,
        last_error = NULL,
        published_at = NULL,
        updated_at = $5
    WHERE outbox_id = $1
      AND attempt_count = $2
      AND status = 'publishing'
    """
    ( contrazip4
        claimEncoder
        (E.param (E.nonNullable E.text))
        (E.param (E.nullable E.text))
        (E.param (E.nonNullable E.timestamptz))
    )
    ((> 0) <$> D.rowsAffected)

markFailedStmt :: Statement ((UUID, Int64), Text, Text, UTCTime, UTCTime) Bool
markFailedStmt =
  preparable
    """
    UPDATE keiro.keiro_outbox
    SET status = $3,
        last_error = $4,
        next_attempt_at = $5,
        updated_at = $6
    WHERE outbox_id = $1
      AND attempt_count = $2
      AND status = 'publishing'
    """
    ( contrazip5
        claimEncoder
        (E.param (E.nonNullable E.text))
        (E.param (E.nonNullable E.text))
        (E.param (E.nonNullable E.timestamptz))
        (E.param (E.nonNullable E.timestamptz))
    )
    ((> 0) <$> D.rowsAffected)

markSkippedStmt :: Statement ((UUID, Int64), Text, UTCTime) Bool
markSkippedStmt =
  preparable
    """
    UPDATE keiro.keiro_outbox
    SET status = 'failed',
        attempt_count = GREATEST(attempt_count - 1, 0),
        last_error = $3,
        next_attempt_at = $4,
        updated_at = $4
    WHERE outbox_id = $1
      AND attempt_count = $2
      AND status = 'publishing'
    """
    ( contrazip3
        claimEncoder
        (E.param (E.nonNullable E.text))
        (E.param (E.nonNullable E.timestamptz))
    )
    ((> 0) <$> D.rowsAffected)

lookupOutboxStmt :: Statement UUID (Maybe OutboxRow)
lookupOutboxStmt =
  preparable
    (selectAllSql <> " WHERE outbox_id = $1")
    (E.param (E.nonNullable E.uuid))
    (D.rowMaybe outboxRowDecoder)

listOutboxStmt :: Statement Text [OutboxRow]
listOutboxStmt =
  preparable
    (selectAllSql <> " WHERE source = $1 ORDER BY enqueue_seq")
    (E.param (E.nonNullable E.text))
    (D.rowList outboxRowDecoder)

-- | The status is a literal in the statement text, built from the closed
-- 'OutboxStatus' type as 'claimStmt' builds its text from the policy:
-- PostgreSQL cannot prove that a parameter satisfies a partial index's
-- predicate, so a parameterized status could never use the source-order index.
listOutboxPageStmt :: Maybe OutboxStatus -> Statement (Text, Int64, Maybe Text, Int64) [OutboxRow]
listOutboxPageStmt status =
  preparable
    ( selectAllSql
        <> " WHERE source = $1 AND enqueue_seq > $2"
        <> maybe "" (\expected -> " AND status = '" <> statusText expected <> "'") status
        <> " AND ($3::text IS NULL OR destination = $3) ORDER BY enqueue_seq LIMIT $4"
    )
    ( contrazip4
        (E.param (E.nonNullable E.text))
        (E.param (E.nonNullable E.int8))
        (E.param (E.nullable E.text))
        (E.param (E.nonNullable E.int8))
    )
    (D.rowList outboxRowDecoder)

listStuckOutboxStmt :: Statement UTCTime [OutboxRow]
listStuckOutboxStmt =
  preparable
    (selectAllSql <> " WHERE status = 'publishing' AND updated_at < $1 ORDER BY updated_at, outbox_id")
    (E.param (E.nonNullable E.timestamptz))
    (D.rowList outboxRowDecoder)

listSentOutboxGcCandidatesStmt :: Statement UTCTime [OutboxRow]
listSentOutboxGcCandidatesStmt =
  preparable
    (selectAllSql <> " WHERE status = 'sent' AND published_at < $1 ORDER BY published_at, outbox_id")
    (E.param (E.nonNullable E.timestamptz))
    (D.rowList outboxRowDecoder)

selectAllSql :: Text
selectAllSql =
  """
  SELECT outbox_id, message_id, source, destination, message_key, event_type,
         schema_version, content_type, schema_registry, schema_subject,
         schema_version_ref, schema_id, schema_fingerprint, source_event_id,
         source_global_position, causation_id, correlation_id, traceparent,
         tracestate, payload_bytes, attributes, occurred_at, status,
         attempt_count, next_attempt_at, last_error, published_at, rejected_at,
         rejection_code, rejection_detail, created_at, updated_at, enqueue_seq
  FROM keiro.keiro_outbox
  """

outboxRowDecoder :: D.Row OutboxRow
outboxRowDecoder = fmap assembleRow rawRowDecoder

data RawRow = RawRow
  { outboxId :: !OutboxId,
    messageId :: !Text,
    source :: !Text,
    destination :: !Text,
    key :: !(Maybe Text),
    eventType :: !Text,
    schemaVersion :: !Int,
    contentType :: !Text,
    schemaRegistry :: !(Maybe Text),
    schemaSubject :: !(Maybe Text),
    schemaVersionRef :: !(Maybe Int),
    schemaId :: !(Maybe Int64),
    schemaFingerprint :: !(Maybe Text),
    sourceEventId :: !(Maybe EventId),
    sourceGlobalPosition :: !(Maybe GlobalPosition),
    causationId :: !(Maybe EventId),
    correlationId :: !(Maybe EventId),
    traceparent :: !(Maybe Text),
    tracestate :: !(Maybe Text),
    payloadBytes :: !ByteString,
    attributes :: !(Maybe Value),
    occurredAt :: !UTCTime,
    status :: !OutboxStatus,
    attemptCount :: !Int,
    nextAttemptAt :: !UTCTime,
    lastError :: !(Maybe Text),
    publishedAt :: !(Maybe UTCTime),
    rejectedAt :: !(Maybe UTCTime),
    rejectionCode :: !(Maybe Text),
    rejectionDetail :: !(Maybe Text),
    createdAt :: !UTCTime,
    updatedAt :: !UTCTime,
    enqueueSeq :: !EnqueueSeq
  }
  deriving stock (Generic)

rawRowDecoder :: D.Row RawRow
rawRowDecoder =
  RawRow
    <$> (OutboxId <$> D.column (D.nonNullable D.uuid))
    <*> D.column (D.nonNullable D.text)
    <*> D.column (D.nonNullable D.text)
    <*> D.column (D.nonNullable D.text)
    <*> D.column (D.nullable D.text)
    <*> D.column (D.nonNullable D.text)
    <*> (fromIntegral <$> D.column (D.nonNullable D.int8))
    <*> D.column (D.nonNullable D.text)
    <*> D.column (D.nullable D.text)
    <*> D.column (D.nullable D.text)
    <*> (fmap fromIntegral <$> D.column (D.nullable D.int8))
    <*> D.column (D.nullable D.int8)
    <*> D.column (D.nullable D.text)
    <*> (fmap EventId <$> D.column (D.nullable D.uuid))
    <*> (fmap GlobalPosition <$> D.column (D.nullable D.int8))
    <*> (fmap EventId <$> D.column (D.nullable D.uuid))
    <*> (fmap EventId <$> D.column (D.nullable D.uuid))
    <*> D.column (D.nullable D.text)
    <*> D.column (D.nullable D.text)
    <*> D.column (D.nonNullable D.bytea)
    <*> D.column (D.nullable D.jsonb)
    <*> D.column (D.nonNullable D.timestamptz)
    <*> D.column (D.nonNullable (D.refine parseStatus D.text))
    <*> (fromIntegral <$> D.column (D.nonNullable D.int8))
    <*> D.column (D.nonNullable D.timestamptz)
    <*> D.column (D.nullable D.text)
    <*> D.column (D.nullable D.timestamptz)
    <*> D.column (D.nullable D.timestamptz)
    <*> D.column (D.nullable D.text)
    <*> D.column (D.nullable D.text)
    <*> D.column (D.nonNullable D.timestamptz)
    <*> D.column (D.nonNullable D.timestamptz)
    <*> (EnqueueSeq <$> D.column (D.nonNullable D.int8))

assembleRow :: RawRow -> OutboxRow
assembleRow raw =
  let traceContext = case raw ^. #traceparent of
        Nothing -> Nothing
        Just tp -> Just (TraceContext tp (raw ^. #tracestate))
      schemaReference =
        case ( raw ^. #schemaRegistry,
               raw ^. #schemaSubject,
               raw ^. #schemaVersionRef,
               raw ^. #schemaId,
               raw ^. #schemaFingerprint
             ) of
          (Nothing, Nothing, Nothing, Nothing, Nothing) -> Nothing
          _ ->
            Just
              ( SchemaReference
                  (raw ^. #schemaRegistry)
                  (raw ^. #schemaSubject)
                  (raw ^. #schemaVersionRef)
                  (raw ^. #schemaId)
                  (raw ^. #schemaFingerprint)
              )
      event =
        IntegrationEvent
          { messageId = raw ^. #messageId,
            source = raw ^. #source,
            destination = raw ^. #destination,
            key = raw ^. #key,
            eventType = raw ^. #eventType,
            schemaVersion = raw ^. #schemaVersion,
            contentType = if raw ^. #contentType == "application/json" then ApplicationJson else OtherContentType (raw ^. #contentType),
            schemaReference,
            sourceEventId = raw ^. #sourceEventId,
            sourceGlobalPosition = raw ^. #sourceGlobalPosition,
            payloadBytes = raw ^. #payloadBytes,
            occurredAt = raw ^. #occurredAt,
            causationId = raw ^. #causationId,
            correlationId = raw ^. #correlationId,
            traceContext,
            attributes = raw ^. #attributes
          }
   in OutboxRow
        { outboxId = raw ^. #outboxId,
          enqueueSeq = raw ^. #enqueueSeq,
          event,
          status = raw ^. #status,
          attemptCount = raw ^. #attemptCount,
          nextAttemptAt = raw ^. #nextAttemptAt,
          lastError = raw ^. #lastError,
          publishedAt = raw ^. #publishedAt,
          rejectedAt = raw ^. #rejectedAt,
          rejection =
            (\code -> PublishRejection code (raw ^. #rejectionDetail))
              <$> raw
                ^. #rejectionCode,
          createdAt = raw ^. #createdAt,
          updatedAt = raw ^. #updatedAt
        }
