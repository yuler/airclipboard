//go:build darwin

package clipboard

import (
	"bytes"
	"os/exec"
)

type systemProvider struct{}

func NewSystemProvider() Provider {
	return &systemProvider{}
}

func (s *systemProvider) Read() (string, error) {
	out, err := exec.Command("pbpaste").Output()
	if err != nil {
		return "", err
	}
	return string(out), nil
}

func (s *systemProvider) Write(text string) error {
	cmd := exec.Command("pbcopy")
	cmd.Stdin = bytes.NewBufferString(text)
	return cmd.Run()
}
