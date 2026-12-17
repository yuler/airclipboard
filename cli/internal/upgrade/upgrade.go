// Package upgrade implements `airclipboard upgrade` for standalone CLI binaries
// (Linux / macOS) and macOS .app bundles.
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
	"time"
)

const (
	LineDesktop = "desktop"
	LineCLI     = "cli"

	DefaultDesktopLatestURL  = "https://airclipboard.yuler.dev/releases/desktop/latest.json"
	DefaultCLILatestURL      = "https://airclipboard.yuler.dev/releases/cli/latest.json"
	DefaultGitHubReleasesAPI = "https://api.github.com/repos/yuler/airclipboard/releases?per_page=100"

	compareBase = "https://github.com/yuler/airclipboard/compare/"
)

// DefaultLatestURL returns the Pages latest.json URL for the given release line.
func DefaultLatestURL(line string) string {
	if line == LineDesktop {
		return DefaultDesktopLatestURL
	}
	return DefaultCLILatestURL
}

// Latest mirrors releases/<line>/latest.json (see scripts/pages-latest-json.sh).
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

// FetchLatestWithFallback tries latestURL first (with transient retry) and falls back
// to querying the GitHub Releases API for the newest published `<line>-vX.Y.Z` release.
func FetchLatestWithFallback(ctx context.Context, c *http.Client, latestURL, line, apiURL string) (*Latest, error) {
	l, err := FetchLatest(ctx, c, latestURL)
	if err == nil {
		return l, nil
	}
	if apiURL == "" {
		return nil, err
	}
	fallback, ferr := FetchLatestFromGitHub(ctx, c, apiURL, line)
	if ferr != nil {
		return nil, fmt.Errorf("%w (GitHub fallback also failed: %v)", err, ferr)
	}
	return fallback, nil
}

type ghRelease struct {
	TagName     string `json:"tag_name"`
	Draft       bool   `json:"draft"`
	Prerelease  bool   `json:"prerelease"`
	PublishedAt string `json:"published_at"`
	HTMLURL     string `json:"html_url"`
	Assets      []struct {
		Name               string `json:"name"`
		BrowserDownloadURL string `json:"browser_download_url"`
	} `json:"assets"`
}

