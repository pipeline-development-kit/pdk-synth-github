# pdk-synth-github

The `pdk-synth-github` plugin that the `pdk` CLI calls to lower pdk IR to GitHub Actions workflows, composite actions and reusable workflows. Also holds the permissions registry and the action resolver used by `pdk import`.

> Status: not started. Implementation follows the [pdk specification](https://github.com/pipeline-development-kit/pdk-spec/blob/main/docs/spec.md).

Part of the [pipeline-development-kit](https://github.com/pipeline-development-kit) project. The specification, architecture decisions and shared schemas live in [`pdk-spec`](https://github.com/pipeline-development-kit/pdk-spec).

## Work packages owned here

09, 12, 13, 14, 15

## Relevant spec sections

- Spec: GitHub Actions dialect and synthesiser
- Spec: synthesiser plugin protocol

## Toolchain

Rust; depends on `pdk-plugin`, `pdk-yaml` and `pdk-testkit` from the `pdk-cli` repository (git tag until crates.io release). Output validated with actionlint and the SchemaStore workflow schema; smoke-tested with act.

## Development

`just` is the entry point: `just bootstrap` installs cargo-nextest, `just test` runs the tests, `just lint` runs the rustfmt and clippy gates, and `just ci` runs exactly what CI runs.

Schemas and conformance fixtures come from a `pdk-spec` release pinned in `spec.lock` and vendored under `vendor/spec/` with `just sync-spec` (never edit `vendor/spec/` by hand). `spec.lock` is unpinned until `pdk-spec` v0.1.0 is tagged.

scripts/sync-spec.sh is a byte-identical copy of pdk-cli's; change it there first.

## Licence

Apache-2.0. See [LICENSE](LICENSE).
