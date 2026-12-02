# macports-nono

A [MacPorts](https://www.macports.org/) ports tree for [nono](https://nono.sh)
(the agent sandbox from [nolabs-ai/nono](https://github.com/nolabs-ai/nono)).
It installs the prebuilt binary from the project's GitHub releases.
Both Intel (`x86_64`) and Apple Silicon (`arm64`) are supported, on macOS 10.12 or later.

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

1. runs `scripts/update.sh`, which finds the latest release, downloads the
   macOS tarballs for both architectures, checks them against the release's
   `SHA256SUMS.txt`, and rewrites the version and checksums in the Portfile
2. if something changed, installs MacPorts on an Intel (`macos-15-intel`) and
   an Apple Silicon (`macos-latest`) runner, then lints, tests, and installs the port
3. if both pass, commits the new Portfile and the regenerated `PortIndex` to `main`

`.github/workflows/test.yml` runs the same checks on every push and pull request.
It also fails if the committed `PortIndex` is out of date.

### Repository settings

The update workflow pushes with the built-in `GITHUB_TOKEN`. Under
**Settings → Actions → General → Workflow permissions**, select
**Read and write permissions**, or make sure branch protection on `main` lets
GitHub Actions push.

## Manual update

```sh
scripts/update.sh            # latest release
scripts/update.sh 0.82.0     # a specific version
portindex                    # regenerate PortIndex
```
