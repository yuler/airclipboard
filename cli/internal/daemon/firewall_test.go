//go:build linux

package daemon

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestCheckUFWFiles(t *testing.T) {
	dir := t.TempDir()
	conf := filepath.Join(dir, "ufw.conf")
	rules := filepath.Join(dir, "user.rules")

	// Disabled UFW -> no warning
	if err := os.WriteFile(conf, []byte("ENABLED=no\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(rules, []byte(""), 0o644); err != nil {
		t.Fatal(err)
	}
	if got := checkUFWFiles(conf, rules, "", 47890); got != "" {
		t.Fatalf("expected no warning when UFW disabled, got %q", got)
	}

	// Enabled UFW, missing port -> warning
	if err := os.WriteFile(conf, []byte("ENABLED=yes\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(rules, []byte("-A ufw-user-input -p udp --dport 47890 -j ACCEPT\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	if got := checkUFWFiles(conf, rules, "", 47890); !strings.Contains(got, "sudo ufw allow 47890/tcp") {
		t.Fatalf("expected UFW warning for UDP-only rule, got %q", got)
	}

	// Enabled UFW, exact TCP port allowed -> no warning
	if err := os.WriteFile(rules, []byte("-A ufw-user-input -p tcp --dport 47890 -j ACCEPT\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	if got := checkUFWFiles(conf, rules, "", 47890); got != "" {
		t.Fatalf("expected no warning when TCP port allowed, got %q", got)
	}

	// Enabled UFW, port range allowed -> no warning
	if err := os.WriteFile(rules, []byte("-A ufw-user-input -p tcp -m multiport --dports 47880:47900 -j ACCEPT\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	if got := checkUFWFiles(conf, rules, "", 47890); got != "" {
		t.Fatalf("expected no warning when port in range, got %q", got)
	}
}

func TestParseListenPort(t *testing.T) {
	cases := map[string]int{
		":47890":        47890,
		"0.0.0.0:47890": 47890,
		"[::]:47890":    47890,
		"47890":         47890,
		"":              0,
	}
	for in, want := range cases {
		if got := parseListenPort(in); got != want {
			t.Errorf("parseListenPort(%q) = %d, want %d", in, got, want)
		}
	}
}
