#!/usr/bin/env bash
#
# retrieve.sh - bulk cold storage retrieval runner
#
# Restores archives for one or more tenants, sequentially, retrying each
# tenant until it succeeds or the retry budget runs out. Prints a live
# progress bar per tenant and a summary at the end.
#
# Usage:
#   ./retrieve.sh <tenant-id> [tenant-id ...]
#   ./retrieve.sh --file tenants.txt
#   ./retrieve.sh                          list tenants with a manifest
#
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# --- configuration --------------------------------------------------------
if [[ -f "${SCRIPT_DIR}/config.sh" ]]; then
  # shellcheck source=/dev/null
  source "${SCRIPT_DIR}/config.sh"
else
  echo "No config.sh found. Copy config.example.sh to config.sh and edit it." >&2
  exit 1
fi

cd "${WORK_DIR}" || { echo "WORK_DIR does not exist: ${WORK_DIR}" >&2; exit 1; }

# --- colors (disabled when not a terminal) --------------------------------
if [[ -t 1 ]]; then
  GREEN=$'\033[0;32m'; RED=$'\033[0;31m'; YELLOW=$'\033[1;33m'
  CYAN=$'\033[0;36m';  BOLD=$'\033[1m';   RESET=$'\033[0m'
else
  GREEN=''; RED=''; YELLOW=''; CYAN=''; BOLD=''; RESET=''
fi

manifest_for() { printf '%s/%s%s' "${MANIFEST_DIR}" "$1" "${MANIFEST_SUFFIX}"; }

