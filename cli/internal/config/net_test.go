package config

import "testing"

func TestIsIgnoredInterfaceName(t *testing.T) {
	ignored := []string{
		"docker0",
		"br-45ae1fed770b",
		"veth71e5917",
		"virbr0",
		"cni0",
		"podman0",
		"flannel.1",
		"kube-ipvs0",
		"vmnet8",
		"vboxnet0",
		"Mihomo",
		"clash0",
	}
	for _, name := range ignored {
		if !isIgnoredInterfaceName(name) {
			t.Errorf("expected %q to be ignored", name)
		}
	}

	kept := []string{"eno2", "eth0", "wlan0", "wlo1", "en0", "tailscale0", "utun4"}
	for _, name := range kept {
		if isIgnoredInterfaceName(name) {
			t.Errorf("expected %q to be kept", name)
		}
	}
}
