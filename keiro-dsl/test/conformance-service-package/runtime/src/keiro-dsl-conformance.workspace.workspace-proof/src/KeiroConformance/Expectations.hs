-- Created once by keiro-dsl. This module is application-owned; review and edit it to accept conformance changes.
module KeiroConformance.Expectations (expectedServiceConformanceFacts) where

expectedServiceConformanceFacts :: [(String, String)]
expectedServiceConformanceFacts =
  [ ("mapped-surface/snapshot-register/Assignment/PropertyValues/Assignment register values : PropertyValues", "consumer-build:Assignment,snapshot-hydration:Assignment")
  , ("router/WorkspaceProofRouter/dispatchCommand", "PingAlpha")
  , ("router/WorkspaceProofRouter/dispatchIdInputs", "(name, key, sourceEventId, targetStreamName, occurrence)")
  , ("router/WorkspaceProofRouter/keyField", "proofId")
  , ("router/WorkspaceProofRouter/onDuplicate", "AckOk")
  , ("router/WorkspaceProofRouter/onFailed", "Retry")
  , ("router/WorkspaceProofRouter/poisonPolicy", "halt")
  , ("router/WorkspaceProofRouter/rejectedPolicy", "deadLetter")
  , ("router/WorkspaceProofRouter/resolveRow", "")
  , ("router/WorkspaceProofRouter/resolveSource", "hole")
  , ("router/WorkspaceProofRouter/routerName", "workspace-proof-router")
  , ("workflow/WorkspaceProofWorkflow/awaits", "[]")
  , ("workflow/WorkspaceProofWorkflow/body", "[\"step:summarize-proof\"]")
  , ("workflow/WorkspaceProofWorkflow/idField", "proofId")
  , ("workflow/WorkspaceProofWorkflow/idVia", "idText")
  , ("workflow/WorkspaceProofWorkflow/name", "workspace-proof-workflow")
  , ("workflow/WorkspaceProofWorkflow/patches", "[]")
  ]
