package crypto

import (
	"encoding/hex"
	"encoding/json"
	"os"
	"path/filepath"
	"reflect"
	"testing"
)

type testVectorFile struct {
	Version            int           `json:"version"`
	MainChannelVectors []mainVector  `json:"main_channel_vectors"`
	GuestVectors       []guestVector `json:"guest_channel_vectors"`
}

type mainVector struct {
	Name                     string       `json:"name"`
	MasterSecretB64URL       string       `json:"master_secret_b64url"`
	ExpectedChannelID        string       `json:"expected_channel_id"`
	ExpectedEncKeyHex        string       `json:"expected_enc_key_hex"`
	NonceB64URL              string       `json:"nonce_b64url"`
	AAD                      string       `json:"aad"`
	PlaintextJSON            string       `json:"plaintext_json"`
	ExpectedCiphertextB64URL string       `json:"expected_ciphertext_b64url"`
	Envelope                 WireEnvelope `json:"envelope"`
}

type guestVector struct {
	Name                     string       `json:"name"`
	GuestChannel             string       `json:"guest_channel"`
	GuestKeyB64URL           string       `json:"guest_key_b64url"`
	NonceB64URL              string       `json:"nonce_b64url"`
	AAD                      string       `json:"aad"`
	PlaintextJSON            string       `json:"plaintext_json"`
	ExpectedCiphertextB64URL string       `json:"expected_ciphertext_b64url"`
	Envelope                 WireEnvelope `json:"envelope"`
}

func TestCrossLanguageCryptoVectors(t *testing.T) {
	vecPath := filepath.Join("..", "..", "..", "spec", "crypto-test-vectors.json")
	raw, err := os.ReadFile(vecPath)
	if err != nil {
		t.Fatalf("failed to read %s: %v", vecPath, err)
	}
	var file testVectorFile
	if err := json.Unmarshal(raw, &file); err != nil {
		t.Fatalf("failed to parse vectors: %v", err)
	}
	if file.Version != ProtocolVersion {
		t.Fatalf("unexpected vector version %d", file.Version)
	}

	for _, v := range file.MainChannelVectors {
		t.Run("main/"+v.Name, func(t *testing.T) {
			ms, err := DecodeB64URL(v.MasterSecretB64URL)
			if err != nil {
				t.Fatalf("decode master secret: %v", err)
			}
			chID, encKey, err := DeriveKeys(ms)
			if err != nil {
				t.Fatalf("derive keys: %v", err)
			}
			if chID != v.ExpectedChannelID {
				t.Fatalf("channel_id mismatch: got %s, want %s", chID, v.ExpectedChannelID)
			}
			if gotHex := hex.EncodeToString(encKey); gotHex != v.ExpectedEncKeyHex {
				t.Fatalf("enc_key mismatch: got %s, want %s", gotHex, v.ExpectedEncKeyHex)
			}
			if string(AAD(chID)) != v.AAD {
				t.Fatalf("AAD mismatch: got %s, want %s", string(AAD(chID)), v.AAD)
			}

			nonce, err := DecodeB64URL(v.NonceB64URL)
			if err != nil {
				t.Fatalf("decode nonce: %v", err)
			}
			ct, err := SealWithNonce(encKey, nonce, chID, []byte(v.PlaintextJSON))
			if err != nil {
				t.Fatalf("seal: %v", err)
			}
			if gotCT := EncodeB64URL(ct); gotCT != v.ExpectedCiphertextB64URL {
				t.Fatalf("ciphertext mismatch: got %s, want %s", gotCT, v.ExpectedCiphertextB64URL)
			}

			payload, err := DecryptEnvelope(encKey, chID, v.Envelope)
			if err != nil {
				t.Fatalf("decrypt envelope: %v", err)
			}
			var want PlaintextPayload
			if err := json.Unmarshal([]byte(v.PlaintextJSON), &want); err != nil {
				t.Fatalf("unmarshal expected plaintext: %v", err)
			}
			if !reflect.DeepEqual(payload, want) {
				t.Fatalf("payload mismatch: got %+v, want %+v", payload, want)
			}

			// Wrong channel_id (AAD mismatch) must fail decryption
			if _, err := DecryptEnvelope(encKey, "wrong-channel-id-123456", v.Envelope); err == nil {
				t.Fatal("expected decryption failure with wrong AAD")
			}
		})
	}

	for _, v := range file.GuestVectors {
		t.Run("guest/"+v.Name, func(t *testing.T) {
			key, err := DecodeB64URL(v.GuestKeyB64URL)
			if err != nil {
				t.Fatalf("decode guest key: %v", err)
			}
			nonce, err := DecodeB64URL(v.NonceB64URL)
			if err != nil {
				t.Fatalf("decode nonce: %v", err)
			}
			ct, err := SealWithNonce(key, nonce, v.GuestChannel, []byte(v.PlaintextJSON))
			if err != nil {
				t.Fatalf("seal guest: %v", err)
			}
			if gotCT := EncodeB64URL(ct); gotCT != v.ExpectedCiphertextB64URL {
				t.Fatalf("guest ciphertext mismatch: got %s, want %s", gotCT, v.ExpectedCiphertextB64URL)
			}
			payload, err := DecryptEnvelope(key, v.GuestChannel, v.Envelope)
			if err != nil {
				t.Fatalf("decrypt guest envelope: %v", err)
			}
			if payload.Text == "" {
				t.Fatal("empty decrypted guest text")
			}
		})
	}
}

func TestRichMediaPayloadRoundTripAndLimits(t *testing.T) {
	ms, _ := RandomBytes(KeyBytes)
	chID, encKey, err := DeriveKeys(ms)
	if err != nil {
		t.Fatalf("derive keys: %v", err)
	}

	pngBytes := []byte{0x89, 'P', 'N', 'G', 0x0d, 0x0a, 0x1a, 0x0a, 0x00, 0x01, 0x02, 0x03}
	env, err := EncryptMediaEnvelope(encKey, chID, "ios-1", "iPhone", KindImage, "image/png", "shot.png", pngBytes, 1280, 720)
	if err != nil {
		t.Fatalf("encrypt media: %v", err)
	}
	got, err := DecryptEnvelope(encKey, chID, env)
	if err != nil {
		t.Fatalf("decrypt media: %v", err)
	}
	if got.EffectiveKind() != KindImage || got.Mime != "image/png" || got.Filename != "shot.png" || got.Width != 1280 || got.Height != 720 {
		t.Fatalf("unexpected media metadata: %+v", got)
	}
	decoded, err := got.DecodeMediaData()
	if err != nil {
		t.Fatalf("decode media data: %v", err)
	}
	if string(decoded) != string(pngBytes) {
		t.Fatalf("decoded bytes mismatch")
	}

	// Oversized media (> 4 MiB) must be rejected.
	tooBig := make([]byte, MaxMediaBytes+1)
	if _, err := EncryptMediaEnvelope(encKey, chID, "ios-1", "iPhone", KindFile, "application/octet-stream", "big.bin", tooBig, 0, 0); err == nil {
		t.Fatal("expected error for >4 MiB media payload")
	}
}
