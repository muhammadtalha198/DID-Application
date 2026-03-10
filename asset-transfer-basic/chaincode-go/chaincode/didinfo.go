package chaincode

import (
	"encoding/json"
	"fmt"
	"time"

	"github.com/hyperledger/fabric-contract-api-go/v2/contractapi"
)

// ============================================================
// DID Smart Contract — DID Platform
// Channel : didchannel
// Org     : Org1MSP only
// DB      : CouchDB
// Keys    : Composite keys → "DIDUser~<did>"
// ============================================================

type DIDContract struct {
	contractapi.Contract
}

// ============================================================
// DIDUser — On-Chain Data Model
// ============================================================
type DIDUser struct {
	DocType      string `json:"docType"`      // Always "DIDUser"
	DID          string `json:"did"`          // Unique Digital Identity
	Name         string `json:"name"`         // Full legal name
	Email        string `json:"email"`        // Email address
	Phone        string `json:"phone"`        // Phone number
	IDCardNumber string `json:"idCardNumber"` // CNIC / National ID
	PublicKey    string `json:"publicKey"`    // User's public key
	Address      string `json:"address"`      // Physical address
	MetaDataLink string `json:"metaDataLink"` // Link/hash to off-chain documents
	Verified     bool   `json:"verified"`     // Verified by DID Platform admin
	CreatedAt    string `json:"createdAt"`    // Set once on registration
	UpdatedAt    string `json:"updatedAt"`    // Updated on every change
}

// ============================================================
// CONSTANTS
// ============================================================
const (
	docTypeUser   = "DIDUser"
	orgMSP        = "Org1MSP"
	maxNameLen    = 200
	maxPhoneLen   = 32
	maxAddressLen = 500
	maxMetaLen    = 2048
)

// ============================================================
// HELPER — Composite ledger key → "DIDUser~<did>"
// ============================================================
func (c *DIDContract) getUserKey(
	ctx contractapi.TransactionContextInterface,
	did string,
) (string, error) {
	key, err := ctx.GetStub().CreateCompositeKey(docTypeUser, []string{did})
	if err != nil {
		return "", fmt.Errorf("failed to create composite key: %v", err)
	}
	return key, nil
}

// ============================================================
// HELPER — Fabric transaction timestamp (deterministic)
// Same value on all peers for the same transaction
// ============================================================
func getTxTimestamp(ctx contractapi.TransactionContextInterface) (string, error) {
	txTimestamp, err := ctx.GetStub().GetTxTimestamp()
	if err != nil {
		return "", fmt.Errorf("failed to get tx timestamp: %v", err)
	}
	return time.Unix(txTimestamp.Seconds, 0).UTC().Format(time.RFC3339), nil
}

// ============================================================
// HELPER — Verify caller is Org1MSP
// ============================================================
func (c *DIDContract) verifyOrg1(ctx contractapi.TransactionContextInterface) error {
	mspID, err := ctx.GetClientIdentity().GetMSPID()
	if err != nil {
		return fmt.Errorf("failed to get MSP ID: %v", err)
	}
	if mspID != orgMSP {
		return fmt.Errorf("unauthorized: only %s can perform this action, caller is: %s", orgMSP, mspID)
	}
	return nil
}

// ============================================================
// HELPER — Read user from ledger (internal use only)
// ============================================================
func (c *DIDContract) readUser(
	ctx contractapi.TransactionContextInterface,
	did string,
) (*DIDUser, string, error) {

	key, err := c.getUserKey(ctx, did)
	if err != nil {
		return nil, "", err
	}

	userJSON, err := ctx.GetStub().GetState(key)
	if err != nil {
		return nil, "", fmt.Errorf("failed to read from ledger: %v", err)
	}
	if userJSON == nil {
		return nil, "", fmt.Errorf("user not found: %s", did)
	}

	var user DIDUser
	if err := json.Unmarshal(userJSON, &user); err != nil {
		return nil, "", fmt.Errorf("failed to unmarshal user: %v", err)
	}

	return &user, key, nil
}

// ============================================================
// 1. RegisterUser — Create a new DID user on the ledger
// ============================================================
func (c *DIDContract) RegisterUser(
	ctx contractapi.TransactionContextInterface,
	did string,
	name string,
	email string,
	phone string,
	idCardNumber string,
	publicKey string,
	address string,
	metaDataLink string,
) error {

	// ── Input Validation ──────────────────────────────────
	if did == "" {
		return fmt.Errorf("DID cannot be empty")
	}

	// ── Caller Identity Check ─────────────────────────────
	if err := c.verifyOrg1(ctx); err != nil {
		return err
	}

	// ── Duplicate DID Check ───────────────────────────────
	key, err := c.getUserKey(ctx, did)
	if err != nil {
		return err
	}
	existing, err := ctx.GetStub().GetState(key)
	if err != nil {
		return fmt.Errorf("failed to read ledger: %v", err)
	}
	if existing != nil {
		return fmt.Errorf("DID already registered: %s", did)
	}

	// ── Get Fabric Timestamp ──────────────────────────────
	now, err := getTxTimestamp(ctx)
	if err != nil {
		return err
	}

	// ── Build and Write to Ledger ─────────────────────────
	user := DIDUser{
		DocType:      docTypeUser,
		DID:          did,
		Name:         name,
		Email:        email,
		Phone:        phone,
		IDCardNumber: idCardNumber,
		PublicKey:    publicKey,
		Address:      address,
		MetaDataLink: metaDataLink,
		Verified:     false,
		CreatedAt:    now,
		UpdatedAt:    now,
	}

	userJSON, err := json.Marshal(user)
	if err != nil {
		return fmt.Errorf("failed to marshal user: %v", err)
	}

	return ctx.GetStub().PutState(key, userJSON)
}

