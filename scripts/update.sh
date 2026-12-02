#!/usr/bin/env bash
# Update security/nono/Portfile to the latest (or a given) nono release.
#
# Usage: scripts/update.sh [VERSION]
#   VERSION  e.g. 0.82.0 (without the leading "v"). Defaults to the latest
#            GitHub release.
#
# Requires: curl, openssl (with rmd160, e.g. macOS LibreSSL), python3.
# Set GITHUB_TOKEN to avoid GitHub API rate limits.
#
# Writes "version=<v>" and "changed=<true|false>" to $GITHUB_OUTPUT when set.

set -euo pipefail

REPO="nolabs-ai/nono"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PORTFILE="$ROOT/security/nono/Portfile"

api() {
    local auth=()
    [[ -n "${GITHUB_TOKEN:-}" ]] && auth=(-H "Authorization: Bearer $GITHUB_TOKEN")
    curl -fsSL "${auth[@]}" -H "Accept: application/vnd.github+json" "$@"
}

if [[ $# -ge 1 ]]; then
    version="${1#v}"
else
    tag="$(api "https://api.github.com/repos/$REPO/releases/latest" |
        python3 -I -c 'import json,sys; print(json.load(sys.stdin)["tag_name"])')"
    version="${tag#v}"
fi

if ! [[ "$version" =~ ^[0-9]+(\.[0-9]+)*([-.][0-9A-Za-z.]+)?$ ]]; then
    echo "error: unexpected version string: '$version'" >&2
    exit 1
fi

current="$(awk '$1 == "github.setup" { print $4 }' "$PORTFILE")"
echo "Current version: $current"
echo "Target version:  $version"

workdir="$(mktemp -d)"
trap 'rm -rf "$workdir"' EXIT

base="https://github.com/$REPO/releases/download/v$version"
curl -fsSL -o "$workdir/SHA256SUMS.txt" "$base/SHA256SUMS.txt"

args=("$PORTFILE" "$version")
for arch in x86_64 aarch64; do
    file="nono-v$version-$arch-apple-darwin.tar.gz"
    echo "Downloading $file"
    curl -fsSL -o "$workdir/$file" "$base/$file"

    sha256="$(openssl dgst -sha256 -r "$workdir/$file" | awk '{print $1}')"
    expected="$(awk -v f="$file" '$2 == f || $2 == "*"f { print $1 }' "$workdir/SHA256SUMS.txt")"
    if [[ -z "$expected" || "$sha256" != "$expected" ]]; then
        echo "error: sha256 mismatch for $file (got $sha256, SHA256SUMS.txt says '$expected')" >&2
        exit 1
    fi
    rmd160="$(openssl dgst -rmd160 -r "$workdir/$file" | awk '{print $1}')"
    size="$(wc -c < "$workdir/$file" | tr -d ' ')"
    args+=("$arch" "$rmd160" "$sha256" "$size")
done

python3 -I - "${args[@]}" <<'PY'
import re, sys

path, version, *rest = sys.argv[1:]
text = open(path).read()
orig = text

text, n = re.subn(r"^(github\.setup\s+nolabs-ai\s+nono\s+)\S+(\s+v)$",
                  lambda m: m.group(1) + version + m.group(2), text, flags=re.M)
assert n == 1, "github.setup line not found"

# Reset revision when the version changes.
if orig != text:
    text = re.sub(r"^(revision\s+)\d+$", r"\g<1>0", text, flags=re.M)

for i in range(0, len(rest), 4):
    arch, rmd160, sha256, size = rest[i:i + 4]
    pat = re.compile(
        r"(set nono_arch\s+" + re.escape(arch) + r"\n"
        r"\s+checksums\s+rmd160\s+)[0-9a-f]+(\s*\\\n\s+sha256\s+)[0-9a-f]+"
        r"(\s*\\\n\s+size\s+)\d+")
    text, n = pat.subn(lambda m: m.group(1) + rmd160 + m.group(2) + sha256
                       + m.group(3) + size, text)
    assert n == 1, f"checksums block for {arch} not found"

open(path, "w").write(text)
PY

if git -C "$ROOT" diff --quiet -- "$PORTFILE" 2>/dev/null; then
    changed=false
else
    changed=true
fi
echo "Portfile changed: $changed"

if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
    echo "version=$version" >> "$GITHUB_OUTPUT"
    echo "changed=$changed" >> "$GITHUB_OUTPUT"
fi
