-- | The @keiro_read_models@ registry: schema identity and lifecycle status.
--
-- Catalog registration creates each row at projection startup. A lookup
-- preserves unknown stored status text so callers can diagnose it.
module Keiro.ReadModel.Schema
  ( -- * Metadata
    ReadModelMetadata (..),
    ReadModelStatus (..),

    -- * Lookup
    lookupReadModel,
  )
where

import Effectful (Eff, (:>))
import Hasql.Decoders qualified as D
import Hasql.Encoders qualified as E
import Hasql.Statement (Statement, preparable)
import Keiro.Prelude
import Kiroku.Store.Effect (Store)
import Kiroku.Store.Transaction (runTransaction)
import "hasql-transaction" Hasql.Transaction qualified as Tx
import Prelude qualified

-- | Lifecycle status of a registered read model.
--
-- * 'Live' — current and queryable.
-- * 'Rebuilding' — being repopulated from the event log; not yet queryable.
-- * 'Paused' — temporarily not served.
-- * 'Abandoned' — a rebuild that was given up on.
-- * 'UnknownStatus' — a database value this library version does not recognize.
data ReadModelStatus
  = Live
  | Rebuilding
  | Paused
  | Abandoned
  | UnknownStatus !Text
  deriving stock (Generic, Eq, Show)

-- | One row of the @keiro_read_models@ registry: a model's name, schema
-- identity ('version' and 'shapeHash'), the time it was last (re)built, and
-- its current 'status'.
data ReadModelMetadata = ReadModelMetadata
  { name :: !Text,
    version :: !Int,
    shapeHash :: !Text,
    -- | The group whose lifecycle gates this query model.
    rebuildGroupId :: !Text,
    lastBuiltAt :: !(Maybe UTCTime),
    status :: !ReadModelStatus
  }
  deriving stock (Generic, Eq, Show)

-- | Look up a read model's registry row by name, if it exists.
lookupReadModel :: (Store :> es) => Text -> Eff es (Maybe ReadModelMetadata)
lookupReadModel name =
  runTransaction
    $ Tx.statement name lookupReadModelStmt

lookupReadModelStmt :: Statement Text (Maybe ReadModelMetadata)
lookupReadModelStmt =
  preparable
    """
    SELECT name, version, shape_hash, rebuild_group_id, last_built_at, status
    FROM keiro.keiro_read_models
    WHERE name = $1
    """
    (E.param (E.nonNullable E.text))
    (D.rowMaybe readModelMetadataDecoder)

readModelMetadataDecoder :: D.Row ReadModelMetadata
readModelMetadataDecoder =
  ReadModelMetadata
    <$> D.column (D.nonNullable D.text)
    <*> (Prelude.fromIntegral <$> D.column (D.nonNullable D.int8))
    <*> D.column (D.nonNullable D.text)
    <*> D.column (D.nonNullable D.text)
    <*> D.column (D.nullable D.timestamptz)
    <*> (statusFromText <$> D.column (D.nonNullable D.text))

statusFromText :: Text -> ReadModelStatus
statusFromText = \case
  "live" -> Live
  "rebuilding" -> Rebuilding
  "paused" -> Paused
  "abandoned" -> Abandoned
  raw -> UnknownStatus raw
