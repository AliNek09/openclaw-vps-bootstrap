# Security Controls Checklist

Use this checklist after `apply` and after any major config change.

## 1) Gateway exposure

- Gateway bind is loopback-only:
  - `gateway.mode: local`
  - `gateway.bind: loopback`
- No direct public listener for gateway process
- If using reverse proxy/Tailscale Serve headers, configure `gateway.trustedProxies`

## 2) Access path

- Tailscale Serve preferred for remote dashboard access
- Avoid public Funnel unless intentionally required and password-protected
- Keep `dmPolicy: pairing` or `allowlist` for inbound channels

## 3) SSH posture

- `PasswordAuthentication no`
- `AuthenticationMethods publickey`
- `AllowUsers <target-user> [root optional fallback]`
- SSH on dedicated hardened port

## 4) Host controls

- UFW active and minimal open ports
- fail2ban active for SSH
- unattended updates recommended

## 5) OpenClaw verification

- `openclaw --version`
- `openclaw gateway status`
- `openclaw security audit`
- `openclaw security audit --deep`

## 6) Secrets hygiene

- do not commit `.env`
- do not paste OAuth callbacks/tokens in chat logs
- rotate credentials immediately on accidental leak

## 7) Encrypted backup

- `OPENCLAW_BACKUP_AGE_RECIPIENT` is a public `age1...` recipient only
- private age identity stays local, never on the VPS
- backup artifacts end in `.tar.gz.age`
- decrypted backup output is never written inside this repository
- optional restricted backup-pull key uses forced `rsync --server --sender` only
