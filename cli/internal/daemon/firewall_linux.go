//go:build linux

package daemon

import (
	"fmt"
	"net"
	"os"
	"strconv"
	"strings"
)

const (
	defaultUFWConfPath   = "/etc/ufw/ufw.conf"
	defaultUFWRulesPath  = "/etc/ufw/user.rules"
	defaultUFWRules6Path = "/etc/ufw/user6.rules"
)

func checkDirectFirewallWarning(addr string) string {
	port := parseListenPort(addr)
	if port <= 0 {
		return ""
	}
	return checkUFWFiles(defaultUFWConfPath, defaultUFWRulesPath, defaultUFWRules6Path, port)
}

func parseListenPort(addr string) int {
	addr = strings.TrimSpace(addr)
	if addr == "" {
		return 0
	}
	if _, portStr, err := net.SplitHostPort(addr); err == nil {
		if p, err := strconv.Atoi(portStr); err == nil && p > 0 && p <= 65535 {
			return p
		}
	}
	if strings.HasPrefix(addr, ":") {
		if p, err := strconv.Atoi(strings.TrimPrefix(addr, ":")); err == nil && p > 0 && p <= 65535 {
			return p
		}
	}
	if p, err := strconv.Atoi(addr); err == nil && p > 0 && p <= 65535 {
		return p
	}
	return 0
}

func checkUFWFiles(confPath, rulesPath, rules6Path string, port int) string {
	confBytes, err := os.ReadFile(confPath)
	if err != nil {
		return ""
	}
	enabled := false
	for _, line := range strings.Split(string(confBytes), "\n") {
		trimmed := strings.TrimSpace(line)
		if trimmed == "ENABLED=yes" || trimmed == "ENABLED=\"yes\"" {
			enabled = true
			break
		}
	}
	if !enabled {
		return ""
	}

	rulesBytes, err := os.ReadFile(rulesPath)
	if err != nil {
		return ""
	}
	if ufwRulesAllowTCPPort(string(rulesBytes), port) {
		return ""
	}
	if rules6Path != "" {
		if rules6Bytes, err := os.ReadFile(rules6Path); err == nil && ufwRulesAllowTCPPort(string(rules6Bytes), port) {
			return ""
		}
	}
	return fmt.Sprintf("UFW firewall is active and TCP port %d is not allowed. Run: sudo ufw allow %d/tcp comment 'AirClipboard'", port, port)
}

func ufwRulesAllowTCPPort(content string, port int) bool {
	for _, line := range strings.Split(content, "\n") {
		fields := strings.Fields(strings.TrimSpace(line))
		if len(fields) < 4 {
			continue
		}
		if fields[0] != "-A" || !strings.HasSuffix(fields[1], "user-input") {
			continue
		}
		proto := ""
		target := ""
		portMatch := false
		for i := 2; i < len(fields); i++ {
			switch fields[i] {
			case "-p":
				if i+1 < len(fields) {
					proto = fields[i+1]
					i++
				}
			case "-j":
				if i+1 < len(fields) {
					target = fields[i+1]
					i++
				}
			case "--dport", "--dports":
				if i+1 < len(fields) {
					if portSpecMatches(fields[i+1], port) {
						portMatch = true
					}
					i++
				}
			}
		}
		if target == "ACCEPT" && portMatch && (proto == "tcp" || proto == "" || proto == "all") {
			return true
		}
	}
	return false
}

func portSpecMatches(spec string, port int) bool {
	for _, part := range strings.Split(spec, ",") {
		part = strings.TrimSpace(part)
		if part == "" {
			continue
		}
		if loStr, hiStr, ok := strings.Cut(part, ":"); ok {
			lo, err1 := strconv.Atoi(loStr)
			hi, err2 := strconv.Atoi(hiStr)
			if err1 == nil && err2 == nil && port >= lo && port <= hi {
				return true
			}
			continue
		}
		if p, err := strconv.Atoi(part); err == nil && p == port {
			return true
		}
	}
	return false
}
