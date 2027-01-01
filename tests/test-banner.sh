#!/bin/bash
# Smoke test for src/motd-banner. Runs without root and only writes inside a temp directory.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
banner="$root/src/motd-banner"
config="$root/src/starship.toml"

[ -f "$banner" ] || { echo "FAIL: src/motd-banner missing" >&2; exit 1; }

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

fail() { echo "FAIL: $1" >&2; exit 1; }
has() { grep -qF -- "$2" <<<"$1" || fail "missing '$2' in: $1"; }
hasnt() { if grep -qF -- "$2" <<<"$1"; then fail "unexpected '$2' in: $1"; fi; }

# Fake apt-get, so the update count does not depend on the machine running the test
mkdir "$tmp/bin"
cat > "$tmp/bin/apt-get" <<'EOF'
#!/bin/sh
[ -n "${FAKE_APT_LOG:-}" ] && echo called >> "$FAKE_APT_LOG"
[ -n "${FAKE_APT_FAIL:-}" ] && exit 100
printf '%s' "${FAKE_APT_OUTPUT:-}"
EOF
chmod +x "$tmp/bin/apt-get"

# run <config dir> <cache file>: banner output without colour codes
run() {
  PATH="$tmp/bin:$PATH" MOTD_BANNER_DIR="$1" MOTD_BANNER_CACHE="$2" XDG_CACHE_HOME="${XDG:-$tmp/xdg}" \
    bash "$banner" 2>&1 |
    sed $'s/\e\\[[0-9;]*m//g'
}

# Host with a logo
mkdir "$tmp/logo"
printf '%s\n' 'TENANT="Test Tenant"' 'ROLE="Test role"' 'LOGO="logo.ans"' 'LOGO_COLS=11' > "$tmp/logo/host.conf"
printf '%s\r\n' 'logo line 1' 'logo line 2' 'logo line 3' > "$tmp/logo/logo.ans"
out=$(run "$tmp/logo" "$tmp/cache-logo/updates")
for s in 'Test Tenant' 'Test role' 'logo line 1' 'logo line 3' 'os' 'kernel' 'memory' 'disk /' 'reboot' 'up to date'; do
  has "$out" "$s"
done
grep -q '^  logo line 1   [^ ]' <<<"$out" || fail "logo line is not followed by the 3-space gap: $out"
hasnt "$out" $'\r'
# Rows without a logo line are padded to the same column
grep -qE '^ {16}[^ ]' <<<"$out" || fail "rows outside the logo are not padded: $out"

# Uneven and coloured logo lines are padded to LOGO_COLS (block characters are one column)
mkdir "$tmp/uneven"
printf '%s\n' 'TENANT="Uneven"' 'LOGO="logo.ans"' 'LOGO_COLS=12' > "$tmp/uneven/host.conf"
printf '%s\n' $'\e[38;2;1;2;3m\xe2\x96\x88\xe2\x96\x88\xe2\x96\x88\xe2\x96\x88' $'\e[1mabcdefghij\e[0m' 'ab' > "$tmp/uneven/logo.ans"
out=$(run "$tmp/uneven" "$tmp/cache-logo/updates")
rows=0
while IFS= read -r line; do
  [ -n "${line// /}" ] || continue
  # Two spaces, 12 logo columns, 3 spaces; the info column is empty only on the spacer row
  gap=$(LC_ALL=C.UTF-8; echo "${line:14:3}")
  [ "$gap" = '   ' ] || fail "info column misaligned: $line"
  first=$(LC_ALL=C.UTF-8; echo "${line:17:1}")
  [ "$first" != ' ' ] || fail "info column shifted right: $line"
  rows=$((rows + 1))
done <<<"$out"
[ "$rows" -ge 10 ] || fail "too few rows: $out"
for s in $'\xe2\x96\x88\xe2\x96\x88\xe2\x96\x88\xe2\x96\x88' abcdefghij '  ab '; do has "$out" "$s"; done
raw=$(PATH="$tmp/bin:$PATH" MOTD_BANNER_DIR="$tmp/uneven" MOTD_BANNER_CACHE="$tmp/cache-logo/updates" bash "$banner")
has "$raw" $'\xe2\x96\x88\e[0m'

# Without a tenant, or with the hostname as tenant, the title shows the hostname once
host=$(hostname -s)
mkdir "$tmp/untitled"
for tenant in '' "$host"; do
  printf 'TENANT=%q\n' "$tenant" > "$tmp/untitled/host.conf"
  out=$(run "$tmp/untitled" "$tmp/cache-logo/updates")
  grep -qxF "  $host" <<<"$out" || fail "title is not just the hostname: $out"
