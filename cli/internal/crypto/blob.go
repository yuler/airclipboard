package crypto

import (
	"crypto/aes"
	"crypto/cipher"
	"encoding/binary"
	"errors"
	"fmt"
	"io"
)

const (
	blobMagic            = "ACBL"
	blobVersion          = byte(0x01)
	blobHeaderLen        = 8
	blobChunkHeaderLen   = 4 + 1 + NonceBytes + 4 // chunk_index + flags + nonce + cipher_len
	blobFlagIntermediate = byte(0x00)
	blobFlagFinal        = byte(0x01)
	blobTagBytes         = 16
	blobMaxCipherLen     = BlobChunkSize + blobTagBytes
)

// ValidBlobID checks that blobID matches ^[A-Za-z0-9_-]{8,64}$ per PROTOCOL.md §2.3.
func ValidBlobID(blobID string) bool {
	if len(blobID) < 8 || len(blobID) > 64 {
		return false
	}
	for i := 0; i < len(blobID); i++ {
		c := blobID[i]
		isAlpha := (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z')
		isDigit := c >= '0' && c <= '9'
		if !isAlpha && !isDigit && c != '_' && c != '-' {
			return false
		}
	}
	return true
}

// ValidMessageID checks that an envelope ID is 1..64 safe ASCII chars
// (alphanumeric, '_', '-', '.') with no path separators or traversal.
func ValidMessageID(id string) bool {
	if len(id) < 1 || len(id) > 64 || id == "." || id == ".." {
		return false
	}
	for i := 0; i < len(id); i++ {
		c := id[i]
		isAlpha := (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z')
		isDigit := c >= '0' && c <= '9'
		if !isAlpha && !isDigit && c != '_' && c != '-' && c != '.' {
			return false
		}
	}
	return true
}

// BlobChunkAAD builds the per-chunk AAD per PROTOCOL.md §5.1.
func BlobChunkAAD(channelID, blobID string, chunkIndex uint32, flags byte) []byte {
	return []byte(fmt.Sprintf("v1-blob:%s:%s:%d:%d", channelID, blobID, chunkIndex, flags))
}

// EncryptBlobStream streams plaintext from r into w using ACBL v1 chunked AES-256-GCM.
// Returns the total number of plaintext bytes encrypted (1..MaxLANBlobBytes).
func EncryptBlobStream(encKey []byte, channelID, blobID string, r io.Reader, w io.Writer) (int64, error) {
	if len(encKey) != KeyBytes {
		return 0, errors.New("key must be 32 bytes")
	}
	if channelID == "" {
		return 0, errors.New("channel_id is required")
	}
	if blobID == "" {
		return 0, errors.New("blob_id is required")
	}
	block, err := aes.NewCipher(encKey)
	if err != nil {
		return 0, err
	}
	gcm, err := cipher.NewGCM(block)
	if err != nil {
		return 0, err
	}

	// Read up to BlobChunkSize+1 bytes so we know whether another chunk follows
	// before sealing the current chunk's flags byte.
	buf := make([]byte, BlobChunkSize+1)
	ctBuf := make([]byte, 0, blobMaxCipherLen)
	var chunkHdr [blobChunkHeaderLen]byte
	var (
		carried    int
		chunkIndex uint32
		totalPlain int64
	)

	for {
		nRead, readErr := io.ReadFull(r, buf[carried:])
		if readErr != nil && !errors.Is(readErr, io.EOF) && !errors.Is(readErr, io.ErrUnexpectedEOF) {
			return totalPlain, fmt.Errorf("read blob plaintext: %w", readErr)
		}
		avail := carried + nRead
		if avail == 0 {
			if chunkIndex == 0 {
				return 0, errors.New("blob stream is empty")
			}
			break
		}

		var (
			chunk    []byte
			flags    byte
			nextByte byte
		)
		if avail <= BlobChunkSize {
			chunk = buf[:avail]
			flags = blobFlagFinal
			carried = 0
		} else {
			chunk = buf[:BlobChunkSize]
			flags = blobFlagIntermediate
			nextByte = buf[BlobChunkSize]
			carried = 1
		}

		if totalPlain+int64(len(chunk)) > MaxLANBlobBytes {
			return totalPlain, fmt.Errorf("blob exceeds %d bytes limit", MaxLANBlobBytes)
		}

		if chunkIndex == 0 {
			hdr := [blobHeaderLen]byte{'A', 'C', 'B', 'L', blobVersion, 0x00, 0x00, 0x00}
			if _, err := w.Write(hdr[:]); err != nil {
				return totalPlain, fmt.Errorf("write blob header: %w", err)
			}
		}

		nonce, err := RandomBytes(NonceBytes)
		if err != nil {
			return totalPlain, err
		}
		aad := BlobChunkAAD(channelID, blobID, chunkIndex, flags)
		ct := gcm.Seal(ctBuf[:0], nonce, chunk, aad)

		binary.BigEndian.PutUint32(chunkHdr[0:4], chunkIndex)
		chunkHdr[4] = flags
		copy(chunkHdr[5:5+NonceBytes], nonce)
		binary.BigEndian.PutUint32(chunkHdr[5+NonceBytes:blobChunkHeaderLen], uint32(len(ct)))

		if _, err := w.Write(chunkHdr[:]); err != nil {
			return totalPlain, fmt.Errorf("write chunk header: %w", err)
		}
		if _, err := w.Write(ct); err != nil {
			return totalPlain, fmt.Errorf("write chunk ciphertext: %w", err)
		}

		totalPlain += int64(len(chunk))
		chunkIndex++

		if flags == blobFlagFinal {
			return totalPlain, nil
		}
		buf[0] = nextByte
	}

	return totalPlain, nil
}

// DecryptBlobStream reads an ACBL v1 chunked AES-256-GCM stream from r and writes
// authenticated plaintext to w. Returns total plaintext bytes written.
func DecryptBlobStream(encKey []byte, channelID, blobID string, r io.Reader, w io.Writer) (int64, error) {
	if len(encKey) != KeyBytes {
		return 0, errors.New("key must be 32 bytes")
	}
	if channelID == "" {
		return 0, errors.New("channel_id is required")
	}
	if blobID == "" {
		return 0, errors.New("blob_id is required")
	}
	block, err := aes.NewCipher(encKey)
	if err != nil {
		return 0, err
	}
	gcm, err := cipher.NewGCM(block)
	if err != nil {
		return 0, err
	}

	var hdr [blobHeaderLen]byte
	if _, err := io.ReadFull(r, hdr[:]); err != nil {
		return 0, fmt.Errorf("read blob header: %w", err)
	}
	if string(hdr[0:4]) != blobMagic {
		return 0, errors.New("invalid blob magic")
	}
	if hdr[4] != blobVersion {
		return 0, fmt.Errorf("unsupported blob version: %d", hdr[4])
	}
	if hdr[5] != 0 || hdr[6] != 0 || hdr[7] != 0 {
		return 0, errors.New("invalid blob reserved header bytes")
	}

	var (
		chunkHdr    [blobChunkHeaderLen]byte
		ctBuf       []byte
		plainBuf    []byte
		expectedIdx uint32
		totalPlain  int64
	)

	for {
		if _, err := io.ReadFull(r, chunkHdr[:]); err != nil {
			return totalPlain, fmt.Errorf("read chunk %d header: %w", expectedIdx, err)
		}
		chunkIdx := binary.BigEndian.Uint32(chunkHdr[0:4])
		if chunkIdx != expectedIdx {
			return totalPlain, fmt.Errorf("unexpected chunk index %d, want %d", chunkIdx, expectedIdx)
		}
		flags := chunkHdr[4]
		if flags != blobFlagIntermediate && flags != blobFlagFinal {
			return totalPlain, fmt.Errorf("invalid chunk flags: 0x%02x", flags)
		}
		nonce := chunkHdr[5 : 5+NonceBytes]
		cipherLen := binary.BigEndian.Uint32(chunkHdr[5+NonceBytes : blobChunkHeaderLen])
		if cipherLen < blobTagBytes || cipherLen > blobMaxCipherLen {
			return totalPlain, fmt.Errorf("invalid chunk cipher_len: %d", cipherLen)
		}
		if flags == blobFlagIntermediate && cipherLen <= blobTagBytes {
			return totalPlain, errors.New("empty intermediate blob chunk")
		}
		if expectedIdx > uint32(MaxLANBlobBytes/BlobChunkSize)+1 {
			return totalPlain, errors.New("blob chunk count exceeds limit")
		}

		if cap(ctBuf) < int(cipherLen) {
			ctBuf = make([]byte, cipherLen)
		} else {
			ctBuf = ctBuf[:cipherLen]
		}
		if _, err := io.ReadFull(r, ctBuf); err != nil {
			return totalPlain, fmt.Errorf("read chunk %d ciphertext: %w", chunkIdx, err)
		}

		aad := BlobChunkAAD(channelID, blobID, chunkIdx, flags)
		plain, err := gcm.Open(plainBuf[:0], nonce, ctBuf, aad)
		if err != nil {
			return totalPlain, fmt.Errorf("decrypt chunk %d: %w", chunkIdx, err)
		}
		plainBuf = plain[:0]

		totalPlain += int64(len(plain))
		if totalPlain > MaxLANBlobBytes {
			return totalPlain, fmt.Errorf("blob exceeds %d bytes limit", MaxLANBlobBytes)
		}
		if len(plain) > 0 {
			if _, err := w.Write(plain); err != nil {
				return totalPlain, fmt.Errorf("write blob plaintext: %w", err)
			}
		}

		expectedIdx++
		if flags == blobFlagFinal {
			if totalPlain < 1 {
				return 0, errors.New("blob plaintext is empty")
			}
			n, err := io.CopyN(io.Discard, r, 1)
			if n > 0 || (err != nil && !errors.Is(err, io.EOF)) {
				return totalPlain, errors.New("unexpected trailing data after final blob chunk")
			}
			return totalPlain, nil
		}
	}
}
