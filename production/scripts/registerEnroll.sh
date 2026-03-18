#!/usr/bin/env bash

# Load all passwords and settings from .env
source "$(dirname "$0")/../.env"
. "$(dirname "$0")/utils.sh"

set -euo pipefail

PRODUCTION_HOME="$(cd "$(dirname "$0")/.." && pwd)"

copyFirstFile() {
  # copyFirstFile "<glob>" "<dest>"
  # Safely handles re-runs where folders may contain multiple files.
  local pattern="$1"
  local dest="$2"
  local matches=()
  # shellcheck disable=SC2206
  matches=( $pattern )
  if [ ${#matches[@]} -eq 0 ] || [ ! -e "${matches[0]}" ]; then
    fatalln "No files matched pattern: ${pattern}"
  fi
  cp "${matches[0]}" "${dest}"
}

ensureCaCerts() {
  mkdir -p "${PRODUCTION_HOME}/organizations/fabric-ca/org1" "${PRODUCTION_HOME}/organizations/fabric-ca/ordererOrg"

  infoln "Refreshing Org1 CA root cert from container..."
  for _ in $(seq 1 10); do
    if docker cp ca_org1:/etc/hyperledger/fabric-ca-server/ca-cert.pem \
      "${PRODUCTION_HOME}/organizations/fabric-ca/org1/ca-cert.pem" >/dev/null 2>&1; then
      break
    fi
    sleep 1
  done

  infoln "Refreshing Orderer CA root cert from container..."
  for _ in $(seq 1 10); do
    if docker cp ca_orderer:/etc/hyperledger/fabric-ca-server/ca-cert.pem \
      "${PRODUCTION_HOME}/organizations/fabric-ca/ordererOrg/ca-cert.pem" >/dev/null 2>&1; then
      break
    fi
    sleep 1
  done

  if [ ! -f "${PRODUCTION_HOME}/organizations/fabric-ca/org1/ca-cert.pem" ] || \
     [ ! -f "${PRODUCTION_HOME}/organizations/fabric-ca/ordererOrg/ca-cert.pem" ]; then
    fatalln "Failed to fetch CA root certs from CA containers. Ensure ca_org1/ca_orderer are running."
  fi
}

registerIfNotExists() {
  # Usage: registerIfNotExists "<label>" fabric-ca-client register ...
  local label="$1"
  shift

  local out
  set +e
  out="$("$@" 2>&1)"
  local rc=$?
  set -e

  if [ $rc -eq 0 ]; then
    return 0
  fi

  if echo "$out" | grep -qiE "already registered|is already registered|Error Code: 74"; then
    warnln "${label} already registered (skipping)"
    return 0
  fi

  echo "$out" >&2
  return $rc
}


function createOrg1() {
  infoln "Enrolling the CA admin"
  mkdir -p organizations/peerOrganizations/org1.example.com/

  export FABRIC_CA_CLIENT_HOME=${PWD}/organizations/peerOrganizations/org1.example.com/

  fabric-ca-client enroll \
    -u "https://${CA_ORG1_ADMIN_USER}:${CA_ORG1_ADMIN_PASS}@localhost:${CA_ORG1_PORT}" \
    --caname ca-org1 \
    --tls.certfiles "${PWD}/organizations/fabric-ca/org1/ca-cert.pem"

  echo 'NodeOUs:
  Enable: true
  ClientOUIdentifier:
    Certificate: cacerts/localhost-7054-ca-org1.pem
    OrganizationalUnitIdentifier: client
  PeerOUIdentifier:
    Certificate: cacerts/localhost-7054-ca-org1.pem
    OrganizationalUnitIdentifier: peer
  AdminOUIdentifier:
    Certificate: cacerts/localhost-7054-ca-org1.pem
    OrganizationalUnitIdentifier: admin
  OrdererOUIdentifier:
    Certificate: cacerts/localhost-7054-ca-org1.pem
    OrganizationalUnitIdentifier: orderer' > "${PWD}/organizations/peerOrganizations/org1.example.com/msp/config.yaml"

  # Copy org1 CA cert to msp/tlscacerts
  mkdir -p "${PWD}/organizations/peerOrganizations/org1.example.com/msp/tlscacerts"
  cp "${PWD}/organizations/fabric-ca/org1/ca-cert.pem" "${PWD}/organizations/peerOrganizations/org1.example.com/msp/tlscacerts/ca.crt"

  # Copy org1 CA cert to tlsca
  mkdir -p "${PWD}/organizations/peerOrganizations/org1.example.com/tlsca"
  cp "${PWD}/organizations/fabric-ca/org1/ca-cert.pem" "${PWD}/organizations/peerOrganizations/org1.example.com/tlsca/tlsca.org1.example.com-cert.pem"

  # Copy org1 CA cert to ca
  mkdir -p "${PWD}/organizations/peerOrganizations/org1.example.com/ca"
  cp "${PWD}/organizations/fabric-ca/org1/ca-cert.pem" "${PWD}/organizations/peerOrganizations/org1.example.com/ca/ca.org1.example.com-cert.pem"

  infoln "Registering peer0"
  registerIfNotExists "peer0" fabric-ca-client register \
    --caname ca-org1 \
    --id.name peer0 \
    --id.secret "${PEER0_PW}" \
    --id.type peer \
    --tls.certfiles "${PWD}/organizations/fabric-ca/org1/ca-cert.pem"

  infoln "Registering appUser"
  registerIfNotExists "appUser" fabric-ca-client register \
    --caname ca-org1 \
    --id.name appUser \
    --id.secret "${APP_USER_PW}" \
    --id.type client \
    --tls.certfiles "${PWD}/organizations/fabric-ca/org1/ca-cert.pem"

  infoln "Registering the org admin"
  registerIfNotExists "org1admin" fabric-ca-client register \
    --caname ca-org1 \
    --id.name org1admin \
    --id.secret "${ORG1_ADMIN_PW}" \
    --id.type admin \
    --tls.certfiles "${PWD}/organizations/fabric-ca/org1/ca-cert.pem"

  infoln "Generating the peer0 msp"
  fabric-ca-client enroll \
    -u "https://peer0:${PEER0_PW}@localhost:${CA_ORG1_PORT}" \
    --caname ca-org1 \
    -M "${PWD}/organizations/peerOrganizations/org1.example.com/peers/peer0.org1.example.com/msp" \
    --tls.certfiles "${PWD}/organizations/fabric-ca/org1/ca-cert.pem"

  cp "${PWD}/organizations/peerOrganizations/org1.example.com/msp/config.yaml" "${PWD}/organizations/peerOrganizations/org1.example.com/peers/peer0.org1.example.com/msp/config.yaml"

  infoln "Generating the peer0 TLS certificates"
  fabric-ca-client enroll \
    -u "https://peer0:${PEER0_PW}@localhost:${CA_ORG1_PORT}" \
    --caname ca-org1 \
    -M "${PWD}/organizations/peerOrganizations/org1.example.com/peers/peer0.org1.example.com/tls" \
    --enrollment.profile tls \
    --csr.hosts peer0.org1.example.com \
    --csr.hosts localhost \
    --tls.certfiles "${PWD}/organizations/fabric-ca/org1/ca-cert.pem"

  # Copy TLS certs to well known names
  copyFirstFile "${PWD}/organizations/peerOrganizations/org1.example.com/peers/peer0.org1.example.com/tls/tlscacerts/*" \
    "${PWD}/organizations/peerOrganizations/org1.example.com/peers/peer0.org1.example.com/tls/ca.crt"
  copyFirstFile "${PWD}/organizations/peerOrganizations/org1.example.com/peers/peer0.org1.example.com/tls/signcerts/*" \
    "${PWD}/organizations/peerOrganizations/org1.example.com/peers/peer0.org1.example.com/tls/server.crt"
  copyFirstFile "${PWD}/organizations/peerOrganizations/org1.example.com/peers/peer0.org1.example.com/tls/keystore/*" \
    "${PWD}/organizations/peerOrganizations/org1.example.com/peers/peer0.org1.example.com/tls/server.key"

  infoln "Generating the appUser msp"
  fabric-ca-client enroll \
    -u "https://appUser:${APP_USER_PW}@localhost:${CA_ORG1_PORT}" \
    --caname ca-org1 \
    -M "${PWD}/organizations/peerOrganizations/org1.example.com/users/appUser/msp" \
    --tls.certfiles "${PWD}/organizations/fabric-ca/org1/ca-cert.pem"

  cp "${PWD}/organizations/peerOrganizations/org1.example.com/msp/config.yaml" "${PWD}/organizations/peerOrganizations/org1.example.com/users/appUser/msp/config.yaml"

  infoln "Generating the org admin msp"
  fabric-ca-client enroll \
    -u "https://org1admin:${ORG1_ADMIN_PW}@localhost:${CA_ORG1_PORT}" \
    --caname ca-org1 \
    -M "${PWD}/organizations/peerOrganizations/org1.example.com/users/Admin@org1.example.com/msp" \
    --tls.certfiles "${PWD}/organizations/fabric-ca/org1/ca-cert.pem"

  cp "${PWD}/organizations/peerOrganizations/org1.example.com/msp/config.yaml" "${PWD}/organizations/peerOrganizations/org1.example.com/users/Admin@org1.example.com/msp/config.yaml"
}

function createOrderer() {
  infoln "Enrolling the CA admin"
  mkdir -p organizations/ordererOrganizations/example.com

  export FABRIC_CA_CLIENT_HOME=${PWD}/organizations/ordererOrganizations/example.com

  fabric-ca-client enroll \
    -u "https://${CA_ORDERER_ADMIN_USER}:${CA_ORDERER_ADMIN_PASS}@localhost:${CA_ORDERER_PORT}" \
    --caname ca-orderer \
    --tls.certfiles "${PWD}/organizations/fabric-ca/ordererOrg/ca-cert.pem"

  echo 'NodeOUs:
  Enable: true
  ClientOUIdentifier:
    Certificate: cacerts/localhost-9054-ca-orderer.pem
    OrganizationalUnitIdentifier: client
  PeerOUIdentifier:
    Certificate: cacerts/localhost-9054-ca-orderer.pem
    OrganizationalUnitIdentifier: peer
  AdminOUIdentifier:
    Certificate: cacerts/localhost-9054-ca-orderer.pem
    OrganizationalUnitIdentifier: admin
  OrdererOUIdentifier:
    Certificate: cacerts/localhost-9054-ca-orderer.pem
    OrganizationalUnitIdentifier: orderer' > "${PWD}/organizations/ordererOrganizations/example.com/msp/config.yaml"

  # Copy orderer CA cert to msp/tlscacerts
  mkdir -p "${PWD}/organizations/ordererOrganizations/example.com/msp/tlscacerts"
  cp "${PWD}/organizations/fabric-ca/ordererOrg/ca-cert.pem" "${PWD}/organizations/ordererOrganizations/example.com/msp/tlscacerts/tlsca.example.com-cert.pem"

  # Copy orderer CA cert to tlsca
  mkdir -p "${PWD}/organizations/ordererOrganizations/example.com/tlsca"
  cp "${PWD}/organizations/fabric-ca/ordererOrg/ca-cert.pem" "${PWD}/organizations/ordererOrganizations/example.com/tlsca/tlsca.example.com-cert.pem"

  # Register and enroll orderer
  # To add more orderers later just add them to this loop:
  # for ORDERER in orderer orderer2 orderer3; do
  for ORDERER in orderer; do
    infoln "Registering ${ORDERER}"
    registerIfNotExists "${ORDERER}" fabric-ca-client register \
      --caname ca-orderer \
      --id.name "${ORDERER}" \
      --id.secret "${ORDERER_PW}" \
      --id.type orderer \
      --tls.certfiles "${PWD}/organizations/fabric-ca/ordererOrg/ca-cert.pem"

    infoln "Generating the ${ORDERER} MSP"
    fabric-ca-client enroll \
      -u "https://${ORDERER}:${ORDERER_PW}@localhost:${CA_ORDERER_PORT}" \
      --caname ca-orderer \
      -M "${PWD}/organizations/ordererOrganizations/example.com/orderers/${ORDERER}.example.com/msp" \
      --tls.certfiles "${PWD}/organizations/fabric-ca/ordererOrg/ca-cert.pem"

    cp "${PWD}/organizations/ordererOrganizations/example.com/msp/config.yaml" "${PWD}/organizations/ordererOrganizations/example.com/orderers/${ORDERER}.example.com/msp/config.yaml"

    # Rename signcert for consistency
    mv "${PWD}/organizations/ordererOrganizations/example.com/orderers/${ORDERER}.example.com/msp/signcerts/cert.pem" "${PWD}/organizations/ordererOrganizations/example.com/orderers/${ORDERER}.example.com/msp/signcerts/${ORDERER}.example.com-cert.pem"

    infoln "Generating the ${ORDERER} TLS certificates"
    fabric-ca-client enroll \
      -u "https://${ORDERER}:${ORDERER_PW}@localhost:${CA_ORDERER_PORT}" \
      --caname ca-orderer \
      -M "${PWD}/organizations/ordererOrganizations/example.com/orderers/${ORDERER}.example.com/tls" \
      --enrollment.profile tls \
      --csr.hosts "${ORDERER}.example.com" \
      --csr.hosts localhost \
      --tls.certfiles "${PWD}/organizations/fabric-ca/ordererOrg/ca-cert.pem"

    # Copy TLS certs to well known names
    copyFirstFile "${PWD}/organizations/ordererOrganizations/example.com/orderers/${ORDERER}.example.com/tls/tlscacerts/*" \
      "${PWD}/organizations/ordererOrganizations/example.com/orderers/${ORDERER}.example.com/tls/ca.crt"
    copyFirstFile "${PWD}/organizations/ordererOrganizations/example.com/orderers/${ORDERER}.example.com/tls/signcerts/*" \
      "${PWD}/organizations/ordererOrganizations/example.com/orderers/${ORDERER}.example.com/tls/server.crt"
    copyFirstFile "${PWD}/organizations/ordererOrganizations/example.com/orderers/${ORDERER}.example.com/tls/keystore/*" \
      "${PWD}/organizations/ordererOrganizations/example.com/orderers/${ORDERER}.example.com/tls/server.key"

    # Copy CA cert to orderer msp/tlscacerts
    mkdir -p "${PWD}/organizations/ordererOrganizations/example.com/orderers/${ORDERER}.example.com/msp/tlscacerts"
    copyFirstFile "${PWD}/organizations/ordererOrganizations/example.com/orderers/${ORDERER}.example.com/tls/tlscacerts/*" \
      "${PWD}/organizations/ordererOrganizations/example.com/orderers/${ORDERER}.example.com/msp/tlscacerts/tlsca.example.com-cert.pem"
  done

  infoln "Registering the orderer admin"
  registerIfNotExists "ordererAdmin" fabric-ca-client register \
    --caname ca-orderer \
    --id.name ordererAdmin \
    --id.secret "${ORDERER_ADMIN_PW}" \
    --id.type admin \
    --tls.certfiles "${PWD}/organizations/fabric-ca/ordererOrg/ca-cert.pem"

  infoln "Generating the orderer admin msp"
  fabric-ca-client enroll \
    -u "https://ordererAdmin:${ORDERER_ADMIN_PW}@localhost:${CA_ORDERER_PORT}" \
    --caname ca-orderer \
    -M "${PWD}/organizations/ordererOrganizations/example.com/users/Admin@example.com/msp" \
    --tls.certfiles "${PWD}/organizations/fabric-ca/ordererOrg/ca-cert.pem"

  cp "${PWD}/organizations/ordererOrganizations/example.com/msp/config.yaml" "${PWD}/organizations/ordererOrganizations/example.com/users/Admin@example.com/msp/config.yaml"
}

# ─────────────────────────────────────────
# MAIN EXECUTION
# Call both functions to create
# all identities and certificates
# ─────────────────────────────────────────

# Must run from production folder
# so all paths resolve correctly
cd "$(dirname "$0")/.."

ensureCaCerts

infoln "Creating Org1 identities..."
createOrg1

infoln "Creating Orderer identities..."
createOrderer

infoln "All identities created successfully!"