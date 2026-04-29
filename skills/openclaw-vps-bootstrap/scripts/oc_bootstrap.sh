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
      OPENCLAW_BOOTSTRAP_HOST|OPENCLAW_BOOTSTRAP_SSH_PORT|OPENCLAW_TARGET_USER|OPENCLAW_TARGET_AUTHORIZED_KEYS_FILE|OPENCLAW_TARGET_USER_SUDO|OPENCLAW_SSH_PORT|OPENCLAW_GATEWAY_PORT|OPENCLAW_INSTALL_TAILSCALE|OPENCLAW_ENABLE_TAILSCALE_SERVE|OPENCLAW_KEEP_ROOT_SSH_KEYS|OPENCLAW_INSTALL_METHOD|OPENCLAW_BACKUP_AGE_RECIPIENT|OPENCLAW_BACKUP_RETENTION_DAYS|OPENCLAW_BACKUP_PULL_PUBLIC_KEY|OPENCLAW_BACKUP_PULL_FROM)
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

validate_optional_file() {
  local value="$1"
  local name="$2"
  if [[ -n "${value}" && ! -r "${value}" ]]; then
    echo "${name} must be a readable local file: ${value}" >&2
    exit 2
  fi
}

validate_optional_age_recipient() {
  local value="$1"
  if [[ -n "${value}" && ! "${value}" =~ ^age1[ac-hj-np-z02-9]+$ ]]; then
    echo "OPENCLAW_BACKUP_AGE_RECIPIENT must be an age public recipient starting with age1" >&2
    exit 2
  fi
}

