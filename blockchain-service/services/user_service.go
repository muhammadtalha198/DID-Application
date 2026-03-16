package services

import (
	"fmt"

	"github.com/hyperledger/fabric-gateway/pkg/client"
	"github.com/muhammadtalha198/blockchain-service/fabric"
	"github.com/muhammadtalha198/blockchain-service/models"
)

// RegisterUser — validates request then calls fabric
func RegisterUser(contract *client.Contract, req models.RegisterUserRequest) error {

	// validate required fields
	if req.DID == "" {
		return fmt.Errorf("DID is required")
	}
	if req.Name == "" {
		return fmt.Errorf("name is required")
	}
	if req.Email == "" {
		return fmt.Errorf("email is required")
	}

	// call fabric
	return fabric.RegisterUser(contract, req)
}
