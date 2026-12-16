#!/bin/bash
# Offline regression checks. Only mock downloaders and Homebrew are on the test PATH.
set -euo pipefail
script="$(cd "$(dirname "$0")/.." && pwd)/brew-gh"
[[ -x $script ]] || { echo "Missing executable: $script" >&2; exit 1; }
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export work PATH="$work:$PATH"
export HOMEBREW_BOTTLE_DOMAIN=https://original.invalid
unset HOMEBREW_ARTIFACT_DOMAIN BREW_GH_MIRROR BREW_GH_DOWNLOADER BREW_GH_CONNECTIONS BREW_GH_CONCURRENCY BREW_GH_VENDOR
unset BREW_GH_NO_CHECK HOMEBREW_CASK_OPTS HOMEBREW_CASK_OPTS_REQUIRE_SHA
# Start with no aria2c regardless of what the developer has installed.
for tool in jq cat shasum cut mkdir mktemp ln mv rm unlink date stat touch file; do
  ln -s "$(command -v "$tool")" "$work/$tool"
done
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
      direct) url=https://cdn.example.org/releases/App%202.dmg ;;
      redirect) url=https://update.example.org/1.0/darwin-arm64/stable ;;
      directpartial) url=https://cdn.example.org/partial.dmg ;;
      directbad) url=https://cdn.example.org/corrupt.dmg ;;
      signed) url='https://cdn.example.org/app.zip?expires=1' ;;
      credentials) url=https://user:password@example.org/app.zip ;;
      insecure) url=http://example.org/app.zip ;;
      directheader) url=https://example.org/header.zip; specs='{"header":"private"}' ;;
      uncheckedvendor) url=https://example.org/latest.dmg; sha=no_check ;;
      uncheckedagent) url=https://example.org/ua.dmg; sha=no_check; specs='{"user_agent":":fake"}' ;;
      uncheckedother) url=https://example.org/other.dmg; sha=no_check; tap=third/party ;;
      othervendor) url=https://example.org/other.zip; tap=third/party ;;
      unknownpath) url=https://github.com/test/repo/issues/1 ;;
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
if [[ $2 == --head ]]; then
  echo "HEAD ${!#}" >> "$work/log"
  tag=${test_tag:-v1}
  case ${test_head:-} in
    fail) exit 22 ;;
    cancel) exit 130 ;;
    changed) if [[ -f $work/transfer ]]; then tag=changed; fi ;;
  esac
  printf '200\n%s\n%s\n%s\n\n"%s"\n.' "${test_size-7}" "${test_date-Tue, 15 Dec 2026 21:57:00 GMT}" \
    "${test_type:-application/octet-stream}" "$tag"
  exit 0
fi
while [[ $1 != --output ]]; do shift; done
echo "curl $3" >> "$work/log"
case "$3" in
  */latest.dmg) printf '\000abcdef' > "$2" ;;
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
  rm -f "$work/transfer"
  local expected=$1 status=0
  shift
  PATH="$work" "$script" "$@" > "$work/output" 2>&1 || status=$?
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
has 'curl https://example.org/vendor.dmg'
absent 'gh-proxy.org/https://example.org'
has 'second.dmg'
absent locked
[[ $(grep -c '^curl ' "$work/log") == 3 && $(grep -c '^upgrade ' "$work/log") == 1 ]]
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

cat > "$work/aria2c" <<'ARIA'
#!/bin/bash
set -eu
echo "aria2c $*" >> "$work/log"
for option in "$@"; do
  case $option in
    --dir=*) dir=${option#*=} ;;
    --input-file=*) input=${option#*=} ;;
  esac
done
status=0
while IFS= read -r url && read -r out; do
  echo "queued $url" >> "$work/log"
  dest="$dir/${out#out=}"
  mkdir -p "${dest%/*}"
  case $url in
    */latest.dmg)
      : > "$work/transfer"
      case ${test_body:-} in
        short) printf '\000abc' > "$dest" ;;
        html) printf '<html/>' > "$dest" ;;
        interrupt) printf part > "$dest"; : > "$dest.aria2"; exit 7 ;;
        *) printf '\000abcdef' > "$dest" ;;
      esac
      continue ;;
    */interrupt.dmg)
      if [[ -f $dest.aria2 && $(cat "$dest") == part ]]; then
        echo resumed >> "$work/log"
        unlink "$dest.aria2"
      else
        printf part > "$dest"
        : > "$dest.aria2"
        exit 7
      fi ;;
    */partial.dmg)
      printf part > "$dest"
      : > "$dest.aria2"
      status=2
      continue ;;
    */corrupt.dmg) printf damaged > "$dest"; continue ;;
    */broken.dmg) status=3; continue ;;
  esac
  printf payload > "$dest"
