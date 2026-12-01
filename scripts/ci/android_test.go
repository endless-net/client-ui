package main

import (
	"archive/tar"
	"compress/gzip"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestAndroidReleaseVersionCode(t *testing.T) {
	previous := 0
	for _, tag := range []string{"v0.13.9", "v0.13.10", "v0.14.0"} {
		code, err := androidVersionCode(tag)
		if err != nil || code <= previous {
			t.Fatalf("non-increasing Android code for %s: %d / %v", tag, code, err)
		}
		previous = code
	}
	for _, tag := range []string{"v0.13.1000000", "v0.2100.0", "v1.14.0"} {
		if _, err := androidVersionCode(tag); err == nil {
			t.Fatalf("accepted out-of-range tag %s", tag)
		}
	}
}

func TestAndroidArchiveRequiresOneRegularRuntime(t *testing.T) {
	for _, test := range []struct {
		name    string
		entries []byte
		valid   bool
	}{{"valid", []byte{tar.TypeReg}, true}, {"duplicate", []byte{tar.TypeReg, tar.TypeReg}, false}, {"symlink", []byte{tar.TypeSymlink}, false}, {"missing", nil, false}} {
		t.Run(test.name, func(t *testing.T) {
			path := filepath.Join(t.TempDir(), "runtime.tar.gz")
			file, err := os.Create(path)
			if err != nil {
				t.Fatal(err)
			}
			compressed := gzip.NewWriter(file)
			writer := tar.NewWriter(compressed)
			for _, kind := range test.entries {
				header := &tar.Header{Name: "client", Typeflag: kind, Mode: 0o755}
				if kind == tar.TypeReg {
					header.Size = 1
				} else {
					header.Linkname = "/outside"
				}
				if err := writer.WriteHeader(header); err != nil {
					t.Fatal(err)
				}
				if kind == tar.TypeReg {
					if _, err := writer.Write([]byte{1}); err != nil {
						t.Fatal(err)
					}
				}
			}
			for _, close := range []func() error{writer.Close, compressed.Close, file.Close} {
				if err := close(); err != nil {
					t.Fatal(err)
				}
			}
			_, err = androidRuntimeFile(path)
			if (err == nil) != test.valid {
				t.Fatalf("unexpected archive result: %v", err)
			}
		})
	}
}

func TestAndroidReleaseSigner(t *testing.T) {
	fingerprint := strings.Repeat("a", 64)
	report := "Signer #1 certificate SHA-256 digest: " + fingerprint
	if err := verifyAndroidSigner(report, fingerprint); err != nil {
		t.Fatal(err)
	}
	for _, invalid := range []string{"", report + "\n" + report, "Signer #1 certificate SHA-256 digest: " + strings.Repeat("b", 64)} {
		if err := verifyAndroidSigner(invalid, fingerprint); err == nil {
			t.Fatal("accepted missing, duplicate, or different signer")
		}
	}
}
