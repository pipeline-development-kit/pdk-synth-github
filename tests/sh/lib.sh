# Shared helpers for the shell test suites. POSIX sh; sourced, not executed.

REPO_ROOT=$(cd "$(dirname "$0")/../.." && pwd)
export COPYFILE_DISABLE=1 # stop macOS tar adding ._ files

_failures=0
# One root per suite, so dirs made inside command substitutions are cleaned too.
_tmproot=$(mktemp -d "${TMPDIR:-/tmp}/pdk-test.XXXXXX")
trap 'rm -rf "$_tmproot"' EXIT
trap 'rm -rf "$_tmproot"; exit 130' INT TERM

new_tmpdir() {
  mktemp -d "$_tmproot/d.XXXXXX"
}

sha256_of() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | cut -d ' ' -f 1
  else
    shasum -a 256 "$1" | cut -d ' ' -f 1
  fi
}

# Prints a listing of every directory and file under $1 with file checksums.
tree_digest() {
  [ -d "$1" ] || { echo "tree_digest: no directory $1" >&2; return 1; }
  (
    cd "$1" || exit 1
    find . -type d | LC_ALL=C sort
    find . -type f | LC_ALL=C sort | while IFS= read -r f; do
      printf '%s %s\n' "$f" "$(sha256_of "$f")"
    done
  )
}

fail() {
  echo "    FAIL: $*" >&2
  _failures=$((_failures + 1))
}

# run_case NAME: runs shell function NAME in a subshell and reports the result.
run_case() {
  _before=$_failures
  # Not inside `if`: set -e is ignored in a condition context.
  ( set -e; "$1" )
  [ $? -eq 0 ] || fail "$1"
  if [ "$_failures" -eq "$_before" ]; then echo "  ok   $1"; else echo "  FAIL $1"; fi
}

finish() {
  [ "$_failures" -eq 0 ]
}
