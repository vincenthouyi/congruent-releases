#!/bin/sh
# Runs install.sh against a local fake release server.
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
pid=
cleanup() { [ -z "$pid" ] || kill "$pid" 2>/dev/null || true; rm -rf "$tmp"; }
trap cleanup EXIT
fail() { echo "FAIL: $*" >&2; exit 1; }

case "$(uname -s)/$(uname -m)" in
  Linux/x86_64) target=x86_64-unknown-linux-gnu ;;
  Linux/aarch64 | Linux/arm64) target=aarch64-unknown-linux-gnu ;;
  Darwin/arm64) target=aarch64-apple-darwin ;;
esac
version="0.4.0-beta.2"

# archive VERSION REPORTED: an archive for VERSION whose binary reports REPORTED
# and records every invocation in $CONGRUENT_TEST_CALLS.
archive() {
  name="congruent-$1-$target"
  mkdir -p "$tmp/pkg/$name"
  printf '#!/bin/sh\necho "$*" >>"${CONGRUENT_TEST_CALLS:-/dev/null}"\necho congruent-server %s\n' "$2" >"$tmp/pkg/$name/congruent-server"
  chmod 755 "$tmp/pkg/$name/congruent-server"
  tar -czf "$tmp/www/$name.tar.gz" -C "$tmp/pkg" "$name"
  if command -v sha256sum >/dev/null 2>&1; then sha256sum "$tmp/www/$name.tar.gz" | cut -d' ' -f1; else shasum -a 256 "$tmp/www/$name.tar.gz" | cut -d' ' -f1; fi
}

# manifest SHA256 [CHANNEL] [VERSION]: writes beta.json.
manifest() {
  v=${3:-$version}
  cat >"$tmp/www/beta.json" <<JSON
{
  "channel": "${2:-beta}",
  "version": "$v",
  "tag": "v$v",
  "commit": "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
  "published_at": "2026-12-12T00:00:00Z",
  "assets": {
    "$target": { "url": "$base/congruent-$v-$target.tar.gz", "sha256": "$1" }
  }
}
JSON
}

mkdir -p "$tmp/www"
port=$(python3 -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1])')
base="http://127.0.0.1:$port"
python3 -m http.server "$port" --bind 127.0.0.1 --directory "$tmp/www" >/dev/null 2>&1 &
pid=$!
i=0
until curl -fs "$base/" >/dev/null 2>&1; do i=$((i + 1)); [ "$i" -lt 50 ] || fail "server did not start"; sleep 0.1; done
export CONGRUENT_CHANNELS_URL="$base"

sum=$(archive "$version" "$version")

# Installs and verifies a matching archive.
manifest "$sum"
sh "$root/install.sh" --channel beta --dir "$tmp/bin" --no-service
[ -x "$tmp/bin/congruent-server" ] || fail "binary not installed"
[ "$("$tmp/bin/congruent-server")" = "congruent-server $version" ] || fail "binary has wrong content"

# Rejects a digest mismatch.
manifest "0000000000000000000000000000000000000000000000000000000000000000"
if sh "$root/install.sh" --channel beta --dir "$tmp/bin2" --no-service 2>/dev/null; then fail "sha256 mismatch was accepted"; fi
[ ! -e "$tmp/bin2/congruent-server" ] || fail "installed despite sha256 mismatch"

# Rejects a manifest for another channel.
manifest "$sum" nightly
if sh "$root/install.sh" --channel beta --dir "$tmp/bin4" --no-service 2>/dev/null; then fail "manifest for another channel was accepted"; fi

# Rejects a version that does not belong to the channel.
stable_sum=$(archive "0.4.0" "0.4.0")
manifest "$stable_sum" beta "0.4.0"
if sh "$root/install.sh" --channel beta --dir "$tmp/bin5" --no-service 2>/dev/null; then fail "stable version on beta was accepted"; fi

# Rejects a binary that reports another version.
wrong_sum=$(archive "0.4.0-beta.3" "0.4.0-beta.9")
manifest "$wrong_sum" beta "0.4.0-beta.3"
if sh "$root/install.sh" --channel beta --dir "$tmp/bin6" --no-service 2>/dev/null; then fail "binary with another version was accepted"; fi
[ ! -e "$tmp/bin6/congruent-server" ] || fail "installed a binary with another version"

if sh "$root/install.sh" --channel unknown --dir "$tmp/bin3" --no-service 2>/dev/null; then fail "unknown channel was accepted"; fi
if sh "$root/install.sh" --dir "" --no-service 2>/dev/null; then fail "empty --dir was accepted"; fi

if [ "$(uname -s)" = Linux ]; then
  # Re-installing with an existing service registration re-registers it for the new binary.
  export XDG_CONFIG_HOME="$tmp/config" CONGRUENT_TEST_CALLS="$tmp/calls"
  manifest "$sum"
  sh "$root/install.sh" --channel beta --dir "$tmp/svc" >/dev/null
  mkdir -p "$XDG_CONFIG_HOME/systemd/user"
  touch "$XDG_CONFIG_HOME/systemd/user/congruent-server.service"
  : >"$CONGRUENT_TEST_CALLS"
  sh "$root/install.sh" --channel beta --dir "$tmp/svc" >/dev/null
  [ "$(grep '^service' "$CONGRUENT_TEST_CALLS")" = "$(printf 'service uninstall\nservice install')" ] || fail "existing service was not re-registered"
  # A registration owned by another installation is left alone.
  if sh "$root/install.sh" --channel beta --dir "$tmp/other" 2>/dev/null; then fail "conflicting registration was accepted"; fi
  [ ! -e "$tmp/other/congruent-server" ] || fail "installed despite a conflicting registration"
  unset XDG_CONFIG_HOME CONGRUENT_TEST_CALLS
fi

sh "$root/install.sh" --uninstall --dir "$tmp/bin" --no-service
[ ! -e "$tmp/bin/congruent-server" ] || fail "uninstall left the binary"
if sh "$root/install.sh" --uninstall --dir "$tmp/bin" --no-service 2>/dev/null; then fail "uninstall of a missing binary was accepted"; fi

echo "install_test: ok"
