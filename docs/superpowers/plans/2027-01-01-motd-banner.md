# motd-banner Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build and publish `marpisco/motd-banner`: a generic Debian/Ubuntu SSH login banner + Starship prompt installer with an agent skill.

**Architecture:** A root-run `install.sh` reads `src/motd-banner` and `src/starship.toml` from the same clone and installs them system-wide. `SKILL.md` is a thin agent wrapper around the installer. Repo boilerplate follows the standard marpisco layout.

**Tech Stack:** Bash, Starship v1.28.1, GitHub Actions, Docker (installer test).

**Spec:** `docs/superpowers/specs/2027-01-01-motd-banner-design.md`

## Global Constraints

- No tenant names, logos, palettes, personal names, machine paths or private infrastructure details in any file or commit.
- Debian/Ubuntu only; installer requires root, `apt-get`, `/etc/bash.bashrc`, `curl`, `tar`, `sha256sum`, `sed`, `awk`, `install`. No Python dependency.
- Managed block markers: `# >>> starship (managed) >>>` and `# <<< starship (managed) <<<`.
- Starship `v1.28.1`; SHA-256 `e37c84a07c3ed34da273934c2474380ddac1f1c67a6593051e8a938b04e3e168` (x86_64) and `d75976c3c9dc52da148657e7615ac04f7aa93ae0c87e5c67cd938e252812bdb4` (aarch64).
- License GPL-3.0-only.
- README starts with the `<picture>` banner line, before `# motd-banner`.
- Banner SVGs are rendered and reviewed by the owner before being committed.
- Conventional Commits; every commit has a body and ends with the provider-appropriate trailer, e.g. `Co-authored-by: Claude Sonnet 5.6 <noreply@anthropic.com>` or `Co-authored-by: OpenCode <deepseek-v4.1-flash-1214> <noreply@opencode.ai>`.

## Review Focus

- Re-running `install.sh` must leave exactly one managed block, preserve existing `host.conf` values and colour overrides, and keep working.
- `LOGO` set without `LOGO_COLS`, `LOGO_COLS` non-numeric, or an unreadable logo must fail with a clear exact error before modifying `/etc`.
- Values with spaces or quotes in `TENANT`/`ROLE` must survive into `host.conf` and the banner.
- A banner run outside `/etc/motd-banner` (tests, custom dir) must not read the real host config.
- A mismatched or incomplete managed-block marker pair must abort without changing `/etc/bash.bashrc`; no Python is needed.
- A missing pending-updates cache that cannot be filled must show `unknown`, not `up to date`.

---

### Task 1: Banner script, Starship config and smoke test

**Files:**
- Create: `src/motd-banner`
- Create: `src/starship.toml`
- Create: `tests/test-banner.sh`

**Interfaces:**
- Produces: `src/motd-banner` reads `$MOTD_BANNER_DIR/host.conf` (default `/etc/motd-banner`) and `$MOTD_BANNER_DIR/$LOGO`; colour variables from `host.conf` override built-in defaults.
- Produces: `src/starship.toml` with `palette = "default"` and `[palettes.default]` (`accent #8ecae6`, `danger #ef6461`, `warn #e4b363`, `stack #b8c0ff`, `subtle #9ca3af`, `muted #6b7280`, `heading #f3f4f6`).

- [ ] **Step 1: Write the failing smoke test**

`tests/test-banner.sh` (`set -euo pipefail`, temp dir + trap): writes `host.conf` with `TENANT="Test Tenant"`, `ROLE="Test role"`, 3-line `logo.ans` each exactly 8 columns wide, `LOGO="logo.ans"`, `LOGO_COLS=8`; runs `src/motd-banner` with `MOTD_BANNER_DIR=$tmp`; asserts output contains `Test Tenant`, `Test role`, `logo line 1`, `os`, `kernel`, `memory`, `disk /`, `reboot`, and that a logo line is followed by `   ` padding; checks Nerd Font codepoints still exist in `src/motd-banner` (e.g. `grep -q $'\uf31b' src/motd-banner`). Runs again with a no-logo `host.conf` (`TENANT="Plain"`) and asserts success. Writes a quoted/spaced `ROLE` using `printf '%q'` and asserts sourcing it yields the original string. Asserts a missing cache with unwritable cache path prints `unknown`.

- [ ] **Step 2: Run test to verify it fails**

Run: `bash tests/test-banner.sh`
Expected: FAIL, `src/motd-banner` missing.

- [ ] **Step 3: Adapt the banner and Starship config**

Port the source kit's `motd-banner` to `src/motd-banner` with generic comments/defaults: drop Proxmox detection and tenant wording; keep OS/kernel/IPs/tailscale0+wt0/uptime/load/memory/disk/apt updates/reboot and logo centring. Use `LC_ALL=C` when parsing command output (e.g. `free`). Default palette: `TITLE`/`ICON` `142;202;230`, `OK` `74;222;128`, `WARN` `228;179;99`, `DANGER` `239;100;97`, `MUTED` `107;114;128`, `SUBTLE` `156;163;175`, `HEADING` `243;244;246`, `TEXT` `209;213;219`. Pending-updates: write success cache only when `apt-get` succeeds (empty file means up to date); if cache missing and refresh fails/unwritable, print `${MUTED}unknown${r}`. Shellcheck-clean (no SC2015/SC1091 noise). Port `starship.toml` with the single `default` palette above and no tenant palettes.

