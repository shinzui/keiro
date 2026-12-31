let Schema =
      https://raw.githubusercontent.com/shinzui/mori-schema/e4899c15b6a7c36f5d6f2619c8a36ceabe58fc41/package.dhall
        sha256:f33943bf2a160e4dc2087e482a3e784d39e79ff58d5ec67c1f53bcee3389e323

in  Schema.Project::{
    , project = Schema.ProjectIdentity::{
      , stableId = Some "project_01m7k1v2vsezetvdpjvm3fyx6b"
      , name = "keiro"
      , namespace = "shinzui"
      , type = Schema.PackageType.Other "Framework"
      , language = Schema.Language.Haskell
      , lifecycle = Schema.Lifecycle.Active
      , description = Some "Event sourcing framework and workflow engine"
      , domains = [ "EventSourcing", "Workflow" ]
      }
    , repos =
      [ Schema.Repo::{
        , name = "keiro"
        , localPath = Some "."
        , github = Some "shinzui/keiro"
        }
      ]
    , packages =
      [ Schema.Package::{
        , name = "keiro-core"
        , type = Schema.PackageType.Library
        , language = Schema.Language.Haskell
        , description = Some "Core contracts for Keiro packages"
        , dependencies =
          [ Schema.Dependency.WithAugmentation
              { name = "shinzui/keiki:keiki"
              , extraDocs = [] : List Schema.DocRef.Type
              , localPathOverride = None Text
              , kind = Some Schema.DependencyKind.ThirdParty
              , source = Some Schema.DependencySource.Hackage
              , scope = Some Schema.DependencyScope.Regular
              , versionConstraint = Some ">=0.10 && <0.11"
              }
          , Schema.Dependency.WithAugmentation
              { name = "shinzui/kiroku:kiroku-store"
              , extraDocs = [] : List Schema.DocRef.Type
              , localPathOverride = None Text
              , kind = Some Schema.DependencyKind.ThirdParty
              , source = Some Schema.DependencySource.Hackage
              , scope = Some Schema.DependencyScope.Regular
              , versionConstraint = Some "^>=0.13.0.1"
              }
          ]
        }
      , Schema.Package::{
        , name = "keiro"
        , type = Schema.PackageType.Library
        , language = Schema.Language.Haskell
        , description = Some "Event sourcing framework and workflow engine"
        , dependencies =
          [ Schema.Dependency.WithAugmentation
              { name = "effectful/effectful:effectful"
              , extraDocs = [] : List Schema.DocRef.Type
              , localPathOverride = None Text
              , kind = Some Schema.DependencyKind.ThirdParty
              , source = Some Schema.DependencySource.Hackage
              , scope = Some Schema.DependencyScope.Regular
              , versionConstraint = Some ">=2.6 && <2.8"
              }
          , Schema.Dependency.WithAugmentation
              { name = "effectful/effectful:effectful-core"
              , extraDocs = [] : List Schema.DocRef.Type
              , localPathOverride = None Text
              , kind = Some Schema.DependencyKind.ThirdParty
              , source = Some Schema.DependencySource.Hackage
              , scope = Some Schema.DependencyScope.Regular
              , versionConstraint = Some ">=2.6 && <2.7 || >=2.7.1.1 && <2.8"
              }
          , Schema.Dependency.WithAugmentation
              { name = "hasql/hasql:hasql"
              , extraDocs = [] : List Schema.DocRef.Type
              , localPathOverride = None Text
              , kind = Some Schema.DependencyKind.ThirdParty
              , source = Some Schema.DependencySource.Hackage
              , scope = Some Schema.DependencyScope.Regular
              , versionConstraint = Some ">=1.10 && <1.11"
              }
          , Schema.Dependency.WithAugmentation
              { name = "hasql/hasql:hasql-pool"
              , extraDocs = [] : List Schema.DocRef.Type
              , localPathOverride = None Text
              , kind = Some Schema.DependencyKind.ThirdParty
              , source = Some Schema.DependencySource.Hackage
              , scope = Some Schema.DependencyScope.Regular
              , versionConstraint = Some ">=1.2 && <1.5"
              }
          , Schema.Dependency.WithAugmentation
              { name = "hasql/hasql:hasql-transaction"
              , extraDocs = [] : List Schema.DocRef.Type
              , localPathOverride = None Text
              , kind = Some Schema.DependencyKind.ThirdParty
              , source = Some Schema.DependencySource.Hackage
              , scope = Some Schema.DependencyScope.Regular
              , versionConstraint = Some ">=1.1 && <1.3"
              }
          , Schema.Dependency.WithAugmentation
              { name = "shinzui/keiki:keiki"
              , extraDocs = [] : List Schema.DocRef.Type
              , localPathOverride = None Text
              , kind = Some Schema.DependencyKind.ThirdParty
              , source = Some Schema.DependencySource.Hackage
              , scope = Some Schema.DependencyScope.Regular
              , versionConstraint = Some ">=0.10 && <0.11"
              }
          , Schema.Dependency.WithAugmentation
              { name = "shinzui/kiroku:kiroku-store"
              , extraDocs = [] : List Schema.DocRef.Type
              , localPathOverride = None Text
              , kind = Some Schema.DependencyKind.ThirdParty
              , source = Some Schema.DependencySource.Hackage
              , scope = Some Schema.DependencyScope.Regular
              , versionConstraint = Some "^>=0.13.0.1"
              }
          , Schema.Dependency.WithAugmentation
              { name = "shinzui/shibuya:shibuya-core"
              , extraDocs = [] : List Schema.DocRef.Type
              , localPathOverride = None Text
              , kind = Some Schema.DependencyKind.ThirdParty
              , source = Some Schema.DependencySource.Hackage
              , scope = Some Schema.DependencyScope.Regular
              , versionConstraint = Some "^>=0.13.0.1"
              }
          ]
        }
      , Schema.Package::{
        , name = "keiro-test-support"
        , type = Schema.PackageType.Library
        , language = Schema.Language.Haskell
        , description = Some "Shared PostgreSQL test fixtures for Keiro test suites"
        , dependencies =
          [ Schema.Dependency.WithAugmentation
              { name = "effectful/effectful:effectful"
              , extraDocs = [] : List Schema.DocRef.Type
              , localPathOverride = None Text
              , kind = Some Schema.DependencyKind.ThirdParty
              , source = Some Schema.DependencySource.Hackage
              , scope = Some Schema.DependencyScope.Regular
              , versionConstraint = Some ">=2.6 && <2.8"
              }
          , Schema.Dependency.WithAugmentation
              { name = "hasql/hasql:hasql"
              , extraDocs = [] : List Schema.DocRef.Type
              , localPathOverride = None Text
              , kind = Some Schema.DependencyKind.ThirdParty
              , source = Some Schema.DependencySource.Hackage
              , scope = Some Schema.DependencyScope.Regular
              , versionConstraint = Some ">=1.10"
              }
          , Schema.Dependency.WithAugmentation
              { name = "hasql/hasql:hasql-pool"
              , extraDocs = [] : List Schema.DocRef.Type
              , localPathOverride = None Text
              , kind = Some Schema.DependencyKind.ThirdParty
              , source = Some Schema.DependencySource.Hackage
              , scope = Some Schema.DependencyScope.Regular
              , versionConstraint = Some ">=1.2"
              }
          , Schema.Dependency.WithAugmentation
              { name = "shinzui/kiroku:kiroku-store"
              , extraDocs = [] : List Schema.DocRef.Type
              , localPathOverride = None Text
              , kind = Some Schema.DependencyKind.ThirdParty
              , source = Some Schema.DependencySource.Hackage
              , scope = Some Schema.DependencyScope.Regular
              , versionConstraint = Some "^>=0.13.0.1"
              }
          , Schema.Dependency.WithAugmentation
              { name = "shinzui/kiroku:kiroku-store-migrations"
              , extraDocs = [] : List Schema.DocRef.Type
              , localPathOverride = None Text
              , kind = Some Schema.DependencyKind.ThirdParty
              , source = Some Schema.DependencySource.Hackage
              , scope = Some Schema.DependencyScope.Regular
              , versionConstraint = Some "^>=0.7.3.0"
              }
          ]
        }
      , Schema.Package::{
        , name = "keiro-pgmq"
        , type = Schema.PackageType.Library
        , language = Schema.Language.Haskell
        , description = Some "PostgreSQL job-queue (PGMQ) integration for Keiro"
        , dependencies =
          [ Schema.Dependency.WithAugmentation
              { name = "effectful/effectful:effectful-core"
              , extraDocs = [] : List Schema.DocRef.Type
              , localPathOverride = None Text
              , kind = Some Schema.DependencyKind.ThirdParty
              , source = Some Schema.DependencySource.Hackage
              , scope = Some Schema.DependencyScope.Regular
              , versionConstraint = Some ">=2.6 && <2.7 || >=2.7.1.1 && <2.8"
              }
          , Schema.Dependency.WithAugmentation
              { name = "hasql/hasql:hasql"
              , extraDocs = [] : List Schema.DocRef.Type
              , localPathOverride = None Text
              , kind = Some Schema.DependencyKind.ThirdParty
              , source = Some Schema.DependencySource.Hackage
              , scope = Some Schema.DependencyScope.Regular
              , versionConstraint = Some ">=1.10 && <1.11"
              }
          , Schema.Dependency.WithAugmentation
              { name = "hasql/hasql:hasql-pool"
              , extraDocs = [] : List Schema.DocRef.Type
              , localPathOverride = None Text
              , kind = Some Schema.DependencyKind.ThirdParty
              , source = Some Schema.DependencySource.Hackage
              , scope = Some Schema.DependencyScope.Regular
              , versionConstraint = Some ">=1.2 && <1.5"
              }
          , Schema.Dependency.WithAugmentation
              { name = "shinzui/shibuya:shibuya-core"
              , extraDocs = [] : List Schema.DocRef.Type
              , localPathOverride = None Text
              , kind = Some Schema.DependencyKind.ThirdParty
              , source = Some Schema.DependencySource.Hackage
              , scope = Some Schema.DependencyScope.Regular
              , versionConstraint = Some "^>=0.13.0.1"
              }
          , Schema.Dependency.WithAugmentation
              { name = "shinzui/shibuya-pgmq-adapter:shibuya-pgmq-adapter"
              , extraDocs = [] : List Schema.DocRef.Type
              , localPathOverride = None Text
              , kind = Some Schema.DependencyKind.ThirdParty
              , source = Some Schema.DependencySource.Hackage
              , scope = Some Schema.DependencyScope.Regular
              , versionConstraint = Some "^>=0.19.0.0"
              }
          , Schema.Dependency.WithAugmentation
              { name = "shinzui/pgmq-hs:pgmq-config"
              , extraDocs = [] : List Schema.DocRef.Type
              , localPathOverride = None Text
              , kind = Some Schema.DependencyKind.ThirdParty
              , source = Some Schema.DependencySource.Hackage
              , scope = Some Schema.DependencyScope.Regular
              , versionConstraint = Some ">=0.7.0.0 && <0.8"
              }
          , Schema.Dependency.WithAugmentation
              { name = "shinzui/pgmq-hs:pgmq-core"
              , extraDocs = [] : List Schema.DocRef.Type
              , localPathOverride = None Text
              , kind = Some Schema.DependencyKind.ThirdParty
              , source = Some Schema.DependencySource.Hackage
              , scope = Some Schema.DependencyScope.Regular
              , versionConstraint = Some ">=0.7.0.0 && <0.8"
              }
          , Schema.Dependency.WithAugmentation
              { name = "shinzui/pgmq-hs:pgmq-effectful"
              , extraDocs = [] : List Schema.DocRef.Type
              , localPathOverride = None Text
              , kind = Some Schema.DependencyKind.ThirdParty
              , source = Some Schema.DependencySource.Hackage
              , scope = Some Schema.DependencyScope.Regular
              , versionConstraint = Some ">=0.7.0.0 && <0.8"
              }
          , Schema.Dependency.WithAugmentation
              { name = "shinzui/pgmq-hs:pgmq-hasql"
              , extraDocs = [] : List Schema.DocRef.Type
              , localPathOverride = None Text
              , kind = Some Schema.DependencyKind.ThirdParty
              , source = Some Schema.DependencySource.Hackage
              , scope = Some Schema.DependencyScope.Regular
              , versionConstraint = Some ">=0.7.0.0 && <0.8"
              }
          , Schema.Dependency.WithAugmentation
              { name = "shinzui/pgmq-hs:pgmq-migration"
              , extraDocs = [] : List Schema.DocRef.Type
              , localPathOverride = None Text
              , kind = Some Schema.DependencyKind.ThirdParty
              , source = Some Schema.DependencySource.Hackage
              , scope = Some Schema.DependencyScope.Test
              , versionConstraint = Some ">=0.7.0.0 && <0.8"
              }
          ]
        }
      , Schema.Package::{
        , name = "keiro-migrations"
        , type = Schema.PackageType.Library
        , language = Schema.Language.Haskell
        , description = Some
            "Embedded PostgreSQL schema migrations and migration runner for Keiro"
        , dependencies =
          [ Schema.Dependency.WithAugmentation
              { name = "hasql/hasql:hasql"
              , extraDocs = [] : List Schema.DocRef.Type
              , localPathOverride = None Text
              , kind = Some Schema.DependencyKind.ThirdParty
              , source = Some Schema.DependencySource.Hackage
              , scope = Some Schema.DependencyScope.Regular
              , versionConstraint = Some ">=1.10 && <1.11"
              }
          , Schema.Dependency.WithAugmentation
              { name = "hasql/hasql:hasql-pool"
              , extraDocs = [] : List Schema.DocRef.Type
              , localPathOverride = None Text
              , kind = Some Schema.DependencyKind.ThirdParty
              , source = Some Schema.DependencySource.Hackage
              , scope = Some Schema.DependencyScope.Test
              , versionConstraint = Some ">=1.2 && <1.5"
              }
          , Schema.Dependency.WithAugmentation
              { name = "shinzui/kiroku:kiroku-store"
              , extraDocs = [] : List Schema.DocRef.Type
              , localPathOverride = None Text
              , kind = Some Schema.DependencyKind.ThirdParty
              , source = Some Schema.DependencySource.Hackage
              , scope = Some Schema.DependencyScope.Test
              , versionConstraint = Some "^>=0.13.0.1"
              }
          , Schema.Dependency.WithAugmentation
              { name = "shinzui/kiroku:kiroku-store-migrations"
              , extraDocs = [] : List Schema.DocRef.Type
              , localPathOverride = None Text
              , kind = Some Schema.DependencyKind.ThirdParty
              , source = Some Schema.DependencySource.Hackage
              , scope = Some Schema.DependencyScope.Regular
              , versionConstraint = Some "^>=0.7.3.0"
              }
          ]
        }
      , Schema.Package::{
        , name = "keiro-dsl"
        , type = Schema.PackageType.Other "Toolchain"
        , language = Schema.Language.Haskell
        , description = Some
            "Typed-spec (.keiro) toolchain for aggregates, integration, queues, read models, routers, processes, and workflows: parse/check/scaffold/harness/diff. Authoring skill: agents/skills/keiro-dsl-authoring; corpus index: docs/corpus/keiro-dsl-corpus.md"
        , dependencies =
          [ Schema.Dependency.WithAugmentation
              { name = "effectful/effectful:effectful-core"
              , extraDocs = [] : List Schema.DocRef.Type
              , localPathOverride = None Text
              , kind = Some Schema.DependencyKind.ThirdParty
              , source = Some Schema.DependencySource.Hackage
              , scope = Some Schema.DependencyScope.Test
              , versionConstraint = None Text
              }
          , Schema.Dependency.WithAugmentation
              { name = "hasql/hasql:hasql"
              , extraDocs = [] : List Schema.DocRef.Type
              , localPathOverride = None Text
              , kind = Some Schema.DependencyKind.ThirdParty
              , source = Some Schema.DependencySource.Hackage
              , scope = Some Schema.DependencyScope.Test
              , versionConstraint = Some ">=1.10 && <1.11"
              }
          , Schema.Dependency.WithAugmentation
              { name = "hasql/hasql:hasql-transaction"
              , extraDocs = [] : List Schema.DocRef.Type
              , localPathOverride = None Text
              , kind = Some Schema.DependencyKind.ThirdParty
              , source = Some Schema.DependencySource.Hackage
              , scope = Some Schema.DependencyScope.Test
              , versionConstraint = Some ">=1.1 && <1.3"
              }
          , Schema.Dependency.WithAugmentation
              { name = "shinzui/keiki:keiki"
              , extraDocs = [] : List Schema.DocRef.Type
              , localPathOverride = None Text
              , kind = Some Schema.DependencyKind.ThirdParty
              , source = Some Schema.DependencySource.Hackage
              , scope = Some Schema.DependencyScope.Regular
              , versionConstraint = Some ">=0.10 && <0.11"
              }
          , Schema.Dependency.WithAugmentation
              { name = "shinzui/kiroku:kiroku-store"
              , extraDocs = [] : List Schema.DocRef.Type
              , localPathOverride = None Text
              , kind = Some Schema.DependencyKind.ThirdParty
              , source = Some Schema.DependencySource.Hackage
              , scope = Some Schema.DependencyScope.Test
              , versionConstraint = Some "^>=0.13.0.1"
              }
          , Schema.Dependency.WithAugmentation
              { name = "shinzui/shibuya:shibuya-core"
              , extraDocs = [] : List Schema.DocRef.Type
              , localPathOverride = None Text
              , kind = Some Schema.DependencyKind.ThirdParty
              , source = Some Schema.DependencySource.Hackage
              , scope = Some Schema.DependencyScope.Test
              , versionConstraint = Some "^>=0.13.0.1"
              }
          ]
        }
      , Schema.Package::{
        , name = "keiro-ops"
        , type = Schema.PackageType.Library
        , language = Schema.Language.Haskell
        , description = Some
            "Embeddable operational command tree and command-line interface for Keiro deployments"
        , dependencies =
          [ Schema.Dependency.WithAugmentation
              { name = "effectful/effectful:effectful"
              , extraDocs = [] : List Schema.DocRef.Type
              , localPathOverride = None Text
              , kind = Some Schema.DependencyKind.ThirdParty
              , source = Some Schema.DependencySource.Hackage
              , scope = Some Schema.DependencyScope.Regular
              , versionConstraint = Some ">=2.6 && <2.8"
              }
          , Schema.Dependency.WithAugmentation
              { name = "effectful/effectful:effectful-core"
              , extraDocs = [] : List Schema.DocRef.Type
              , localPathOverride = None Text
              , kind = Some Schema.DependencyKind.ThirdParty
              , source = Some Schema.DependencySource.Hackage
              , scope = Some Schema.DependencyScope.Regular
              , versionConstraint = Some ">=2.6 && <2.7 || >=2.7.1.1 && <2.8"
              }
          , Schema.Dependency.WithAugmentation
              { name = "hasql/hasql:hasql"
              , extraDocs = [] : List Schema.DocRef.Type
              , localPathOverride = None Text
              , kind = Some Schema.DependencyKind.ThirdParty
              , source = Some Schema.DependencySource.Hackage
              , scope = Some Schema.DependencyScope.Regular
              , versionConstraint = Some ">=1.10 && <1.11"
              }
          , Schema.Dependency.WithAugmentation
              { name = "hasql/hasql:hasql-pool"
              , extraDocs = [] : List Schema.DocRef.Type
              , localPathOverride = None Text
              , kind = Some Schema.DependencyKind.ThirdParty
              , source = Some Schema.DependencySource.Hackage
              , scope = Some Schema.DependencyScope.Regular
              , versionConstraint = Some ">=1.4 && <1.5"
              }
          , Schema.Dependency.WithAugmentation
              { name = "hasql/hasql:hasql-transaction"
              , extraDocs = [] : List Schema.DocRef.Type
              , localPathOverride = None Text
              , kind = Some Schema.DependencyKind.ThirdParty
              , source = Some Schema.DependencySource.Hackage
              , scope = Some Schema.DependencyScope.Test
              , versionConstraint = Some ">=1.1 && <1.3"
              }
          , Schema.Dependency.WithAugmentation
              { name = "shinzui/kiroku:kiroku-store"
              , extraDocs = [] : List Schema.DocRef.Type
              , localPathOverride = None Text
              , kind = Some Schema.DependencyKind.ThirdParty
              , source = Some Schema.DependencySource.Hackage
              , scope = Some Schema.DependencyScope.Regular
              , versionConstraint = Some "^>=0.13.0.1"
              }
          ]
        }
      , Schema.Package::{
        , name = "keiro-ops-http"
        , type = Schema.PackageType.Library
        , language = Schema.Language.Haskell
        , description = Some "Bounded HTTP transport over the supported operational command tree"
        , dependencies =
          [ Schema.Dependency.WithAugmentation
              { name = "shinzui/kiroku:kiroku-metrics"
              , extraDocs = [] : List Schema.DocRef.Type
              , localPathOverride = None Text
              , kind = Some Schema.DependencyKind.ThirdParty
              , source = Some Schema.DependencySource.Hackage
              , scope = Some Schema.DependencyScope.Test
              , versionConstraint = Some "^>=0.4.0.1"
              }
          , Schema.Dependency.WithAugmentation
              { name = "yesodweb/wai:wai"
              , extraDocs = [] : List Schema.DocRef.Type
              , localPathOverride = None Text
              , kind = Some Schema.DependencyKind.ThirdParty
              , source = Some Schema.DependencySource.Hackage
              , scope = Some Schema.DependencyScope.Regular
              , versionConstraint = Some ">=3.2 && <3.3"
              }
          , Schema.Dependency.WithAugmentation
              { name = "yesodweb/wai:warp"
              , extraDocs = [] : List Schema.DocRef.Type
              , localPathOverride = None Text
              , kind = Some Schema.DependencyKind.ThirdParty
              , source = Some Schema.DependencySource.Hackage
              , scope = Some Schema.DependencyScope.Regular
              , versionConstraint = Some ">=3.4 && <3.5"
              }

          , Schema.Dependency.WithAugmentation
              { name = "yesodweb/wai:wai-websockets"
              , extraDocs = [] : List Schema.DocRef.Type
              , localPathOverride = None Text
              , kind = Some Schema.DependencyKind.ThirdParty
              , source = Some Schema.DependencySource.Hackage
              , scope = Some Schema.DependencyScope.Regular
              , versionConstraint = Some ">=3.0 && <3.1"
              }
          , Schema.Dependency.WithAugmentation
              { name = "jaspervdj/websockets:websockets"
              , extraDocs = [] : List Schema.DocRef.Type
              , localPathOverride = None Text
              , kind = Some Schema.DependencyKind.ThirdParty
              , source = Some Schema.DependencySource.Hackage
              , scope = Some Schema.DependencyScope.Regular
              , versionConstraint = Some ">=0.13 && <0.14"
              }
          ]
        }
      ]
    , dependencies =
      [ "shinzui/kiroku:kiroku-store"
      , "shinzui/kiroku:kiroku-store-migrations"
      , "shinzui/keiki:keiki"
      , "shinzui/shibuya:shibuya-core"
      , "shinzui/shibuya-pgmq-adapter:shibuya-pgmq-adapter"
      , "shinzui/pgmq-hs:pgmq-config"
      , "shinzui/pgmq-hs:pgmq-core"
      , "shinzui/pgmq-hs:pgmq-effectful"
      , "shinzui/pgmq-hs:pgmq-hasql"
      , "shinzui/pgmq-hs:pgmq-migration"
      , "hasql/hasql:hasql"
      , "hasql/hasql:hasql-pool"
      , "hasql/hasql:hasql-transaction"
      , "effectful/effectful:effectful"
      , "effectful/effectful:effectful-core"
      ]
    , dependencyRefs =
      [ Schema.MoriRef::{
        , namespace = "shinzui"
        , name = "kiroku"
        , kind = Some Schema.MoriArtifactKind.Package
        , key = Some "kiroku-store"
        }
      , Schema.MoriRef::{
        , namespace = "shinzui"
        , name = "kiroku"
        , kind = Some Schema.MoriArtifactKind.Package
        , key = Some "kiroku-store-migrations"
        }
      , Schema.MoriRef::{
        , namespace = "shinzui"
        , name = "keiki"
        , kind = Some Schema.MoriArtifactKind.Package
        , key = Some "keiki"
        }
      , Schema.MoriRef::{
        , namespace = "shinzui"
        , name = "shibuya"
        , kind = Some Schema.MoriArtifactKind.Package
        , key = Some "shibuya-core"
        }
      , Schema.MoriRef::{
        , namespace = "shinzui"
        , name = "shibuya-pgmq-adapter"
        , kind = Some Schema.MoriArtifactKind.Package
        , key = Some "shibuya-pgmq-adapter"
        }
      , Schema.MoriRef::{
        , namespace = "shinzui"
        , name = "pgmq-hs"
        , kind = Some Schema.MoriArtifactKind.Package
        , key = Some "pgmq-config"
        }
      , Schema.MoriRef::{
        , namespace = "shinzui"
        , name = "pgmq-hs"
        , kind = Some Schema.MoriArtifactKind.Package
        , key = Some "pgmq-core"
        }
      , Schema.MoriRef::{
        , namespace = "shinzui"
        , name = "pgmq-hs"
        , kind = Some Schema.MoriArtifactKind.Package
        , key = Some "pgmq-effectful"
        }
      , Schema.MoriRef::{
        , namespace = "shinzui"
        , name = "pgmq-hs"
        , kind = Some Schema.MoriArtifactKind.Package
        , key = Some "pgmq-hasql"
        }
      , Schema.MoriRef::{
        , namespace = "shinzui"
        , name = "pgmq-hs"
        , kind = Some Schema.MoriArtifactKind.Package
        , key = Some "pgmq-migration"
        }
      , Schema.MoriRef::{
        , namespace = "hasql"
        , name = "hasql"
        , kind = Some Schema.MoriArtifactKind.Package
        , key = Some "hasql"
        }
      , Schema.MoriRef::{
        , namespace = "hasql"
        , name = "hasql"
        , kind = Some Schema.MoriArtifactKind.Package
        , key = Some "hasql-pool"
        }
      , Schema.MoriRef::{
        , namespace = "hasql"
        , name = "hasql"
        , kind = Some Schema.MoriArtifactKind.Package
        , key = Some "hasql-transaction"
        }
      , Schema.MoriRef::{
        , namespace = "effectful"
        , name = "effectful"
        , kind = Some Schema.MoriArtifactKind.Package
        , key = Some "effectful"
        }
      , Schema.MoriRef::{
        , namespace = "effectful"
        , name = "effectful"
        , kind = Some Schema.MoriArtifactKind.Package
        , key = Some "effectful-core"
        }
      ]
    , okfBundles =
      [ Schema.OkfBundle::{
        , name = "capabilities"
        , path = "docs/capabilities"
        , profile = Some "docs/capabilities/profile.dhall"
        , okfVersion = "0.2"
        , description = Some
            "What keiro provides today, one concept per capability, with evidence"
        }
      , Schema.OkfBundle::{
        , name = "improvement-requests"
        , path = "docs/improvement-requests"
        , profile = Some "mori/improvement-requests-profile.dhall"
        , okfVersion = "0.1"
        , description = Some
            "Cross-repository improvement requests owned by Keiro"
        }
      , Schema.OkfBundle::{
        , name = "friction-log"
        , path = "docs/friction-log"
        , profile = Some "docs/friction-log/profile.dhall"
        , okfVersion = "0.2"
        , description = Some "Friction encountered while implementing Keiro plans"
        }
      , Schema.OkfBundle::{
        , name = "adrs"
        , path = "docs/adr"
        , profile = Some "docs/adr/profile.dhall"
        , okfVersion = "0.1"
        , description = Some "Durable architecture decisions"
        }
      , Schema.OkfBundle::{
        , name = "research"
        , path = "docs/research"
        , profile = Some "docs/research/profile.dhall"
        , okfVersion = "0.1"
        , description = Some
            "Technical research, surveys, audits, evaluations, and design explorations"
        }
      , Schema.OkfBundle::{
        , name = "reviews"
        , path = "docs/reviews"
        , profile = Some "docs/reviews/profile.dhall"
        , okfVersion = "0.2"
        , description = Some
            "Commit-pinned records of adversarial code, API, and release-blocker reviews"
        }
      , Schema.OkfBundle::{
        , name = "bug-reports"
        , path = "docs/bug-reports"
        , profile = Some "mori/bug-reports-profile.dhall"
        , profileBinding = Some
            ( Schema.ProfileBinding.Published
                Schema.PinnedImport::{
                , publisher = "shinzui/okf-profiles"
                , publisherRef = Some Schema.MoriRef::{ namespace = "shinzui", name = "okf-profiles" }
                , export = Some "coordination.bugReports"
                , version = Some "v0.18.0"
                , pin = Some
                    "sha256:7d3a4a22be12fd0e697d6012ed1eb2efe4cb5dc4700d08fd49aa5e4c0e523df8"
                }
            )
        , okfVersion = "0.2"
        , description = Some
            "Reproducible defects in behavior Keiro already provides"
        }
      , Schema.OkfBundle::{
        , name = "user-documentation"
        , path = "docs/user"
        , profile = Some "mori/user-documentation-profile.dhall"
        , profileBinding = Some
            ( Schema.ProfileBinding.Published
                Schema.PinnedImport::{
                , publisher = "shinzui/okf-profiles"
                , publisherRef = Some Schema.MoriRef::{ namespace = "shinzui", name = "okf-profiles" }
                , export = Some "documentation.userDocumentation"
                , version = Some "v0.13.0"
                , pin = Some
                    "sha256:3be4c39d128ef8a21e39d7ae4eaef29097801b343ab5672caaf7e30186a8f91a"
                }
            )
        , okfVersion = "0.2"
        , description = Some
            "Reader-facing Keiro concepts, references, and operational documentation"
        }
      , Schema.OkfBundle::{
        , name = "guides"
        , path = "docs/guides"
        , profile = Some "mori/user-documentation-profile.dhall"
        , profileBinding = Some
            ( Schema.ProfileBinding.Published
                Schema.PinnedImport::{
                , publisher = "shinzui/okf-profiles"
                , publisherRef = Some Schema.MoriRef::{ namespace = "shinzui", name = "okf-profiles" }
                , export = Some "documentation.userDocumentation"
                , version = Some "v0.13.0"
                , pin = Some
                    "sha256:3be4c39d128ef8a21e39d7ae4eaef29097801b343ab5672caaf7e30186a8f91a"
                }
            )
        , okfVersion = "0.2"
        , description = Some
            "Task-oriented tutorials, adoption guides, explanations, and runbooks"
        }
      , Schema.OkfBundle::{
        , name = "terminology"
        , path = "docs/terminology"
        , profile = Some "mori/terminology-profile.dhall"
        , profileBinding = Some
            ( Schema.ProfileBinding.Published
                Schema.PinnedImport::{
                , publisher = "shinzui/okf-profiles"
                , publisherRef = Some Schema.MoriRef::{ namespace = "shinzui", name = "okf-profiles" }
                , export = Some "documentation.terminology"
                , version = Some "v0.17.0"
                , pin = Some
                    "sha256:a947f6c753b6a41f33a5898de8dd25124037eb8420dcf4baf5822fbd43207bd1"
                }
            )
        , okfVersion = "0.2"
        , description = Some
            "Keiro's controlled vocabulary: canonical terms, discouraged wording, succession, and code anchors"
        }
      ]
    }
