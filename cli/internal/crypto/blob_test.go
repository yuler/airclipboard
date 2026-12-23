package crypto

import (
	"bytes"
	"encoding/binary"
	"io"
	"testing"
)

func testBlobKeys(t *testing.T) (string, []byte) {
	t.Helper()
	ms, err := RandomBytes(KeyBytes)
	if err != nil {
		t.Fatalf("random secret: %v", err)
	}
	chID, encKey, err := DeriveKeys(ms)
	if err != nil {
		t.Fatalf("derive keys: %v", err)
	}
	return chID, encKey
}

func TestBlobStreamSmallRoundTrip(t *testing.T) {
	chID, encKey := testBlobKeys(t)
	blobID := "blob_small_001"
	plain := []byte("hello ACBL v1 encrypted blob stream!")

	var enc bytes.Buffer
	nEnc, err := EncryptBlobStream(encKey, chID, blobID, bytes.NewReader(plain), &enc)
	if err != nil {
		t.Fatalf("EncryptBlobStream: %v", err)
	}
	if nEnc != int64(len(plain)) {
		t.Fatalf("encrypted size = %d, want %d", nEnc, len(plain))
	}

	// Verify 8-byte header matches spec.
	raw := enc.Bytes()
	if len(raw) < 8 || string(raw[0:4]) != "ACBL" || raw[4] != 0x01 || raw[5] != 0 || raw[6] != 0 || raw[7] != 0 {
		t.Fatalf("unexpected header: %x", raw[:min(len(raw), 8)])
	}

	var dec bytes.Buffer
	nDec, err := DecryptBlobStream(encKey, chID, blobID, bytes.NewReader(raw), &dec)
	if err != nil {
		t.Fatalf("DecryptBlobStream: %v", err)
	}
	if nDec != int64(len(plain)) || !bytes.Equal(dec.Bytes(), plain) {
		t.Fatalf("decrypted mismatch: got %d bytes", nDec)
	}
}

func TestBlobStreamMultiChunkAndExactBoundary(t *testing.T) {
	chID, encKey := testBlobKeys(t)

	for _, tc := range []struct {
		name string
		size int
	}{
		{"exact-1MiB", BlobChunkSize},
		{"1MiB-plus-1", BlobChunkSize + 1},
		{"multi-2.5MiB", 2*BlobChunkSize + 512*1024 + 17},
	} {
		t.Run(tc.name, func(t *testing.T) {
			plain := make([]byte, tc.size)
			for i := range plain {
				plain[i] = byte((i*31 + 7) & 0xff)
			}
			var enc bytes.Buffer
			nEnc, err := EncryptBlobStream(encKey, chID, "blob_multi_1234", bytes.NewReader(plain), &enc)
			if err != nil {
				t.Fatalf("EncryptBlobStream: %v", err)
			}
			if nEnc != int64(tc.size) {
				t.Fatalf("nEnc = %d, want %d", nEnc, tc.size)
			}
			var dec bytes.Buffer
			nDec, err := DecryptBlobStream(encKey, chID, "blob_multi_1234", bytes.NewReader(enc.Bytes()), &dec)
			if err != nil {
				t.Fatalf("DecryptBlobStream: %v", err)
			}
			if nDec != int64(tc.size) || !bytes.Equal(dec.Bytes(), plain) {
				t.Fatalf("decrypted mismatch for %s: got %d bytes", tc.name, nDec)
			}
		})
	}
}

func TestBlobStreamSecurityFailures(t *testing.T) {
	chID, encKey := testBlobKeys(t)
	_, wrongKey := testBlobKeys(t)
	blobID := "blob_sec_123456"

	// 2-chunk payload (> 1 MiB) so we can test truncation & reordering.
	plain := make([]byte, BlobChunkSize+128)
	for i := range plain {
		plain[i] = byte(i & 0xff)
	}
	var enc bytes.Buffer
	if _, err := EncryptBlobStream(encKey, chID, blobID, bytes.NewReader(plain), &enc); err != nil {
		t.Fatalf("EncryptBlobStream: %v", err)
	}
	stream := enc.Bytes()

	// 1. Wrong key
	if _, err := DecryptBlobStream(wrongKey, chID, blobID, bytes.NewReader(stream), io.Discard); err == nil {
		t.Fatal("expected error for wrong key")
	}

	// 2. Wrong blobID (AAD mismatch)
	if _, err := DecryptBlobStream(encKey, chID, "blob_wrong_9999", bytes.NewReader(stream), io.Discard); err == nil {
		t.Fatal("expected error for wrong blobID")
	}

	// 3. Wrong channelID (AAD mismatch)
	if _, err := DecryptBlobStream(encKey, "wrong_channel_id_123456", blobID, bytes.NewReader(stream), io.Discard); err == nil {
		t.Fatal("expected error for wrong channelID")
	}

	// 4. Truncated stream (only header + chunk 0, missing final chunk)
	chunk0CipherLen := binary.BigEndian.Uint32(stream[8+17 : 8+21])
	chunk0End := 8 + 21 + int(chunk0CipherLen)
	truncated := stream[:chunk0End]
	if _, err := DecryptBlobStream(encKey, chID, blobID, bytes.NewReader(truncated), io.Discard); err == nil {
		t.Fatal("expected error for truncated stream without final flag")
	}

	// 5. Reordered chunks (chunk 1 before chunk 0)
	reordered := make([]byte, 0, len(stream))
	reordered = append(reordered, stream[:8]...)
	reordered = append(reordered, stream[chunk0End:]...)
	reordered = append(reordered, stream[8:chunk0End]...)
	if _, err := DecryptBlobStream(encKey, chID, blobID, bytes.NewReader(reordered), io.Discard); err == nil {
		t.Fatal("expected error for reordered chunks")
	}

	// 6. Trailing bytes after final chunk
	withTrailing := append(append([]byte(nil), stream...), 0x00)
	if _, err := DecryptBlobStream(encKey, chID, blobID, bytes.NewReader(withTrailing), io.Discard); err == nil {
		t.Fatal("expected error for trailing bytes after final chunk")
	}

	// 7. Empty stream rejected on encrypt
	if _, err := EncryptBlobStream(encKey, chID, blobID, bytes.NewReader(nil), io.Discard); err == nil {
		t.Fatal("expected error for empty blob stream")
	}
}

type zeroReader struct{ remaining int64 }

func (z *zeroReader) Read(p []byte) (int, error) {
	if z.remaining <= 0 {
		return 0, io.EOF
	}
	if int64(len(p)) > z.remaining {
		p = p[:z.remaining]
	}
	clear(p)
	z.remaining -= int64(len(p))
	return len(p), nil
}

func TestBlobStreamOversizedRejected(t *testing.T) {
	chID, encKey := testBlobKeys(t)
	_, err := EncryptBlobStream(encKey, chID, "blob_oversized_1", &zeroReader{remaining: MaxLANBlobBytes + 1}, io.Discard)
	if err == nil {
		t.Fatal("expected error for > 100 MiB blob")
	}
}

func TestValidBlobID(t *testing.T) {
	if !ValidBlobID("abcd1234_-XY") {
		t.Fatal("expected valid blob id")
	}
	for _, bad := range []string{"", "short", "../etc/passwd", "has space123", "has/slash123"} {
		if ValidBlobID(bad) {
			t.Fatalf("expected invalid blob id: %q", bad)
		}
	}
}
