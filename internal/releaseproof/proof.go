// Package releaseproof defines the Windows update manifest signature contract.
package releaseproof

import (
	"bytes"
	"crypto/mldsa"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"io"
)

const (
	Schema          = 2
	Algorithm       = "ml-dsa-65"
	PublicKeySize   = 1952
	SignatureSize   = 3309
	ManifestLimit   = 16384
	DetachedVersion = 2
	// Canonical envelope is 4550 bytes; the finite cap also permits whitespace.
	DetachedLimit = 4608
)

type detached struct {
	Version   int    `json:"version"`
	Algorithm string `json:"algorithm"`
	KeyID     string `json:"key_id"`
	Signature []byte `json:"signature"`
}

func EncodeDetached(public, message, signature []byte) ([]byte, error) {
	if err := Verify(public, message, signature); err != nil {
		return nil, err
	}
	return json.Marshal(detached{DetachedVersion, Algorithm, KeyID(public), signature})
}

func VerifyDetached(public, message, encoded []byte) error {
	if len(encoded) > DetachedLimit {
		return errors.New("release proof exceeds size limit")
	}
	var proof detached
	decoder := json.NewDecoder(bytes.NewReader(encoded))
	decoder.DisallowUnknownFields()
	if decoder.Decode(&proof) != nil || decoder.Decode(new(any)) != io.EOF || proof.Version != DetachedVersion || proof.Algorithm != Algorithm || proof.KeyID != KeyID(public) {
		return errors.New("invalid detached release proof")
	}
	return Verify(public, message, proof.Signature)
}

func KeyID(public []byte) string {
	hash := sha256.Sum256(public)
	return Algorithm + ":" + hex.EncodeToString(hash[:])
}

func ValidateManifest(message, public []byte) error {
	var metadata struct {
		Schema     int    `json:"schema"`
		Algorithm  string `json:"algorithm"`
		KeyID      string `json:"key_id"`
		Repository string `json:"repository"`
	}
	if len(public) != PublicKeySize || len(message) > ManifestLimit || json.Unmarshal(message, &metadata) != nil ||
		metadata.Schema != Schema || metadata.Algorithm != Algorithm || metadata.KeyID != KeyID(public) || metadata.Repository != "endless-net/client-ui" {
		return errors.New("invalid release signature metadata")
	}
	return nil
}

// Verify authenticates the original manifest bytes with an empty FIPS 204 context.
func Verify(public, message, signature []byte) error {
	if err := ValidateManifest(message, public); err != nil {
		return err
	}
	if len(signature) != SignatureSize {
		return errors.New("invalid release signature size")
	}
	key, err := mldsa.NewPublicKey(mldsa.MLDSA65(), public)
	if err != nil {
		return err
	}
	return mldsa.Verify(key, message, signature, nil)
}
