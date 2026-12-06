-- | The application-owned on-call roster for the escalation worked example.
--
-- Maps a service to the responders currently on call for it, ordered by tier. The
-- 'pagingRouter' in "Jitsurei.Paging" queries this to discover *who to page* for an
-- incident — a data-dependent recipient set that is not derivable from the
-- @IncidentRaised@ event alone, which is exactly why paging is a router (effectful
-- target resolution) rather than a process manager.
module Jitsurei.OncallRoster
  ( ResponderId (..),
    responderIdText,
    Responder (..),
    lookupOncallResponders,
    initializeOncallRoster,
    initializeOncallRosterTable,
    insertOncallStmt,
    selectOncallStmt,
  )
where

import Contravariant.Extras (contrazip3)
import Data.Int (Int32)
import Data.Text (Text)
import Effectful (Eff, (:>))
import GHC.Generics (Generic)
import Hasql.Decoders qualified as D
import Hasql.Encoders qualified as E
import Hasql.Statement (Statement, preparable)
import Jitsurei.Incident (Service (..))
import Kiroku.Store.Effect (Store)
import Kiroku.Store.Transaction (runTransaction)
import "hasql-transaction" Hasql.Transaction qualified as Tx

newtype ResponderId = ResponderId Text
  deriving stock (Generic, Eq, Ord, Show)

responderIdText :: ResponderId -> Text
responderIdText (ResponderId value) = value

data Responder = Responder
  { responderId :: !ResponderId,
    tier :: !Int
  }
  deriving stock (Generic, Eq, Ord, Show)

-- | Read the current application-owned roster used by the paging router.
lookupOncallResponders :: (Store :> es) => Service -> Eff es [Responder]
lookupOncallResponders (Service service) =
  runTransaction (Tx.statement service selectOncallStmt)

initializeOncallRoster :: (Store :> es) => Eff es ()
initializeOncallRoster = runTransaction initializeOncallRosterTable

initializeOncallRosterTable :: Tx.Transaction ()
initializeOncallRosterTable =
  Tx.sql
    """
    CREATE TABLE IF NOT EXISTS jitsurei_service_oncall (
      service TEXT NOT NULL,
      responder_id TEXT NOT NULL,
      tier INT NOT NULL
    )
    """

insertOncallStmt :: Statement (Text, Text, Int32) ()
insertOncallStmt =
  preparable
    """
    INSERT INTO jitsurei_service_oncall (service, responder_id, tier)
    VALUES ($1, $2, $3)
    """
    ( contrazip3
        (E.param (E.nonNullable E.text))
        (E.param (E.nonNullable E.text))
        (E.param (E.nonNullable E.int4))
    )
    D.noResult

selectOncallStmt :: Statement Text [Responder]
selectOncallStmt =
  preparable
    """
    SELECT responder_id, tier
    FROM jitsurei_service_oncall
    WHERE service = $1
    ORDER BY tier, responder_id
    """
    (E.param (E.nonNullable E.text))
    ( D.rowList
        ( Responder
            <$> (ResponderId <$> D.column (D.nonNullable D.text))
            <*> (fromIntegral <$> D.column (D.nonNullable D.int4))
        )
    )
