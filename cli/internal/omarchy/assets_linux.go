//go:build linux

package omarchy

import (
	"embed"
	"io/fs"
)

// Supported reports whether the current binary bundles Omarchy plugin assets.
const Supported = true

//go:embed all:assets/plugin
var embeddedPluginFS embed.FS

//go:embed assets/airclipboard.png
var embeddedIconPNG []byte

// PluginFS returns the embedded Omarchy Shell plugin directory tree.
func PluginFS() (fs.FS, error) {
	return fs.Sub(embeddedPluginFS, "assets/plugin")
}

// AppIconPNG returns the embedded 256x256 AirClipboard app icon PNG.
func AppIconPNG() []byte {
	return embeddedIconPNG
}