validate_positive_int() {
  local value="$1"
  local name="$2"
  if [[ ! "${value}" =~ ^[0-9]+$ || "${value}" == "0" ]]; then
    echo "${name} must be a positive integer: ${value}" >&2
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
BOOTSTRAP_SSH_PORT="${OPENCLAW_BOOTSTRAP_SSH_PORT:-${OPENCLAW_SSH_PORT:-5614}}"
TARGET_AUTHORIZED_KEYS_FILE="${OPENCLAW_TARGET_AUTHORIZED_KEYS_FILE:-}"
TARGET_USER_SUDO="${OPENCLAW_TARGET_USER_SUDO:-0}"
SSH_PORT="${OPENCLAW_SSH_PORT:-5614}"
GATEWAY_PORT="${OPENCLAW_GATEWAY_PORT:-18789}"
INSTALL_TAILSCALE="${OPENCLAW_INSTALL_TAILSCALE:-1}"
ENABLE_TAILSCALE_SERVE="${OPENCLAW_ENABLE_TAILSCALE_SERVE:-1}"
KEEP_ROOT_SSH_KEYS="${OPENCLAW_KEEP_ROOT_SSH_KEYS:-1}"
INSTALL_METHOD="${OPENCLAW_INSTALL_METHOD:-installer}"
BACKUP_AGE_RECIPIENT="${OPENCLAW_BACKUP_AGE_RECIPIENT:-}"
BACKUP_RETENTION_DAYS="${OPENCLAW_BACKUP_RETENTION_DAYS:-7}"
BACKUP_PULL_PUBLIC_KEY="${OPENCLAW_BACKUP_PULL_PUBLIC_KEY:-}"
BACKUP_PULL_FROM="${OPENCLAW_BACKUP_PULL_FROM:-}"

validate_host_alias "${HOST_ALIAS}"
validate_username "${TARGET_USER}"
validate_port "${BOOTSTRAP_SSH_PORT}" "OPENCLAW_BOOTSTRAP_SSH_PORT"
validate_optional_file "${TARGET_AUTHORIZED_KEYS_FILE}" "OPENCLAW_TARGET_AUTHORIZED_KEYS_FILE"
validate_flag01 "${TARGET_USER_SUDO}" "OPENCLAW_TARGET_USER_SUDO"
validate_port "${SSH_PORT}" "OPENCLAW_SSH_PORT"
validate_port "${GATEWAY_PORT}" "OPENCLAW_GATEWAY_PORT"
validate_flag01 "${INSTALL_TAILSCALE}" "OPENCLAW_INSTALL_TAILSCALE"
validate_flag01 "${ENABLE_TAILSCALE_SERVE}" "OPENCLAW_ENABLE_TAILSCALE_SERVE"
validate_flag01 "${KEEP_ROOT_SSH_KEYS}" "OPENCLAW_KEEP_ROOT_SSH_KEYS"
validate_install_method "${INSTALL_METHOD}"
validate_optional_age_recipient "${BACKUP_AGE_RECIPIENT}"
validate_positive_int "${BACKUP_RETENTION_DAYS}" "OPENCLAW_BACKUP_RETENTION_DAYS"

SSH_OPTS=(
  -o ConnectTimeout=12
  -o ServerAliveInterval=30
  -o ServerAliveCountMax=3
  -p "${BOOTSTRAP_SSH_PORT}"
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
  oc_bootstrap.sh backup-plan
  oc_bootstrap.sh backup-setup
  oc_bootstrap.sh backup-run
  oc_bootstrap.sh backup-status
  oc_bootstrap.sh next-steps
  oc_bootstrap.sh run <remote-command>
  oc_bootstrap.sh shell

Environment:
  OPENCLAW_BOOTSTRAP_CONFIG     Local bootstrap profile path (default: ~/.config/openclaw-vps-bootstrap/config.env)
  OPENCLAW_BOOTSTRAP_HOST       SSH host alias/user@host (default: openclaw-vps)
  OPENCLAW_BOOTSTRAP_SSH_PORT   Current SSH port used to connect during bootstrap (default: OPENCLAW_SSH_PORT or 5614)
  OPENCLAW_TARGET_USER          Remote non-root user for OpenClaw runtime (default: openclaw)
  OPENCLAW_TARGET_AUTHORIZED_KEYS_FILE  Local authorized_keys file to install for target user (recommended)
  OPENCLAW_TARGET_USER_SUDO     Add target user to sudo group (0|1, default: 0)
  OPENCLAW_SSH_PORT             Target hardened SSH port (default: 5614)
  OPENCLAW_GATEWAY_PORT         OpenClaw gateway port (default: 18789)
  OPENCLAW_INSTALL_TAILSCALE    Install/start tailscaled (0|1, default: 1)
  OPENCLAW_ENABLE_TAILSCALE_SERVE  Configure tailscale serve if logged in (0|1, default: 1)
  OPENCLAW_KEEP_ROOT_SSH_KEYS   Keep root fallback key login (0|1, default: 1)
  OPENCLAW_INSTALL_METHOD       installer|npm (default: installer)
  OPENCLAW_BACKUP_AGE_RECIPIENT age public recipient for encrypted VPS backups (age1...)
  OPENCLAW_BACKUP_RETENTION_DAYS Local VPS backup retention (default: 7)
  OPENCLAW_BACKUP_PULL_PUBLIC_KEY Optional public SSH key for restricted backup-pull user
  OPENCLAW_BACKUP_PULL_FROM     Optional from= CIDR/IP restriction for backup-pull key
EOF
}

remote_bash() {
  local cmd="$1"
  ssh "${SSH_OPTS[@]}" "${HOST_ALIAS}" "bash -lc $(printf '%q' "${cmd}")"
}

encode_file_base64() {
  local path="$1"
  if [[ -z "${path}" ]]; then
    return 0
  fi
  base64 -w 0 "${path}" 2>/dev/null || base64 "${path}" | tr -d '\n'
}

redact_stream() {
  sed -E \
    -e 's#(token|password|secret|api[_-]?key|authorization|dashboard[^[:space:]]*)(=|:)[^[:space:]]+#\1\2[REDACTED]#Ig' \
    -e 's#(https?://[^[:space:]]*[?&](token|code|auth|key|secret)=)[^[:space:]]+#\1[REDACTED]#Ig' \
    -e 's#(Bearer )[A-Za-z0-9._~+/-]+=*#\1[REDACTED]#Ig'
}

remote_install_backup() {
  if [[ -z "${BACKUP_AGE_RECIPIENT}" ]]; then
    echo "OPENCLAW_BACKUP_AGE_RECIPIENT is required for backup setup." >&2
    exit 2
  fi

  ssh "${SSH_OPTS[@]}" "${HOST_ALIAS}" "bash -s -- $(printf '%q' "${TARGET_USER}") $(printf '%q' "${BACKUP_AGE_RECIPIENT}") $(printf '%q' "${BACKUP_RETENTION_DAYS}") $(printf '%q' "${BACKUP_PULL_PUBLIC_KEY}") $(printf '%q' "${BACKUP_PULL_FROM}")" <<'REMOTE'
set -euo pipefail

TARGET_USER="$1"
BACKUP_AGE_RECIPIENT="$2"
BACKUP_RETENTION_DAYS="$3"
BACKUP_PULL_PUBLIC_KEY="$4"
BACKUP_PULL_FROM="$5"

log() {
  printf '[backup-setup] %s\n' "$*"
}

root_exec() {
  local cmd="$1"
  if [[ "$(id -u)" -eq 0 ]]; then
    bash -lc "${cmd}"
  else
    sudo bash -lc "${cmd}"
  fi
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
if [[ ! "${BACKUP_AGE_RECIPIENT}" =~ ^age1[ac-hj-np-z02-9]+$ ]]; then
  echo "Invalid age recipient" >&2
  exit 2
fi
if [[ ! "${BACKUP_RETENTION_DAYS}" =~ ^[0-9]+$ || "${BACKUP_RETENTION_DAYS}" == "0" ]]; then
  echo "Invalid backup retention days" >&2
  exit 2
fi

if [[ "$(id -u)" -ne 0 ]] && ! sudo -n true >/dev/null 2>&1; then
  echo "Need root login or passwordless sudo for backup setup." >&2
  exit 2
fi

log "Installing backup packages"
root_exec "apt-get update -y"
root_exec "DEBIAN_FRONTEND=noninteractive apt-get install -y age tar gzip findutils coreutils rsync acl auditd"

log "Writing backup recipient"
root_exec "mkdir -p /etc/openclaw-vps-bootstrap"
write_root_file "/etc/openclaw-vps-bootstrap/backup.pub" "${BACKUP_AGE_RECIPIENT}"
root_exec "chmod 644 /etc/openclaw-vps-bootstrap/backup.pub && chown root:root /etc/openclaw-vps-bootstrap/backup.pub"

log "Installing encrypted backup script"
BACKUP_SCRIPT="$(cat <<'SCRIPT'
#!/usr/bin/env bash
set -euo pipefail
umask 077

TARGET_USER="__TARGET_USER__"
RETENTION_DAYS="__RETENTION_DAYS__"
BACKUP_DIR="/var/backups/openclaw"
RECIPIENT_FILE="/etc/openclaw-vps-bootstrap/backup.pub"
TS="$(date -u +%Y%m%d_%H%M%S)"
OUT="${BACKUP_DIR}/openclaw_${TS}.tar.gz.age"
MANIFEST="$(mktemp)"

cleanup() {
  rm -f "${MANIFEST}"
}
trap cleanup EXIT

mkdir -p "${BACKUP_DIR}"
chmod 750 "${BACKUP_DIR}"

{
  echo "created_at=$(date -u +%FT%TZ)"
  echo "host=$(hostname)"
  echo "target_user=${TARGET_USER}"
  echo "includes=.openclaw/openclaw.json,.openclaw/.env,.openclaw/credentials,.openclaw/agents,.config/systemd/user"
  echo "excludes=logs,cache,tmp,sessions"
} > "${MANIFEST}"

# Backup stream contract: tar ... | age -R with no plaintext tarball on disk.
tar --ignore-failed-read -czf - \
  -C "/home/${TARGET_USER}" \
    .openclaw/openclaw.json \
    .openclaw/.env \
    .openclaw/credentials \
    .openclaw/agents \
    .config/systemd/user \
  -C "$(dirname "${MANIFEST}")" "$(basename "${MANIFEST}")" \
  | age -R "${RECIPIENT_FILE}" > "${OUT}"

chmod 600 "${OUT}"
find "${BACKUP_DIR}" -name 'openclaw_*.tar.gz.age' -mtime +"${RETENTION_DAYS}" -delete
echo "[$(date -u +%FT%TZ)] backup OK: ${OUT} ($(stat -c%s "${OUT}") bytes)"
SCRIPT
)"
BACKUP_SCRIPT="${BACKUP_SCRIPT//__TARGET_USER__/${TARGET_USER}}"
BACKUP_SCRIPT="${BACKUP_SCRIPT//__RETENTION_DAYS__/${BACKUP_RETENTION_DAYS}}"
write_root_file "/usr/local/bin/openclaw-vps-backup.sh" "${BACKUP_SCRIPT}"
root_exec "chmod 700 /usr/local/bin/openclaw-vps-backup.sh && chown root:root /usr/local/bin/openclaw-vps-backup.sh"

log "Configuring backup cron and logs"
CRON_CONF="$(cat <<EOF
# Daily encrypted OpenClaw backup at 03:00 UTC
0 3 * * * root /usr/local/bin/openclaw-vps-backup.sh >> /var/log/openclaw-vps-backup.log 2>&1
EOF
)"
write_root_file "/etc/cron.d/openclaw-vps-backup" "${CRON_CONF}"
root_exec "chmod 644 /etc/cron.d/openclaw-vps-backup"

LOGROTATE_CONF="$(cat <<'EOF'
/var/log/openclaw-vps-backup.log /var/log/openclaw-vps-health.log {
    weekly
    rotate 8
    compress
    missingok
    notifempty
}
EOF
)"
write_root_file "/etc/logrotate.d/openclaw-vps" "${LOGROTATE_CONF}"

