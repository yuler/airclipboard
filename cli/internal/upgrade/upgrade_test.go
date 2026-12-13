package upgrade

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"testing"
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
	if got := CompareURL("0.1.0", "0.2.0"); got != compareBase+"desktop-v0.1.0...desktop-v0.2.0" {
		t.Fatal(got)
	}
	if CompareURL("dev", "0.2.0") != "" {
		t.Fatal("dev should have no compare URL")
	}
}

func TestAssetKey(t *testing.T) {
	if k, err := AssetKey("linux", "arm64"); err != nil || k != "linux-arm64" {
		t.Fatal(k, err)
	}
	if _, err := AssetKey("darwin", "arm64"); err == nil {
		t.Fatal("darwin must be rejected")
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

func serve(t *testing.T, bin []byte, sumOf []byte) *Latest {
	sum := sha256.Sum256(sumOf)
	mux := http.NewServeMux()
	mux.HandleFunc("/airclipboard-1.0.0-linux-amd64", func(w http.ResponseWriter, _ *http.Request) { w.Write(bin) })
	mux.HandleFunc("/SHA256SUMS", func(w http.ResponseWriter, _ *http.Request) {
		fmt.Fprintf(w, "%s  airclipboard-1.0.0-linux-amd64\n", hex.EncodeToString(sum[:]))
	})
	srv := httptest.NewServer(mux)
	t.Cleanup(srv.Close)
	return &Latest{Tag: "desktop-v1.0.0", Assets: map[string]string{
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
