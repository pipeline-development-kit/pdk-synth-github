#!/bin/sh
# Vendors the pdk-spec release pinned in spec.lock into vendor/spec/.
#
# spec.lock is JSON: {"version": "<semver>", "sha256": "<hex>"}; both null
# means unpinned. The release asset pdk-spec-<version>.tar.gz (from tag
# v<version> of pipeline-development-kit/pdk-spec) holds schema/ and
# conformance/ at its root. Set PDK_SPEC_TARBALL to use a local tarball
# instead of downloading (tests do this; they never use the network).
#
# vendor/spec/ is replaced only after the checksum matches.
set -eu

root=$(cd "$(dirname "$0")/.." && pwd)
lock="$root/spec.lock"
vendor="$root/vendor/spec"
repo="pipeline-development-kit/pdk-spec"

die() {
  echo "sync-spec: $*" >&2
  exit 1
}

[ -f "$lock" ] || die "missing $lock"

# Prints the raw value of a top-level scalar field: a string's contents
# without quotes, or the bare word null.
# Plain BRE only (no \| alternation), so it works with BSD and GNU sed.
lock_field() {
  tr -d '\n\r' < "$lock" | sed -n \
    -e "s/.*\"$1\"[[:space:]]*:[[:space:]]*\"\([^\"]*\)\".*/\1/p" \
    -e "t" \
    -e "s/.*\"$1\"[[:space:]]*:[[:space:]]*null.*/null/p"
}

version=$(lock_field version)
sha256=$(lock_field sha256)
[ -n "$version" ] || die "spec.lock: \"version\" must be a string or null"
[ -n "$sha256" ] || die "spec.lock: \"sha256\" must be a string or null"

if [ "$version" = null ] && [ "$sha256" = null ]; then
  echo "spec.lock is unpinned; nothing to sync"
  exit 0
fi
[ "$version" != null ] || die "spec.lock: \"sha256\" is set but \"version\" is null"
[ "$sha256" != null ] || die "spec.lock: \"version\" is set but \"sha256\" is null"

case "$version" in
  "" | *[!0-9A-Za-z.+-]*) die "spec.lock: invalid version: $version" ;;
esac
sha256=$(printf '%s' "$sha256" | tr 'A-F' 'a-f')
case "$sha256" in
  *[!0-9a-f]*) die "spec.lock: sha256 is not hex: $sha256" ;;
esac
[ "${#sha256}" -eq 64 ] || die "spec.lock: sha256 must be 64 hex characters"

sha256_of() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | cut -d ' ' -f 1
  elif command -v shasum >/dev/null 2>&1; then
    shasum -a 256 "$1" | cut -d ' ' -f 1
  else
    die "need sha256sum or shasum"
  fi
}

work=$(mktemp -d "${TMPDIR:-/tmp}/sync-spec.XXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'rm -rf "$work"; exit 130' INT TERM
archive="$work/pdk-spec-$version.tar.gz"

if [ -n "${PDK_SPEC_TARBALL:-}" ]; then
  [ -f "$PDK_SPEC_TARBALL" ] || die "PDK_SPEC_TARBALL does not exist: $PDK_SPEC_TARBALL"
  cp "$PDK_SPEC_TARBALL" "$archive"
else
  url="https://github.com/$repo/releases/download/v$version/pdk-spec-$version.tar.gz"
  echo "Downloading $url"
  curl -fsSL --retry 3 -o "$archive" "$url" || die "download failed: $url"
fi

actual=$(sha256_of "$archive")
[ "$actual" = "$sha256" ] || die "checksum mismatch for pdk-spec $version: expected $sha256, got $actual; vendor/spec/ left unchanged"

mkdir "$work/extract"
tar -xzf "$archive" -C "$work/extract" || die "cannot extract pdk-spec-$version.tar.gz"
for d in schema conformance; do
  [ -d "$work/extract/$d" ] || die "pdk-spec-$version.tar.gz has no $d/ at its root"
done

mkdir -p "$root/vendor"
rm -rf "$vendor"
mv "$work/extract" "$vendor"
echo "Vendored pdk-spec $version into vendor/spec/"