AUDIT_RULES="$(cat <<EOF
-w /etc/openclaw-vps-bootstrap/backup.pub -p wa -k openclaw_backup_key
-w /usr/local/bin/openclaw-vps-backup.sh -p wa -k openclaw_backup_script
-w /home/${TARGET_USER}/.openclaw/openclaw.json -p wa -k openclaw_config
-w /home/${TARGET_USER}/.openclaw/.env -p wa -k openclaw_env
-w /home/${TARGET_USER}/.openclaw/credentials/ -p wa -k openclaw_credentials
EOF
)"
write_root_file "/etc/audit/rules.d/openclaw-vps.rules" "${AUDIT_RULES}"
root_exec "augenrules --load >/dev/null 2>&1 || true"

if [[ -n "${BACKUP_PULL_PUBLIC_KEY}" ]]; then
  log "Configuring restricted backup-pull user"
  if ! id backup-pull >/dev/null 2>&1; then
    root_exec "useradd -r -m -s /usr/sbin/nologin backup-pull"
  fi
  root_exec "mkdir -p /home/backup-pull/.ssh /var/backups/openclaw"
  root_exec "chown root:backup-pull /var/backups/openclaw && chmod 750 /var/backups/openclaw"
  root_exec "setfacl -m u:backup-pull:rx /var/backups/openclaw || true"
  FROM_PART=""
  if [[ -n "${BACKUP_PULL_FROM}" ]]; then
    FROM_PART="from=\"${BACKUP_PULL_FROM}\","
  fi
  AUTH_LINE="${FROM_PART}command=\"rsync --server --sender -vlogDtprze.iLsfxC . /var/backups/openclaw/\",restrict,no-pty,no-agent-forwarding,no-port-forwarding ${BACKUP_PULL_PUBLIC_KEY}"
  write_root_file "/home/backup-pull/.ssh/authorized_keys" "${AUTH_LINE}"
  root_exec "chown -R backup-pull:backup-pull /home/backup-pull/.ssh && chmod 700 /home/backup-pull/.ssh && chmod 600 /home/backup-pull/.ssh/authorized_keys"
