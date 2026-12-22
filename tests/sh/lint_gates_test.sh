#!/bin/sh
# WP-01 "Done when": clippy and rustfmt gates are active. Each case plants one
# defect in a copy of the crate and checks that `just lint` rejects it.
set -u
. "$(dirname "$0")/lib.sh"

# Shared target dir keeps repeated builds of the copies fast.
export CARGO_TARGET_DIR="$REPO_ROOT/target/lint-gates"

copy_crate() {
  ws=$(new_tmpdir)
  for f in Cargo.toml Cargo.lock rust-toolchain.toml justfile src tests; do
    cp -R "$REPO_ROOT/$f" "$ws/"
  done
  echo "$ws"
}

clean_crate_passes_just_lint() {
  ws=$(copy_crate)
  (cd "$ws" && just lint) >/dev/null 2>&1 || { fail "just lint failed on the clean crate"; return 1; }
}

clippy_warning_fails_just_lint() {
  ws=$(copy_crate)
  # Formatted and rustc-clean; only clippy (needless_return) objects.
  printf '\n#[allow(dead_code)]\nfn clippy_bait() -> i32 {\n    return 1;\n}\n' >> "$ws/src/main.rs"
  if out=$(cd "$ws" && just lint 2>&1); then
    fail "just lint passed with a clippy warning"; return 1
  fi
  case "$out" in *needless_return*) ;; *) fail "failed, but not on needless_return: $out"; return 1 ;; esac
}

misformatted_source_fails_just_lint() {
  ws=$(copy_crate)
  # Compiles cleanly and satisfies clippy; only rustfmt objects.
  printf '\n#[allow(dead_code)]\nfn  fmt_bait( )->i32{1}\n' >> "$ws/src/main.rs"
  if out=$(cd "$ws" && just lint 2>&1); then
    fail "just lint passed with misformatted source"; return 1
  fi
  case "$out" in *"Diff in"*) ;; *) fail "failed, but not on rustfmt: $out"; return 1 ;; esac
}

run_case clean_crate_passes_just_lint
run_case clippy_warning_fails_just_lint
run_case misformatted_source_fails_just_lint
finish
