#!/usr/bin/env bash
#
# Copyright IBM Corp. All Rights Reserved.
#
# SPDX-License-Identifier: Apache-2.0
#

set -euo pipefail

PRODUCTION_HOME="${PRODUCTION_HOME:-$(cd "$(dirname "$0")/.." && pwd)}"

# import config update helpers (ported from test-network)
. "${PRODUCTION_HOME}/scripts/configUpdate.sh"


# NOTE: This requires jq and configtxlator for execution.
createAnchorPeerUpdate() {
  infoln "Fetching channel config for channel $CHANNEL_NAME"
  fetchChannelConfig "$ORG" "$CHANNEL_NAME" "${PRODUCTION_HOME}/channel-artifacts/${CORE_PEER_LOCALMSPID}config.json"

  infoln "Generating anchor peer update transaction for Org${ORG} on channel $CHANNEL_NAME"

  if [ $ORG -eq 1 ]; then
    HOST="peer0.org1.example.com"
    PORT=7051
  else
    errorln "Org${ORG} unknown"
  fi

  # Modify the configuration to append the anchor peer
  jq '.channel_group.groups.Application.groups.'${CORE_PEER_LOCALMSPID}'.values += {"AnchorPeers":{"mod_policy": "Admins","value":{"anchor_peers": [{"host": "'$HOST'","port": '$PORT'}]},"version": "0"}}' \
    "${PRODUCTION_HOME}/channel-artifacts/${CORE_PEER_LOCALMSPID}config.json" \
    > "${PRODUCTION_HOME}/channel-artifacts/${CORE_PEER_LOCALMSPID}modified_config.json"
  res=$?
  verifyResult $res "Channel configuration update for anchor peer failed, make sure you have jq installed"
  

  # Compute a config update, based on the differences between 
  # {orgmsp}config.json and {orgmsp}modified_config.json, write
  # it as a transaction to {orgmsp}anchors.tx
  set +e
  createConfigUpdate \
    "${CHANNEL_NAME}" \
    "${PRODUCTION_HOME}/channel-artifacts/${CORE_PEER_LOCALMSPID}config.json" \
    "${PRODUCTION_HOME}/channel-artifacts/${CORE_PEER_LOCALMSPID}modified_config.json" \
    "${PRODUCTION_HOME}/channel-artifacts/${CORE_PEER_LOCALMSPID}anchors.tx" \
    2>anchor_update.err
  res=$?
  set -e

  if grep -qi "no differences detected" anchor_update.err; then
    successln "Anchor peer already set for org '$CORE_PEER_LOCALMSPID' on channel '$CHANNEL_NAME'"
    # Remove any stale tx file from previous runs so we don't attempt an update.
    rm -f "${PRODUCTION_HOME}/channel-artifacts/${CORE_PEER_LOCALMSPID}anchors.tx" || true
    return 0
  fi
  if [ $res -ne 0 ]; then
    cat anchor_update.err >&2 || true
    verifyResult $res "Failed to create anchor peer update transaction"
  fi
}

updateAnchorPeer() {
  peer channel update \
    -o localhost:7050 \
    --ordererTLSHostnameOverride orderer.example.com \
    -c "$CHANNEL_NAME" \
    -f "${PRODUCTION_HOME}/channel-artifacts/${CORE_PEER_LOCALMSPID}anchors.tx" \
    --tls \
    --cafile "$ORDERER_CA" \
    >&log.txt
  res=$?
  cat log.txt
  if [ $res -ne 0 ] && grep -qiE "already exists|no differences|identical to existing value" log.txt; then
    successln "Anchor peer already set for org '$CORE_PEER_LOCALMSPID' on channel '$CHANNEL_NAME'"
    return 0
  fi
  verifyResult $res "Anchor peer update failed"
  successln "Anchor peer set for org '$CORE_PEER_LOCALMSPID' on channel '$CHANNEL_NAME'"
}

ORG=$1
CHANNEL_NAME=$2

setGlobals $ORG

createAnchorPeerUpdate 

# If no update transaction was generated (already set), skip update step.
if [ ! -s "${PRODUCTION_HOME}/channel-artifacts/${CORE_PEER_LOCALMSPID}anchors.tx" ]; then
  exit 0
fi

updateAnchorPeer 