fi

log "Backup setup complete"
REMOTE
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
OPENCLAW_BOOTSTRAP_SSH_PORT=${BOOTSTRAP_SSH_PORT}
OPENCLAW_TARGET_USER=${TARGET_USER}
OPENCLAW_TARGET_AUTHORIZED_KEYS_FILE=${TARGET_AUTHORIZED_KEYS_FILE}
OPENCLAW_TARGET_USER_SUDO=${TARGET_USER_SUDO}
OPENCLAW_SSH_PORT=${SSH_PORT}
OPENCLAW_GATEWAY_PORT=${GATEWAY_PORT}
OPENCLAW_INSTALL_TAILSCALE=${INSTALL_TAILSCALE}
OPENCLAW_ENABLE_TAILSCALE_SERVE=${ENABLE_TAILSCALE_SERVE}
OPENCLAW_KEEP_ROOT_SSH_KEYS=${KEEP_ROOT_SSH_KEYS}
OPENCLAW_INSTALL_METHOD=${INSTALL_METHOD}
OPENCLAW_BACKUP_AGE_RECIPIENT=${BACKUP_AGE_RECIPIENT}
OPENCLAW_BACKUP_RETENTION_DAYS=${BACKUP_RETENTION_DAYS}
EOF

  chmod 600 "${LOCAL_CONFIG_PATH}" 2>/dev/null || true

  cat <<EOF
