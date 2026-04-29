---
name: openclaw-vps-bootstrap
description: Bootstrap and harden OpenClaw on a remote Ubuntu VPS over SSH with a repeatable, security-first workflow. Use when the user needs fast remote setup for OpenClaw gateway + hardening (SSH, UFW, fail2ban, loopback bind, Tailscale-ready access), especially when Codex/Claude runs locally but should configure only the server.
---

# OpenClaw VPS Bootstrap

## Overview

Use this skill when the AI agent runs on the user's local machine but must configure OpenClaw on a remote VPS via SSH.

Treat this as server bootstrap and hardening, not local desktop setup.

## Workflow

1. Initialize local client profile once:
- `bash scripts/oc_bootstrap.sh init-client`
- `bash scripts/oc_bootstrap.sh client-status`

2. Run preflight before changes:
- `bash scripts/oc_bootstrap.sh preflight`
- `bash scripts/oc_bootstrap.sh plan`

3. Apply baseline setup remotely:
- `bash scripts/oc_bootstrap.sh apply`

4. Verify runtime and security state:
- `bash scripts/oc_bootstrap.sh verify`

5. Configure and verify encrypted backups when `OPENCLAW_BACKUP_AGE_RECIPIENT` is set:
- `bash scripts/oc_bootstrap.sh backup-plan`
- `bash scripts/oc_bootstrap.sh backup-setup`
- `bash scripts/oc_bootstrap.sh backup-run`
- `bash scripts/oc_bootstrap.sh backup-status`

6. Hand off manual steps:
- `bash scripts/oc_bootstrap.sh next-steps`

## Command Surface

Use [`scripts/oc_bootstrap.sh`](scripts/oc_bootstrap.sh):

- `init-client [--force]`: save local profile so host/port/user are not re-entered every run
- `client-status`: show effective local config and SSH readiness checks
- `preflight`: remote reachability, OS, privileges, prerequisites
- `plan`: print effective settings and intended changes
- `apply`: apply secure baseline on the remote VPS
- `verify`: check service/runtime/security state after apply
- `backup-plan`: explain encrypted backup coverage and requirements
- `backup-setup`: install age backup script, cron, audit watches, and optional restricted backup-pull user
- `backup-run`: trigger a manual encrypted backup
- `backup-status`: inspect backup config, recent artifacts, and logs
- `next-steps`: print manual follow-up (OAuth, Tailscale auth, model setup)
- `run <cmd>`: run scoped ad-hoc remote command
- `shell`: open interactive remote shell

## Guardrails

- Configure OpenClaw on a remote VPS only; do not install runtime on personal workstation.
- Keep gateway local-only (`bind: loopback`) by default.
- Keep password SSH login disabled; use SSH keys.
- Keep root fallback SSH keys unless user explicitly asks to remove them.
- Install target-user SSH keys before disabling root fallback.
- Keep the runtime user out of sudo unless `OPENCLAW_TARGET_USER_SUDO=1`.
- Never print or persist model keys, gateway tokens, OAuth callback codes, or private keys.
- Use only age public recipients on the VPS; never copy the private age identity to the VPS.
- Validate config and service health after each change.

## References

- Baseline and rationale: [references/hybrid-baseline.md](references/hybrid-baseline.md)
- Security controls checklist: [references/security-controls.md](references/security-controls.md)
- Manual post-bootstrap steps: [references/manual-followup.md](references/manual-followup.md)
