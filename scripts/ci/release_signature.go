package main

import (
	"crypto/mldsa"
	"encoding/hex"
	"errors"
	"os"

	"github.com/endless-net/client-ui/tooling/internal/releaseproof"
)

func signReleaseManifest(manifest, signature string) error {
	seed, err := hex.DecodeString(os.Getenv("WINDOWS_UPDATE_SEED"))
	if err != nil || len(seed) != mldsa.PrivateKeySize {
		return errors.New("expected ML-DSA-65 release seed")
	}
	defer clear(seed)
	public, err := hex.DecodeString(os.Getenv("WINDOWS_UPDATE_PUBLIC_KEY"))
	if err != nil || len(public) != releaseproof.PublicKeySize {
		return errors.New("expected ML-DSA-65 release public key")
	}
	message, err := os.ReadFile(manifest)
	if err != nil {
		return err
	}
	if err := releaseproof.ValidateManifest(message, public); err != nil {
		return err
	}
	key, err := mldsa.NewPrivateKey(mldsa.MLDSA65(), seed)
	if err != nil {
		return err
	}
	proof, err := key.Sign(nil, message, nil)
	if err != nil {
		return err
	}
	if releaseproof.Verify(public, message, proof) != nil {
		return errors.New("release seed differs from pinned key")
	}
	encoded, err := releaseproof.EncodeDetached(public, message, proof)
	if err != nil {
		return err
	}
	return os.WriteFile(signature, encoded, 0644)
}