done < "$input"
exit "$status"
ARIA
chmod +x "$work/aria2c"
run 0 fetch --cask signed credentials insecure directheader uncheckedagent uncheckedother unchecked othervendor unknownpath
absent 'HEAD '
absent 'aria2c '
absent 'curl '
BREW_GH_VENDOR=0 run 0 fetch direct
absent 'aria2c '
absent 'curl '
FAKE_REPORT='{"casks":[{"name":"direct"},{"name":"redirect"},{"name":"directpartial"},{"name":"githubapp"}]}'
BREW_GH_MIRROR=https://mirror.example.org run 0 --wrap upgrade --cask
has 'queued https://cdn.example.org/releases/App%202.dmg'
has 'queued https://update.example.org/1.0/darwin-arm64/stable'
has 'queued https://mirror.example.org/https://github.com/test/githubapp/releases/download/v1/githubapp.dmg'
has 'curl https://cdn.example.org/partial.dmg'
absent 'mirror.example.org/https://cdn.example.org'
[[ $(grep -c '^aria2c ' "$work/log") == 1 && $(grep -c '^queued ' "$work/log") == 4 ]]
key=$(printf %s 'https://cdn.example.org/releases/App%202.dmg' | shasum -a 256 | cut -d ' ' -f1)
[[ -f "$work/cache/downloads/$key--App%202.dmg" ]]
run 0 --wrap upgrade --cask
absent 'aria2c '
absent 'curl '
run 1 fetch directbad
absent 'fetch directbad |'
absent 'curl '
FAKE_REPORT='{"casks":[{"name":"alpha"},{"name":"beta"},{"name":"partial"}]}'
run 0 --wrap upgrade --cask
has 'aria2c --no-conf --no-netrc'
has '--max-concurrent-downloads=3 --max-connection-per-server=4 --split=4'
has '--continue=true'
has 'queued https://gh-proxy.org/https://github.com/test/alpha/releases/download/v1/alpha.dmg'
has 'curl https://gh-proxy.org/https://github.com/test/partial/releases/download/v1/partial.dmg'
[[ $(grep -c '^aria2c ' "$work/log") == 1 && $(grep -c '^queued ' "$work/log") == 3 ]]
[[ $(grep -c '^curl ' "$work/log") == 1 ]]
run 0 --wrap upgrade --cask
absent 'aria2c '
absent 'curl '
BREW_GH_CONNECTIONS=8 BREW_GH_CONCURRENCY=2 run 0 fetch --quiet gamma gamma
has '--max-concurrent-downloads=2 --max-connection-per-server=8 --split=8'
has '--quiet=true'
[[ $(grep -c '^queued ' "$work/log") == 1 ]]
BREW_GH_DOWNLOADER=curl run 0 fetch forcecurl
has 'curl https://gh-proxy.org/'
absent 'aria2c '
BREW_GH_CONNECTIONS=17 run 1 fetch badoptions
absent 'aria2c '
BREW_GH_CONCURRENCY=0 run 1 fetch badoptions
absent 'aria2c '
run 130 fetch interrupt
absent 'curl '
absent 'fetch interrupt |'
run 0 fetch interrupt
has resumed
has 'fetch interrupt |'
run 1 fetch corrupt
absent 'curl '
absent 'fetch corrupt |'
run 0 fetch broken
has 'curl https://gh-proxy.org/'
has 'fetch broken |'
[[ -z $(find "$work/cache/brew-gh" -mindepth 1) ]]

