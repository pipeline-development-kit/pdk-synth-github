#!/bin/sh
# Structural checks for the WP-01 skeleton: spec.lock, CI workflow, licence,
# toolchain pin and standard justfile recipes.
set -u
. "$(dirname "$0")/lib.sh"

spec_lock_is_committed_unpinned() {
  [ "$(tr -d ' \n' < "$REPO_ROOT/spec.lock")" = '{"version":null,"sha256":null}' ] \
    || { fail "spec.lock is not {\"version\": null, \"sha256\": null}"; return 1; }
}

WF="$REPO_ROOT/.github/workflows/ci.yml"

# Prints the lines of a top-level key's block (the key line excluded).
top_level_block() { # key
  awk -v key="$1:" '
    $0 == key || index($0, key " ") == 1 { inside = 1; next }
    inside && /^[^ #]/ { exit }
    inside { print }
  ' "$WF"
}

# Prints the lines of job `ci` (the `  ci:` line excluded).
ci_job_block() {
  awk '
    /^  ci:[[:space:]]*$/ { inside = 1; next }
    inside && /^  [^ #]/ { exit }
    inside && /^[^ #]/ { exit }
    inside { print }
  ' "$WF"
}

ci_workflow_triggers_on_pull_request_and_push_to_main_only() {
  [ -f "$WF" ] || { fail "missing $WF"; return 1; }
  on=$(top_level_block on)
  keys=$(printf '%s\n' "$on" | sed -n 's/^  \([A-Za-z_]*\):.*/\1/p' | LC_ALL=C sort | tr '\n' ' ')
  [ "$keys" = "pull_request push " ] || { fail "on: triggers are '$keys', want 'pull_request push'"; return 1; }
  push=$(printf '%s\n' "$on" | awk '/^  push:/ { p = 1; next } /^  [^ ]/ { p = 0 } p')
  printf '%s\n' "$push" | grep -Eq '^    branches:[[:space:]]*\[[[:space:]]*main[[:space:]]*\][[:space:]]*$' \
    || { fail "push is not limited to branches: [main]"; return 1; }
  pr=$(printf '%s\n' "$on" | awk '/^  pull_request:/ { p = 1; next } /^  [^ ]/ { p = 0 } p' | grep -v '^[[:space:]]*$' || true)
  [ -z "$pr" ] || { fail "pull_request trigger is filtered: $pr"; return 1; }
}

ci_job_last_step_is_just_ci() {
  job=$(ci_job_block)
  [ -n "$job" ] || { fail "no job with id ci"; return 1; }
  # The last step: everything from the last "      - " line onwards.
  last=$(printf '%s\n' "$job" | awk '/^      - / { step = "" } { step = step $0 "\n" } END { printf "%s", step }' \
    | grep -v '^[[:space:]]*$' | grep -v '^[[:space:]]*#')
  printf '%s\n' "$last" | grep -Eq '^      (- |  )run:[[:space:]]*just ci[[:space:]]*$' \
    || { fail "last step of job ci is not 'run: just ci': $last"; return 1; }
  [ "$(printf '%s\n' "$last" | grep -c 'run:')" -eq 1 ] || { fail "last step has extra run: lines"; return 1; }
}

ci_installs_pinned_just_and_nextest() {
  grep -Eq '^[[:space:]]+tool:[[:space:]]*just@[0-9]+\.[0-9]+\.[0-9]+,[[:space:]]*cargo-nextest@[0-9]+\.[0-9]+\.[0-9]+[[:space:]]*$' "$WF" \
    || { fail "install-action tool: does not pin exact just and cargo-nextest versions"; return 1; }
}

bootstrap_pins_nextest_version() {
  out=$(cd "$REPO_ROOT" && just --dry-run bootstrap 2>&1) || { fail "just --dry-run bootstrap failed"; return 1; }
  printf '%s\n' "$out" | grep -Eq 'cargo install .*cargo-nextest' || { fail "bootstrap does not install cargo-nextest"; return 1; }
  printf '%s\n' "$out" | grep -Eq 'cargo install .*--locked' || { fail "bootstrap install is not --locked"; return 1; }
  printf '%s\n' "$out" | grep -Eq 'cargo install .*--version[ =][0-9]+\.[0-9]+\.[0-9]+([[:space:]]|$)' \
    || { fail "bootstrap does not pin an exact cargo-nextest version"; return 1; }
}

nextest_version_matches_between_ci_and_bootstrap() {
  ci_v=$(sed -n 's/.*cargo-nextest@\([0-9.]*\).*/\1/p' "$WF")
  bs_v=$(cd "$REPO_ROOT" && just --dry-run bootstrap 2>&1 | sed -n 's/.*--version[ =]\([0-9.]*\).*/\1/p')
  [ -n "$ci_v" ] && [ "$ci_v" = "$bs_v" ] || { fail "cargo-nextest: CI pins '$ci_v', bootstrap pins '$bs_v'"; return 1; }
}

# `just ci` runs the lint gates, then the tests, and never bootstrap
# (CI installs tools itself; ci must not install anything).
just_ci_runs_lint_then_tests_and_not_bootstrap() {
  out=$(cd "$REPO_ROOT" && just --dry-run ci 2>&1) || { fail "just --dry-run ci failed"; return 1; }
  line_of() { printf '%s\n' "$out" | grep -nF -- "$1" | head -n 1 | cut -d: -f1; }
  fmt=$(line_of 'cargo fmt --all -- --check')
  clippy=$(line_of 'cargo clippy --all-targets --all-features -- -D warnings')
  nextest=$(line_of 'cargo nextest run')
  shell=$(line_of 'sh tests/sh/run.sh')
  [ -n "$fmt" ] && [ -n "$clippy" ] && [ -n "$nextest" ] && [ -n "$shell" ] \
    || { fail "just ci does not run fmt, clippy, nextest and shell tests: $out"; return 1; }
  [ "$fmt" -lt "$nextest" ] && [ "$clippy" -lt "$nextest" ] && [ "$nextest" -lt "$shell" ] \
    || { fail "just ci does not run lint before tests: $out"; return 1; }
  if printf '%s\n' "$out" | grep -Eq 'cargo install|rustup'; then
    fail "just ci runs bootstrap steps: $out"; return 1
  fi
  deps=$(cd "$REPO_ROOT" && just --show ci | sed -n 's/^ci:\(.*\)$/\1/p')
  case " $deps " in *" bootstrap "*) fail "ci depends on bootstrap"; return 1 ;; esac
}

# Cross-check of the `test` recipe; tests/test_recipe.rs (run by nextest)
# checks the same. Neither suite can guard the line that runs it: `|| true`,
# a `-` prefix or deleting that line silences the suite and its guard
# together. Each suite pins both lines exactly (`just --show` keeps any `-`
# prefix, which `--dry-run` drops), so the suite on the other line catches it.
test_recipe_runs_nextest_then_the_shell_suite_unguarded() {
  shown=$(cd "$REPO_ROOT" && just --show test) || { fail "just --show test failed"; return 1; }
  body=$(printf '%s\n' "$shown" | awk '/^test:/ { inside = 1; next } inside && /^    / { print; next } inside { exit }')
  want=$(printf '    %s\n' 'cargo nextest run --all-targets' 'sh tests/sh/run.sh')
  [ "$body" = "$want" ] || { fail "test recipe body is not exactly nextest then run.sh: $body"; return 1; }
}

ci_actions_are_pinned_to_full_shas() {
  uses=$(grep -E '^[[:space:]-]*uses:' "$WF") || { fail "no uses: lines"; return 1; }
  bad=$(printf '%s\n' "$uses" | grep -Ev 'uses:[[:space:]]*[^@[:space:]]+@[0-9a-f]{40}[[:space:]]+#[[:space:]]*v[0-9]' || true)
  [ -z "$bad" ] || { fail "unpinned or uncommented actions: $bad"; return 1; }
}

licence_is_apache_2() {
  grep -q 'Apache License' "$REPO_ROOT/LICENSE" && grep -q 'Version 2.0, January 2004' "$REPO_ROOT/LICENSE" \
    || { fail "LICENSE is not Apache-2.0"; return 1; }
}

toolchain_is_pinned_to_exact_version() {
  grep -Eq '^channel[[:space:]]*=[[:space:]]*"[0-9]+\.[0-9]+\.[0-9]+"' "$REPO_ROOT/rust-toolchain.toml" \
    || { fail "rust-toolchain.toml does not pin an exact version"; return 1; }
}

justfile_defines_standard_recipes() {
  list=$(cd "$REPO_ROOT" && just --summary) || { fail "just --summary failed"; return 1; }
  for r in bootstrap test test-all golden e2e mutants lint ci sync-spec; do
    printf ' %s \n' "$list" | tr ' ' '\n' | grep -qx "$r" || { fail "missing recipe $r"; return 1; }
  done
}

placeholder_recipes_exit_zero() {
  for r in golden e2e mutants; do
    (cd "$REPO_ROOT" && just "$r") >/dev/null 2>&1 || { fail "just $r failed"; return 1; }
  done
}

# scripts/sync-spec.sh is a byte-identical copy of pdk-cli's canonical
# script (pdk-cli 6729eda). Change it in pdk-cli first, then update this hash.
CANONICAL_SYNC_SPEC_SHA256=0b85078b6df51e6d9217218825893426880502be9e19e851c16bd6898b8a6699

sync_spec_script_is_the_canonical_pdk_cli_copy() {
  actual=$(sha256_of "$REPO_ROOT/scripts/sync-spec.sh")
  [ "$actual" = "$CANONICAL_SYNC_SPEC_SHA256" ] \
    || { fail "scripts/sync-spec.sh drifted from pdk-cli's (sha256 $actual)"; return 1; }
}

readme_says_sync_spec_is_copied_from_pdk_cli() {
  grep -Fq "scripts/sync-spec.sh is a byte-identical copy of pdk-cli's; change it there first." "$REPO_ROOT/README.md" \
    || { fail "README.md lacks the sync-spec provenance note"; return 1; }
}

run_case spec_lock_is_committed_unpinned
run_case sync_spec_script_is_the_canonical_pdk_cli_copy
run_case readme_says_sync_spec_is_copied_from_pdk_cli
run_case ci_workflow_triggers_on_pull_request_and_push_to_main_only
run_case ci_job_last_step_is_just_ci
run_case ci_installs_pinned_just_and_nextest
run_case bootstrap_pins_nextest_version
run_case nextest_version_matches_between_ci_and_bootstrap
run_case just_ci_runs_lint_then_tests_and_not_bootstrap
run_case test_recipe_runs_nextest_then_the_shell_suite_unguarded
run_case ci_actions_are_pinned_to_full_shas
run_case licence_is_apache_2
run_case toolchain_is_pinned_to_exact_version
run_case justfile_defines_standard_recipes
run_case placeholder_recipes_exit_zero
finish
