# macports-nono

A [MacPorts](https://www.macports.org/) ports tree for [nono](https://nono.sh)
(the agent sandbox from [nolabs-ai/nono](https://github.com/nolabs-ai/nono)).
It installs the prebuilt binary from the project's GitHub releases.
Both Intel (`x86_64`) and Apple Silicon (`arm64`) are supported, on macOS 10.12 or later.
Completions for bash, zsh and fish are installed too.

## Installation

```sh
curl -fsSLO https://raw.githubusercontent.com/stupidpupil/macports-nono/main/setup_macports_nono.sh
less setup_macports_nono.sh   # review it first
sudo bash setup_macports_nono.sh
sudo port install nono
```

`setup_macports_nono.sh` can safely be run more than once. It:

1. clones this repository to
   `/opt/local/var/macports/github.com/stupidpupil/macports-nono`, or
   fast-forwards it if it's already there
2. makes the checkout owned by `macports:macports`, so MacPorts can read it
   after dropping privileges
3. adds `file:///opt/local/var/macports/github.com/stupidpupil/macports-nono`
   to `/opt/local/etc/macports/sources.conf`, above the `[default]` tree

`PortIndex` is committed, so you don't need to run `portindex` yourself.

## Upgrading

```sh
sudo port selfupdate   # pulls this tree along with the default one
sudo port upgrade nono
```

Re-running `sudo bash setup_macports_nono.sh` also pulls the latest version.

## Automatic updates

`.github/workflows/update.yml` runs every 6 hours (and on demand from the
Actions tab, optionally with a specific version). It:

1. runs `scripts/update.sh` on a Linux runner. The script finds the latest
   release and stops if it isn't newer than the Portfile's version, so it
   never downgrades. Otherwise it downloads the macOS tarballs for both
   architectures and checks each one against the release's `SHA256SUMS.txt`.
   It also checks each tarball's signed build provenance with
   `gh attestation verify`. That has to show the file was built by
   `nolabs-ai/nono`'s `release.yml` workflow, from the matching tag, on a
   GitHub-hosted runner. If everything passes, it rewrites the version and
   checksums in the Portfile.
2. on an Intel (`macos-15-intel`) runner, installs MacPorts, lints the port,
   and checks that the arm64 download unpacks to an arm64 binary. It then
   tests and installs the x86_64 build, including its shell completions.
3. if that passes, applies the change as a patch and commits it with the
   regenerated `PortIndex` to `main`. If someone edited the Portfile in the
   meantime and the patch no longer applies, the commit fails instead of
   overwriting their edit.

`.github/workflows/test.yml` runs the same checks on every push and pull request.
It also fails if the committed `PortIndex` is out of date.

The arm64 binary is checked but never run in CI, because that needs an Apple
Silicon runner.

### Repository settings

The update workflow pushes with the built-in `GITHUB_TOKEN`. Under
**Settings → Actions → General → Workflow permissions**, select
**Read and write permissions**, or make sure branch protection on `main` lets
GitHub Actions push.

## Manual update

```sh
gh auth login                # once; needed for the provenance check
scripts/update.sh            # latest release (never downgrades)
scripts/update.sh 0.83.0     # a specific version (bump epoch yourself if older)
portindex                    # regenerate PortIndex
```

`NONO_SKIP_ATTESTATION=1 scripts/update.sh` skips the provenance check, for
local testing only.
