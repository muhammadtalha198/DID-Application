package main

import (
	"fmt"

	"github.com/muhammadtalha198/blockchain-service/config"
	"github.com/muhammadtalha198/blockchain-service/fabric"
	"github.com/muhammadtalha198/blockchain-service/routes"
)

func main() {

	// Step 1 — connect to Fabric
	contract, gw, conn := fabric.Connect()
	defer gw.Close()
	defer conn.Close()

	fmt.Println("✅ Connected to Fabric —", config.ChannelName)

	// Step 2 — start Gin server with all routes
	r := routes.SetupRoutes(contract)

	fmt.Println("🚀 Server running on http://localhost:" + config.Port)
	r.Run(":" + config.Port)
}
