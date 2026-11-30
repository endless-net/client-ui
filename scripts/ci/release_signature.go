package main

import (
	"crypto/ed25519"
	"encoding/hex"
	"errors"
	"os"
)

func signReleaseManifest(manifest, signature string) error {
	seed, err := hex.DecodeString(os.Getenv("WINDOWS_UPDATE_SEED"))
	if err != nil || len(seed) != ed25519.SeedSize {
		return errors.New("expected Ed25519 release seed")
	}
	public, err := hex.DecodeString(os.Getenv("WINDOWS_UPDATE_PUBLIC_KEY"))
	if err != nil || len(public) != ed25519.PublicKeySize {
		return errors.New("expected Ed25519 release public key")
	}
	message, err := os.ReadFile(manifest)
	if err != nil {
		return err
	}
	if len(message) > 16384 {
		return errors.New("release manifest exceeds size limit")
	}
	proof := ed25519.Sign(ed25519.NewKeyFromSeed(seed), message)
	if !ed25519.Verify(public, message, proof) {
		return errors.New("release seed differs from pinned key")
	}
	return os.WriteFile(signature, proof, 0644)
}
