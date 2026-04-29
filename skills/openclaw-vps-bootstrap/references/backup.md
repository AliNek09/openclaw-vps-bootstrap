# Encrypted Backup Reference

## Model

The VPS creates encrypted restore packages with `age`. The private age identity stays local. The VPS stores only the public recipient in `/etc/openclaw-vps-bootstrap/backup.pub`.

The backup script writes directly through `tar | age`, so there is no plaintext `.tar.gz` archive on disk.

## Included

- `/home/<target-user>/.openclaw/openclaw.json`
- `/home/<target-user>/.openclaw/.env`
- `/home/<target-user>/.openclaw/credentials`
- `/home/<target-user>/.openclaw/agents`
- `/home/<target-user>/.config/systemd/user`
- A small restore manifest

## Excluded

- Decrypted archives
- Runtime logs and caches
- Tailscale machine state
- Local private age identities

## Local Verification

```bash
age -d -i ~/.age/openclaw-vps.key openclaw_YYYYMMDD_HHMMSS.tar.gz.age | tar tzf -
```

Run this from the operator workstation, not on the VPS.
