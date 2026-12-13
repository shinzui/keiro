{-# OPTIONS_GHC -Werror=incomplete-patterns #-}

-- | The frozen fold identity used by the scaffolder and the differ.
-- Comparison evidence remains private.
--
-- This module is internal to keiro-dsl and not covered by the package versioning policy; see the package description for the supported modules.
module Keiro.Dsl.FoldFingerprint
  ( FoldSurfaceError (..),
    renderFoldSurfaceError,
    aggregateFoldFingerprintForService,
    aggregateFoldSurfaceForService,
  )
where

import Keiro.Dsl.FoldEvidence
