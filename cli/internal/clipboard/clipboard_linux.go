//go:build linux

package clipboard

import (
	"bytes"
	"errors"
	"os/exec"
)

type systemProvider struct{}

func NewSystemProvider() Provider {
	return &systemProvider{}
}

func (s *systemProvider) Read() (string, error) {
	if path, err := exec.LookPath("wl-paste"); err == nil {
		out, err := exec.Command(path, "--no-newline").Output()
		if err == nil {
			return string(out), nil
		}
	}
	if path, err := exec.LookPath("xclip"); err == nil {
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
	if path, err := exec.LookPath("wl-copy"); err == nil {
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
	if path, err := exec.LookPath("wl-paste"); err == nil {
		out, err := exec.Command(path, "--type", "image/png").Output()
		if err == nil && len(out) > 0 {
			return out, "image/png", nil
		}
	}
	if path, err := exec.LookPath("xclip"); err == nil {
		out, err := exec.Command(path, "-selection", "clipboard", "-t", "image/png", "-o").Output()
		if err == nil && len(out) > 0 {
			return out, "image/png", nil
		}
	}
	return nil, "", errors.New("no image in clipboard or no image clipboard tool found (install wl-clipboard or xclip)")
}

func (s *systemProvider) WriteImage(data []byte, mime string) error {
	if mime == "" {
		mime = "image/png"
	}
	if path, err := exec.LookPath("wl-copy"); err == nil {
		cmd := exec.Command(path, "--type", mime)
		cmd.Stdin = bytes.NewReader(data)
		return cmd.Run()
	}
	if path, err := exec.LookPath("xclip"); err == nil {
		cmd := exec.Command(path, "-selection", "clipboard", "-t", mime, "-i")
		cmd.Stdin = bytes.NewReader(data)
		return cmd.Run()
	}
	return errors.New("no image clipboard tool found (install wl-clipboard or xclip)")
}
