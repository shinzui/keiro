-- | Deterministic identities derived from a first-class read-model declaration.
-- The validator, scaffolder, harness, and differ share these functions so captured
-- fixtures and generated runtime values cannot silently disagree.
--
-- This module is internal to keiro-dsl and not covered by the package versioning policy; see the package description for the supported modules.
module Keiro.Dsl.ReadModelShape
  ( canonicalShape,
    deriveShapeHash,
    fnv1a64,
    registryNameFor,
  )
where

import Data.Bits (shiftR, xor, (.&.), (.|.))
import Data.Text (Text)
import Data.Text qualified as T
import Data.Word (Word64)
import Keiro.Dsl.Grammar (Name, ReadModelNode (..), RmColumn (..))
import Numeric (showHex)

-- | The ordered query-row identity hashed into 'deriveShapeHash'. Every read
-- model is bound to a rebuild group, so the identity is rooted at the constant
-- @query-model@: it deliberately does not duplicate the physical authority
-- owned by the target declarations.
canonicalShape :: ReadModelNode -> Text
canonicalShape readModel =
  T.intercalate "|" ("query-model" : map columnSegment ((.columns) readModel))
  where
    columnSegment columnDecl =
      T.intercalate
        ":"
        [ (.rmcName) columnDecl,
          (.rmcType) columnDecl,
          if (.rmcRequired) columnDecl then "req" else "null"
        ]

-- | A fixed-width FNV-1a-64 digest over the canonical shape's UTF-8 bytes.
deriveShapeHash :: ReadModelNode -> Text
deriveShapeHash readModel =
  "fnv1a:" <> fnv1a64 (canonicalShape readModel)

-- | A fixed-width FNV-1a-64 digest over a 'Text' value's UTF-8 bytes.
fnv1a64 :: Text -> Text
fnv1a64 input =
  T.justifyRight 16 '0' (T.pack (showHex digest ""))
  where
    digest = foldl' step offsetBasis (concatMap utf8Bytes (T.unpack input))
    step hash byte = (hash `xor` byte) * fnvPrime

-- | The runtime registry identity derived from context and notation name.
registryNameFor :: Name -> ReadModelNode -> Text
registryNameFor name readModel =
  name <> "-" <> T.replace "_" "-" ((.name) readModel)

offsetBasis :: Word64
offsetBasis = 0xcbf29ce484222325

fnvPrime :: Word64
fnvPrime = 0x100000001b3

-- | Encode one Unicode scalar value as UTF-8 bytes, represented as 'Word64'
-- values so the hash fold needs no bytestring package dependency.
utf8Bytes :: Char -> [Word64]
utf8Bytes character
  | codePoint <= 0x7f = [byte codePoint]
  | codePoint <= 0x7ff =
      [ byte (0xc0 .|. (codePoint `shiftR` 6)),
        continuation codePoint
      ]
  | codePoint <= 0xffff =
      [ byte (0xe0 .|. (codePoint `shiftR` 12)),
        continuation (codePoint `shiftR` 6),
        continuation codePoint
      ]
  | otherwise =
      [ byte (0xf0 .|. (codePoint `shiftR` 18)),
        continuation (codePoint `shiftR` 12),
        continuation (codePoint `shiftR` 6),
        continuation codePoint
      ]
  where
    codePoint = fromEnum character
    byte = fromIntegral
    continuation value = byte (0x80 .|. (value .&. 0x3f))
