package main

import (
	"context"
	"errors"
	"fmt"
	"net/http"
	"os"
	"path/filepath"
	"strings"

	"github.com/yuler/airclipboard/cli/internal/config"
	"github.com/yuler/airclipboard/cli/internal/crypto"
	"github.com/yuler/airclipboard/cli/internal/daemon"
	"github.com/yuler/airclipboard/cli/internal/transport"
)

func runPushFiles(ctx context.Context, resolveConfig, resolveSocket func() (string, error), paths []string) error {
	// Prefer the running daemon so 4–100 MiB LAN-only blobs can be served over
	// its Direct Endpoint and recorded in the shared recent history.
	if sp, err := resolveSocket(); err == nil {
		sc := daemon.NewSocketClient(sp)
		if res, err := sc.PushBatch(ctx, paths); err == nil {
			for _, sk := range res.Skipped {
				fmt.Fprintf(os.Stderr, "skip %s (%s)\n", sk.Path, sk.Reason)
			}
			for _, s := range res.Sent {
				tag := s.Route
				if s.LANOnly {
					tag += " · lan_only"
				}
				fmt.Printf("[%d/%d] Sent %s (%s)\n", s.BatchIndex+1, res.Total, s.Filename, tag)
			}
			if res.BatchID != "" {
				fmt.Printf("Done: %d sent, %d skipped (batch_id=%s)\n", len(res.Sent), len(res.Skipped), res.BatchID)
			}
			return nil
		}
	}

	// Fallback: direct stateless push (inline <= 4 MiB only without a daemon to serve blobs).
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
	valid, skipped := daemon.PreflightBatchPaths(paths, false)
	for _, sk := range skipped {
		fmt.Fprintf(os.Stderr, "skip %s (%s)\n", sk.Path, sk.Reason)
	}
	if len(valid) == 0 {
		return errors.New("no valid files to push (files > 4 MiB require a running daemon)")
	}

	var batchID string
	if len(valid) > 1 {
		idBytes, err := crypto.RandomBytes(12)
		if err != nil {
			return err
		}
		batchID = crypto.EncodeB64URL(idBytes)
	}

	client := transport.NewClient(cfg.RelayURL, cfg.RelayToken, cfg.DirectEndpoints)
	sentCount := 0
	for i, filePath := range valid {
		data, err := os.ReadFile(filePath)
		if err != nil {
			fmt.Fprintf(os.Stderr, "skip %s (%v)\n", filePath, err)
			continue
		}
		mime := http.DetectContentType(data)
		kind := crypto.KindFile
		if strings.HasPrefix(mime, "image/") {
			kind = crypto.KindImage
		}
		var batch crypto.BatchMeta
		if batchID != "" {
			batch = crypto.BatchMeta{ID: batchID, Index: i, Total: len(valid)}
		}
		env, err := crypto.EncryptMediaEnvelopeWithBatch(encKey, chID, cfg.SenderID, cfg.DeviceName, kind, mime, filepath.Base(filePath), data, 0, 0, batch)
		if err != nil {
			fmt.Fprintf(os.Stderr, "skip %s (%v)\n", filePath, err)
			continue
		}
		res, err := client.Push(ctx, chID, env)
		if err != nil {
			fmt.Fprintf(os.Stderr, "failed %s (%v)\n", filePath, err)
			continue
		}
		sentCount++
		fmt.Printf("[%d/%d] Sent %s (%s)\n", i+1, len(valid), filepath.Base(filePath), res.Route)
	}
	if sentCount == 0 {
		return errors.New("all files failed to push")
	}
	if batchID != "" {
		fmt.Printf("Done: %d sent, %d skipped (batch_id=%s)\n", sentCount, len(skipped)+(len(valid)-sentCount), batchID)
	}
	return nil
}

func tryPullBatchFromDaemon(ctx context.Context, resolveSocket func() (string, error), outDir string) (bool, error) {
	sp, err := resolveSocket()
	if err != nil {
		return false, nil
	}
	sc := daemon.NewSocketClient(sp)
	recent, err := sc.Recent(ctx)
	if err != nil || len(recent) == 0 {
		return false, nil
	}
	latest := recent[0]
	if latest.BatchID == "" {
		return false, nil
	}
	dest := outDir
	if dest == "" {
		if cwd, cwdErr := os.Getwd(); cwdErr == nil {
			dest = cwd
		}
	}
	res, err := sc.SaveBatch(ctx, latest.BatchID, dest)
	if err != nil {
		return true, err
	}
	fmt.Printf("Detected batch %s (%d items from %s)\n", latest.BatchID, latest.BatchTotal, latest.Sender)
	for i, saved := range res.SavedPaths {
		fmt.Printf("[%d/%d] Saved %s\n", i+1, len(res.SavedPaths)+len(res.Failed), saved)
	}
	for _, f := range res.Failed {
		fmt.Fprintf(os.Stderr, "failed %s (%s)\n", f.Path, f.Reason)
	}
	fmt.Printf("Done: saved %d files to %s (use --latest for single item)\n", len(res.SavedPaths), res.SavedDir)
	return true, nil
}
