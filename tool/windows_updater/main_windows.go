// Detached Windows GUI helper. It runs outside the application directory so
// that the installed copy, including bin/update.exe, can be replaced.
package main

import (
	"errors"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"strconv"
	"syscall"
	"unsafe"
)

func main() {
	if len(os.Args) != 6 {
		os.Exit(2)
	}
	if err := update(os.Args[1], os.Args[2], os.Args[3], os.Args[4], os.Args[5]); err != nil {
		title, _ := syscall.UTF16PtrFromString("Encry Immortals · 更新失败")
		msg, _ := syscall.UTF16PtrFromString(fmt.Sprintf("请重新打开应用并重试，或从 GitHub Releases 手动安装。\n\n%v", err))
		syscall.NewLazyDLL("user32.dll").NewProc("MessageBoxW").Call(0,
			uintptr(unsafe.Pointer(msg)), uintptr(unsafe.Pointer(title)), 0x10)
		os.Exit(1)
	}
}

func update(parent, app, archive, digest, relaunch string) error {
	pid, err := strconv.ParseUint(parent, 10, 32)
	if err != nil || pid == 0 || filepath.Base(app) != appName ||
		!filepath.IsAbs(app) || !filepath.IsAbs(archive) {
		return errors.New("更新参数无效")
	}
	h, err := syscall.OpenProcess(syscall.SYNCHRONIZE, false, uint32(pid))
	if err == nil {
		defer syscall.CloseHandle(h)
		result, err := syscall.WaitForSingleObject(h, 120000)
		if err != nil {
			return err
		}
		if result != syscall.WAIT_OBJECT_0 {
			return errors.New("等待应用退出超时")
		}
	} else if !errors.Is(err, syscall.Errno(87)) { // ERROR_INVALID_PARAMETER: PID already gone.
		return err
	}

	if err := install(archive, filepath.Dir(app), digest); err != nil {
		return err
	}
	os.Remove(archive)
	os.Remove(filepath.Dir(archive)) // Only remove an empty download directory.
	if relaunch == "true" {
		cmd := exec.Command(app)
		cmd.Dir = filepath.Dir(app)
		if err := cmd.Start(); err != nil {
			return fmt.Errorf("更新已安装，但无法启动应用：%w", err)
		}
	}
	return nil
}

func install(archive, target, digest string) error {
	// Reject concurrent writes and replacement from verification through setup.
	path, err := syscall.UTF16PtrFromString(archive)
	if err != nil {
		return err
	}
	h, err := syscall.CreateFile(path, syscall.GENERIC_READ, syscall.FILE_SHARE_READ, nil, syscall.OPEN_EXISTING, 0, 0)
	if err != nil {
		return err
	}
	f := os.NewFile(uintptr(h), archive)
	defer f.Close()
	size, err := verify(f, digest)
	if err != nil {
		return err
	}
	switch filepath.Ext(archive) {
	case ".exe":
		// Inno restores replaced files on installation failure. Its [Run] entry
		// uses skipifsilent; only this helper decides whether to relaunch.
		return exec.Command(archive, "/VERYSILENT", "/SUPPRESSMSGBOXES", "/NORESTART",
			"/NOCLOSEAPPLICATIONS", "/NORESTARTAPPLICATIONS", "/DIR="+target).Run()
	case ".zip":
		return installPortable(f, size, target)
	default:
		return errors.New("不支持该更新包格式")
	}
}
