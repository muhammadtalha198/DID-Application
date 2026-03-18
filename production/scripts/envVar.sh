#!/usr/bin/env bash

# This file is called by createChannel.sh
# and deployCC.sh to set environment
# variables for the peer CLI tool.
# It tells peer CLI:
# → Which peer to connect to
# → Which certificates to use
# → Which MSP to use

# imports
. "$(dirname "$0")/utils.sh"

# Production home points to this production folder (absolute path)
PRODUCTION_HOME="${PRODUCTION_HOME:-$(cd "$(dirname "$0")/.." && pwd)}"

export CORE_PEER_TLS_ENABLED=true

# Orderer CA TLS certificate
# Used when sending transactions to orderer
export ORDERER_CA=${PRODUCTION_HOME}/organizations/ordererOrganizations/example.com/tlsca/tlsca.example.com-cert.pem

# Peer0 Org1 CA TLS certificate
# Used when connecting to peer0
export PEER0_ORG1_CA=${PRODUCTION_HOME}/organizations/peerOrganizations/org1.example.com/tlsca/tlsca.org1.example.com-cert.pem

# Set environment variables for peer org
# Called by createChannel.sh and deployCC.sh
# with argument 1 for Org1
setGlobals() {
  local USING_ORG=""
  if [ -z "${OVERRIDE_ORG:-}" ]; then
    USING_ORG=$1
  else
    USING_ORG="${OVERRIDE_ORG}"
  fi
  infoln "Using organization ${USING_ORG}"

  if [ $USING_ORG -eq 1 ]; then
    # Org1 settings
    # MSP ID must match configtx.yaml
    export CORE_PEER_LOCALMSPID=Org1MSP
    # TLS cert to verify peer0 identity
    export CORE_PEER_TLS_ROOTCERT_FILE=$PEER0_ORG1_CA
    # Admin cert to authorize operations
    export CORE_PEER_MSPCONFIGPATH=${PRODUCTION_HOME}/organizations/peerOrganizations/org1.example.com/users/Admin@org1.example.com/msp
    # peer0 address
    export CORE_PEER_ADDRESS=localhost:7051
  else
    errorln "ORG Unknown"
  fi

  if [ "${VERBOSE:-false}" = "true" ]; then
    env | grep CORE || true
  fi
}

# Helper function that sets peer connection
# parameters for chaincode operations
# Called by deployCC.sh
parsePeerConnectionParameters() {
  PEER_CONN_PARMS=()
  PEERS=""
  while [ "$#" -gt 0 ]; do
    setGlobals $1
    PEER="peer0.org$1"
    if [ -z "$PEERS" ]; then
      PEERS="$PEER"
    else
      PEERS="$PEERS $PEER"
    fi
    PEER_CONN_PARMS=("${PEER_CONN_PARMS[@]}" --peerAddresses $CORE_PEER_ADDRESS)
    CA=PEER0_ORG$1_CA
    TLSINFO=(--tlsRootCertFiles "${!CA}")
    PEER_CONN_PARMS=("${PEER_CONN_PARMS[@]}" "${TLSINFO[@]}")
    shift
  done
}

verifyResult() {
  if [ $1 -ne 0 ]; then
    fatalln "$2"
  fi
}