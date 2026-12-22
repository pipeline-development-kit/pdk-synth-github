#!/bin/sh
# Tests for scripts/sync-spec.sh (spec.lock contract, ADR 015). No network:
# the release tarball is built here and passed via PDK_SPEC_TARBALL, and a
# fake curl (tests/sh/lib.sh) fails any download attempt.
set -u
. "$(dirname "$0")/lib.sh"

# A workspace holding only the script and a spec.lock.
make_workspace() {
  ws=$(new_tmpdir)
  mkdir -p "$ws/scripts"
  cp "$REPO_ROOT/scripts/sync-spec.sh" "$ws/scripts/sync-spec.sh"
  echo "$ws"
}

# A release-shaped tarball: schema/ and conformance/ at the archive root.
make_fixture() {
  fx=$(new_tmpdir)
  mkdir -p "$fx/tree/schema/ir/v1" "$fx/tree/conformance/ir/sample-case"
  printf '{"$id": "ir.schema.json"}\n' > "$fx/tree/schema/ir/v1/ir.schema.json"
  printf '# Sample case\n' > "$fx/tree/conformance/ir/sample-case/README.md"
  tar -czf "$fx/pdk-spec-0.1.0.tar.gz" -C "$fx/tree" schema conformance
  echo "$fx"
}

write_lock() { # ws version sha256
  printf '{"version": "%s", "sha256": "%s"}\n' "$2" "$3" > "$1/spec.lock"
}

# Puts a sentinel tree in vendor/spec/ so "untouched" is observable.
seed_vendor() { # ws
  mkdir -p "$1/vendor/spec/schema"
  echo sentinel > "$1/vendor/spec/schema/sentinel.txt"
}

