-- | A deliberately small, lossless reader for application-owned baselines.
-- Each token retains its source spelling and preceding trivia. Never compile
-- or evaluate the module to discover a value.
module Keiro.Dsl.ConformanceExpectations (Expectations, parseExpectations, facts, splice, replaceFile) where

import Control.Exception (bracketOnError, finally)
import Control.Monad (unless, void, when)
import Data.ByteString qualified as BS
import Data.Char (isAlphaNum, isLetter, isSpace)
import Data.List (sort)
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Void (Void)
import System.Directory (copyPermissions, removeFile, renameFile)
import System.FilePath (takeDirectory, takeFileName)
import System.IO (hClose, openBinaryTempFile)
import Text.Megaparsec (Parsec, anySingle, chunk, eof, getSourcePos, many, match, notFollowedBy, runParser, satisfy, sourceColumn, takeWhile1P, takeWhileP, unPos, (<|>))
import Text.Megaparsec.Char (char, space1)
import Text.Megaparsec.Char.Lexer qualified as L
import Text.Read (readMaybe)

type Scanner = Parsec Void Text

data Token = Token {gap :: !Text, raw :: !Text, column :: !Int}

original :: Token -> Text
original t = t.gap <> t.raw

scan :: Scanner ([Token], Text)
scan = do
  (leading, ()) <- match trivia
  let next = do
        pos <- getSourcePos
        (raw, ()) <- match lexeme
        (gap, ()) <- match trivia
        pure (raw, unPos (sourceColumn pos), gap)
  chunks <- many next <* eof
  let gaps = leading : [g | (_, _, g) <- chunks]
  pure (zipWith (\g (r, col, _) -> Token g r col) gaps chunks, last gaps)
  where
    trivia = L.space space1 lineComment (L.skipBlockCommentNested "{-" "-}")
    -- A dash run followed by a symbol may be an operator, not trivia.
    lineComment = do
      _ <- chunk "--"
      _ <- takeWhileP Nothing (== '-')
      notFollowedBy (satisfy (\c -> c `elem` ("!#$%&*+./<=>?@\\^|~:" :: String)))
      void (takeWhileP Nothing (\c -> c /= '\n' && c /= '\r'))
    lexeme = do
      c <- anySingle
      case c of
        '"' -> quoted
        _
          | isAlphaNum c || c == '_' -> void (takeWhileP Nothing (\x -> isAlphaNum x || x == '_' || x == '\''))
          | c `elem` ("#;{}'|" :: String) -> fail "unsupported syntax"
          | otherwise -> pure ()
    -- Consume an escape or string gap as a unit. The String reader below
    -- decides whether the entire literal is legal.
    quoted = do
      _ <- takeWhileP Nothing (\c -> c /= '"' && c /= '\\' && c /= '\n' && c /= '\r')
      void (char '"') <|> do
        _ <- char '\\'
        _ <- (takeWhile1P Nothing isSpace *> char '\\') <|> satisfy (not . isSpace)
        quoted

data Row = Row
  { key :: !String,
    value :: !String,
    separator :: !Text,
    prefix :: !Text,
    literal :: !Text,
    suffix :: !Text,
    hasComment :: !Bool
  }

data Expectations = Expectations
  {header :: !Text, rows :: ![Row], closingGap :: !Text, footer :: !Text}

facts :: Expectations -> [(String, String)]
facts e = [(r.key, r.value) | r <- e.rows]