list_tenants() {
  echo "${BOLD}Tenants with a manifest:${RESET}"
  shopt -s nullglob
  local found=0
  for csv in "${MANIFEST_DIR}"/*"${MANIFEST_SUFFIX}"; do
    local id count
    id="$(basename "${csv}" "${MANIFEST_SUFFIX}")"
    count="$(wc -l < "${csv}")"
    printf '  %s  (%s archives)\n' "${id}" "${count}"
    found=1
  done
  shopt -u nullglob
  [[ ${found} -eq 0 ]] && echo "  none found in ${MANIFEST_DIR}"
  echo
  echo "Usage: $0 <tenant-id> [tenant-id ...]"
  echo "       $0 --file tenants.txt"
}

progress_bar() {
  local done=$1 total=$2 pct=0 filled empty
  [[ ${total} -gt 0 ]] && pct=$(( done * 100 / total ))
  filled=$(( pct / 5 ))
  empty=$(( 20 - filled ))
  printf '\r  ['
  [[ ${filled} -gt 0 ]] && printf '%0.s#' $(seq 1 ${filled})
  [[ ${empty}  -gt 0 ]] && printf '%0.s-' $(seq 1 ${empty})
  printf '] %3d%% | %d/%d' "${pct}" "${done}" "${total}"
}

# --- collect tenant ids ---------------------------------------------------
TENANTS=()

if [[ $# -eq 0 ]]; then
  list_tenants
  exit 0
fi

if [[ "$1" == "--file" ]]; then
  FILE="${2:-}"
  if [[ -z "${FILE}" || ! -f "${FILE}" ]]; then
    echo "${RED}ERROR: file not found: ${FILE:-<none given>}${RESET}" >&2
    exit 1
  fi
  while IFS= read -r line; do
    line="${line%%#*}"                      # strip comments
    line="$(echo "${line}" | xargs || true)" # trim
    [[ -n "${line}" ]] && TENANTS+=("${line}")
  done < "${FILE}"
else
  TENANTS=("$@")
fi

if [[ ${#TENANTS[@]} -eq 0 ]]; then
  echo "${RED}ERROR: no tenant ids given.${RESET}" >&2
  exit 1
fi

mkdir -p "${LOG_DIR}"

# --- validate -------------------------------------------------------------
echo
echo "${BOLD}COLD STORAGE RETRIEVAL - $(date '+%Y-%m-%d %H:%M')${RESET}"
echo "  Tenants requested: ${BOLD}${#TENANTS[@]}${RESET}"
echo

VALID=()
for id in "${TENANTS[@]}"; do
  csv="$(manifest_for "${id}")"
  if [[ ! -f "${csv}" ]]; then
    echo "  ${RED}x ${id}  no manifest at ${csv}, skipping${RESET}"
  else
    echo "  ${GREEN}+ ${id}  $(wc -l < "${csv}") archives${RESET}"
    VALID+=("${id}")
  fi
done

if [[ ${#VALID[@]} -eq 0 ]]; then
  echo
  echo "${RED}No tenants with a usable manifest. Aborting.${RESET}" >&2
  exit 1
fi

echo
echo "  Processing ${BOLD}${#VALID[@]}${RESET} tenant(s) sequentially"
echo

# --- run ------------------------------------------------------------------
DONE=0
FAILED=0
FAILED_IDS=()
START_ALL=$(date +%s)

for tenant in "${VALID[@]}"; do
  csv="$(manifest_for "${tenant}")"
  total="$(wc -l < "${csv}")"
  log_file="${LOG_DIR}/${tenant}.log"
  start_t=$(date +%s)

  echo "${CYAN}--------------------------------------------------${RESET}"
  echo "${CYAN} Tenant  : ${BOLD}${tenant}${RESET}"
  echo "${CYAN} Archives: ${total}   Log: ${log_file}${RESET}"
  echo "${CYAN} Started : $(date)${RESET}"
  echo "${CYAN}--------------------------------------------------${RESET}"

  success=false
  for attempt in $(seq 1 "${MAX_RETRIES}"); do
    echo "  ${YELLOW}Attempt ${attempt}/${MAX_RETRIES} - $(date '+%H:%M:%S')${RESET}"

    # shellcheck disable=SC2086
    ${RETRIEVE_CMD} "${tenant}" "${csv}" >> "${log_file}" 2>&1 &
    pid=$!

    while kill -0 "${pid}" 2>/dev/null; do
      downloaded="$(find "${DOWNLOAD_DIR}/${tenant}" -type f 2>/dev/null | wc -l)"
      progress_bar "${downloaded}" "${total}"
      sleep "${POLL_INTERVAL}"
    done

    exit_code=0
    wait "${pid}" || exit_code=$?
    echo

    if [[ ${exit_code} -eq 0 ]]; then
      success=true
      break
    fi

    if [[ ${attempt} -lt ${MAX_RETRIES} ]]; then
      echo "  ${YELLOW}Exited ${exit_code}. Retrying in ${RETRY_DELAY}s${RESET}"
      sleep "${RETRY_DELAY}"
    fi
  done

  elapsed=$(( $(date +%s) - start_t ))
  if ${success}; then
    printf '  %sCOMPLETED %s - %dm %ds%s\n\n' \
      "${GREEN}" "${tenant}" $(( elapsed / 60 )) $(( elapsed % 60 )) "${RESET}"
    DONE=$(( DONE + 1 ))
  else
    printf '  %sFAILED %s after %d attempts - %dm %ds%s\n\n' \
      "${RED}" "${tenant}" "${MAX_RETRIES}" $(( elapsed / 60 )) $(( elapsed % 60 )) "${RESET}"
    FAILED=$(( FAILED + 1 ))
    FAILED_IDS+=("${tenant}")
  fi
done

# --- summary --------------------------------------------------------------
total_elapsed=$(( $(date +%s) - START_ALL ))
echo "${BOLD}=================== SUMMARY ===================${RESET}"
printf '  Completed : %s%d%s\n' "${GREEN}" "${DONE}" "${RESET}"
printf '  Failed    : %s%d%s\n' "${RED}" "${FAILED}" "${RESET}"
printf '  Total time: %dm %ds\n' $(( total_elapsed / 60 )) $(( total_elapsed % 60 ))
printf '  Logs      : %s/%s\n' "${WORK_DIR}" "${LOG_DIR}"
if [[ ${FAILED} -gt 0 ]]; then
  printf '  Retry with: %s --file <(printf "%%s\\n" %s)\n' "$0" "${FAILED_IDS[*]}"
fi
echo "${BOLD}===============================================${RESET}"

[[ ${FAILED} -eq 0 ]] || exit 1
