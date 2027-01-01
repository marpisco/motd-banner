#!/bin/bash
# Installs the SSH login banner and the Starship prompt on Debian/Ubuntu. Run as root; safe to run again.
# Env: TENANT ROLE LOGO LOGO_COLS (only explicitly set ones override host.conf), BACKUP_DIR.
set -euo pipefail
umask 022

STARSHIP_VERSION=v1.28.1
SRC=$(cd "$(dirname "$0")" && pwd)/src
CONF_DIR=/etc/motd-banner
CONF=$CONF_DIR/host.conf
BASHRC=/etc/bash.bashrc
STARSHIP_BIN=/usr/local/bin/starship
CACHE=/var/cache/motd-banner/updates
BACKUP_DIR=${BACKUP_DIR:-/var/backups/motd-banner}
CONF_HEADER='# Login banner settings, written by motd-banner install.sh. Colour overrides (r;g;b) may be added.'
START='# >>> starship (managed) >>>'
END='# <<< starship (managed) <<<'

die() { echo "$1" >&2; exit 1; }

work=""; bashrc_tmp=""; conf_tmp=""
cleanup() { rm -rf ${work:+"$work"} ${bashrc_tmp:+"$bashrc_tmp"} ${conf_tmp:+"$conf_tmp"}; }
trap cleanup EXIT

# 1. Checks: nothing is changed until all of them pass
[ "$(id -u)" -eq 0 ] || die "Run as root."
command -v apt-get >/dev/null || die "Only Debian and Ubuntu are supported (apt-get not found)."
[ -f "$BASHRC" ] || die "$BASHRC not found."
for cmd in curl tar sha256sum sed awk install grep head tail mktemp readlink timeout hostname stat \
  ip free uptime df nproc cut paste uname find wc; do
  command -v "$cmd" >/dev/null || die "Required command not found: $cmd"
done
for f in "$SRC/motd-banner" "$SRC/starship.toml"; do
  [ -r "$f" ] || die "Source file not readable: $f"
done

# Value of a variable in the existing host.conf (empty when unset)
# Call it only in $(...): the sourced file and "set +eu" must stay in a subshell
conf_value() {
  set +eu
  local TENANT="" ROLE="" LOGO="" LOGO_COLS=""
  # shellcheck source=/dev/null
  . "$CONF" >/dev/null
  printf '%s' "${!1}"
}

old_tenant=""; old_role=""; old_logo=""; old_cols=""
if [ -e "$CONF" ]; then
  bash -n "$CONF" || die "Syntax error in $CONF"
  old_tenant=$(conf_value TENANT)
  old_role=$(conf_value ROLE)
  old_logo=$(conf_value LOGO)
  old_cols=$(conf_value LOGO_COLS)
fi

tenant=${TENANT-${old_tenant:-$(hostname -s)}}
role=${ROLE-$old_role}
logo=${LOGO-$old_logo}
cols=${LOGO_COLS-${old_cols:-0}}
# Removing the logo also removes its padding
if [ -n "${LOGO+x}" ] && [ -z "$logo" ] && [ -z "${LOGO_COLS+x}" ]; then cols=0; fi

