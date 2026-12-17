package upgrade

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"fmt"
	"io"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"sync/atomic"
	"testing"
	"time"
)

func TestNewer(t *testing.T) {
	cases := []struct {
		cur, latest string
		want        bool
	}{
		{"0.1.0", "0.2.0", true},
		{"0.2.0", "0.2.0", false},
		{"0.10.0", "0.9.0", false},
		{"desktop-v0.1.0", "0.1.1", true},
		{"cli-v0.1.0", "0.1.1", true},
		{"dev", "0.1.0", true},
		{"0.3.0-3-gabc", "0.3.0", false},
		{"0.1.0", "garbage", false},
	}
	for _, c := range cases {
		if got := Newer(c.cur, c.latest); got != c.want {
			t.Errorf("Newer(%q,%q)=%v want %v", c.cur, c.latest, got, c.want)
		}
	}
}

func TestCompareURL(t *testing.T) {
	if got := CompareURL(LineDesktop, "0.1.0", "0.2.0"); got != compareBase+"desktop-v0.1.0...desktop-v0.2.0" {
		t.Fatal(got)
	}
	if got := CompareURL(LineCLI, "0.1.0", "0.2.0"); got != compareBase+"cli-v0.1.0...cli-v0.2.0" {
		t.Fatal(got)
	}
	if CompareURL(LineCLI, "dev", "0.2.0") != "" {
		t.Fatal("dev should have no compare URL")
	}
}

func TestAssetKey(t *testing.T) {
	for _, tc := range []struct {
		goos, goarch, want string
	}{
		{"linux", "amd64", "linux-amd64"},
		{"linux", "arm64", "linux-arm64"},
		{"darwin", "amd64", "darwin-amd64"},
		{"darwin", "arm64", "darwin-arm64"},
	} {
		k, err := AssetKey(tc.goos, tc.goarch)
		if err != nil || k != tc.want {
			t.Fatalf("AssetKey(%s, %s) = (%q, %v), want %q", tc.goos, tc.goarch, k, err, tc.want)
		}
	}
	if _, err := AssetKey("windows", "amd64"); err == nil {
		t.Fatal("windows must be rejected")
	}
	if !InsideAppBundle("/Applications/AirClipboard.app/Contents/Helpers/airclipboard") {
		t.Fatal("bundle path not detected")
	}
	if p, ok := AppBundlePath("/Applications/AirClipboard.app/Contents/Helpers/airclipboard"); !ok || p != "/Applications/AirClipboard.app" {
		t.Fatalf("AppBundlePath = (%q, %v)", p, ok)
	}
	if p, ok := AppBundlePath("/Users/alice/Applications/AirClipboard.app/Contents/Helpers/airclipboard"); !ok || p != "/Users/alice/Applications/AirClipboard.app" {
		t.Fatalf("AppBundlePath custom dir = (%q, %v)", p, ok)
	}
	if _, ok := AppBundlePath("/usr/local/bin/airclipboard"); ok {
		t.Fatal("non-bundle path should not match")
	}
}

type roundTripFunc func(*http.Request) (*http.Response, error)

func (f roundTripFunc) RoundTrip(r *http.Request) (*http.Response, error) { return f(r) }

func TestFetchLatestRetriesTransientEOF(t *testing.T) {
	origBackoff := retryBackoff
	retryBackoff = func(int) time.Duration { return time.Millisecond }
	t.Cleanup(func() { retryBackoff = origBackoff })

	var attempts atomic.Int32
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		w.Header().Set("Content-Type", "application/json")
		fmt.Fprint(w, `{"version":"0.2.0","tag":"cli-v0.2.0","url":"https://example.com/r","assets":{}}`)
	}))
	t.Cleanup(srv.Close)

	base := srv.Client().Transport
	client := &http.Client{Transport: roundTripFunc(func(req *http.Request) (*http.Response, error) {
		if attempts.Add(1) == 1 {
			return nil, io.EOF
		}
		return base.RoundTrip(req)
	})}

	got, err := FetchLatest(context.Background(), client, srv.URL)
	if err != nil {
		t.Fatalf("FetchLatest after transient EOF failed: %v", err)
	}
	if got.Version != "0.2.0" || got.Tag != "cli-v0.2.0" {
		t.Fatalf("got %+v", got)
	}
	if attempts.Load() != 2 {
		t.Fatalf("attempts = %d, want 2", attempts.Load())
	}
}

