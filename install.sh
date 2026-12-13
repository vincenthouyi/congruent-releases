#!/bin/sh
# Installs congruent-server from a release channel.
# Usage: install.sh [--channel stable|beta|nightly] [--dir DIR] [--no-service]
#        install.sh --uninstall [--dir DIR] [--no-service]
set -eu

channel=stable
dir="$HOME/.local/bin"
service=1
uninstall=0
base="${CONGRUENT_CHANNELS_URL:-https://raw.githubusercontent.com/vincenthouyi/congruent-releases/main}"

fail() { echo "congruent install: $*" >&2; exit 1; }

while [ $# -gt 0 ]; do
  case "$1" in
    --channel) [ $# -ge 2 ] || fail "--channel needs a value"; channel=$2; shift 2 ;;
    --dir) [ $# -ge 2 ] || fail "--dir needs a value"; dir=$2; shift 2 ;;
    --no-service) service=0; shift ;;
    --uninstall) uninstall=1; shift ;;
    *) fail "unknown option: $1" ;;
  esac
done

[ -n "$dir" ] || fail "--dir must not be empty"
case "$dir" in -*) dir="./$dir" ;; esac

if [ "$uninstall" = 1 ]; then
  binary="$dir/congruent-server"
  [ -e "$binary" ] || fail "$binary does not exist"
  if [ "$service" = 1 ]; then
    "$binary" service uninstall
  fi
  rm -f -- "$binary"
  echo "Removed $binary"
  echo "Data in ${CONGRUENT_HOME:-$HOME/.congruent} is kept; delete it to remove projects, sessions, and settings."
  exit 0
fi

case "$channel" in
  stable | beta | nightly) ;;
  *) fail "unknown channel: $channel (expected stable, beta or nightly)" ;;
esac

case "$(uname -s)/$(uname -m)" in
  Linux/x86_64) target=x86_64-unknown-linux-gnu ;;
  Linux/aarch64 | Linux/arm64) target=aarch64-unknown-linux-gnu ;;
  Darwin/arm64) target=aarch64-apple-darwin ;;
  *) fail "unsupported platform: $(uname -s) $(uname -m)" ;;
esac

if command -v sha256sum >/dev/null 2>&1; then
  sha256() { sha256sum "$1" | cut -d' ' -f1; }
else
  sha256() { shasum -a 256 "$1" | cut -d' ' -f1; }
fi

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

command -v jq >/dev/null 2>&1 || fail "jq is required"
curl -fsSL "$base/$channel.json" -o "$tmp/manifest.json" || fail "cannot fetch the $channel manifest"
jq -e --arg channel "$channel" '.channel == $channel' "$tmp/manifest.json" >/dev/null || fail "the $channel manifest names another channel"
case "$channel" in
  stable) pattern='^[0-9]+\.[0-9]+\.[0-9]+$' ;;
  beta) pattern='^[0-9]+\.[0-9]+\.[0-9]+-beta\.[1-9][0-9]*$' ;;
  nightly) pattern='^[0-9]+\.[0-9]+\.[0-9]+-nightly\.[0-9]{8}(\.[1-9][0-9]*)?$' ;;
esac
version=$(jq -er --arg pattern "$pattern" '.version | select(test($pattern))' "$tmp/manifest.json") || fail "invalid $channel version"
jq -e --arg tag "v$version" '.tag == $tag' "$tmp/manifest.json" >/dev/null || fail "manifest tag does not match version $version"
url=$(jq -er --arg target "$target" '.assets[$target].url | strings' "$tmp/manifest.json") || fail "no archive for $target"
sum=$(jq -er --arg target "$target" '.assets[$target].sha256 | select(test("^[0-9a-f]{64}$"))' "$tmp/manifest.json") || fail "invalid SHA256 for $target"

echo "Installing congruent $version ($channel, $target)"
curl -fsSL "$url" -o "$tmp/congruent.tar.gz" || fail "cannot download $url"
[ "$(sha256 "$tmp/congruent.tar.gz")" = "$sum" ] || fail "sha256 mismatch for $url"

member="congruent-$version-$target/congruent-server"
tar -xOzf "$tmp/congruent.tar.gz" "$member" > "$tmp/congruent-server"
chmod 755 "$tmp/congruent-server"
[ "$("$tmp/congruent-server" --version)" = "congruent-server $version" ] || fail "the downloaded binary does not report version $version"

case "$(uname -s)" in
  Darwin) registration="$HOME/Library/LaunchAgents/com.vincenthou.congruent.server.plist" ;;
  *) registration="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user/congruent-server.service" ;;
esac
if [ "$service" = 1 ] && [ -e "$registration" ]; then
  # An existing service is re-registered so it runs the new binary.
  [ -x "$dir/congruent-server" ] || fail "a Congruent service is registered by another installation ($registration); run its service uninstall first"
  "$dir/congruent-server" service uninstall
fi

mkdir -p -- "$dir"
install -m 755 -- "$tmp/congruent-server" "$dir/congruent-server"
echo "Installed congruent-server $version to $dir"

if [ "$service" = 1 ]; then
  "$dir/congruent-server" service install
  echo "Open the login URL from: $dir/congruent-server login-url"
  if [ "$(uname -s)" = Linux ] && command -v loginctl >/dev/null 2>&1 \
    && [ "$(loginctl show-user "$(id -un)" -p Linger --value 2>/dev/null)" != yes ]; then
    echo "The service starts when you log in. To start it at boot, run: sudo loginctl enable-linger $(id -un)"
  fi
fi

case ":$PATH:" in
  *":$dir:"*) ;;
  *) echo "Add $dir to your PATH to run congruent-server directly." ;;
esac