# sync WS [TARBALL]: runs the script; stdout/stderr go to $ws/out and $ws/err.
# Without TARBALL, PDK_SPEC_TARBALL is unset (the download path).
sync() {
  reset_curl_log
  if [ $# -ge 2 ]; then
    (cd "$1" && PDK_SPEC_TARBALL="$2" sh scripts/sync-spec.sh) > "$1/../out" 2> "$1/../err"
  else
    (cd "$1" && unset PDK_SPEC_TARBALL && sh scripts/sync-spec.sh) > "$1/../out" 2> "$1/../err"
  fi
}

# expect_failure WS MESSAGE [TARBALL]: sync must exit non-zero, print
# MESSAGE on stderr, leave vendor/ as it was and (with TARBALL) not call curl.
expect_failure() {
  _ws=$1 _msg=$2
  shift 2
  _before=$(tree_digest "$_ws/vendor")
  if sync "$_ws" "$@"; then
    fail "sync succeeded; expected failure with: $_msg"; return 1
  fi
  grep -Fq -- "$_msg" "$_ws/../err" || { fail "stderr lacks '$_msg': $(cat "$_ws/../err")"; return 1; }
  [ "$_before" = "$(tree_digest "$_ws/vendor")" ] || { fail "vendor/ changed"; return 1; }
  if [ $# -ge 1 ]; then assert_curl_not_called; fi
}

unpinned_lock_is_a_noop() {
  ws=$(make_workspace)
  printf '{"version": null, "sha256": null}\n' > "$ws/spec.lock"
  sync "$ws" /nonexistent || { fail "unpinned sync failed: $(cat "$ws/../err")"; return 1; }
  [ "$(cat "$ws/../out")" = "spec.lock is unpinned; nothing to sync" ] || { fail "unexpected output: $(cat "$ws/../out")"; return 1; }
  [ ! -e "$ws/vendor" ] || { fail "vendor/ was created"; return 1; }
  assert_curl_not_called
}

checksum_mismatch_fails_and_leaves_vendor_untouched() {
  ws=$(make_workspace)
  fx=$(make_fixture)
  seed_vendor "$ws"
  write_lock "$ws" 0.1.0 "$(printf '0%.0s' $(seq 1 64))"
  expect_failure "$ws" "checksum mismatch" "$fx/pdk-spec-0.1.0.tar.gz"
}

matching_checksum_vendors_tarball_contents() {
  ws=$(make_workspace)
  fx=$(make_fixture)
  mkdir -p "$ws/vendor/spec/stale"
  echo stale > "$ws/vendor/spec/stale/old.txt"
  write_lock "$ws" 0.1.0 "$(sha256_of "$fx/pdk-spec-0.1.0.tar.gz")"
  sync "$ws" "$fx/pdk-spec-0.1.0.tar.gz" || { fail "sync failed: $(cat "$ws/../err")"; return 1; }
  [ "$(tree_digest "$ws/vendor/spec")" = "$(tree_digest "$fx/tree")" ] \
    || { fail "vendor/spec/ does not match the tarball contents"; return 1; }
  [ "$(ls -A "$ws/vendor")" = spec ] || { fail "leftovers in vendor/: $(ls -A "$ws/vendor")"; return 1; }
  assert_curl_not_called
}

sync_is_idempotent() {
  ws=$(make_workspace)
  fx=$(make_fixture)
  write_lock "$ws" 0.1.0 "$(sha256_of "$fx/pdk-spec-0.1.0.tar.gz")"
  sync "$ws" "$fx/pdk-spec-0.1.0.tar.gz" || { fail "first sync failed"; return 1; }
  first=$(tree_digest "$ws/vendor")
  sync "$ws" "$fx/pdk-spec-0.1.0.tar.gz" || { fail "second sync failed"; return 1; }
  [ "$first" = "$(tree_digest "$ws/vendor")" ] || { fail "second sync changed vendor/"; return 1; }
  assert_curl_not_called
}

# Exactly one of version/sha256 null is an error, never a silent no-op.
half_pinned_lock_without_sha256_fails() {
  ws=$(make_workspace)
  fx=$(make_fixture)
  seed_vendor "$ws"
  printf '{"version": "0.1.0", "sha256": null}\n' > "$ws/spec.lock"
  expect_failure "$ws" 'spec.lock: "sha256" must be 64 lowercase hex characters' "$fx/pdk-spec-0.1.0.tar.gz"
}

half_pinned_lock_without_version_fails() {
  ws=$(make_workspace)
  fx=$(make_fixture)
  seed_vendor "$ws"
  printf '{"version": null, "sha256": "%s"}\n' "$(sha256_of "$fx/pdk-spec-0.1.0.tar.gz")" > "$ws/spec.lock"
  expect_failure "$ws" 'spec.lock: "version" must be a semver string' "$fx/pdk-spec-0.1.0.tar.gz"
}

uppercase_sha256_is_rejected() {
  ws=$(make_workspace)
  fx=$(make_fixture)
  seed_vendor "$ws"
  write_lock "$ws" 0.1.0 "$(sha256_of "$fx/pdk-spec-0.1.0.tar.gz" | tr 'a-f' 'A-F')"
  expect_failure "$ws" 'spec.lock: "sha256"' "$fx/pdk-spec-0.1.0.tar.gz"
}

missing_tarball_fails_and_leaves_vendor_untouched() {
  ws=$(make_workspace)
  seed_vendor "$ws"
  write_lock "$ws" 0.1.0 "$(printf 'a%.0s' $(seq 1 64))"
  expect_failure "$ws" "PDK_SPEC_TARBALL does not exist" "$ws/does-not-exist.tar.gz"
}

download_failure_requests_release_asset_and_leaves_vendor_untouched() {
  ws=$(make_workspace)
  seed_vendor "$ws"
  write_lock "$ws" 0.1.0 "$(printf 'a%.0s' $(seq 1 64))"
  url=https://github.com/pipeline-development-kit/pdk-spec/releases/download/v0.1.0/pdk-spec-0.1.0.tar.gz
  expect_failure "$ws" "download failed: $url" || return 1
  [ -f "$FAKE_CURL_LOG" ] || { fail "curl was not called"; return 1; }
  grep -Fxq -- "$url" "$FAKE_CURL_LOG" || { fail "curl not asked for $url: $(tr '\n' ' ' < "$FAKE_CURL_LOG")"; return 1; }
}

run_case unpinned_lock_is_a_noop
run_case checksum_mismatch_fails_and_leaves_vendor_untouched
run_case matching_checksum_vendors_tarball_contents
run_case sync_is_idempotent
run_case half_pinned_lock_without_sha256_fails
run_case half_pinned_lock_without_version_fails
run_case uppercase_sha256_is_rejected
run_case missing_tarball_fails_and_leaves_vendor_untouched
run_case download_failure_requests_release_asset_and_leaves_vendor_untouched
finish
