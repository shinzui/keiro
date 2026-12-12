-- | Operator detail that a remote client must not see. The HTTP transport
-- answers with a fixed message and writes the detail here instead.
module Keiro.Ops.Http.Diagnostics
  ( reportDetail,
    maxDetailCharacters,
  )
where

import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.IO qualified as Text
import System.IO (stderr)

-- | The longest detail written for one failure, in characters.
maxDetailCharacters :: Int
maxDetailCharacters = 4096

-- | Write @keiro-ops-http: <code>: <detail>@ to standard error as one line.
-- The detail is truncated to 'maxDetailCharacters' and its line breaks are
-- escaped, so one failure cannot flood the log or forge a second entry.
reportDetail :: Text -> Text -> IO ()
reportDetail code detail =
  Text.hPutStrLn stderr ("keiro-ops-http: " <> code <> ": " <> oneLine (Text.take maxDetailCharacters detail))
  where
    oneLine = Text.replace "\n" "\\n" . Text.replace "\r" "\\r"
