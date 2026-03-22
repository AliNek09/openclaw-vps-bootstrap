#!/usr/bin/env bash
set -euo pipefail

trim_spaces() {
  local s="$1"
  s="${s#"${s%%[![:space:]]*}"}"
  s="${s%"${s##*[![:space:]]}"}"
  printf '%s' "$s"
}

load_env_file() {
  local env_file="$1"
  local line key value

  [[ -f "${env_file}" ]] || return 0

  while IFS= read -r line || [[ -n "${line}" ]]; do
    line="$(trim_spaces "${line}")"
    [[ -z "${line}" || "${line:0:1}" == "#" ]] && continue
    [[ "${line}" =~ ^[A-Za-z_][A-Za-z0-9_]*= ]] || continue

    key="${line%%=*}"
    value="${line#*=}"

    if [[ "${value}" =~ ^\".*\"$ ]]; then
      value="${value:1:${#value}-2}"
    elif [[ "${value}" =~ ^\'.*\'$ ]]; then
      value="${value:1:${#value}-2}"
    fi

    case "${key}" in
      OPENCLAW_BOOTSTRAP_HOST|OPENCLAW_TARGET_USER|OPENCLAW_SSH_PORT|OPENCLAW_GATEWAY_PORT|OPENCLAW_INSTALL_TAILSCALE|OPENCLAW_ENABLE_TAILSCALE_SERVE|OPENCLAW_KEEP_ROOT_SSH_KEYS|OPENCLAW_INSTALL_METHOD)
        printf -v "${key}" '%s' "${value}"
        export "${key}"
        ;;
    esac
  done < "${env_file}"
}

DEFAULT_CLIENT_CONFIG="${HOME}/.config/openclaw-vps-bootstrap/config.env"
LOCAL_CONFIG_PATH="${OPENCLAW_BOOTSTRAP_CONFIG:-${DEFAULT_CLIENT_CONFIG}}"

validate_host_alias() {
  local host="$1"
  if [[ ! "${host}" =~ ^[A-Za-z0-9._@:-]+$ ]]; then
    echo "Invalid OPENCLAW_BOOTSTRAP_HOST: ${host}" >&2
    exit 2
  fi
}

validate_username() {
  local user="$1"
  if [[ ! "${user}" =~ ^[a-z_][a-z0-9_-]*$ ]]; then
    echo "Invalid OPENCLAW_TARGET_USER: ${user}" >&2
    exit 2
  fi
}

validate_port() {
  local value="$1"
  local name="$2"
  if [[ ! "${value}" =~ ^[0-9]+$ ]]; then
    echo "${name} must be numeric: ${value}" >&2
    exit 2
  fi
  if (( value < 1 || value > 65535 )); then
    echo "${name} out of range: ${value}" >&2
    exit 2
  fi
}

validate_flag01() {
  local value="$1"
  local name="$2"
  if [[ "${value}" != "0" && "${value}" != "1" ]]; then
    echo "${name} must be 0 or 1: ${value}" >&2
    exit 2
  fi
}

validate_install_method() {
  local value="$1"
  if [[ "${value}" != "installer" && "${value}" != "npm" ]]; then
    echo "OPENCLAW_INSTALL_METHOD must be installer or npm: ${value}" >&2
    exit 2
  fi
}

# Load precedence (low -> high):
# 1) persistent local bootstrap profile
# 2) ~/.openclaw/.env (optional compatibility)
# 3) project-local .env override
if [[ -f "${LOCAL_CONFIG_PATH}" ]]; then
  load_env_file "${LOCAL_CONFIG_PATH}"
fi
if [[ -f "${HOME}/.openclaw/.env" ]]; then
  load_env_file "${HOME}/.openclaw/.env"
fi
if [[ -f .env ]]; then
  load_env_file .env
fi

HOST_ALIAS="${OPENCLAW_BOOTSTRAP_HOST:-openclaw-vps}"
TARGET_USER="${OPENCLAW_TARGET_USER:-openclaw}"
SSH_PORT="${OPENCLAW_SSH_PORT:-5614}"
GATEWAY_PORT="${OPENCLAW_GATEWAY_PORT:-18789}"
INSTALL_TAILSCALE="${OPENCLAW_INSTALL_TAILSCALE:-1}"
ENABLE_TAILSCALE_SERVE="${OPENCLAW_ENABLE_TAILSCALE_SERVE:-1}"
KEEP_ROOT_SSH_KEYS="${OPENCLAW_KEEP_ROOT_SSH_KEYS:-1}"
INSTALL_METHOD="${OPENCLAW_INSTALL_METHOD:-installer}"

validate_host_alias "${HOST_ALIAS}"
validate_username "${TARGET_USER}"
validate_port "${SSH_PORT}" "OPENCLAW_SSH_PORT"
validate_port "${GATEWAY_PORT}" "OPENCLAW_GATEWAY_PORT"
validate_flag01 "${INSTALL_TAILSCALE}" "OPENCLAW_INSTALL_TAILSCALE"
validate_flag01 "${ENABLE_TAILSCALE_SERVE}" "OPENCLAW_ENABLE_TAILSCALE_SERVE"
validate_flag01 "${KEEP_ROOT_SSH_KEYS}" "OPENCLAW_KEEP_ROOT_SSH_KEYS"
validate_install_method "${INSTALL_METHOD}"

SSH_OPTS=(
  -o ConnectTimeout=12
  -o ServerAliveInterval=30
  -o ServerAliveCountMax=3
  -p "${SSH_PORT}"
)

usage() {
  cat <<'EOF'
Usage:
  oc_bootstrap.sh init-client [--force]
  oc_bootstrap.sh client-status
  oc_bootstrap.sh preflight
  oc_bootstrap.sh plan
  oc_bootstrap.sh apply
  oc_bootstrap.sh verify
  oc_bootstrap.sh next-steps
  oc_bootstrap.sh run <remote-command>
  oc_bootstrap.sh shell

Environment:
  OPENCLAW_BOOTSTRAP_CONFIG     Local bootstrap profile path (default: ~/.config/openclaw-vps-bootstrap/config.env)
  OPENCLAW_BOOTSTRAP_HOST       SSH host alias/user@host (default: openclaw-vps)
  OPENCLAW_TARGET_USER          Remote non-root user for OpenClaw runtime (default: openclaw)
  OPENCLAW_SSH_PORT             SSH port (default: 5614)
  OPENCLAW_GATEWAY_PORT         OpenClaw gateway port (default: 18789)
  OPENCLAW_INSTALL_TAILSCALE    Install/start tailscaled (0|1, default: 1)
  OPENCLAW_ENABLE_TAILSCALE_SERVE  Configure tailscale serve if logged in (0|1, default: 1)
  OPENCLAW_KEEP_ROOT_SSH_KEYS   Keep root fallback key login (0|1, default: 1)
  OPENCLAW_INSTALL_METHOD       installer|npm (default: installer)
EOF
}

remote_bash() {
  local cmd="$1"
  ssh "${SSH_OPTS[@]}" "${HOST_ALIAS}" "bash -lc $(printf '%q' "${cmd}")"
}

cmd_init_client() {
  local force="0"
  local config_dir

  while [[ $# -gt 0 ]]; do
    case "$1" in
      --force) force="1" ;;
      *)
        echo "Unknown option for init-client: $1" >&2
        usage
        exit 1
        ;;
    esac
    shift
  done

  config_dir="$(dirname "${LOCAL_CONFIG_PATH}")"
  mkdir -p "${config_dir}"
  chmod 700 "${config_dir}" 2>/dev/null || true

  if [[ -f "${LOCAL_CONFIG_PATH}" && "${force}" != "1" ]]; then
    echo "Client profile already exists: ${LOCAL_CONFIG_PATH}" >&2
    echo "Use init-client --force to overwrite." >&2
    exit 1
  fi

  cat > "${LOCAL_CONFIG_PATH}" <<EOF
# openclaw-vps-bootstrap local profile
# Generated by: oc_bootstrap.sh init-client
# This file is local-only and should not be committed.

OPENCLAW_BOOTSTRAP_HOST=${HOST_ALIAS}
OPENCLAW_TARGET_USER=${TARGET_USER}
OPENCLAW_SSH_PORT=${SSH_PORT}
OPENCLAW_GATEWAY_PORT=${GATEWAY_PORT}
OPENCLAW_INSTALL_TAILSCALE=${INSTALL_TAILSCALE}
OPENCLAW_ENABLE_TAILSCALE_SERVE=${ENABLE_TAILSCALE_SERVE}
OPENCLAW_KEEP_ROOT_SSH_KEYS=${KEEP_ROOT_SSH_KEYS}
OPENCLAW_INSTALL_METHOD=${INSTALL_METHOD}
EOF

  chmod 600 "${LOCAL_CONFIG_PATH}" 2>/dev/null || true

  cat <<EOF
Client profile saved:
  ${LOCAL_CONFIG_PATH}

Next steps (one-time):
1) Ensure SSH alias exists in ~/.ssh/config, e.g.

   Host ${HOST_ALIAS}
       HostName YOUR_VPS_IP
       Port ${SSH_PORT}
       User root
       IdentityFile ~/.ssh/your_key

2) Add key to ssh-agent:
   ssh-add ~/.ssh/your_key

3) Run:
   bash skills/openclaw-vps-bootstrap/scripts/oc_bootstrap.sh client-status
   bash skills/openclaw-vps-bootstrap/scripts/oc_bootstrap.sh preflight

After this, server details do not need to be re-entered each run.
EOF
}

cmd_client_status() {
  echo "== local profile =="
  echo "path: ${LOCAL_CONFIG_PATH}"
  if [[ -f "${LOCAL_CONFIG_PATH}" ]]; then
    echo "profile file: present"
  else
    echo "profile file: missing (run init-client)"
  fi
  echo
  echo "== effective config =="
  echo "OPENCLAW_BOOTSTRAP_HOST=${HOST_ALIAS}"
  echo "OPENCLAW_TARGET_USER=${TARGET_USER}"
  echo "OPENCLAW_SSH_PORT=${SSH_PORT}"
  echo "OPENCLAW_GATEWAY_PORT=${GATEWAY_PORT}"
  echo
  echo "== ssh checks =="
  if ssh -G "${HOST_ALIAS}" >/dev/null 2>&1; then
    echo "ssh alias resolves: ok (${HOST_ALIAS})"
  else
    echo "ssh alias resolves: failed (${HOST_ALIAS})"
  fi

  if ssh-add -l >/dev/null 2>&1; then
    echo "ssh-agent identities: available"
  else
    echo "ssh-agent identities: none or agent unavailable"
  fi
}

cmd_preflight() {
  remote_bash "
set -euo pipefail
echo '== identity =='
whoami
id
echo
echo '== system =='
. /etc/os-release || true
echo \"\${PRETTY_NAME:-unknown}\"
echo
echo '== capability checks =='
command -v apt-get >/dev/null && echo 'apt-get: ok' || echo 'apt-get: missing'
command -v systemctl >/dev/null && echo 'systemctl: ok' || echo 'systemctl: missing'
if [ \"\$(id -u)\" -eq 0 ]; then
  echo 'remote privilege: root'
else
  if sudo -n true >/dev/null 2>&1; then
    echo 'remote privilege: passwordless sudo'
  else
    echo 'remote privilege: non-root (sudo password may block non-interactive apply)'
  fi
fi
echo
echo '== connectivity =='
echo \"host: \$(hostname)\"
echo \"time: \$(date -Is)\"
"
}

cmd_plan() {
  cat <<EOF
Bootstrap plan (remote-only):
  host alias               : ${HOST_ALIAS}
  ssh port                 : ${SSH_PORT}
  target user              : ${TARGET_USER}
  gateway port             : ${GATEWAY_PORT}
  install tailscale        : ${INSTALL_TAILSCALE}
  enable tailscale serve   : ${ENABLE_TAILSCALE_SERVE}
  keep root ssh keys       : ${KEEP_ROOT_SSH_KEYS}
  install method           : ${INSTALL_METHOD}

What apply does:
  1) Install base packages (ufw, fail2ban, jq, curl, etc.)
  2) Ensure target user exists and has sudo group
  3) Apply SSH hardening on ${SSH_PORT} (publickey only)
  4) Configure UFW + fail2ban for SSH
  5) Install OpenClaw and configure loopback gateway on ${GATEWAY_PORT}
  6) Install and start tailscaled (optional)
  7) Keep root key fallback unless disabled