done

# Host without a logo
mkdir "$tmp/plain"
printf '%s\n' 'TENANT="Plain"' > "$tmp/plain/host.conf"
out=$(run "$tmp/plain" "$tmp/cache-plain/updates")
has "$out" 'Plain'
grep -q '^  Plain' <<<"$out" || fail "no-logo output must not be padded: $out"

# Colours from host.conf override the defaults
mkdir "$tmp/colour"
printf '%s\n' 'TITLE="1;2;3"' > "$tmp/colour/host.conf"
raw=$(PATH="$tmp/bin:$PATH" XDG_CACHE_HOME="$tmp/xdg" MOTD_BANNER_DIR="$tmp/colour" MOTD_BANNER_CACHE="$tmp/cache-plain/updates" bash "$banner")
has "$raw" $'\e[1;38;2;1;2;3m'
has "$raw" $'\e[38;2;142;202;230m'

# Spaces and quotes survive host.conf
role=$'Web "front" and it\'s $HOME box'
mkdir "$tmp/quoted"
printf 'ROLE=%q\n' "$role" > "$tmp/quoted/host.conf"
# shellcheck source=/dev/null
got=$(ROLE=""; . "$tmp/quoted/host.conf"; printf '%s' "$ROLE")
[ "$got" = "$role" ] || fail "ROLE changed after sourcing: $got"
has "$(run "$tmp/quoted" "$tmp/cache-plain/updates")" "$role"

# Pending updates are counted from a successful apt-get run
out=$(FAKE_APT_OUTPUT=$'Inst a (1 Debian:13/stable)\nInst b (2 Debian-Security:13/stable-security)\nConf a\n' \
  run "$tmp/plain" "$tmp/cache-pending/updates")
has "$out" '2 pending, 1 security'

# Missing cache and apt-get fails: unknown, and no cache is written
out=$(FAKE_APT_FAIL=1 run "$tmp/plain" "$tmp/cache-failed/updates")
has "$out" 'unknown'
hasnt "$out" 'up to date'
[ ! -e "$tmp/cache-failed/updates" ] || fail "failed apt-get wrote a cache"

# System cache not writable (parent is a file, so this also holds for root): per-user cache
: > "$tmp/not-a-dir"
out=$(XDG="$tmp/xdg-user" FAKE_APT_OUTPUT=$'Inst a (1 Debian:13/stable)\n' run "$tmp/plain" "$tmp/not-a-dir/updates")
has "$out" '1 pending'
[ -f "$tmp/xdg-user/motd-banner/updates" ] || fail "per-user cache not written"
out=$(env -u XDG_CACHE_HOME PATH="$tmp/bin:$PATH" HOME="$tmp/home" MOTD_BANNER_DIR="$tmp/plain" \
  MOTD_BANNER_CACHE="$tmp/not-a-dir/updates" bash "$banner")
has "$out" 'up to date'
[ -f "$tmp/home/.cache/motd-banner/updates" ] || fail "cache under HOME not written"

# No writable cache at all: unknown, and apt-get is not run
out=$(XDG="$tmp/not-a-dir" FAKE_APT_LOG="$tmp/apt.log" run "$tmp/plain" "$tmp/not-a-dir/updates")
has "$out" 'unknown'
hasnt "$out" 'up to date'
out=$(env -u XDG_CACHE_HOME -u HOME PATH="$tmp/bin:$PATH" FAKE_APT_LOG="$tmp/apt.log" MOTD_BANNER_DIR="$tmp/plain" \
  MOTD_BANNER_CACHE="$tmp/not-a-dir/updates" bash "$banner" 2>&1)
has "$out" 'unknown'
[ ! -e "$tmp/apt.log" ] || fail "apt-get ran without a writable cache"

# Nerd Font glyphs survived editing (UTF-8 bytes of U+F31B Ubuntu and U+F306 Debian)
grep -qF $'\xef\x8c\x9b' "$banner" || fail "Ubuntu glyph missing"
grep -qF $'\xef\x8c\x86' "$banner" || fail "Debian glyph missing"

# Starship config has exactly the default palette
grep -qx 'palette = "default"' "$config" || fail "starship palette is not default"
[ "$(grep -c '^\[palettes\.' "$config")" -eq 1 ] || fail "expected exactly one palette"
grep -qx '\[palettes\.default\]' "$config" || fail "default palette missing"

echo "PASS"
