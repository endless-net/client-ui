package main

import (
	"crypto/mldsa"
	"encoding/hex"
	"fmt"
	"os"
	"path/filepath"
	"testing"

	"github.com/endless-net/client-ui/tooling/internal/releaseproof"
)

func TestPublisherCreatesMLDSA65ProofForPinnedManifest(t *testing.T) {
	key, err := mldsa.GenerateKey(mldsa.MLDSA65())
	if err != nil {
		t.Fatal(err)
	}
	public := key.PublicKey().Bytes()
	t.Setenv("WINDOWS_UPDATE_SEED", hex.EncodeToString(key.Bytes()))
	t.Setenv("WINDOWS_UPDATE_PUBLIC_KEY", hex.EncodeToString(public))
	dir := t.TempDir()
	manifest, signature := filepath.Join(dir, "manifest.json"), filepath.Join(dir, "proof.sig")
	message := []byte(fmt.Sprintf(`{"schema":2,"algorithm":"ml-dsa-65","key_id":%q,"repository":"endless-net/client-ui"}`, releaseproof.KeyID(public)))
	if err := os.WriteFile(manifest, message, 0600); err != nil {
		t.Fatal(err)
	}
	if err := signReleaseManifest(manifest, signature); err != nil {
		t.Fatal(err)
	}
	proof, err := os.ReadFile(signature)
	if err != nil {
		t.Fatal(err)
	}
	if err := releaseproof.VerifyDetached(public, message, proof); err != nil {
		t.Fatal(err)
	}
	other, err := mldsa.GenerateKey(mldsa.MLDSA65())
	if err != nil {
		t.Fatal(err)
	}
	t.Setenv("WINDOWS_UPDATE_SEED", hex.EncodeToString(other.Bytes()))
	if signReleaseManifest(manifest, signature) == nil {
		t.Fatal("mismatched release seed accepted")
	}
	t.Setenv("WINDOWS_UPDATE_PUBLIC_KEY", "")
	if signReleaseManifest(manifest, signature) == nil {
		t.Fatal("missing trust pin accepted")
	}
}
