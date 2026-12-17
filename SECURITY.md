# Security Policy

## Supported Versions

Only the latest release on `main` receives security fixes. `git wtr` is a Bash CLI that wraps `git worktree`; there are no long-term support branches.

## Reporting a Vulnerability

**Please do not open a public issue for security vulnerabilities.**

Report privately via GitHub: open a [security advisory](https://github.com/neopilot-ai/wtr/security/advisories/new) on this repository, or contact a maintainer listed in [`.github/CODEOWNERS`](.github/CODEOWNERS) directly.

Include:

- A description of the vulnerability and its impact
- Steps to reproduce or a proof of concept
- Affected versions, if known

You can expect an acknowledgement within a few days. If the report is accepted, we will coordinate a fix and disclosure with you before publishing details.

## Scope Notes

- `wtr` executes user-configured commands (hooks, adapters, `WTR_*_CMD` overrides). Commands you configure yourself are trusted by definition — issues must involve a repository or third party gaining execution without your consent (e.g. untrusted `.wtrconfig` content bypassing the `git wtr trust` approval flow).
- The `.wtrconfig` trust model is described in [docs/configuration.md](docs/configuration.md#team-configuration-wtrconfig); bypasses of that model are in scope.
