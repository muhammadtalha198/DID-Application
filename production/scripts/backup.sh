#!/usr/bin/env bash

# ══════════════════════════════════════════
# BACKUP.SH
# Backs up all blockchain data daily
# ──────────────────────────────────────────
# WHAT IT BACKS UP:
# 1. organizations/ → all certificates
# 2. channel-artifacts/ → genesis block
# 3. orderer Docker volume → blockchain
# 4. peer0 Docker volume → blockchain
# 5. couchdb Docker volume → world state
# ──────────────────────────────────────────
# WHEN IT RUNS:
# Automatically every day at 2am
# Run manually: ./scripts/backup.sh
# ══════════════════════════════════════════

set -e

# Load all settings from .env
source "$(dirname "$0")/../.env"

# ─────────────────────────────────────────
# SETUP
# ─────────────────────────────────────────
PRODUCTION_HOME="$(dirname "$0")/.."
TIMESTAMP=$(date +%Y%m%d_%H%M%S)
BACKUP_DIR="${PRODUCTION_HOME}/backups/${TIMESTAMP}"
LOG_FILE="${PRODUCTION_HOME}/logs/backup.log"

# Create backup and log directories
mkdir -p "${BACKUP_DIR}"
mkdir -p "${PRODUCTION_HOME}/logs"

# ─────────────────────────────────────────
# LOGGING FUNCTION
# Writes message to screen AND log file
# ─────────────────────────────────────────
log() {
  echo "[$(date '+%Y-%m-%d %H:%M:%S')] $1" | tee -a "${LOG_FILE}"
}

log "══════════════════════════════════════"
log " BACKUP STARTED: ${TIMESTAMP}"
log "══════════════════════════════════════"

# ─────────────────────────────────────────
# BACKUP 1: Crypto Material
# All certificates and private keys
# MOST CRITICAL backup
# Without this network cannot run
# ─────────────────────────────────────────
log "→ Backing up crypto material..."

if [ -d "${PRODUCTION_HOME}/organizations" ]; then
  cp -r "${PRODUCTION_HOME}/organizations" \
        "${BACKUP_DIR}/organizations"
  log "✅ Crypto material backed up"
else
  log "⚠️  organizations/ folder not found"
  log "   Run registerEnroll.sh first"
fi

# ─────────────────────────────────────────
# BACKUP 2: Channel Artifacts
# Genesis block and channel files
# Needed to restart network
# ─────────────────────────────────────────
log "→ Backing up channel artifacts..."

if [ -d "${PRODUCTION_HOME}/channel-artifacts" ]; then
  cp -r "${PRODUCTION_HOME}/channel-artifacts" \
        "${BACKUP_DIR}/channel-artifacts"
  log "✅ Channel artifacts backed up"
else
  log "⚠️  channel-artifacts/ folder not found"
  log "   Run createChannel.sh first"
fi

# ─────────────────────────────────────────
# BACKUP 3: Orderer Blockchain Data
# All blocks ever created
# The actual blockchain ledger
# Uses temporary Alpine container to
# read Docker named volume
# ─────────────────────────────────────────
log "→ Backing up orderer blockchain data..."

mkdir -p "${BACKUP_DIR}/volumes"

if docker volume inspect ${COMPOSE_PROJECT_NAME}_orderer.example.com > /dev/null 2>&1; then
  docker run --rm \
    -v ${COMPOSE_PROJECT_NAME}_orderer.example.com:/data \
    -v "${BACKUP_DIR}/volumes":/backup \
    alpine \
    tar czf /backup/orderer-blocks.tar.gz -C /data .
  log "✅ Orderer blocks backed up"
else
  log "⚠️  Orderer volume not found"
  log "   Network may not be running yet"
fi

# ─────────────────────────────────────────
# BACKUP 4: Peer0 Blockchain Data
# Peer's copy of all blocks
# ─────────────────────────────────────────
log "→ Backing up peer0 blockchain data..."

if docker volume inspect ${COMPOSE_PROJECT_NAME}_peer0.org1.example.com > /dev/null 2>&1; then
  docker run --rm \
    -v ${COMPOSE_PROJECT_NAME}_peer0.org1.example.com:/data \
    -v "${BACKUP_DIR}/volumes":/backup \
    alpine \
    tar czf /backup/peer0-blocks.tar.gz -C /data .
  log "✅ Peer0 blocks backed up"
else
  log "⚠️  Peer0 volume not found"
  log "   Network may not be running yet"
fi

# ─────────────────────────────────────────
# BACKUP 5: CouchDB World State
# Current state of all DIDs
# Can be rebuilt from blocks but
# backup saves time on recovery
# ─────────────────────────────────────────
log "→ Backing up CouchDB world state..."

if docker volume inspect ${COMPOSE_PROJECT_NAME}_couchdb0_data > /dev/null 2>&1; then
  docker run --rm \
    -v ${COMPOSE_PROJECT_NAME}_couchdb0_data:/data \
    -v "${BACKUP_DIR}/volumes":/backup \
    alpine \
    tar czf /backup/couchdb0.tar.gz -C /data .
  log "✅ CouchDB world state backed up"
else
  log "⚠️  CouchDB volume not found"
  log "   Network may not be running yet"
fi

# ─────────────────────────────────────────
# CLEANUP: Remove old backups
# Keeps only last BACKUP_RETENTION_DAYS
# Prevents disk from filling up
# ─────────────────────────────────────────
log "→ Removing backups older than ${BACKUP_RETENTION_DAYS} days..."

find "${PRODUCTION_HOME}/backups" \
  -maxdepth 1 \
  -type d \
  -mtime +${BACKUP_RETENTION_DAYS} \
  -exec rm -rf {} \; 2>/dev/null || true

log "✅ Old backups cleaned up"

# ─────────────────────────────────────────
# SUMMARY
# ─────────────────────────────────────────
BACKUP_SIZE=$(du -sh "${BACKUP_DIR}" 2>/dev/null | cut -f1)

log "══════════════════════════════════════"
log " BACKUP COMPLETE"
log " Location: ${BACKUP_DIR}"
log " Size:     ${BACKUP_SIZE}"
log " Retention: ${BACKUP_RETENTION_DAYS} days"
log "══════════════════════════════════════"