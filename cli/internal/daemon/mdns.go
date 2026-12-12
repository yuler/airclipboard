package daemon

import (
	"context"
	"fmt"
	"log"
	"net"
	"os"
	"sort"
	"strings"
	"time"

	"github.com/libp2p/zeroconf/v2"
	"github.com/yuler/airclipboard/cli/internal/crypto"
)

const (
	mdnsServiceType     = "_airclipboard._tcp"
	mdnsDomain          = "local."
	mdnsRefreshInterval = 15 * time.Second
	mdnsDisableEnv      = "AIRCLIPBOARD_DISABLE_MDNS"
)

type mdnsRegistration struct {
	Instance string
	Service  string
	Domain   string
	Port     int
	Host     string
	IPs      []string
	TXT      []string
	Ifaces   []net.Interface
}

type mdnsHandle interface {
	Shutdown()
}

type mdnsAdvertiser interface {
	Register(reg mdnsRegistration) (mdnsHandle, error)
}

type zeroconfAdvertiser struct{}

func (zeroconfAdvertiser) Register(reg mdnsRegistration) (mdnsHandle, error) {
	return zeroconf.RegisterProxy(
		reg.Instance,
		reg.Service,
		reg.Domain,
		reg.Port,
		reg.Host,
		reg.IPs,
		reg.TXT,
		reg.Ifaces,
	)
}

func mdnsDisabled() bool {
	v := strings.TrimSpace(os.Getenv(mdnsDisableEnv))
	return v == "1" || strings.EqualFold(v, "true")
}

func mdnsInstanceName(deviceName, senderID string) string {
	base := sanitizeDNSLabel(deviceName)
	if base == "" {
		base = "airclipboard"
	}
	suffix := senderID
	if len(suffix) > 6 {
		suffix = suffix[:6]
	}
	if suffix == "" {
		return truncateUTF8(base, 63)
	}
	maxBase := 63 - 1 - len(suffix)
	return truncateUTF8(base, maxBase) + "-" + suffix
}

func sanitizeDNSLabel(s string) string {
	s = strings.TrimSpace(s)
	var b strings.Builder
	for _, r := range s {
		if r < 0x20 || r == 0x7f {
			continue
		}
		b.WriteRune(r)
	}
	return strings.TrimSpace(b.String())
}

func truncateUTF8(s string, maxBytes int) string {
	if len(s) <= maxBytes {
		return s
	}
	var b strings.Builder
	for _, r := range s {
		if b.Len()+len(string(r)) > maxBytes {
			break
		}
		b.WriteRune(r)
	}
	return b.String()
}

func mdnsHostName() string {
	h, err := os.Hostname()
	if err != nil {
		return "airclipboard"
	}
	h = strings.TrimSuffix(strings.TrimSpace(h), ".")
	h = strings.TrimSuffix(h, ".local")
	if h == "" {
		return "airclipboard"
	}
	return h
}

// resolveMDNSNetwork determines the interfaces and IPs to advertise for a
// bound Direct Endpoint TCP address. It returns skip=true for loopback binds
// where LAN peers cannot connect.
func resolveMDNSNetwork(boundAddr net.Addr) (ifaces []net.Interface, ips []string, skip bool) {
	tcpAddr, ok := boundAddr.(*net.TCPAddr)
	if !ok || tcpAddr == nil || tcpAddr.Port <= 0 {
		return nil, nil, true
	}
	bindIP := tcpAddr.IP
	if bindIP != nil && bindIP.IsLoopback() {
		return nil, nil, true
	}

	allIfaces, err := net.Interfaces()
	if err != nil {
		return nil, nil, false
	}

	// Specific non-loopback IP bind: advertise only that IP on its interface.
	if bindIP != nil && !bindIP.IsUnspecified() {
		for _, iface := range allIfaces {
			if !isMulticastIface(iface) {
				continue
			}
			addrs, err := iface.Addrs()
			if err != nil {
				continue
			}
			for _, a := range addrs {
				ip := extractIP(a)
				if ip != nil && ip.Equal(bindIP) {
					return []net.Interface{iface}, []string{bindIP.String()}, false
				}
			}
		}
		return nil, nil, false
	}

	// Wildcard bind (:port, 0.0.0.0:port, [::]:port).
	ipv4Only := bindIP != nil && bindIP.To4() != nil
	seen := make(map[string]struct{})
	for _, iface := range allIfaces {
		if !isMulticastIface(iface) {
			continue
		}
		addrs, err := iface.Addrs()
		if err != nil {
			continue
		}
		var ifaceHasIP bool
		for _, a := range addrs {
			ip := extractIP(a)
			if ip == nil || ip.IsLoopback() || ip.IsUnspecified() || ip.IsMulticast() || ip.IsLinkLocalUnicast() {
				continue
			}
			if ipv4Only && ip.To4() == nil {
				continue
			}
			s := ip.String()
			if _, ok := seen[s]; !ok {
				seen[s] = struct{}{}
				ips = append(ips, s)
			}
			ifaceHasIP = true
		}
		if ifaceHasIP {
			ifaces = append(ifaces, iface)
		}
	}
	sort.Strings(ips)
	return ifaces, ips, false
}

