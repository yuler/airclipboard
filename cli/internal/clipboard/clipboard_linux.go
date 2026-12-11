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
