-- | Regression suite for BUG-17 and BUG-18.
--
-- BUG-18: two guarded transitions for one command out of the initial state
-- scaffold, and their per-command acceptance and forward/replay probes pass.
-- BUG-17: a transducer whose only nominal comparison is register-rooted, or
-- whose identifier literal is a comparison operand, compiles under the
-- generated-output warnings-as-errors flags. Compiling this suite is that
-- assertion. BUG-23: an all-accepted domain-outcomes aggregate's silent
-- classifier binds no unused name, so it too compiles under that flag.
module Main (main) where

import Control.Monad (forM_, unless)
import Generated.InitialGuardedPair.AllAccepted.Harness qualified as AllAccepted
import Generated.InitialGuardedPair.CommandSplit.Harness qualified as CommandSplit
import Generated.InitialGuardedPair.EnumRegisterGuard.Harness qualified as EnumRegisterGuard
import Generated.InitialGuardedPair.IdLiteralGuard.Harness qualified as IdLiteralGuard
import Generated.InitialGuardedPair.RegisterSplit.Harness qualified as RegisterSplit
import Generated.InitialGuardedPair.SilentSibling.Harness qualified as SilentSibling
import System.Exit (exitFailure)

main :: IO ()
main = do
    let suites =
            [ ("RegisterSplit", RegisterSplit.harnessAssertions)
            , ("CommandSplit", CommandSplit.harnessAssertions)
            , ("SilentSibling", SilentSibling.harnessAssertions)
            , ("EnumRegisterGuard", EnumRegisterGuard.harnessAssertions)
            , ("IdLiteralGuard", IdLiteralGuard.harnessAssertions)
            , ("AllAccepted", AllAccepted.harnessAssertions)
            ]
        checks =
            [ (aggregate <> ": " <> label, passed)
            | (aggregate, assertions) <- suites
            , (label, passed) <- assertions
            ]
            <> [ ("RegisterSplit has an acceptance row and forward/replay rows", probed RegisterSplit.harnessAssertions)
               , ("CommandSplit has an acceptance row and forward/replay rows", probed CommandSplit.harnessAssertions)
               , ("SilentSibling takes the silent transition and reports no replay rows", silent SilentSibling.harnessAssertions)
               ]
    forM_ checks $ \(label, passed) ->
        putStrLn ((if passed then "PASS  " else "FAIL  ") <> label)
    unless (all snd checks) exitFailure
  where
    accepts = any ((== "accepts ") . take 8 . fst)
    replays = any ((== "forward/replay equality: ") . take 25 . fst)
    probed assertions = accepts assertions && replays assertions
    silent assertions = accepts assertions && not (replays assertions)
