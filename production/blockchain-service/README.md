# blockchain-service

Go + Gin backend service for the DID Platform.
Connects to Hyperledger Fabric and exposes REST API endpoints.

## Folder Structure

```
blockchain-service/
├── cmd/server/main.go       ← entry point
├── config/config.go         ← all constants and paths
├── fabric/chaincodesdk.go   ← gRPC connection + chaincode calls
├── models/user.go           ← request/response structs
├── services/user_service.go ← business logic + validation
├── handlers/user_handler.go ← HTTP request/response
├── routes/routes.go         ← Gin route registration
├── utils/response.go        ← sendSuccess, sendError helpers
├── middleware/auth.go        ← JWT auth (coming later)
├── go.mod
└── README.md
```

## Setup

### 1. Set environment variable
```bash
export TEST_NETWORK_PATH=/home/you/fabric-samples/test-network
```

### 2. Install dependencies
```bash
go mod tidy
```

### 3. Run the server
```bash
go run cmd/server/main.go
```

## API Endpoints

### Register User
```
POST http://localhost:8080/api/users/register

Body:
{
    "did":          "did:example:user001",
    "name":         "Muhammad Talha",
    "email":        "talha@did.pk",
    "phone":        "+923001234567",
    "idCardNumber": "35202-1234567-1",
    "publicKey":    "pk_abc123",
    "address":      "Lahore, Pakistan",
    "metaDataLink": "ipfs://QmExampleHash"
}

Response:
{
    "success": true,
    "message": "User registered on blockchain",
    "data": { "did": "did:example:user001" }
}
```

## Flow

```
Postman / FastAPI
      ↓  POST /api/users/register
routes/routes.go         → points to handler
      ↓
handlers/user_handler.go → decodes request body
      ↓
services/user_service.go → validates fields
      ↓
fabric/chaincodesdk.go   → SubmitTransaction to Fabric
      ↓
Blockchain Ledger ✅
```
