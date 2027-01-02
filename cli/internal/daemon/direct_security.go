package daemon

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"fmt"
	"net"
	"net/http"
	"net/netip"
	"net/url"
	"os"
	"strings"
	"time"

	"github.com/yuler/airclipboard/cli/internal/crypto"
)

const (
	maxSeenIDs               = 2048
	maxPeers                 = 128
	maxBlobUploadConcurrency = 4
)

var (
	tailscaleCGNAT = netip.MustParsePrefix("100.64.0.0/10")
	ipv4LinkLocal  = netip.MustParsePrefix("169.254.0.0/16")
	ipv6LinkLocal  = netip.MustParsePrefix("fe80::/10")
	ipv6ULA        = netip.MustParsePrefix("fc00::/7")
)

func envelopeDigest(env crypto.WireEnvelope) string {
	sum := sha256.Sum256([]byte(env.Nonce + ":" + env.Ciphertext))
	return hex.EncodeToString(sum[:])
}

func noRedirectPolicy(*http.Request, []*http.Request) error {
	return http.ErrUseLastResponse
}

func isAllowedDirectIP(addr netip.Addr, allowLoopback bool) bool {
	addr = addr.Unmap()
	if !addr.IsValid() || addr.IsUnspecified() || addr.IsMulticast() {
		return false
	}
	if addr.IsLoopback() {
		return allowLoopback
	}
	if ipv4LinkLocal.Contains(addr) || ipv6LinkLocal.Contains(addr) {
		return false
	}
	if addr.IsPrivate() {
		return true
	}
	if addr.Is4() && tailscaleCGNAT.Contains(addr) {
		return true
	}
	if addr.Is6() && ipv6ULA.Contains(addr) {
		return true
	}
	return false
}

// validateDirectBlobURL verifies that a remote peer-supplied direct_url points
// only to a private LAN or Tailscale endpoint (no userinfo, path, query, fragment,
// loopback, link-local, or public IP/host).
func validateDirectBlobURL(raw string, allowLoopback bool) (string, error) {
	trimmed := strings.TrimRight(strings.TrimSpace(raw), "/")
	if trimmed == "" {
		return "", errors.New("empty direct URL")
	}
	u, err := url.Parse(trimmed)
	if err != nil {
		return "", err
	}
	if u.Scheme != "http" && u.Scheme != "https" {
		return "", fmt.Errorf("disallowed direct URL scheme %q", u.Scheme)
	}
	if u.User != nil {
		return "", errors.New("direct URL must not include userinfo")
	}
	if u.RawQuery != "" || u.Fragment != "" {
		return "", errors.New("direct URL must not include query or fragment")
	}
	if u.Path != "" && u.Path != "/" {
		return "", errors.New("direct URL must not include a path")
	}
	host := u.Hostname()
	if host == "" {
		return "", errors.New("direct URL missing host")
	}
	if addr, err := netip.ParseAddr(host); err == nil {
		if !isAllowedDirectIP(addr, allowLoopback) {
			return "", fmt.Errorf("disallowed direct IP %s", host)
		}
		return u.Scheme + "://" + u.Host, nil
	}
	lower := strings.ToLower(strings.TrimSuffix(host, "."))
	if lower == "localhost" {
		if !allowLoopback {
			return "", errors.New("loopback direct URL disallowed")
		}
		return u.Scheme + "://" + u.Host, nil
	}
	if strings.HasSuffix(lower, ".local") || strings.HasSuffix(lower, ".ts.net") {
		return u.Scheme + "://" + u.Host, nil
	}
	return "", fmt.Errorf("disallowed direct hostname %q", host)
}

// validateConfiguredDirectURL performs structural validation on locally configured
// DirectEndpoints (still rejecting non-HTTP schemes, userinfo, paths, and queries).
func validateConfiguredDirectURL(raw string) (string, error) {
	trimmed := strings.TrimRight(strings.TrimSpace(raw), "/")
	if trimmed == "" {
		return "", errors.New("empty direct URL")
	}
	u, err := url.Parse(trimmed)
	if err != nil {
		return "", err
	}
	if u.Scheme != "http" && u.Scheme != "https" {
		return "", fmt.Errorf("disallowed direct URL scheme %q", u.Scheme)
	}
	if u.User != nil || u.RawQuery != "" || u.Fragment != "" || (u.Path != "" && u.Path != "/") || u.Hostname() == "" {
		return "", errors.New("invalid configured direct URL")
	}
	return u.Scheme + "://" + u.Host, nil
}

// safeBlobDialContext resolves hostnames and enforces isAllowedDirectIP on the
// resolved address right before dialing to prevent DNS rebinding SSRF.
func safeBlobDialContext(allowLoopback bool) func(ctx context.Context, network, addr string) (net.Conn, error) {
	dialer := &net.Dialer{Timeout: 5 * time.Second, KeepAlive: 30 * time.Second}
	return func(ctx context.Context, network, addr string) (net.Conn, error) {
		host, port, err := net.SplitHostPort(addr)
		if err != nil {
			return nil, err
		}
		if ip, parseErr := netip.ParseAddr(host); parseErr == nil {
			if !isAllowedDirectIP(ip, allowLoopback) {
				return nil, fmt.Errorf("refusing to dial disallowed IP %s", host)
			}
			return dialer.DialContext(ctx, network, net.JoinHostPort(ip.Unmap().String(), port))
		}
		ips, err := net.DefaultResolver.LookupIPAddr(ctx, host)
		if err != nil {
			return nil, err
		}
		var firstErr error
		for _, ipAddr := range ips {
			parsed, ok := netip.AddrFromSlice(ipAddr.IP)
			if !ok || !isAllowedDirectIP(parsed, allowLoopback) {
				continue
			}
			conn, dialErr := dialer.DialContext(ctx, network, net.JoinHostPort(parsed.Unmap().String(), port))
			if dialErr == nil {
				return conn, nil
			}
			firstErr = dialErr
		}
		if firstErr != nil {
			return nil, firstErr
		}
		return nil, fmt.Errorf("resolved addresses for %q are not allowed for LAN blob download", host)
	}
}

// lazyTempFile defers creating a temp file on disk until the first authenticated
// plaintext chunk is written, preventing unauthenticated blob upload inode/disk DoS.
type lazyTempFile struct {
	dir     string
	pattern string
	file    *os.File
	path    string
}

func (l *lazyTempFile) Write(p []byte) (int, error) {
	if l.file == nil {
		if err := os.MkdirAll(l.dir, 0o700); err != nil {
			return 0, err
		}
		f, err := os.CreateTemp(l.dir, l.pattern)
		if err != nil {
			return 0, err
		}
		l.file = f
		l.path = f.Name()
	}
	return l.file.Write(p)
}

func (l *lazyTempFile) Close() error {
	if l.file == nil {
		return nil
	}
	err := l.file.Close()
	l.file = nil
	return err
}

func (l *lazyTempFile) Remove() {
	_ = l.Close()
	if l.path != "" {
		_ = os.Remove(l.path)
		l.path = ""
	}
}
