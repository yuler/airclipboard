//go:build linux

package clipboard

import (
	"bytes"
	"context"
	"errors"
	"net/url"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"time"
)

const clipboardCmdTimeout = 2 * time.Second

type systemProvider struct{}

func NewSystemProvider() Provider {
	return &systemProvider{}
}

var (
	preferredTextMimes = []string{
		"text/plain;charset=utf-8",
		"text/plain",
		"UTF8_STRING",
		"STRING",
		"TEXT",
	}
	preferredImageMimes = []string{
		"image/png",
		"image/jpeg",
		"image/webp",
		"image/gif",
	}
	fileURLMimes = []string{
		"text/uri-list",
		"x-special/gnome-copied-files",
	}
	concealedMimes = []string{
		"x-kde-passwordManagerHint",
		"application/x-kde-passwordmanagerhint",
		"org.nspasteboard.ConcealedType",
		"org.nspasteboard.TransientType",
	}
)

func hasConcealedMime(typesOutput string) bool {
	for _, line := range strings.Split(typesOutput, "\n") {
		t := strings.TrimSpace(line)
		for _, want := range concealedMimes {
			if strings.EqualFold(t, want) {
				return true
			}
		}
	}
	return false
}

func hasFileURLMime(typesOutput string) bool {
	return matchPreferredMime(typesOutput, fileURLMimes) != ""
}

func matchPreferredMime(typesOutput string, preferred []string) string {
	avail := make(map[string]struct{})
	for _, line := range strings.Split(typesOutput, "\n") {
		t := strings.TrimSpace(line)
		if t != "" {
			avail[t] = struct{}{}
		}
	}
	for _, want := range preferred {
		if _, ok := avail[want]; ok {
			return want
		}
	}
	return ""
}

func wlPasteTypes(wlPastePath string) (string, error) {
	ctx, cancel := context.WithTimeout(context.Background(), clipboardCmdTimeout)
	defer cancel()
	out, err := waylandCommandContext(ctx, wlPastePath, "--list-types").Output()
	if err != nil {
		return "", err
	}
	return string(out), nil
}

// resolveWaylandDisplay returns the active Wayland display name. When the
// daemon starts before the compositor (e.g. a systemd user service started
// ahead of graphical-session.target), WAYLAND_DISPLAY may be empty in the
// process environment even after the compositor socket appears under
// XDG_RUNTIME_DIR. Probing XDG_RUNTIME_DIR/wayland-* lets wl-paste/wl-copy
// recover automatically while still returning "" on X11-only sessions.
func resolveWaylandDisplay(envDisplay, runtimeDir string) string {
	if d := strings.TrimSpace(envDisplay); d != "" {
		return d
	}
	dir := strings.TrimSpace(runtimeDir)
	if dir == "" {
		return ""
	}
	entries, err := os.ReadDir(dir)
	if err != nil {
		return ""
	}
	for _, entry := range entries {
		name := entry.Name()
		if !strings.HasPrefix(name, "wayland-") || strings.HasSuffix(name, ".lock") {
			continue
		}
		info, err := os.Stat(filepath.Join(dir, name))
		if err != nil || info.Mode()&os.ModeSocket == 0 {
			continue
		}
		return name
	}
	return ""
}

func waylandDisplay() string {
	return resolveWaylandDisplay(os.Getenv("WAYLAND_DISPLAY"), os.Getenv("XDG_RUNTIME_DIR"))
}

// waylandUsable reports whether wl-clipboard tools should be tried first.
// wl-paste/wl-copy are commonly installed on X11 desktops too, where they
// cannot connect to a compositor; in that case fall back to X11 tools.
func waylandUsable() bool {
	return waylandDisplay() != ""
}

func waylandCommandContext(ctx context.Context, path string, args ...string) *exec.Cmd {
	cmd := exec.CommandContext(ctx, path, args...)
	if strings.TrimSpace(os.Getenv("WAYLAND_DISPLAY")) == "" {
		if disp := waylandDisplay(); disp != "" {
			cmd.Env = append(os.Environ(), "WAYLAND_DISPLAY="+disp)
		}
	}
	return cmd
}

func runCmdOutput(path string, args ...string) ([]byte, error) {
	ctx, cancel := context.WithTimeout(context.Background(), clipboardCmdTimeout)
	defer cancel()
	return exec.CommandContext(ctx, path, args...).Output()
}

