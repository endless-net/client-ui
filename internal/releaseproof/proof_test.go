package releaseproof

import (
	"crypto/ed25519"
	"crypto/mldsa"
	"crypto/sha256"
	"encoding/json"
	"fmt"
	"strings"
	"testing"
)

func TestReleaseProofBindsOriginalManifestAndPinnedMLDSA65Key(t *testing.T) {
	key, err := mldsa.GenerateKey(mldsa.MLDSA65())
	if err != nil {
		t.Fatal(err)
	}
	public := key.PublicKey().Bytes()
	message := []byte(fmt.Sprintf(`{"schema":2,"algorithm":"ml-dsa-65","key_id":%q,"repository":"endless-net/client-ui"}`, KeyID(public)))
	proof, err := key.Sign(nil, message, nil)
	if err != nil {
		t.Fatal(err)
	}
	if err := Verify(public, message, proof); err != nil {
		t.Fatal(err)
	}
	encoded, err := EncodeDetached(public, message, proof)
	if err != nil {
		t.Fatal(err)
	}
	if err := VerifyDetached(public, message, encoded); err != nil {
		t.Fatal(err)
	}
	for name, text := range map[string][]byte{
		"raw-signature": proof,
		"version":       []byte(strings.Replace(string(encoded), `"version":2`, `"version":1`, 1)),
		"algorithm":     []byte(strings.Replace(string(encoded), `"algorithm":"ml-dsa-65"`, `"algorithm":"ed25519"`, 1)),
		"key-id":        []byte(strings.Replace(string(encoded), KeyID(public), "unknown", 1)),
		"trailing-json": append(append([]byte(nil), encoded...), []byte(`{}`)...),
		"oversized":     append(append([]byte(nil), encoded...), []byte(strings.Repeat(" ", DetachedLimit-len(encoded)+1))...),
	} {
		t.Run("detached-"+name, func(t *testing.T) {
			if VerifyDetached(public, message, text) == nil {
				t.Fatal("invalid detached proof accepted")
			}
		})
	}
	var envelope detached
	if err := json.Unmarshal(encoded, &envelope); err != nil {
		t.Fatal(err)
	}
	envelope.Signature[0] ^= 1
	tampered, err := json.Marshal(envelope)
	if err != nil {
		t.Fatal(err)
	}
	if VerifyDetached(public, message, tampered) == nil {
		t.Fatal("corrupt detached signature accepted")
	}
	boundedProof := append(append([]byte(nil), encoded...), []byte(strings.Repeat(" ", DetachedLimit-len(encoded)))...)
	if err := VerifyDetached(public, message, boundedProof); err != nil {
		t.Fatal(err)
	}
	other, err := mldsa.GenerateKey(mldsa.MLDSA65())
	if err != nil {
		t.Fatal(err)
	}
	contextProof, err := key.Sign(nil, message, &mldsa.Options{Context: "other-purpose"})
	if err != nil {
		t.Fatal(err)
	}
	hash := sha256.Sum256(message)
	hashProof, err := key.Sign(nil, hash[:], nil)
	if err != nil {
		t.Fatal(err)
	}
	legacy := ed25519.NewKeyFromSeed(make([]byte, ed25519.SeedSize))
	for name, candidate := range map[string]struct{ public, message, signature []byte }{
		"wrong-key":           {other.PublicKey().Bytes(), message, proof},
		"short-key":           {public[:len(public)-1], message, proof},
		"long-key":            {append(append([]byte(nil), public...), 0), message, proof},
		"tampered-manifest":   {public, append(append([]byte(nil), message...), ' '), proof},
		"truncated-signature": {public, message, proof[:len(proof)-1]},
		"oversized-signature": {public, message, append(append([]byte(nil), proof...), 0)},
		"legacy-signature":    {public, message, ed25519.Sign(legacy, message)},
		"context":             {public, message, contextProof},
		"prehashed":           {public, message, hashProof},
	} {
		t.Run(name, func(t *testing.T) {
			if Verify(candidate.public, candidate.message, candidate.signature) == nil {
				t.Fatal("invalid proof accepted")
			}
		})
	}
	for name, text := range map[string]string{
		"schema":     strings.Replace(string(message), `"schema":2`, `"schema":1`, 1),
		"algorithm":  strings.Replace(string(message), `"algorithm":"ml-dsa-65"`, `"algorithm":"ed25519"`, 1),
		"key-id":     strings.Replace(string(message), KeyID(public), KeyID(other.PublicKey().Bytes()), 1),
		"repository": strings.Replace(string(message), "endless-net/client-ui", "other/repository", 1),
	} {
		t.Run(name, func(t *testing.T) {
			// Even a genuine signature cannot reinterpret another format or key ID.
			proof, err := key.Sign(nil, []byte(text), nil)
			if err != nil {
				t.Fatal(err)
			}
			if Verify(public, []byte(text), proof) == nil {
				t.Fatal("invalid metadata accepted")
			}
		})
	}
	bounded := append(append([]byte(nil), message...), []byte(strings.Repeat(" ", ManifestLimit-len(message)))...)
	proof, err = key.Sign(nil, bounded, nil)
	if err != nil {
		t.Fatal(err)
	}
	if err := Verify(public, bounded, proof); err != nil {
		t.Fatal(err)
	}
	if Verify(public, append(bounded, ' '), proof) == nil {
		t.Fatal("oversized manifest accepted")
	}
}
