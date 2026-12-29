//go:build linux

package clipboard

import (
	"bytes"
	"image"
	"image/color"
	"image/jpeg"
	"image/png"
	"net"
	"os"
	"path/filepath"
	"testing"
)

func TestMatchPreferredMime(t *testing.T) {
	// Image-only clipboard should NOT match any text MIME type.
	if got := matchPreferredMime("image/png\nimage/bmp\n", preferredTextMimes); got != "" {
		t.Fatalf("expected no text mime for image-only clipboard, got %q", got)
	}
	if got := matchPreferredMime("image/png\nimage/bmp\n", preferredImageMimes); got != "image/png" {
		t.Fatalf("expected image/png, got %q", got)
	}
	if got := matchPreferredMime("text/html\ntext/plain;charset=utf-8\n", preferredTextMimes); got != "text/plain;charset=utf-8" {
		t.Fatalf("expected text/plain;charset=utf-8, got %q", got)
	}
	if got := matchPreferredMime("image/jpeg\n", preferredImageMimes); got != "image/jpeg" {
		t.Fatalf("expected image/jpeg, got %q", got)
	}
	if !hasFileURLMime("text/uri-list\ntext/plain;charset=utf-8\n") {
		t.Fatalf("expected text/uri-list to be detected as file URL mime")
	}
	if !hasFileURLMime("x-special/gnome-copied-files\ntext/plain\n") {
		t.Fatalf("expected x-special/gnome-copied-files to be detected as file URL mime")
	}
	if hasFileURLMime("text/plain;charset=utf-8\ntext/html\n") {
		t.Fatalf("did not expect plain text clipboard to match file URL mime")
	}
}

func TestNormalizeImageToPNGConvertsJPEG(t *testing.T) {
	img := image.NewRGBA(image.Rect(0, 0, 8, 6))
	img.Set(0, 0, color.RGBA{R: 255, G: 0, B: 0, A: 255})
	var jpgBuf bytes.Buffer
	if err := jpeg.Encode(&jpgBuf, img, &jpeg.Options{Quality: 85}); err != nil {
		t.Fatalf("encode jpeg: %v", err)
	}

	out, mime := NormalizeImageToPNG(jpgBuf.Bytes(), "image/jpeg")
	if mime != "image/png" {
		t.Fatalf("expected image/png, got %q", mime)
	}
	if !bytes.HasPrefix(out, pngMagic) {
		t.Fatalf("expected PNG header, got %x", out[:min(8, len(out))])
	}
	decoded, err := png.Decode(bytes.NewReader(out))
	if err != nil {
		t.Fatalf("decode normalized png: %v", err)
	}
	if decoded.Bounds().Dx() != 8 || decoded.Bounds().Dy() != 6 {
		t.Fatalf("unexpected bounds: %v", decoded.Bounds())
	}
}

func TestNormalizeImageToPNGPreservesPNG(t *testing.T) {
	raw := append([]byte(nil), pngMagic...)
	raw = append(raw, 1, 2, 3, 4)
	out, mime := NormalizeImageToPNG(raw, "image/png")
	if mime != "image/png" || !bytes.Equal(out, raw) {
		t.Fatalf("expected PNG bytes preserved unchanged")
	}
}

func TestResolveWaylandDisplay(t *testing.T) {
	if got := resolveWaylandDisplay("wayland-9", ""); got != "wayland-9" {
		t.Fatalf("expected explicit WAYLAND_DISPLAY, got %q", got)
	}

	dir := t.TempDir()
	// Plain regular files and .lock files must be ignored (X11-safe).
	if err := os.WriteFile(filepath.Join(dir, "wayland-0.lock"), nil, 0o600); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(dir, "wayland-0"), nil, 0o600); err != nil {
		t.Fatal(err)
	}
	if got := resolveWaylandDisplay("", dir); got != "" {
		t.Fatalf("expected empty display when no unix socket exists, got %q", got)
	}

	// Real Unix socket named wayland-1 should be detected.
	sockPath := filepath.Join(dir, "wayland-1")
	ln, err := net.Listen("unix", sockPath)
	if err != nil {
		t.Fatalf("listen unix socket: %v", err)
	}
	defer ln.Close()

	if got := resolveWaylandDisplay("", dir); got != "wayland-1" {
		t.Fatalf("expected detected socket wayland-1, got %q", got)
	}
}
