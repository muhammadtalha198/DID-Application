package fabric

import (
	"crypto/x509"
	"fmt"
	"os"
	"path"
	"time"

	"github.com/hyperledger/fabric-gateway/pkg/client"
	"github.com/hyperledger/fabric-gateway/pkg/hash"
	"github.com/hyperledger/fabric-gateway/pkg/identity"
	"github.com/muhammadtalha198/blockchain-service/config"
	"github.com/muhammadtalha198/blockchain-service/models"
	"google.golang.org/grpc"
	"google.golang.org/grpc/credentials"
)

// ============================================================
// CONNECT — opens gRPC connection and returns contract
// Call defer gw.Close() and defer conn.Close() in main.go
// ============================================================
func Connect() (*client.Contract, *client.Gateway, *grpc.ClientConn) {

	// Step 1 — gRPC connection to the peer
	conn := newGrpcConnection()

	// Step 2 — Gateway connection (identity + signer)
	gw, err := client.Connect(
		newIdentity(),
		client.WithSign(newSign()),
		client.WithHash(hash.SHA256),
		client.WithClientConnection(conn),
		client.WithEvaluateTimeout(5*time.Second),
		client.WithEndorseTimeout(15*time.Second),
		client.WithSubmitTimeout(5*time.Second),
		client.WithCommitStatusTimeout(1*time.Minute),
	)
	if err != nil {
		panic(fmt.Errorf("failed to connect gateway: %w", err))
	}

	// Step 3 — get channel and contract
	network := gw.GetNetwork(config.ChannelName)
	contract := network.GetContractWithName(config.ChaincodeName, config.ContractName)

	return contract, gw, conn
}

// ============================================================
// newGrpcConnection — creates a gRPC connection to the peer
// ============================================================
func newGrpcConnection() *grpc.ClientConn {
	certificatePEM, err := os.ReadFile(config.TLSCertPath)
	if err != nil {
		panic(fmt.Errorf("failed to read TLS certificate file: %w", err))
	}

	certificate, err := identity.CertificateFromPEM(certificatePEM)
	if err != nil {
		panic(err)
	}

	certPool := x509.NewCertPool()
	certPool.AddCert(certificate)
	transportCredentials := credentials.NewClientTLSFromCert(certPool, config.PeerHostOverride)
	//     connection, err := grpc.NewClient(config.PeerEndpoint, grpc.WithTransportCredentials(transportCredentials))
	connection, err := grpc.Dial(config.PeerEndpoint, grpc.WithTransportCredentials(transportCredentials))
	if err != nil {
		panic(fmt.Errorf("failed to create gRPC connection: %w", err))
	}

	return connection
}

// ============================================================
// newIdentity — loads client certificate (who you are)
// ============================================================
func newIdentity() *identity.X509Identity {
	certificatePEM, err := readFirstFile(config.CertPath)
	if err != nil {
		panic(fmt.Errorf("failed to read certificate file: %w", err))
	}

	certificate, err := identity.CertificateFromPEM(certificatePEM)
	if err != nil {
		panic(err)
	}

	id, err := identity.NewX509Identity(config.MSPID, certificate)
	if err != nil {
		panic(err)
	}

	return id
}

// ============================================================
// newSign — loads client private key (signs transactions)
// ============================================================
func newSign() identity.Sign {
	privateKeyPEM, err := readFirstFile(config.KeyPath)
	if err != nil {
		panic(fmt.Errorf("failed to read private key file: %w", err))
	}

	privateKey, err := identity.PrivateKeyFromPEM(privateKeyPEM)
	if err != nil {
		panic(err)
	}

	sign, err := identity.NewPrivateKeySign(privateKey)
	if err != nil {
		panic(err)
	}

	return sign
}

// ============================================================
// readFirstFile — reads first file in a directory
// keystore and signcerts folders have one auto-generated file
// ============================================================
func readFirstFile(dirPath string) ([]byte, error) {
	dir, err := os.Open(dirPath)
	if err != nil {
		return nil, err
	}
	defer dir.Close()

	fileNames, err := dir.Readdirnames(1)
	if err != nil {
		return nil, err
	}
	if len(fileNames) == 0 {
		return nil, fmt.Errorf("no files found in directory: %s", dirPath)
	}

	return os.ReadFile(path.Join(dirPath, fileNames[0]))
}

// ============================================================
// CHAINCODE TRANSACTIONS
// ============================================================

// RegisterUser submits a transaction to register a new DID user on the ledger.
func RegisterUser(contract *client.Contract, req models.RegisterUserRequest) error {
	fmt.Printf("--> Submit Transaction: RegisterUser | DID: %s\n", req.DID)

	_, err := contract.SubmitTransaction(
		"RegisterUser",
		req.DID,
		req.Name,
		req.Email,
		req.Phone,
		req.IDCardNumber,
		req.PublicKey,
		req.Address,
		req.MetaDataLink,
	)
	if err != nil {
		return fmt.Errorf("RegisterUser failed: %w", err)
	}

	fmt.Println("*** Transaction committed successfully")
	return nil
}
