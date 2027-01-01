# Contributing

Thanks for helping. Issues and pull requests are welcome.

## Setup
1. Install `bash`, [ShellCheck](https://www.shellcheck.net/) and Docker.
2. Clone the repository. There is nothing to build.

Do not run `install.sh` on your own machine to test a change; the tests use a temp directory and a container.

## Checks
CI runs these on every pull request and on pushes to `main`; all must pass:

```bash
shellcheck install.sh src/motd-banner tests/*.sh
bash tests/test-banner.sh
bash tests/test-install.sh
```

## Commits
[Conventional Commits](https://www.conventionalcommits.org/): `type(scope): short message`, with a body that says
what changed and why.

## Pull requests
Keep them focused, describe how you tested, and link the issue they close.

## Reporting
Bugs and ideas: [Issues](https://github.com/marpisco/motd-banner/issues). Security problems: see
[SECURITY.md](SECURITY.md), never a public issue.
