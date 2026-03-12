#!/bin/bash
# fabric-network/scripts/generate.sh
# Generates crypto material and channel artifacts.

set -euo pipefail

cd "$(dirname "$0")"
ROOT_DIR="$(cd .. && pwd)"

source "${ROOT_DIR}/.env"

export PATH="${ROOT_DIR}/../bin:${PATH}"
export FABRIC_CFG_PATH="${ROOT_DIR}/config"

echo "======================================"
echo " STEP 1: Generating crypto material"
echo "======================================"

rm -rf "${ROOT_DIR}/crypto-config" "${ROOT_DIR}/channel-artifacts"
mkdir -p "${ROOT_DIR}/channel-artifacts"

cryptogen generate \
  --config="${ROOT_DIR}/config/crypto-config.yaml" \
  --output="${ROOT_DIR}/crypto-config"

echo "✅ Crypto material generated at crypto-config/"

echo "======================================"
echo " STEP 2: Generating genesis block"
echo "======================================"

configtxgen \
  -profile OneOrgOrdererGenesis \
  -channelID system-channel \
  -outputBlock "${ROOT_DIR}/channel-artifacts/genesis.block"

echo "✅ Genesis block created"

echo "======================================"
echo " STEP 3: Generating channel create TX"
echo " Channel: ${CHANNEL_NAME}"
echo "======================================"

configtxgen \
  -profile OneOrgChannel \
  -outputCreateChannelTx "${ROOT_DIR}/channel-artifacts/${CHANNEL_NAME}.tx" \
  -channelID "${CHANNEL_NAME}"

echo "✅ Channel TX created"

echo "======================================"
echo " STEP 4: Generating anchor peer update"
echo "======================================"

configtxgen \
  -profile OneOrgChannel \
  -outputAnchorPeersUpdate "${ROOT_DIR}/channel-artifacts/Org1MSPanchors.tx" \
  -channelID "${CHANNEL_NAME}" \
  -asOrg Org1MSP

echo "✅ Anchor peer TX created"
echo ""
echo "All artifacts are under channel-artifacts/ and crypto-config/."

