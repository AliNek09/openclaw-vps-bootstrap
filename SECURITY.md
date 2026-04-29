# Security Policy

## Sensitive Data

Do not commit `.env`, private keys, OAuth codes, dashboard URLs, decrypted backups, or OpenClaw credential files.

This repository may contain examples of public identifiers such as SSH host aliases and age public recipients. Private age identities must stay on the operator's local machine and must never be copied to the VPS or this repository.

## If A Secret Leaks

1. Revoke or rotate the leaked token/key at the provider.
2. Rotate the OpenClaw gateway token or password.
3. Rotate affected model/OAuth auth profiles.
4. Rotate SSH keys if a private key or authorized dashboard URL was exposed.
5. Delete leaked backup artifacts and generate a fresh encrypted backup.
6. Review `journalctl`, `/var/log/openclaw-vps-backup.log`, and OpenClaw security audit output.

## Reporting

Open a private security report or contact the maintainer directly. Do not paste live secrets, dashboard URLs, OAuth callbacks, or decrypted backup content into issues.
