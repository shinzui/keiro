-- | A host service and the workflow fragments linked by an executable.
module Keiro.Dsl.Composition
  ( CompositionManifest (..),
    Composition (..),
    CompositionFailure (..),
    CompositionDiagnostic,
    parseCompositionManifest,
    isCompositionPath,
    resolveCompositionPath,
    loadComposition,
    loadCompositionBaseline,
    checkComposition,
    checkCompositionUnits,
    diffCompositions,
  )
where

import Control.Monad (foldM)
import Data.Bifunctor (first)
import Data.Char (toLower)
import Data.List.NonEmpty (NonEmpty (..))
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Keiro.Dsl.Diff (advisoryAt, consumerBuildContext)
import Keiro.Dsl.FoldFingerprint (FoldSurfaceError)
import Keiro.Dsl.Grammar (FragmentNode (..), Loc (..), Node (..), Spec (..), WorkflowNode (..))
import Keiro.Dsl.Parser (ParseError, parseSourceDocument, renderParseFailure)
import Keiro.Dsl.Validate (DiagnosticCode (..), FragmentDiagnostic (..), Severity (..), validateFragmentNames, validateFragmentsAgainstHost)
import Keiro.Dsl.Workspace
import Keiro.Dsl.WorkspaceDiff (WorkspaceChange (..), diffWorkspacesWithPaths)
import System.FilePath (isAbsolute, joinPath, splitDirectories, takeDirectory, takeExtension, takeFileName, (</>))

data CompositionManifest = CompositionManifest
  { name :: !Text,
    host :: !FilePath,
    fragments :: ![FilePath]
  }
  deriving stock (Eq, Show)

data Composition = Composition
  { path :: !FilePath,
    manifest :: !CompositionManifest,
    hostUnit :: !(Maybe WorkspaceSpec),
    fragmentUnits :: !(Map FilePath WorkspaceSpec)
  }
  deriving stock (Eq, Show)

newtype CompositionFailure = CompositionFailure {messages :: [Text]}
  deriving stock (Eq, Show)

type CompositionDiagnostic = WorkspaceDiagnostic

isCompositionPath :: FilePath -> Bool
isCompositionPath = (== ".keiro-composition") . map toLower . takeExtension

