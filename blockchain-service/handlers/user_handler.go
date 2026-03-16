package handlers

import (
	"net/http"

	"github.com/gin-gonic/gin"
	"github.com/hyperledger/fabric-gateway/pkg/client"
	"github.com/muhammadtalha198/blockchain-service/models"
	"github.com/muhammadtalha198/blockchain-service/services"
	"github.com/muhammadtalha198/blockchain-service/utils"
)

// RegisterUser — POST /api/users/register
// 1. decodes request body
// 2. calls service
// 3. sends response
func RegisterUser(contract *client.Contract) gin.HandlerFunc {
	return func(c *gin.Context) {

		// 1 — decode request body
		var req models.RegisterUserRequest
		if err := c.ShouldBindJSON(&req); err != nil {
			utils.SendError(c, http.StatusBadRequest, "Invalid request body")
			return
		}

		// 2 — call service (validation + fabric)
		if err := services.RegisterUser(contract, req); err != nil {
			utils.SendError(c, http.StatusInternalServerError, err.Error())
			return
		}

		// 3 — send response
		utils.SendSuccess(c, "User registered on blockchain", gin.H{
			"did": req.DID,
		})
	}
}
