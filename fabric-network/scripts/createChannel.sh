#!/bin/bash
# fabric-network/scripts/createChannel.sh
# Creates channel and joins both peers.

set -euo pipefail

cd "$(dirname "$0")"
ROOT_DIR="$(cd .. && pwd)"

source "${ROOT_DIR}/.env"

export PATH="${ROOT_DIR}/../bin:${PATH}"
export FABRIC_CFG_PATH="${ROOT_DIR}/config"
export CORE_PEER_TLS_ENABLED=true
export CORE_PEER_LOCALMSPID="Org1MSP"

ORDERER_CA="${ROOT_DIR}/crypto-config/ordererOrganizations/example.com/orderers/orderer.example.com/msp/tlscacerts/tlsca.example.com-cert.pem"

echo "======================================"
echo " STEP 1: Creating channel: ${CHANNEL_NAME}"
echo "======================================"

# Peer0 admin context
export CORE_PEER_MSPCONFIGPATH="${ROOT_DIR}/crypto-config/peerOrganizations/org1.example.com/users/Admin@org1.example.com/msp"
export CORE_PEER_TLS_ROOTCERT_FILE="${ROOT_DIR}/crypto-config/peerOrganizations/org1.example.com/peers/peer0.org1.example.com/tls/ca.crt"
export CORE_PEER_ADDRESS="localhost:7051"

peer channel create \
  -o localhost:7050 \
  -c "${CHANNEL_NAME}" \
  -f "${ROOT_DIR}/channel-artifacts/${CHANNEL_NAME}.tx" \
  --outputBlock "${ROOT_DIR}/channel-artifacts/${CHANNEL_NAME}.block" \
  --tls \
  --cafile "${ORDERER_CA}"

echo "✅ Channel created"

echo "======================================"
echo " STEP 2: Joining peer0 to channel"
echo "======================================"

peer channel join \
  -b "${ROOT_DIR}/channel-artifacts/${CHANNEL_NAME}.block"

echo "✅ peer0 joined"

echo "======================================"
echo " STEP 3: Joining peer1 to channel"
echo "======================================"

export CORE_PEER_TLS_ROOTCERT_FILE="${ROOT_DIR}/crypto-config/peerOrganizations/org1.example.com/peers/peer1.org1.example.com/tls/ca.crt"
export CORE_PEER_ADDRESS="localhost:9051"

peer channel join \
  -b "${ROOT_DIR}/channel-artifacts/${CHANNEL_NAME}.block"

echo "✅ peer1 joined"

echo "======================================"
echo " STEP 4: Updating anchor peer (peer0)"
echo "======================================"

export CORE_PEER_TLS_ROOTCERT_FILE="${ROOT_DIR}/crypto-config/peerOrganizations/org1.example.com/peers/peer0.org1.example.com/tls/ca.crt"
export CORE_PEER_ADDRESS="localhost:7051"

peer channel update \
  -o localhost:7050 \
  -c "${CHANNEL_NAME}" \
  -f "${ROOT_DIR}/channel-artifacts/Org1MSPanchors.tx" \
  --tls \
  --cafile "${ORDERER_CA}"

echo "✅ Anchor peer updated"
echo "Channel setup complete."

