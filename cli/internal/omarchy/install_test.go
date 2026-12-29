package omarchy

import (
	"bytes"
	"context"
	"errors"
	"io/fs"
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
)

type fakeRunner struct {
	bins    map[string]bool
	calls   [][]string
	outputs map[string]string
	errs    map[string]error
}

func (f *fakeRunner) LookPath(file string) (string, error) {
	if f.bins[file] {
		return "/usr/bin/" + file, nil
	}
	return "", errors.New("not found: " + file)
}

func (f *fakeRunner) Run(_ context.Context, name string, args ...string) (string, error) {
	call := append([]string{name}, args...)
	f.calls = append(f.calls, call)
	key := strings.Join(call, " ")
	return f.outputs[key], f.errs[key]
}

func tempPaths(t *testing.T) Paths {
	t.Helper()
	root := t.TempDir()
	return Paths{
		HomeDir:    root,
		ConfigHome: filepath.Join(root, ".config"),
		DataHome:   filepath.Join(root, ".local", "share"),
	}
}

func TestInstallAndUninstallManaged(t *testing.T) {
	if !Supported {
		t.Skip("omarchy install tests require linux build")
	}

	paths := tempPaths(t)
	runner := &fakeRunner{
		bins: map[string]bool{
			"omarchy-shell":          true,
			"omarchy-plugin-enable":  true,
			"omarchy-plugin-disable": true,
			"systemctl":              true,
		},
		outputs: map[string]string{
			"systemctl --user is-active airclipboard.service": "active",
		},
	}

	var buf bytes.Buffer
	err := Install(context.Background(), paths, runner, InstallOptions{
		BinaryPath: "/home/test/.local/bin/airclipboard",
		Version:    "1.2.3",
		Out:        &buf,
	})
	if err != nil {
		t.Fatalf("Install failed: %v", err)
	}

	// Verify plugin files extracted with expected permissions
	manifestPath := filepath.Join(paths.PluginDir(), "manifest.json")
	if _, err := os.Stat(manifestPath); err != nil {
		t.Fatalf("manifest.json missing: %v", err)
	}
	bridgeInfo, err := os.Stat(filepath.Join(paths.PluginDir(), "daemon_bridge.py"))
	if err != nil {
		t.Fatalf("daemon_bridge.py missing: %v", err)
	}
	if bridgeInfo.Mode().Perm()&0o111 == 0 {
		t.Fatalf("daemon_bridge.py should be executable, got mode %v", bridgeInfo.Mode())
	}

	managed, ver := IsManagedInstall(paths)
	if !managed || ver != "1.2.3" {
		t.Fatalf("IsManagedInstall = (%v, %q), want (true, 1.2.3)", managed, ver)
	}

	// Verify .desktop and icon
	desktopBytes, err := os.ReadFile(paths.DesktopFilePath())
	if err != nil {
		t.Fatalf("desktop file missing: %v", err)
	}
	desktop := string(desktopBytes)
	if !strings.Contains(desktop, "Exec=omarchy-shell shell summon airclipboard") {
		t.Fatalf("unexpected Exec in desktop file:\n%s", desktop)
	}
	if !strings.Contains(desktop, "Icon="+paths.IconPath()) {
		t.Fatalf("unexpected Icon in desktop file:\n%s", desktop)
	}
	iconBytes, err := os.ReadFile(paths.IconPath())
	if err != nil || len(iconBytes) == 0 {
		t.Fatalf("icon file missing or empty: %v", err)
	}

	// Verify systemd unit
	unitBytes, err := os.ReadFile(paths.SystemdUnitPath())
	if err != nil {
		t.Fatalf("systemd unit missing: %v", err)
	}
	if !strings.Contains(string(unitBytes), "ExecStart=/home/test/.local/bin/airclipboard daemon") {
		t.Fatalf("unexpected systemd unit:\n%s", string(unitBytes))
	}
	if !strings.Contains(string(unitBytes), "PartOf=graphical-session.target") || !strings.Contains(string(unitBytes), "WantedBy=graphical-session.target") {
		t.Fatalf("systemd unit should bind to graphical-session.target:\n%s", string(unitBytes))
	}

	// Verify Status report
	if err := os.MkdirAll(filepath.Dir(paths.ShellConfigPath()), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(paths.ShellConfigPath(), []byte(`{"bar":{"layout":{"right":[{"id":"airclipboard"}]}}}`), 0o644); err != nil {
		t.Fatal(err)
	}
	rep := Status(context.Background(), paths, runner)
	if rep.PluginMode != "managed" || rep.PluginVersion != "1.2.3" || !rep.BarEnabled || !rep.DesktopInstalled || !rep.IconInstalled || !rep.SystemdInstalled || rep.SystemdState != "active" {
		t.Fatalf("unexpected StatusReport: %+v", rep)
	}

	// Verify Uninstall cleans everything up
	buf.Reset()
	if err := Uninstall(context.Background(), paths, runner, &buf); err != nil {
		t.Fatalf("Uninstall failed: %v", err)
	}
	for _, p := range []string{paths.PluginDir(), paths.DesktopFilePath(), paths.IconPath(), paths.SystemdUnitPath()} {
		if _, err := os.Lstat(p); !os.IsNotExist(err) {
			t.Fatalf("expected %s to be removed, err=%v", p, err)
		}
	}
}

func TestUpgradeSkipsDevSymlinkAndAbsent(t *testing.T) {
	if !Supported {
		t.Skip("omarchy upgrade tests require linux build")
	}

	paths := tempPaths(t)
	runner := &fakeRunner{bins: map[string]bool{"omarchy-shell": true, "systemctl": true}}

	// Absent install: --upgrade should be a no-op
	if err := Install(context.Background(), paths, runner, InstallOptions{Upgrade: true, Version: "2.0.0"}); err != nil {
		t.Fatalf("Upgrade on absent install failed: %v", err)
	}
	if len(runner.calls) != 0 {
		t.Fatalf("expected no commands on absent upgrade, got %v", runner.calls)
	}

	// Dev symlink install: --upgrade must not overwrite the symlink
	devDir := t.TempDir()
	if err := os.WriteFile(filepath.Join(devDir, "manifest.json"), []byte(`{"id":"airclipboard"}`), 0o644); err != nil {
		t.Fatal(err)
	}
	if err := Install(context.Background(), paths, runner, InstallOptions{
		LinkDir:   devDir,
		NoBar:     true,
		NoDesktop: true,
		NoSystemd: true,
	}); err != nil {
		t.Fatalf("Link install failed: %v", err)
	}

	runner.calls = nil
	if err := Install(context.Background(), paths, runner, InstallOptions{Upgrade: true, Version: "2.0.0"}); err != nil {
		t.Fatalf("Upgrade on dev symlink failed: %v", err)
	}
	if len(runner.calls) != 0 {
		t.Fatalf("expected no commands on dev symlink upgrade, got %v", runner.calls)
	}
	info, err := os.Lstat(paths.PluginDir())
	if err != nil || info.Mode()&os.ModeSymlink == 0 {
		t.Fatalf("expected dev symlink to remain intact")
	}
}

func TestUpgradeRefreshesManagedInstall(t *testing.T) {
	if !Supported {
		t.Skip("omarchy upgrade tests require linux build")
	}

	paths := tempPaths(t)
	runner := &fakeRunner{bins: map[string]bool{
		"omarchy-shell":         true,
		"omarchy-plugin-enable": true,
		"systemctl":             true,
	}}

	if err := Install(context.Background(), paths, runner, InstallOptions{Version: "1.0.0"}); err != nil {
		t.Fatalf("initial install failed: %v", err)
	}

	runner.calls = nil
	if err := Install(context.Background(), paths, runner, InstallOptions{Upgrade: true, Version: "1.1.0"}); err != nil {
		t.Fatalf("upgrade install failed: %v", err)
	}

	managed, ver := IsManagedInstall(paths)
	if !managed || ver != "1.1.0" {
		t.Fatalf("after upgrade IsManagedInstall = (%v, %q), want (true, 1.1.0)", managed, ver)
	}

	var sawTryRestart bool
	for _, c := range runner.calls {
		if strings.Join(c, " ") == "systemctl --user try-restart airclipboard.service" {
			sawTryRestart = true
		}
		if c[0] == "omarchy-plugin-enable" {
			t.Fatalf("upgrade should not re-run omarchy-plugin-enable")
		}
	}
	if !sawTryRestart {
		t.Fatalf("expected systemctl --user try-restart on upgrade, calls: %v", runner.calls)
	}
}

func TestUpgradeKeepsDesktopAndSystemdOptOut(t *testing.T) {
	if !Supported {
		t.Skip("omarchy upgrade tests require linux build")
	}

	paths := tempPaths(t)
	runner := &fakeRunner{bins: map[string]bool{"omarchy-shell": true, "systemctl": true}}

	if err := Install(context.Background(), paths, runner, InstallOptions{
		NoDesktop: true,
		NoSystemd: true,
		Version:   "1.0.0",
	}); err != nil {
		t.Fatalf("initial install failed: %v", err)
	}

	runner.calls = nil
	if err := Install(context.Background(), paths, runner, InstallOptions{Upgrade: true, Version: "1.1.0"}); err != nil {
		t.Fatalf("upgrade install failed: %v", err)
	}

	for _, p := range []string{paths.DesktopFilePath(), paths.IconPath(), paths.SystemdUnitPath()} {
		if _, err := os.Lstat(p); !os.IsNotExist(err) {
			t.Errorf("upgrade recreated opted-out %s (err=%v)", p, err)
		}
	}
	for _, c := range runner.calls {
		if c[0] == "systemctl" {
			t.Errorf("upgrade touched systemd for opted-out unit: %v", c)
		}
	}
	managed, ver := IsManagedInstall(paths)
	if !managed || ver != "1.1.0" {
		t.Fatalf("after upgrade IsManagedInstall = (%v, %q), want (true, 1.1.0)", managed, ver)
	}
}

func TestUpgradeMigratesLegacyDefaultTarget(t *testing.T) {
	if !Supported {
		t.Skip("omarchy upgrade tests require linux build")
	}

	paths := tempPaths(t)
	runner := &fakeRunner{bins: map[string]bool{
		"omarchy-shell":         true,
		"omarchy-plugin-enable": true,
		"systemctl":             true,
	}}

	if err := Install(context.Background(), paths, runner, InstallOptions{Version: "1.0.0"}); err != nil {
		t.Fatalf("initial install failed: %v", err)
	}

	legacyUnit := `[Unit]
Description=AirClipboard encrypted clipboard sync daemon
After=graphical-session.target network-online.target
Wants=network-online.target

[Service]
Type=simple
ExecStart=/custom/dev/airclipboard daemon
Restart=on-failure
RestartSec=3

[Install]
WantedBy=default.target
`
	if err := os.WriteFile(paths.SystemdUnitPath(), []byte(legacyUnit), 0o644); err != nil {
		t.Fatal(err)
	}

	runner.calls = nil
	if err := Install(context.Background(), paths, runner, InstallOptions{Upgrade: true, Version: "1.1.0"}); err != nil {
		t.Fatalf("upgrade install failed: %v", err)
	}

	gotBytes, err := os.ReadFile(paths.SystemdUnitPath())
	if err != nil {
		t.Fatal(err)
	}
	got := string(gotBytes)
	if !strings.Contains(got, "ExecStart=/custom/dev/airclipboard daemon") {
		t.Fatalf("expected custom ExecStart to be preserved, got:\n%s", got)
	}
	if !strings.Contains(got, "PartOf=graphical-session.target") || !strings.Contains(got, "WantedBy=graphical-session.target") {
		t.Fatalf("expected graphical-session.target migration, got:\n%s", got)
	}
	if strings.Contains(got, "WantedBy=default.target") {
		t.Fatalf("legacy WantedBy=default.target still present:\n%s", got)
	}

	var sawReenable, sawTryRestart bool
	for _, c := range runner.calls {
		switch strings.Join(c, " ") {
		case "systemctl --user reenable airclipboard.service":
			sawReenable = true
		case "systemctl --user try-restart airclipboard.service":
			sawTryRestart = true
		}
	}
	if !sawReenable || !sawTryRestart {
		t.Fatalf("expected reenable + try-restart after legacy migration, calls: %v", runner.calls)
	}
}

func TestUpgradeMigrationKeepsDisabledServiceDisabled(t *testing.T) {
	if !Supported {
		t.Skip("omarchy upgrade tests require linux build")
	}

	paths := tempPaths(t)
	runner := &fakeRunner{
		bins: map[string]bool{
			"omarchy-shell":         true,
			"omarchy-plugin-enable": true,
			"systemctl":             true,
		},
		errs: map[string]error{
			"systemctl --user is-enabled --quiet airclipboard.service": errors.New("disabled"),
		},
	}

	if err := Install(context.Background(), paths, runner, InstallOptions{Version: "1.0.0"}); err != nil {
		t.Fatalf("initial install failed: %v", err)
	}

	legacyUnit := `[Unit]
Description=AirClipboard encrypted clipboard sync daemon
After=graphical-session.target network-online.target
Wants=network-online.target

[Service]
Type=simple
ExecStart=%h/.local/bin/airclipboard daemon
Restart=on-failure
RestartSec=3

[Install]
WantedBy=default.target
`
	if err := os.WriteFile(paths.SystemdUnitPath(), []byte(legacyUnit), 0o644); err != nil {
		t.Fatal(err)
	}

	runner.calls = nil
	if err := Install(context.Background(), paths, runner, InstallOptions{Upgrade: true, Version: "1.1.0"}); err != nil {
		t.Fatalf("upgrade install failed: %v", err)
	}

	gotBytes, err := os.ReadFile(paths.SystemdUnitPath())
	if err != nil {
		t.Fatal(err)
	}
	got := string(gotBytes)
	if !strings.Contains(got, "WantedBy=graphical-session.target") || strings.Contains(got, "WantedBy=default.target") {
		t.Fatalf("expected graphical-session.target migration, got:\n%s", got)
	}

	for _, c := range runner.calls {
		if strings.Join(c, " ") == "systemctl --user reenable airclipboard.service" {
			t.Fatalf("reenable would enable a disabled service, calls: %v", runner.calls)
		}
	}
}

func TestEmbeddedAssetsInSync(t *testing.T) {
	if runtime.GOOS != "linux" {
		t.Skip("embedded assets are only compiled on linux")
	}

	// Verify embedded plugin files match ../../plugins/omarchy when running inside the repo.
	repoRoot := filepath.Join("..", "..", "..")
	srcPlugin := filepath.Join(repoRoot, "plugins", "omarchy")
	if _, err := os.Stat(filepath.Join(srcPlugin, "manifest.json")); err != nil {
		t.Skipf("repo plugins/omarchy not found at %s: %v", srcPlugin, err)
	}

	embeddedFS, err := PluginFS()
	if err != nil {
		t.Fatalf("PluginFS: %v", err)
	}

	embeddedFiles := map[string][]byte{}
	err = fs.WalkDir(embeddedFS, ".", func(p string, d fs.DirEntry, walkErr error) error {
		if walkErr != nil || d.IsDir() {
			return walkErr
		}
		b, err := fs.ReadFile(embeddedFS, p)
		if err != nil {
			return err
		}
		embeddedFiles[p] = b
		return nil
	})
	if err != nil {
		t.Fatalf("walk embedded FS: %v", err)
	}

	srcFiles := map[string][]byte{}
	err = filepath.WalkDir(srcPlugin, func(p string, d fs.DirEntry, walkErr error) error {
		if walkErr != nil {
			return walkErr
		}
		rel, err := filepath.Rel(srcPlugin, p)
		if err != nil {
			return err
		}
		if d.IsDir() {
			if rel == "systemd" {
				return filepath.SkipDir
			}
			return nil
		}
		if rel == "README.md" {
			return nil
		}
		b, err := os.ReadFile(p)
		if err != nil {
			return err
		}
		srcFiles[filepath.ToSlash(rel)] = b
		return nil
	})
	if err != nil {
		t.Fatalf("walk plugins/omarchy: %v", err)
	}

	for name, want := range srcFiles {
		got, ok := embeddedFiles[name]
		if !ok {
			t.Errorf("embedded bundle.zip missing %s (run `go generate ./internal/omarchy`)", name)
			continue
		}
		if !bytes.Equal(got, want) {
			t.Errorf("embedded bundle.zip entry %s is out of sync with plugins/omarchy/%s (run `go generate ./internal/omarchy`)", name, name)
		}
	}
	for name := range embeddedFiles {
		if _, ok := srcFiles[name]; !ok {
			t.Errorf("extra embedded bundle.zip entry %s not present in plugins/omarchy (run `go generate ./internal/omarchy`)", name)
		}
	}

	// Verify embedded app icon matches macOS AppIcon 256x256
	srcIcon := filepath.Join(repoRoot, "macos", "AirClipboard", "Assets.xcassets", "AppIcon.appiconset", "icon_256x256@1x.png")
	wantIcon, err := os.ReadFile(srcIcon)
	if err != nil {
		t.Fatalf("read source icon: %v", err)
	}
	if !bytes.Equal(AppIconPNG(), wantIcon) {
		t.Errorf("embedded airclipboard.png is out of sync with %s (run `go generate ./internal/omarchy`)", srcIcon)
	}
}
