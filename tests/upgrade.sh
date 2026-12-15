#!/bin/bash
# Offline regression checks. Only the fake brew and curl below can run.
set -euo pipefail
script="$(cd "$(dirname "$0")/.." && pwd)/brew-gh"
[[ -x $script ]] || { echo "Missing executable: $script" >&2; exit 1; }
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export work PATH="$work:$PATH"
export HOMEBREW_BOTTLE_DOMAIN=https://original.invalid
unset HOMEBREW_ARTIFACT_DOMAIN BREW_GH_MIRROR
export digest=$(printf payload | shasum -a 256 | cut -d ' ' -f1)
cat > "$work/brew" <<'BREW'
#!/bin/bash
set -eu
echo "$* | ${HOMEBREW_ARTIFACT_DOMAIN:-default} | ${HOMEBREW_BOTTLE_DOMAIN:-unset}" >> "$work/log"
case $1 in
  outdated) echo "$FAKE_REPORT"; exit "${outdated_status:-0}" ;;
  info)
    name=${!#}
    url="https://github.com/test/$name/releases/download/v1/$name.dmg"
    sha=$digest
    tap=homebrew/cask
    deps='[]'
    specs='{}'
    case $name in
      vendor) url=https://example.org/vendor.dmg ;;
      unchecked) sha=no_check ;;
      other) tap=third/party ;;
      private) url="$url?example=1" ;;
      header) specs='{"header":"private"}' ;;
      raw) url="https://raw.githubusercontent.com/example/app/v1/file.txt" ;;
      parent) deps='["child","child"]' ;;
      child) deps='["parent"]' ;;
      hello|source)
        printf '{"formulae":[{"tap":"homebrew/core","urls":{"stable":{"url":"https://github.com/test/%s/archive/v1.tar.gz","checksum":"%s"}},"bottle":{"stable":{"files":{"arm64_sequoia":{}}}}}]}' "$name" "$sha"
        exit 0 ;;
    esac
    printf '{"casks":[{"tap":"%s","url":"%s","sha256":"%s","depends_on":{"cask":%s},"url_specs":%s}]}' "$tap" "$url" "$sha" "$deps" "$specs" ;;
  --cache) echo "$work/cache" ;;
  upgrade|fetch|install|reinstall|update|search|--prefix) exit "${final_status:-0}" ;;
  *) exit 90 ;;
esac
BREW
cat > "$work/curl" <<'CURL'
#!/bin/bash
set -eu
while [[ $1 != --output ]]; do shift; done
echo "curl $3" >> "$work/log"
case "$3" in
  */broken.dmg) exit 22 ;;
  */cancel.dmg) exit 130 ;;
  */corrupt.dmg) printf corrupt > "$2" ;;
  *) printf payload > "$2" ;;
esac
CURL
chmod +x "$work/brew" "$work/curl"
[[ $(command -v brew) == "$work/brew" && $(command -v curl) == "$work/curl" ]]
run() {
  : > "$work/log"
  local expected=$1 status=0
  shift
  "$script" "$@" > "$work/output" 2>&1 || status=$?
  if [[ $status != "$expected" ]]; then
    cat "$work/output" "$work/log"; echo "unexpected status $status for $*"; exit 1
  fi
}
has() { grep -Fq -- "$1" "$work/log" || { cat "$work/log"; echo "missing $1"; exit 1; }; }
absent() { if grep -Fq -- "$1" "$work/log"; then cat "$work/log"; exit 1; fi; }

export FAKE_REPORT='{"formulae":[],"casks":[{"name":"app"},{"name":"other"},{"name":"vendor"},{"name":"unchecked"},{"name":"private"},{"name":"locked","pinned":true},{"name":"second"}]}'
run 0 upgrade
has 'outdated --json=v2 --cask'
has 'upgrade | https://gh-proxy.org/v2/docker/ghcr.io | unset'
has 'curl https://gh-proxy.org/https://github.com/test/app/releases/download/v1/app.dmg'
has 'second.dmg'
absent locked
[[ $(grep -c '^curl ' "$work/log") == 2 && $(grep -c '^upgrade ' "$work/log") == 1 ]]
run 0 upgrade --cask --greedy --no-quit
has 'outdated --json=v2 --cask --greedy'
has 'upgrade --cask --greedy --no-quit | default | https://original.invalid'
absent curl
run 0 upgrade --formula wget git
has 'upgrade --formula wget git | https://gh-proxy.org/v2/docker/ghcr.io'
absent outdated
run 0 upgrade --dry-run
absent outdated
absent curl
has 'upgrade --dry-run'
run 0 upgrade --cask -gn
absent outdated
has 'upgrade --cask -gn'
FAKE_REPORT='{"formulae":[{"name":"wget"}],"casks":[{"name":"app"}]}'
outdated_status=1 run 0 upgrade wget app
has 'outdated --json=v2 wget app --greedy'
has 'upgrade wget app |'
absent curl
FAKE_REPORT='{"formulae":[],"casks":[]}'
final_status=17 run 17 upgrade
absent 'info '
has 'upgrade |'
FAKE_REPORT='{"casks":[{"name":"broken"},{"name":"third"}]}'
run 0 upgrade --cask
has 'broken.dmg'
has 'third.dmg'
has 'upgrade --cask'
FAKE_REPORT='{"casks":[{"name":"corrupt"}]}'
run 1 upgrade
absent 'upgrade |'
FAKE_REPORT='{"casks":[{"name":"cancel"}]}'
run 130 upgrade
absent 'upgrade |'
[[ -z $(find "$work/cache" -name '.brew-gh.*' -o -name '*corrupt*') ]]
FAKE_REPORT='not-json'
run 1 upgrade
absent 'upgrade |'
run 0 fetch --cask app
has 'fetch --cask app'
absent curl
run 0 install hello
has 'install hello | https://gh-proxy.org/v2/docker/ghcr.io'
absent 'curl '
run 0 --wrap install --verbose parent hello header private
has 'install --verbose parent hello header private | default | https://original.invalid'
has '/child.dmg'
has '/parent.dmg'
[[ $(grep -c '^curl ' "$work/log") == 2 ]]
BREW_GH_MIRROR=https://mirror.example.org/ run 0 --wrap reinstall --cask raw vendor
has 'curl https://mirror.example.org/https://raw.githubusercontent.com/example/app/v1/file.txt'
absent 'vendor.dmg'
run 0 --wrap fetch --build-from-source source
has 'curl https://gh-proxy.org/https://github.com/test/source/archive/v1.tar.gz'
run 0 --wrap install --dry-run parent
absent 'info '
absent 'curl '
run 0 --wrap update
has 'update | default | https://original.invalid'
run 0 --wrap search example
has 'search example | default'
run 0 --wrap --prefix
has '--prefix | default'
printf damaged > "$work/cache/downloads/"*--app.dmg
FAKE_REPORT='{"casks":[{"name":"app"}]}'
run 1 upgrade
absent 'upgrade |'
absent 'curl '
echo 'upgrade tests passed'
