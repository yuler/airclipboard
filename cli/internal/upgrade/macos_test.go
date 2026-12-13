package upgrade

import (
	"bytes"
	"context"
	"crypto/sha256"
	"encoding/hex"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

func serveDMG(t *testing.T, dmg []byte, sumOf []byte) *Latest {
	t.Helper()
	sum := sha256.Sum256(sumOf)
	mux := http.NewServeMux()
	mux.HandleFunc("/AirClipboard-1.2.3.dmg", func(w http.ResponseWriter, _ *http.Request) { w.Write(dmg) })
	mux.HandleFunc("/SHA256SUMS", func(w http.ResponseWriter, _ *http.Request) {
		fmt.Fprintf(w, "%s  AirClipboard-1.2.3.dmg\n", hex.EncodeToString(sum[:]))
	})
	srv := httptest.NewServer(mux)
	t.Cleanup(srv.Close)
	return &Latest{
		Version: "1.2.3",
		Tag:     "desktop-v1.2.3",
		Assets: map[string]string{
			"macos-dmg":  srv.URL + "/AirClipboard-1.2.3.dmg",
			"sha256sums": srv.URL + "/SHA256SUMS",
		},
	}
}

func writeFakeApp(t *testing.T, dir, version string) {
	t.Helper()
	if err := os.MkdirAll(filepath.Join(dir, "Contents"), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(dir, "Contents", "version.txt"), []byte(version), 0o644); err != nil {
		t.Fatal(err)
	}
}

func copyFakeApp(src, dst string) error {
	b, err := os.ReadFile(filepath.Join(src, "Contents", "version.txt"))
	if err != nil {
		return err
	}
	if err := os.MkdirAll(filepath.Join(dst, "Contents"), 0o755); err != nil {
		return err
	}
	return os.WriteFile(filepath.Join(dst, "Contents", "version.txt"), b, 0o644)
}

func TestInstallAppBundleRunningAppAndDaemon(t *testing.T) {
	appsDir := t.TempDir()
	appPath := filepath.Join(appsDir, "AirClipboard.app")
	writeFakeApp(t, appPath, "1.0.0")

	l := serveDMG(t, []byte("fake-dmg-bytes"), []byte("fake-dmg-bytes"))

	running := true
	var quitCalled, detached, daemonRestarted, opened bool
	var openedPath string

	ops := macosOps{
		isAppRunning: func(context.Context) bool { return running },
		quitApp: func(context.Context) error {
			quitCalled = true
			running = false
			return nil
		},
		mountDMG: func(_ context.Context, _ string, mountPoint string) error {
			writeFakeApp(t, filepath.Join(mountPoint, macOSAppName), "1.2.3")
			return nil
		},
		detachDMG: func(string) error {
			detached = true
			return nil
		},
		copyApp: func(_ context.Context, src, dst string) error {
			return copyFakeApp(src, dst)
		},
		isDaemonRegistered: func(context.Context) bool { return true },
		restartDaemon: func(context.Context) error {
			daemonRestarted = true
			return nil
		},
		openApp: func(_ context.Context, p string) error {
			opened = true
			openedPath = p
			return nil
		},
		quitPollInterval: time.Millisecond,
		quitMaxAttempts:  3,
	}

	var buf bytes.Buffer
	rep := NewReporter(&buf, false)
	if err := installAppBundleWithOps(context.Background(), http.DefaultClient, l, appPath, rep, ops); err != nil {
		t.Fatal(err)
	}

	got, err := os.ReadFile(filepath.Join(appPath, "Contents", "version.txt"))
	if err != nil || string(got) != "1.2.3" {
		t.Fatalf("app version = %q, err = %v", got, err)
	}
	if !quitCalled || !detached || !daemonRestarted || !opened || openedPath != appPath {
		t.Fatalf("lifecycle flags: quit=%v detach=%v daemon=%v open=%v (%q)", quitCalled, detached, daemonRestarted, opened, openedPath)
	}
	if entries, _ := os.ReadDir(appsDir); len(entries) != 1 {
		t.Fatalf("leftover staging files in %s: %v", appsDir, entries)
	}
	out := buf.String()
	for _, want := range []string{"Downloading AirClipboard-1.2.3.dmg", "Verifying SHA256 checksum", "Quitting running AirClipboard", "Replacing ", "Restarting background daemon", "Relaunching AirClipboard"} {
		if !strings.Contains(out, want) {
			t.Errorf("reporter output missing %q:\n%s", want, out)
		}
	}
}

func TestInstallAppBundleNotRunningSkipsQuitAndRelaunch(t *testing.T) {
	appsDir := t.TempDir()
	appPath := filepath.Join(appsDir, "AirClipboard.app")
	writeFakeApp(t, appPath, "1.0.0")

	l := serveDMG(t, []byte("dmg"), []byte("dmg"))
	var quitCalled, daemonRestarted, opened bool

	ops := macosOps{
		isAppRunning: func(context.Context) bool { return false },
		quitApp: func(context.Context) error {
			quitCalled = true
			return nil
		},
		mountDMG: func(_ context.Context, _ string, mountPoint string) error {
			writeFakeApp(t, filepath.Join(mountPoint, macOSAppName), "1.2.3")
			return nil
		},
		detachDMG:          func(string) error { return nil },
		copyApp:            func(_ context.Context, src, dst string) error { return copyFakeApp(src, dst) },
		isDaemonRegistered: func(context.Context) bool { return false },
		restartDaemon: func(context.Context) error {
			daemonRestarted = true
			return nil
		},
		openApp: func(context.Context, string) error {
			opened = true
			return nil
		},
		quitPollInterval: time.Millisecond,
		quitMaxAttempts:  3,
	}

	if err := installAppBundleWithOps(context.Background(), http.DefaultClient, l, appPath, nil, ops); err != nil {
		t.Fatal(err)
	}
	if quitCalled || daemonRestarted || opened {
		t.Fatalf("unexpected calls: quit=%v daemon=%v open=%v", quitCalled, daemonRestarted, opened)
	}
}

func TestInstallAppBundleAbortsWhenAppDoesNotQuit(t *testing.T) {
	appsDir := t.TempDir()
	appPath := filepath.Join(appsDir, "AirClipboard.app")
	writeFakeApp(t, appPath, "1.0.0")

	l := serveDMG(t, []byte("dmg"), []byte("dmg"))
	var mounted bool

	ops := macosOps{
		isAppRunning: func(context.Context) bool { return true },
		quitApp:      func(context.Context) error { return nil },
		mountDMG: func(context.Context, string, string) error {
			mounted = true
			return nil
		},
		quitPollInterval: time.Millisecond,
		quitMaxAttempts:  2,
	}

	err := installAppBundleWithOps(context.Background(), http.DefaultClient, l, appPath, nil, ops)
	if err == nil || !strings.Contains(err.Error(), "did not quit") {
		t.Fatalf("want quit timeout error, got %v", err)
	}
	if mounted {
		t.Fatal("should not mount DMG when app failed to quit")
	}
	if got, _ := os.ReadFile(filepath.Join(appPath, "Contents", "version.txt")); string(got) != "1.0.0" {
		t.Fatalf("old app modified: %q", got)
	}
}

func TestInstallAppBundleChecksumMismatchAbortsEarly(t *testing.T) {
	appsDir := t.TempDir()
	appPath := filepath.Join(appsDir, "AirClipboard.app")
	writeFakeApp(t, appPath, "1.0.0")

	l := serveDMG(t, []byte("tampered"), []byte("good"))
	var quitCalled bool

	ops := macosOps{
		isAppRunning: func(context.Context) bool { return true },
		quitApp: func(context.Context) error {
			quitCalled = true
			return nil
		},
	}

	err := installAppBundleWithOps(context.Background(), http.DefaultClient, l, appPath, nil, ops)
	if err == nil || !strings.Contains(err.Error(), "checksum mismatch") {
		t.Fatalf("want checksum error, got %v", err)
	}
	if quitCalled {
		t.Fatal("should not quit app on checksum mismatch")
	}
}

func TestReplaceDirAtomicallyRollsBackOnFailure(t *testing.T) {
	dir := t.TempDir()
	target := filepath.Join(dir, "AirClipboard.app")
	writeFakeApp(t, target, "1.0.0")

	missingStaged := filepath.Join(dir, "does-not-exist")
	backup := filepath.Join(dir, "backup.app")

	if err := replaceDirAtomically(missingStaged, target, backup); err == nil {
		t.Fatal("expected error when staged dir is missing")
	}
	if got, err := os.ReadFile(filepath.Join(target, "Contents", "version.txt")); err != nil || string(got) != "1.0.0" {
		t.Fatalf("rollback failed: got %q, err %v", got, err)
	}
	if _, err := os.Lstat(backup); !os.IsNotExist(err) {
		t.Fatalf("backup should have been moved back, stat err = %v", err)
	}
}

func TestFormatProgressAndReporter(t *testing.T) {
	if got := formatProgress(512*1024, 1024*1024); got != " 50% (512.0 KB / 1.0 MB)" {
		t.Fatalf("formatProgress = %q", got)
	}
	if got := formatProgress(2048, -1); got != "Downloading... 2.0 KB" {
		t.Fatalf("formatProgress unknown total = %q", got)
	}

	var nonTTY bytes.Buffer
	r1 := NewReporter(&nonTTY, false)
	r1.Step("Downloading")
	r1.Progress(50, 100)
	r1.ProgressDone()
	if nonTTY.String() != "==> Downloading\n" {
		t.Fatalf("non-TTY output = %q", nonTTY.String())
	}

	var tty bytes.Buffer
	r2 := NewReporter(&tty, true)
	r2.Progress(100, 100)
	r2.ProgressDone()
	if !strings.Contains(tty.String(), "100% (100 B / 100 B)") {
		t.Fatalf("TTY output = %q", tty.String())
	}
}
