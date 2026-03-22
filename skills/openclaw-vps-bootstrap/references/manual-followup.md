# Manual Follow-Up After Bootstrap

Automation handles baseline setup and hardening, but these steps still require operator action.

## 1) Tailscale authorization

On VPS:

```bash
sudo tailscale up
sudo tailscale status --json | jq -r '.BackendState, .Self.DNSName'
```

## 2) Tailscale Serve mapping

```bash
sudo tailscale serve --bg --https=443 http://127.0.0.1:18789
sudo tailscale serve status
```

## 3) OpenClaw onboarding and model auth

As target runtime user:

```bash
openclaw onboard --flow quickstart --install-daemon
openclaw models status --check
```

For OAuth providers, complete browser flow as prompted.

## 4) Validate and harden further

```bash
openclaw health
openclaw security audit --deep
```

Tune channel DM policy, group mention gating, and model allowlist according to trust boundary.
