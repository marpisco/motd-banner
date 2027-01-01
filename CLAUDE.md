AGENTS.md is a symlink to this file. Edit CLAUDE.md only.

# motd-banner

An SSH login banner and Starship prompt installer for Debian and Ubuntu.

## Layout

- `install.sh`: root installer. Reads the files in `src/` from the same clone.
- `src/motd-banner`, `src/starship.toml`: the installed files.
- `SKILL.md`: thin agent wrapper around the installer.

## Commands

- `shellcheck install.sh src/motd-banner tests/*.sh`
- `bash tests/test-banner.sh` (no root, writes only to a temp directory)
- `bash tests/test-install.sh` (runs the installer in a Docker container)

## Rules

- Debian and Ubuntu only. No Python dependency.
- Never run `install.sh` against the real system to test a change; use the tests.
- The banner runs from `/etc/bash.bashrc` because Tailscale SSH can skip PAM.
- Keep exactly one managed block, between `# >>> starship (managed) >>>` and `# <<< starship (managed) <<<`.
- A re-run keeps existing `host.conf` values and colour overrides.
- Check everything before changing `/etc`, and back up what is changed. Extend the test when a new file is touched.
- Never edit user dotfiles.
- A new Starship version needs new checksums for both architectures.
- The README and `SKILL.md` describe the installer. Update them when its behaviour changes.
- Conventional Commits. No personal, machine or private infrastructure details in the repo.
