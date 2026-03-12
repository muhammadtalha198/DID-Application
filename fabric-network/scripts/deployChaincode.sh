#!/bin/bash
# fabric-network/scripts/deployChaincode.sh
# Packages, installs, approves, and commits chaincode.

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
echo " STEP 1: Package chaincode"
echo " Name   : ${CHAINCODE_NAME}"
echo " Version: ${CHAINCODE_VERSION}"
echo " Path   : ${CHAINCODE_PATH}"
echo "======================================"

peer lifecycle chaincode package \
  "${CHAINCODE_NAME}.tar.gz" \
  --path "${CHAINCODE_PATH}" \
  --lang golang \
  --label "${CHAINCODE_NAME}_${CHAINCODE_VERSION}"

echo "✅ Chaincode packaged"

echo "======================================"
echo " STEP 2: Install on peer0"
echo "======================================"

export CORE_PEER_MSPCONFIGPATH="${ROOT_DIR}/crypto-config/peerOrganizations/org1.example.com/users/Admin@org1.example.com/msp"
export CORE_PEER_TLS_ROOTCERT_FILE="${ROOT_DIR}/crypto-config/peerOrganizations/org1.example.com/peers/peer0.org1.example.com/tls/ca.crt"
export CORE_PEER_ADDRESS="localhost:7051"

peer lifecycle chaincode install "${CHAINCODE_NAME}.tar.gz"

echo "✅ Installed on peer0"

echo "======================================"
echo " STEP 3: Install on peer1"
echo "======================================"

export CORE_PEER_TLS_ROOTCERT_FILE="${ROOT_DIR}/crypto-config/peerOrganizations/org1.example.com/peers/peer1.org1.example.com/tls/ca.crt"
export CORE_PEER_ADDRESS="localhost:9051"

peer lifecycle chaincode install "${CHAINCODE_NAME}.tar.gz"

echo "✅ Installed on peer1"

echo "======================================"
echo " STEP 4: Query installed to get package ID"
echo "======================================"

export CORE_PEER_TLS_ROOTCERT_FILE="${ROOT_DIR}/crypto-config/peerOrganizations/org1.example.com/peers/peer0.org1.example.com/tls/ca.crt"
export CORE_PEER_ADDRESS="localhost:7051"

INSTALLED=$(peer lifecycle chaincode queryinstalled)
echo "${INSTALLED}"
PACKAGE_ID=$(echo "${INSTALLED}" | grep "${CHAINCODE_NAME}_${CHAINCODE_VERSION}" | awk '{print $3}' | sed 's/,//')

if [ -z "${PACKAGE_ID}" ]; then
  echo "❌ Could not determine PACKAGE_ID"
  exit 1
fi

echo "Package ID: ${PACKAGE_ID}"

echo "======================================"
echo " STEP 5: Approve for Org1"
echo "======================================"

peer lifecycle chaincode approveformyorg \
  -o localhost:7050 \
  --ordererTLSHostnameOverride orderer.example.com \
  --channelID "${CHANNEL_NAME}" \
  --name "${CHAINCODE_NAME}" \
  --version "${CHAINCODE_VERSION}" \
  --package-id "${PACKAGE_ID}" \
  --sequence 1 \
  --tls \
  --cafile "${ORDERER_CA}"

echo "✅ Approved for Org1"

echo "======================================"
echo " STEP 6: Commit chaincode"
echo "======================================"

peer lifecycle chaincode commit \
  -o localhost:7050 \
  --ordererTLSHostnameOverride orderer.example.com \
  --channelID "${CHANNEL_NAME}" \
  --name "${CHAINCODE_NAME}" \
  --version "${CHAINCODE_VERSION}" \
  --sequence 1 \
  --tls \
  --cafile "${ORDERER_CA}" \
  --peerAddresses localhost:7051 \
  --tlsRootCertFiles "${ROOT_DIR}/crypto-config/peerOrganizations/org1.example.com/peers/peer0.org1.example.com/tls/ca.crt"

echo "✅ Chaincode committed"
echo ""
echo "Deployed chaincode:"
echo "  Name   : ${CHAINCODE_NAME}"
echo "  Version: ${CHAINCODE_VERSION}"
echo "  Channel: ${CHANNEL_NAME}"

