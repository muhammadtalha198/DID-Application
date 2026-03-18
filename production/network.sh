#!/usr/bin/env bash

set -euo pipefail

ROOTDIR="$(cd "$(dirname "$0")" && pwd)"
COMPOSE_FILE="${ROOTDIR}/compose/docker-compose.yaml"
ENV_FILE="${ROOTDIR}/.env"

if [ ! -f "${ENV_FILE}" ]; then
  echo "Missing ${ENV_FILE}" >&2
  exit 1
fi

# shellcheck disable=SC1091
source "${ENV_FILE}"

export PRODUCTION_HOME="${ROOTDIR}"
export FABRIC_CFG_PATH="${ROOTDIR}/config"

printHelp() {
  cat <<'EOF'
Usage:
  ./network.sh up [-g couchdb] [createChannel]
  ./network.sh createChannel
  ./network.sh deployCC [-c <channel>] -ccn <name> -ccp <path> -ccl <go|java|javascript|typescript> [-ccv <version>] [-ccs <sequence>]
  ./network.sh down
  ./network.sh clean
  ./network.sh restart

Examples:
  ./network.sh up -g couchdb
  ./network.sh up -g couchdb createChannel
  ./network.sh createChannel
  ./network.sh deployCC -c didchannel -ccn basic -ccp ./chaincode/chaincode-go -ccl go
  ./network.sh down
  ./network.sh clean

Notes:
  - This production setup currently supports CouchDB only (compose includes couchdb0).
  - Fabric CLI binaries must be available in PATH (configtxgen, peer, osnadmin, fabric-ca-client).
    If you installed via fabric-samples script, run: export PATH=../bin:$PATH
EOF
}

requireBinaries() {
  local missing=0
  for bin in docker peer configtxgen osnadmin fabric-ca-client jq; do
    if ! command -v "$bin" >/dev/null 2>&1; then
      echo "Missing binary in PATH: $bin" >&2
      missing=1
    fi
  done
  if [ "$missing" -ne 0 ]; then
    echo "" >&2
    echo "Tip: from production/ run: export PATH=../bin:\$PATH" >&2
    exit 1
  fi
}

compose() {
  docker compose -f "${COMPOSE_FILE}" --env-file "${ENV_FILE}" "$@"
}

waitForCA() {
  local name="$1"
  local port="$2"
  local attempts="${3:-30}"
  local sleep_s="${4:-2}"

  echo "Waiting for ${name} to be ready on https://localhost:${port} ..."
  for i in $(seq 1 "${attempts}"); do
    # Use -k because TLS is enabled and we may not have CA cert on first check.
    if curl -k -s --connect-timeout 2 "https://localhost:${port}/cainfo" >/dev/null 2>&1; then
      echo "${name} is ready."
      return 0
    fi
    sleep "${sleep_s}"
  done

  echo "Timed out waiting for ${name} on port ${port}." >&2
  echo "Check logs: docker logs ${name}" >&2
  return 1
}

up() {
  local database="couchdb"

  while [ "$#" -gt 0 ]; do
    case "$1" in
      -g)
        database="${2:-}"
        shift 2
        ;;
      couchdb|leveldb)
        # allow 'up couchdb' style too
        database="$1"
        shift
        ;;
      createChannel)
        # handled later
        break
        ;;
      *)
        break
        ;;
    esac
  done

  if [ "${database}" != "couchdb" ]; then
    echo "Only couchdb is supported by this production compose. Got: ${database}" >&2
    exit 1
  fi

  requireBinaries

  echo "Bringing up CA containers..."
  compose up -d ca_org1 ca_orderer

  waitForCA "ca_org1" "${CA_ORG1_PORT}"
  waitForCA "ca_orderer" "${CA_ORDERER_PORT}"

  echo "Enrolling / registering identities..."
  (cd "${ROOTDIR}" && bash scripts/registerEnroll.sh)

  echo "Starting database + orderer + peer..."
  compose up -d couchdb0 orderer.example.com peer0.org1.example.com

  if [ "${1:-}" = "createChannel" ]; then
    shift
    createChannel
  fi

  echo "Done."
}

createChannel() {
  requireBinaries
  (cd "${ROOTDIR}" && bash scripts/createChannel.sh)
}

deployCC() {
  requireBinaries

  local channel="${CHANNEL_NAME}"
  local ccn=""
  local ccp=""
  local ccl=""
  local ccv="${CHAINCODE_VERSION:-1.0}"
  local ccs="${CHAINCODE_SEQUENCE:-1}"

  while [ "$#" -gt 0 ]; do
    case "$1" in
      -c)
        channel="${2:-}"; shift 2 ;;
      -ccn)
        ccn="${2:-}"; shift 2 ;;
      -ccp)
        ccp="${2:-}"; shift 2 ;;
      -ccl)
        ccl="${2:-}"; shift 2 ;;
      -ccv)
        ccv="${2:-}"; shift 2 ;;
      -ccs)
        ccs="${2:-}"; shift 2 ;;
      -h|--help)
        printHelp; exit 0 ;;
      *)
        echo "Unknown option: $1" >&2
        printHelp
        exit 1
        ;;
    esac
  done

  if [ -z "${ccn}" ] || [ -z "${ccp}" ] || [ -z "${ccl}" ]; then
    echo "deployCC requires: -ccn <name> -ccp <path> -ccl <lang>" >&2
    printHelp
    exit 1
  fi

  # Override .env-driven settings for this invocation only.
  (
    export CHANNEL_NAME="${channel}"
    export CHAINCODE_NAME="${ccn}"
    export CHAINCODE_PATH="${ccp}"
    export CHAINCODE_LANG="${ccl}"
    export CHAINCODE_VERSION="${ccv}"
    export CHAINCODE_SEQUENCE="${ccs}"
    cd "${ROOTDIR}"
    bash scripts/deployCC.sh
  )
}

down() {
  compose down
}

clean() {
  echo "Stopping containers and removing volumes..."
  compose down -v

  echo "Removing generated artifacts (channel blocks, anchor updates, logs)..."
  rm -f "${ROOTDIR}/log.txt" || true
  rm -f "${ROOTDIR}/channel-artifacts/"*.block || true
  rm -f "${ROOTDIR}/channel-artifacts/"*config*.json || true
  rm -f "${ROOTDIR}/channel-artifacts/"*anchors* || true
  rm -f "${ROOTDIR}/channel-artifacts/"*.pb || true
  rm -f "${ROOTDIR}/channel-artifacts/"*.tx || true

  echo "Removing generated org crypto (peerOrganizations/ordererOrganizations)..."
  rm -rf "${ROOTDIR}/organizations/peerOrganizations" "${ROOTDIR}/organizations/ordererOrganizations" || true

  echo "Done."
}

restart() {
  down
  up -g couchdb
}

MODE="${1:-}"
shift || true

case "${MODE}" in
  up) up "$@" ;;
  createChannel) createChannel "$@" ;;
  deployCC) deployCC "$@" ;;
  down) down "$@" ;;
  clean) clean "$@" ;;
  restart) restart "$@" ;;
  -h|--help|"") printHelp ;;
  *)
    echo "Unknown command: ${MODE}" >&2
    printHelp
    exit 1
    ;;
esac

