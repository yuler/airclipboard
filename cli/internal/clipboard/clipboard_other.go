//go:build !darwin && !linux

package clipboard

import "errors"

type systemProvider struct{}

func NewSystemProvider() Provider {
	return &systemProvider{}
}

func (s *systemProvider) Read() (string, error) {
	return "", errors.New("system clipboard not yet supported on this platform")
}

func (s *systemProvider) Write(string) error {
	return errors.New("system clipboard not yet supported on this platform")
}