logo_src=""
if [ -n "$logo" ]; then
  logo_src=$logo
  # A value kept from host.conf is relative to the config directory
  if [ -z "${LOGO+x}" ] && [[ $logo != /* ]]; then logo_src=$CONF_DIR/$logo; fi
  { [ -f "$logo_src" ] && [ -r "$logo_src" ]; } || die "LOGO file not readable: $logo_src"
  [[ $cols =~ ^0*[1-9][0-9]*$ ]] || die "LOGO_COLS must be a positive integer when LOGO is set"
else
  [[ $cols =~ ^[0-9]+$ ]] || die "LOGO_COLS must be a non-negative integer"
fi
cols=$((10#$cols))

# The managed block must be absent, or present exactly once with both markers in order
mapfile -t starts < <(grep -nxF "$START" "$BASHRC" | sed 's/:.*//')
mapfile -t ends < <(grep -nxF "$END" "$BASHRC" | sed 's/:.*//')
if ! { [ ${#starts[@]} -eq 0 ] && [ ${#ends[@]} -eq 0 ]; } &&
   ! { [ ${#starts[@]} -eq 1 ] && [ ${#ends[@]} -eq 1 ] && [ "${starts[0]}" -lt "${ends[0]}" ]; }; then
  die "Mismatched or incomplete managed block markers in $BASHRC; fix them by hand."
fi
bash -n "$BASHRC" || die "Syntax error in $BASHRC"

need_starship=""
version_output=$("$STARSHIP_BIN" --version 2>/dev/null || true)
read -r _ installed _ <<<"$version_output" || true
if [ "${installed:-}" != "${STARSHIP_VERSION#v}" ]; then
  need_starship=1
  case "$(uname -m)" in
    x86_64) arch=x86_64 sha=e37c84a07c3ed34da273934c2474380ddac1f1c67a6593051e8a938b04e3e168 ;;
    aarch64) arch=aarch64 sha=d75976c3c9dc52da148657e7615ac04f7aa93ae0c87e5c67cd938e252812bdb4 ;;
    *) die "Unsupported architecture: $(uname -m)" ;;
  esac
fi
# chmod 700 on a shared directory such as /tmp would break the system
if [ -k "$BACKUP_DIR" ]; then die "BACKUP_DIR must not be a shared directory: $BACKUP_DIR"; fi
# Nor may an existing directory such as /etc have its mode changed (2700: setgid inherited from the parent)
if [ -e "$BACKUP_DIR" ]; then
  case "$(stat -L -c %a "$BACKUP_DIR")" in
    700 | 2700) ;;
    *) die "BACKUP_DIR exists and its mode is not 700: $BACKUP_DIR" ;;
  esac
fi

# 2. Download Starship first, so a network failure leaves the system unchanged
work=$(mktemp -d)
if [ -n "$need_starship" ]; then
  curl -fsSL --connect-timeout 15 --retry 2 -o "$work/starship.tgz" \
    "https://github.com/starship/starship/releases/download/$STARSHIP_VERSION/starship-$arch-unknown-linux-musl.tar.gz"
  echo "$sha  $work/starship.tgz" | sha256sum -c --quiet || die "Starship checksum mismatch."
  tar -xzf "$work/starship.tgz" -C "$work" starship
fi

# 3. Backup of everything that will be touched
paths=()
for p in "$BASHRC" /etc/motd /etc/update-motd.d "$CONF_DIR" /etc/starship.toml /usr/local/bin/motd-banner "$STARSHIP_BIN"; do
  if [ -e "$p" ] || [ -L "$p" ]; then paths+=("${p#/}"); fi
done
# Edits, truncation and chmod follow symlinks, so keep the targets of linked files too
for f in "$BASHRC" /etc/motd; do
  if [ -L "$f" ] && [ -f "$f" ]; then target=$(readlink -f "$f"); paths+=("${target#/}"); fi
done
mkdir -p "$BACKUP_DIR"
chmod 700 "$BACKUP_DIR"
archive=$(mktemp "$BACKUP_DIR/motd-banner-$(date -u +%Y%m%dT%H%M%SZ)-XXXXXX.tar.gz")
chmod 600 "$archive"
if ! tar -czf "$archive" -C / "${paths[@]}"; then
  rm -f "$archive"
  die "Backup failed; nothing was changed."
fi
echo "Backup: $archive"

# 4. Starship binary and shared config
if [ -n "$need_starship" ]; then
  install -D -m 755 -o root -g root "$work/starship" "$STARSHIP_BIN"
fi
install -m 644 -o root -g root "$SRC/starship.toml" /etc/starship.toml

# 5. Managed block in bash.bashrc, built on a copy and moved into place
cat > "$work/block" <<'EOF'
# >>> starship (managed) >>>
# Login banner + Starship prompt for every user. Do not add starship to ~/.bashrc.
# The banner runs here, not from PAM's motd, because Tailscale SSH starts the shell without PAM.
# Shown once per SSH or console login: not in nested shells, `su -` or scripts.
if [ -n "${PS1:-}" ] && [ -z "${MOTD_BANNER_SHOWN:-}" ] && [ -x /usr/local/bin/motd-banner ] \
   && { [ -n "${SSH_CONNECTION:-}" ] || case "$(tty 2>/dev/null)" in /dev/tty[0-9]*) true ;; *) false ;; esac; }; then
  export MOTD_BANNER_SHOWN=1
  /usr/local/bin/motd-banner
fi
if [ -n "${PS1:-}" ] && [ -x /usr/local/bin/starship ] && [ "${TERM:-dumb}" != "dumb" ]; then
  export STARSHIP_CONFIG=/etc/starship.toml
  eval "$(/usr/local/bin/starship init bash)"
fi
# <<< starship (managed) <<<
EOF
bashrc_real=$(readlink -f "$BASHRC")
bashrc_tmp=$(mktemp "$bashrc_real.XXXXXX")
cp -p "$bashrc_real" "$bashrc_tmp"  # keeps owner and mode
{
  if [ ${#starts[@]} -eq 1 ]; then
    head -n $((starts[0] - 1)) "$bashrc_real"
    cat "$work/block"
    tail -n +$((ends[0] + 1)) "$bashrc_real"
  else
    cat "$bashrc_real"
    if [ -n "$(tail -c 1 "$bashrc_real")" ]; then echo; fi
    cat "$work/block"
  fi
} > "$bashrc_tmp"
bash -n "$bashrc_tmp" || die "The new $BASHRC does not parse; it was left unchanged."
mv -f "$bashrc_tmp" "$bashrc_real"

# 6. Banner, logo and host.conf
install -D -m 755 -o root -g root "$SRC/motd-banner" /usr/local/bin/motd-banner
install -d -m 755 "$CONF_DIR"
if [ -n "$logo_src" ]; then
  if [ ! "$logo_src" -ef "$CONF_DIR/logo.ans" ]; then install -m 644 "$logo_src" "$CONF_DIR/logo.ans"; fi
  logo=logo.ans
fi
conf_tmp=$(mktemp "$CONF.XXXXXX")
{
  echo "$CONF_HEADER"
  # Keep everything else (colour overrides, comments) from the previous file
  if [ -e "$CONF" ]; then
    awk -v header="$CONF_HEADER" '$0 != header && !/^(TENANT|ROLE|LOGO|LOGO_COLS)=/' "$CONF"
  fi
  printf 'TENANT=%q\n' "$tenant"
  printf 'ROLE=%q\n' "$role"
  # Quoted by hand: the stored name is always logo.ans or empty
  printf 'LOGO="%s"\n' "$logo"
  printf 'LOGO_COLS=%d\n' "$cols"
} > "$conf_tmp"
bash -n "$conf_tmp" || die "The new $CONF does not parse; it was left unchanged."
chmod 644 "$conf_tmp"
mv -f "$conf_tmp" "$CONF"

# 7. Report (never edit) startup files that load Starship themselves
dotfiles=()
for f in /root/.{bashrc,bash_profile,bash_login,profile} /home/*/.{bashrc,bash_profile,bash_login,profile}; do
  if [ -f "$f" ] && grep -q starship "$f"; then dotfiles+=("$f"); fi
done

# 8. The default motd scripts and /etc/motd would print under the banner on OpenSSH logins
# Links are removed, not followed: chmod would change a target outside the directory
for f in /etc/update-motd.d/*; do
  if [ -L "$f" ]; then rm -f "$f"
  elif [ -f "$f" ] && [ -x "$f" ]; then chmod -x "$f"
  fi
done
if [ -s /etc/motd ]; then : > /etc/motd; fi

# 9. Count pending updates now (best effort): non-root logins cannot write the cache
install -d -m 755 "${CACHE%/*}"
if simulation=$(LC_ALL=C timeout 20 apt-get -s -o Debug::NoLocking=1 dist-upgrade 2>/dev/null); then
  printf '%s\n' "$simulation" | sed -n '/^Inst /p' > "$CACHE.tmp"
  chmod 644 "$CACHE.tmp"
  mv -f "$CACHE.tmp" "$CACHE"
fi

echo "motd-banner installed: TENANT=$tenant, starship ${STARSHIP_VERSION#v}, backup $archive"
if [ ${#dotfiles[@]} -gt 0 ]; then
  echo "These files mention starship and were not edited (remove those lines to avoid loading it twice): ${dotfiles[*]}"
fi