func (s *systemProvider) Read() (string, error) {
	if path, err := exec.LookPath("wl-paste"); err == nil && waylandUsable() {
		typesOut, err := wlPasteTypes(path)
		if err != nil {
			// Empty clipboard or no selection owner.
			return "", nil
		}
		if hasConcealedMime(typesOut) {
			return "", ErrConcealed
		}
		if hasFileURLMime(typesOut) {
			// File manager copies offer both text/uri-list and text/plain (raw path).
			// Skip plain-text read so file paths are not auto-broadcast as text.
			return "", nil
		}
		textMime := matchPreferredMime(typesOut, preferredTextMimes)
		if textMime == "" {
			// Clipboard holds non-text data (e.g. an image); do not dump raw binary as text.
			return "", nil
		}
		ctx, cancel := context.WithTimeout(context.Background(), clipboardCmdTimeout)
		defer cancel()
		out, err := waylandCommandContext(ctx, path, "--no-newline", "--type", textMime).Output()
		if err == nil {
			return string(out), nil
		}
		return "", nil
	}
	if path, err := exec.LookPath("xclip"); err == nil {
		if targets, err := runCmdOutput(path, "-selection", "clipboard", "-t", "TARGETS", "-o"); err == nil {
			if hasConcealedMime(string(targets)) {
				return "", ErrConcealed
			}
			if hasFileURLMime(string(targets)) {
				return "", nil
			}
			textMime := matchPreferredMime(string(targets), preferredTextMimes)
			if textMime == "" {
				// Clipboard holds non-text data (e.g. an image); do not dump raw binary as text.
				return "", nil
			}
			out, err := runCmdOutput(path, "-selection", "clipboard", "-t", textMime, "-o")
			if err == nil {
				return string(out), nil
			}
			return "", nil
		}
		out, err := runCmdOutput(path, "-o", "-selection", "clipboard")
		if err == nil {
			return string(out), nil
		}
	}
	if path, err := exec.LookPath("xsel"); err == nil {
		out, err := runCmdOutput(path, "--clipboard", "--output")
		if err == nil {
			return string(out), nil
		}
	}
	return "", errors.New("no clipboard tool found (install wl-clipboard, xclip, or xsel)")
}

func (s *systemProvider) Write(text string) error {
	if path, err := exec.LookPath("wl-copy"); err == nil && waylandUsable() {
		ctx, cancel := context.WithTimeout(context.Background(), clipboardCmdTimeout)
		defer cancel()
		cmd := waylandCommandContext(ctx, path)
		cmd.Stdin = bytes.NewBufferString(text)
		return cmd.Run()
	}
	if path, err := exec.LookPath("xclip"); err == nil {
		ctx, cancel := context.WithTimeout(context.Background(), clipboardCmdTimeout)
		defer cancel()
		cmd := exec.CommandContext(ctx, path, "-i", "-selection", "clipboard")
		cmd.Stdin = bytes.NewBufferString(text)
		return cmd.Run()
	}
	if path, err := exec.LookPath("xsel"); err == nil {
		ctx, cancel := context.WithTimeout(context.Background(), clipboardCmdTimeout)
		defer cancel()
		cmd := exec.CommandContext(ctx, path, "--clipboard", "--input")
		cmd.Stdin = bytes.NewBufferString(text)
		return cmd.Run()
	}
	return errors.New("no clipboard tool found (install wl-clipboard, xclip, or xsel)")
}

func (s *systemProvider) ReadImage() ([]byte, string, error) {
	if path, err := exec.LookPath("wl-paste"); err == nil && waylandUsable() {
		typesOut, err := wlPasteTypes(path)
		if err == nil {
			if hasConcealedMime(typesOut) {
				return nil, "", ErrConcealed
			}
			imgMime := matchPreferredMime(typesOut, preferredImageMimes)
			if imgMime != "" {
				ctx, cancel := context.WithTimeout(context.Background(), clipboardCmdTimeout)
				defer cancel()
				out, err := waylandCommandContext(ctx, path, "--type", imgMime).Output()
				if err == nil && len(out) > 0 {
					return out, imgMime, nil
				}
			}
		}
		return nil, "", errors.New("no image in clipboard")
	}
	if path, err := exec.LookPath("xclip"); err == nil {
		available := preferredImageMimes
		if targets, err := runCmdOutput(path, "-selection", "clipboard", "-t", "TARGETS", "-o"); err == nil {
			if hasConcealedMime(string(targets)) {
				return nil, "", ErrConcealed
			}
			// xclip silently falls back to another target when the requested
			// type is unavailable, so only request image types actually offered.
			available = nil
			for _, mime := range preferredImageMimes {
				if matchPreferredMime(string(targets), []string{mime}) != "" {
					available = append(available, mime)
				}
			}
			if len(available) == 0 {
				return nil, "", errors.New("no image in clipboard")
			}
		}
		for _, mime := range available {
			out, err := runCmdOutput(path, "-selection", "clipboard", "-t", mime, "-o")
			if err == nil && len(out) > 0 {
				return out, mime, nil
			}
		}
	}
	return nil, "", errors.New("no image in clipboard or no image clipboard tool found (install wl-clipboard or xclip)")
}