Client profile saved:
  ${LOCAL_CONFIG_PATH}

Next steps (one-time):
1) Ensure SSH alias exists in ~/.ssh/config, e.g.

   Host ${HOST_ALIAS}
       HostName YOUR_VPS_IP
       Port ${BOOTSTRAP_SSH_PORT}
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
  echo "OPENCLAW_BOOTSTRAP_SSH_PORT=${BOOTSTRAP_SSH_PORT}"
  echo "OPENCLAW_TARGET_USER=${TARGET_USER}"
  echo "OPENCLAW_TARGET_AUTHORIZED_KEYS_FILE=${TARGET_AUTHORIZED_KEYS_FILE:-<unset>}"
  echo "OPENCLAW_TARGET_USER_SUDO=${TARGET_USER_SUDO}"
  echo "OPENCLAW_SSH_PORT=${SSH_PORT}"
  echo "OPENCLAW_GATEWAY_PORT=${GATEWAY_PORT}"
  echo "OPENCLAW_BACKUP_AGE_RECIPIENT=$([[ -n "${BACKUP_AGE_RECIPIENT}" ]] && echo '<configured>' || echo '<unset>')"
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
  bootstrap ssh port       : ${BOOTSTRAP_SSH_PORT}
  target ssh port          : ${SSH_PORT}
  target user              : ${TARGET_USER}
  target authorized_keys   : ${TARGET_AUTHORIZED_KEYS_FILE:-<not configured>}
  target sudo              : ${TARGET_USER_SUDO}
  gateway port             : ${GATEWAY_PORT}
  install tailscale        : ${INSTALL_TAILSCALE}
  enable tailscale serve   : ${ENABLE_TAILSCALE_SERVE}
  keep root ssh keys       : ${KEEP_ROOT_SSH_KEYS}
  install method           : ${INSTALL_METHOD}
  backup age recipient     : $([[ -n "${BACKUP_AGE_RECIPIENT}" ]] && echo '<configured>' || echo '<not configured>')
  backup retention days    : ${BACKUP_RETENTION_DAYS}

