# pdk-synth-github task runner. `just ci` runs exactly what CI runs.

set shell := ["sh", "-eu", "-c"]

# List recipes.
default:
    @just --list

# Install toolchains and pinned validators.
bootstrap:
    rustup show active-toolchain
    cargo install cargo-nextest --locked --version 0.9.154

# Run the unit, integration and shell tests.
test:
    cargo nextest run --all-targets
    sh tests/sh/run.sh

# Run every test, ignoring any affected-only filter (none exists yet).
test-all: test

# Re-record snapshots. Never run in CI.
golden:
    @echo "golden: no snapshots yet (conformance outputs arrive in WP09); nothing to do"

# Run act-based smoke tests.
e2e:
    @echo "e2e: no act smoke tests yet (they arrive in WP09 and later); nothing to do"

# Run cargo-mutants on the synthesiser.
mutants:
    @echo "mutants: no synthesiser code yet (it arrives in WP09); nothing to do"

# rustfmt and clippy gates (eslint does not apply: no JavaScript here).
lint:
    cargo fmt --all -- --check
    cargo clippy --all-targets --all-features -- -D warnings

# Exactly what CI runs, in the same order.
ci: lint test-all

# Vendor the pdk-spec release pinned in spec.lock into vendor/spec/.
sync-spec:
    sh scripts/sync-spec.sh
