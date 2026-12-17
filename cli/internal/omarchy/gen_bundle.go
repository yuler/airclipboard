//go:build ignore

// gen_bundle packs plugins/omarchy/ and the 256x256 AppIcon into bundle.zip
// so Linux CLI builds embed a single compressed archive without duplicating
// source files in git.
package main

import (
	"archive/zip"
	"bytes"
	"fmt"
	"io/fs"
	"os"
	"path/filepath"
	"sort"
	"strings"
	"time"
)

type entry struct {
	zipPath string
	srcPath string
	mode    fs.FileMode
}

func main() {
	repoRoot := filepath.Join("..", "..", "..")
	pluginSrc := filepath.Join(repoRoot, "plugins", "omarchy")
	iconSrc := filepath.Join(repoRoot, "macos", "AirClipboard", "Assets.xcassets", "AppIcon.appiconset", "icon_256x256@1x.png")

	var entries []entry
	err := filepath.WalkDir(pluginSrc, func(p string, d fs.DirEntry, walkErr error) error {
		if walkErr != nil {
			return walkErr
		}
		rel, err := filepath.Rel(pluginSrc, p)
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
		mode := fs.FileMode(0o644)
		if strings.HasSuffix(rel, ".py") || strings.HasSuffix(rel, ".sh") {
			mode = 0o755
		}
		entries = append(entries, entry{
			zipPath: "plugin/" + filepath.ToSlash(rel),
			srcPath: p,
			mode:    mode,
		})
		return nil
	})
	if err != nil {
		fatalf("walk %s: %v", pluginSrc, err)
	}

	entries = append(entries, entry{
		zipPath: "airclipboard.png",
		srcPath: iconSrc,
		mode:    0o644,
	})

	sort.Slice(entries, func(i, j int) bool {
		return entries[i].zipPath < entries[j].zipPath
	})

	var buf bytes.Buffer
	zw := zip.NewWriter(&buf)
	fixedTime := time.Date(2026, 1, 1, 0, 0, 0, 0, time.UTC)

	for _, e := range entries {
		data, err := os.ReadFile(e.srcPath)
		if err != nil {
			fatalf("read %s: %v", e.srcPath, err)
		}
		hdr := &zip.FileHeader{
			Name:     e.zipPath,
			Method:   zip.Deflate,
			Modified: fixedTime,
		}
		hdr.SetMode(e.mode)
		w, err := zw.CreateHeader(hdr)
		if err != nil {
			fatalf("create zip header %s: %v", e.zipPath, err)
		}
		if _, err := w.Write(data); err != nil {
			fatalf("write zip entry %s: %v", e.zipPath, err)
		}
	}
	if err := zw.Close(); err != nil {
		fatalf("close zip: %v", err)
	}

	tmp := "bundle.zip.tmp"
	if err := os.WriteFile(tmp, buf.Bytes(), 0o644); err != nil {
		fatalf("write %s: %v", tmp, err)
	}
	if err := os.Rename(tmp, "bundle.zip"); err != nil {
		_ = os.Remove(tmp)
		fatalf("rename %s -> bundle.zip: %v", tmp, err)
	}
}

func fatalf(format string, args ...any) {
	fmt.Fprintf(os.Stderr, "gen_bundle: "+format+"\n", args...)
	os.Exit(1)
}