What apply does:
  1) Install base packages (ufw, fail2ban, jq, curl, etc.)
  2) Ensure target user exists and install target SSH keys if provided
  3) Apply SSH hardening on ${SSH_PORT} (publickey only)
  4) Configure UFW + fail2ban for SSH
  5) Install OpenClaw and configure loopback gateway on ${GATEWAY_PORT}
  6) Install and start tailscaled (optional)
  7) Configure encrypted age backups if OPENCLAW_BACKUP_AGE_RECIPIENT is set
  8) Keep root key fallback unless disabled
EOF
}

cmd_apply() {
  local target_authorized_keys_b64=""

  if [[ -n "${TARGET_AUTHORIZED_KEYS_FILE}" ]]; then
    target_authorized_keys_b64="$(encode_file_base64 "${TARGET_AUTHORIZED_KEYS_FILE}")"
  fi

  if [[ "${KEEP_ROOT_SSH_KEYS}" != "1" && -z "${target_authorized_keys_b64}" ]]; then
    echo "Refusing to disable root fallback without OPENCLAW_TARGET_AUTHORIZED_KEYS_FILE." >&2
    echo "Set OPENCLAW_KEEP_ROOT_SSH_KEYS=1 or provide target user authorized_keys." >&2
    exit 2
  fi

  ssh "${SSH_OPTS[@]}" "${HOST_ALIAS}" "bash -s -- $(printf '%q' "${TARGET_USER}") $(printf '%q' "${SSH_PORT}") $(printf '%q' "${GATEWAY_PORT}") $(printf '%q' "${INSTALL_TAILSCALE}") $(printf '%q' "${ENABLE_TAILSCALE_SERVE}") $(printf '%q' "${KEEP_ROOT_SSH_KEYS}") $(printf '%q' "${INSTALL_METHOD}") $(printf '%q' "${target_authorized_keys_b64}") $(printf '%q' "${TARGET_USER_SUDO}") $(printf '%q' "${BACKUP_AGE_RECIPIENT}") $(printf '%q' "${BACKUP_RETENTION_DAYS}")" <<'REMOTE'
set -euo pipefail

TARGET_USER="$1"
SSH_PORT="$2"
GATEWAY_PORT="$3"
INSTALL_TAILSCALE="$4"
ENABLE_TAILSCALE_SERVE="$5"
KEEP_ROOT_SSH_KEYS="$6"
INSTALL_METHOD="$7"
TARGET_AUTHORIZED_KEYS_B64="$8"
TARGET_USER_SUDO="$9"
BACKUP_AGE_RECIPIENT="${10}"
BACKUP_RETENTION_DAYS="${11}"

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
root_exec "DEBIAN_FRONTEND=noninteractive apt-get install -y ca-certificates curl gnupg lsb-release software-properties-common jq ufw fail2ban git unzip zip python3 age rsync acl auditd unattended-upgrades"

log "Ensuring target user exists"
if ! id "${TARGET_USER}" >/dev/null 2>&1; then
  root_exec "adduser --disabled-password --gecos '' ${TARGET_USER}"
fi
root_exec "passwd -l ${TARGET_USER} >/dev/null 2>&1 || true"
if [[ -n "${TARGET_AUTHORIZED_KEYS_B64}" ]]; then
  log "Installing target user authorized_keys"
  root_exec "install -d -m 700 -o ${TARGET_USER} -g ${TARGET_USER} /home/${TARGET_USER}/.ssh"
  root_exec "printf '%s' '${TARGET_AUTHORIZED_KEYS_B64}' | base64 -d > /home/${TARGET_USER}/.ssh/authorized_keys"
  root_exec "chown ${TARGET_USER}:${TARGET_USER} /home/${TARGET_USER}/.ssh/authorized_keys && chmod 600 /home/${TARGET_USER}/.ssh/authorized_keys"
fi
if [[ "${TARGET_USER_SUDO}" == "1" ]]; then
  log "Adding target user to sudo group because OPENCLAW_TARGET_USER_SUDO=1"
  root_exec "usermod -aG sudo ${TARGET_USER}"
fi

log "Applying SSH hardening"
root_exec "install -d -m 700 /var/backups/openclaw-bootstrap"
root_exec "cp -a /etc/ssh/sshd_config /var/backups/openclaw-bootstrap/sshd_config.$(date -u +%Y%m%d_%H%M%S) 2>/dev/null || true"
root_exec "cp -a /etc/ssh/sshd_config.d /var/backups/openclaw-bootstrap/sshd_config.d.$(date -u +%Y%m%d_%H%M%S) 2>/dev/null || true"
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
root_exec "systemctl restart ssh || systemctl restart sshd"
if root_exec "systemctl list-unit-files 2>/dev/null | grep -q '^ssh.socket'"; then
  root_exec "systemctl restart ssh.socket"
fi

log "Configuring firewall and fail2ban"
root_exec "ufw allow ${SSH_PORT}/tcp comment 'SSH OpenClaw'"
root_exec "ufw allow in on tailscale0 comment 'Tailscale overlay'"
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
    except Exception as exc:
        raise SystemExit(f'invalid existing OpenClaw config, refusing overwrite: {exc}')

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
target_exec "export PATH=\"\$HOME/.local/bin:\$PATH\"; command -v openclaw >/dev/null"
target_exec "export PATH=\"\$HOME/.local/bin:\$PATH\"; openclaw gateway install --force --runtime node"
target_exec "export PATH=\"\$HOME/.local/bin:\$PATH\"; openclaw gateway restart"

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

if [[ -n "${BACKUP_AGE_RECIPIENT}" ]]; then
  log "Configuring encrypted backup recipient and cron"
  root_exec "mkdir -p /etc/openclaw-vps-bootstrap"
  write_root_file "/etc/openclaw-vps-bootstrap/backup.pub" "${BACKUP_AGE_RECIPIENT}"
  root_exec "chmod 644 /etc/openclaw-vps-bootstrap/backup.pub && chown root:root /etc/openclaw-vps-bootstrap/backup.pub"
  BACKUP_SCRIPT="$(cat <<SCRIPT
#!/usr/bin/env bash
set -euo pipefail
umask 077
TARGET_USER="${TARGET_USER}"
RETENTION_DAYS="${BACKUP_RETENTION_DAYS}"
BACKUP_DIR="/var/backups/openclaw"
RECIPIENT_FILE="/etc/openclaw-vps-bootstrap/backup.pub"
TS="\$(date -u +%Y%m%d_%H%M%S)"
OUT="\${BACKUP_DIR}/openclaw_\${TS}.tar.gz.age"
MANIFEST="\$(mktemp)"
trap 'rm -f "\${MANIFEST}"' EXIT
mkdir -p "\${BACKUP_DIR}"
chmod 750 "\${BACKUP_DIR}"
{
  echo "created_at=\$(date -u +%FT%TZ)"
  echo "host=\$(hostname)"
  echo "target_user=\${TARGET_USER}"
  echo "includes=.openclaw/openclaw.json,.openclaw/.env,.openclaw/credentials,.openclaw/agents,.config/systemd/user"
} > "\${MANIFEST}"
# Backup stream contract: tar ... | age -R with no plaintext tarball on disk.
tar --ignore-failed-read -czf - -C "/home/\${TARGET_USER}" .openclaw/openclaw.json .openclaw/.env .openclaw/credentials .openclaw/agents .config/systemd/user -C "\$(dirname "\${MANIFEST}")" "\$(basename "\${MANIFEST}")" | age -R "\${RECIPIENT_FILE}" > "\${OUT}"
chmod 600 "\${OUT}"
find "\${BACKUP_DIR}" -name 'openclaw_*.tar.gz.age' -mtime +"\${RETENTION_DAYS}" -delete
echo "[\$(date -u +%FT%TZ)] backup OK: \${OUT} (\$(stat -c%s "\${OUT}") bytes)"
SCRIPT
)"
  write_root_file "/usr/local/bin/openclaw-vps-backup.sh" "${BACKUP_SCRIPT}"
  root_exec "chmod 700 /usr/local/bin/openclaw-vps-backup.sh && chown root:root /usr/local/bin/openclaw-vps-backup.sh"
  CRON_CONF="$(cat <<EOF
