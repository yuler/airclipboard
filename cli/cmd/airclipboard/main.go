package main

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"os"
	"os/signal"
	"path/filepath"
	"strings"
	"syscall"

	"github.com/mdp/qrterminal/v3"
	"github.com/spf13/cobra"

	"github.com/yuler/airclipboard/cli/internal/clipboard"
	"github.com/yuler/airclipboard/cli/internal/config"
	"github.com/yuler/airclipboard/cli/internal/crypto"
	"github.com/yuler/airclipboard/cli/internal/daemon"
	"github.com/yuler/airclipboard/cli/internal/transport"
	"github.com/yuler/airclipboard/cli/internal/upgrade"
)

func main() {
	var cfgPath string
	var sockPath string

	root := &cobra.Command{
		Use:   "airclipboard",
		Short: "Zero-account E2EE cross-device plain-text clipboard sync",
	}
	root.Version = formatVersion(daemon.Version, daemon.Channel, resolvedExecutable())
	root.PersistentFlags().StringVar(&cfgPath, "config", "", pathFlagUsage("config file path", "AIRCLIPBOARD_CONFIG", config.DefaultConfigPath, os.UserHomeDir))
	root.PersistentFlags().StringVar(&sockPath, "socket", "", pathFlagUsage("daemon unix socket path", "AIRCLIPBOARD_SOCKET", config.DefaultSocketPath, os.UserHomeDir))

	resolveConfig := func() (string, error) {
		if cfgPath != "" {
			return cfgPath, nil
		}
		return config.DefaultConfigPath()
	}
	resolveSocket := func() (string, error) {
		if sockPath != "" {
			return sockPath, nil
		}
		return config.DefaultSocketPath()
	}

	// init
	var initRelay, initToken, initName, initListen string
	var initDirect []string
	initCmd := &cobra.Command{
		Use:   "init",
		Short: "Generate a new Master Secret and initialize local config",
		RunE: func(cmd *cobra.Command, args []string) error {
			p, err := resolveConfig()
			if err != nil {
				return err
			}
			secret, err := crypto.GenerateMasterSecret()
			if err != nil {
				return err
			}
			sidBytes, err := crypto.RandomBytes(8)
			if err != nil {
				return err
			}
			if initName == "" {
				initName, _ = os.Hostname()
			}
			if initRelay == "" {
				initRelay = config.DefaultRelayURL()
			}
			cfg := &config.Config{
				MasterSecret:    secret,
				RelayURL:        strings.TrimRight(initRelay, "/"),
				RelayToken:      initToken,
				DirectEndpoints: initDirect,
				DeviceName:      initName,
				SenderID:        crypto.EncodeB64URL(sidBytes),
				ListenAddr:      initListen,
			}
			if err := config.Save(p, cfg); err != nil {
				return err
			}
			chID, _, _ := cfg.DerivedKeys()
			fmt.Printf("Initialized config at %s\nChannel ID: %s\n", p, chID)
			return nil
		},
	}
	initCmd.Flags().StringVar(&initRelay, "relay", "", "Blind Relay base URL (default http://<LAN_IP>:47891)")
	initCmd.Flags().StringVar(&initToken, "token", "", "optional AIRCLIPBOARD_RELAY_TOKEN")
	initCmd.Flags().StringSliceVar(&initDirect, "direct", nil, "optional Direct Endpoint URLs (LAN/Tailscale)")
	initCmd.Flags().StringVar(&initName, "name", "", "human-readable device name")
	initCmd.Flags().StringVar(&initListen, "listen", config.DefaultListenAddr, "local Direct Endpoint listen address")
	root.AddCommand(initCmd)

	// pair
	var pairNoQR bool
	pairCmd := &cobra.Command{
		Use:   "pair [airclipboard://pair?...]",
		Short: "Show pairing QR/URI, or pair this device using an existing Pairing URI",
		Args:  cobra.MaximumNArgs(1),
		RunE: func(cmd *cobra.Command, args []string) error {
			p, err := resolveConfig()
			if err != nil {
				return err
			}
			if len(args) == 1 {
				cfg, err := config.ParsePairingURI(args[0])
				if err != nil {
					return err
				}
				if err := config.Save(p, cfg); err != nil {
					return err
				}
				chID, _, _ := cfg.DerivedKeys()
				fmt.Printf("Paired device and saved config to %s\nChannel ID: %s\n", p, chID)
				return nil
			}
			cfg, err := config.Load(p)
			if err != nil {
				return err
			}
			uri := cfg.PairingURI()
			fmt.Println(uri)
			if !pairNoQR {
				qrterminal.GenerateHalfBlock(uri, qrterminal.L, os.Stdout)
			}
			return nil
		},
	}
	pairCmd.Flags().BoolVar(&pairNoQR, "no-qr", false, "print Pairing URI only without terminal QR code")
	root.AddCommand(pairCmd)

	// push
	var pushFiles []string
	var pushFilesMode bool
	pushCmd := &cobra.Command{
		Use:   "push [text | --files file1 file2...]",
		Short: "Encrypt and push text (arg, stdin, clipboard) or one/more files (-f/--file, --files)",
		RunE: func(cmd *cobra.Command, args []string) error {
			filePaths := append([]string(nil), pushFiles...)
			if pushFilesMode {
				filePaths = append(filePaths, args...)
			}
			if len(filePaths) > 0 {
				return runPushFiles(context.Background(), resolveConfig, resolveSocket, filePaths)
			}
			p, err := resolveConfig()
			if err != nil {
				return err
			}
			cfg, err := config.Load(p)
			if err != nil {
				return err
			}
			chID, encKey, err := cfg.DerivedKeys()
			if err != nil {
				return err
			}
			var env crypto.WireEnvelope
			var text string
			if len(args) > 0 {
				text = strings.Join(args, " ")
			} else if stat, _ := os.Stdin.Stat(); stat != nil && (stat.Mode()&os.ModeCharDevice) == 0 {
				b, err := io.ReadAll(io.LimitReader(os.Stdin, crypto.MaxTextBytes+1))
				if err != nil {
					return err
				}
				text = string(b)
			} else {
				clip := clipboard.NewSystemProvider()
				text, err = clip.Read()
				if err != nil {
					return err
				}
				if text == "" {
					if imgClip, ok := clip.(clipboard.ImageProvider); ok {
						if raw, mime, imgErr := imgClip.ReadImage(); imgErr == nil && len(raw) > 0 {
							prepared, outMime, w, h, prepErr := daemon.PrepareImageForSend(raw, mime)
							if prepErr != nil {
								return prepErr
							}
							env, err = crypto.EncryptMediaEnvelope(encKey, chID, cfg.SenderID, cfg.DeviceName, crypto.KindImage, outMime, "", prepared, w, h)
							if err != nil {
								return err
							}
						}
					}
				}
			}
			if env.ID == "" {
				env, err = crypto.EncryptEnvelope(encKey, chID, cfg.SenderID, cfg.DeviceName, text)
				if err != nil {
					return err
				}
			}
			client := transport.NewClient(cfg.RelayURL, cfg.RelayToken, cfg.DirectEndpoints)
			res, err := client.Push(context.Background(), chID, env)
			if err != nil {
				return err
			}
			fmt.Printf("Sent (%s) id=%s\n", res.Route, env.ID)
			return nil
		},
	}
	pushCmd.Flags().StringArrayVarP(&pushFiles, "file", "f", nil, "encrypt and push an image or file (repeatable; up to 20 files, 4 MiB–1 GiB LAN-only via daemon)")
	pushCmd.Flags().BoolVar(&pushFilesMode, "files", false, "treat positional arguments as file paths for batch push (supports shell globs)")
	root.AddCommand(pushCmd)

	// pull
	var pullBurn, pullWrite, pullLatestOnly bool
	var pullOutDir string
	pullCmd := &cobra.Command{
		Use:   "pull",
		Short: "Pull and decrypt latest clipboard payload or batch (Direct -> Relay)",
		RunE: func(cmd *cobra.Command, args []string) error {
			if !pullLatestOnly && !pullBurn {
				if handled, err := tryPullBatchFromDaemon(context.Background(), resolveSocket, pullOutDir); handled {
					return err
				}
			}
			p, err := resolveConfig()
			if err != nil {
				return err
			}
			cfg, err := config.Load(p)
			if err != nil {
				return err
			}
			chID, encKey, err := cfg.DerivedKeys()
			if err != nil {
				return err
			}
			client := transport.NewClient(cfg.RelayURL, cfg.RelayToken, cfg.DirectEndpoints)
			env, _, err := client.Pull(context.Background(), chID, pullBurn)
			if err != nil {
				return err
			}
			if env == nil {
				return nil
			}
			payload, err := crypto.DecryptEnvelope(encKey, chID, *env)
			if err != nil {
				return err
			}
			if payload.EffectiveKind() == crypto.KindImage {
				raw, err := payload.DecodeMediaData()
				if err != nil {
					return err
				}
				if pullWrite {
					clip := clipboard.NewSystemProvider()
					imgClip, ok := clip.(clipboard.ImageProvider)
					if !ok {
						return errors.New("image clipboard is not supported on this platform")
					}
					if err := imgClip.WriteImage(raw, payload.Mime); err != nil {
						return err
					}
				}
				fmt.Printf("Image (%s, %d bytes)\n", payload.Mime, len(raw))
				return nil
			}
			if pullWrite {
				if err := clipboard.NewSystemProvider().Write(payload.Text); err != nil {
					return err
				}
			}
			fmt.Print(payload.Text)
			return nil
		},
	}
	pullCmd.Flags().BoolVar(&pullBurn, "burn", false, "delete ciphertext on relay after reading")
	pullCmd.Flags().BoolVar(&pullWrite, "clipboard", false, "also write pulled text to system clipboard")
	pullCmd.Flags().StringVarP(&pullOutDir, "out", "o", "", "output directory when pulling a batch of files (default current directory)")
	pullCmd.Flags().BoolVar(&pullLatestOnly, "latest", false, "pull only the single latest item even when it belongs to a batch")
	root.AddCommand(pullCmd)

	// guest
	var guestMode string
	var guestTTL int
	var guestNoQR bool
	guestCmd := &cobra.Command{
		Use:   "guest [text-for-read-once]",
		Short: "Create a temporary Guest Channel (write-only or read-once) and print QR/URL",
		RunE: func(cmd *cobra.Command, args []string) error {
			text := strings.Join(args, " ")
			sp, err := resolveSocket()
			if err == nil {
				sc := daemon.NewSocketClient(sp)
				if res, err := sc.CreateGuest(context.Background(), guestMode, guestTTL, text); err == nil {
					fmt.Println(res.GuestURL)
					if !guestNoQR {
						qrterminal.GenerateHalfBlock(res.GuestURL, qrterminal.L, os.Stdout)
					}
					return nil
				}
			}
			// Fallback: direct relay registration without running daemon
			p, err := resolveConfig()
			if err != nil {
				return err
			}
			cfg, err := config.Load(p)
			if err != nil {
				return err
			}
			d, err := daemon.New(cfg, clipboard.NewSystemProvider(), "")
			if err != nil {
				return err
			}
			res, err := d.CreateGuest(context.Background(), guestMode, guestTTL, text)
			if err != nil {
				return err
			}
			fmt.Println(res.GuestURL)
			if !guestNoQR {
				qrterminal.GenerateHalfBlock(res.GuestURL, qrterminal.L, os.Stdout)
			}
			return nil
		},
	}
	guestCmd.Flags().StringVar(&guestMode, "mode", "write-only", "guest mode: write-only or read-once")
	guestCmd.Flags().IntVar(&guestTTL, "ttl", 600, "guest channel TTL in seconds (30-3600)")
	guestCmd.Flags().BoolVar(&guestNoQR, "no-qr", false, "print Guest URL only without terminal QR code")
	root.AddCommand(guestCmd)

	// daemon
	daemonCmd := &cobra.Command{
		Use:   "daemon",
		Short: "Run the Headless Daemon (Relay WS + Direct HTTP + clipboard watcher + Unix socket)",
		RunE: func(cmd *cobra.Command, args []string) error {
			p, err := resolveConfig()
			if err != nil {
				return err
			}
			sp, err := resolveSocket()
			if err != nil {
				return err
			}
			cfg, err := config.Load(p)
			if err != nil && !errors.Is(err, os.ErrNotExist) {
				return err
			}
			d, err := daemon.New(cfg, clipboard.NewSystemProvider(), sp)
			if err != nil {
				return err
			}
			d.SetConfigPath(p)
			ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
			defer stop()
			if cfg == nil {
				fmt.Printf("airclipboard daemon starting (unpaired, socket=%s)\n", sp)
			} else {
				fmt.Printf("airclipboard daemon starting (listen=%s, socket=%s, relay=%s)\n", cfg.ListenAddr, sp, cfg.RelayURL)
			}
			return d.Run(ctx)
		},
	}
	root.AddCommand(daemonCmd)

	// status / pause / resume
	root.AddCommand(&cobra.Command{
		Use:   "status",
		Short: "Query running Headless Daemon status",
		RunE: func(cmd *cobra.Command, args []string) error {
			sp, err := resolveSocket()
			if err != nil {
				return err
			}
			st, err := daemon.NewSocketClient(sp).Status(context.Background())
			if err != nil {
				return err
			}
			out, _ := json.MarshalIndent(st, "", "  ")
			fmt.Println(string(out))
			return nil
		},
	})
	root.AddCommand(&cobra.Command{
		Use:   "pause",
		Short: "Pause automatic clipboard watching in the running daemon",
		RunE: func(cmd *cobra.Command, args []string) error {
			sp, err := resolveSocket()
			if err != nil {
				return err
			}
			_, err = daemon.NewSocketClient(sp).Pause(context.Background())
			if err == nil {
				fmt.Println("Paused")
			}
			return err
		},
	})
	root.AddCommand(&cobra.Command{
		Use:   "resume",
		Short: "Resume automatic clipboard watching in the running daemon",
		RunE: func(cmd *cobra.Command, args []string) error {
			sp, err := resolveSocket()
			if err != nil {
				return err
			}
			_, err = daemon.NewSocketClient(sp).Resume(context.Background())
			if err == nil {
				fmt.Println("Resumed")
			}
			return err
		},
	})

	root.AddCommand(newUpgradeCmd())
	root.AddCommand(newOmarchyCmd())

	if err := root.Execute(); err != nil {
		os.Exit(1)
	}
}