- [ ] **Step 4: Run test to verify it passes**

Run: `bash tests/test-banner.sh` and `bash -n src/motd-banner`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add src/motd-banner src/starship.toml tests/test-banner.sh
git commit -m "feat(banner): add generic login banner and Starship config" -m "Generic Debian/Ubuntu banner script with neutral palette, cached apt update count with unknown fallback, optional ANSI logo, and Starship config. Tests cover output, logo alignment, quoted host.conf values and missing cache." -m "Co-authored-by: Claude Sonnet 5.6 <noreply@anthropic.com>"
```

---

### Task 2: Installer and container test

**Files:**
- Create: `install.sh`
- Create: `tests/test-install.sh`

**Interfaces:**
- Consumes: `src/motd-banner`, `src/starship.toml` from `$(dirname "$0")/src`.
- Produces: env vars `TENANT` (existing `host.conf` value, else `hostname -s`), `ROLE` (existing, else empty), `LOGO` (existing, else empty), `LOGO_COLS` (existing, else 0), `BACKUP_DIR` (default `/var/backups/motd-banner`). Only explicitly set env vars override existing `host.conf`.
- Installs `/usr/local/bin/motd-banner`, `/etc/motd-banner/host.conf`, `/etc/motd-banner/logo.ans`, `/etc/starship.toml`, `/usr/local/bin/starship`, managed block in `/etc/bash.bashrc`.

- [ ] **Step 1: Write the container test**

`tests/test-install.sh` (executable): `docker run --rm -v "$repo:/src:ro" ubuntu:24.04 bash -c '...'` with `set -euo pipefail` and without installing `python3`. The script:
1. Installs `curl ca-certificates tar iproute2 procps` (no python3) and runs `TENANT='CI "Test"' ROLE='Test runner' BACKUP_DIR=/tmp/backup bash /src/install.sh`.
2. Captures `/usr/local/bin/motd-banner` output before grepping (avoid `grep -q` SIGPIPE), asserts it contains `CI "Test"`, `Test runner`.
3. Sources `/etc/motd-banner/host.conf` and asserts `$TENANT` and `$ROLE` match exactly; checks `bash -n /etc/bash.bashrc`; `starship --version` contains `1.28.1`; exactly one managed block; backup dir mode `700`, archive mode `600`, archive lists `/etc/bash.bashrc` and `/etc/motd-banner/host.conf`.
4. Appends a custom colour line to `host.conf`, reruns installer with no env vars, asserts block count still 1, `TENANT`/`ROLE` preserved, custom colour line preserved.
5. Creates a 3-line 8-column logo, runs with `LOGO=/tmp/logo.ans LOGO_COLS=8`, asserts banner prints logo and `host.conf` has `LOGO="logo.ans"`.
6. Error cases: `LOGO=/nonexistent` and `LOGO=/tmp/logo.ans` (without `LOGO_COLS`) and `LOGO_COLS=abc` each exit non-zero with the exact error message; `sha256sum /etc/bash.bashrc` unchanged after each.
7. Writes an incomplete start marker into `/etc/bash.bashrc`, runs installer, asserts non-zero exit and unchanged file.
8. Restores from the backup tarball into `/` and checks `host.conf` is back to its earlier form.

- [ ] **Step 2: Run test to verify it fails**

Run: `bash tests/test-install.sh`
Expected: FAIL, `install.sh` missing.

- [ ] **Step 3: Write `install.sh`**

Root + `apt-get` + `/etc/bash.bashrc` + required-command checks. Read existing `host.conf` in a subshell; merge explicit env overrides with existing values; validate `LOGO` readable and `LOGO_COLS` positive integer (and numeric when no logo) before any changes. Build a path list of existing files/dirs among `/etc/bash.bashrc /etc/motd /etc/update-motd.d /etc/motd-banner /etc/starship.toml /usr/local/bin/motd-banner /usr/local/bin/starship`; create `BACKUP_DIR` mode `700`; `tar -czf` archive (umask 077 / chmod 600), abort if tar fails. Pinned Starship download with checksum cases. Install `starship.toml`. Managed block update via temp copy of `/etc/bash.bashrc`: count start/end markers; fail if not 0/0 or 1/1 in order; append block for 0/0 or replace block via sed range for 1/1; `bash -n` temp; preserve owner/mode; atomic `mv`. Install banner, logo, `host.conf` (preserving custom colour lines and replacing only managed keys with `printf '%q'` values). Report dotfiles mentioning `starship` without editing them. Disable update-motd.d scripts, empty `/etc/motd`. Prefill `/var/cache/motd-banner/updates` via same apt simulation (best effort, root writable) and print summary.

- [ ] **Step 4: Run syntax and container test to verify it passes**

Run: `bash -n install.sh && bash tests/test-install.sh`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add install.sh tests/test-install.sh
git commit -m "feat(install): add root installer with pinned Starship" -m "Debian/Ubuntu installer with explicit backups, atomic managed bashrc updates, preserved host.conf overrides on re-run, pinned checksum-verified Starship, update cache prefill and container tests for rerun/error/restore paths." -m "Co-authored-by: Claude Sonnet 5.6 <noreply@anthropic.com>"
```

