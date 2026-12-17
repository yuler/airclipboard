//go:build linux

package clipboard

import (
	"bytes"
	"errors"
	"os"
	"os/exec"
	"strings"
)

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
)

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
	out, err := exec.Command(wlPastePath, "--list-types").Output()
	if err != nil {
		return "", err
	}
	return string(out), nil
}

// waylandUsable reports whether wl-clipboard tools should be tried first.
// wl-paste/wl-copy are commonly installed on X11 desktops too, where they
// cannot connect to a compositor; in that case fall back to X11 tools.
func waylandUsable() bool {
	return os.Getenv("WAYLAND_DISPLAY") != ""
}

func (s *systemProvider) Read() (string, error) {
	if path, err := exec.LookPath("wl-paste"); err == nil && waylandUsable() {
		typesOut, err := wlPasteTypes(path)
		if err != nil {
			// Empty clipboard or no selection owner.
			return "", nil
		}
		textMime := matchPreferredMime(typesOut, preferredTextMimes)
		if textMime == "" {
			// Clipboard holds non-text data (e.g. an image); do not dump raw binary as text.
			return "", nil
		}
		out, err := exec.Command(path, "--no-newline", "--type", textMime).Output()
		if err == nil {
			return string(out), nil
		}
		return "", nil
	}
	if path, err := exec.LookPath("xclip"); err == nil {
		if targets, err := exec.Command(path, "-selection", "clipboard", "-t", "TARGETS", "-o").Output(); err == nil {
			textMime := matchPreferredMime(string(targets), preferredTextMimes)
			if textMime == "" {
				// Clipboard holds non-text data (e.g. an image); do not dump raw binary as text.
				return "", nil
			}
			out, err := exec.Command(path, "-selection", "clipboard", "-t", textMime, "-o").Output()
			if err == nil {
				return string(out), nil
			}
			return "", nil
		}
		out, err := exec.Command(path, "-o", "-selection", "clipboard").Output()
		if err == nil {
			return string(out), nil
		}
	}
	if path, err := exec.LookPath("xsel"); err == nil {
		out, err := exec.Command(path, "--clipboard", "--output").Output()
		if err == nil {
			return string(out), nil
		}
	}
	return "", errors.New("no clipboard tool found (install wl-clipboard, xclip, or xsel)")
}

func (s *systemProvider) Write(text string) error {
	if path, err := exec.LookPath("wl-copy"); err == nil && waylandUsable() {
		cmd := exec.Command(path)
		cmd.Stdin = bytes.NewBufferString(text)
		return cmd.Run()
	}
	if path, err := exec.LookPath("xclip"); err == nil {
		cmd := exec.Command(path, "-i", "-selection", "clipboard")
		cmd.Stdin = bytes.NewBufferString(text)
		return cmd.Run()
	}
	if path, err := exec.LookPath("xsel"); err == nil {
		cmd := exec.Command(path, "--clipboard", "--input")
		cmd.Stdin = bytes.NewBufferString(text)
		return cmd.Run()
	}
	return errors.New("no clipboard tool found (install wl-clipboard, xclip, or xsel)")
}

func (s *systemProvider) ReadImage() ([]byte, string, error) {
	if path, err := exec.LookPath("wl-paste"); err == nil && waylandUsable() {
		typesOut, err := wlPasteTypes(path)
		if err == nil {
			imgMime := matchPreferredMime(typesOut, preferredImageMimes)
			if imgMime != "" {
				out, err := exec.Command(path, "--type", imgMime).Output()
				if err == nil && len(out) > 0 {
					return out, imgMime, nil
				}
			}
		}
		return nil, "", errors.New("no image in clipboard")
	}
	if path, err := exec.LookPath("xclip"); err == nil {
		available := preferredImageMimes
		if targets, err := exec.Command(path, "-selection", "clipboard", "-t", "TARGETS", "-o").Output(); err == nil {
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
			out, err := exec.Command(path, "-selection", "clipboard", "-t", mime, "-o").Output()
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
		cmd := exec.Command(path, "--type", normMime)
		cmd.Stdin = bytes.NewReader(normData)
		return cmd.Run()
	}
	if path, err := exec.LookPath("xclip"); err == nil {
		cmd := exec.Command(path, "-selection", "clipboard", "-t", normMime, "-i")
		cmd.Stdin = bytes.NewReader(normData)
		return cmd.Run()
	}
	return errors.New("no image clipboard tool found (install wl-clipboard or xclip)")
}
