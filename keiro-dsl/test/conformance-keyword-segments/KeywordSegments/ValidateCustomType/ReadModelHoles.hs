-- This is a HAND-OWNED hole module. keiro-dsl creates it once and never overwrites it.
module KeywordSegments.ValidateCustomType.ReadModelHoles
  ( validateCustomTypeQuery
  ) where

import Generated.KeywordSegments.Nominals (parseSubscriptionId, subscriptionIdText)
import Generated.KeywordSegments.ValidateCustomType.QueryContract (ValidateCustomTypeQueryInput, ValidateCustomTypeQueryResult)
import Generated.KeywordSegments.ValidateCustomType.ReadModelTable (validateCustomTypeQualifiedTable)
import Hasql.Decoders qualified as Decoders
import Hasql.Encoders qualified as Encoders
import Hasql.Statement (preparable)
import Hasql.Transaction qualified as Tx

validateCustomTypeQuery :: ValidateCustomTypeQueryInput -> Tx.Transaction ValidateCustomTypeQueryResult
validateCustomTypeQuery input =
  Tx.statement (subscriptionIdText input) $
    preparable
      ("SELECT subscription_id FROM " <> validateCustomTypeQualifiedTable <> " WHERE subscription_id = $1")
      (Encoders.param (Encoders.nonNullable Encoders.text))
      (Decoders.rowList (Decoders.column (Decoders.nonNullable (Decoders.refine parseSubscriptionId Decoders.text))))
