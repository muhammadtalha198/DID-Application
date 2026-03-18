#!/usr/bin/env bash

set -euo pipefail

_return_or_exit() {
  local code="$1"
  # If this script is sourced (as in createChannel.sh), "return" is required.
  if [ "${BASH_SOURCE[0]}" != "$0" ]; then
    return "${code}"
  fi
  exit "${code}"
}

main() {
  local CHANNEL_NAME="${1:-}"
  if [ -z "${CHANNEL_NAME}" ]; then
    echo "Usage: $0 <channel_name>" >&2
    _return_or_exit 1
  fi

  source "$(dirname "$0")/../.env"
  . "$(dirname "$0")/envVar.sh"

  local OSNADMIN_BIN="${OSNADMIN_BIN:-osnadmin}"

  local ORDERER_ADMIN_TLS_SIGN_CERT="${PWD}/organizations/ordererOrganizations/example.com/orderers/orderer.example.com/tls/server.crt"
  local ORDERER_ADMIN_TLS_PRIVATE_KEY="${PWD}/organizations/ordererOrganizations/example.com/orderers/orderer.example.com/tls/server.key"

  if ! command -v "${OSNADMIN_BIN}" >/dev/null 2>&1; then
    fatalln "osnadmin not found in PATH. Add fabric-samples/bin to PATH."
  fi

  local tmp_out
  tmp_out="$(mktemp)"
  set +e
  ${OSNADMIN_BIN} channel join \
    --channelID "${CHANNEL_NAME}" \
    --config-block "./channel-artifacts/${CHANNEL_NAME}.block" \
    -o localhost:7053 \
    --ca-file "${ORDERER_CA}" \
    --client-cert "${ORDERER_ADMIN_TLS_SIGN_CERT}" \
    --client-key "${ORDERER_ADMIN_TLS_PRIVATE_KEY}" \
    >"${tmp_out}" 2>&1
  local rc=$?
  set -e

  cat "${tmp_out}" >> log.txt

  # If the channel is already joined, treat it as success (idempotent behavior).
  if [ "${rc}" -ne 0 ]; then
    if grep -qiE "channel already exists|cannot join: channel already exists|Status: 405" "${tmp_out}"; then
      rm -f "${tmp_out}"
      _return_or_exit 0
    fi
    cat "${tmp_out}" >&2
    rm -f "${tmp_out}"
    _return_or_exit "${rc}"
  fi

  rm -f "${tmp_out}"
  _return_or_exit 0
}

main "$@"