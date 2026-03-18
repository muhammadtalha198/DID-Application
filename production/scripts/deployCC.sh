#!/usr/bin/env bash

# Load all passwords and settings from .env
source "$(dirname "$0")/../.env"

# imports
source "$(dirname "$0")/utils.sh"

# Read all chaincode settings from .env
# No more hardcoded values or arguments
CHANNEL_NAME=${CHANNEL_NAME}
CC_NAME=${CHAINCODE_NAME}
CC_SRC_PATH=${CHAINCODE_PATH}
CC_SRC_LANGUAGE=${CHAINCODE_LANG}
CC_VERSION=${CHAINCODE_VERSION}
CC_SEQUENCE=${CHAINCODE_SEQUENCE}
CC_INIT_FCN="NA"
CC_END_POLICY="NA"
CC_COLL_CONFIG="NA"
DELAY="3"
MAX_RETRY="5"
VERBOSE="false"

println "executing with the following"
println "- CHANNEL_NAME: ${C_GREEN}${CHANNEL_NAME}${C_RESET}"
println "- CC_NAME: ${C_GREEN}${CC_NAME}${C_RESET}"
println "- CC_SRC_PATH: ${C_GREEN}${CC_SRC_PATH}${C_RESET}"
println "- CC_SRC_LANGUAGE: ${C_GREEN}${CC_SRC_LANGUAGE}${C_RESET}"
println "- CC_VERSION: ${C_GREEN}${CC_VERSION}${C_RESET}"
println "- CC_SEQUENCE: ${C_GREEN}${CC_SEQUENCE}${C_RESET}"

# No init required for DID chaincode
INIT_REQUIRED=""
CC_END_POLICY=""
CC_COLL_CONFIG=""

# Peer CLI needs core.yaml from this config dir (use absolute path and export for child scripts)
export FABRIC_CFG_PATH="$(cd "$(dirname "$0")/../config" && pwd)"

# import utils and envVar
. "$(dirname "$0")/envVar.sh"
. "$(dirname "$0")/ccutils.sh"

# Check jq is installed
# jq is needed to parse chaincode query output
function checkPrereqs() {
  jq --version > /dev/null 2>&1
  if [[ $? -ne 0 ]]; then
    errorln "jq command not found..."
    errorln "Install jq: https://stedolan.github.io/jq/download/"
    exit 1
  fi
}

checkPrereqs

# ─────────────────────────────────────
# STEP 1: Package chaincode
# Zips your chaincode into .tar.gz
# ─────────────────────────────────────
"$(dirname "$0")/packageCC.sh" \
  $CC_NAME \
  $CC_SRC_PATH \
  $CC_SRC_LANGUAGE \
  $CC_VERSION

# Get package ID
# This ID is used in approve step
PACKAGE_ID=$(peer lifecycle chaincode \
  calculatepackageid ${CC_NAME}.tar.gz)

# ─────────────────────────────────────
# STEP 2: Install on peer0
# Copies package to peer0
# ─────────────────────────────────────
infoln "Installing chaincode on peer0.org1..."
installChaincode 1

# ─────────────────────────────────────
# STEP 3: Query installed
# Confirms package is on peer0
# ─────────────────────────────────────
queryInstalled 1

# ─────────────────────────────────────
# STEP 4: Approve for Org1
# Org1 votes yes for this chaincode
# ─────────────────────────────────────
approveForMyOrg 1

# ─────────────────────────────────────
# STEP 5: Check commit readiness
# Confirms Org1 has approved
# Must show Org1MSP: true
# ─────────────────────────────────────
checkCommitReadiness 1 "\"Org1MSP\": true"

# ─────────────────────────────────────
# STEP 6: Commit chaincode
# Chaincode goes live on channel
# peer0 starts chaincode container
# ─────────────────────────────────────
commitChaincodeDefinition 1

# ─────────────────────────────────────
# STEP 7: Query committed
# Confirms chaincode is live
# ─────────────────────────────────────
queryCommitted 1

infoln "Chaincode initialization is not required"

exit 0