EOF
}

cmd_apply() {
  ssh "${SSH_OPTS[@]}" "${HOST_ALIAS}" "bash -s -- $(printf '%q' "${TARGET_USER}") $(printf '%q' "${SSH_PORT}") $(printf '%q' "${GATEWAY_PORT}") $(printf '%q' "${INSTALL_TAILSCALE}") $(printf '%q' "${ENABLE_TAILSCALE_SERVE}") $(printf '%q' "${KEEP_ROOT_SSH_KEYS}") $(printf '%q' "${INSTALL_METHOD}")" <<'REMOTE'
set -euo pipefail

TARGET_USER="$1"
SSH_PORT="$2"
GATEWAY_PORT="$3"
INSTALL_TAILSCALE="$4"
ENABLE_TAILSCALE_SERVE="$5"
KEEP_ROOT_SSH_KEYS="$6"
INSTALL_METHOD="$7"

log() {
  printf '[bootstrap] %s\n' "$*"
}

root_exec() {
  local cmd="$1"
  if [[ "$(id -u)" -eq 0 ]]; then
    bash -lc "${cmd}"
  else
    sudo bash -lc "${cmd}"
  fi
}

target_exec() {
  local cmd="$1"
  root_exec "sudo -u ${TARGET_USER} -H bash -lc $(printf '%q' "${cmd}")"
}

write_root_file() {
  local path="$1"
  local content="$2"
  if [[ "$(id -u)" -eq 0 ]]; then
    printf '%s\n' "${content}" > "${path}"
  else
    printf '%s\n' "${content}" | sudo tee "${path}" >/dev/null
  fi
}

if [[ ! "${TARGET_USER}" =~ ^[a-z_][a-z0-9_-]*$ ]]; then
  echo "Invalid target user: ${TARGET_USER}" >&2
  exit 2
fi

if [[ "$(id -u)" -ne 0 ]] && ! sudo -n true >/dev/null 2>&1; then
  echo "Need root login or passwordless sudo for non-interactive apply." >&2
  exit 2
fi

if [[ "${KEEP_ROOT_SSH_KEYS}" == "1" ]]; then
  PERMIT_ROOT_LOGIN="prohibit-password"
  ALLOW_USERS="${TARGET_USER} root"
else
  PERMIT_ROOT_LOGIN="no"
  ALLOW_USERS="${TARGET_USER}"
fi

log "Installing base packages"
root_exec "apt-get update -y"
root_exec "DEBIAN_FRONTEND=noninteractive apt-get install -y ca-certificates curl gnupg lsb-release software-properties-common jq ufw fail2ban git unzip zip python3"

log "Ensuring target user exists"
if ! id "${TARGET_USER}" >/dev/null 2>&1; then
  root_exec "adduser --disabled-password --gecos '' ${TARGET_USER}"
fi
root_exec "usermod -aG sudo ${TARGET_USER}"

log "Applying SSH hardening"
SSH_CONF="$(cat <<EOF
Port ${SSH_PORT}
Protocol 2
PermitRootLogin ${PERMIT_ROOT_LOGIN}
PasswordAuthentication no
KbdInteractiveAuthentication no
ChallengeResponseAuthentication no
PermitEmptyPasswords no
PubkeyAuthentication yes
AuthenticationMethods publickey
UsePAM yes
X11Forwarding no
AllowTcpForwarding yes
AllowAgentForwarding no
MaxAuthTries 3
MaxSessions 3
ClientAliveInterval 300
ClientAliveCountMax 2
LoginGraceTime 30
AllowUsers ${ALLOW_USERS}
EOF
)"
write_root_file "/etc/ssh/sshd_config.d/00-openclaw-hardening.conf" "${SSH_CONF}"

