package main

import (
	"bytes"
	"context"
	"crypto/mldsa"
	"crypto/sha256"
	"encoding/hex"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/endless-net/client-ui/tooling/internal/releaseproof"
)

func TestWindowsUpdateProof(t *testing.T) {
	ctx, cancel := context.WithTimeout(t.Context(), time.Minute)
	defer cancel()
	dir := t.TempDir()
	private, err := mldsa.GenerateKey(mldsa.MLDSA65())
	if err != nil {
		t.Fatal(err)
	}
	public := private.PublicKey().Bytes()
	pin := hex.EncodeToString(public)
	t.Setenv("WINDOWS_UPDATE_SEED", hex.EncodeToString(private.Bytes()))
	manifest := filepath.Join(dir, "windows-update.json")
	signature := filepath.Join(dir, "windows-update.sig")
	body := fmt.Sprintf(`{"schema":2,"algorithm":"ml-dsa-65","key_id":"%s","repository":"endless-net/client-ui","version":"0.9.0","commit":"%s","msi":{"sha256":"%x","size":3}}`, releaseproof.KeyID(public), strings.Repeat("a", 40), sha256.Sum256([]byte{1, 2, 3}))
	if err := os.WriteFile(manifest, []byte(body), 0600); err != nil {
		t.Fatal(err)
	}
	t.Setenv("WINDOWS_UPDATE_PUBLIC_KEY", hex.EncodeToString(bytes.Repeat([]byte{1}, releaseproof.PublicKeySize)))
	if signReleaseManifest(manifest, signature) == nil {
		t.Fatal("accepted mismatched release key")
	}
	t.Setenv("WINDOWS_UPDATE_PUBLIC_KEY", pin)
	if err := signReleaseManifest(manifest, signature); err != nil {
		t.Fatal(err)
	}
	exe := filepath.Join(dir, "release-verify.exe")
	build := exec.CommandContext(ctx, "go", "build", "-ldflags", "-X main.publicKeyHex="+pin, "-o", exe, "../releaseverify")
	if output, err := build.CombinedOutput(); err != nil {
		t.Fatalf("%s: %v", output, err)
	}
	check := exec.CommandContext(ctx, "powershell.exe", "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass", "-File", "../tests/check-windows-update-proof.ps1", "-Fixture", dir)
	if output, err := check.CombinedOutput(); err != nil {
		t.Fatalf("%s: %v", output, err)
	}
}
