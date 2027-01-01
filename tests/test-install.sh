#!/bin/bash
# Installer test in a throwaway container. Needs Docker and network (apt and the Starship download).
# Usage: test-install.sh [image]   (Debian or Ubuntu, default ubuntu:24.04)
set -euo pipefail

repo=$(cd "$(dirname "$0")/.." && pwd)
image=${1:-ubuntu:24.04}

docker run --rm -i -v "$repo:/src:ro" "$image" bash -s <<'CONTAINER'
set -euo pipefail

fail() { echo "FAIL: $1" >&2; exit 1; }
has() { grep -qF -- "$2" <<<"$1" || fail "missing '$2' in: $1"; }

export DEBIAN_FRONTEND=noninteractive
apt_quiet() { local out; out=$(apt-get "$@" 2>&1) || fail "apt-get $*: $out"; }
apt_quiet update -qq
apt_quiet install -y -qq curl ca-certificates tar iproute2 procps
if command -v python3 >/dev/null; then fail "python3 must not be present"; fi

conf=/etc/motd-banner/host.conf
rc=/etc/bash.bashrc
start='# >>> starship (managed) >>>'
end='# <<< starship (managed) <<<'
tenant='CI "Test"'
role='Test runner'

blocks() { echo "$(grep -cxF "$start" "$rc") $(grep -cxF "$end" "$rc")"; }
conf_value() { (TENANT=""; ROLE=""; . "$conf"; printf '%s' "${!1}"); }
checksum() { sha256sum "$rc" "$conf" 2>/dev/null; }

# Things the installer has to switch off or only report
mkdir -p /etc/update-motd.d
printf '#!/bin/sh\necho hello\n' > /etc/update-motd.d/99-test
chmod 755 /etc/update-motd.d/99-test
printf '#!/bin/sh\necho target\n' > /tmp/motd-target
chmod 755 /tmp/motd-target
ln -s /tmp/motd-target /etc/update-motd.d/50-tool
echo 'Static motd' > /etc/motd.real
ln -sf motd.real /etc/motd
echo '# eval "$(starship init bash)"' >> /root/.bashrc
dotfile=$(sha256sum /root/.bashrc)
rc_meta=$(stat -c '%u:%g:%a' "$rc")