if root_exec "systemctl list-unit-files 2>/dev/null | grep -q '^ssh.socket'"; then
  root_exec "mkdir -p /etc/systemd/system/ssh.socket.d"
  SOCKET_CONF="$(cat <<EOF
[Socket]
ListenStream=
ListenStream=${SSH_PORT}
EOF
)"
  write_root_file "/etc/systemd/system/ssh.socket.d/ports.conf" "${SOCKET_CONF}"
fi

root_exec "sshd -t"
root_exec "systemctl daemon-reload"
root_exec "systemctl restart ssh || systemctl restart sshd || true"
root_exec "systemctl restart ssh.socket || true"

log "Configuring firewall and fail2ban"
root_exec "ufw allow ${SSH_PORT}/tcp comment 'SSH OpenClaw' || true"
root_exec "ufw allow in on tailscale0 comment 'Tailscale overlay' || true"
root_exec "ufw --force enable"

JAIL_CONF="$(cat <<EOF
[sshd]
enabled = true
port = ${SSH_PORT}
backend = systemd
maxretry = 5
bantime = 3600
findtime = 600
EOF
)"
root_exec "mkdir -p /etc/fail2ban/jail.d"
write_root_file "/etc/fail2ban/jail.d/sshd-openclaw.local" "${JAIL_CONF}"
root_exec "systemctl enable --now fail2ban"
root_exec "systemctl restart fail2ban"

