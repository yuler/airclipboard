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
	ProtocolVersion = 1
	MaxTextBytes    = 65536
	NonceBytes      = 12
	KeyBytes        = 32

	channelIDInfo = "airclipboard-channel-v1"
	encKeyInfo    = "airclipboard-aes256gcm-v1"
)

const (
	OpPut    = "put"
	OpDelete = "delete"
	OpClear  = "clear"
)

type PlaintextPayload struct {
	Op       string `json:"op,omitempty"`
	Text     string `json:"text,omitempty"`
	TargetID string `json:"target_id,omitempty"`
	Sender   string `json:"sender,omitempty"`
	TS       int64  `json:"ts"`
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
