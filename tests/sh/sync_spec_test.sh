#!/bin/sh
# Tests for scripts/sync-spec.sh (spec.lock contract, ADR 015). No network:
# the release tarball is built here and passed via PDK_SPEC_TARBALL.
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

sync() { # ws tarball
  (cd "$1" && PDK_SPEC_TARBALL="$2" sh scripts/sync-spec.sh)
}

unpinned_lock_is_a_noop() {
  ws=$(make_workspace)
  printf '{"version": null, "sha256": null}\n' > "$ws/spec.lock"
  out=$(cd "$ws" && PDK_SPEC_TARBALL=/nonexistent sh scripts/sync-spec.sh)
  [ "$out" = "spec.lock is unpinned; nothing to sync" ] || { fail "unexpected output: $out"; return 1; }
  [ ! -e "$ws/vendor" ] || { fail "vendor/ was created"; return 1; }
}

checksum_mismatch_fails_and_leaves_vendor_untouched() {
  ws=$(make_workspace)
  fx=$(make_fixture)
  mkdir -p "$ws/vendor/spec/schema"
  echo sentinel > "$ws/vendor/spec/schema/sentinel.txt"
  before=$(tree_digest "$ws/vendor")
  write_lock "$ws" 0.1.0 "$(printf '0%.0s' $(seq 1 64))"
  if sync "$ws" "$fx/pdk-spec-0.1.0.tar.gz" >/dev/null 2>&1; then
    fail "sync succeeded despite checksum mismatch"; return 1
  fi
  after=$(tree_digest "$ws/vendor")
  [ "$before" = "$after" ] || { fail "vendor/ changed on mismatch"; return 1; }
}

matching_checksum_vendors_tarball_contents() {
  ws=$(make_workspace)
  fx=$(make_fixture)
  mkdir -p "$ws/vendor/spec/stale"
  echo stale > "$ws/vendor/spec/stale/old.txt"
  write_lock "$ws" 0.1.0 "$(sha256_of "$fx/pdk-spec-0.1.0.tar.gz")"
  sync "$ws" "$fx/pdk-spec-0.1.0.tar.gz" >/dev/null || { fail "sync failed"; return 1; }
  [ "$(tree_digest "$ws/vendor/spec")" = "$(tree_digest "$fx/tree")" ] \
    || { fail "vendor/spec/ does not match the tarball contents"; return 1; }
}

sync_is_idempotent() {
  ws=$(make_workspace)
  fx=$(make_fixture)
  write_lock "$ws" 0.1.0 "$(sha256_of "$fx/pdk-spec-0.1.0.tar.gz")"
  sync "$ws" "$fx/pdk-spec-0.1.0.tar.gz" >/dev/null || { fail "first sync failed"; return 1; }
  first=$(tree_digest "$ws/vendor")
  sync "$ws" "$fx/pdk-spec-0.1.0.tar.gz" >/dev/null || { fail "second sync failed"; return 1; }
  [ "$first" = "$(tree_digest "$ws/vendor")" ] || { fail "second sync changed vendor/"; return 1; }
}

# Exactly one of version/sha256 null is an error, never a silent no-op.
half_pinned_lock_fails_and_leaves_vendor_untouched() {
  fx=$(make_fixture)
  for lock in \
    '{"version": "0.1.0", "sha256": null}' \
    "{\"version\": null, \"sha256\": \"$(sha256_of "$fx/pdk-spec-0.1.0.tar.gz")\"}"; do
    ws=$(make_workspace)
    mkdir -p "$ws/vendor/spec"
    echo sentinel > "$ws/vendor/spec/sentinel.txt"
    before=$(tree_digest "$ws/vendor")
    printf '%s\n' "$lock" > "$ws/spec.lock"
    if sync "$ws" "$fx/pdk-spec-0.1.0.tar.gz" >/dev/null 2>&1; then
      fail "sync succeeded with half-pinned lock: $lock"; return 1
    fi
    [ "$before" = "$(tree_digest "$ws/vendor")" ] || { fail "vendor/ changed for lock: $lock"; return 1; }
  done
}

missing_tarball_fails_and_leaves_vendor_untouched() {
  ws=$(make_workspace)
  mkdir -p "$ws/vendor/spec"
  echo sentinel > "$ws/vendor/spec/sentinel.txt"
  before=$(tree_digest "$ws/vendor")
  write_lock "$ws" 0.1.0 "$(printf 'a%.0s' $(seq 1 64))"
  if sync "$ws" "$ws/does-not-exist.tar.gz" >/dev/null 2>&1; then
    fail "sync succeeded with a missing PDK_SPEC_TARBALL"; return 1
  fi
  [ "$before" = "$(tree_digest "$ws/vendor")" ] || { fail "vendor/ changed"; return 1; }
}

run_case unpinned_lock_is_a_noop
run_case checksum_mismatch_fails_and_leaves_vendor_untouched
run_case matching_checksum_vendors_tarball_contents
run_case sync_is_idempotent
run_case half_pinned_lock_fails_and_leaves_vendor_untouched
run_case missing_tarball_fails_and_leaves_vendor_untouched
finish
