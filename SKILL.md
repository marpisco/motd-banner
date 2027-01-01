---
name: motd-banner
description: Set up an SSH login banner and Starship prompt on a Debian or Ubuntu Linux server. Use when asked to add or update a login banner, MOTD or Starship prompt on a Debian/Ubuntu host, including one reached through Tailscale SSH.
---

# motd-banner

`install.sh` does all the work. Run it on the target server; do not copy its steps by hand.

It changes system files: `/etc/bash.bashrc`, `/etc/motd`, `/etc/update-motd.d`, `/etc/motd-banner`,
`/etc/starship.toml` and `/usr/local/bin`. Get the user's approval for the target host before running it.

## Prerequisites

- Debian or Ubuntu, with bash as the login shell.
- Root, directly or through `sudo`.
- `git` to clone, and `curl`, `tar`, `sha256sum`, `sed`, `awk` and `install`.
- `ip` (`iproute2`), `free` and `uptime` (`procps`), which minimal images may lack.
- Internet access to GitHub (repository and Starship download).
- `x86_64` or `aarch64`.
- A [Nerd Font](https://www.nerdfonts.com/) in the terminal that connects to the server.

## Install

```bash
git clone https://github.com/marpisco/motd-banner.git
cd motd-banner
sudo bash install.sh
```

Every variable is optional. Put them after `sudo`:

```bash
sudo TENANT="Example" ROLE="Web server" bash install.sh
sudo LOGO=/path/to/logo.ans LOGO_COLS=24 bash install.sh
sudo BACKUP_DIR=/root/backups bash install.sh
```

| Variable | Default | Meaning |
|---|---|---|
| `TENANT` | existing value, else short hostname | Banner title |
| `ROLE` | existing value, else empty | Line under the title |
| `LOGO` | existing value, else empty | ANSI logo file |
| `LOGO_COLS` | existing value, else `0` | Logo width in columns. Required with `LOGO` |
| `BACKUP_DIR` | `/var/backups/motd-banner` | Where the pre-change backup goes. An existing directory must have mode `700` |

The installer prints the backup path, disables the regular `/etc/update-motd.d` scripts and removes symlinked
ones (their targets are not changed). It exports `STARSHIP_CONFIG=/etc/starship.toml` for every user.

On a re-run, only the variables you set replace the values in `/etc/motd-banner/host.conf`.
Ask the user for `TENANT` and `ROLE` if they did not give them; do not invent them.

The installer lists user and root startup files that already mention `starship`. It does not edit them.
Report that list to the user.

## Verify

```bash
motd-banner
bash -n /etc/bash.bashrc
starship --version
```

Then open a new SSH session and check that the banner shows once and the prompt is Starship. Keep the current
session open until this works.

## Restore from backup

Each run writes an archive of the files it is about to change to `BACKUP_DIR`. Old archives are not pruned.

```bash
sudo ls -lt /var/backups/motd-banner
sudo tar -tzf /var/backups/motd-banner/<archive>
sudo tar -xzpf /var/backups/motd-banner/<archive> -C /
```

- The newest archive undoes the last run. The oldest one holds the state before the first install.
- Extracting does not delete files that the install added. If an item is not listed in the oldest archive,
  remove it to uninstall: `/etc/motd-banner`, `/etc/starship.toml`, `/usr/local/bin/motd-banner`,
  `/usr/local/bin/starship`. The cache in `/var/cache/motd-banner` can always be removed.
- Restoring `/etc/bash.bashrc` also reverts later edits to it. To keep them, delete only the lines from
  `# >>> starship (managed) >>>` to `# <<< starship (managed) <<<` instead.
- Run `bash -n /etc/bash.bashrc` afterwards.
