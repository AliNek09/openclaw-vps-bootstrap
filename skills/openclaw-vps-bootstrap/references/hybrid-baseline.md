# Hybrid Baseline (As-Built + Official Docs)

This skill combines:
- proven operational steps from the prior as-built runbook
- current official OpenClaw guidance for install/onboarding/security

## Core Baseline

1. Remote-first topology:
- AI agent runs locally (Codex/Claude Code)
- OpenClaw runtime runs on remote VPS only
- all operational actions go through SSH and server-side services

2. SSH hardening:
- non-default SSH port
- key-only login
- password auth disabled
- root fallback key access optionally kept (`PermitRootLogin prohibit-password`)

3. Network posture:
- OpenClaw gateway bound to loopback (`bind: loopback`)
- external access through Tailscale (Serve recommended) or other trusted private path

4. Host hardening:
- UFW enabled
- fail2ban enabled for SSH
- file permissions tightened for `~/.openclaw/openclaw.json`

5. OpenClaw baseline:
- install OpenClaw CLI
- install/start gateway service
- run security audit after changes

## Why This Matters

The local workstation remains a control plane only. If OpenClaw runtime and credentials stay on VPS, personal desktop exposure is reduced and operations are easier to standardize.