if [[ "${INSTALL_TAILSCALE}" == "1" ]]; then
  log "Installing tailscale"
  if ! root_exec "command -v tailscale >/dev/null"; then
    root_exec "curl -fsSL https://tailscale.com/install.sh | sh"
  fi
  root_exec "systemctl enable --now tailscaled"
fi

if [[ "${INSTALL_METHOD}" == "installer" ]]; then
  log "Installing OpenClaw via official installer"
  target_exec "curl -fsSL https://openclaw.ai/install.sh | bash -s -- --no-onboard"
else
  log "Installing OpenClaw via npm"
  if ! root_exec "command -v node >/dev/null"; then
    root_exec "curl -fsSL https://deb.nodesource.com/setup_22.x | bash -"
    root_exec "DEBIAN_FRONTEND=noninteractive apt-get install -y nodejs"
  fi
  target_exec "npm install -g openclaw@latest"
fi

target_exec "mkdir -p ~/.openclaw ~/.openclaw/workspace ~/.local/bin"
target_exec "grep -q '.local/bin' ~/.bashrc || echo 'export PATH=\"\$HOME/.local/bin:\$PATH\"' >> ~/.bashrc"

log "Writing baseline openclaw config"
target_exec "BOOT_GATEWAY_PORT=${GATEWAY_PORT} python3 - <<'PY'
import json
import os
import pathlib
import secrets

