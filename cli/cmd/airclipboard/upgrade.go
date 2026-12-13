package main

import (
	"context"
	"fmt"
	"net/http"
	"os"
	"path/filepath"
	"runtime"
	"time"

	"github.com/spf13/cobra"

	"github.com/yuler/airclipboard/cli/internal/daemon"
	"github.com/yuler/airclipboard/cli/internal/upgrade"
)

func newUpgradeCmd() *cobra.Command {
	var check bool
	var latestURL string
	cmd := &cobra.Command{
		Use:   "upgrade",
		Short: "Upgrade a standalone airclipboard binary to the latest desktop release",
		Long: "Upgrade replaces this binary with the latest desktop release (checksum-verified).\n" +
			"The macOS app updates itself via Sparkle; use Check for Updates… there.",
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
			if upgrade.InsideAppBundle(exe) {
				return fmt.Errorf("this binary is bundled in the AirClipboard app; update the app instead (Check for Updates…)")
			}
			key, err := upgrade.AssetKey(runtime.GOOS, runtime.GOARCH)
			if err != nil {
				return err
			}
			c := &http.Client{}
			latest, err := upgrade.FetchLatest(ctx, c, latestURL)
			if err != nil {
				return err
			}
			cur := daemon.Version
			if !upgrade.Newer(cur, latest.Version) {
				fmt.Printf("Already up to date (%s)\n", cur)
				return nil
			}
			fmt.Printf("New version available: %s -> %s\n", cur, latest.Version)
			if u := upgrade.CompareURL(cur, latest.Version); u != "" {
				fmt.Printf("Changes: %s\n", u)
			} else {
				fmt.Printf("Release: %s\n", latest.URL)
			}
			if check {
				return nil
			}
			if err := upgrade.Install(ctx, c, latest, key, exe); err != nil {
				return err
			}
			fmt.Printf("Upgraded %s to %s. Restart the daemon to use it.\n", exe, latest.Version)
			return nil
		},
	}
	cmd.Flags().BoolVar(&check, "check", false, "only check for a new version and list its changes link")
	cmd.Flags().StringVar(&latestURL, "latest-url", upgrade.DefaultLatestURL, "latest.json URL")
	_ = cmd.Flags().MarkHidden("latest-url")
	return cmd
}
