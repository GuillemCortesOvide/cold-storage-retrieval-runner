#!/usr/bin/env bash
#
# status.sh - retrieval progress across every tenant with a manifest
#
# Read-only. Safe to run at any time, including while retrieve.sh is working.
#
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

if [[ -f "${SCRIPT_DIR}/config.sh" ]]; then
  # shellcheck source=/dev/null
  source "${SCRIPT_DIR}/config.sh"
else
  echo "No config.sh found. Copy config.example.sh to config.sh and edit it." >&2
  exit 1
fi

cd "${WORK_DIR}" || { echo "WORK_DIR does not exist: ${WORK_DIR}" >&2; exit 1; }

if [[ -t 1 ]]; then
  GREEN=$'\033[0;32m'; YELLOW=$'\033[1;33m'; GREY=$'\033[0;90m'
  BOLD=$'\033[1m'; RESET=$'\033[0m'
else
  GREEN=''; YELLOW=''; GREY=''; BOLD=''; RESET=''
fi

count_files() { find "$1" -type f 2>/dev/null | wc -l; }

echo "${BOLD}RETRIEVAL STATUS - $(date)${RESET}"
echo

shopt -s nullglob
found=0
for csv in "${MANIFEST_DIR}"/*"${MANIFEST_SUFFIX}"; do
  found=1
  tenant="$(basename "${csv}" "${MANIFEST_SUFFIX}")"
  total="$(wc -l < "${csv}")"

  if [[ -d "${OUTPUT_DIR}/${tenant}" ]]; then
    printf '%sDONE%s     %-20s %s files in output\n' \
      "${GREEN}" "${RESET}" "${tenant}" "$(count_files "${OUTPUT_DIR}/${tenant}")"
    continue
  fi

  downloaded="$(count_files "${DOWNLOAD_DIR}/${tenant}")"
  if [[ ${downloaded} -gt 0 ]]; then
    pct=0
    [[ ${total} -gt 0 ]] && pct=$(( downloaded * 100 / total ))
    filled=$(( pct / 5 )); empty=$(( 20 - filled ))
    bar=''
    [[ ${filled} -gt 0 ]] && bar="$(printf '%0.s#' $(seq 1 ${filled}))"
    [[ ${empty}  -gt 0 ]] && bar+="$(printf '%0.s-' $(seq 1 ${empty}))"
    printf '%sRUNNING%s  %-20s [%s] %3d%% | %d/%d\n' \
      "${YELLOW}" "${RESET}" "${tenant}" "${bar}" "${pct}" "${downloaded}" "${total}"
  else
    printf '%sPENDING%s  %-20s %s archives\n' \
      "${GREY}" "${RESET}" "${tenant}" "${total}"
  fi
done
shopt -u nullglob

[[ ${found} -eq 0 ]] && echo "  no manifests found in ${MANIFEST_DIR}"

echo
echo "${BOLD}Active retrieval processes${RESET}"
if pgrep -af "${RETRIEVE_CMD%% *}" 2>/dev/null | grep -v pgrep; then :; else echo "  none"; fi
