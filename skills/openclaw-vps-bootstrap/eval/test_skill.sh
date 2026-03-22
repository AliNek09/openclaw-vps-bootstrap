#!/usr/bin/env bash
set -euo pipefail

SKILL_DIR="$(cd "$(dirname "$0")/.." && pwd)"
REPO_DIR="$(cd "${SKILL_DIR}/../.." && pwd)"

PASS=0
FAIL=0
TOTAL=0

pass() { PASS=$((PASS+1)); TOTAL=$((TOTAL+1)); echo "  PASS: $1"; }
fail() { FAIL=$((FAIL+1)); TOTAL=$((TOTAL+1)); echo "  FAIL: $1"; }

echo "=== openclaw-vps-bootstrap eval ==="
echo "Skill dir: ${SKILL_DIR}"
echo

echo "-- Structure --"
[[ -f "${SKILL_DIR}/SKILL.md" ]] && pass "SKILL.md exists" || fail "SKILL.md missing"
[[ -f "${SKILL_DIR}/agents/openai.yaml" ]] && pass "agents/openai.yaml exists" || fail "agents/openai.yaml missing"
[[ -f "${SKILL_DIR}/scripts/oc_bootstrap.sh" ]] && pass "oc_bootstrap.sh exists" || fail "oc_bootstrap.sh missing"
[[ -f "${SKILL_DIR}/references/hybrid-baseline.md" ]] && pass "hybrid-baseline.md exists" || fail "hybrid-baseline.md missing"
[[ -f "${SKILL_DIR}/references/security-controls.md" ]] && pass "security-controls.md exists" || fail "security-controls.md missing"
[[ -f "${SKILL_DIR}/references/manual-followup.md" ]] && pass "manual-followup.md exists" || fail "manual-followup.md missing"

echo
echo "-- Script sanity --"
bash -n "${SKILL_DIR}/scripts/oc_bootstrap.sh" && pass "bash syntax ok" || fail "bash syntax failed"
USAGE="$(bash "${SKILL_DIR}/scripts/oc_bootstrap.sh" --help 2>&1 || true)"
echo "${USAGE}" | grep -q "init-client" && pass "usage contains init-client" || fail "missing init-client in usage"
echo "${USAGE}" | grep -q "client-status" && pass "usage contains client-status" || fail "missing client-status in usage"
echo "${USAGE}" | grep -q "preflight" && pass "usage contains preflight" || fail "missing preflight in usage"
echo "${USAGE}" | grep -q "apply" && pass "usage contains apply" || fail "missing apply in usage"
echo "${USAGE}" | grep -q "verify" && pass "usage contains verify" || fail "missing verify in usage"

if grep -nE 'source[[:space:]]+\.env|source[[:space:]]+"\$\{HOME\}/\.openclaw/\.env"' "${SKILL_DIR}/scripts/oc_bootstrap.sh" >/dev/null; then
  fail "script sources .env directly"
else
  pass "script parses .env safely"
fi

echo
echo "-- Security text checks --"
if grep -qiE 'do not install openclaw on (your )?personal (computer|pc|workstation)' "${REPO_DIR}/README.md"; then
  pass "README includes VPS-only warning"
else
  fail "README missing explicit VPS-only warning"
fi

for f in "${SKILL_DIR}/SKILL.md" "${SKILL_DIR}/scripts/oc_bootstrap.sh" "${REPO_DIR}/README.md"; do
  if grep -nE '\b([0-9]{1,3}\.){3}[0-9]{1,3}\b' "${f}" | grep -v '127.0.0.1' >/dev/null; then
    fail "$(basename "${f}") contains non-loopback hardcoded IPv4"
  else
    pass "$(basename "${f}") has no non-loopback hardcoded IPv4"
  fi
done

echo
echo "=== Results: ${PASS}/${TOTAL} passed, ${FAIL} failed ==="
[[ "${FAIL}" -eq 0 ]] && echo "ALL TESTS PASSED" || echo "SOME TESTS FAILED"
exit "${FAIL}"