func TestFetchLatestWithFallbackToGitHub(t *testing.T) {
	origBackoff := retryBackoff
	retryBackoff = func(int) time.Duration { return time.Millisecond }
	t.Cleanup(func() { retryBackoff = origBackoff })

	mux := http.NewServeMux()
	mux.HandleFunc("/latest.json", func(w http.ResponseWriter, _ *http.Request) {
		http.Error(w, "down", http.StatusBadGateway)
	})
	mux.HandleFunc("/releases", func(w http.ResponseWriter, _ *http.Request) {
		fmt.Fprint(w, `[
			{"tag_name":"desktop-v0.9.0","draft":false,"prerelease":false,"published_at":"2026-05-02T00:00:00Z","html_url":"https://gh/d","assets":[
				{"name":"AirClipboard-0.9.0.dmg","browser_download_url":"https://gh/AirClipboard-0.9.0.dmg"},
				{"name":"SHA256SUMS","browser_download_url":"https://gh/d-SHA256SUMS"}
			]},
			{"tag_name":"cli-v0.2.0","draft":false,"prerelease":false,"published_at":"2026-05-03T00:00:00Z","html_url":"https://gh/c2","assets":[
				{"name":"airclipboard-0.2.0-linux-amd64","browser_download_url":"https://gh/linux-amd64"},
				{"name":"airclipboard-0.2.0-darwin-arm64","browser_download_url":"https://gh/darwin-arm64"},
				{"name":"SHA256SUMS","browser_download_url":"https://gh/c2-SHA256SUMS"}
			]},
			{"tag_name":"cli-v0.1.0","draft":false,"prerelease":false,"published_at":"2026-05-01T00:00:00Z","html_url":"https://gh/c1","assets":[]},
			{"tag_name":"cli-v0.3.0","draft":false,"prerelease":true,"published_at":"2026-05-04T00:00:00Z","html_url":"https://gh/c3","assets":[]}
		]`)
	})
	srv := httptest.NewServer(mux)
	t.Cleanup(srv.Close)

	got, err := FetchLatestWithFallback(context.Background(), srv.Client(), srv.URL+"/latest.json", LineCLI, srv.URL+"/releases")
	if err != nil {
		t.Fatalf("FetchLatestWithFallback failed: %v", err)
	}
	if got.Version != "0.2.0" || got.Tag != "cli-v0.2.0" || got.Assets["darwin-arm64"] != "https://gh/darwin-arm64" || got.Assets["sha256sums"] != "https://gh/c2-SHA256SUMS" {
		t.Fatalf("unexpected fallback result: %+v", got)
	}

	gotDesktop, err := FetchLatestWithFallback(context.Background(), srv.Client(), srv.URL+"/latest.json", LineDesktop, srv.URL+"/releases")
	if err != nil {
		t.Fatalf("desktop fallback failed: %v", err)
	}
	if gotDesktop.Version != "0.9.0" || gotDesktop.Assets["macos-dmg"] != "https://gh/AirClipboard-0.9.0.dmg" {
		t.Fatalf("unexpected desktop fallback result: %+v", gotDesktop)
	}
}

func serve(t *testing.T, bin []byte, sumOf []byte) *Latest {
	sum := sha256.Sum256(sumOf)
	mux := http.NewServeMux()
	mux.HandleFunc("/airclipboard-1.0.0-linux-amd64", func(w http.ResponseWriter, _ *http.Request) { w.Write(bin) })
	mux.HandleFunc("/SHA256SUMS", func(w http.ResponseWriter, _ *http.Request) {
		fmt.Fprintf(w, "%s  airclipboard-1.0.0-linux-amd64\n", hex.EncodeToString(sum[:]))
	})
	srv := httptest.NewServer(mux)
	t.Cleanup(srv.Close)
	return &Latest{Tag: "cli-v1.0.0", Assets: map[string]string{
		"linux-amd64": srv.URL + "/airclipboard-1.0.0-linux-amd64",
		"sha256sums":  srv.URL + "/SHA256SUMS",
	}}
}

func TestInstall(t *testing.T) {
	exe := filepath.Join(t.TempDir(), "airclipboard")
	os.WriteFile(exe, []byte("old"), 0o755)
	l := serve(t, []byte("new"), []byte("new"))
	if err := Install(context.Background(), http.DefaultClient, l, "linux-amd64", exe, nil); err != nil {
		t.Fatal(err)
	}
	if b, _ := os.ReadFile(exe); string(b) != "new" {
		t.Fatalf("exe = %q", b)
	}
}

func TestInstallChecksumMismatchKeepsOld(t *testing.T) {
	exe := filepath.Join(t.TempDir(), "airclipboard")
	os.WriteFile(exe, []byte("old"), 0o755)
	l := serve(t, []byte("tampered"), []byte("new"))
	if err := Install(context.Background(), http.DefaultClient, l, "linux-amd64", exe, nil); err == nil {
		t.Fatal("want checksum error")
	}
	if b, _ := os.ReadFile(exe); string(b) != "old" {
		t.Fatalf("exe replaced: %q", b)
	}
	if es, _ := os.ReadDir(filepath.Dir(exe)); len(es) != 1 {
		t.Fatalf("temp file left behind: %v", es)
	}
}
