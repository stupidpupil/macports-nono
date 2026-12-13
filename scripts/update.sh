#!/usr/bin/env bash
# Update security/nono/Portfile to the latest (or a given) nono release.
#
# Usage: scripts/update.sh [VERSION]
#   VERSION  e.g. 0.83.0 (without the leading "v"). Defaults to the latest
#            GitHub release. With no VERSION the script never downgrades;
#            an explicit VERSION is always applied (bump "epoch" yourself
#            if it is older than the current one).
#
# Every macOS tarball is verified against:
#   - the release's SHA256SUMS.txt, and
#   - its signed SLSA build provenance, which must show it was built by
#     nolabs-ai/nono's release.yml workflow from tag v$VERSION on a
#     GitHub-hosted runner (checked with "gh attestation verify").
#
# Requires: curl, openssl (with rmd160: LibreSSL or OpenSSL >= 3.0.7),
#           python3, and gh (authenticated via "gh auth login" or GH_TOKEN).
# Set GITHUB_TOKEN or GH_TOKEN to avoid GitHub API rate limits.
# NONO_SKIP_ATTESTATION=1 skips the provenance check (local testing only).
#
# Writes "version=<v>" and "changed=<true|false>" to $GITHUB_OUTPUT when set.

set -euo pipefail

REPO="nolabs-ai/nono"
SIGNER_WORKFLOW="$REPO/.github/workflows/release.yml"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PORTFILE="$ROOT/security/nono/Portfile"

token="${GH_TOKEN:-${GITHUB_TOKEN:-}}"
if [[ -n "$token" ]]; then
    export GH_TOKEN="$token"
fi

api() {
    local auth=()
    [[ -n "$token" ]] && auth=(-H "Authorization: Bearer $token")
    # ${auth[@]+...} keeps bash 3.2 (macOS /bin/bash) happy under "set -u".
    curl -fsSL ${auth[@]+"${auth[@]}"} -H "Accept: application/vnd.github+json" "$@"
}

output() {
    if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
        echo "version=$1" >> "$GITHUB_OUTPUT"
        echo "changed=$2" >> "$GITHUB_OUTPUT"
    fi
}

# Prints -1, 0 or 1 as version $1 is older than, equal to or newer than $2.
vercmp() {
    python3 -I - "$1" "$2" <<'PY'
import re, sys
def key(v):
    # Numeric release parts only; a pre-release suffix sorts below the release.
    main, _, pre = v.partition("-")
    return [int(x) for x in re.findall(r"\d+", main)], 0 if pre else 1
a, b = key(sys.argv[1]), key(sys.argv[2])
print((a > b) - (a < b))
PY
}

explicit=false
if [[ $# -ge 1 && -n "$1" ]]; then
    explicit=true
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

if [[ "$explicit" == false ]]; then
    case "$(vercmp "$version" "$current")" in
        0)
            echo "Already up to date."
            output "$version" false
            exit 0
            ;;
        -1)
            msg="Latest release v$version is older than the Portfile's v$current; not downgrading. Pass the version explicitly (and bump epoch) if this is intended."
            if [[ -n "${GITHUB_ACTIONS:-}" ]]; then echo "::warning::$msg"; else echo "warning: $msg" >&2; fi
            output "$current" false
            exit 0
            ;;
    esac
elif [[ "$(vercmp "$version" "$current")" == -1 ]]; then
    echo "warning: v$version is older than v$current. MacPorts won't treat this as an upgrade unless you also increase 'epoch' in the Portfile." >&2
fi

if [[ "${NONO_SKIP_ATTESTATION:-}" == 1 ]]; then
    echo "warning: NONO_SKIP_ATTESTATION=1, not verifying build provenance" >&2
elif ! command -v gh >/dev/null; then
    echo "error: gh is required to verify build provenance (install it, run 'gh auth login'," >&2
    echo "       or set NONO_SKIP_ATTESTATION=1 for local testing only)" >&2
    exit 1
fi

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

    if [[ "${NONO_SKIP_ATTESTATION:-}" != 1 ]]; then
        echo "Verifying build provenance of $file"
        gh attestation verify "$workdir/$file" \
            --repo "$REPO" \
            --signer-workflow "$SIGNER_WORKFLOW" \
            --source-ref "refs/tags/v$version" \
            --deny-self-hosted-runners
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
output "$version" "$changed"