func isMulticastIface(iface net.Interface) bool {
	if iface.Flags&net.FlagUp == 0 {
		return false
	}
	if iface.Flags&net.FlagLoopback != 0 {
		return false
	}
	if iface.Flags&net.FlagMulticast == 0 {
		return false
	}
	return true
}

func extractIP(addr net.Addr) net.IP {
	switch v := addr.(type) {
	case *net.IPNet:
		return v.IP
	case *net.IPAddr:
		return v.IP
	default:
		return nil
	}
}

func mdnsIPSnapshot(ips []string) string {
	return strings.Join(ips, ",")
}

// runMDNSLoop advertises the Direct Endpoint over mDNS until ctx is cancelled.
// It periodically checks for interface IP changes and re-registers when needed.
// Registration failures are logged and treated as non-fatal.
func (d *Daemon) runMDNSLoop(ctx context.Context, boundAddr net.Addr, deviceName, senderID string) {
	if mdnsDisabled() {
		return
	}
	tcpAddr, ok := boundAddr.(*net.TCPAddr)
	if !ok || tcpAddr == nil || tcpAddr.Port <= 0 {
		return
	}

	adv := d.mdnsAdv
	if adv == nil {
		adv = zeroconfAdvertiser{}
	}
	resolve := d.mdnsNetResolver
	if resolve == nil {
		resolve = resolveMDNSNetwork
	}
	interval := d.mdnsRefresh
	if interval <= 0 {
		interval = mdnsRefreshInterval
	}

	instance := mdnsInstanceName(deviceName, senderID)
	host := mdnsHostName()
	txt := []string{
		fmt.Sprintf("v=%d", crypto.ProtocolVersion),
		"sender_id=" + senderID,
	}

	var (
		handle       mdnsHandle
		lastSnapshot string
	)
	shutdownHandle := func() {
		if handle != nil {
			handle.Shutdown()
			handle = nil
		}
	}
	defer shutdownHandle()

	reconcile := func() (shouldStop bool) {
		ifaces, ips, skip := resolve(boundAddr)
		if skip {
			shutdownHandle()
			return true
		}
		snap := mdnsIPSnapshot(ips)
		if snap == lastSnapshot && (handle != nil || len(ips) == 0) {
			return false
		}
		shutdownHandle()
		lastSnapshot = ""
		if len(ips) == 0 {
			return false
		}
		h, err := adv.Register(mdnsRegistration{
			Instance: instance,
			Service:  mdnsServiceType,
			Domain:   mdnsDomain,
			Port:     tcpAddr.Port,
			Host:     host,
			IPs:      ips,
			TXT:      txt,
			Ifaces:   ifaces,
		})
		if err != nil {
			log.Printf("[mdns] advertise failed (non-fatal): %v", err)
			return false
		}
		handle = h
		lastSnapshot = snap
		return false
	}

	if reconcile() {
		return
	}

	ticker := time.NewTicker(interval)
	defer ticker.Stop()
	for {
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
			if reconcile() {
				return
			}
		}
	}
}
