<div align="center">

# brew-gh

Download Homebrew packages with aria2, using GH-Proxy for GitHub and direct links for vendor sites.

**English** · [简体中文](README_zh_CN.md)

</div>

A Homebrew mirror can speed up prebuilt packages while Mac apps still download slowly. During installs, reinstalls, upgrades, and fetches, `brew-gh` queues eligible files from GitHub and software vendors together. Vendor URLs go directly to the publisher or its CDN, without a GH-Proxy prefix.

The script checks each file against the SHA-256 checksum supplied by Homebrew before adding it to the Homebrew cache. Homebrew handles dependency resolution, installation, and upgrades. The script leaves Homebrew's source code, formulae, and casks unchanged.

## Quick start

On macOS, you'll need Bash, Homebrew, Git, `jq`, `curl`, and `shasum`. If you're missing `jq`, run `brew install jq` first.

For parallel downloads, install [aria2](https://aria2.github.io/) with `brew install aria2`. **brew-gh uses `aria2c` automatically when available and falls back to `curl` when it's missing.** No alias changes are needed.

```sh
git clone https://github.com/doubyoungle/brew-gh.git
cd brew-gh
./brew-gh --help
./brew-gh fetch --cask rectangle
```

The last command downloads Rectangle without installing it. On a fresh download, you'll see the mirror URL. Run it again to reuse the cached file after its checksum passes.

To install the script for your user account, run the following commands. If you already have a file at the destination, back it up first if needed.

```sh
mkdir -p "$HOME/.local/bin"
install -m 755 ./brew-gh "$HOME/.local/bin/brew-gh"
```

The installed script runs independently of the cloned repository. If `~/.local/bin` isn't on your `PATH`, use `"$HOME/.local/bin/brew-gh"` or set up the aliases below.

## Keep using `brew` in zsh

This step is optional. Check for conflicting aliases, add the following block to `~/.zshrc`, and open a new terminal.

```zsh
# >>> brew-gh >>>
if [[ -x "$HOME/.local/bin/brew-gh" ]]; then
  alias brew-gh='"$HOME/.local/bin/brew-gh"'
  alias brew='brew-gh --wrap'
  alias brew-native='command \brew'
fi
# <<< brew-gh <<<
```

| Command | GitHub files | Prebuilt packages (bottles) |
| --- | --- | --- |
| `brew` with the alias | Uses GH-Proxy for eligible files | Keeps your existing mirror or uses GH-Proxy's GitHub Container Registry (GHCR) mirror if none is set |
| `brew-gh` | Uses GH-Proxy for eligible files | Uses GH-Proxy's GHCR mirror for standard formula operations |
| `brew-native` | Uses Homebrew's own settings | Uses Homebrew's own settings |

In `--wrap` mode, the script checks the current environment for `HOMEBREW_BOTTLE_DOMAIN` and `HOMEBREW_ARTIFACT_DOMAIN`. It may miss settings defined only in `brew.env`. Passing `--cask` explicitly leaves the bottle mirror unchanged.

These aliases apply only to interactive zsh sessions that load them. Scripts and GUI apps that invoke Homebrew directly keep their usual behavior.

## Everyday use

If you've set up the zsh aliases, use `brew` as usual to keep your existing bottle mirror. These commands also work with `brew-gh` in place of `brew` if you want the GHCR mirror described above.

```sh
brew upgrade --dry-run
brew upgrade --cask --greedy
brew install --cask rectangle
```

### Using the script directly

```sh
# Preview upgrades without prefetching files through brew-gh
brew-gh upgrade --dry-run

# Upgrade all eligible packages, one category, or selected packages
brew-gh upgrade
brew-gh upgrade --cask --greedy
brew-gh upgrade --formula
brew-gh upgrade wget rectangle

# Install, reinstall, or download without installing
brew-gh install wget rectangle
brew-gh reinstall --cask rectangle
brew-gh fetch --cask rectangle
```

With `--greedy`, Homebrew also checks casks that update themselves or use the version `latest`. The script skips pinned packages in the upgrade list. If you've disabled Homebrew's automatic updates, run `brew update` first to refresh the index. Other subcommands, including `update`, `search`, and `info`, pass through unchanged.

## Parallel downloads

The script queues eligible GitHub and vendor files in one aria2 batch, skipping verified cache entries. By default, it downloads **up to 3 files at once with up to 4 connections per file**. Small files and servers without byte-range support may use fewer connections. The downloader name appears next to the destination host unless you pass `--quiet`.

| Environment variable | Default | Effect |
| --- | --- | --- |
| `BREW_GH_DOWNLOADER` | `auto` | `auto` and `aria2` prefer `aria2c` on `PATH`. Use `curl` to force sequential downloads. |
| `BREW_GH_CONCURRENCY` | `3` | Maximum simultaneous files in aria2, from 1 to 16 |
| `BREW_GH_CONNECTIONS` | `4` | Maximum connections per file in aria2, from 1 to 16 |
| `BREW_GH_VENDOR` | `1` | Set to `0` to leave vendor downloads to Homebrew while keeping GitHub acceleration. |

```sh
# Limit this upgrade to two files at once and four connections per file
BREW_GH_CONCURRENCY=2 BREW_GH_CONNECTIONS=4 brew-gh upgrade --cask

# Use curl for one command
BREW_GH_DOWNLOADER=curl brew-gh fetch --cask rectangle

# Fetch from the vendor with aria2, or let Homebrew handle vendor files for one upgrade
brew-gh fetch --cask appcleaner
BREW_GH_VENDOR=0 brew-gh upgrade --cask
```

These settings apply only to files prefetched by `brew-gh`. Homebrew still downloads bottles and metadata itself. The script ignores the user's aria2 configuration and netrc file. Every completed file must pass the same SHA-256 check regardless of downloader.

If you interrupt a download, the script stops before invoking the install or upgrade. When aria2 provides a control file, the script keeps it with the partial download in `$(brew --cache)/brew-gh/`. Rerun the command to try resuming the same URL and checksum. Resuming depends on server support.

### Choose a GitHub file mirror

The default prefix is `https://gh-proxy.org`. A custom mirror must accept the full original HTTPS URL appended to its prefix after a slash. Replace the example host with a service you trust.

```sh
BREW_GH_MIRROR=https://mirror.example.org brew-gh fetch --cask rectangle
```

`BREW_GH_MIRROR` controls only the GitHub file prefix. It doesn't change the separate registry endpoint for bottles, `https://gh-proxy.org/v2/docker/ghcr.io`.

## Coverage and failure handling

- **Public files.** The script reads metadata from the official `homebrew/cask` and `homebrew/core` taps using `brew info --json=v2`. It requires a fixed SHA-256 checksum. Matching GitHub release assets, source archives, and Raw files use the configured mirror. Eligible HTTPS links to vendor files use the original URL from the package metadata.
- **Dependencies.** The script recursively checks declared cask dependencies. Homebrew downloads bottled formula dependencies through the selected mirror. Dynamically generated resources, patches, and some build dependencies may use their original sources.
- **Handled by Homebrew.** Third-party taps, plain HTTP links, URLs with credentials or query strings, custom authentication headers, and casks without fixed checksums (`no_check`) skip prefetching. So do options such as `--HEAD`, `--all-platforms`, and `fetch --force`.
- **Download failures.** If aria2 leaves a file unfinished, the script retries just that file with curl using the same vendor or mirror URL. If curl also fails, Homebrew may fetch it from the original host. When the script sets the GHCR mirror, it disables automatic fallback for bottles. Use `brew-native` or the Homebrew executable directly to bypass the script.
- **Checksum mismatches.** The script stops and leaves existing cache entries untouched. Check the package version, download source, and Homebrew metadata before retrying.
- **Privacy and trust.** The mirror can see the public URLs you request. Choose a service you trust. Checksums verify that files match Homebrew's metadata. You still need to trust the software publisher.

The script may download files before Homebrew asks you to confirm installation. To preview upgrades, use `--dry-run`. If a future Homebrew version changes its cache naming scheme, Homebrew may download files again.

## Tests

Run the checks from the cloned repository. You don't need to install the script first.

```sh
/bin/bash -n brew-gh
/bin/bash tests/upgrade.sh
```

The offline tests use a temporary directory and mock `brew`, `aria2c`, and `curl`. They cover downloader selection with and without aria2, concurrency limits, interrupted downloads, per-file fallback, mixed upgrades, cache reuse, dependency deduplication, checksum mismatches, and argument forwarding. They don't install software.

## Update or uninstall

To update, run `git pull --ff-only` in the cloned repository, review the changes, and repeat the `install` command above.

To uninstall, remove the alias block from `~/.zshrc`, delete `~/.local/bin/brew-gh`, and open a new terminal. Homebrew and your installed packages stay in place.

## Related projects

- [Homebrew](https://brew.sh/) and its [command reference](https://docs.brew.sh/Manpage)
- [GH-Proxy](https://gh-proxy.org/)
- [abgox/scoop-tools](https://gitee.com/abgox/scoop-tools), which inspired the use of mirrors during installation and upgrades
