package daemon

import "github.com/yuler/airclipboard/cli/internal/clipboard"

// newChangeGate returns a func that reports whether the clipboard may have
// changed since its last call. Providers without a change counter always
// report true, so the watcher falls back to reading every tick.
//
// Read errors such as clipboard.ErrConcealed are left to the watcher; with
// the gate in place it sees each concealed copy once, not once per tick.
func newChangeGate(p clipboard.Provider) func() bool {
	cc, ok := p.(clipboard.ChangeCounter)
	if !ok {
		return func() bool { return true }
	}
	last := cc.ChangeCount()
	return func() bool {
		n := cc.ChangeCount()
		if n == last {
			return false
		}
		last = n
		return true
	}
}
