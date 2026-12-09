package main

import (
	"encoding/base64"
	"encoding/hex"
	"fmt"
	"io"
	"os"

	"github.com/endless-net/client-ui/tooling/internal/releaseproof"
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
	if err != nil || len(public) != releaseproof.PublicKeySize {
		os.Exit(1)
	}
	message, err := boundedFile(os.Args[1], releaseproof.ManifestLimit)
	if err != nil {
		os.Exit(1)
	}
	signature, err := boundedFile(os.Args[2], releaseproof.DetachedLimit)
	if err != nil || releaseproof.VerifyDetached(public, message, signature) != nil {
		os.Exit(1)
	}
	fmt.Println(base64.StdEncoding.EncodeToString(message))
}
