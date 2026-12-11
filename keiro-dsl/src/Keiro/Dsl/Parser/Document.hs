-- | Released-language dispatch and complete document composition.
module Keiro.Dsl.Parser.Document
  ( parseSurfaceSource,
  )
where

import Data.Text (Text)
import Data.Text qualified as T
import Keiro.Dsl.Frontend.Internal
import Keiro.Dsl.Grammar
import Keiro.Dsl.LanguageVersion
import Keiro.Dsl.Parser.Aggregate (pAggregate)
import Keiro.Dsl.Parser.Coordination (pProcess, pRouter)
import Keiro.Dsl.Parser.Core
import Keiro.Dsl.Parser.Declaration (pEnumDecl, pIdDecl, pRuleDecl)
import Keiro.Dsl.Parser.Integration (pContract, pEmit, pIntake, pPublisher)
import Keiro.Dsl.Parser.Mapped (pMappedTopItem)
import Keiro.Dsl.Parser.Preamble
import Keiro.Dsl.Parser.ProjectionCatalog (pExternalRead, pProjectionOwner, pProjectionRevision, pProjectionTarget, pRebuildGroup)
import Keiro.Dsl.Parser.Queue (pPgmqDispatch, pWorkqueue)
import Keiro.Dsl.Parser.ReadModel (pReadModel)
import Keiro.Dsl.Parser.Workflow (pFragment, pOperation, pWorkflow)
import Keiro.Dsl.Source
import Keiro.Dsl.Syntax
import Text.Megaparsec
import Prelude hiding (span)

parseSurfaceSource :: FilePath -> Text -> Either FrontendFailure SurfaceSource
parseSurfaceSource src input = do
  sourceLanguage <- selectSourceLanguage misplacedPreamble src input
  let context = currentFrontendContext src sourceLanguage
      parser = do
        pSourceStart
        preamble <- withOwnedSpan (sourceLanguage <$ pDeclaredPreamble)
        pSurfaceDocument context (Just preamble) DuplicateLanguagePreamble <* eof
  case runParser parser src input of
    Left bundle -> case firstContextualFailure bundle of
      Just contextual ->
        let diagnostic = contextualDiagnostic src sourceLanguage contextual
            supported = languageVersionsSupportingFeature <$> (.feature) contextual
         in Left (frontendFailureFromSourceDiagnostic BodyParsingPhase ((.span) contextual) supported diagnostic)
      Nothing ->
        Left
          ( frontendFailureFromBody
              BodyParsingPhase
              (bundleFailureSpan bundle)
              (bundleMessage bundle)
              (bundleExpected bundle)
              (BodyGrammarFailure (T.pack (errorBundlePretty bundle)))
          )
    Right surface -> Right surface
  where
    misplacedPreamble source = do
      let probeLanguage = DeclaredLanguage noLoc
          context = currentFrontendContext src probeLanguage
          parser = pSourceStart *> pSurfaceSpec context MisplacedLanguagePreamble <* eof
      bundle <- either Just (const Nothing) (runParser parser src source)
      contextual <- firstContextualFailure bundle
      if (.code) contextual == MisplacedLanguagePreamble
        then Just ((.span) contextual)
        else Nothing

currentFrontendContext :: FilePath -> SourceLanguage -> FrontendContext
currentFrontendContext src sourceLanguage = case lookupLanguageDefinition currentStableLanguageVersion of
  Just definition -> FrontendContext {source = src, language = sourceLanguage, definition}
  Nothing -> error "keiro-dsl internal invariant: current language is unregistered"

-- Top level
--------------------------------------------------------------------------------

pContextualPreamble :: SourceLanguageErrorCode -> P a
pContextualPreamble code = do
  locatedPreamble <- withOwnedSpan (try pDeclaredPreamble)
  contextualFailureAt (spanOf locatedPreamble) code

pSurfaceDocument :: FrontendContext -> Maybe (Located SourceLanguage) -> SourceLanguageErrorCode -> P SurfaceSource
pSurfaceDocument context@FrontendContext {source = sourceName, language = sourceLanguage} preamble laterPreambleCode = do
  spec <- pSurfaceSpec context laterPreambleCode
  pure SurfaceSource {source = sourceName, language = sourceLanguage, preamble, spec}

