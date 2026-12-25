package main

import (
	"archive/zip"
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"fmt"
	"io"
	"io/fs"
	"os"
	"path/filepath"
	"strconv"
	"strings"
)

const appName = "encry_immortals_ui.exe"

func verify(src io.Reader, digest string) (int64, error) {
	hash := sha256.New()
	size, err := io.Copy(hash, src)
	if err == nil && hex.EncodeToString(hash.Sum(nil)) != digest {
		err = errors.New("更新包 SHA-256 校验失败")
	}
	return size, err
}

// Stage on the same volume. Replace only files in the ZIP; the user may
// have unpacked the portable application alongside unrelated files.
func installPortable(src io.ReaderAt, size int64, target string) (err error) {
	z, err := zip.NewReader(src, size)
	if err != nil {
		return err
	}
	root, err := os.OpenRoot(target)
	if err != nil {
		return err
	}
	defer root.Close()
	temp, err := os.MkdirTemp(target, ".update-")
	if err != nil {
		return err
	}
	var rollbackErr error
	defer func() {
		if rollbackErr == nil {
			os.RemoveAll(temp)
		} else {
			err = errors.Join(err, fmt.Errorf("无法完整回滚，旧文件保留在 %s：%w", temp, rollbackErr))
		}
	}()

	// Compress-Archive may use Windows style separators.
	var files []string
	seen := map[string]bool{}
	for _, entry := range z.File {
		entry.Name = strings.ReplaceAll(entry.Name, "\\", "/")
		if entry.FileInfo().IsDir() {
			continue
		}
		path, ok := strings.CutPrefix(entry.Name, "Encry Immortals/")
		key := strings.ToLower(path)
		if !ok || !entry.Mode().IsRegular() || !fs.ValidPath(path) ||
			strings.Contains(path, ":") || seen[key] {
			return fmt.Errorf("更新包内的路径无效：%s", entry.Name)
		}
		seen[key] = true
		files = append(files, filepath.FromSlash(path))
	}
	for _, name := range []string{appName, "bin/eimmortal-gui.exe", "bin/update.exe", "data/app.so", "flutter_windows.dll"} {
		if !seen[name] {
			return fmt.Errorf("更新包缺少 %s", name)
		}
	}
	pkg, err := fs.Sub(z, "Encry Immortals")
	if err != nil {
		return err
	}
	if err := os.CopyFS(filepath.Join(temp, "new"), pkg); err != nil {
		return err
	}

	for i, name := range files {
		if err := root.MkdirAll(filepath.Dir(name), 0755); err != nil {
			return err
		}
		backup := filepath.Join(filepath.Base(temp), strconv.Itoa(i))
		st, statErr := root.Lstat(name)
		if statErr == nil {
			if !st.Mode().IsRegular() {
				return fmt.Errorf("无法替换非普通文件 %s", name)
			}
			if err := root.Rename(name, backup); err != nil {
				return err
			}
			defer func() {
				if err != nil {
					rollbackErr = errors.Join(rollbackErr, root.Rename(backup, name))
				}
			}()
		} else if !errors.Is(statErr, fs.ErrNotExist) {
			return statErr
		}
		if err := root.Rename(filepath.Join(filepath.Base(temp), "new", name), name); err != nil {
			return err
		}
		defer func() {
			if err != nil {
				rollbackErr = errors.Join(rollbackErr, root.Remove(name))
			}
		}()
	}
	return nil
}
