# openclaw-vps-bootstrap

Security-first skill for bootstrapping OpenClaw on a **remote Ubuntu VPS** over SSH.

This repository is for operators who run Codex/Claude locally but want setup and hardening to happen on the server.

## Important Boundary

Do not install OpenClaw on your personal computer for this workflow.  
Use your local machine as a control client only (SSH + dashboard access), and run OpenClaw runtime on VPS.

## Why this exists

Setting up OpenClaw securely on a fresh server is repetitive and easy to misconfigure:
- SSH hardening
- firewall and fail2ban
- OpenClaw install and gateway daemon
- loopback-only gateway exposure
- Tailscale-ready private access
- encrypted backups and recovery checks

This skill standardizes those steps into a repeatable remote workflow.

## Quick Install

```bash
npx skills add AliNek09/openclaw-vps-bootstrap
```

## Remote Model

- Local machine: AI agent + terminal client
- VPS: OpenClaw runtime, configs, credentials, gateway process
- Access path: SSH and private/Tailscale web access

## Prerequisites

1. Ubuntu VPS with SSH key access
2. Host alias in local `~/.ssh/config` (recommended)
3. Root login or passwordless sudo for automation run
4. Tailscale optional but recommended
5. Local age keypair for encrypted backups:

```bash
age-keygen -o ~/.age/openclaw-vps.key
grep '^# public key:' ~/.age/openclaw-vps.key
```

Only the public `age1...` recipient goes into `.env`. The private key stays local and must never be copied to the VPS or committed.

Example SSH config:

```sshconfig
Host openclaw-vps
    HostName YOUR_VPS_IP
    Port YOUR_SSH_PORT
    User root
    IdentityFile ~/.ssh/your_key
```

## Environment

Copy `.env.example` to `.env` and set values:

```bash
cp .env.example .env
```

## One-Time Client Setup (no repeated server input)

Initialize a local profile once:

```bash
bash skills/openclaw-vps-bootstrap/scripts/oc_bootstrap.sh init-client
bash skills/openclaw-vps-bootstrap/scripts/oc_bootstrap.sh client-status
```

This creates:

- `~/.config/openclaw-vps-bootstrap/config.env`

After that, `oc_bootstrap.sh` reads host/user/ports from the local profile automatically.
You do not need to retype server details every run.

For passwordless day-to-day usage:

1. Use SSH keys in `~/.ssh/config`
2. Load key into agent:

```bash
ssh-add ~/.ssh/your_key
```

If automation needs privileged changes and sudo prompts for password, run bootstrap via root key login or configure tightly scoped sudo policy.

## Usage

```bash
bash skills/openclaw-vps-bootstrap/scripts/oc_bootstrap.sh init-client
bash skills/openclaw-vps-bootstrap/scripts/oc_bootstrap.sh client-status
bash skills/openclaw-vps-bootstrap/scripts/oc_bootstrap.sh preflight
bash skills/openclaw-vps-bootstrap/scripts/oc_bootstrap.sh plan
bash skills/openclaw-vps-bootstrap/scripts/oc_bootstrap.sh apply
bash skills/openclaw-vps-bootstrap/scripts/oc_bootstrap.sh verify
bash skills/openclaw-vps-bootstrap/scripts/oc_bootstrap.sh backup-plan
bash skills/openclaw-vps-bootstrap/scripts/oc_bootstrap.sh backup-setup
bash skills/openclaw-vps-bootstrap/scripts/oc_bootstrap.sh backup-run
bash skills/openclaw-vps-bootstrap/scripts/oc_bootstrap.sh backup-status
bash skills/openclaw-vps-bootstrap/scripts/oc_bootstrap.sh next-steps
```

## What `apply` configures

- baseline packages
- target runtime user
- SSH hardening (public key only, custom port)
- UFW and fail2ban baseline
- OpenClaw install and gateway service
- loopback gateway baseline config
- optional tailscaled install/start
- optional `tailscale serve` if already authenticated
- optional age-encrypted backup script, cron, audit rules, and restricted backup-pull access

By default, root SSH key fallback is kept (`PermitRootLogin prohibit-password`) for break-glass recovery.
The OpenClaw runtime user is not added to the sudo group unless `OPENCLAW_TARGET_USER_SUDO=1`.

## Backup and Recovery

Backups are designed to be useful without putting sensitive data in this repository:

- The VPS writes encrypted files to `/var/backups/openclaw/openclaw_*.tar.gz.age`.
- The backup stream is `tar | age`; no plaintext archive is written to disk.
- The backup includes `~/.openclaw/openclaw.json`, `~/.openclaw/.env`, credentials, auth profiles, and user systemd metadata.
- The age private identity stays on your local machine.
- Optional restricted backup-pull SSH access can be configured with `OPENCLAW_BACKUP_PULL_PUBLIC_KEY` and `OPENCLAW_BACKUP_PULL_FROM`.

Example pull command after configuring restricted backup-pull:

```bash
rsync -avzP -e "ssh -p 5614" \
  backup-pull@openclaw-vps:/var/backups/openclaw/ \
  ~/Backups/openclaw-vps/
```

Verify locally without extracting secrets to the repo:

```bash
age -d -i ~/.age/openclaw-vps.key ~/Backups/openclaw-vps/openclaw_LATEST.tar.gz.age | tar tzf -
```

## Manual follow-up

After automation:
- complete Tailscale login (`tailscale up`)
- run onboarding/model auth (`openclaw onboard`)
- run `openclaw security audit --deep`

See:
- `skills/openclaw-vps-bootstrap/references/manual-followup.md`

## Security notes

- No hardcoded production IPs/secrets in this repo
- `.env` is ignored
- Script parses `.env` as data (does not execute it via `source`)
- Gateway is configured loopback-first
- Backup private keys and decrypted archives must never be committed

## Official references

- Install: https://docs.openclaw.ai/install
- Setup context: https://docs.openclaw.ai/start/setup
- Security: https://docs.openclaw.ai/gateway/security
- Tailscale mode: https://docs.openclaw.ai/gateway/tailscale
- Onboarding: https://docs.openclaw.ai/cli/onboard

## License

MIT