pSurfaceSpec :: FrontendContext -> SourceLanguageErrorCode -> P (Located SurfaceSpec)
pSurfaceSpec context laterPreambleCode = do
  pContextualPreamble laterPreambleCode <|> pure ()
  locatedContext <- withOwnedSpan (keyword "context" *> wireWord)
  moduleRoot <- optional (withOwnedSpan pModuleClause)
  layout <- optional (withOwnedSpan pLayoutClause)
  parsedItems <- many (withOwnedSpan (pTopItem context laterPreambleCode))
  let items = map surfaceItem parsedItems
      elements = concatMap surfaceElements parsedItems
  let contextSpan@SourceSpan {source, start} = spanOf locatedContext
      finalSpan = case reverse items of
        item : _ -> spanOf item
        [] -> case layout of
          Just value -> spanOf value
          Nothing -> maybe contextSpan spanOf moduleRoot
      SourceSpan {end} = finalSpan
  pure
    Located
      { span = SourceSpan {source, start, end},
        value = SurfaceSpec {context = locatedContext, moduleRoot, layout, items, elements}
      }
  where
    surfaceItem Located {span, value = ParsedTopItem item _} = Located {span, value = item}
    surfaceElements Located {value = ParsedTopItem _ elements} = elements

-- | @module Acme.Services@ — the optional namespace-prefix clause.
pModuleClause :: P Text
pModuleClause = keyword "module" *> pModulePrefix

-- | @layout (prefixed|collocated)@ — the optional placement-style clause.
pLayoutClause :: P Placement
pLayoutClause =
  keyword "layout"
    *> choice
      [ GeneratedPrefix <$ keyword "prefixed",
        CollocatedLeaf <$ keyword "collocated"
      ]

-- | A parsed top-level value plus any nested syntax evidence it owns.
data ParsedTopItem = ParsedTopItem !SurfaceTopItem ![Located SurfaceElement]

pTopItem :: FrontendContext -> SourceLanguageErrorCode -> P ParsedTopItem
pTopItem context laterPreambleCode =
  choice
    ( [ pContextualPreamble laterPreambleCode,
        plain (SurfaceId <$> pIdDecl context),
        plain (SurfaceEnum <$> pEnumDecl context),
        do
          (rule, elements) <- pRuleDecl context
          pure (ParsedTopItem (SurfaceRule rule) elements),
        plain (pMappedTopItem context)
      ]
        ++ [ plain (SurfaceNode . NRouter <$> pRouter context),
             do
               (process, elements) <- pProcess context
               pure (ParsedTopItem (SurfaceNode (NProcess process)) elements),
             plain (SurfaceNode . NContract <$> pContract context),
             plain (SurfaceNode . NIntake <$> pIntake context),
             plain (SurfaceNode . NEmit <$> pEmit),
             plain (SurfaceNode . NPublisher <$> pPublisher),
             plain (SurfaceNode . NWorkqueue <$> pWorkqueue context),
             plain (SurfaceNode . NPgmqDispatch <$> pPgmqDispatch),
             plain (SurfaceNode . NReadModel <$> pReadModel context),
             plain (SurfaceNode . NProjectionTarget <$> pProjectionTarget context),
             plain (SurfaceNode . NRebuildGroup <$> pRebuildGroup context),
             plain (SurfaceNode . NProjectionRevision <$> pProjectionRevision context),
             plain (SurfaceNode . NExternalRead <$> pExternalRead context),
             plain (SurfaceNode . NProjectionOwner <$> pProjectionOwner context),
             plain (SurfaceNode . NWorkflow <$> pWorkflow context),
             plain (SurfaceNode . NFragment <$> pFragment context),
             plain (SurfaceNode . NOperation <$> pOperation),
             do
               (aggregate, elements) <- pAggregate context
               pure (ParsedTopItem (SurfaceNode (NAggregate aggregate)) elements)
           ]
    )
  where
    plain parser = (`ParsedTopItem` []) <$> parser
