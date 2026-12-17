package main

import (
	"context"
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"

	"github.com/spf13/cobra"

	"github.com/yuler/airclipboard/cli/internal/daemon"
	"github.com/yuler/airclipboard/cli/internal/omarchy"
)

func newOmarchyCmd() *cobra.Command {
	cmd := &cobra.Command{
		Use:   "omarchy",
		Short: "Manage Omarchy Shell plugin, app launcher, and systemd service (Linux)",
	}

	var linkDir string
	var noBar, noDesktop, noSystemd, upgradeOnly bool
	installCmd := &cobra.Command{
		Use:   "install",
		Short: "Install the Omarchy Shell plugin, app launcher icon, and systemd service",
		RunE: func(cmd *cobra.Command, args []string) error {
			paths, err := omarchy.DefaultPaths()
			if err != nil {
				return err
			}
			binPath := ""
			if exe, err := os.Executable(); err == nil {
				if resolved, err := filepath.EvalSymlinks(exe); err == nil {
					binPath = resolved
				} else {
					binPath = exe
				}
			}
			return omarchy.Install(context.Background(), paths, omarchy.ExecRunner{}, omarchy.InstallOptions{
				LinkDir:    linkDir,
				NoBar:      noBar,
				NoDesktop:  noDesktop,
				NoSystemd:  noSystemd,
				Upgrade:    upgradeOnly,
				BinaryPath: binPath,
				Version:    daemon.Version,
				Out:        cmd.OutOrStdout(),
			})
		},
	}
	installCmd.Flags().StringVar(&linkDir, "link", "", "symlink a local plugins/omarchy directory for development")
	installCmd.Flags().BoolVar(&noBar, "no-bar", false, "do not enable the widget in the Omarchy bar")
	installCmd.Flags().BoolVar(&noDesktop, "no-desktop", false, "do not install the .desktop launcher and app icon")
	installCmd.Flags().BoolVar(&noSystemd, "no-systemd", false, "do not install or enable the systemd user service")
	installCmd.Flags().BoolVar(&upgradeOnly, "upgrade", false, "only refresh an existing CLI-managed install")
	_ = installCmd.Flags().MarkHidden("upgrade")
	cmd.AddCommand(installCmd)

	uninstallCmd := &cobra.Command{
		Use:   "uninstall",
		Short: "Remove the Omarchy Shell plugin, app launcher icon, and systemd service",
		RunE: func(cmd *cobra.Command, args []string) error {
			paths, err := omarchy.DefaultPaths()
			if err != nil {
				return err
			}
			return omarchy.Uninstall(context.Background(), paths, omarchy.ExecRunner{}, cmd.OutOrStdout())
		},
	}
	cmd.AddCommand(uninstallCmd)

	var asJSON bool
	statusCmd := &cobra.Command{
		Use:   "status",
		Short: "Show Omarchy Shell plugin, launcher, and systemd service status",
		RunE: func(cmd *cobra.Command, args []string) error {
			paths, err := omarchy.DefaultPaths()
			if err != nil {
				return err
			}
			rep := omarchy.Status(context.Background(), paths, omarchy.ExecRunner{})
			if asJSON {
				enc := json.NewEncoder(cmd.OutOrStdout())
				enc.SetIndent("", "  ")
				return enc.Encode(rep)
			}
			fmt.Fprint(cmd.OutOrStdout(), rep.Format())
			return nil
		},
	}
	statusCmd.Flags().BoolVar(&asJSON, "json", false, "print status as JSON")
	cmd.AddCommand(statusCmd)

	return cmd
}
