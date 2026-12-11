package clipboard

import (
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"sync"
)

var ErrConcealed = errors.New("clipboard contains concealed or transient data")

type Provider interface {
	Read() (string, error)
	Write(text string) error
}

// ChangeCounter is implemented by providers that can report a counter which
// advances whenever the clipboard changes, so a watcher can skip reads when
// nothing changed.
type ChangeCounter interface {
	ChangeCount() int64
}

func HashText(text string) string {
	sum := sha256.Sum256([]byte(text))
	return hex.EncodeToString(sum[:])
}

// MemoryProvider is an in-memory clipboard for tests and headless environments.
type MemoryProvider struct {
	mu   sync.RWMutex
	text string
}

func NewMemoryProvider(initial string) *MemoryProvider {
	return &MemoryProvider{text: initial}
}

func (m *MemoryProvider) Read() (string, error) {
	m.mu.RLock()
	defer m.mu.RUnlock()
	return m.text, nil
}

func (m *MemoryProvider) Write(text string) error {
	m.mu.Lock()
	defer m.mu.Unlock()
	m.text = text
	return nil
}
