{-# LANGUAGE DerivingStrategies #-}

-- | Consumer-owned Natural wrappers. The constructors are private: generated
-- code reaches the representation only through the named witnesses.
module Wrapper.Domain
  ( Count,
    count,
    countValue,
    countWitness,
    zeroCount,
    Level,
    level,
    levelValue,
    levelWitness,
    zeroLevel,
    Revision,
    revision,
    revisionValue,
    revisionWitness,
    zeroRevision,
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

newtype Level = Level Natural
  deriving stock (Eq, Show)

level :: Natural -> Level
level = Level

levelValue :: Level -> Natural
levelValue (Level value) = value

levelWitness :: NaturalWitness Level
levelWitness = naturalWitness

zeroLevel :: Level
zeroLevel = Level 0

instance CanonicalTypeName Level where
  canonicalTypeName :: Proxy Level -> Text
  canonicalTypeName _ = "wrapper.Level.v1"

instance ToJSON Level where
  toJSON (Level value) = object ["value" .= value]

instance FromJSON Level where
  parseJSON = withObject "Level" $ \fields -> Level <$> fields .: "value"

newtype Revision = Revision Natural
  deriving stock (Eq, Show)

revision :: Natural -> Revision
revision = Revision

revisionValue :: Revision -> Natural
revisionValue (Revision value) = value

revisionWitness :: NaturalWitness Revision
revisionWitness = naturalWitness

zeroRevision :: Revision
zeroRevision = Revision 0

instance CanonicalTypeName Revision where
  canonicalTypeName :: Proxy Revision -> Text
  canonicalTypeName _ = "wrapper.Revision.v1"

instance ToJSON Revision where
  toJSON (Revision value) = object ["value" .= value]

instance FromJSON Revision where
  parseJSON = withObject "Revision" $ \fields -> Revision <$> fields .: "value"