parseCompositionManifest :: FilePath -> Text -> Either ParseError CompositionManifest
parseCompositionManifest path source = case clauses of
  (line, ["composition", name]) : rest -> do
    (host, fragments) <- foldM readClause (Nothing, Set.empty) rest
    case host of
      Nothing -> Left (problem line "missing host clause")
      Just unit
        | Set.member unit fragments -> Left (problem line "host path is also listed as a fragment unit")
        | otherwise -> Right (CompositionManifest name unit (Set.toAscList fragments))
  (line, _) : _ -> Left (problem line "expected 'composition <name>' as the first clause")
  [] -> Left (problem 1 "expected 'composition <name>'")
  where
    clauses =
      [ (line, words')
      | (line, text) <- zip [1 :: Int ..] (T.lines source),
        let words' = T.words (T.takeWhile (/= '#') text),
        not (null words')
      ]
    readClause (host, fragments) (line, clause) = case clause of
      ["host", value] -> case host of
        Just _ -> Left (problem line "expected exactly one host clause")
        Nothing -> do
          unit <- unitPath line value
          pure (Just unit, fragments)
      ["fragments", value] -> do
        unit <- unitPath line value
        pure (host, Set.insert unit fragments)
      _ -> Left (problem line "expected 'host <path>' or 'fragments <path>'")
    unitPath line value
      | isAbsolute raw = Left (problem line "unit path must be relative to the composition")
      | isWorkspacePath unit || map toLower (takeExtension unit) == ".keiro" = Right unit
      | otherwise = Left (problem line "unit path must name a .keiro or .keiro-workspace file")
      where
        raw = T.unpack value
        unit = resolveCompositionPath "." raw
    problem line reason = T.pack path <> ":" <> T.pack (show line) <> ": " <> reason

-- | Resolve a relative path lexically, including references to sibling
-- directories. A leading parent component survives for callers to check.
resolveCompositionPath :: FilePath -> FilePath -> FilePath
resolveCompositionPath directory relative =
  case reverse (foldl' component [] (splitDirectories (directory </> relative))) of
    [] -> "."
    parts -> joinPath parts
  where
    component parts "." = parts
    component (previous : parts) ".." | previous /= ".." && previous /= "/" = parts
    component parts part = part : parts

-- | Load a composition using a source rooted at its manifest's directory.
loadComposition :: ContentSource -> FilePath -> IO (Either CompositionFailure Composition)
loadComposition source path = do
  contents <- readSource source path (takeFileName path)
  case contents >>= first (CompositionFailure . pure) . parseCompositionManifest path of
    Left failure -> pure (Left failure)
    Right manifest -> loadUnits source path manifest (Just manifest.host) manifest.fragments

-- | Reconstruct the old side when the composition itself had not been adopted.
-- The probe distinguishes a missing unit from an existing but unreadable unit.
loadCompositionBaseline ::
  ContentSource ->
  (FilePath -> IO (Either Text Bool)) ->
  Composition ->
  IO (Either CompositionFailure Composition)
loadCompositionBaseline source exists current = do
  hostPresence <- exists current.manifest.host
  fragmentPresence <- traverse exists current.manifest.fragments
  case (,) <$> hostPresence <*> sequence fragmentPresence of
    Left reason -> pure (Left (CompositionFailure [reason]))
    Right (hostPresent, fragments) ->
      loadUnits
        source
        current.path
        current.manifest
        (if hostPresent then Just current.manifest.host else Nothing)
        [unit | (unit, True) <- zip current.manifest.fragments fragments]

loadUnits ::
  ContentSource ->
  FilePath ->
  CompositionManifest ->
  Maybe FilePath ->
  [FilePath] ->
  IO (Either CompositionFailure Composition)
loadUnits source path manifest host fragments = do
  loadedHost <- traverse readUnit host
  loadedFragments <- traverse (\unit -> fmap (unit,) <$> readUnit unit) fragments
  pure $ Composition path manifest <$> sequence loadedHost <*> (Map.fromList <$> sequence loadedFragments)
  where
    readUnit unit
      | isWorkspacePath unit =
          first (CompositionFailure . renderWorkspaceFailure display) <$> loadWorkspace unitSource display
      | otherwise = do
          input <- readSource unitSource display (takeFileName unit)
          pure $ do
            raw <- input
            document <- first (CompositionFailure . pure . renderParseFailure) (parseSourceDocument display raw)
            first (CompositionFailure . pure . ((T.pack display <> ": ") <>) . T.pack . show) $
              oneMemberParsedDocumentWorkspace display document
      where
        display = takeDirectory path </> unit
        unitSource = ContentSource (source.csRead . resolveCompositionPath (takeDirectory unit))

readSource :: ContentSource -> FilePath -> FilePath -> IO (Either CompositionFailure Text)
readSource source display relative =
  first (CompositionFailure . pure . ((T.pack display <> ": ") <>)) <$> source.csRead relative

units :: Composition -> [(FilePath, WorkspaceSpec)]
units composition =
  [(composition.manifest.host, host) | Just host <- [composition.hostUnit]]
    ++ Map.toAscList composition.fragmentUnits

checkCompositionUnits :: Composition -> [CompositionDiagnostic]
checkCompositionUnits comp =
  [ diagnostic {locations = fmap qualify diagnostic.locations}
  | (unit, workspace) <- units comp,
    diagnostic <- deprecatedWorkspaceLanguageDiagnostics workspace <> checkWorkspace workspace,
    let qualify location = location {file = WorkspaceMemberFile (unitFile unit location.file)}
  ]

unitFile :: FilePath -> WorkspaceFile -> FilePath
unitFile unit WorkspaceManifestFile = unit
unitFile unit (WorkspaceMemberFile member) = resolveCompositionPath (takeDirectory unit) member

checkComposition :: Composition -> [CompositionDiagnostic]
checkComposition comp =
  local ++ [diagnostic | all ((/= Error) . (.severity)) local, issue <- crossUnit, let diagnostic = render issue]
  where
    local = checkCompositionUnits comp
    fragments = [(origin, fragment) | origin@(_, workspace) <- units comp, NFragment fragment <- workspace.mergedSpec.nodes]
    hosts =
      [ ((comp.manifest.host, workspace), host)
      | Just workspace <- [comp.hostUnit],
        NWorkflow host <- workspace.mergedSpec.nodes
      ]
    fragmentsByHost = Map.fromListWith (++) [(fragment.host, [(origin, fragment)]) | (origin, fragment) <- reverse fragments]
    hostNames = Set.fromList [host.stable | (_, host) <- hosts]
    crossUnit =
      validateFragmentNames fragments
        ++ [ FragmentDiagnostic
               (origin, fragment.loc)
               FragmentHostUnresolved
               ("fragment '" <> fragment.id <> "' names unknown host workflow '" <> fragment.host <> "'")
               Nothing
           | (origin, fragment) <- fragments,
             Set.notMember fragment.host hostNames
           ]
        ++ concat
          [ validateFragmentsAgainstHost (origin, host) (Map.findWithDefault [] host.stable fragmentsByHost)
          | (origin, host) <- hosts
          ]
    render issue =
      WorkspaceDiagnostic
        { locations = location "" issue.primary :| [location "also declared here" other | Just other <- [issue.related]],
          severity = Error,
          code = issue.code,
          sourceLanguageCause = Nothing,
          message = issue.message
        }
    location role ((unit, workspace), Loc lineNumber) = case resolveWorkspaceLine workspace lineNumber of
      Nothing -> WorkspaceLocation (WorkspaceMemberFile unit) (max 1 lineNumber) role
      Just (member, line) -> WorkspaceLocation (WorkspaceMemberFile (unitFile unit (WorkspaceMemberFile member))) line role

diffCompositions :: Composition -> Composition -> Either FoldSurfaceError [WorkspaceChange]
diffCompositions old new = do
  hostChanges <- case (old.hostUnit, new.hostUnit) of
    (Just before, Just after) -> compareUnits old.manifest.host new.manifest.host before after
    (Nothing, Just after) -> compareUnits new.manifest.host new.manifest.host (emptyWorkspaceBaseline after) after
    _ -> pure []
  fragmentChanges <-
    sequence $
      Map.elems $
        Map.intersectionWithKey (\unit -> compareUnits unit unit) old.fragmentUnits new.fragmentUnits
  pure (membership ++ hostChanges ++ concat fragmentChanges)
  where
    compareUnits oldUnit newUnit = diffWorkspacesWithPaths (qualify old oldUnit) (qualify new newUnit)
    qualify comp unit member = takeDirectory comp.path </> unitFile unit (WorkspaceMemberFile member)
    membership =
      [ advisory "host" ("host unit changed from '" <> T.pack old.manifest.host <> "' to '" <> T.pack new.manifest.host <> "'")
      | old.manifest.host /= new.manifest.host
      ]
        ++ [advisory (T.pack unit) "fragment unit added to composition" | unit <- Map.keys (Map.difference new.fragmentUnits old.fragmentUnits)]
        ++ [advisory (T.pack unit) "fragment unit removed from composition" | unit <- Map.keys (Map.difference old.fragmentUnits new.fragmentUnits)]
    advisory subject message =
      WorkspaceChange
        { change = advisoryAt (consumerBuildContext new.manifest.name []) new.manifest.name "composition-membership" subject CompositionMembershipChanged message,
          declarationSite = Nothing,
          useSites = []
        }