// ============================================================
// 2. UpdateUser — Generic JSON Patch
// Only send fields you want to change.
// Allowed  : name, phone, address, metaDataLink
// Protected: did, email, idCardNumber, publicKey,
//            verified, createdAt
// Example  : {"address":"New Lahore"}
//            {"phone":"+92300...","name":"Danish"}
// ============================================================
func (c *DIDContract) UpdateUser(
	ctx contractapi.TransactionContextInterface,
	did string,
	patchJSON string,
) error {

	if did == "" {
		return fmt.Errorf("DID cannot be empty")
	}
	if patchJSON == "" {
		return fmt.Errorf("patch JSON cannot be empty")
	}

	if err := c.verifyOrg1(ctx); err != nil {
		return err
	}

	user, key, err := c.readUser(ctx, did)
	if err != nil {
		return err
	}

	var patch map[string]interface{}
	if err := json.Unmarshal([]byte(patchJSON), &patch); err != nil {
		return fmt.Errorf("invalid patch JSON format: %v", err)
	}
	if len(patch) == 0 {
		return fmt.Errorf("at least one field must be provided to update")
	}

	// Allowed fields — everything else rejected
	allowedFields := map[string]bool{
		"name":         true,
		"phone":        true,
		"address":      true,
		"metaDataLink": true,
	}
	for field := range patch {
		if !allowedFields[field] {
			return fmt.Errorf("field '%s' is protected and cannot be updated", field)
		}
	}

	// Apply only fields that were provided
	if val, ok := patch["name"].(string); ok {
		if val == "" {
			return fmt.Errorf("name cannot be set to empty")
		}
		if len(val) > maxNameLen {
			return fmt.Errorf("name too long, max %d characters", maxNameLen)
		}
		user.Name = val
	}
	if val, ok := patch["phone"].(string); ok {
		if val == "" {
			return fmt.Errorf("phone cannot be set to empty")
		}
		if len(val) > maxPhoneLen {
			return fmt.Errorf("phone too long, max %d characters", maxPhoneLen)
		}
		user.Phone = val
	}
	if val, ok := patch["address"].(string); ok {
		if val == "" {
			return fmt.Errorf("address cannot be set to empty")
		}
		if len(val) > maxAddressLen {
			return fmt.Errorf("address too long, max %d characters", maxAddressLen)
		}
		user.Address = val
	}
	if val, ok := patch["metaDataLink"].(string); ok {
		if val == "" {
			return fmt.Errorf("metaDataLink cannot be set to empty")
		}
		if len(val) > maxMetaLen {
			return fmt.Errorf("metaDataLink too long, max %d characters", maxMetaLen)
		}
		user.MetaDataLink = val
	}

	now, err := getTxTimestamp(ctx)
	if err != nil {
		return err
	}
	user.UpdatedAt = now

	userJSON, err := json.Marshal(user)
	if err != nil {
		return fmt.Errorf("failed to marshal user: %v", err)
	}

	return ctx.GetStub().PutState(key, userJSON)
}

// ============================================================
// 3. SetVerified — Admin sets verified true/false
// ============================================================
func (c *DIDContract) SetVerified(
	ctx contractapi.TransactionContextInterface,
	did string,
	verified bool,
) error {

	if did == "" {
		return fmt.Errorf("DID cannot be empty")
	}

	if err := c.verifyOrg1(ctx); err != nil {
		return err
	}

	user, key, err := c.readUser(ctx, did)
	if err != nil {
		return err
	}

	if user.Verified == verified {
		return fmt.Errorf("verified status is already %v — no change needed", verified)
	}

	now, err := getTxTimestamp(ctx)
	if err != nil {
		return err
	}

	user.Verified = verified
	user.UpdatedAt = now

	userJSON, err := json.Marshal(user)
	if err != nil {
		return fmt.Errorf("failed to marshal user: %v", err)
	}

	return ctx.GetStub().PutState(key, userJSON)
}

// ============================================================
// 4. GetUser — Read one user by DID
// ============================================================
func (c *DIDContract) GetUser(
	ctx contractapi.TransactionContextInterface,
	did string,
) (*DIDUser, error) {

	if did == "" {
		return nil, fmt.Errorf("DID cannot be empty")
	}

	user, _, err := c.readUser(ctx, did)
	return user, err
}

// ============================================================
// 5. DeleteUser — Remove user from ledger by DID
// Note: record is removed from world state (CouchDB) but
// the transaction that created/updated it remains on the
// blockchain permanently — nothing is truly deleted
// ============================================================
func (c *DIDContract) DeleteUser(
	ctx contractapi.TransactionContextInterface,
	did string,
) error {

	if did == "" {
		return fmt.Errorf("DID cannot be empty")
	}

	if err := c.verifyOrg1(ctx); err != nil {
		return err
	}

	// Must exist before deleting
	_, key, err := c.readUser(ctx, did)
	if err != nil {
		return err
	}

	return ctx.GetStub().DelState(key)
}

