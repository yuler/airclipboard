// Package upgrade implements `airclipboard upgrade` for standalone (Linux) installs.
// The macOS app updates itself through Sparkle; its bundled daemon must not be replaced here.
package upgrade

import (
	"bufio"
	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"os"
	"path/filepath"
	"strconv"
	"strings"
)

const (
	DefaultLatestURL = "https://airclipboard.yuler.dev/releases/desktop/latest.json"
	compareBase      = "https://github.com/yuler/airclipboard/compare/"
)

// Latest mirrors releases/desktop/latest.json (see scripts/pages-latest-json.sh).
type Latest struct {
	Version string            `json:"version"`
	Tag     string            `json:"tag"`
	URL     string            `json:"url"`
	Assets  map[string]string `json:"assets"`
}

// FetchLatest downloads and parses latest.json.
func FetchLatest(ctx context.Context, c *http.Client, url string) (*Latest, error) {
	body, err := get(ctx, c, url)
	if err != nil {
		return nil, err
	}
	defer body.Close()
	var l Latest
	if err := json.NewDecoder(body).Decode(&l); err != nil {
		return nil, fmt.Errorf("parse %s: %w", url, err)
	}
	return &l, nil
}

// Newer reports whether latest is a higher X.Y.Z than current.
// An unparsable current version (e.g. "dev") counts as older.
func Newer(current, latest string) bool {
	l, ok := parse(latest)
	if !ok {
		return false
	}
	c, ok := parse(current)
	if !ok {
		return true
	}
	for i := range l {
		if l[i] != c[i] {
			return l[i] > c[i]
		}
	}
	return false
}

func parse(v string) ([3]int, bool) {
	var out [3]int
	v = strings.TrimPrefix(strings.TrimPrefix(v, "desktop-"), "v")
	if i := strings.IndexAny(v, "-+"); i >= 0 {
		v = v[:i]
	}
	parts := strings.Split(v, ".")
	if len(parts) != 3 {
		return out, false
	}
	for i, p := range parts {
		n, err := strconv.Atoi(p)
		if err != nil {
			return out, false
		}
		out[i] = n
	}
	return out, true
}

// CompareURL is the GitHub page listing every change from the current version to latest
// ("desktop-vA...desktop-vB"). Empty when current is not a release version.
func CompareURL(current, latest string) string {
	if _, ok := parse(current); !ok {
		return ""
	}
	c := strings.TrimPrefix(strings.TrimPrefix(current, "desktop-"), "v")
	return fmt.Sprintf("%sdesktop-v%s...desktop-v%s", compareBase, c, latest)
}

// AssetKey is the latest.json asset for this platform, or an error when no standalone build exists.
func AssetKey(goos, goarch string) (string, error) {
	if goos != "linux" || (goarch != "amd64" && goarch != "arm64") {
		return "", fmt.Errorf("no standalone build for %s/%s; on macOS update the app (Check for Updates…)", goos, goarch)
	}
	return "linux-" + goarch, nil
}

// InsideAppBundle reports whether exe lives in a macOS .app bundle (managed by Sparkle).
func InsideAppBundle(exe string) bool {
	return strings.Contains(exe, ".app/Contents/")
}

// Install downloads the asset, verifies it against SHA256SUMS, and atomically replaces exe.
func Install(ctx context.Context, c *http.Client, l *Latest, key, exe string) error {
	assetURL, sumsURL := l.Assets[key], l.Assets["sha256sums"]
	if assetURL == "" || sumsURL == "" {
		return fmt.Errorf("release %s has no %s asset", l.Tag, key)
	}
	want, err := expectedSum(ctx, c, sumsURL, filepath.Base(assetURL))
	if err != nil {
		return err
	}
	body, err := get(ctx, c, assetURL)
	if err != nil {
		return err
	}
	defer body.Close()

	tmp, err := os.CreateTemp(filepath.Dir(exe), ".airclipboard-upgrade-*")
	if err != nil {
		return fmt.Errorf("cannot write next to %s (try sudo): %w", exe, err)
	}
	defer os.Remove(tmp.Name())
	h := sha256.New()
	if _, err := io.Copy(io.MultiWriter(tmp, h), body); err != nil {
		tmp.Close()
		return err
	}
	if err := tmp.Close(); err != nil {
		return err
	}
	if got := hex.EncodeToString(h.Sum(nil)); got != want {
		return fmt.Errorf("checksum mismatch for %s: got %s, want %s", filepath.Base(assetURL), got, want)
	}
	if err := os.Chmod(tmp.Name(), 0o755); err != nil {
		return err
	}
	return os.Rename(tmp.Name(), exe)
}

func expectedSum(ctx context.Context, c *http.Client, url, name string) (string, error) {
	body, err := get(ctx, c, url)
	if err != nil {
		return "", err
	}
	defer body.Close()
	sc := bufio.NewScanner(body)
	for sc.Scan() {
		f := strings.Fields(sc.Text())
		if len(f) == 2 && strings.TrimPrefix(f[1], "*") == name {
			return f[0], nil
		}
	}
	return "", errors.Join(sc.Err(), fmt.Errorf("%s not listed in SHA256SUMS", name))
}

func get(ctx context.Context, c *http.Client, url string) (io.ReadCloser, error) {
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, url, nil)
	if err != nil {
		return nil, err
	}
	resp, err := c.Do(req)
	if err != nil {
		return nil, err
	}
	if resp.StatusCode != http.StatusOK {
		resp.Body.Close()
		return nil, fmt.Errorf("GET %s: %s", url, resp.Status)
	}
	return resp.Body, nil
}
