-- Shared friction log profile from mori://shinzui/okf-profiles.
let registry =
      https://raw.githubusercontent.com/shinzui/okf-profiles/v0.23.0/package.dhall
        sha256:a3343fd47e2cc51907ae81ccaec2f3957e048e37545df7ecb0bcac8604d4cab0

in  registry.coordination.frictionLog
