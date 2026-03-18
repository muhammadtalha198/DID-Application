#!/usr/bin/env bash

# ══════════════════════════════════════════
# RENEWCERTS.SH
# Checks certificate expiry dates and
# renews certificates before they expire
# ──────────────────────────────────────────
# WHEN IT RUNS:
# Automatically on 1st of every month at 3am
# Run manually: ./scripts/renewCerts.sh
# ──────────────────────────────────────────
# WHAT IT RENEWS:
# 1. peer0 TLS certificate
# 2. orderer TLS certificate
# 3. appUser certificate (Go API)
# ══════════════════════════════════════════

set -e

# Load all settings from .env
source "$(dirname "$0")/../.env"

# ─────────────────────────────────────────
# SETUP
# ─────────────────────────────────────────
PRODUCTION_HOME="$(dirname "$0")/.."
LOG_FILE="${PRODUCTION_HOME}/logs/renewcerts.log"
DAYS_BEFORE_EXPIRY=30

# Create log directory if not exists
mkdir -p "${PRODUCTION_HOME}/logs"

# ─────────────────────────────────────────
# LOGGING FUNCTION
# ─────────────────────────────────────────
log() {
  echo "[$(date '+%Y-%m-%d %H:%M:%S')] $1" | tee -a "${LOG_FILE}"
}

log "══════════════════════════════════════"
log " CERT RENEWAL CHECK STARTED"
log "══════════════════════════════════════"

# ─────────────────────────────────────────
# FUNCTION: needsRenewal
# Checks if a certificate expires
# within DAYS_BEFORE_EXPIRY days
# Returns 0 (true) if renewal needed
# Returns 1 (false) if cert still valid
# ─────────────────────────────────────────
needsRenewal() {
  local CERT_FILE=$1
  local CERT_NAME=$2

  # Check cert file exists
  if [ ! -f "${CERT_FILE}" ]; then
    log "⚠️  Certificate not found: ${CERT_NAME}"
    log "   Path: ${CERT_FILE}"
    log "   Run registerEnroll.sh first"
    return 1
  fi

  # Get expiry date from certificate
  EXPIRY=$(openssl x509 \
    -enddate \
    -noout \
    -in "${CERT_FILE}" \
    | cut -d= -f2)

  # Calculate days until expiry
  # Works on both Linux and Mac
  if date -d "${EXPIRY}" > /dev/null 2>&1; then
    # Linux date format
    EXPIRY_EPOCH=$(date -d "${EXPIRY}" +%s)
  else
    # Mac date format
    EXPIRY_EPOCH=$(date -j -f "%b %d %T %Y %Z" \
      "${EXPIRY}" +%s 2>/dev/null || \
      date -j -f "%b  %d %T %Y %Z" \
      "${EXPIRY}" +%s)
  fi

  NOW_EPOCH=$(date +%s)
  DAYS_LEFT=$(( (EXPIRY_EPOCH - NOW_EPOCH) / 86400 ))

  log "→ ${CERT_NAME}: ${DAYS_LEFT} days remaining"

  # Return 0 (needs renewal) if
  # less than 30 days remaining
  if [ "${DAYS_LEFT}" -lt "${DAYS_BEFORE_EXPIRY}" ]; then
    log "⚠️  ${CERT_NAME} expires soon → renewing"
    return 0
  fi

  log "✅ ${CERT_NAME} is valid"
  return 1
}

RENEWED=false

# ─────────────────────────────────────────
# RENEWAL 1: peer0 TLS Certificate
# Used by peer0 for encrypted comms
# ─────────────────────────────────────────
PEER0_TLS_CERT="${PRODUCTION_HOME}/organizations/peerOrganizations/org1.example.com/peers/peer0.org1.example.com/tls/server.crt"

if needsRenewal "${PEER0_TLS_CERT}" "peer0 TLS cert"; then
  log "→ Renewing peer0 TLS certificate..."

  export FABRIC_CA_CLIENT_HOME="${PRODUCTION_HOME}/organizations/peerOrganizations/org1.example.com"

  # Re-enroll peer0 TLS cert with CA
  fabric-ca-client enroll \
    -u https://peer0:${PEER0_PW}@localhost:${CA_ORG1_PORT} \
    --caname ca-org1 \
    -M "${PRODUCTION_HOME}/organizations/peerOrganizations/org1.example.com/peers/peer0.org1.example.com/tls" \
    --enrollment.profile tls \
    --csr.hosts peer0.org1.example.com \
    --csr.hosts localhost \
    --tls.certfiles "${PRODUCTION_HOME}/organizations/fabric-ca/org1/ca-cert.pem"

  # Copy renewed certs to well known names
  cp "${PRODUCTION_HOME}/organizations/peerOrganizations/org1.example.com/peers/peer0.org1.example.com/tls/tlscacerts/"* \
     "${PRODUCTION_HOME}/organizations/peerOrganizations/org1.example.com/peers/peer0.org1.example.com/tls/ca.crt"
  cp "${PRODUCTION_HOME}/organizations/peerOrganizations/org1.example.com/peers/peer0.org1.example.com/tls/signcerts/"* \
     "${PRODUCTION_HOME}/organizations/peerOrganizations/org1.example.com/peers/peer0.org1.example.com/tls/server.crt"
  cp "${PRODUCTION_HOME}/organizations/peerOrganizations/org1.example.com/peers/peer0.org1.example.com/tls/keystore/"* \
     "${PRODUCTION_HOME}/organizations/peerOrganizations/org1.example.com/peers/peer0.org1.example.com/tls/server.key"

  # Restart peer0 to pick up new cert
  log "→ Restarting peer0 container..."
  docker restart peer0.org1.example.com

  RENEWED=true
  log "✅ peer0 TLS cert renewed successfully"
