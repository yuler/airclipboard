package upgrade

import (
	"context"
	"fmt"
	"net/http"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"time"
)

const (
	macOSAppBundleID = "dev.yuler.airclipboard"
	macOSDaemonLabel = "dev.yuler.airclipboard.daemon"
	macOSAppName     = "AirClipboard.app"
	macOSAssetKey    = "macos-dmg"

	defaultQuitPollInterval = 500 * time.Millisecond
	defaultQuitMaxAttempts  = 20
)

type macosOps struct {
	isAppRunning       func(ctx context.Context) bool
	quitApp            func(ctx context.Context) error
	mountDMG           func(ctx context.Context, dmgPath, mountPoint string) error
	detachDMG          func(mountPoint string) error
	copyApp            func(ctx context.Context, src, dst string) error
	isDaemonRegistered func(ctx context.Context) bool
	restartDaemon      func(ctx context.Context) error
	openApp            func(ctx context.Context, appPath string) error
	quitPollInterval   time.Duration
	quitMaxAttempts    int
}

func defaultMacOSOps() macosOps {
	target := fmt.Sprintf("gui/%d/%s", os.Getuid(), macOSDaemonLabel)
	return macosOps{
		isAppRunning: func(ctx context.Context) bool {
			out, err := exec.CommandContext(ctx, "osascript", "-e",
				fmt.Sprintf(`application id %q is running`, macOSAppBundleID)).Output()
			return err == nil && strings.TrimSpace(string(out)) == "true"
		},
		quitApp: func(ctx context.Context) error {
			return runCmd(ctx, "osascript", "-e",
				fmt.Sprintf(`tell application id %q to quit`, macOSAppBundleID))
		},
		mountDMG: func(ctx context.Context, dmgPath, mountPoint string) error {
			return runCmd(ctx, "hdiutil", "attach", "-quiet", "-nobrowse", "-readonly", "-noautoopen",
				"-mountpoint", mountPoint, dmgPath)
		},
		detachDMG: func(mountPoint string) error {
			return runCmd(context.Background(), "hdiutil", "detach", "-quiet", mountPoint)
		},
		copyApp: func(ctx context.Context, src, dst string) error {
			return runCmd(ctx, "ditto", src, dst)
		},
		isDaemonRegistered: func(ctx context.Context) bool {
			return exec.CommandContext(ctx, "launchctl", "print", target).Run() == nil
		},
		restartDaemon: func(ctx context.Context) error {
			return runCmd(ctx, "launchctl", "kickstart", "-k", target)
		},
		openApp: func(ctx context.Context, appPath string) error {
			return runCmd(ctx, "open", appPath)
		},
		quitPollInterval: defaultQuitPollInterval,
		quitMaxAttempts:  defaultQuitMaxAttempts,
	}
}

func runCmd(ctx context.Context, name string, args ...string) error {
	out, err := exec.CommandContext(ctx, name, args...).CombinedOutput()
	if err != nil {
		msg := strings.TrimSpace(string(out))
		if msg != "" {
			return fmt.Errorf("%s: %s: %w", name, msg, err)
		}
		return fmt.Errorf("%s: %w", name, err)
	}
	return nil
}

// InstallAppBundle downloads the macOS DMG, verifies it against SHA256SUMS,
// quits any running AirClipboard.app, atomically replaces appPath, restarts
// the LaunchAgent daemon if registered, and relaunches the app if it was running.
func InstallAppBundle(ctx context.Context, c *http.Client, l *Latest, appPath string, rep Reporter) error {
	return installAppBundleWithOps(ctx, c, l, appPath, rep, defaultMacOSOps())
}

