// Guest Channel crypto (AES-256-GCM, AAD "v1:{channel}"). Loaded by guest.js in the
// browser (window.GuestCrypto) and by the Node vector tests (module.exports).
(function (root, factory) {
  const api = factory();
  if (typeof module === "object" && module.exports) module.exports = api;
  else root.GuestCrypto = api;
})(typeof self !== "undefined" ? self : globalThis, function () {
  "use strict";

  const encoder = new TextEncoder();
  const decoder = new TextDecoder();

  const B64URL_RE = /^[A-Za-z0-9_-]*$/;

  function fromBase64Url(str) {
    if (typeof str !== "string" || !B64URL_RE.test(str) || str.length % 4 === 1) {
      throw new Error("Invalid base64url input");
    }
    const base64 = str.replace(/-/g, "+").replace(/_/g, "/");
    const pad = base64.length % 4 === 0 ? "" : "=".repeat(4 - (base64.length % 4));
    const bin = atob(base64 + pad);
    const out = new Uint8Array(bin.length);
    for (let i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i);
    return out;
  }

  function toBase64Url(bytes) {
    let bin = "";
    const arr = bytes instanceof Uint8Array ? bytes : new Uint8Array(bytes);
    for (let i = 0; i < arr.length; i++) bin += String.fromCharCode(arr[i]);
    return btoa(bin).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
  }

  function randomId(bytes = 16) {
    const buf = new Uint8Array(bytes);
    crypto.getRandomValues(buf);
    return toBase64Url(buf);
  }

  async function importAesKey(keyB64Url) {
    const raw = fromBase64Url(keyB64Url);
    if (raw.length !== 32) throw new Error("Invalid guest key length");
    return crypto.subtle.importKey("raw", raw, { name: "AES-GCM" }, false, [
      "encrypt",
      "decrypt",
    ]);
  }

  // opts (nonce, ts, id, senderId) exist so tests can pin the otherwise random fields.
  async function encryptEnvelope(channel, aesKey, text, opts = {}) {
    const nonce = opts.nonce || crypto.getRandomValues(new Uint8Array(12));
    const aad = encoder.encode(`v1:${channel}`);
    const payload = JSON.stringify({
      text,
      sender: "Guest",
      ts: opts.ts ?? Math.floor(Date.now() / 1000),
    });
    const ct = await crypto.subtle.encrypt(
      { name: "AES-GCM", iv: nonce, additionalData: aad },
      aesKey,
      encoder.encode(payload)
    );
    return {
      v: 1,
      id: opts.id || randomId(16),
      sender_id: opts.senderId || "guest-" + randomId(8),
      nonce: toBase64Url(nonce),
      ciphertext: toBase64Url(new Uint8Array(ct)),
    };
  }

  async function decryptEnvelope(channel, aesKey, envelope) {
    if (!envelope || typeof envelope !== "object" || envelope.v !== 1) {
      throw new Error("Unsupported envelope version");
    }
    const nonce = fromBase64Url(envelope.nonce);
    if (nonce.length !== 12) {
      throw new Error("Invalid AES-GCM nonce length");
    }
    const ct = fromBase64Url(envelope.ciphertext);
    if (ct.length < 16) {
      throw new Error("Invalid ciphertext length");
    }
    const aad = encoder.encode(`v1:${channel}`);
    const pt = await crypto.subtle.decrypt(
      { name: "AES-GCM", iv: nonce, additionalData: aad, tagLength: 128 },
      aesKey,
      ct
    );
    const parsed = JSON.parse(decoder.decode(pt));
    if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) {
      throw new Error("Invalid decrypted payload");
    }
    return parsed;
  }

  return { fromBase64Url, toBase64Url, randomId, importAesKey, encryptEnvelope, decryptEnvelope };
});
