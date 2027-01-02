package clipboard

import (
	"bytes"
	"encoding/binary"
	"image"
	_ "image/gif"
	_ "image/jpeg"
	"image/png"
)

var pngMagic = []byte{0x89, 'P', 'N', 'G', 0x0d, 0x0a, 0x1a, 0x0a}

// ParseEXIFOrientation extracts the JPEG EXIF Orientation tag (1–8).
// Returns 1 if the data is not a JPEG or has no valid Orientation tag.
func ParseEXIFOrientation(data []byte) int {
	if len(data) < 4 || data[0] != 0xFF || data[1] != 0xD8 {
		return 1
	}
	i := 2
	for i+4 <= len(data) {
		if data[i] != 0xFF {
			return 1
		}
		// Skip fill bytes (0xFF)
		for i < len(data) && data[i] == 0xFF {
			i++
		}
		if i >= len(data) {
			return 1
		}
		marker := data[i]
		i++
		if marker == 0xDA || marker == 0xD9 { // SOS or EOI
			return 1
		}
		if marker == 0x01 || (marker >= 0xD0 && marker <= 0xD7) {
			continue
		}
		if i+2 > len(data) {
			return 1
		}
		segLen := int(binary.BigEndian.Uint16(data[i : i+2]))
		if segLen < 2 || i+segLen > len(data) {
			return 1
		}
		if marker == 0xE1 && segLen >= 8 { // APP1
			seg := data[i+2 : i+segLen]
			if bytes.HasPrefix(seg, []byte("Exif\x00\x00")) {
				return parseTIFFOrientation(seg[6:])
			}
		}
		i += segLen
	}
	return 1
}

func parseTIFFOrientation(tiff []byte) int {
	if len(tiff) < 8 {
		return 1
	}
	var bo binary.ByteOrder
	switch {
	case tiff[0] == 'I' && tiff[1] == 'I':
		bo = binary.LittleEndian
	case tiff[0] == 'M' && tiff[1] == 'M':
		bo = binary.BigEndian
	default:
		return 1
	}
	if bo.Uint16(tiff[2:4]) != 0x002A {
		return 1
	}
	ifdOffset := int(bo.Uint32(tiff[4:8]))
	if ifdOffset < 8 || ifdOffset+2 > len(tiff) {
		return 1
	}
	entryCount := int(bo.Uint16(tiff[ifdOffset : ifdOffset+2]))
	for e := 0; e < entryCount; e++ {
		off := ifdOffset + 2 + e*12
		if off+12 > len(tiff) {
			return 1
		}
		tag := bo.Uint16(tiff[off : off+2])
		if tag != 0x0112 {
			continue
		}
		typ := bo.Uint16(tiff[off+2 : off+4])
		if typ != 3 { // SHORT
			return 1
		}
		val := int(bo.Uint16(tiff[off+8 : off+10]))
		if val >= 1 && val <= 8 {
			return val
		}
		return 1
	}
	return 1
}

// ApplyEXIFOrientation rotates/flips img according to EXIF Orientation (1–8)
// so the returned image has upright pixels and normalized bounds.
func ApplyEXIFOrientation(img image.Image, orientation int) image.Image {
	if orientation <= 1 || orientation > 8 {
		return img
	}
	b := img.Bounds()
	w, h := b.Dx(), b.Dy()
	var dst *image.NRGBA
	if orientation >= 5 {
		dst = image.NewNRGBA(image.Rect(0, 0, h, w))
	} else {
		dst = image.NewNRGBA(image.Rect(0, 0, w, h))
	}
	for y := 0; y < h; y++ {
		for x := 0; x < w; x++ {
			c := img.At(b.Min.X+x, b.Min.Y+y)
			switch orientation {
			case 2: // Flip horizontal
				dst.Set(w-1-x, y, c)
			case 3: // Rotate 180
				dst.Set(w-1-x, h-1-y, c)
			case 4: // Flip vertical
				dst.Set(x, h-1-y, c)
			case 5: // Transpose
				dst.Set(y, x, c)
			case 6: // Rotate 90 CW
				dst.Set(h-1-y, x, c)
			case 7: // Transverse
				dst.Set(h-1-y, w-1-x, c)
			case 8: // Rotate 90 CCW (270 CW)
				dst.Set(y, w-1-x, c)
			}
		}
	}
	return dst
}

const (
	MaxImageDimension = 16384
	MaxImagePixels    = 64 * 1000 * 1000 // 64 MP decompression bomb cap
)

// ImageDimensionsSafe reports whether decoded image dimensions stay within safe
// memory limits to prevent decompression bombs.
func ImageDimensionsSafe(width, height int) bool {
	if width <= 0 || height <= 0 {
		return false
	}
	if width > MaxImageDimension || height > MaxImageDimension {
		return false
	}
	return int64(width)*int64(height) <= MaxImagePixels
}

// NormalizeImageToPNG converts non-PNG image bytes (such as JPEG or GIF) into
// upright PNG bytes (baking any JPEG EXIF Orientation 1–8 into pixels) for
// reliable clipboard paste compatibility. Already-PNG payloads or undecodable
// formats are returned unchanged.
func NormalizeImageToPNG(data []byte, mime string) ([]byte, string) {
	if len(data) == 0 {
		return data, mime
	}
	if mime == "image/png" || bytes.HasPrefix(data, pngMagic) {
		return data, "image/png"
	}
	if cfg, _, cfgErr := image.DecodeConfig(bytes.NewReader(data)); cfgErr == nil {
		if !ImageDimensionsSafe(cfg.Width, cfg.Height) {
			if mime == "" {
				mime = "image/png"
			}
			return data, mime
		}
	}
	img, _, err := image.Decode(bytes.NewReader(data))
	if err != nil {
		if mime == "" {
			mime = "image/png"
		}
		return data, mime
	}
	if orientation := ParseEXIFOrientation(data); orientation != 1 {
		img = ApplyEXIFOrientation(img, orientation)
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