// FetchLatestFromGitHub queries the GitHub Releases API and builds a Latest entry
// matching scripts/pages-latest-json.sh for the given release line ("cli" or "desktop").
func FetchLatestFromGitHub(ctx context.Context, c *http.Client, apiURL, line string) (*Latest, error) {
	body, err := getWithHeaders(ctx, c, apiURL, map[string]string{
		"Accept":     "application/vnd.github+json",
		"User-Agent": "airclipboard-cli",
	})
	if err != nil {
		return nil, err
	}
	defer body.Close()
	var rels []ghRelease
	if err := json.NewDecoder(body).Decode(&rels); err != nil {
		return nil, fmt.Errorf("parse %s: %w", apiURL, err)
	}
	prefix := line + "-v"
	var best *ghRelease
	for i := range rels {
		r := &rels[i]
		if r.Draft || r.Prerelease || !strings.HasPrefix(r.TagName, prefix) {
			continue
		}
		if _, ok := parse(strings.TrimPrefix(r.TagName, prefix)); !ok {
			continue
		}
		if best == nil || r.PublishedAt > best.PublishedAt {
			best = r
		}
	}
	if best == nil {
		return nil, fmt.Errorf("no published %s release found", line)
	}
	assets := make(map[string]string)
	for _, a := range best.Assets {
		switch {
		case a.Name == "SHA256SUMS":
			assets["sha256sums"] = a.BrowserDownloadURL
		case line == LineDesktop && strings.HasPrefix(a.Name, "AirClipboard-") && strings.HasSuffix(a.Name, ".dmg"):
			assets["macos-dmg"] = a.BrowserDownloadURL
		case line == LineCLI && strings.HasSuffix(a.Name, "-linux-amd64"):
			assets["linux-amd64"] = a.BrowserDownloadURL
		case line == LineCLI && strings.HasSuffix(a.Name, "-linux-arm64"):
			assets["linux-arm64"] = a.BrowserDownloadURL
		case line == LineCLI && strings.HasSuffix(a.Name, "-darwin-amd64"):
			assets["darwin-amd64"] = a.BrowserDownloadURL
		case line == LineCLI && strings.HasSuffix(a.Name, "-darwin-arm64"):
			assets["darwin-arm64"] = a.BrowserDownloadURL
		}
	}
	return &Latest{
		Version: strings.TrimPrefix(best.TagName, prefix),
		Tag:     best.TagName,
		URL:     best.HTMLURL,
		Assets:  assets,
	}, nil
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

func trimVersionPrefixes(v string) string {
	v = strings.TrimPrefix(v, "desktop-")
	v = strings.TrimPrefix(v, "cli-")
	v = strings.TrimPrefix(v, "v")
	return v
}

func parse(v string) ([3]int, bool) {
	var out [3]int
	v = trimVersionPrefixes(v)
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
// ("<line>-vA...<line>-vB"). Empty when current is not a release version.
func CompareURL(line, current, latest string) string {
	if _, ok := parse(current); !ok {
		return ""
	}
	c := trimVersionPrefixes(current)
	l := trimVersionPrefixes(latest)
	return fmt.Sprintf("%s%s-v%s...%s-v%s", compareBase, line, c, line, l)
}

// AssetKey is the latest.json asset for a standalone CLI binary on this platform.
func AssetKey(goos, goarch string) (string, error) {
	if (goos != "linux" && goos != "darwin") || (goarch != "amd64" && goarch != "arm64") {
		return "", fmt.Errorf("no standalone build for %s/%s", goos, goarch)
	}
	return goos + "-" + goarch, nil
}

// AppBundlePath returns the enclosing .app bundle path when exe lives inside a
// macOS .app bundle (e.g. /Applications/AirClipboard.app/Contents/Helpers/airclipboard).
func AppBundlePath(exe string) (string, bool) {
	const marker = ".app/Contents/"
	idx := strings.Index(exe, marker)
	if idx < 0 {
		return "", false
	}
	return exe[:idx+len(".app")], true
}

// InsideAppBundle reports whether exe lives in a macOS .app bundle.
func InsideAppBundle(exe string) bool {
	_, ok := AppBundlePath(exe)
	return ok
}

// Install downloads the asset, verifies it against SHA256SUMS, and atomically replaces exe.
func Install(ctx context.Context, c *http.Client, l *Latest, key, exe string, rep Reporter) error {
	assetURL, sumsURL := l.Assets[key], l.Assets["sha256sums"]
	if assetURL == "" || sumsURL == "" {
		return fmt.Errorf("release %s has no %s asset", l.Tag, key)
	}
	tmp, err := os.CreateTemp(filepath.Dir(exe), ".airclipboard-upgrade-*")
	if err != nil {
		return fmt.Errorf("cannot write next to %s (try sudo): %w", exe, err)
	}
	defer os.Remove(tmp.Name())
	if err := downloadVerified(ctx, c, assetURL, sumsURL, tmp, rep); err != nil {
		tmp.Close()
		return err
	}
	if err := tmp.Close(); err != nil {
		return err
	}
	if err := os.Chmod(tmp.Name(), 0o755); err != nil {
		return err
	}
	reportStep(rep, fmt.Sprintf("Replacing %s", exe))
	return os.Rename(tmp.Name(), exe)
}

func downloadVerified(ctx context.Context, c *http.Client, assetURL, sumsURL string, dst io.Writer, rep Reporter) error {
	name := filepath.Base(assetURL)
	want, err := expectedSum(ctx, c, sumsURL, name)
	if err != nil {
		return err
	}
	reportStep(rep, fmt.Sprintf("Downloading %s", name))
	resp, err := getResp(ctx, c, assetURL, nil)
	if err != nil {
		return err
	}
	defer resp.Body.Close()

	h := sha256.New()
	pw := &progressWriter{rep: rep, total: resp.ContentLength}
	_, err = io.Copy(io.MultiWriter(dst, h, pw), resp.Body)
	reportProgressDone(rep)
	if err != nil {
		return err
	}
	reportStep(rep, "Verifying SHA256 checksum")
	if got := hex.EncodeToString(h.Sum(nil)); got != want {
		return fmt.Errorf("checksum mismatch for %s: got %s, want %s", name, got, want)
	}
	return nil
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
	return getWithHeaders(ctx, c, url, nil)
}

func getWithHeaders(ctx context.Context, c *http.Client, url string, headers map[string]string) (io.ReadCloser, error) {
	resp, err := getResp(ctx, c, url, headers)
	if err != nil {
		return nil, err
	}
	return resp.Body, nil
}

const maxGETAttempts = 3

var retryBackoff = func(attempt int) time.Duration {
	return time.Duration(attempt) * 200 * time.Millisecond
}

func isRetryableNetErr(err error) bool {
	if err == nil || errors.Is(err, context.Canceled) || errors.Is(err, context.DeadlineExceeded) {
		return false
	}
	if errors.Is(err, io.EOF) || errors.Is(err, io.ErrUnexpectedEOF) {
		return true
	}
	msg := strings.ToLower(err.Error())
	return strings.Contains(msg, "eof") || strings.Contains(msg, "connection reset")
}

func getResp(ctx context.Context, c *http.Client, url string, headers map[string]string) (*http.Response, error) {
	var lastErr error
	for attempt := 1; attempt <= maxGETAttempts; attempt++ {
		req, err := http.NewRequestWithContext(ctx, http.MethodGet, url, nil)
		if err != nil {
			return nil, err
		}
		for k, v := range headers {
			req.Header.Set(k, v)
		}
		resp, err := c.Do(req)
		if err != nil {
			lastErr = err
			if attempt < maxGETAttempts && isRetryableNetErr(err) {
				select {
				case <-ctx.Done():
					return nil, ctx.Err()
				case <-time.After(retryBackoff(attempt)):
				}
				continue
			}
			return nil, err
		}
		if resp.StatusCode != http.StatusOK {
			resp.Body.Close()
			return nil, fmt.Errorf("GET %s: %s", url, resp.Status)
		}
		return resp, nil
	}
	return nil, lastErr
}
