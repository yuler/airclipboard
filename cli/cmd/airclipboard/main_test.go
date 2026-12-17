package main

import (
	"errors"
	"path/filepath"
	"testing"

	"github.com/yuler/airclipboard/cli/internal/config"
)

func TestShortenHome(t *testing.T) {
	home := filepath.Join("/Users", "yule")
	tests := []struct {
		name string
		path string
		home string
		want string
	}{
		{
			name: "macOS config path under home",
			path: filepath.Join(home, "Library", "Application Support", "airclipboard", "config.json"),
			home: home,
			want: filepath.Join("~", "Library", "Application Support", "airclipboard", "config.json"),
		},
		{
			name: "exact home match",
			path: home,
			home: home,
			want: "~",
		},
		{
			name: "sibling prefix not shortened",
			path: filepath.Join("/Users", "yule2", "config.json"),
			home: home,
			want: filepath.Join("/Users", "yule2", "config.json"),
		},
		{
			name: "unrelated path unchanged",
			path: filepath.Join("/etc", "airclipboard", "config.json"),
			home: home,
			want: filepath.Join("/etc", "airclipboard", "config.json"),
		},
		{
			name: "empty home unchanged",
			path: filepath.Join(home, "config.json"),
			home: "",
			want: filepath.Join(home, "config.json"),
		},
	}

	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			if got := shortenHome(tc.path, tc.home); got != tc.want {
				t.Fatalf("shortenHome(%q, %q) = %q, want %q", tc.path, tc.home, got, tc.want)
			}
		})
	}
}

func TestPathFlagUsage(t *testing.T) {
	home := filepath.Join("/Users", "yule")
	homeFn := func() (string, error) { return home, nil }

	t.Run("default under home", func(t *testing.T) {
		got := pathFlagUsage(
			"config file path",
			"AIRCLIPBOARD_CONFIG",
			func() (string, error) {
				return filepath.Join(home, "Library", "Application Support", "airclipboard", "config.json"), nil
			},
			homeFn,
		)
		want := "config file path (default " + filepath.Join("~", "Library", "Application Support", "airclipboard", "config.json") + "; env AIRCLIPBOARD_CONFIG)"
		if got != want {
			t.Fatalf("got %q, want %q", got, want)
		}
	})

	t.Run("defaultFn error falls back cleanly", func(t *testing.T) {
		got := pathFlagUsage(
			"config file path",
			"AIRCLIPBOARD_CONFIG",
			func() (string, error) { return "", errors.New("no home") },
			homeFn,
		)
		want := "config file path (env AIRCLIPBOARD_CONFIG)"
		if got != want {
			t.Fatalf("got %q, want %q", got, want)
		}
	})

	t.Run("homeFn error keeps full path", func(t *testing.T) {
		full := filepath.Join("/var", "lib", "airclipboard", "daemon.sock")
		got := pathFlagUsage(
			"daemon unix socket path",
			"AIRCLIPBOARD_SOCKET",
			func() (string, error) { return full, nil },
			func() (string, error) { return "", errors.New("no home") },
		)
		want := "daemon unix socket path (default " + full + "; env AIRCLIPBOARD_SOCKET)"
		if got != want {
			t.Fatalf("got %q, want %q", got, want)
		}
	})

	t.Run("respects AIRCLIPBOARD_CONFIG override", func(t *testing.T) {
		override := filepath.Join("/tmp", "custom-airclipboard.json")
		t.Setenv("AIRCLIPBOARD_CONFIG", override)
		got := pathFlagUsage("config file path", "AIRCLIPBOARD_CONFIG", config.DefaultConfigPath, homeFn)
		want := "config file path (default " + override + "; env AIRCLIPBOARD_CONFIG)"
		if got != want {
			t.Fatalf("got %q, want %q", got, want)
		}
	})
}

func TestFormatVersion(t *testing.T) {
	tests := []struct {
		version string
		channel string
		exe     string
		want    string
	}{
		{"0.1.0", "cli", "/home/yule/.local/bin/airclipboard", "0.1.0 (cli, standalone)"},
		{"0.0.9", "desktop", "/Applications/AirClipboard.app/Contents/Helpers/airclipboard", "0.0.9 (desktop, bundled)"},
		{"0.0.9", "desktop", "/usr/local/bin/airclipboard", "0.0.9 (desktop, standalone)"},
		{"dev", "dev", "/usr/local/bin/airclipboard", "dev (standalone)"},
		{"dev", "dev", "/Applications/AirClipboard.app/Contents/Helpers/airclipboard", "dev (bundled)"},
	}
	for _, tc := range tests {
		if got := formatVersion(tc.version, tc.channel, tc.exe); got != tc.want {
			t.Errorf("formatVersion(%q, %q, %q) = %q, want %q", tc.version, tc.channel, tc.exe, got, tc.want)
		}
	}
}
