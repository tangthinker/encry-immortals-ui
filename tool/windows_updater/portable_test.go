package main

import (
	"archive/zip"
	"bytes"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

var required = []string{appName, "bin/eimmortal-gui.exe", "bin/update.exe", "data/app.so", "flutter_windows.dll"}

func portable(t *testing.T, files ...string) *bytes.Reader {
	t.Helper()
	buf := new(bytes.Buffer)
	zip := zip.NewWriter(buf)
	for _, name := range files {
		// Compress-Archive on Windows may use backslashes.
		file, err := zip.Create(strings.ReplaceAll("Encry Immortals/"+name, "/", "\\"))
		if err != nil {
			t.Fatal(err)
		}
		if _, err := file.Write([]byte("new")); err != nil {
			t.Fatal(err)
		}
	}
	if err := zip.Close(); err != nil {
		t.Fatal(err)
	}
	return bytes.NewReader(buf.Bytes())
}

func checkFile(t *testing.T, dir, name, want string) {
	t.Helper()
	b, err := os.ReadFile(filepath.Join(dir, name))
	if err != nil || string(b) != want {
		t.Errorf("%s: got %q, %v; want %q", name, b, err, want)
	}
}

func TestPortable(t *testing.T) {
	dir := t.TempDir()
	for _, name := range []string{appName, "保留 & keep.txt"} {
		if err := os.WriteFile(filepath.Join(dir, name), []byte("old"), 0600); err != nil {
			t.Fatal(err)
		}
	}
	pkg := portable(t, required...)
	if err := installPortable(pkg, pkg.Size(), dir); err != nil {
		t.Fatal(err)
	}
	for _, name := range required {
		checkFile(t, dir, name, "new")
	}
	checkFile(t, dir, "保留 & keep.txt", "old")
}

func TestPortableRollback(t *testing.T) {
	dir := t.TempDir()
	if err := os.WriteFile(filepath.Join(dir, appName), []byte("old"), 0600); err != nil {
		t.Fatal(err)
	}
	if err := os.Mkdir(filepath.Join(dir, "flutter_windows.dll"), 0700); err != nil {
		t.Fatal(err)
	}
	pkg := portable(t, required...)
	if err := installPortable(pkg, pkg.Size(), dir); err == nil {
		t.Fatal("expected conflict on last file")
	}
	checkFile(t, dir, appName, "old")
	if _, err := os.Stat(filepath.Join(dir, "bin", "update.exe")); !os.IsNotExist(err) {
		t.Fatal("partially installed files remained")
	}
}

func TestRejectInvalidUpdates(t *testing.T) {
	if _, err := verify(strings.NewReader("tampered"), strings.Repeat("0", 64)); err == nil {
		t.Fatal("hash mismatch accepted")
	}
	for _, files := range [][]string{required[1:], append(required, "../outside"), append(required, strings.ToUpper(appName))} {
		pkg := portable(t, files...)
		if err := installPortable(pkg, pkg.Size(), t.TempDir()); err == nil {
			t.Errorf("invalid ZIP accepted %v", files)
		}
	}
}
