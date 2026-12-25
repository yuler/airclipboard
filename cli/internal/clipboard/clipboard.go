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

// ImageProvider is an optional interface implemented by clipboard providers
// that can read and write binary image data (e.g. image/png).
type ImageProvider interface {
	ReadImage() ([]byte, string, error)
	WriteImage(data []byte, mime string) error
}

// FileURLsProvider is an optional interface implemented by clipboard providers
// that can read and write a list of local file paths (e.g. text/uri-list on Linux).
type FileURLsProvider interface {
	ReadFileURLs() ([]string, error)
	WriteFileURLs(paths []string) error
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

func HashBytes(b []byte) string {
	sum := sha256.Sum256(b)
	return hex.EncodeToString(sum[:])
}

// MemoryProvider is an in-memory clipboard for tests and headless environments.
type MemoryProvider struct {
	mu        sync.RWMutex
	text      string
	image     []byte
	imageMime string
	fileURLs  []string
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

func (m *MemoryProvider) ReadImage() ([]byte, string, error) {
	m.mu.RLock()
	defer m.mu.RUnlock()
	if len(m.image) == 0 {
		return nil, "", errors.New("no image in clipboard")
	}
	cp := make([]byte, len(m.image))
	copy(cp, m.image)
	return cp, m.imageMime, nil
}

func (m *MemoryProvider) WriteImage(data []byte, mime string) error {
	m.mu.Lock()
	defer m.mu.Unlock()
	cp := make([]byte, len(data))
	copy(cp, data)
	m.image = cp
	m.imageMime = mime
	return nil
}

func (m *MemoryProvider) ReadFileURLs() ([]string, error) {
	m.mu.RLock()
	defer m.mu.RUnlock()
	if len(m.fileURLs) == 0 {
		return nil, errors.New("no file URLs in clipboard")
	}
	cp := make([]string, len(m.fileURLs))
	copy(cp, m.fileURLs)
	return cp, nil
}

func (m *MemoryProvider) WriteFileURLs(paths []string) error {
	m.mu.Lock()
	defer m.mu.Unlock()
	cp := make([]string, len(paths))
	copy(cp, paths)
	m.fileURLs = cp
	return nil
}
