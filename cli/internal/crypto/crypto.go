package crypto

import (
	"crypto/aes"
	"crypto/cipher"
	"crypto/rand"
	"crypto/sha256"
	"encoding/base64"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"time"

	"golang.org/x/crypto/hkdf"
)

const (
	ProtocolVersion   = 1
	MaxTextBytes      = 65536
	MaxMediaBytes     = 4 * 1024 * 1024    // 4 MiB decoded media payload
	MaxLANBlobBytes   = 1024 * 1024 * 1024 // 1 GiB LAN direct blob
	MaxBatchItems     = 20                 // max files/photos per batch push
	MaxThumbnailBytes = 32 * 1024          // 32 KiB decoded JPEG thumbnail
	BlobChunkSize     = 1024 * 1024        // 1 MiB plaintext chunk size
	MaxEnvelopeBytes  = 8 * 1024 * 1024    // 8 MiB HTTP/WS wire envelope
	NonceBytes        = 12
	KeyBytes          = 32

	channelIDInfo = "airclipboard-channel-v1"
	encKeyInfo    = "airclipboard-aes256gcm-v1"
)

const (
	OpPut    = "put"
	OpDelete = "delete"
	OpClear  = "clear"

	KindText  = "text"
	KindImage = "image"
	KindFile  = "file"
)

type PlaintextPayload struct {
	Op         string   `json:"op,omitempty"`
	Kind       string   `json:"kind,omitempty"`
	Text       string   `json:"text,omitempty"`
	Mime       string   `json:"mime,omitempty"`
	Filename   string   `json:"filename,omitempty"`
	Data       string   `json:"data,omitempty"`
	ByteSize   int      `json:"byte_size,omitempty"`
	Width      int      `json:"width,omitempty"`
	Height     int      `json:"height,omitempty"`
	Duration   float64  `json:"duration,omitempty"`
	Thumbnail  string   `json:"thumbnail,omitempty"`
	BlobID     string   `json:"blob_id,omitempty"`
	LANOnly    bool     `json:"lan_only,omitempty"`
	DirectURLs []string `json:"direct_urls,omitempty"`
	BatchID    string   `json:"batch_id,omitempty"`
	BatchIndex int      `json:"batch_index,omitempty"`
	BatchTotal int      `json:"batch_total,omitempty"`
	TargetID   string   `json:"target_id,omitempty"`
	Sender     string   `json:"sender,omitempty"`
	TS         int64    `json:"ts"`
}

func (p PlaintextPayload) IsLANBlob() bool {
	return p.LANOnly && p.BlobID != ""
}

func (p PlaintextPayload) EffectiveKind() string {
	if p.Kind == "" {
		return KindText
	}
	return p.Kind
}

func (p PlaintextPayload) DecodeMediaData() ([]byte, error) {
	if p.Data == "" {
		return nil, errors.New("empty media data")
	}
	raw, err := base64.StdEncoding.DecodeString(p.Data)
	if err != nil {
		raw, err = base64.RawStdEncoding.DecodeString(p.Data)
	}
	if err != nil {
		raw, err = base64.RawURLEncoding.DecodeString(p.Data)
	}
	if err != nil {
		return nil, fmt.Errorf("invalid base64 media data: %w", err)
	}
	if len(raw) > MaxMediaBytes {
		return nil, fmt.Errorf("media payload exceeds %d bytes limit", MaxMediaBytes)
	}
	return raw, nil
}

type WireEnvelope struct {
	V          int    `json:"v"`
	ID         string `json:"id"`
	SenderID   string `json:"sender_id"`
	Nonce      string `json:"nonce"`
	Ciphertext string `json:"ciphertext"`
}

func EncodeB64URL(b []byte) string {
	return base64.RawURLEncoding.EncodeToString(b)
}

func DecodeB64URL(s string) ([]byte, error) {
	return base64.RawURLEncoding.DecodeString(s)
}

func RandomBytes(n int) ([]byte, error) {
	b := make([]byte, n)
	if _, err := io.ReadFull(rand.Reader, b); err != nil {
		return nil, err
	}
	return b, nil
}

func GenerateMasterSecret() (string, error) {
	b, err := RandomBytes(KeyBytes)
	if err != nil {
		return "", err
	}
	return EncodeB64URL(b), nil
}

func GenerateGuestKeys() (guestChannel, guestKey string, err error) {
	ch, err := RandomBytes(16)
	if err != nil {
		return "", "", err
	}
	k, err := RandomBytes(KeyBytes)
	if err != nil {
		return "", "", err
	}
	return EncodeB64URL(ch), EncodeB64URL(k), nil
}

func DeriveKeys(masterSecret []byte) (channelID string, encKey []byte, err error) {
	if len(masterSecret) != KeyBytes {
		return "", nil, fmt.Errorf("master secret must be %d bytes, got %d", KeyBytes, len(masterSecret))
	}
	chBytes := make([]byte, KeyBytes)
	if _, err := io.ReadFull(hkdf.New(sha256.New, masterSecret, nil, []byte(channelIDInfo)), chBytes); err != nil {
		return "", nil, err
	}
	encKey = make([]byte, KeyBytes)
	if _, err := io.ReadFull(hkdf.New(sha256.New, masterSecret, nil, []byte(encKeyInfo)), encKey); err != nil {
		return "", nil, err
	}
	return EncodeB64URL(chBytes), encKey, nil
}

func AAD(channelID string) []byte {
	return []byte(fmt.Sprintf("v%d:%s", ProtocolVersion, channelID))
}

