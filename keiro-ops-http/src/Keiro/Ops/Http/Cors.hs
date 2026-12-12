module Keiro.Ops.Http.Cors
  ( corsMiddleware,
    originAllowed,
    hostAllowed,
    hostGuard,
    validateAllowedHosts,
    hostNotAllowedResponse,
  )
where

import Control.Monad (guard)
import Data.Aeson (encode, object, (.=))
import Data.ByteString (ByteString)
import Data.ByteString.Char8 qualified as Bytes
import Data.Char (isAlphaNum, isAscii, toLower)
import Data.Maybe (mapMaybe)
import Data.Text (Text)
import Data.Text.Encoding (encodeUtf8)
import Network.HTTP.Types
import Network.URI (URI (..), URIAuth (..), parseURI)
import Network.Wai
import Text.Read (readMaybe)

data Origin = Origin String String Int deriving stock (Eq)

-- A serialized HTTP origin contains only scheme, host and optional port.
-- No user information, path, query, fragment, opaque/null or origin list.
parseOrigin :: ByteString -> Maybe Origin
parseOrigin bytes = do
  uri <- parseURI (Bytes.unpack bytes)
  let scheme = map toLower uri.uriScheme
  defaultPort <- case scheme of "http:" -> Just 80; "https:" -> Just 443; _ -> Nothing
  authority <- uri.uriAuthority
  guard (null uri.uriPath && null uri.uriQuery && null uri.uriFragment && null authority.uriUserInfo)
  let host = map toLower authority.uriRegName
  guard (not (null host) && all (\c -> isAscii c && (isAlphaNum c || c `elem` (".-:[]" :: String))) host)
  port <- case authority.uriPort of
    "" -> Just defaultPort
    ':' : digits | not (null digits) && all (\c -> c >= '0' && c <= '9') digits -> readMaybe digits
    _ -> Nothing
  guard (port >= 0 && port <= 65535)
  pure (Origin scheme host port)

allowedCorsOrigin :: [Text] -> RequestHeaders -> Maybe ByteString
allowedCorsOrigin origins headers = do
  [raw] <- pure [value | (key, value) <- headers, key == "Origin"]
  origin <- parseOrigin raw
  guard (any ((== Just origin) . parseOrigin . encodeUtf8) origins)
  pure raw

-- HTTP mutations and WebSocket upgrades use exactly the same origin policy.
-- Forwarded headers are deliberately excluded: TLS proxies allow-list HTTPS.
-- The same-origin fallback (an Origin equal to the Host) holds only for an
-- allowed Host: otherwise a rebound DNS name would be same-origin with itself.
originAllowed :: [Text] -> [Text] -> Bool -> RequestHeaders -> Bool
originAllowed hosts origins secure headers = case [value | (key, value) <- headers, key == "Origin"] of
  [] -> True
  [raw] -> case parseOrigin raw of
    Nothing -> False
    Just origin ->
      any ((== Just origin) . parseOrigin . encodeUtf8) origins
        || hostAllowed hosts secure headers
          && case [host | (key, host) <- headers, key == hHost] of
            [host] -> parseOrigin (scheme secure <> host) == Just origin
            _ -> False
  _ -> False

-- | An allow-list entry: a host and, when the entry names one, a port.
data HostEntry = HostEntry String (Maybe Int)

-- An entry is @host@ or @host:port@, parsed as an origin so that case and
-- brackets are normalized exactly as the request's Host is. Parsing it under
-- both default ports tells an explicit port from none.
parseHostEntry :: Text -> Maybe HostEntry
parseHostEntry entry = do
  Origin _ host plain <- parseOrigin ("http://" <> encodeUtf8 entry)
  Origin _ _ secure <- parseOrigin ("https://" <> encodeUtf8 entry)
  pure (HostEntry host (if plain == secure then Just plain else Nothing))

-- | Refuse an empty list or an entry that is not @host@ or @host:port@.
validateAllowedHosts :: [Text] -> Either Text ()
validateAllowedHosts [] = Left "the allowed host list is empty"
validateAllowedHosts hosts = case [entry | entry <- hosts, Nothing <- [parseHostEntry entry]] of
  [] -> Right ()
  invalid : _ -> Left ("allowed host is not host or host:port: " <> invalid)

-- | Exactly one Host header, naming an allowed host on an allowed port. An
-- entry without a port matches any port: a browser cannot forge the port.
hostAllowed :: [Text] -> Bool -> RequestHeaders -> Bool
hostAllowed hosts = hostAllowedParsed (mapMaybe parseHostEntry hosts)

hostAllowedParsed :: [HostEntry] -> Bool -> RequestHeaders -> Bool
hostAllowedParsed entries secure headers = case [value | (key, value) <- headers, key == hHost] of
  [raw] | Just (Origin _ host port) <- parseOrigin (scheme secure <> raw) -> any (matches host port) entries
  _ -> False
  where
    matches host port (HostEntry allowed allowedPort) = allowed == host && maybe True (== port) allowedPort

scheme :: Bool -> ByteString
scheme secure = if secure then "https://" else "http://"

-- | Refuse, before routing, CORS or an upgrade, every request whose Host is not
-- allowed. Pure: one short header parse, no permit, pool, reference or clock.
-- Over HTTP/2 Warp puts @:authority@ only in 'requestHeaderHost'.
hostGuard :: [Text] -> Middleware
hostGuard hosts = \app request respond ->
  let presented = case [header | header@(key, _) <- requestHeaders request, key == hHost] of
        [] -> maybe [] (\authority -> [(hHost, authority)]) (requestHeaderHost request)
        headers -> headers
   in if hostAllowedParsed entries (isSecure request) presented
        then app request respond
        else respond hostNotAllowedResponse
  where
    entries = mapMaybe parseHostEntry hosts

-- | The fixed refusal. It never echoes the presented header.
hostNotAllowedResponse :: Response
hostNotAllowedResponse =
  responseLBS
    (mkStatus 421 "Misdirected Request")
    [(hContentType, "application/json; charset=utf-8")]
    (encode (object ["error" .= object ["code" .= ("host_not_allowed" :: Text), "message" .= ("request host is not served here" :: Text)]]))

-- No credentials. Composition preserves already supplied surface CORS headers.
corsMiddleware :: [Text] -> Middleware
corsMiddleware [] = id
corsMiddleware origins = \app request respond ->
  case allowedCorsOrigin origins (requestHeaders request) of
    Just origin ->
      let add headers
            | any ((== "Access-Control-Allow-Origin") . fst) headers = headers
            | otherwise = ("Access-Control-Allow-Origin", origin) : ("Vary", "Origin") : headers
       in if requestMethod request == methodOptions && any ((== "Access-Control-Request-Method") . fst) (requestHeaders request)
            then respond (responseLBS status204 (add [("Access-Control-Allow-Methods", "GET, POST, OPTIONS"), ("Access-Control-Allow-Headers", maybe "Content-Type" id (lookup "Access-Control-Request-Headers" (requestHeaders request))), ("Access-Control-Max-Age", "600")]) "")
            else app request (respond . mapResponseHeaders add)
    Nothing -> app request respond
