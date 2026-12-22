#!/bin/sh
# Structural checks for the WP-01 skeleton: spec.lock, CI workflow, licence,
# toolchain pin and standard justfile recipes.
set -u
. "$(dirname "$0")/lib.sh"

spec_lock_is_committed_unpinned() {
  [ "$(tr -d ' \n' < "$REPO_ROOT/spec.lock")" = '{"version":null,"sha256":null}' ] \
    || { fail "spec.lock is not {\"version\": null, \"sha256\": null}"; return 1; }
}

ci_workflow_has_job_ci_running_just_ci() {
  wf="$REPO_ROOT/.github/workflows/ci.yml"
  [ -f "$wf" ] || { fail "missing $wf"; return 1; }
  grep -Eq '^  ci:[[:space:]]*$' "$wf" || { fail "no job with id ci"; return 1; }
  grep -Eq '^[[:space:]]+(- )?run:[[:space:]]*just ci[[:space:]]*$' "$wf" || { fail "no 'run: just ci' step"; return 1; }
  grep -Eq '^  pull_request:' "$wf" || { fail "not triggered on pull_request"; return 1; }
  grep -Eq '^  push:' "$wf" || { fail "not triggered on push"; return 1; }
  grep -Eq 'branches:[[:space:]]*\[[[:space:]]*main[[:space:]]*\]' "$wf" || { fail "push not limited to main"; return 1; }
}

ci_actions_are_pinned_to_full_shas() {
  wf="$REPO_ROOT/.github/workflows/ci.yml"
  uses=$(grep -E '^[[:space:]-]*uses:' "$wf") || { fail "no uses: lines"; return 1; }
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

run_case spec_lock_is_committed_unpinned
run_case ci_workflow_has_job_ci_running_just_ci
run_case ci_actions_are_pinned_to_full_shas
run_case licence_is_apache_2
run_case toolchain_is_pinned_to_exact_version
run_case justfile_defines_standard_recipes
run_case placeholder_recipes_exit_zero
finish
