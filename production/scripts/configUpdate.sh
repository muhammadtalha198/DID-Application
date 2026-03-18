#!/usr/bin/env bash
#
# Copyright IBM Corp. All Rights Reserved.
#
# SPDX-License-Identifier: Apache-2.0
#

# Intentionally do not use `set -e` here.
# Callers (like setAnchorPeer.sh) need to handle "no differences detected"
# from configtxlator as a non-fatal, idempotent case.
set -o pipefail

PRODUCTION_HOME="${PRODUCTION_HOME:-$(cd "$(dirname "$0")/.." && pwd)}"
. "${PRODUCTION_HOME}/scripts/envVar.sh"

# fetchChannelConfig <org> <channel_id> <output_json>
# Writes the current channel config for a given channel to a JSON file
# NOTE: this requires jq and configtxlator for execution.
fetchChannelConfig() {
  ORG=$1
  CHANNEL=$2
  OUTPUT=$3

  setGlobals $ORG

  infoln "Fetching the most recent configuration block for the channel"
  peer channel fetch config "${PRODUCTION_HOME}/channel-artifacts/config_block.pb" -o localhost:7050 --ordererTLSHostnameOverride orderer.example.com -c "$CHANNEL" --tls --cafile "$ORDERER_CA"

  infoln "Decoding config block to JSON and isolating config to ${OUTPUT}"
  configtxlator proto_decode --input "${PRODUCTION_HOME}/channel-artifacts/config_block.pb" --type common.Block --output "${PRODUCTION_HOME}/channel-artifacts/config_block.json"
  jq .data.data[0].payload.data.config "${PRODUCTION_HOME}/channel-artifacts/config_block.json" >"${OUTPUT}"
  res=$?
  verifyResult $res "Failed to parse channel configuration, make sure you have jq installed"
}

# createConfigUpdate <channel_id> <original_config.json> <modified_config.json> <output.pb>
# Takes an original and modified config, and produces the config update tx
# which transitions between the two
# NOTE: this requires jq and configtxlator for execution.
createConfigUpdate() {
  CHANNEL=$1
  ORIGINAL=$2
  MODIFIED=$3
  OUTPUT=$4

  configtxlator proto_encode --input "${ORIGINAL}" --type common.Config --output "${PRODUCTION_HOME}/channel-artifacts/original_config.pb"
  configtxlator proto_encode --input "${MODIFIED}" --type common.Config --output "${PRODUCTION_HOME}/channel-artifacts/modified_config.pb"
  configtxlator compute_update --channel_id "${CHANNEL}" --original "${PRODUCTION_HOME}/channel-artifacts/original_config.pb" --updated "${PRODUCTION_HOME}/channel-artifacts/modified_config.pb" --output "${PRODUCTION_HOME}/channel-artifacts/config_update.pb"
  configtxlator proto_decode --input "${PRODUCTION_HOME}/channel-artifacts/config_update.pb" --type common.ConfigUpdate --output "${PRODUCTION_HOME}/channel-artifacts/config_update.json"
  echo '{"payload":{"header":{"channel_header":{"channel_id":"'"$CHANNEL"'", "type":2}},"data":{"config_update":'$(cat "${PRODUCTION_HOME}/channel-artifacts/config_update.json")'}}}' | jq . > "${PRODUCTION_HOME}/channel-artifacts/config_update_in_envelope.json"
  configtxlator proto_encode --input "${PRODUCTION_HOME}/channel-artifacts/config_update_in_envelope.json" --type common.Envelope --output "${OUTPUT}"
}

# signConfigtxAsPeerOrg <org> <configtx.pb>
# Set the peerOrg admin of an org and sign the config update
signConfigtxAsPeerOrg() {
  ORG=$1
  CONFIGTXFILE=$2
  setGlobals $ORG
  peer channel signconfigtx -f "${CONFIGTXFILE}"
}