func resolvedExecutable() string {
	exe, err := os.Executable()
	if err != nil {
		return ""
	}
	if real, err := filepath.EvalSymlinks(exe); err == nil {
		return real
	}
	return exe
}

func formatVersion(version, channel, exe string) string {
	mode := "standalone"
	if upgrade.InsideAppBundle(exe) {
		mode = "bundled"
	}
	if channel == "" || channel == "dev" {
		return fmt.Sprintf("%s (%s)", version, mode)
	}
	return fmt.Sprintf("%s (%s, %s)", version, channel, mode)
}

func shortenHome(path, home string) string {
	if home == "" || path == "" {
		return path
	}
	cleanHome := filepath.Clean(home)
	cleanPath := filepath.Clean(path)
	if cleanPath == cleanHome {
		return "~"
	}
	prefix := cleanHome + string(filepath.Separator)
	if strings.HasPrefix(cleanPath, prefix) {
		return "~" + string(filepath.Separator) + strings.TrimPrefix(cleanPath, prefix)
	}
	return path
}

func pathFlagUsage(desc, envVar string, defaultFn func() (string, error), homeFn func() (string, error)) string {
	p, err := defaultFn()
	if err != nil || p == "" {
		return fmt.Sprintf("%s (env %s)", desc, envVar)
	}
	if home, herr := homeFn(); herr == nil && home != "" {
		p = shortenHome(p, home)
	}
	return fmt.Sprintf("%s (default %s; env %s)", desc, p, envVar)
}
