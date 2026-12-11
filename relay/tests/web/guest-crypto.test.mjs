import test from "node:test";
import assert from "node:assert/strict";
import { createRequire } from "node:module";
import { readFileSync } from "node:fs";

const require = createRequire(import.meta.url);
const G = require("../../web/guest-crypto.js");
const vectors = JSON.parse(
  readFileSync(new URL("../../../spec/crypto-test-vectors.json", import.meta.url), "utf8"),
);

for (const v of vectors.guest_channel_vectors) {
  test(`guest vector ${v.name}: encrypt matches expected ciphertext`, async () => {
    const key = await G.importAesKey(v.guest_key_b64url);
    const pt = JSON.parse(v.plaintext_json);
    const env = await G.encryptEnvelope(v.guest_channel, key, pt.text, {
      nonce: G.fromBase64Url(v.nonce_b64url),
      ts: pt.ts,
      id: v.envelope.id,
      senderId: v.envelope.sender_id,
    });
    assert.deepEqual(env, v.envelope);
  });

  test(`guest vector ${v.name}: decrypt recovers plaintext`, async () => {
    const key = await G.importAesKey(v.guest_key_b64url);
    const out = await G.decryptEnvelope(v.guest_channel, key, v.envelope);
    assert.deepEqual(out, JSON.parse(v.plaintext_json));
  });

  test(`guest vector ${v.name}: rejects wrong AAD (channel)`, async () => {
    const key = await G.importAesKey(v.guest_key_b64url);
    await assert.rejects(G.decryptEnvelope("other-channel", key, v.envelope));
  });

  test(`guest vector ${v.name}: rejects tampered ciphertext`, async () => {
    const key = await G.importAesKey(v.guest_key_b64url);
    const ct = G.fromBase64Url(v.envelope.ciphertext);
    ct[0] ^= 1;
    const bad = { ...v.envelope, ciphertext: G.toBase64Url(ct) };
    await assert.rejects(G.decryptEnvelope(v.guest_channel, key, bad));
  });

  test(`guest vector ${v.name}: rejects tampered nonce`, async () => {
    const key = await G.importAesKey(v.guest_key_b64url);
    const n = G.fromBase64Url(v.envelope.nonce);
    n[0] ^= 1;
    const bad = { ...v.envelope, nonce: G.toBase64Url(n) };
    await assert.rejects(G.decryptEnvelope(v.guest_channel, key, bad));
  });

  test(`guest vector ${v.name}: base64url round-trips key`, () => {
    const raw = G.fromBase64Url(v.guest_key_b64url);
    assert.equal(Buffer.from(raw).toString("hex"), v.guest_key_hex);
    assert.equal(G.toBase64Url(raw), v.guest_key_b64url);
  });
}

test("importAesKey rejects wrong key length", async () => {
  await assert.rejects(G.importAesKey(G.toBase64Url(new Uint8Array(16))), /key length/);
});

test("decryptEnvelope rejects unsupported version", async () => {
  const v = vectors.guest_channel_vectors[0];
  const key = await G.importAesKey(v.guest_key_b64url);
  await assert.rejects(G.decryptEnvelope(v.guest_channel, key, { ...v.envelope, v: 2 }), /version/);
});