---

### Task 3: Agent skill, README and repo boilerplate

**Files:**
- Create: `SKILL.md`, `README.md`, `CLAUDE.md`, `AGENTS.md` (symlink to `CLAUDE.md`), `CONTRIBUTING.md`, `SECURITY.md`, `LICENSE`, `.gitattributes`, `.gitignore`
- Create: `.github/CODEOWNERS`, `.github/PULL_REQUEST_TEMPLATE.md`, `.github/ISSUE_TEMPLATE/{bug_report.yml,feature_request.yml,config.yml}`, `.github/dependabot.yml`, `.github/workflows/ci.yml`
- Draft only (uncommitted): `.github/banner.svg`, `.github/banner-narrow.svg`

**Interfaces:**
- Consumes: Task 1 and 2 files.

- [ ] **Step 1: Write SKILL.md**

YAML front matter `name: motd-banner`, description covering when to use (set up SSH login banner + Starship on Debian/Ubuntu Linux). Body: prerequisites (root, Debian/Ubuntu, internet, Nerd Font in terminal), clone + install commands for all env vars, verification commands, restore-from-backup instructions.

- [ ] **Step 2: Write README and docs**

README: banner `<picture>` line, `# motd-banner`, description, CI/license/release badges, What it is (Debian/Ubuntu scope, Tailscale SSH/PAM note), Quick start, Configuration table, How it works, Verify, Uninstall/restore, Development (`bash tests/test-banner.sh`, `bash tests/test-install.sh`), Security, License. CLAUDE.md states AGENTS.md is a symlink and lists commands/rules. CONTRIBUTING/SECURITY adapted to shell repo. Add GPL-3.0 LICENSE text (copy from another local marpisco repo; no path in committed docs).

- [ ] **Step 3: Write repo metadata and CI**

CI workflow: checkout v7, shellcheck `install.sh src/motd-banner tests/*.sh` (install shellcheck via apt in CI or run in a shellcheck container if apt package works on runner), run `bash tests/test-banner.sh`, run `bash tests/test-install.sh`. Dependabot for github-actions. Issue templates, PR template, CODEOWNERS `* @marpisco`, `.gitattributes` (`* text=auto eol=lf`), `.gitignore` (`.env*`, `*.tmp`, `.superpowers/`).

- [ ] **Step 4: Draft banner SVGs outside the commit**

Create `.github/banner.svg` and `.github/banner-narrow.svg` from the standard template (title `motd-banner`, tagline `SSH login banner and Starship prompt for Linux servers`, `aria-label="motd-banner: SSH login banner and Starship prompt for Linux servers"`), render both to PNG for owner review, but do NOT commit them yet. Commit only non-SVG files.

- [ ] **Step 5: Verify files and commit**

Run: `bash tests/test-banner.sh && bash -n install.sh src/motd-banner tests/*.sh && test -L AGENTS.md`
Expected: PASS. Commit non-SVG files.

---

### Task 4: GitHub repository setup and release

**Files:** none.

- [ ] **Step 1: Final pre-push hygiene**

Search docs/history for internal terms (term list outside repo), confirm no personal paths; run gitleaks over history and working tree (via Docker image if gitleaks is not installed). Fix/rewrite history before any push if leaks found.

- [ ] **Step 2: Create private repo and push**

`gh repo create marpisco/motd-banner --private --description "Generic SSH login banner and Starship prompt installer for Debian/Ubuntu servers" --source . --remote origin --push`

- [ ] **Step 3: Repo settings and CI**

`gh repo edit marpisco/motd-banner --add-topic linux --add-topic ssh --add-topic starship --add-topic motd --add-topic shell --delete-branch-on-merge --enable-issues --enable-wiki=false`. Wait for CI green on `main` (fix and repush if not).

- [ ] **Step 4: Owner approval then public**

Show rendered banner SVGs (already reviewed before commit) and confirm public visibility with owner; after approval run `gh repo edit marpisco/motd-banner --visibility public --accept-visibility-change-consequences`.

- [ ] **Step 5: Security settings, labels, ruleset**

After public: enable `private-vulnerability-reporting`, `vulnerability-alerts`, `automated-security-fixes`; add missing labels `security`, `deploy`; create ruleset on main with `non_fast_forward` and `deletion` rules. Verify with `gh api`.

- [ ] **Step 6: Tag release and verify**

Tag `v1.0.0`, `gh release create v1.0.0 --generate-notes`, verify CI green and badges/settings via `gh run list` and `gh api repos/marpisco/motd-banner --jq .security_and_analysis`.
