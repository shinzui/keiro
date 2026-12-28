let Schema = https://raw.githubusercontent.com/shinzui/mori-schema/a3c59033a08c2eaef2cfba4a3c99fc9c192ca6d7/package.dhall
      sha256:18258ef583580a897f4af3e7c86db0342afb42fb40efc535b217ba1089230141

let AgentPlans = https://raw.githubusercontent.com/shinzui/mori-schema/a3c59033a08c2eaef2cfba4a3c99fc9c192ca6d7/extensions/agent-plans/package.dhall
      sha256:0b567808087da1924fb121df044c9432f676bb81305d5373809e3182d054943b

in  AgentPlans.AgentPlansCatalog::{
    , plans =
      [ AgentPlans.ExposedPlan::{
        , kind = AgentPlans.PlanKind.MasterPlan
        , file = "docs/masterplans/1-keiro-research-foundation.md"
        , status = AgentPlans.PlanStatus.Complete
        , owner = None Text
        , summary = None Text
        , dependencies = [] : List AgentPlans.PlanDependency.Type
        }
      , AgentPlans.ExposedPlan::{
        , kind = AgentPlans.PlanKind.ExecPlan
        , file = "docs/plans/179-generate-one-human-readable-authoritative-keiro-transducer.md"
        , status = AgentPlans.PlanStatus.NotStarted
        , owner = None Text
        , summary = None Text
        , dependencies =
          [ AgentPlans.PlanDependency::{
            , kind = AgentPlans.DependencyKind.Hard
            , target = "mori://shinzui/keiki/plans/84-preserve-readable-business-semantics-in-keiki-transducers-and-diagrams"
            }
          , AgentPlans.PlanDependency::{
            , kind = AgentPlans.DependencyKind.Hard
            , target = "mori://shinzui/keiki/packages/keiki"
            }
          ]
        }
      , AgentPlans.ExposedPlan::{
        , kind = AgentPlans.PlanKind.ExecPlan
        , file = "docs/plans/6-upstream-roadmap-for-kiroku-and-keiki.md"
        , status = AgentPlans.PlanStatus.Complete
        , owner = None Text
        , summary = None Text
        , dependencies = [] : List AgentPlans.PlanDependency.Type
        }
      , AgentPlans.ExposedPlan::{
        , kind = AgentPlans.PlanKind.MasterPlan
        , file = "docs/masterplans/32-build-typed-projection-catalogs-and-safe-coordinated-rebuilds.md"
        , status = AgentPlans.PlanStatus.NotStarted
        , owner = None Text
        , summary = Some
            "Build one validated projection catalog and safe grouped rebuild lifecycle"
        , dependencies = [] : List AgentPlans.PlanDependency.Type
        }
      , AgentPlans.ExposedPlan::{
        , kind = AgentPlans.PlanKind.ExecPlan
        , file = "docs/plans/209-define-and-validate-the-typed-projection-catalog-runtime-contract.md"
        , status = AgentPlans.PlanStatus.NotStarted
        , owner = None Text
        , summary = Some
            "Define the pure typed catalog, validation, inventory, and compatibility contract"
        , dependencies = [] : List AgentPlans.PlanDependency.Type
        }
      , AgentPlans.ExposedPlan::{
        , kind = AgentPlans.PlanKind.ExecPlan
        , file = "docs/plans/210-coordinate-projection-target-groups-fencing-and-rebuild-policies.md"
        , status = AgentPlans.PlanStatus.NotStarted
        , owner = None Text
        , summary = Some
            "Make rebuild groups the atomic lifecycle, reset, and writer-fencing unit"
        , dependencies =
          [ AgentPlans.PlanDependency::{
            , kind = AgentPlans.DependencyKind.Hard
            , target = "mori://shinzui/keiro/plans/209-define-and-validate-the-typed-projection-catalog-runtime-contract"
            }
          ]
        }
      , AgentPlans.ExposedPlan::{
        , kind = AgentPlans.PlanKind.ExecPlan
        , file = "docs/plans/211-replay-catalogued-projections-deterministically-and-resumably.md"
        , status = AgentPlans.PlanStatus.NotStarted
        , owner = None Text
        , summary = Some
            "Replay fixed-head catalog sources in global order with durable resumable progress"
        , dependencies =
          [ AgentPlans.PlanDependency::{
            , kind = AgentPlans.DependencyKind.Hard
            , target = "mori://shinzui/keiro/plans/209-define-and-validate-the-typed-projection-catalog-runtime-contract"
            }
          , AgentPlans.PlanDependency::{
            , kind = AgentPlans.DependencyKind.Hard
            , target = "mori://shinzui/keiro/plans/210-coordinate-projection-target-groups-fencing-and-rebuild-policies"
            }
          , AgentPlans.PlanDependency::{
            , kind = AgentPlans.DependencyKind.Soft
            , target = "mori://shinzui/kiroku/okf/improvement-requests/concepts/IR-1"
            }
          ]
        }
      , AgentPlans.ExposedPlan::{
        , kind = AgentPlans.PlanKind.ExecPlan
        , file = "docs/plans/212-generate-projection-catalogs-from-keiro-dsl-and-classify-their-evolution.md"
        , status = AgentPlans.PlanStatus.NotStarted
        , owner = None Text
        , summary = Some
            "Generate catalog declarations in language 5 and classify their evolution"
        , dependencies =
          [ AgentPlans.PlanDependency::{
            , kind = AgentPlans.DependencyKind.Hard
            , target = "mori://shinzui/keiro/plans/209-define-and-validate-the-typed-projection-catalog-runtime-contract"
            }
          , AgentPlans.PlanDependency::{
            , kind = AgentPlans.DependencyKind.Hard
            , target = "mori://shinzui/keiro/plans/211-replay-catalogued-projections-deterministically-and-resumably"
            }
          ]
        }
      , AgentPlans.ExposedPlan::{
        , kind = AgentPlans.PlanKind.ExecPlan
        , file = "docs/plans/213-adopt-projection-catalogs-in-operations-examples-and-migration-guidance.md"
        , status = AgentPlans.PlanStatus.NotStarted
        , owner = None Text
        , summary = Some
            "Adopt catalog operations in examples, keiro-ops, and migration guidance"
        , dependencies =
          [ AgentPlans.PlanDependency::{
            , kind = AgentPlans.DependencyKind.Hard
            , target = "mori://shinzui/keiro/plans/211-replay-catalogued-projections-deterministically-and-resumably"
            }
          , AgentPlans.PlanDependency::{
            , kind = AgentPlans.DependencyKind.Soft
            , target = "mori://shinzui/keiro/plans/212-generate-projection-catalogs-from-keiro-dsl-and-classify-their-evolution"
            }
          , AgentPlans.PlanDependency::{
            , kind = AgentPlans.DependencyKind.Integration
            , target = "mori://shinzui/keiro/plans/208-make-keiro-ops-embeddable-and-document-the-operational-surface"
            }
          ]
        }
      , AgentPlans.ExposedPlan::{
        , kind = AgentPlans.PlanKind.ExecPlan
        , file = "docs/plans/336-generate-an-aggregate-inspector-catalog-for-every-keiro-dsl-aggregate.md"
        , status = AgentPlans.PlanStatus.NotStarted
        , owner = None Text
        , summary = Some
            "Generate a validated aggregate inspector catalog for every keiro-dsl aggregate and release it"
        , dependencies = [] : List AgentPlans.PlanDependency.Type
        }
      , AgentPlans.ExposedPlan::{
        , kind = AgentPlans.PlanKind.ExecPlan
        , file = "docs/plans/369-cancel-only-the-reviewed-workflow-generation.md"
        , status = AgentPlans.PlanStatus.NotStarted
        , owner = None Text
        , summary = Some
            "Cancel only the reviewed workflow generation and recover the winning operation for IR-77"
        , dependencies =
          [ AgentPlans.PlanDependency::{
            , kind = AgentPlans.DependencyKind.Integration
            , target = "mori://shinzui/keiro/plans/372-guard-application-transactions-against-workflow-generation-changes"
            }
          ]
        }
      , AgentPlans.ExposedPlan::{
        , kind = AgentPlans.PlanKind.ExecPlan
        , file = "docs/plans/370-read-current-workflow-headers-and-selected-steps-in-one-bounded-batch.md"
        , status = AgentPlans.PlanStatus.InProgress
        , owner = None Text
        , summary = Some
            "Read exact workflow headers and selected current-generation steps in one bounded batch for IR-75"
        , dependencies = [] : List AgentPlans.PlanDependency.Type
        }
      , AgentPlans.ExposedPlan::{
        , kind = AgentPlans.PlanKind.ExecPlan
        , file = "docs/plans/371-resolve-a-pending-awakeable-under-its-reviewed-workflow-guard.md"
        , status = AgentPlans.PlanStatus.NotStarted
        , owner = None Text
        , summary = Some
            "Bind a winning operation receipt to the reviewed awakeable and its journal wake for IR-78"
        , dependencies =
          [ AgentPlans.PlanDependency::{
            , kind = AgentPlans.DependencyKind.Integration
            , target = "mori://shinzui/keiro/plans/372-guard-application-transactions-against-workflow-generation-changes"
            }
          ]
        }
      , AgentPlans.ExposedPlan::{
        , kind = AgentPlans.PlanKind.ExecPlan
        , file = "docs/plans/372-guard-application-transactions-against-workflow-generation-changes.md"
        , status = AgentPlans.PlanStatus.NotStarted
        , owner = None Text
        , summary = Some
            "Hold reviewed workflow instances and generations through application commit for IR-76"
        , dependencies = [] : List AgentPlans.PlanDependency.Type
        }
      , AgentPlans.ExposedPlan::{
        , kind = AgentPlans.PlanKind.MasterPlan
        , file = "docs/masterplans/50-accelerate-performance-feedback-while-preserving-release-evidence.md"
        , status = AgentPlans.PlanStatus.NotStarted
        , owner = None Text
        , summary = Some
            "Accelerate performance feedback while preserving release evidence"
        , dependencies = [] : List AgentPlans.PlanDependency.Type
        }
      , AgentPlans.ExposedPlan::{
        , kind = AgentPlans.PlanKind.MasterPlan
        , file = "docs/masterplans/51-expand-the-optional-buck2-workflow-for-keiro-development.md"
        , status = AgentPlans.PlanStatus.NotStarted
        , owner = None Text
        , summary = Some
            "Expand the optional Buck2 workflow for Keiro development"
        , dependencies =
          [ AgentPlans.PlanDependency::{
            , kind = AgentPlans.DependencyKind.Integration
            , target = "mori://shinzui/keiro/masterplans/50-accelerate-performance-feedback-while-preserving-release-evidence"
            }
          ]
        }
      , AgentPlans.ExposedPlan::{
        , kind = AgentPlans.PlanKind.ExecPlan
        , file = "docs/plans/373-measure-benchmark-build-and-execution-costs-separately.md"
        , status = AgentPlans.PlanStatus.NotStarted
        , owner = None Text
        , summary = Some
            "Measure benchmark build and execution costs separately"
        , dependencies = [] : List AgentPlans.PlanDependency.Type
        }
      , AgentPlans.ExposedPlan::{
        , kind = AgentPlans.PlanKind.ExecPlan
        , file = "docs/plans/374-run-smoke-checks-with-isolated-on-demand-benchmark-fixtures.md"
        , status = AgentPlans.PlanStatus.NotStarted
        , owner = None Text
        , summary = Some
            "Run smoke checks with isolated on-demand benchmark fixtures"
        , dependencies =
          [ AgentPlans.PlanDependency::{
            , kind = AgentPlans.DependencyKind.Hard
            , target = "mori://shinzui/keiro/plans/373-measure-benchmark-build-and-execution-costs-separately"
            }
          , AgentPlans.PlanDependency::{
            , kind = AgentPlans.DependencyKind.Integration
            , target = "mori://shinzui/keiro/plans/377-separate-producer-acceptance-pairs-from-precision-diagnostics"
            }
          ]
        }
      , AgentPlans.ExposedPlan::{
        , kind = AgentPlans.PlanKind.ExecPlan
        , file = "docs/plans/375-compare-development-workloads-with-calibrated-local-references.md"
        , status = AgentPlans.PlanStatus.NotStarted
        , owner = None Text
        , summary = Some
            "Compare development workloads with calibrated local references"
        , dependencies =
          [ AgentPlans.PlanDependency::{
            , kind = AgentPlans.DependencyKind.Hard
            , target = "mori://shinzui/keiro/plans/374-run-smoke-checks-with-isolated-on-demand-benchmark-fixtures"
            }
          , AgentPlans.PlanDependency::{
            , kind = AgentPlans.DependencyKind.Soft
            , target = "mori://shinzui/keiro/plans/377-separate-producer-acceptance-pairs-from-precision-diagnostics"
            }
          ]
        }
      , AgentPlans.ExposedPlan::{
        , kind = AgentPlans.PlanKind.ExecPlan
        , file = "docs/plans/376-select-performance-families-from-changed-files.md"
        , status = AgentPlans.PlanStatus.NotStarted
        , owner = None Text
        , summary = Some
            "Select performance families from changed files"
        , dependencies =
          [ AgentPlans.PlanDependency::{
            , kind = AgentPlans.DependencyKind.Hard
            , target = "mori://shinzui/keiro/plans/375-compare-development-workloads-with-calibrated-local-references"
            }
          ]
        }
      , AgentPlans.ExposedPlan::{
        , kind = AgentPlans.PlanKind.ExecPlan
        , file = "docs/plans/377-separate-producer-acceptance-pairs-from-precision-diagnostics.md"
        , status = AgentPlans.PlanStatus.NotStarted
        , owner = None Text
        , summary = Some
            "Separate producer acceptance pairs from precision diagnostics"
        , dependencies =
          [ AgentPlans.PlanDependency::{
            , kind = AgentPlans.DependencyKind.Hard
            , target = "mori://shinzui/keiro/plans/373-measure-benchmark-build-and-execution-costs-separately"
            }
          , AgentPlans.PlanDependency::{
            , kind = AgentPlans.DependencyKind.Soft
            , target = "mori://shinzui/keiro/plans/374-run-smoke-checks-with-isolated-on-demand-benchmark-fixtures"
            }
          ]
        }
      , AgentPlans.ExposedPlan::{
        , kind = AgentPlans.PlanKind.ExecPlan
        , file = "docs/plans/378-validate-and-accelerate-the-complete-benchmark-gate.md"
        , status = AgentPlans.PlanStatus.NotStarted
        , owner = None Text
        , summary = Some
            "Validate and accelerate the complete benchmark gate"
        , dependencies =
          [ AgentPlans.PlanDependency::{
            , kind = AgentPlans.DependencyKind.Hard
            , target = "mori://shinzui/keiro/plans/374-run-smoke-checks-with-isolated-on-demand-benchmark-fixtures"
            }
          , AgentPlans.PlanDependency::{
            , kind = AgentPlans.DependencyKind.Hard
            , target = "mori://shinzui/keiro/plans/377-separate-producer-acceptance-pairs-from-precision-diagnostics"
            }
          , AgentPlans.PlanDependency::{
            , kind = AgentPlans.DependencyKind.Soft
            , target = "mori://shinzui/keiro/plans/375-compare-development-workloads-with-calibrated-local-references"
            }
          , AgentPlans.PlanDependency::{
            , kind = AgentPlans.DependencyKind.Soft
            , target = "mori://shinzui/keiro/plans/376-select-performance-families-from-changed-files"
            }
          ]
        }
      , AgentPlans.ExposedPlan::{
        , kind = AgentPlans.PlanKind.ExecPlan
        , file = "docs/plans/379-build-current-edits-in-a-verified-buck2-workspace.md"
        , status = AgentPlans.PlanStatus.NotStarted
        , owner = None Text
        , summary = Some
            "Build current edits in a verified Buck2 workspace"
        , dependencies = [] : List AgentPlans.PlanDependency.Type
        }
      , AgentPlans.ExposedPlan::{
        , kind = AgentPlans.PlanKind.ExecPlan
        , file = "docs/plans/380-compare-optimized-keiro-benchmark-builds-with-buck2-and-cabal.md"
        , status = AgentPlans.PlanStatus.NotStarted
        , owner = None Text
        , summary = Some
            "Compare optimized Keiro benchmark builds with Buck2 and Cabal"
        , dependencies =
          [ AgentPlans.PlanDependency::{
            , kind = AgentPlans.DependencyKind.Hard
            , target = "mori://shinzui/keiro/plans/379-build-current-edits-in-a-verified-buck2-workspace"
            }
          , AgentPlans.PlanDependency::{
            , kind = AgentPlans.DependencyKind.Integration
            , target = "mori://shinzui/keiro/plans/374-run-smoke-checks-with-isolated-on-demand-benchmark-fixtures"
            }
          , AgentPlans.PlanDependency::{
            , kind = AgentPlans.DependencyKind.Integration
            , target = "mori://shinzui/keiro/plans/375-compare-development-workloads-with-calibrated-local-references"
            }
          ]
        }
      , AgentPlans.ExposedPlan::{
        , kind = AgentPlans.PlanKind.ExecPlan
        , file = "docs/plans/381-reuse-buck2-builds-for-dsl-conformance-and-mutation-proofs.md"
        , status = AgentPlans.PlanStatus.NotStarted
        , owner = None Text
        , summary = Some
            "Reuse Buck2 builds for DSL conformance and mutation proofs"
        , dependencies =
          [ AgentPlans.PlanDependency::{
            , kind = AgentPlans.DependencyKind.Hard
            , target = "mori://shinzui/keiro/plans/379-build-current-edits-in-a-verified-buck2-workspace"
            }
          ]
        }
      , AgentPlans.ExposedPlan::{
        , kind = AgentPlans.PlanKind.ExecPlan
        , file = "docs/plans/382-explain-affected-development-targets-with-the-buck2-graph.md"
        , status = AgentPlans.PlanStatus.NotStarted
        , owner = None Text
        , summary = Some
            "Explain affected development targets with the Buck2 graph"
        , dependencies =
          [ AgentPlans.PlanDependency::{
            , kind = AgentPlans.DependencyKind.Hard
            , target = "mori://shinzui/keiro/plans/379-build-current-edits-in-a-verified-buck2-workspace"
            }
          , AgentPlans.PlanDependency::{
            , kind = AgentPlans.DependencyKind.Soft
            , target = "mori://shinzui/keiro/plans/380-compare-optimized-keiro-benchmark-builds-with-buck2-and-cabal"
            }
          , AgentPlans.PlanDependency::{
            , kind = AgentPlans.DependencyKind.Soft
            , target = "mori://shinzui/keiro/plans/381-reuse-buck2-builds-for-dsl-conformance-and-mutation-proofs"
            }
          , AgentPlans.PlanDependency::{
            , kind = AgentPlans.DependencyKind.Integration
            , target = "mori://shinzui/keiro/plans/376-select-performance-families-from-changed-files"
            }
          ]
        }
      ]
    }
