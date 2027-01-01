# motd-banner design

## Intent and why

Give AI agents (and people) a public, reusable package that installs an SSH login banner and Starship
prompt on Debian/Ubuntu Linux machines. The source kit lives in private sysadmin repositories and is
tied to internal tenants: logos, tenant palettes, hardcoded home-directory paths, and private comments.
This repository extracts the generic parts, removes everything internal, and wraps them in an installer
plus an agent skill.

## Goals

- One public GitHub repository, `marpisco/motd-banner`, containing the installer, the banner script,
  the Starship config, and an agent skill.
- Installer works on a fresh Debian/Ubuntu host with one command.
- Banner shows OS, kernel, IPs, VPN interface, uptime, load, memory, disk, pending apt updates and
  reboot state, with an optional ANSI logo and optional colours.
- Starship is installed pinned and checksum-verified, with a system-wide config and prompt.
- Safe to re-run; backs up everything it touches.
- Repo follows the standard marpisco open-source layout (banner, badges, CI, security, contributing,
  license).

## Non-goals

- No tenant names, logos, palettes or private infrastructure details.
- No support for non-root installs, non-bash shells, or non-Debian/Ubuntu distributions.
- No configuration UI; environment variables and `host.conf` are enough.
- No packaged distribution (apt, brew, Nix).

## Constraints

- Must work when Tailscale SSH skips PAM: the banner runs from `/etc/bash.bashrc`, not `pam_motd`.
- One managed block in `/etc/bash.bashrc`, between `# >>> starship (managed) >>>` and
  `# <<< starship (managed) <<<`.
- Never put Starship in `~/.bashrc`; report existing dotfile references instead of editing them.
- Starship version pinned (`v1.28.1`) with SHA-256 checksums for `x86_64` and `aarch64`.
- License GPL-3.0-only, matching other marpisco repositories.
- No secrets, personal names, or private machine details anywhere in the repository or its history.
- Banner SVGs are rendered and reviewed before being committed.

## Approaches considered

1. **Agent skill only** (`SKILL.md` plus scripts): works for agents, less obvious for people.
2. **Installer script only** (`install.sh` plus README): works for people and agents reading the README,
   but agents have to discover the steps themselves.
3. **Both on one repository** (chosen): `install.sh` is the single source of behaviour; `SKILL.md` is a
   thin wrapper telling agents when and how to call it. Best fit for the request.

## Design

### Repository layout

```
install.sh                root installer; reads src/ files next to it
src/motd-banner           login banner script installed to /usr/local/bin/motd-banner
src/starship.toml         Starship config installed to /etc/starship.toml
tests/test-banner.sh      smoke test for the banner using a temp MOTD_BANNER_DIR
tests/test-install.sh     container test for the installer (Docker)
SKILL.md                  agent skill wrapping the installer
README.md                 purpose, quick start, configuration, how it works, development
CLAUDE.md                 canonical agent notes (AGENTS.md is a symlink)
CONTRIBUTING.md, SECURITY.md, LICENSE
.github/                  banner SVGs, CI, dependabot, issue/PR templates, CODEOWNERS
.gitattributes, .gitignore
docs/superpowers/         this spec and the implementation plan
```

### Installer (`install.sh`)

Environment variables:

| Variable | Default | Meaning |
|---|---|---|
| `TENANT` | existing value or `hostname -s` | Title shown in the banner |
| `ROLE` | existing value or empty | One-line description under the title |
| `LOGO` | existing value or empty | Optional path to an ANSI logo file |
| `LOGO_COLS` | existing value or `0` | Logo width in columns; required when `LOGO` is set |
| `BACKUP_DIR` | `/var/backups/motd-banner` | Where the pre-change backup tarball goes |

On a re-run, only variables explicitly set in the environment override the existing `host.conf` values;
colour overrides in `host.conf` are preserved.

Behaviour:

1. Requires root and Debian/Ubuntu (`apt-get`); checks `/etc/bash.bashrc` and required commands
   (`curl`, `tar`, `sha256sum`, `sed`, `awk`, `install` and the tools the banner runs, such as `ip`,
   `free` and `uptime`) before changing anything.
