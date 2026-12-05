-- This is a HAND-OWNED hole module. keiro-dsl creates it once and never overwrites it.
module TransferRouting.HospitalLoad.ReadModelHoles
  ( hospitalLoadQuery
  ) where

import Generated.TransferRouting.HospitalLoad.ReadModelTable (hospitalLoadQualifiedTable)
import Generated.TransferRouting.HospitalLoad.QueryContract (HospitalLoadQueryInput, HospitalLoadQueryResult)
import Conformance.DeclarativeRouter.Domain (HospitalLoadRow (..), TransferRouteInput (..))
import Data.Text (Text)
import Hasql.Decoders qualified as Decoders
import Hasql.Encoders qualified as Encoders
import Hasql.Statement (Statement, preparable)
import Hasql.Transaction qualified as Tx

-- HOLE: query "public"."hospital_load" via hospitalLoadQualifiedTable; never rely on search_path.
-- The generated QueryContract owns query input/result type identity.
-- Declared columns:
--   hospital_id text NOT NULL
--   region text NOT NULL
--   available_beds int NOT NULL
--   query_order int NOT NULL
hospitalLoadQuery :: HospitalLoadQueryInput -> Tx.Transaction HospitalLoadQueryResult
hospitalLoadQuery (TransferRouteInput _ region) = Tx.statement region candidates

-- Include ineligible rows so the proof exercises the generated predicate.
candidates :: Statement Text [HospitalLoadRow]
candidates =
  preparable
    ("SELECT hospital_id, region, available_beds FROM " <> hospitalLoadQualifiedTable <> " ORDER BY (region <> $1), query_order")
    (Encoders.param (Encoders.nonNullable Encoders.text))
    ( Decoders.rowList $
        HospitalLoadRow
          <$> Decoders.column (Decoders.nonNullable Decoders.text)
          <*> Decoders.column (Decoders.nonNullable Decoders.text)
          <*> (fromIntegral <$> Decoders.column (Decoders.nonNullable Decoders.int4))
    )