parseExpectations :: Text -> Either String Expectations
parseExpectations source = do
  (tokens, trailing) <- either (const (Left "unsupported syntax or unterminated string/comment")) Right (runParser scan "" source)
  let (declaration, body) = break ((== "where") . (.raw)) tokens
      name = "expectedServiceConformanceFacts"
      moduleName = ["module", "KeiroConformance", ".", "Expectations"]
      top t = t.column == 1 && "\n" `T.isInfixOf` t.gap
      binding t = top t && t.raw == name
      definitions = [i | (i, (t, u)) <- zip [0 ..] (zip body (drop 1 body)), binding t, u.raw == "="]
      occurrences = [t | t <- body, t.raw == name]
      signatures = [() | (t, u, v) <- zip3 body (drop 1 body) (drop 2 body), binding t, u.raw == ":", v.raw == ":"]
  unless (map (.raw) declaration `elem` [moduleName, moduleName <> ["(", name, ")"]]) (Left "expected module KeiroConformance.Expectations")
  start <- case definitions of
    [i] | length occurrences == 1 + length signatures, length signatures <= 1 -> Right i
    _ -> Left "expected one unambiguous top-level expectedServiceConformanceFacts binding"
  let (header, rhs) = splitAt (length declaration + start + 2) tokens
  case rhs of
    open : rest | open.raw == "[" -> do
      (rows, close, remaining) <- pairs Nothing rest
      case remaining of
        t : _ | not (top t && maybe False (isLetter . fst) (T.uncons t.raw)) || t.raw == "where" -> Left "computed expression after the list"
        _ -> pure ()
      pure (Expectations (foldMap original header <> original open) rows close.gap (close.raw <> foldMap original remaining <> trailing))
    _ -> Left "expected a literal list"
  where
    pairs Nothing (close : rest) | close.raw == "]" = Right ([], close, rest)
    pairs sep (open : k : comma : v : end : next : rest)
      | open.raw == "(",
        comma.raw == ",",
        end.raw == ")" = do
          key <- stringValue k
          value <- stringValue v
          let row =
                Row
                  key
                  value
                  (maybe "" original sep <> open.gap)
                  (open.raw <> original k <> original comma <> v.gap)
                  v.raw
                  (original end)
                  (any (not . T.all isSpace . (.gap)) [k, comma, v, end])
          case next.raw of
            "]" -> Right ([row], next, rest)
            "," -> do
              (more, close, remaining) <- pairs (Just next) rest
              pure (row : more, close, remaining)
            _ -> Left "expected a comma or the end of the list"
    pairs _ _ = Left "expected literal (String, String) pairs"
    stringValue t
      | T.isPrefixOf "\"" t.raw, Just value <- readMaybe (T.unpack t.raw) = Right value
      | otherwise = Left "expected a Haskell string literal"

-- Use the separator of a surviving row whenever it still follows another
-- row. A changed adjacency is unsafe if it could reattach a comment.
splice :: Expectations -> [(String, String)] -> Either String Text
splice e desired = do
  let old = Map.fromList [(r.key, r) | r <- e.rows]
      target = Map.fromList desired
      keys = map (.key) e.rows
      survivors = filter (`Map.member` target) keys
      additions = Map.keys (Map.difference target old)
      ordered = if keys == sort keys then Map.keys target else survivors <> additions
      structural = keys /= ordered
      ambiguous =
        any (not . T.all (\c -> isSpace c || c == ',') . (.separator)) e.rows
          || not (T.all isSpace e.closingGap)
          || any (\r -> r.hasComment && Map.notMember r.key target) e.rows
  when (structural && ambiguous) (Left "cannot safely move or remove a commented row")
  let firstGap = case e.rows of
        [] -> ""
        first : _ -> first.separator
      middle = case e.rows of
        _ : second : _ -> second.separator
        _ | "\n" `T.isInfixOf` e.closingGap -> e.closingGap <> ", "
        _ -> ", "
      render index k =
        let v = target Map.! k
            defaultGap = if index == (0 :: Int) then firstGap else middle
         in case Map.lookup k old of
              Nothing -> defaultGap <> "(" <> shown k <> ", " <> shown v <> ")"
              Just row ->
                let gap = if index == 0 || not ("," `T.isInfixOf` row.separator) then defaultGap else row.separator
                 in gap <> row.prefix <> (if v == row.value then row.literal else shown v) <> row.suffix
      endGap = if structural && null ordered then "" else e.closingGap
      candidate = e.header <> T.concat (zipWith render [0 ..] ordered) <> endGap <> e.footer
  checked <- parseExpectations candidate
  unless (sort (facts checked) == Map.toAscList target) (Left "edited facts failed the round-trip check")
  pure candidate
  where
    shown = T.pack . show

replaceFile :: FilePath -> BS.ByteString -> Text -> IO ()
replaceFile path originalBytes candidate =
  bracketOnError
    (openBinaryTempFile (takeDirectory path) (takeFileName path <> ".tmp"))
    (\(tmp, handle) -> hClose handle `finally` removeFile tmp)
    $ \(tmp, handle) -> do
      BS.hPut handle (TE.encodeUtf8 candidate)
      hClose handle
      copyPermissions path tmp
      current <- BS.readFile path
      unless (current == originalBytes) (ioError (userError "expectations changed during acceptance"))
      renameFile tmp path
