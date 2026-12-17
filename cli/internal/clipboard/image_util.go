package clipboard

import (
	"bytes"
	"image"
	_ "image/gif"
	_ "image/jpeg"
	"image/png"
)

var pngMagic = []byte{0x89, 'P', 'N', 'G', 0x0d, 0x0a, 0x1a, 0x0a}

// NormalizeImageToPNG converts non-PNG image bytes (such as JPEG or GIF) into
// PNG bytes for broad Wayland/X11 clipboard paste compatibility. Already-PNG
// payloads or undecodable formats are returned unchanged.
func NormalizeImageToPNG(data []byte, mime string) ([]byte, string) {
	if len(data) == 0 {
		return data, mime
	}
	if mime == "image/png" || bytes.HasPrefix(data, pngMagic) {
		return data, "image/png"
	}
	img, _, err := image.Decode(bytes.NewReader(data))
	if err != nil {
		if mime == "" {
			mime = "image/png"
		}
		return data, mime
	}
	var buf bytes.Buffer
	if err := png.Encode(&buf, img); err != nil {
		if mime == "" {
			mime = "image/png"
		}
		return data, mime
	}
	return buf.Bytes(), "image/png"
}
