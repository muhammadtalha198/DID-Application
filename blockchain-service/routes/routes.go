package routes

import (
	"github.com/gin-gonic/gin"
	"github.com/hyperledger/fabric-gateway/pkg/client"
	"github.com/muhammadtalha198/blockchain-service/handlers"
)

// SetupRoutes registers all API routes and returns the Gin engine
func SetupRoutes(contract *client.Contract) *gin.Engine {
	r := gin.Default()

	// user routes group
	users := r.Group("/api/users")
	{
		users.POST("/register", handlers.RegisterUser(contract))

		// add more routes here later:
		// users.GET("/get",       handlers.GetUser(contract))
		// users.PUT("/update",    handlers.UpdateUser(contract))
		// users.PUT("/verify",    handlers.SetVerified(contract))
		// users.DELETE("/delete", handlers.DeleteUser(contract))
	}

	return r
}