# Daily encrypted OpenClaw backup at 03:00 UTC
0 3 * * * root /usr/local/bin/openclaw-vps-backup.sh >> /var/log/openclaw-vps-backup.log 2>&1
EOF
)"
  write_root_file "/etc/cron.d/openclaw-vps-backup" "${CRON_CONF}"
  root_exec "chmod 644 /etc/cron.d/openclaw-vps-backup"
fi

log "Bootstrap applied"
REMOTE

  if [[ "${BOOTSTRAP_SSH_PORT}" != "${SSH_PORT}" ]]; then
    echo "Bootstrap completed over port ${BOOTSTRAP_SSH_PORT}."
    echo "Verify the hardened SSH path before closing any provider console:"
    echo "  ssh -p ${SSH_PORT} ${HOST_ALIAS} 'echo hardened-ssh-ok'"
  fi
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
" | redact_stream
}

cmd_backup_plan() {
  cat <<EOF
Encrypted backup plan:
  host alias               : ${HOST_ALIAS}
  ssh port used now        : ${BOOTSTRAP_SSH_PORT}
  target user              : ${TARGET_USER}
  backup directory         : /var/backups/openclaw
  backup script            : /usr/local/bin/openclaw-vps-backup.sh
  backup cron              : /etc/cron.d/openclaw-vps-backup
  retention days           : ${BACKUP_RETENTION_DAYS}
  age recipient            : $([[ -n "${BACKUP_AGE_RECIPIENT}" ]] && echo '<configured>' || echo '<not configured>')
  restricted backup-pull   : $([[ -n "${BACKUP_PULL_PUBLIC_KEY}" ]] && echo '<configured>' || echo '<not configured>')

Backup includes:
  - /home/${TARGET_USER}/.openclaw/openclaw.json
  - /home/${TARGET_USER}/.openclaw/.env
  - /home/${TARGET_USER}/.openclaw/credentials
  - /home/${TARGET_USER}/.openclaw/agents/*/agent/auth-profiles.json
  - /home/${TARGET_USER}/.config/systemd/user

The private age identity must stay local and must never be copied to the VPS or this repository.
EOF
}

cmd_backup_setup() {
  remote_install_backup
}

cmd_backup_run() {
  remote_bash "
set -euo pipefail
if [[ ! -x /usr/local/bin/openclaw-vps-backup.sh ]]; then
  echo 'backup script missing; run backup-setup first' >&2
  exit 2
fi
sudo /usr/local/bin/openclaw-vps-backup.sh
" | redact_stream
}

cmd_backup_status() {
  remote_bash "
set -euo pipefail
echo '== backup config =='
test -r /etc/openclaw-vps-bootstrap/backup.pub && echo 'age recipient: configured' || echo 'age recipient: missing'
test -x /usr/local/bin/openclaw-vps-backup.sh && echo 'backup script: installed' || echo 'backup script: missing'
test -f /etc/cron.d/openclaw-vps-backup && echo 'backup cron: installed' || echo 'backup cron: missing'
echo
echo '== recent backups =='
ls -lh /var/backups/openclaw/openclaw_*.tar.gz.age 2>/dev/null | tail -10 || echo 'no encrypted backups found'
echo
echo '== recent log =='
tail -20 /var/log/openclaw-vps-backup.log 2>/dev/null || echo 'no backup log found'
" | redact_stream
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
  backup-plan) cmd_backup_plan ;;
  backup-setup) cmd_backup_setup ;;
  backup-run) cmd_backup_run ;;
  backup-status) cmd_backup_status ;;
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