func installAppBundleWithOps(ctx context.Context, c *http.Client, l *Latest, appPath string, rep Reporter, ops macosOps) error {
	assetURL, sumsURL := l.Assets[macOSAssetKey], l.Assets["sha256sums"]
	if assetURL == "" || sumsURL == "" {
		return fmt.Errorf("release %s has no %s asset", l.Tag, macOSAssetKey)
	}

	parentDir := filepath.Dir(appPath)
	if err := checkWritableDir(parentDir); err != nil {
		return fmt.Errorf("cannot write to %s: %w", parentDir, err)
	}

	workDir, err := os.MkdirTemp("", "airclipboard-upgrade-*")
	if err != nil {
		return err
	}
	defer os.RemoveAll(workDir)

	dmgPath := filepath.Join(workDir, filepath.Base(assetURL))
	dmgFile, err := os.Create(dmgPath)
	if err != nil {
		return err
	}
	if err := downloadVerified(ctx, c, assetURL, sumsURL, dmgFile, rep); err != nil {
		dmgFile.Close()
		return err
	}
	if err := dmgFile.Close(); err != nil {
		return err
	}

	wasRunning := ops.isAppRunning(ctx)
	if wasRunning {
		reportStep(rep, "Quitting running AirClipboard")
		_ = ops.quitApp(ctx)
		for i := 0; i < ops.quitMaxAttempts; i++ {
			if !ops.isAppRunning(ctx) {
				break
			}
			select {
			case <-ctx.Done():
				return ctx.Err()
			case <-time.After(ops.quitPollInterval):
			}
		}
		if ops.isAppRunning(ctx) {
			return fmt.Errorf("AirClipboard did not quit; quit it manually and re-run")
		}
	}

	mntDir := filepath.Join(workDir, "mnt")
	if err := os.MkdirAll(mntDir, 0o755); err != nil {
		return err
	}
	reportStep(rep, fmt.Sprintf("Replacing %s", appPath))
	if err := ops.mountDMG(ctx, dmgPath, mntDir); err != nil {
		return fmt.Errorf("mount %s: %w", filepath.Base(dmgPath), err)
	}
	mounted := true
	defer func() {
		if mounted {
			_ = ops.detachDMG(mntDir)
		}
	}()

	srcApp := filepath.Join(mntDir, macOSAppName)
	fi, err := os.Stat(srcApp)
	if err != nil || !fi.IsDir() {
		return fmt.Errorf("%s not found in %s", macOSAppName, filepath.Base(dmgPath))
	}

	stageTmp, err := os.MkdirTemp(parentDir, ".AirClipboard-stage-*")
	if err != nil {
		return fmt.Errorf("cannot stage update in %s: %w", parentDir, err)
	}
	defer os.RemoveAll(stageTmp)

	stagedApp := filepath.Join(stageTmp, filepath.Base(appPath))
	if err := ops.copyApp(ctx, srcApp, stagedApp); err != nil {
		return fmt.Errorf("copy %s: %w", macOSAppName, err)
	}

	backupApp := filepath.Join(stageTmp, "backup.app")
	if err := replaceDirAtomically(stagedApp, appPath, backupApp); err != nil {
		return fmt.Errorf("replace %s: %w", appPath, err)
	}

	_ = ops.detachDMG(mntDir)
	mounted = false

	if ops.isDaemonRegistered(ctx) {
		reportStep(rep, "Restarting background daemon")
		if err := ops.restartDaemon(ctx); err != nil {
			reportStep(rep, fmt.Sprintf("Warning: could not restart daemon: %v", err))
		}
	}
	if wasRunning {
		reportStep(rep, "Relaunching AirClipboard")
		if err := ops.openApp(ctx, appPath); err != nil {
			reportStep(rep, fmt.Sprintf("Warning: could not relaunch AirClipboard: %v", err))
		}
	}
	return nil
}

func checkWritableDir(dir string) error {
	probe, err := os.MkdirTemp(dir, ".airclipboard-write-check-*")
	if err != nil {
		return err
	}
	return os.Remove(probe)
}

// replaceDirAtomically swaps stagedDir into targetDir using backupDir on the same
// filesystem, restoring targetDir from backupDir if the swap fails.
func replaceDirAtomically(stagedDir, targetDir, backupDir string) error {
	_, err := os.Lstat(targetDir)
	hasOld := err == nil
	if err != nil && !os.IsNotExist(err) {
		return err
	}
	if hasOld {
		if err := os.Rename(targetDir, backupDir); err != nil {
			return err
		}
	}
	if err := os.Rename(stagedDir, targetDir); err != nil {
		if hasOld {
			_ = os.Rename(backupDir, targetDir)
		}
		return err
	}
	return nil
}