fi

# ─────────────────────────────────────────
# RENEWAL 2: Orderer TLS Certificate
# Used by orderer for encrypted comms
# ─────────────────────────────────────────
ORDERER_TLS_CERT="${PRODUCTION_HOME}/organizations/ordererOrganizations/example.com/orderers/orderer.example.com/tls/server.crt"

if needsRenewal "${ORDERER_TLS_CERT}" "orderer TLS cert"; then
  log "→ Renewing orderer TLS certificate..."

  export FABRIC_CA_CLIENT_HOME="${PRODUCTION_HOME}/organizations/ordererOrganizations/example.com"

  # Re-enroll orderer TLS cert with CA
  fabric-ca-client enroll \
    -u https://orderer:${ORDERER_PW}@localhost:${CA_ORDERER_PORT} \
    --caname ca-orderer \
    -M "${PRODUCTION_HOME}/organizations/ordererOrganizations/example.com/orderers/orderer.example.com/tls" \
    --enrollment.profile tls \
    --csr.hosts orderer.example.com \
    --csr.hosts localhost \
    --tls.certfiles "${PRODUCTION_HOME}/organizations/fabric-ca/ordererOrg/ca-cert.pem"

  # Copy renewed certs to well known names
  cp "${PRODUCTION_HOME}/organizations/ordererOrganizations/example.com/orderers/orderer.example.com/tls/tlscacerts/"* \
     "${PRODUCTION_HOME}/organizations/ordererOrganizations/example.com/orderers/orderer.example.com/tls/ca.crt"
  cp "${PRODUCTION_HOME}/organizations/ordererOrganizations/example.com/orderers/orderer.example.com/tls/signcerts/"* \
     "${PRODUCTION_HOME}/organizations/ordererOrganizations/example.com/orderers/orderer.example.com/tls/server.crt"
  cp "${PRODUCTION_HOME}/organizations/ordererOrganizations/example.com/orderers/orderer.example.com/tls/keystore/"* \
     "${PRODUCTION_HOME}/organizations/ordererOrganizations/example.com/orderers/orderer.example.com/tls/server.key"

  # Restart orderer to pick up new cert
  log "→ Restarting orderer container..."
  docker restart orderer.example.com

  RENEWED=true
  log "✅ Orderer TLS cert renewed successfully"
fi

# ─────────────────────────────────────────
# RENEWAL 3: appUser Certificate
# Used by Go API to submit transactions
# ─────────────────────────────────────────
APPUSER_CERT="${PRODUCTION_HOME}/organizations/peerOrganizations/org1.example.com/users/appUser/msp/signcerts/cert.pem"

if needsRenewal "${APPUSER_CERT}" "appUser cert"; then
  log "→ Renewing appUser certificate..."

  export FABRIC_CA_CLIENT_HOME="${PRODUCTION_HOME}/organizations/peerOrganizations/org1.example.com"

  # Re-enroll appUser with CA
  fabric-ca-client enroll \
    -u https://appUser:${APP_USER_PW}@localhost:${CA_ORG1_PORT} \
    --caname ca-org1 \
    -M "${PRODUCTION_HOME}/organizations/peerOrganizations/org1.example.com/users/appUser/msp" \
    --tls.certfiles "${PRODUCTION_HOME}/organizations/fabric-ca/org1/ca-cert.pem"

  # Restart API to pick up new cert
  log "→ Restarting blockchain-api container..."
  docker restart blockchain-api

  RENEWED=true
  log "✅ appUser cert renewed successfully"
fi

# ─────────────────────────────────────────
# SUMMARY
# ─────────────────────────────────────────
if [ "${RENEWED}" = false ]; then
  log "✅ All certificates are valid"
  log "   No renewal needed this month"
fi

log "══════════════════════════════════════"
log " CERT RENEWAL CHECK COMPLETE"
log "══════════════════════════════════════"