# Fresh install
log=$(TENANT="$tenant" ROLE="$role" BACKUP_DIR=/tmp/backup bash /src/install.sh 2>&1) || fail "install failed: $log"
has "$log" '/root/.bashrc'
out=$(/usr/local/bin/motd-banner)
has "$out" "$tenant"
has "$out" "$role"
[ "$(conf_value TENANT)" = "$tenant" ] || fail "TENANT changed: $(conf_value TENANT)"
[ "$(conf_value ROLE)" = "$role" ] || fail "ROLE changed: $(conf_value ROLE)"
bash -n "$rc"
has "$(/usr/local/bin/starship --version)" '1.28.1'
[ "$(blocks)" = "1 1" ] || fail "expected one managed block: $(blocks)"
[ "$(stat -c '%u:%g:%a' "$rc")" = "$rc_meta" ] || fail "bash.bashrc owner or mode changed"
[ "$(stat -c %a "$conf")" = 644 ] || fail "host.conf is not world readable"
[ -f /etc/starship.toml ] || fail "starship.toml missing"
[ -f /var/cache/motd-banner/updates ] || fail "update cache not prefilled"
[ ! -x /etc/update-motd.d/99-test ] || fail "update-motd.d script still executable"
if [ -e /etc/update-motd.d/50-tool ] || [ -L /etc/update-motd.d/50-tool ]; then fail "motd link not removed"; fi
[ -x /tmp/motd-target ] || fail "link target lost its execute bit"
[ "$(/tmp/motd-target)" = target ] || fail "link target does not run"
[ ! -s /etc/motd ] || fail "/etc/motd not emptied"
[ "$(sha256sum /root/.bashrc)" = "$dotfile" ] || fail "root dotfile was edited"
[ "$(stat -c %a /tmp/backup)" = 700 ] || fail "backup dir mode"
first=$(ls /tmp/backup/*.tar.gz)
[ "$(stat -c %a "$first")" = 600 ] || fail "archive mode"
list=$(tar -tzf "$first")
has "$list" 'etc/bash.bashrc'
has "$list" 'etc/motd.real'
has "$list" 'etc/update-motd.d/50-tool'
has "$log" "Backup: $first"

# An SSH login shell shows the banner once, and shells below it stay silent
login=$(env -u MOTD_BANNER_SHOWN -u STARSHIP_CONFIG SSH_CONNECTION='192.0.2.1 50000 192.0.2.2 22' TERM=xterm-256color \
  bash -c 'PS1="$ "; . /etc/bash.bashrc; . /etc/bash.bashrc
    echo "shown=${MOTD_BANNER_SHOWN:-} config=${STARSHIP_CONFIG:-}"
    bash -c "PS1=x; . /etc/bash.bashrc; echo nested-done"' 2>&1)
has "$login" "$role"
has "$login" 'shown=1 config=/etc/starship.toml'
has "$login" 'nested-done'
[ "$(grep -c 'kernel' <<<"$login")" = 1 ] || fail "banner not shown exactly once: $login"

# A non-root login with a stale system cache refreshes its own copy
useradd -m -d /tmp/tester-home tester
touch -d '2 hours ago' /var/cache/motd-banner/updates
runuser -u tester -- env -u XDG_CACHE_HOME HOME=/tmp/tester-home /usr/local/bin/motd-banner >/dev/null
[ -f /tmp/tester-home/.cache/motd-banner/updates ] || fail "no per-user update cache"

# Rerun with no variables keeps values and colour overrides
echo 'TITLE="1;2;3"' >> "$conf"
cp -p "$conf" /tmp/host.conf.before
rc_sum=$(sha256sum "$rc")
BACKUP_DIR=/tmp/backup2 bash /src/install.sh >/dev/null
[ "$(blocks)" = "1 1" ] || fail "rerun block count: $(blocks)"
[ "$(sha256sum "$rc")" = "$rc_sum" ] || fail "rerun changed bash.bashrc"
[ "$(conf_value TENANT)" = "$tenant" ] || fail "rerun lost TENANT"
[ "$(conf_value ROLE)" = "$role" ] || fail "rerun lost ROLE"
grep -qxF 'TITLE="1;2;3"' "$conf" || fail "rerun lost colour line"
cmp -s <(grep -v '^#' "$conf" | sort) <(grep -v '^#' /tmp/host.conf.before | sort) || fail "rerun changed host.conf values"
second=$(ls /tmp/backup2/*.tar.gz)
list=$(tar -tzf "$second")
for f in etc/bash.bashrc etc/motd-banner/host.conf etc/starship.toml; do has "$list" "$f"; done

# A third run does not grow host.conf
lines=$(wc -l < "$conf")
BACKUP_DIR=/tmp/backup3 bash /src/install.sh >/dev/null
[ "$(wc -l < "$conf")" = "$lines" ] || fail "host.conf grows on rerun"

# Bad input fails with the exact message and changes nothing
printf '%s\n' 'AAAAAAAA' 'BBBBBBBB' 'CCCCCCCC' > /tmp/logo.ans
expect_error() {
  local message=$1 before err
  shift
  before=$(checksum)
  if err=$(env BACKUP_DIR=/tmp/backup-err "$@" bash /src/install.sh 2>&1 >/dev/null); then fail "expected failure: $*"; fi
  [ "$err" = "$message" ] || fail "wrong error for $*: $err"
  [ "$(checksum)" = "$before" ] || fail "files changed after: $*"
  [ ! -e /tmp/backup-err ] || fail "backup created before validation: $*"
}
expect_error 'LOGO file not readable: /nonexistent' LOGO=/nonexistent LOGO_COLS=8
expect_error 'LOGO_COLS must be a positive integer when LOGO is set' LOGO=/tmp/logo.ans
expect_error 'LOGO_COLS must be a positive integer when LOGO is set' LOGO=/tmp/logo.ans LOGO_COLS=0
expect_error 'LOGO_COLS must be a positive integer when LOGO is set' LOGO=/tmp/logo.ans LOGO_COLS=-1
expect_error 'LOGO_COLS must be a positive integer when LOGO is set' LOGO=/tmp/logo.ans LOGO_COLS=abc
expect_error 'LOGO_COLS must be a non-negative integer' LOGO_COLS=abc
mkdir -m 755 /tmp/existing
expect_error 'BACKUP_DIR exists and its mode is not 700: /tmp/existing' BACKUP_DIR=/tmp/existing
[ "$(stat -c %a /tmp/existing)" = 755 ] || fail "existing directory mode changed"

# Logo, and a changed ROLE with spaces and quotes
new_role=$'Web "front" and it\'s $HOME; box'
ROLE="$new_role" LOGO=/tmp/logo.ans LOGO_COLS=8 BACKUP_DIR=/tmp/backup4 bash /src/install.sh >/dev/null
out=$(/usr/local/bin/motd-banner)
for s in AAAAAAAA BBBBBBBB CCCCCCCC "$new_role" "$tenant"; do has "$out" "$s"; done
grep -qx 'LOGO="logo.ans"' "$conf" || fail "LOGO line: $(cat "$conf")"
[ "$(conf_value ROLE)" = "$new_role" ] || fail "quoted ROLE changed: $(conf_value ROLE)"
grep -qxF 'TITLE="1;2;3"' "$conf" || fail "colour line lost"
BACKUP_DIR=/tmp/backup5 bash /src/install.sh >/dev/null
has "$(/usr/local/bin/motd-banner)" BBBBBBBB
[ "$(grep -c '^ROLE=' "$conf")" = 1 ] || fail "duplicate ROLE lines"

# A host.conf that would not parse after rewriting is left alone
cp -p "$conf" /tmp/host.conf.good
printf 'ROLE="two\nlines"\n' >> "$conf"
before=$(checksum)
if err=$(BACKUP_DIR=/tmp/backup6 bash /src/install.sh 2>&1 >/dev/null); then fail "expected host.conf failure"; fi
has "$err" 'The new /etc/motd-banner/host.conf does not parse'
[ "$(checksum)" = "$before" ] || fail "files changed after an unparsable host.conf"
cp -p /tmp/host.conf.good "$conf"

# Broken marker pairs abort without touching bash.bashrc
cp -p "$rc" /tmp/bashrc.good
bad_markers() {
  local before err
  before=$(checksum)
  if err=$(BACKUP_DIR=/tmp/backup-err bash /src/install.sh 2>&1 >/dev/null); then fail "expected marker failure: $1"; fi
  has "$err" 'managed block markers'
  [ "$(checksum)" = "$before" ] || fail "files changed: $1"
  cp -p /tmp/bashrc.good "$rc"
}
echo "$start" >> "$rc"; bad_markers "extra start"
printf '%s\n' "$start" > "$rc"; bad_markers "start only"
printf '%s\n' "$end" "$start" > "$rc"; bad_markers "reversed"

# Restore from the rerun backup
echo broken > "$conf"
tar -xzf "$second" -C /
cmp -s "$conf" /tmp/host.conf.before || fail "restore did not bring back host.conf"

echo "PASS"
CONTAINER