cfg_path = pathlib.Path.home() / '.openclaw' / 'openclaw.json'
cfg_path.parent.mkdir(parents=True, exist_ok=True)

cfg = {}
if cfg_path.exists():
    try:
        cfg = json.loads(cfg_path.read_text(encoding='utf-8'))
    except Exception:
        cfg = {}

gateway = cfg.setdefault('gateway', {})
gateway['mode'] = 'local'
gateway['bind'] = 'loopback'
gateway['port'] = int(os.environ['BOOT_GATEWAY_PORT'])
if 'trustedProxies' not in gateway:
    gateway['trustedProxies'] = ['127.0.0.1', '::1']

auth = gateway.setdefault('auth', {})
if not auth.get('mode'):
    auth['mode'] = 'token'
if auth.get('mode') == 'token' and not auth.get('token'):
    auth['token'] = secrets.token_hex(32)

session = cfg.setdefault('session', {})
session.setdefault('dmScope', 'per-channel-peer')

cfg_path.write_text(json.dumps(cfg, indent=2), encoding='utf-8')
PY"

target_exec "chmod 700 ~/.openclaw"
target_exec "chmod 600 ~/.openclaw/openclaw.json"

log "Installing and starting gateway service"
target_exec "export PATH=\"\$HOME/.local/bin:\$PATH\"; command -v openclaw >/dev/null && openclaw gateway install --force --runtime node || true"
target_exec "export PATH=\"\$HOME/.local/bin:\$PATH\"; command -v openclaw >/dev/null && openclaw gateway restart || true"

