package main

import (
	"context"
	"os/exec"
	"path/filepath"
	"runtime"
	"testing"
	"time"
)

func TestWindowsUpdateRetryPolicy(t *testing.T) {
	if runtime.GOOS != "windows" {
		t.Skip("PowerShell policy unit test requires Windows")
	}
	path, err := filepath.Abs(filepath.Join("..", "tests", "check-windows-update-policy.ps1"))
	if err != nil {
		t.Fatal(err)
	}
	ctx, cancel := context.WithTimeout(t.Context(), 30*time.Second)
	defer cancel()
	cmd := exec.CommandContext(ctx, "powershell.exe", "-NoLogo", "-NoProfile", "-NonInteractive", "-File", path)
	if output, err := cmd.CombinedOutput(); err != nil {
		t.Fatalf("retry policy: %v\n%s", err, output)
	}
}
