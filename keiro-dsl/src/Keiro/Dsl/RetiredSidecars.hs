-- | Detection of sidecar names written by releases before 0.11.0.0.
--
-- This release never renames, backs up or rewrites a sidecar. An output tree
-- that still holds a retired name is refused before any ledger is read or any
-- directory is created, and the refusal names each file together with the
-- current name it corresponds to. @keiro-dsl@ 0.27.0.0 is the release that
-- migrates such a tree. This module is the only place the retired names are
-- spelled.
--
-- This module is internal to keiro-dsl and not covered by the package versioning policy; see the package description for the supported modules.
module Keiro.Dsl.RetiredSidecars
  ( SidecarScope (..),
    RetiredSidecar (..),
    findRetiredSidecars,
  )
where

import Control.Monad (filterM)
import Data.List (nub)
import Data.Text (Text)
import Data.Text qualified as T
import Keiro.Dsl.SidecarNames
  ( conformanceLedgerFileName,
    contextCabalFragmentFileName,
    contextLedgerFileName,
    workspaceCabalFragmentFileName,
    workspaceLedgerFileName,
  )
import System.Directory (doesDirectoryExist, doesFileExist, listDirectory)
import System.FilePath ((</>))

-- | Whose sidecars a scaffold run owns: one context, or one workspace service
-- together with the context its members share.
data SidecarScope
  = -- | A single-specification scaffold of this context.
    ContextSidecars !Text
  | -- | A workspace scaffold of this service into this context. The retired
    --       context ledger is included because a workspace run reads context
    --       history to adopt it.
    WorkspaceSidecars !Text !Text
  deriving stock (Eq, Show)

-- | A file under a retired sidecar name.
data RetiredSidecar = RetiredSidecar
  { -- | The retired file, joined to the scaffold output root.
    retiredPath :: !FilePath,
    -- | The current file name it corresponds to, relative to the directory
    -- holding the retired file.
    currentName :: !FilePath
  }
  deriving stock (Eq, Show)

-- | Every retired sidecar under @out@ for the given scope: the exact
-- scope-specific names in the output root, and a retired conformance record in
-- the planned conformance package directory (when one is planned) or in any
-- directory at most 'conformanceRecordSearchDepth' levels below @out@.
--
-- Earlier releases left recoverable originals under
-- @.keiro-dsl-name-migrations@; that directory is never searched, so its
-- contents never cause a refusal.
findRetiredSidecars :: FilePath -> SidecarScope -> Maybe FilePath -> IO [RetiredSidecar]
findRetiredSidecars out scope plannedConformanceDirectory = do
  scoped <- filterM (doesFileExist . (.retiredPath)) (map rooted (scopeNames scope))
  searched <- conformanceRecordDirectories out
  let directories = nub (maybe [] pure plannedConformanceDirectory <> searched)
  conformance <-
    filterM
      (doesFileExist . (.retiredPath))
      [ RetiredSidecar (out </> directory </> retiredConformanceRecordFileName) conformanceLedgerFileName
      | directory <- directories
      ]
  pure (scoped <> conformance)
  where
    rooted (retired, current) = RetiredSidecar (out </> retired) current

scopeNames :: SidecarScope -> [(FilePath, FilePath)]
scopeNames = \case
  ContextSidecars context ->
    [ retiredContextLedger context,
      ("keiro-dsl-manifest." <> T.unpack context <> ".txt", contextCabalFragmentFileName context)
    ]
  WorkspaceSidecars service context ->
    [ ("keiro-dsl-scaffold-record.workspace." <> T.unpack service <> ".txt", workspaceLedgerFileName service),
      ("keiro-dsl-manifest.workspace." <> T.unpack service <> ".txt", workspaceCabalFragmentFileName service),
      retiredContextLedger context
    ]
  where
    retiredContextLedger context =
      ("keiro-dsl-scaffold-record." <> T.unpack context <> ".txt", contextLedgerFileName context)

retiredConformanceRecordFileName :: FilePath
retiredConformanceRecordFileName = "keiro-dsl-conformance-record.txt"

-- | Directories below @out@ (excluding @out@ itself) that may hold a retired
-- conformance record. Bounded to the depth generated conformance packages use,
-- so it never walks a consumer's whole source tree.
conformanceRecordDirectories :: FilePath -> IO [FilePath]
conformanceRecordDirectories out = descend conformanceRecordSearchDepth ""
  where
    descend :: Int -> FilePath -> IO [FilePath]
    descend depth relative
      | depth < 0 = pure []
      | otherwise = do
          entries <- listDirectorySafe (out </> relative)
          children <-
            filterM
              (\name -> doesDirectoryExist (out </> relative </> name))
              [name | name <- entries, name /= nameMigrationBackupRoot]
          nested <-
            concat
              <$> traverse
                (\name -> descend (depth - 1) (if null relative then name else relative </> name))
                children
          pure ((if null relative then [] else [relative]) <> nested)

-- | Generated conformance packages sit at most this many directories below the
-- scaffold output root (@<out>/<package-dir>/@ plus room for a nested layout).
conformanceRecordSearchDepth :: Int
conformanceRecordSearchDepth = 3

-- | Where earlier releases kept the originals of retired sidecars. Never read.
nameMigrationBackupRoot :: FilePath
nameMigrationBackupRoot = ".keiro-dsl-name-migrations"

listDirectorySafe :: FilePath -> IO [FilePath]
listDirectorySafe path = do
  exists <- doesDirectoryExist path
  if exists then listDirectory path else pure []