func (s *systemProvider) WriteImage(data []byte, mime string) error {
	normData, normMime := NormalizeImageToPNG(data, mime)
	if normMime == "" {
		normMime = "image/png"
	}
	if path, err := exec.LookPath("wl-copy"); err == nil && waylandUsable() {
		ctx, cancel := context.WithTimeout(context.Background(), clipboardCmdTimeout)
		defer cancel()
		cmd := waylandCommandContext(ctx, path, "--type", normMime)
		cmd.Stdin = bytes.NewReader(normData)
		return cmd.Run()
	}
	if path, err := exec.LookPath("xclip"); err == nil {
		ctx, cancel := context.WithTimeout(context.Background(), clipboardCmdTimeout)
		defer cancel()
		cmd := exec.CommandContext(ctx, path, "-selection", "clipboard", "-t", normMime, "-i")
		cmd.Stdin = bytes.NewReader(normData)
		return cmd.Run()
	}
	return errors.New("no image clipboard tool found (install wl-clipboard or xclip)")
}

func parseURIList(raw string) []string {
	var paths []string
	for _, line := range strings.Split(raw, "\n") {
		line = strings.TrimSpace(strings.TrimSuffix(line, "\r"))
		if line == "" || strings.HasPrefix(line, "#") {
			continue
		}
		u, err := url.Parse(line)
		if err != nil || u.Scheme != "file" {
			continue
		}
		if p := u.Path; p != "" {
			paths = append(paths, p)
		}
	}
	return paths
}

func formatURIList(paths []string) string {
	var b strings.Builder
	for _, p := range paths {
		abs, err := filepath.Abs(p)
		if err != nil {
			abs = p
		}
		u := url.URL{Scheme: "file", Path: abs}
		b.WriteString(u.String())
		b.WriteString("\r\n")
	}
	return b.String()
}

func (s *systemProvider) ReadFileURLs() ([]string, error) {
	if path, err := exec.LookPath("wl-paste"); err == nil && waylandUsable() {
		typesOut, err := wlPasteTypes(path)
		if err == nil {
			if hasConcealedMime(typesOut) {
				return nil, ErrConcealed
			}
			if matchPreferredMime(typesOut, []string{"text/uri-list"}) != "" {
				ctx, cancel := context.WithTimeout(context.Background(), clipboardCmdTimeout)
				defer cancel()
				out, err := waylandCommandContext(ctx, path, "--type", "text/uri-list").Output()
				if err == nil {
					if paths := parseURIList(string(out)); len(paths) > 0 {
						return paths, nil
					}
				}
			}
		}
		return nil, errors.New("no file URLs in clipboard")
	}
	if path, err := exec.LookPath("xclip"); err == nil {
		if targets, err := runCmdOutput(path, "-selection", "clipboard", "-t", "TARGETS", "-o"); err == nil {
			if hasConcealedMime(string(targets)) {
				return nil, ErrConcealed
			}
			if matchPreferredMime(string(targets), []string{"text/uri-list"}) != "" {
				out, err := runCmdOutput(path, "-selection", "clipboard", "-t", "text/uri-list", "-o")
				if err == nil {
					if paths := parseURIList(string(out)); len(paths) > 0 {
						return paths, nil
					}
				}
			}
		}
	}
	return nil, errors.New("no file URLs in clipboard")
}

func (s *systemProvider) WriteFileURLs(paths []string) error {
	if len(paths) == 0 {
		return errors.New("no file paths to write")
	}
	payload := formatURIList(paths)
	if path, err := exec.LookPath("wl-copy"); err == nil && waylandUsable() {
		ctx, cancel := context.WithTimeout(context.Background(), clipboardCmdTimeout)
		defer cancel()
		cmd := waylandCommandContext(ctx, path, "--type", "text/uri-list")
		cmd.Stdin = strings.NewReader(payload)
		return cmd.Run()
	}
	if path, err := exec.LookPath("xclip"); err == nil {
		ctx, cancel := context.WithTimeout(context.Background(), clipboardCmdTimeout)
		defer cancel()
		cmd := exec.CommandContext(ctx, path, "-selection", "clipboard", "-t", "text/uri-list", "-i")
		cmd.Stdin = strings.NewReader(payload)
		return cmd.Run()
	}
	return errors.New("no file URL clipboard tool found (install wl-clipboard or xclip)")
}
