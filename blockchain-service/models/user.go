package models

// RegisterUserRequest — JSON body sent by your Web2 app / Postman
type RegisterUserRequest struct {
	DID          string `json:"did"`
	Name         string `json:"name"`
	Email        string `json:"email"`
	Phone        string `json:"phone"`
	IDCardNumber string `json:"idCardNumber"`
	PublicKey    string `json:"publicKey"`
	Address      string `json:"address"`
	MetaDataLink string `json:"metaDataLink"`
}
