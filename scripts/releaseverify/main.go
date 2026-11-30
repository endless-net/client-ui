package main

import (
	"crypto/ed25519"
	"encoding/base64"
	"encoding/hex"
	"fmt"
	"io"
	"os"
)

// Set by the MSI build from the release channel public key.
var publicKeyHex string

func boundedFile(path string, limit int64) ([]byte, error) {
	f, err := os.Open(path)
	if err != nil {
		return nil, err
	}
	defer func() { _ = f.Close() }()
	b, err := io.ReadAll(io.LimitReader(f, limit+1))
	if int64(len(b)) > limit {
		return nil, fmt.Errorf("file exceeds size limit")
	}
	return b, err
}

func main() {
	if len(os.Args) != 3 {
		os.Exit(1)
	}
	public, err := hex.DecodeString(publicKeyHex)
	if err != nil || len(public) != ed25519.PublicKeySize {
		os.Exit(1)
	}
	message, err := boundedFile(os.Args[1], 16384)
	if err != nil {
		os.Exit(1)
	}
	signature, err := boundedFile(os.Args[2], ed25519.SignatureSize)
	if err != nil || !ed25519.Verify(public, message, signature) {
		os.Exit(1)
	}
	fmt.Println(base64.StdEncoding.EncodeToString(message))
}
