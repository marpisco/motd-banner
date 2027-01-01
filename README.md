<picture><source media="(max-width: 767px)" srcset=".github/banner-narrow.svg"><img src=".github/banner.svg" alt="motd-banner banner" width="100%"></picture>

# motd-banner

SSH login banner and Starship prompt for Linux servers, installed with one script.

[![CI](https://github.com/marpisco/motd-banner/actions/workflows/ci.yml/badge.svg)](https://github.com/marpisco/motd-banner/actions/workflows/ci.yml)
[![License: GPL-3.0](https://img.shields.io/github/license/marpisco/motd-banner)](LICENSE)
[![Release](https://img.shields.io/github/v/release/marpisco/motd-banner)](https://github.com/marpisco/motd-banner/releases)

## What it is

- A login banner with OS, kernel, IPs, Tailscale/NetBird address, uptime, load, memory, disk, pending apt
  updates and reboot state. An ANSI logo and custom colours are optional.
- A system-wide [Starship](https://starship.rs/) prompt, pinned to `v1.28.1` and checksum-verified.
- [SKILL.md](SKILL.md), so an AI agent can run the setup.

It supports Debian and Ubuntu only, with bash, on `x86_64` or `aarch64`. It must be installed as root.

The banner runs from `/etc/bash.bashrc`, not from `pam_motd`, because Tailscale SSH can skip PAM and then the
usual MOTD never shows.

## Quick start

```bash
git clone https://github.com/marpisco/motd-banner.git
cd motd-banner
sudo TENANT="Example" ROLE="Web server" bash install.sh
```

You need `git` for the clone, plus `curl`, `tar` and the usual system tools. The banner also needs `ip`
(`iproute2`) and `free` and `uptime` (`procps`), which minimal images may lack. The installer stops and names
the first missing command.

Log in again to see it. The icons need a [Nerd Font](https://www.nerdfonts.com/) in your terminal, not on
the server.

## Configuration

Installer variables:

| Variable | Default | Meaning |
|---|---|---|
| `TENANT` | existing value, else short hostname | Banner title |
| `ROLE` | existing value, else empty | Line under the title |
| `LOGO` | existing value, else empty | ANSI logo file |
| `LOGO_COLS` | existing value, else `0` | Logo width in columns. Required with `LOGO` |
| `BACKUP_DIR` | `/var/backups/motd-banner` | Where the pre-change backup goes. An existing directory must have mode `700` |

```bash
sudo LOGO=/path/to/logo.ans LOGO_COLS=24 bash install.sh
```

Settings are saved in `/etc/motd-banner/host.conf`. It is a shell file, so keep it writable by root only.
To change colours, add any of these to it as `R;G;B`, for example `TITLE="255;170;0"`:
`TITLE`, `ICON`, `OK`, `WARN`, `DANGER`, `MUTED`, `SUBTLE`, `HEADING`, `TEXT`.

The prompt is configured in `/etc/starship.toml`. Re-running the installer replaces that file.

`STARSHIP_CONFIG=/etc/starship.toml` is exported for every user, so it overrides `~/.config/starship.toml`.
To use your own config, set `STARSHIP_CONFIG` in `~/.bashrc`.

## How it works

`install.sh`:

1. Checks the system and your values before changing anything.
2. Backs up the existing files it will touch and prints the archive path. Old backups are not pruned.
3. Installs Starship, `/etc/starship.toml`, `/usr/local/bin/motd-banner` and `/etc/motd-banner/`.
4. Adds one managed block to `/etc/bash.bashrc`, between `# >>> starship (managed) >>>` and
   `# <<< starship (managed) <<<`.
5. Disables the regular `/etc/update-motd.d` scripts, removes symlinked ones (their targets are not changed)
   and empties `/etc/motd`.
6. Lists startup files that already mention `starship`, without editing them.

It is safe to run again: there is still one managed block, and your `host.conf` values and colours are kept.

The update count is cached for an hour in `/var/cache/motd-banner/updates`. A user who cannot write there
gets a cache in `~/.cache/motd-banner/updates` (or under `$XDG_CACHE_HOME`) once the system one is older than
that. It shows `unknown` when there is no cache and none can be filled.

## Verify

```bash
motd-banner
bash -n /etc/bash.bashrc
starship --version
```

Then open a new SSH session before you close the current one.

## Uninstall / restore

```bash
sudo ls -lt /var/backups/motd-banner
sudo tar -xzpf /var/backups/motd-banner/<archive> -C /
```

If you set a custom `BACKUP_DIR`, use that path instead.

The newest archive undoes the last run. The oldest one holds the state before the first install.

Extracting does not delete files that the install added. If they are not listed in the oldest archive
(`tar -tzf`), remove `/etc/motd-banner`, `/etc/starship.toml`, `/usr/local/bin/motd-banner` and
`/usr/local/bin/starship`. The cache in `/var/cache/motd-banner` can always be removed.

Restoring `/etc/bash.bashrc` also reverts later edits to it. To keep them, delete only the managed block.

## Development

```bash
shellcheck install.sh src/motd-banner tests/*.sh
bash tests/test-banner.sh
bash tests/test-install.sh             # needs Docker, ubuntu:24.04
bash tests/test-install.sh debian:12
```

## Security

See [SECURITY.md](SECURITY.md).

## License

GPL-3.0-only, see [LICENSE](LICENSE).
