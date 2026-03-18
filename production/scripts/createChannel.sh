#!/usr/bin/env bash

# Load all passwords and settings from .env
source "$(dirname "$0")/../.env"

# imports
. "$(dirname "$0")/envVar.sh"

# Read channel name from .env
# No more hardcoded mychannel
DELAY="3"
MAX_RETRY="5"
VERBOSE="false"

# Keep output deterministic on re-runs
: > log.txt

: ${CONTAINER_CLI:="docker"}
if command -v ${CONTAINER_CLI}-compose > /dev/null 2>&1; then
    : ${CONTAINER_CLI_COMPOSE:="${CONTAINER_CLI}-compose"}
else
    : ${CONTAINER_CLI_COMPOSE:="${CONTAINER_CLI} compose"}
fi
infoln "Using ${CONTAINER_CLI} and ${CONTAINER_CLI_COMPOSE}"

if [ ! -d "channel-artifacts" ]; then
  mkdir channel-artifacts
fi

# STEP 1: Create channel genesis block
# configtxgen reads configtx.yaml and
# creates the channel block file
# Profile ChannelUsingRaft matches
# what we have in configtx.yaml
createChannelGenesisBlock() {
  # Set path to our configtx folder
  # where configtx.yaml lives
  export FABRIC_CFG_PATH="$(cd "$(dirname "$0")/../configtx" && pwd)"

  which configtxgen
  if [ "$?" -ne 0 ]; then
    fatalln "configtxgen tool not found."
  fi

  configtxgen \
    -profile ChannelUsingRaft \
    -outputBlock ./channel-artifacts/${CHANNEL_NAME}.block \
    -channelID ${CHANNEL_NAME}
  res=$?

  verifyResult $res "Failed to generate channel configuration block"
}

# STEP 2: Create channel on orderer
# Sends channel block to orderer
# Orderer creates the channel
createChannel() {
  local rc=1
  local COUNTER=1

  infoln "Adding orderer to channel"
  while [ $rc -ne 0 -a $COUNTER -lt $MAX_RETRY ]; do
    sleep $DELAY
    bash "$(dirname "$0")/orderer.sh" "${CHANNEL_NAME}" > /dev/null 2>&1
    res=$?
    let rc=$res
    COUNTER=$(expr $COUNTER + 1)
  done
  cat log.txt
  verifyResult $res "Channel creation failed"
}

# STEP 3: Join peer to channel
# peer0 downloads channel genesis block
# and joins the channel
joinChannel() {
  ORG=$1
  # peer CLI needs core.yaml, so use production/config
  export FABRIC_CFG_PATH="$(cd "$(dirname "$0")/../config" && pwd)"
  setGlobals $ORG

  local rc=1
  local COUNTER=1

  while [ $rc -ne 0 -a $COUNTER -lt $MAX_RETRY ]; do
    sleep $DELAY
    peer channel join -b $BLOCKFILE >&log.txt
    res=$?
    # If the peer already joined, treat as success (idempotent).
    if [ $res -ne 0 ] && grep -qiE "ledger \\[${CHANNEL_NAME}\\] already exists|already exists with state" log.txt; then
      res=0
    fi
    let rc=$res
    COUNTER=$(expr $COUNTER + 1)
  done
  cat log.txt
  verifyResult $res "After $MAX_RETRY attempts, peer0.org${ORG} has failed to join channel '$CHANNEL_NAME'"
}

# STEP 4: Set anchor peer
# Sets peer0 as anchor peer for Org1
# Required for gossip protocol
setAnchorPeer() {
  ORG=$1
  . "$(dirname "$0")/setAnchorPeer.sh" $ORG $CHANNEL_NAME
}

# ─────────────────────────────────────
# MAIN EXECUTION
# Runs all 4 steps in order
# ─────────────────────────────────────

BLOCKFILE="./channel-artifacts/${CHANNEL_NAME}.block"

# Step 1: Generate channel genesis block
infoln "Generating channel genesis block '${CHANNEL_NAME}.block'"
createChannelGenesisBlock

# Step 2: Create channel on orderer
infoln "Creating channel ${CHANNEL_NAME}"
createChannel
successln "Channel '${CHANNEL_NAME}' created"

# Step 3: Join peer0 to channel
infoln "Joining org1 peer to the channel..."
joinChannel 1

# Step 4: Set anchor peer
infoln "Setting anchor peer for org1..."
setAnchorPeer 1

successln "Channel '${CHANNEL_NAME}' joined successfully"