package main

import (
	"context"
	"fmt"
	"net/http"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"time"

	"github.com/spf13/cobra"

	"github.com/yuler/airclipboard/cli/internal/daemon"
	"github.com/yuler/airclipboard/cli/internal/omarchy"
	"github.com/yuler/airclipboard/cli/internal/upgrade"
)

func newUpgradeCmd() *cobra.Command {
	var check bool
	var latestURL string
	cmd := &cobra.Command{
		Use:   "upgrade",
		Short: "Upgrade airclipboard to the latest release",
		Long: "Upgrade downloads the latest release (checksum-verified) and installs it in place.\n" +
			"Standalone CLI installs (Linux or macOS standalone) upgrade from the cli release line.\n" +
			"On macOS, when run from inside AirClipboard.app, it upgrades from the desktop release line, replaces the app bundle, restarts the daemon, and relaunches the app if it was running.",
		RunE: func(cmd *cobra.Command, args []string) error {
			ctx, cancel := context.WithTimeout(cmd.Context(), 5*time.Minute)
			defer cancel()
			exe, err := os.Executable()
			if err != nil {
				return err
			}
			if exe, err = filepath.EvalSymlinks(exe); err != nil {
				return err
			}
			appPath, bundled := upgrade.AppBundlePath(exe)
			isMacApp := runtime.GOOS == "darwin" && bundled
			line := upgrade.LineCLI
			mode := "standalone"
			if isMacApp {
				line = upgrade.LineDesktop
				mode = "bundled"
			}
			c := &http.Client{}
			var latest *upgrade.Latest
			if cmd.Flags().Changed("latest-url") {
				latest, err = upgrade.FetchLatest(ctx, c, latestURL)
			} else {
				latest, err = upgrade.FetchLatestWithFallback(ctx, c, upgrade.DefaultLatestURL(line), line, upgrade.DefaultGitHubReleasesAPI)
			}
			if err != nil {
				return err
			}
			cur := daemon.Version
			if !upgrade.Newer(cur, latest.Version) {
				fmt.Printf("Already up to date (%s, %s %s)\n", cur, line, mode)
				return nil
			}
			fmt.Printf("New version available (%s): %s -> %s\n", line, cur, latest.Version)
			sameChannel := daemon.Channel == "" || daemon.Channel == "dev" || daemon.Channel == line
			if sameChannel {
				if u := upgrade.CompareURL(line, cur, latest.Version); u != "" {
					fmt.Printf("Changes: %s\n", u)
				} else {
					fmt.Printf("Release: %s\n", latest.URL)
				}
			} else {
				fmt.Printf("Release: %s\n", latest.URL)
			}
			if check {
				return nil
			}
			rep := upgrade.NewReporter(os.Stderr, upgrade.IsTerminal(os.Stderr))
			if isMacApp {
				if err := upgrade.InstallAppBundle(ctx, c, latest, appPath, rep); err != nil {
					return err
				}
				fmt.Printf("Upgraded %s to %s.\n", appPath, latest.Version)
				return nil
			}
			key, err := upgrade.AssetKey(runtime.GOOS, runtime.GOARCH)
			if err != nil {
				return err
			}
			if err := upgrade.Install(ctx, c, latest, key, exe, rep); err != nil {
				return err
			}
			if runtime.GOOS == "linux" {
				if paths, perr := omarchy.DefaultPaths(); perr == nil {
					if managed, _ := omarchy.IsManagedInstall(paths); managed {
						syncCmd := exec.CommandContext(ctx, exe, "omarchy", "install", "--upgrade")
						syncCmd.Stdout = os.Stdout
						syncCmd.Stderr = os.Stderr
						if serr := syncCmd.Run(); serr != nil {
							fmt.Fprintf(os.Stderr, "Warning: failed to refresh Omarchy plugin: %v\n", serr)
						} else {
							fmt.Printf("Upgraded %s to %s (Omarchy plugin synced).\n", exe, latest.Version)
							return nil
						}
					}
				}
			}
			fmt.Printf("Upgraded %s to %s. Restart the daemon to use it.\n", exe, latest.Version)
			return nil
		},
	}
	cmd.Flags().BoolVar(&check, "check", false, "only check for a new version and list its changes link")
	cmd.Flags().StringVar(&latestURL, "latest-url", "", "override latest.json URL")
	_ = cmd.Flags().MarkHidden("latest-url")
	return cmd
}
