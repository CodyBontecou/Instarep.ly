#!/usr/bin/env bash
# CI check: announce.yml and review-state.yml must pin the same asc release, and that
# release asset must match its committed SHA-256 and report the pinned version.
# Reads the values the release workflows use; no secrets, no App Store Connect calls.
set -euo pipefail

wf_dir="${1:-.github/workflows}"
files=("$wf_dir/announce.yml" "$wf_dir/review-state.yml")

field() { grep -E "^  $2:" "$1" | head -1 | sed -E "s/^  $2: *//; s/ *#.*//"; }
url_line() { grep -E 'releases/download/\$\{ASC_VERSION\}/' "$1" | sed -E 's/^ *//'; }

version=$(field "${files[0]}" ASC_CLI_VERSION)
sha=$(field "${files[0]}" ASC_CLI_SHA256)
url=$(url_line "${files[0]}")

for f in "${files[@]}"; do
  [[ "$(field "$f" ASC_CLI_VERSION)" == "$version" ]] || { echo "::error::ASC_CLI_VERSION differs in $f"; exit 1; }
  [[ "$(field "$f" ASC_CLI_SHA256)" == "$sha" ]] || { echo "::error::ASC_CLI_SHA256 differs in $f"; exit 1; }
  [[ "$(url_line "$f")" == "$url" ]] || { echo "::error::asc download URL differs in $f"; exit 1; }
done
[[ -n "$version" && "$sha" =~ ^[0-9a-f]{64}$ && -n "$url" ]] || { echo "::error::could not read pin values"; exit 1; }

# Expand the URL template from the workflow (…/${ASC_VERSION}/asc_${ASC_VERSION}_linux_amd64).
full=$(printf '%s' "$url" | sed -E 's/.*"(https:[^"]+)".*/\1/')
full=${full//\$\{ASC_VERSION\}/$version}
echo "Pin: $version $sha"
echo "URL: $full"

tmp=$(mktemp -d)
curl -fsSL --retry 3 -o "$tmp/asc" "$full"
echo "$sha  $tmp/asc" | sha256sum -c -
chmod +x "$tmp/asc"
out=$("$tmp/asc" version)
echo "asc version: $out"
grep -qF "$version" <<<"$out" || { echo "::error::asc reports '$out', expected $version"; exit 1; }
