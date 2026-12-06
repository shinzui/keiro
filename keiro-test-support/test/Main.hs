{-# LANGUAGE OverloadedRecordDot #-}
{-# LANGUAGE OverloadedStrings #-}

module Main (main) where

import Data.Text (Text)
import Keiro.Test.Normalization
import Test.Hspec

main :: IO ()
main = hspec do
  describe "Normalization law" do
    it "accepts a non-canonical spelling only when it normalizes before replay" do
      checkNormalizationLaw decodeDecimal show replaySum ["2"] "01" "1" ["3"] `shouldBe` []

    it "rejects a decoder that preserves non-canonical information" do
      let lossyDecode "01" = Right (10 :: Int)
          lossyDecode value = decodeDecimal value
      checkNormalizationLaw lossyDecode show replaySum [] "01" "1" []
        `shouldContain` [CanonicalEncodingMismatch]

decodeDecimal :: String -> Either Text Int
decodeDecimal value = case reads value of
  [(number, "")] -> Right number
  _ -> Left "invalid decimal"

replaySum :: [String] -> Either Text Int
replaySum = fmap sum . traverse decodeDecimal
