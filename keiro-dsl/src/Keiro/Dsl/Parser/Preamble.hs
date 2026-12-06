-- | Released-language preamble recognition and source selection.
module Keiro.Dsl.Parser.Preamble
  ( contextualDiagnostic,
    pDeclaredPreamble,
    selectSourceLanguage,
  )
where

import Data.Char (isAscii, isDigit)
import Data.List.NonEmpty qualified as NE
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Read qualified as TR
import Keiro.Dsl.Frontend.Internal
import Keiro.Dsl.Grammar (Loc (..))
import Keiro.Dsl.LanguageVersion
import Keiro.Dsl.Parser.Core
import Keiro.Dsl.Source
import Numeric.Natural (Natural)
import Text.Megaparsec
import Text.Megaparsec.Char (char)

contextualDiagnostic :: FilePath -> SourceLanguage -> ContextualParseFailure -> SourceLanguageDiagnostic
contextualDiagnostic src sourceLanguage contextual =
  SourceLanguageDiagnostic
    { errorCode = code,
      source = src,
      loc = Loc line,
      token = case code of
        LanguageFeatureRequiresVersion -> Just (languageVersionText effectiveVersion)
        _ -> Nothing,
      declaredVersion = case code of
        LanguageFeatureRequiresVersion -> Just effectiveVersion
        _ -> Nothing,
      supportedVersions = case (.feature) contextual of
        Nothing -> supportedLanguageVersions
        Just feature -> case NE.nonEmpty (languageVersionsSupportingFeature feature) of
          Just versions -> versions
          Nothing -> supportedLanguageVersions
    }
  where
    code = (.code) contextual
    SourceSpan {start = SourcePoint {line}} = (.span) contextual
    effectiveVersion = effectiveLanguageVersion sourceLanguage

-- | Consume a preamble already validated by 'selectSourceLanguage'. This
-- parser is also reused at grammar boundaries to recognize only complete
-- preamble syntax, never a nested identifier whose spelling is @language@.
pDeclaredPreamble :: P ()
pDeclaredPreamble = do
  keyword "language"
  keyword "keiro-dsl"
  _ <- lexeme (some asciiDigit)
  pure ()

-- | A first-line clause, with its original source span for diagnostics.
data InitialLanguageClause = InitialLanguageClause
  { span :: !SourceSpan,
    text :: !Text
  }

-- | Source selection precedes body parsing. The grammar supplies the
-- misplaced-preamble search because only it knows where declarations stop.
selectSourceLanguage :: (Text -> Maybe SourceSpan) -> FilePath -> Text -> Either FrontendFailure SourceLanguage
selectSourceLanguage misplacedPreamble src input = do
  (initialClause, startSpan) <- case runParser pInitialLanguageClause src input of
    Left bundle ->
      Left
        ( frontendFailureFromBody
            SourceSelectionPhase
            (bundleFailureSpan bundle)
            (bundleMessage bundle)
            (bundleExpected bundle)
            (BodyGrammarFailure (T.pack (errorBundlePretty bundle)))
        )
    Right value -> Right value
  case initialClause of
    Nothing -> case misplacedPreamble input of
      Just misplacedSpan -> Left (sourceFailure MisplacedLanguagePreamble misplacedSpan Nothing Nothing)
      Nothing -> Left (sourceFailure MissingLanguageDeclaration startSpan Nothing Nothing)
    Just languageClause -> do
      version <- parsePreamble languageClause
      let clauseSpan = (.span) languageClause
          versionToken = Just (languageVersionText version)
      if version == currentStableLanguageVersion
        then Right (DeclaredLanguage (Loc (startLine clauseSpan)))
        else
          let code = if version < currentStableLanguageVersion then RetiredLanguageVersion else UnsupportedLanguageVersion
           in Left (sourceFailure code clauseSpan versionToken (Just version))
  where
    sourceFailure code sourceSpan tokenText declared =
      frontendFailureFromSourceDiagnostic
        SourceSelectionPhase
        sourceSpan
        Nothing
        SourceLanguageDiagnostic
          { errorCode = code,
            source = src,
            loc = Loc (startLine sourceSpan),
            token = tokenText,
            declaredVersion = declared,
            supportedVersions = supportedLanguageVersions
          }

    parsePreamble line = case T.words ((.text) line) of
      ["language", "keiro-dsl", tokenText]
        | T.all (\c -> isAscii c && isDigit c) tokenText && not (T.null tokenText) ->
            case TR.decimal tokenText :: Either String (Natural, Text) of
              Right (value, "") -> case languageVersion value of
                Just version -> Right version
                Nothing -> invalid line tokenText
              _ -> invalid line tokenText
      wordsFound -> invalid line (T.unwords wordsFound)

    invalid line tokenText =
      Left (sourceFailure InvalidLanguageVersion ((.span) line) (Just tokenText) Nothing)

pInitialLanguageClause :: P (Maybe InitialLanguageClause, SourceSpan)
pInitialLanguageClause = do
  sc
  startSpan <- spanOf <$> withOwnedSpan (pure ())
  clause <- optional pLanguageClause
  pure (clause, startSpan)
  where
    pLanguageClause = do
      _ <- lookAhead (chunk "language" *> notFollowedBy (identChar <|> (char '-' *> identChar)))
      locatedLine <- withOwnedSpan (takeWhileP (Just "language preamble") (\c -> c /= '\n' && c /= '\r'))
      let rawLine = locatedValue locatedLine
      let content = T.strip (T.takeWhile (/= '#') rawLine)
      pure InitialLanguageClause {span = spanOf locatedLine, text = content}
