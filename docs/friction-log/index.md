---
okf_version: "0.2"
---

# Files

- [profile.dhall](profile.dhall)

# Friction Entry

- [Existing request diagnostics obscure the native validation result](1-existing-request-diagnostics-obscure-the-native-validation-result.md) - Native request validation exits nonzero on two unrelated records, requiring a before-and-after diagnostic comparison for IR-79.
- [The remote friction profile failed to load at bootstrap](2-the-remote-friction-profile-failed-to-load-at-bootstrap.md) - Initializing the first friction entry required a local copy of the tagged profile registry.
