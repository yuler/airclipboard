//go:build !unix

package daemon

import "os"

func acquireSocketLock(socketPath string) (*os.File, error) {
	return nil, nil
}

func releaseSocketLock(f *os.File) {}
