package main

import (
	"archive/tar"
	"compress/gzip"
	"context"
	"debug/elf"
	"errors"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"strconv"
	"strings"
)

func (r runner) buildAndroid(ctx context.Context, pin installer, target artifact, out string) error {
	if _, err := r.state(ctx); err != nil {
		return err
	}
	if err := r.verifyFlutter(ctx); err != nil {
		return err
	}
	app := filepath.Join(r.root, target.Module)
	tag, _, err := desktopVersion(app, os.Getenv("GITHUB_REF"))
	if err != nil {
		return err
	}
	mode := "debug"
	if strings.HasPrefix(os.Getenv("GITHUB_REF"), "refs/tags/") {
		mode = "release"
		for _, name := range []string{"ENDLESSNET_ANDROID_KEYSTORE", "ENDLESSNET_ANDROID_STORE_PASSWORD",
			"ENDLESSNET_ANDROID_KEY_ALIAS", "ENDLESSNET_ANDROID_KEY_PASSWORD", "ANDROID_RELEASE_CERT_SHA256"} {
			if os.Getenv(name) == "" {
				return fmt.Errorf("missing Android release signing variable %s", name)
			}
		}
	}
	code, err := androidVersionCode(tag)
	if err != nil {
		return err
	}
	if err := r.installAndroidRuntime(ctx, app, pin); err != nil {
		return err
	}
	if err := r.exec(ctx, app, nil, "flutter", "pub", "get", "--enforce-lockfile"); err != nil {
		return err
	}
	if err := r.exec(ctx, app, nil, "flutter", "build", "apk", "--"+mode, "--no-pub",
		"--target-platform=android-arm64,android-x64",
		"--build-name="+tag[1:], "--build-number="+strconv.Itoa(code)); err != nil {
		return err
	}
	apk := filepath.Join(app, "build", "app", "outputs", "flutter-apk", "app-"+mode+".apk")
	if mode == "release" {
		report, err := r.output(ctx, "apksigner", "verify", "--print-certs", "--min-sdk-version", "28", apk)
		if err != nil {
			return err
		}
		if err := verifyAndroidSigner(report, os.Getenv("ANDROID_RELEASE_CERT_SHA256")); err != nil {
			return err
		}
	}
	if err := os.MkdirAll(out, 0o755); err != nil {
		return err
	}
	destination := filepath.Join(out, target.archive())
	data, err := os.ReadFile(apk)
	if err != nil {
		return err
	}
	if err := os.WriteFile(destination, data, 0o644); err != nil {
		return err
	}
	return r.writeIdentity(ctx, destination, target.Target.key(), &pin)
}

func verifyAndroidSigner(report, expected string) error {
	expected = strings.ToLower(strings.TrimSpace(expected))
	if len(expected) != 64 || strings.IndexFunc(expected, func(r rune) bool { return !strings.ContainsRune("0123456789abcdef", r) }) >= 0 {
		return errors.New("invalid Android release certificate SHA-256")
	}
	const prefix = "Signer #"
	const digest = " certificate SHA-256 digest: "
	count := 0
	for _, line := range strings.Split(report, "\n") {
		if !strings.HasPrefix(line, prefix) {
			continue
		}
		_, value, ok := strings.Cut(line, digest)
		if !ok {
			continue
		}
		count++
		if !strings.EqualFold(strings.TrimSpace(value), expected) {
			return errors.New("signer certificate of the Android APK differs from the release key")
		}
	}
	if count != 1 {
		return errors.New("expected exactly one release signer in the Android APK")
	}
	return nil
}

func androidVersionCode(tag string) (int, error) {
	parts := strings.Split(strings.TrimPrefix(tag, "v"), ".")
	if !releaseTag.MatchString(tag) || len(parts) != 3 {
		return 0, errors.New("invalid Android release tag")
	}
	minor, minorErr := strconv.Atoi(parts[1])
	patch, patchErr := strconv.Atoi(parts[2])
	if minorErr != nil || patchErr != nil || minor > 2099 || patch >= 1_000_000 {
		return 0, errors.New("release tag exceeds Android versionCode bounds")
	}
	return minor*1_000_000 + patch + 1, nil
}

func (r runner) installAndroidRuntime(ctx context.Context, app string, pin installer) error {
	dir, err := os.MkdirTemp("", "endlessnet-android-")
	if err != nil {
		return err
	}
	defer cleanup(dir)
	if err := r.exec(ctx, r.root, nil, "gh", "release", "download", pin.ClientTag, "--repo", "endless-net/client", "--dir", dir,
		"--pattern", "client-"+pin.ClientTag+"-android-*.tar.gz", "--pattern", "checksums.txt", "--pattern", "source.json"); err != nil {
		return err
	}
	var source struct {
		Component string
		Commit    string
		Tag       string
	}
	if err := readJSON(filepath.Join(dir, "source.json"), &source); err != nil {
		return err
	}
	if source.Component != "client" || source.Commit != pin.ClientCommit || source.Tag != pin.ClientTag {
		return errors.New("source metadata does not identify the pinned Client release for Android")
	}
	checksums, err := os.ReadFile(filepath.Join(dir, "checksums.txt"))
	if err != nil {
		return err
	}
	for _, abi := range []struct {
		arch, directory string
		machine         elf.Machine
	}{{"amd64", "x86_64", elf.EM_X86_64}, {"arm64", "arm64-v8a", elf.EM_AARCH64}} {
		name := "client-" + pin.ClientTag + "-android-" + abi.arch + ".tar.gz"
		archive := filepath.Join(dir, name)
		hash, err := digest(archive)
		if err != nil {
			return err
		}
		expected := hash + "  " + name
		if !strings.Contains("\n"+string(checksums), "\n"+expected+"\n") {
			return fmt.Errorf("checksum differs for Android runtime %s", name)
		}
		runtime, err := androidRuntimeFile(archive)
		if err != nil {
			return err
		}
		output := filepath.Join(app, "android", "app", "src", "main", "jniLibs", abi.directory, "libendlessnet.so")
		if err := os.MkdirAll(filepath.Dir(output), 0o755); err != nil {
			return err
		}
		if err := os.WriteFile(output, runtime, 0o755); err != nil {
			return err
		}
		binary, err := elf.Open(output)
		if err != nil {
			return err
		}
		valid := binary.Machine == abi.machine && binary.Class == elf.ELFCLASS64 && binary.Type == elf.ET_DYN
		if err := binary.Close(); err != nil {
			return err
		}
		if !valid {
			return fmt.Errorf("invalid Android runtime ABI: %s", abi.arch)
		}
	}
	return nil
}

func androidRuntimeFile(archive string) ([]byte, error) {
	file, err := os.Open(archive)
	if err != nil {
		return nil, err
	}
	defer func() { _ = file.Close() }()
	compressed, err := gzip.NewReader(file)
	if err != nil {
		return nil, err
	}
	defer func() { _ = compressed.Close() }()
	reader := tar.NewReader(compressed)
	var data []byte
	for {
		header, err := reader.Next()
		if errors.Is(err, io.EOF) {
			break
		}
		if err != nil {
			return nil, err
		}
		if header.Name != "client" {
			continue
		}
		if data != nil || header.Typeflag != tar.TypeReg || header.Size <= 0 || header.Size > 128<<20 {
			return nil, errors.New("invalid Android runtime entry")
		}
		data, err = io.ReadAll(reader)
		if err != nil {
			return nil, err
		}
	}
	if data == nil {
		return nil, errors.New("missing Android runtime entry")
	}
	return data, nil
}