2. Validates `LOGO` is readable and `LOGO_COLS` is a positive integer when `LOGO` is set; validates
   `LOGO_COLS` is numeric even without a logo.
3. Builds an explicit list of existing files it will touch (`/etc/bash.bashrc`, `/etc/motd`,
   `/etc/update-motd.d`, `/etc/motd-banner`, `/etc/starship.toml`, `/usr/local/bin/motd-banner`,
   `/usr/local/bin/starship`) and tars them to `$BACKUP_DIR` (directory `0700`, archive `0600`),
   aborting if tar fails.
4. Downloads pinned Starship to `/usr/local/bin/starship` if the installed version differs; verifies
   SHA-256 for the current architecture; rejects unsupported architectures.
5. Installs `/etc/starship.toml` from `src/starship.toml`.
6. Updates `/etc/bash.bashrc` atomically: requires zero or one complete managed-block marker pair, builds
   a temp copy, rejects mismatched markers, appends or replaces the block, runs `bash -n` on the temp
   file, then replaces the real file keeping owner and mode. No Python dependency.
7. Installs `/usr/local/bin/motd-banner`, `/etc/motd-banner/host.conf`, and the logo as
   `/etc/motd-banner/logo.ans` when provided. Existing `host.conf` values are preserved unless
   overridden; colour lines are kept.
8. Reports user/root startup files that mention `starship` without modifying them.
9. Disables other `/etc/update-motd.d` scripts (symlinks are removed, their targets left alone) and
   empties `/etc/motd`.
10. Prefills the pending-updates cache so non-root logins see a real count, then prints a summary.

### Banner (`src/motd-banner`)

- Sources `/etc/motd-banner/host.conf` (overridable with `MOTD_BANNER_DIR` for tests).
- Neutral default palette built into the script; any `TITLE`/`ICON`/`OK`/`WARN`/`DANGER`/`MUTED`/
  `SUBTLE`/`HEADING`/`TEXT` variables in `host.conf` override it.
- Drops Proxmox-specific detection and tenant wording from the original script.
- Uses `LC_ALL=C` for system commands whose output is parsed.
- Apt pending-update counting is cached for an hour in `/var/cache/motd-banner/updates`. A user who
  cannot write that directory reads it while it is fresh, then falls back to a per-user cache
  (`${XDG_CACHE_HOME:-$HOME/.cache}/motd-banner/updates`). `apt-get` never runs unless the chosen cache
  directory is writable. Shows `unknown` when no cache exists and none can be filled; refresh failures
  never write an empty success cache. A stale cache is refreshed in the background.
- Optional logo is centred against the info column and padded to `LOGO_COLS`.

### Starship config (`src/starship.toml`)

- Same prompt layout as the source kit, single `default` palette with neutral colours distinct from the
  source tenant palettes, no tenant palettes.

### Agent skill (`SKILL.md`)

- Front matter with `name` and `description`.
- Tells an agent when to use it, how to clone and run the installer with each variable, how to verify
  (`motd-banner`, `bash -n /etc/bash.bashrc`, `starship --version`, fresh SSH login), and how to restore
  from the backup.

### Repository setup

- Clean internal/personal references from docs and git history before the first push; run a manual
  internal-term search (term list kept outside the repo) plus gitleaks over history and working tree.
- Create private GitHub repo `marpisco/motd-banner`, push `main`, wait for CI green.
- Render both banner SVGs and get owner review before committing them.
- Make public (owner approval), then apply security settings: private vulnerability reporting,
  vulnerability alerts, automated security fixes, non-fast-forward/deletion ruleset, labels
  (`security`, `deploy`), description, topics, issues on, wiki off, delete branch on merge.
- Tag `v1.0.0`, release, verify CI green on `main` and settings active.

## What is left to the builder

- Exact wording of README, SKILL.md, and repo boilerplate.
- Shell-level implementation details (function layout, shellcheck compliance).
- Writing the smoke tests and CI workflow.
