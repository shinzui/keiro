module Main (main) where

import MappedQueryProof qualified
import ProjectionCatalogProof qualified

main :: IO ()
main = do
  MappedQueryProof.runProof
  ProjectionCatalogProof.runProof