func SealWithNonce(key, nonce []byte, channelID string, plaintext []byte) ([]byte, error) {
	if len(key) != KeyBytes {
		return nil, errors.New("key must be 32 bytes")
	}
	if len(nonce) != NonceBytes {
		return nil, errors.New("nonce must be 12 bytes")
	}
	block, err := aes.NewCipher(key)
	if err != nil {
		return nil, err
	}
	gcm, err := cipher.NewGCM(block)
	if err != nil {
		return nil, err
	}
	return gcm.Seal(nil, nonce, plaintext, AAD(channelID)), nil
}

func Open(key, nonce []byte, channelID string, ciphertext []byte) ([]byte, error) {
	if len(key) != KeyBytes {
		return nil, errors.New("key must be 32 bytes")
	}
	if len(nonce) != NonceBytes {
		return nil, errors.New("nonce must be 12 bytes")
	}
	block, err := aes.NewCipher(key)
	if err != nil {
		return nil, err
	}
	gcm, err := cipher.NewGCM(block)
	if err != nil {
		return nil, err
	}
	return gcm.Open(nil, nonce, ciphertext, AAD(channelID))
}

func EncryptEnvelope(key []byte, channelID, senderID, senderName, text string) (WireEnvelope, error) {
	if len(text) > MaxTextBytes {
		return WireEnvelope{}, fmt.Errorf("text exceeds %d bytes UTF-8 limit", MaxTextBytes)
	}
	return EncryptPayload(key, channelID, senderID, PlaintextPayload{
		Text:   text,
		Sender: senderName,
		TS:     time.Now().UTC().Unix(),
	})
}

// BatchMeta attaches optional multi-item batch grouping fields to a payload.
type BatchMeta struct {
	ID    string
	Index int
	Total int
}

func EncryptMediaEnvelope(key []byte, channelID, senderID, senderName, kind, mime, filename string, data []byte, width, height int) (WireEnvelope, error) {
	return EncryptMediaEnvelopeWithBatch(key, channelID, senderID, senderName, kind, mime, filename, data, width, height, BatchMeta{})
}

func EncryptMediaEnvelopeWithBatch(key []byte, channelID, senderID, senderName, kind, mime, filename string, data []byte, width, height int, batch BatchMeta) (WireEnvelope, error) {
	if len(data) == 0 {
		return WireEnvelope{}, errors.New("media payload is empty")
	}
	if len(data) > MaxMediaBytes {
		return WireEnvelope{}, fmt.Errorf("media payload exceeds %d bytes limit", MaxMediaBytes)
	}
	if kind != KindImage && kind != KindFile {
		return WireEnvelope{}, fmt.Errorf("unsupported media kind: %s", kind)
	}
	p := PlaintextPayload{
		Kind:     kind,
		Mime:     mime,
		Filename: filename,
		Data:     base64.StdEncoding.EncodeToString(data),
		Width:    width,
		Height:   height,
		Sender:   senderName,
		TS:       time.Now().UTC().Unix(),
	}
	if batch.ID != "" {
		p.BatchID = batch.ID
		p.BatchIndex = batch.Index
		p.BatchTotal = batch.Total
	}
	return EncryptPayload(key, channelID, senderID, p)
}

func EncryptControlEnvelope(key []byte, channelID, senderID, senderName, op, targetID string) (WireEnvelope, error) {
	return EncryptPayload(key, channelID, senderID, PlaintextPayload{
		Op:       op,
		TargetID: targetID,
		Sender:   senderName,
		TS:       time.Now().UTC().Unix(),
	})
}

func EncryptPayload(key []byte, channelID, senderID string, payload PlaintextPayload) (WireEnvelope, error) {
	if payload.TS == 0 {
		payload.TS = time.Now().UTC().Unix()
	}
	rawPlain, err := json.Marshal(payload)
	if err != nil {
		return WireEnvelope{}, err
	}
	nonce, err := RandomBytes(NonceBytes)
	if err != nil {
		return WireEnvelope{}, err
	}
	ct, err := SealWithNonce(key, nonce, channelID, rawPlain)
	if err != nil {
		return WireEnvelope{}, err
	}
	idBytes, err := RandomBytes(16)
	if err != nil {
		return WireEnvelope{}, err
	}
	return WireEnvelope{
		V:          ProtocolVersion,
		ID:         EncodeB64URL(idBytes),
		SenderID:   senderID,
		Nonce:      EncodeB64URL(nonce),
		Ciphertext: EncodeB64URL(ct),
	}, nil
}

func DecryptEnvelope(key []byte, channelID string, env WireEnvelope) (PlaintextPayload, error) {
	if env.V != ProtocolVersion {
		return PlaintextPayload{}, fmt.Errorf("unsupported protocol version: %d", env.V)
	}
	nonce, err := DecodeB64URL(env.Nonce)
	if err != nil {
		return PlaintextPayload{}, fmt.Errorf("invalid nonce: %w", err)
	}
	ct, err := DecodeB64URL(env.Ciphertext)
	if err != nil {
		return PlaintextPayload{}, fmt.Errorf("invalid ciphertext: %w", err)
	}
	rawPlain, err := Open(key, nonce, channelID, ct)
	if err != nil {
		return PlaintextPayload{}, fmt.Errorf("decryption failed: %w", err)
	}
	var payload PlaintextPayload
	if err := json.Unmarshal(rawPlain, &payload); err != nil {
		return PlaintextPayload{}, fmt.Errorf("invalid plaintext json: %w", err)
	}
	return payload, nil
}