root_exec "loginctl enable-linger ${TARGET_USER} || true"

if [[ "${INSTALL_TAILSCALE}" == "1" && "${ENABLE_TAILSCALE_SERVE}" == "1" ]]; then
  TS_STATE="$(root_exec "tailscale status --json 2>/dev/null | jq -r '.BackendState // empty' || true")"
  if [[ "${TS_STATE}" == "Running" ]]; then
    log "Configuring tailscale serve -> 127.0.0.1:${GATEWAY_PORT}"
    root_exec "tailscale serve --bg --https=443 http://127.0.0.1:${GATEWAY_PORT} || true"
  else
    log "tailscale not authenticated yet; run tailscale up manually, then tailscale serve"
  fi
fi

log "Bootstrap applied"
REMOTE
}

cmd_verify() {
  remote_bash "
set -euo pipefail
echo '== host =='
whoami
hostname
date -Is
echo
echo '== services =='
(systemctl is-active ssh || systemctl is-active sshd || true)
systemctl is-active fail2ban || true
systemctl is-active tailscaled || true
echo
echo '== listening ports =='
ss -ltnp | grep -E ':(\"${SSH_PORT}\"|\"${GATEWAY_PORT}\")' || true
echo
echo '== openclaw =='
if id '${TARGET_USER}' >/dev/null 2>&1; then
  sudo -u '${TARGET_USER}' -H bash -lc 'export PATH=\"\$HOME/.local/bin:\$PATH\"; openclaw --version; openclaw gateway status --plain || true; openclaw security audit || true'
else
  echo 'target user missing: ${TARGET_USER}'
fi
"
}

cmd_next_steps() {
  cat <<EOF
Next manual steps:
1) On VPS, complete Tailscale auth (if not already done):
   sudo tailscale up

2) If Tailscale Serve is desired:
   sudo tailscale serve --bg --https=443 http://127.0.0.1:${GATEWAY_PORT}
   sudo tailscale serve status

3) Run onboarding/model auth as remote target user:
   sudo -u ${TARGET_USER} -H bash -lc 'export PATH="\$HOME/.local/bin:\$PATH"; openclaw onboard --flow quickstart --install-daemon'

4) Validate security and health:
   sudo -u ${TARGET_USER} -H bash -lc 'export PATH="\$HOME/.local/bin:\$PATH"; openclaw health; openclaw security audit --deep'

5) Keep OpenClaw runtime on VPS only.
   Local machine should be used as control client (SSH + dashboard), not as runtime host.
EOF
}

cmd_run() {
  if [[ $# -eq 0 ]]; then
    echo "run requires a command" >&2
    usage
    exit 1
  fi
  local remote_cmd="$*"
  remote_bash "${remote_cmd}"
}

cmd_shell() {
  ssh "${SSH_OPTS[@]}" -tt "${HOST_ALIAS}"
}

if [[ $# -eq 0 ]]; then
  usage
  exit 1
fi

subcommand="$1"
shift || true

case "${subcommand}" in
  init-client) cmd_init_client "$@" ;;
  client-status) cmd_client_status ;;
  preflight) cmd_preflight ;;
  plan) cmd_plan ;;
  apply) cmd_apply ;;
  verify) cmd_verify ;;
  next-steps) cmd_next_steps ;;
  run) cmd_run "$@" ;;
  shell) cmd_shell ;;
  -h|--help|help) usage ;;
  *)
    echo "Unknown subcommand: ${subcommand}" >&2
    usage
    exit 1
    ;;
esac
