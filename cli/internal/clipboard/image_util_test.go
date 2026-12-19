package clipboard

import (
	"bytes"
	"encoding/binary"
	"image"
	"image/color"
	"image/jpeg"
	"image/png"
	"testing"
)

// makeJPEGWithEXIFOrientation encodes img as JPEG and injects a minimal APP1
// Exif segment with the given Orientation tag (1–8) and byte order.
func makeJPEGWithEXIFOrientation(t *testing.T, img image.Image, orientation uint16, bigEndian bool) []byte {
	t.Helper()
	var raw bytes.Buffer
	if err := jpeg.Encode(&raw, img, &jpeg.Options{Quality: 95}); err != nil {
		t.Fatal(err)
	}
	src := raw.Bytes()
	if len(src) < 2 || src[0] != 0xFF || src[1] != 0xD8 {
		t.Fatal("invalid jpeg header")
	}

	var bo binary.ByteOrder = binary.LittleEndian
	orderMark := []byte{'I', 'I'}
	if bigEndian {
		bo = binary.BigEndian
		orderMark = []byte{'M', 'M'}
	}

	// Build minimal TIFF with 1 IFD0 entry (tag 0x0112 Orientation).
	tiff := make([]byte, 8+2+12+4)
	copy(tiff[0:2], orderMark)
	bo.PutUint16(tiff[2:4], 0x002A)
	bo.PutUint32(tiff[4:8], 8) // IFD0 offset
	bo.PutUint16(tiff[8:10], 1)
	bo.PutUint16(tiff[10:12], 0x0112) // Orientation
	bo.PutUint16(tiff[12:14], 3)      // SHORT
	bo.PutUint32(tiff[14:18], 1)      // count
	bo.PutUint16(tiff[18:20], orientation)
	// next IFD offset = 0

	app1Payload := append([]byte("Exif\x00\x00"), tiff...)
	segLen := uint16(len(app1Payload) + 2)

	var out bytes.Buffer
	out.Write([]byte{0xFF, 0xD8})
	out.Write([]byte{0xFF, 0xE1})
	_ = binary.Write(&out, binary.BigEndian, segLen)
	out.Write(app1Payload)
	out.Write(src[2:])
	return out.Bytes()
}

func TestParseEXIFOrientationAllValues(t *testing.T) {
	img := image.NewRGBA(image.Rect(0, 0, 4, 2))
	for _, bigEndian := range []bool{false, true} {
		for orient := 1; orient <= 8; orient++ {
			data := makeJPEGWithEXIFOrientation(t, img, uint16(orient), bigEndian)
			got := ParseEXIFOrientation(data)
			if got != orient {
				t.Fatalf("bigEndian=%v orient=%d: got %d", bigEndian, orient, got)
			}
		}
	}
	if got := ParseEXIFOrientation(pngMagic); got != 1 {
		t.Fatalf("expected 1 for PNG, got %d", got)
	}
}

func TestApplyEXIFOrientationBoundsAndCorners(t *testing.T) {
	// 4x2 image with distinct corner colors:
	// TL=(0,0) Red, TR=(3,0) Green, BL=(0,1) Blue, BR=(3,1) White.
	red := color.NRGBA{255, 0, 0, 255}
	green := color.NRGBA{0, 255, 0, 255}
	blue := color.NRGBA{0, 0, 255, 255}
	white := color.NRGBA{255, 255, 255, 255}

	src := image.NewNRGBA(image.Rect(0, 0, 4, 2))
	src.SetNRGBA(0, 0, red)
	src.SetNRGBA(3, 0, green)
	src.SetNRGBA(0, 1, blue)
	src.SetNRGBA(3, 1, white)

	cases := []struct {
		orient int
		w, h   int
		tl, tr color.NRGBA
		bl, br color.NRGBA
	}{
		{1, 4, 2, red, green, blue, white},
		{2, 4, 2, green, red, white, blue},
		{3, 4, 2, white, blue, green, red},
		{4, 4, 2, blue, white, red, green},
		{5, 2, 4, red, blue, green, white},
		{6, 2, 4, blue, red, white, green},
		{7, 2, 4, white, green, blue, red},
		{8, 2, 4, green, white, red, blue},
	}

	for _, tc := range cases {
		got := ApplyEXIFOrientation(src, tc.orient)
		b := got.Bounds()
		if b.Dx() != tc.w || b.Dy() != tc.h {
			t.Fatalf("orient %d: bounds = %dx%d, want %dx%d", tc.orient, b.Dx(), b.Dy(), tc.w, tc.h)
		}
		check := func(name string, x, y int, want color.NRGBA) {
			if c := color.NRGBAModel.Convert(got.At(x, y)).(color.NRGBA); c != want {
				t.Fatalf("orient %d %s (%d,%d) = %v, want %v", tc.orient, name, x, y, c, want)
			}
		}
		check("TL", 0, 0, tc.tl)
		check("TR", tc.w-1, 0, tc.tr)
		check("BL", 0, tc.h-1, tc.bl)
		check("BR", tc.w-1, tc.h-1, tc.br)
	}
}

func TestNormalizeImageToPNGBakesEXIFOrientation(t *testing.T) {
	img := image.NewRGBA(image.Rect(0, 0, 8, 4))
	jpg := makeJPEGWithEXIFOrientation(t, img, 6, false)

	norm, mime := NormalizeImageToPNG(jpg, "image/jpeg")
	if mime != "image/png" {
		t.Fatalf("mime = %q, want image/png", mime)
	}
	decoded, err := png.Decode(bytes.NewReader(norm))
	if err != nil {
		t.Fatalf("png.Decode: %v", err)
	}
	if b := decoded.Bounds(); b.Dx() != 4 || b.Dy() != 8 {
		t.Fatalf("normalized bounds = %dx%d, want 4x8", b.Dx(), b.Dy())
	}
}
