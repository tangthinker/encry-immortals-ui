package main

import (
	"crypto/sha256"
	"encoding/hex"
	"io"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func digest(t *testing.T, path string) string {
	t.Helper()
	f, err := os.Open(path)
	if err != nil {
		t.Fatal(err)
	}
	defer f.Close()
	h := sha256.New()
	if _, err := io.Copy(h, f); err != nil {
		t.Fatal(err)
	}
	return hex.EncodeToString(h.Sum(nil))
}

// Substitute the test binary for Inno Setup to verify quoting and flags.
func TestMain(m *testing.M) {
	if len(os.Args) > 1 && os.Args[1] == "/VERYSILENT" {
		if os.WriteFile(os.Args[0]+".args", []byte(strings.Join(os.Args[1:], "\n")), 0600) != nil {
			os.Exit(1)
		}
		os.Exit(0)
	}
	os.Exit(m.Run())
}

func TestSetup(t *testing.T) {
	dir := t.TempDir()
	setup := filepath.Join(dir, "安装包 & setup.exe")
	target := filepath.Join(dir, "Apps & 工作区 (x64)")
	b, err := os.ReadFile(os.Args[0])
	if err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(setup, b, 0700); err != nil {
		t.Fatal(err)
	}
	if err := install(setup, target, digest(t, setup)); err != nil {
		t.Fatal(err)
	}
	checkFile(t, dir, filepath.Base(setup)+".args", "/VERYSILENT\n/SUPPRESSMSGBOXES\n/NORESTART\n/NOCLOSEAPPLICATIONS\n/NORESTARTAPPLICATIONS\n/DIR="+target)
}

func TestReleasePortable(t *testing.T) {
	testRelease(t, os.Getenv("ENCRY_PORTABLE_ZIP"), required)
}

func TestReleaseInstaller(t *testing.T) {
	// Only the disposable Windows runner should register an actual Inno installation.
	if os.Getenv("GITHUB_ACTIONS") != "true" {
		t.Skip("requires the Windows release workflow")
	}
	testRelease(t, os.Getenv("ENCRY_INSTALLER"), append(required, "unins000.exe", "unins000.dat"))
}

func testRelease(t *testing.T, archive string, files []string) {
	t.Helper()
	if archive == "" {
		t.Skip("requires packaged Windows artifacts")
	}
	dir := filepath.Join(t.TempDir(), "Encry Immortals")
	if err := os.Mkdir(dir, 0700); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(dir, appName), []byte("old"), 0600); err != nil {
		t.Fatal(err)
	}
	if err := install(archive, dir, digest(t, archive)); err != nil {
		t.Fatal(err)
	}
	for _, name := range files {
		if st, err := os.Stat(filepath.Join(dir, name)); err != nil || st.Size() <= 3 {
			t.Errorf("missing or empty %s: %v", name, err)
		}
	}
}