# Only public vendor casks may opt into the no_check path. Native SHA
# requirements and explicit user preferences take precedence.
for mode in BREW_GH_NO_CHECK=0 BREW_GH_VENDOR=0 HOMEBREW_CASK_OPTS=--require-sha HOMEBREW_CASK_OPTS_REQUIRE_SHA=1; do
  (export "$mode"; run 0 install --cask uncheckedvendor; absent 'HEAD '; absent 'aria2c '; absent 'curl ')
done
run 0 upgrade --dry-run --cask uncheckedvendor
absent 'HEAD '
run 0 install --cask --require-sha uncheckedvendor
absent 'HEAD '
run 0 fetch --force --cask uncheckedvendor
absent 'HEAD '
for mode in test_head=fail test_size= test_size=0 test_date= test_date=invalid test_type=text/html; do
  (export "$mode"; run 0 fetch uncheckedvendor; has 'fetch uncheckedvendor |'; absent 'aria2c '; absent 'curl ')
done
test_head=cancel run 130 fetch uncheckedvendor
absent 'fetch uncheckedvendor |'
test_body=interrupt run 130 fetch uncheckedvendor
absent 'fetch uncheckedvendor |'
[[ -z $(find "$work/cache/brew-gh" -mindepth 1) ]]

url=https://example.org/latest.dmg
key=$(printf %s "$url" | shasum -a 256 | cut -d ' ' -f1)
target="$work/cache/downloads/$key--latest.dmg"
receipt="$work/cache/brew-gh/$key.no_check"
FAKE_REPORT='{"casks":[{"name":"uncheckedvendor"},{"name":"mixed"}]}'
run 0 --wrap upgrade --cask --greedy
has "queued $url"
has 'queued https://gh-proxy.org/https://github.com/test/mixed/'
has 'upgrade --cask --greedy |'
[[ $(grep -c '^aria2c ' "$work/log") == 1 && $(grep -c '^HEAD ' "$work/log") == 2 ]]
[[ $(stat -f '%z %m' "$target") == '7 1797371820' && -f $receipt ]]
original=$(stat -f %i "$target")
run 0 --wrap upgrade --cask --greedy
absent 'aria2c '
absent 'curl '
[[ $(grep -c '^HEAD ' "$work/log") == 1 && $(stat -f %i "$target") == "$original" ]]

# A new ETag at the same URL, size and timestamp must invalidate the old
# receipt. A failed replacement must leave both original files intact.
export test_tag=v2
for mode in test_body=short test_body=html test_head=changed; do
  (export "$mode"; run 1 fetch uncheckedvendor; has "queued $url"; absent 'fetch uncheckedvendor |')
  [[ $(stat -f %i "$target") == "$original" && -f $receipt ]]
done
BREW_GH_DOWNLOADER=curl run 0 fetch uncheckedvendor
has "curl $url"
absent 'aria2c '
run 0 fetch uncheckedvendor
absent 'queued '
absent 'curl '
printf '\000broken' > "$target"
touch -mt 203001010000.00 "$target"
run 1 fetch uncheckedvendor
absent 'fetch uncheckedvendor |'
absent 'queued '

# Homebrew's own cache entries may have a different basename and no receipt.
rm "$receipt"
native="$work/cache/downloads/$key--vendor-chosen-name.dmg"
mv "$target" "$native"
printf '\000abcdef' > "$native"
touch -mt 203001010000.00 "$native"
run 0 fetch uncheckedvendor
absent 'queued '
absent 'curl '
[[ -s $receipt ]]
touch -mt 202001010000.00 "$native"
run 0 fetch uncheckedvendor
has "queued $url"
[[ $(stat -f %m "$native") == 1797371820 && ! -e $target ]]
rm "$work/aria2c"
test_tag=v3 run 0 fetch uncheckedvendor
has "curl $url"
test_tag=v3 run 0 fetch uncheckedvendor
absent 'curl '
echo 'upgrade tests passed'
