package config

import (
	"fmt"
	"net"
	"strconv"
	"strings"
)

const (
	DefaultDirectPort = 47890
	DefaultRelayPort  = 47891
	DefaultListenAddr = ":47890"
)

// LocalLANIPs returns active non-loopback IPv4 addresses on this machine,
// ordered with private LAN (RFC1918) first, then Tailscale CGNAT (100.64.0.0/10).
// Container bridges, virtual/veth adapters, carrier-down interfaces, and
// non-LAN proxy TUN interfaces (e.g. Mihomo/Clash) are filtered out.
func LocalLANIPs() []string {
	ifaces, err := net.Interfaces()
	if err != nil {
		return nil
	}
	var privateIPs, tailscaleIPs []string
	seen := make(map[string]struct{})
	for _, iface := range ifaces {
		if iface.Flags&net.FlagUp == 0 || iface.Flags&net.FlagLoopback != 0 {
			continue
		}
		if isIgnoredInterfaceName(iface.Name) {
			continue
		}
		isRunning := iface.Flags&net.FlagRunning != 0
		addrs, err := iface.Addrs()
		if err != nil {
			continue
		}
		for _, a := range addrs {
			var ip net.IP
			switch v := a.(type) {
			case *net.IPNet:
				ip = v.IP
			case *net.IPAddr:
				ip = v.IP
			}
			if ip == nil {
				continue
			}
			ip4 := ip.To4()
			if ip4 == nil || ip4.IsLoopback() || ip4.IsUnspecified() || ip4.IsLinkLocalUnicast() || ip4.IsMulticast() {
				continue
			}
			s := ip4.String()
			if _, ok := seen[s]; ok {
				continue
			}
			switch {
			case isTailscaleCGNAT(ip4):
				seen[s] = struct{}{}
				tailscaleIPs = append(tailscaleIPs, s)
			case isRFC1918(ip4) && isRunning:
				seen[s] = struct{}{}
				privateIPs = append(privateIPs, s)
			}
		}
	}
	out := make([]string, 0, len(privateIPs)+len(tailscaleIPs))
	out = append(out, privateIPs...)
	out = append(out, tailscaleIPs...)
	return out
}

func isIgnoredInterfaceName(name string) bool {
	lower := strings.ToLower(strings.TrimSpace(name))
	if lower == "" {
		return false
	}
	ignoredPrefixes := []string{
		"docker",
		"br-",
		"veth",
		"virbr",
		"cni",
		"podman",
		"flannel",
		"kube",
		"vmnet",
		"vboxnet",
		"lxcbr",
		"lxdbr",
		"incusbr",
		"cali",
		"weave",
		"cilium",
		"mihomo",
		"clash",
		"sing-box",
		"meta",
	}
	for _, p := range ignoredPrefixes {
		if strings.HasPrefix(lower, p) {
			return true
		}
	}
	return false
}

// PrimaryLANIP returns the preferred local LAN IPv4 address, or "" if none found.
func PrimaryLANIP() string {
	ips := LocalLANIPs()
	if len(ips) == 0 {
		return ""
	}
	return ips[0]
}

// DefaultRelayURL returns the default Relay base URL using the machine's current
// LAN IP and DefaultRelayPort (falling back to 127.0.0.1 only if no LAN IP exists).
func DefaultRelayURL() string {
	ip := PrimaryLANIP()
	if ip == "" {
		ip = "127.0.0.1"
	}
	return fmt.Sprintf("http://%s:%d", ip, DefaultRelayPort)
}

// DirectEndpointsForAddr returns HTTP Direct Endpoint URLs reachable on LAN/Tailscale
// for the given listen or bound TCP address (e.g. ":47890", "[::]:47890", "192.168.1.5:47890").
func DirectEndpointsForAddr(addr string) []string {
	host, portStr, err := net.SplitHostPort(strings.TrimSpace(addr))
	if err != nil {
		return nil
	}
	port, err := strconv.Atoi(portStr)
	if err != nil || port <= 0 {
		return nil
	}
	if host != "" && host != "0.0.0.0" && host != "::" {
		ip := net.ParseIP(host)
		if ip != nil && ip.IsLoopback() {
			return nil
		}
		return []string{fmt.Sprintf("http://%s:%d", host, port)}
	}
	ips := LocalLANIPs()
	out := make([]string, 0, len(ips))
	for _, ip := range ips {
		out = append(out, fmt.Sprintf("http://%s:%d", ip, port))
	}
	return out
}

func isRFC1918(ip net.IP) bool {
	return ip[0] == 10 ||
		(ip[0] == 172 && ip[1] >= 16 && ip[1] <= 31) ||
		(ip[0] == 192 && ip[1] == 168)
}

func isTailscaleCGNAT(ip net.IP) bool {
	return ip[0] == 100 && ip[1] >= 64 && ip[1] <= 127
}
