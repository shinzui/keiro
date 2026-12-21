{-# LANGUAGE DerivingStrategies #-}

-- | Consumer-owned Natural wrappers. The constructors are private: generated
-- code reaches the representation only through the named witnesses.
module Wrapper.Domain
  ( Count,
    count,
    countValue,
    countWitness,
    zeroCount,
  )
where

import Data.Aeson (FromJSON (..), ToJSON (..), object, withObject, (.:), (.=))
import Data.Proxy (Proxy)
import Data.Text (Text)
import Keiki.Core (NaturalWitness, naturalWitness)
import Keiki.Shape (CanonicalTypeName (..))
import Numeric.Natural (Natural)

newtype Count = Count Natural
  deriving stock (Eq, Show)

count :: Natural -> Count
count = Count

countValue :: Count -> Natural
countValue (Count value) = value

countWitness :: NaturalWitness Count
countWitness = naturalWitness

zeroCount :: Count
zeroCount = Count 0

instance CanonicalTypeName Count where
  canonicalTypeName :: Proxy Count -> Text
  canonicalTypeName _ = "wrapper.Count.v1"

instance ToJSON Count where
  toJSON (Count value) = object ["value" .= value]

instance FromJSON Count where
  parseJSON = withObject "Count" $ \fields -> Count <$> fields .: "value"
