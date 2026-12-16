//go:build !linux

package daemon

func checkDirectFirewallWarning(addr string) string {
	return ""
}
