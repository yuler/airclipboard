(() => {
  "use strict";

  const MAX_TEXT_BYTES = 65536;
  const encoder = new TextEncoder();
  const decoder = new TextDecoder();

  function fromBase64Url(str) {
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

  function parseFragment() {
    const raw = window.location.hash.replace(/^#/, "");
    const params = new URLSearchParams(raw);
    const channel = params.get("c") || "";
    const key = params.get("k") || "";
    const mode = params.get("m") || "w";
    return { channel, key, mode };
  }

  async function importAesKey(keyB64Url) {
    const raw = fromBase64Url(keyB64Url);
    if (raw.length !== 32) throw new Error("Invalid guest key length");
    return crypto.subtle.importKey("raw", raw, { name: "AES-GCM" }, false, [
      "encrypt",
      "decrypt",
    ]);
  }

  async function encryptEnvelope(channel, aesKey, text) {
    const nonce = new Uint8Array(12);
    crypto.getRandomValues(nonce);
    const aad = encoder.encode(`v1:${channel}`);
    const payload = JSON.stringify({
      text,
      sender: "Guest",
      ts: Math.floor(Date.now() / 1000),
    });
    const ct = await crypto.subtle.encrypt(
      { name: "AES-GCM", iv: nonce, additionalData: aad },
      aesKey,
      encoder.encode(payload)
    );
    return {
      v: 1,
      id: randomId(16),
      sender_id: "guest-" + randomId(8),
      nonce: toBase64Url(nonce),
      ciphertext: toBase64Url(new Uint8Array(ct)),
    };
  }

  async function decryptEnvelope(channel, aesKey, envelope) {
    if (!envelope || envelope.v !== 1) throw new Error("Unsupported envelope version");
    const nonce = fromBase64Url(envelope.nonce);
    const ct = fromBase64Url(envelope.ciphertext);
    const aad = encoder.encode(`v1:${channel}`);
    const pt = await crypto.subtle.decrypt(
      { name: "AES-GCM", iv: nonce, additionalData: aad },
      aesKey,
      ct
    );
    return JSON.parse(decoder.decode(pt));
  }

  function showError(msg) {
    document.getElementById("error-view").classList.remove("hidden");
    document.getElementById("error-msg").textContent = msg;
  }

  async function init() {
    if (!window.crypto || !window.crypto.subtle) {
      showError("Web Crypto API requires HTTPS or localhost.");
      return;
    }

    const { channel, key, mode } = parseFragment();
    if (!channel || !key || (mode !== "w" && mode !== "r")) {
      showError("Invalid or incomplete guest link. Ask the owner for a fresh QR code.");
      return;
    }

    let aesKey;
    try {
      aesKey = await importAesKey(key);
    } catch {
      showError("Invalid encryption key in link fragment.");
      return;
    }

    const badge = document.getElementById("mode-badge");
    if (mode === "w") {
      badge.textContent = "Write-only";
      setupWriteMode(channel, aesKey);
    } else {
      badge.textContent = "Read-once";
      setupReadMode(channel, aesKey);
    }
  }

  function setupWriteMode(channel, aesKey) {
    const view = document.getElementById("write-view");
    const input = document.getElementById("text-input");
    const counter = document.getElementById("byte-count");
    const sendBtn = document.getElementById("send-btn");
    const status = document.getElementById("write-status");
    view.classList.remove("hidden");

    const updateCount = () => {
      const len = encoder.encode(input.value).length;
      counter.textContent = `${len.toLocaleString()} / 65,536 bytes`;
      sendBtn.disabled = len === 0 || len > MAX_TEXT_BYTES;
    };
    input.addEventListener("input", updateCount);
    updateCount();

    sendBtn.addEventListener("click", async () => {
      const text = input.value;
      if (!text || encoder.encode(text).length > MAX_TEXT_BYTES) return;
      sendBtn.disabled = true;
      status.className = "status";
      status.textContent = "Encrypting and sending...";
      try {
        const envelope = await encryptEnvelope(channel, aesKey, text);
        const resp = await fetch(`/v1/channels/${encodeURIComponent(channel)}`, {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify(envelope),
        });
        if (!resp.ok) {
          const err = await resp.json().catch(() => ({}));
          throw new Error(err.error || `Relay returned ${resp.status}`);
        }
        status.className = "status ok";
        status.textContent = "Encrypted & sent to owner's clipboard.";
        input.value = "";
        updateCount();
      } catch (err) {
        status.className = "status error";
        status.textContent = err.message || "Failed to send.";
        updateCount();
      }
    });
  }

  function setupReadMode(channel, aesKey) {
    const view = document.getElementById("read-view");
    const revealBtn = document.getElementById("reveal-btn");
    const resultBox = document.getElementById("result-box");
    const out = document.getElementById("plaintext-out");
    const meta = document.getElementById("sender-meta");
    const copyBtn = document.getElementById("copy-btn");
    const status = document.getElementById("read-status");
    view.classList.remove("hidden");

    revealBtn.addEventListener("click", async () => {
      revealBtn.disabled = true;
      status.className = "status";
      status.textContent = "Fetching and decrypting...";
      try {
        const resp = await fetch(`/v1/channels/${encodeURIComponent(channel)}`);
        if (resp.status === 204 || resp.status === 404) {
          throw new Error("Transfer expired or already consumed.");
        }
        if (!resp.ok) {
          const err = await resp.json().catch(() => ({}));
          throw new Error(err.error || `Relay returned ${resp.status}`);
        }
        const envelope = await resp.json();
        const payload = await decryptEnvelope(channel, aesKey, envelope);
        out.textContent = payload.text || "";
        meta.textContent = payload.sender ? `From ${payload.sender}` : "";
        revealBtn.classList.add("hidden");
        resultBox.classList.remove("hidden");
        status.className = "status ok";
        status.textContent = "Decrypted locally. Ciphertext destroyed on relay.";
      } catch (err) {
        status.className = "status error";
        status.textContent = err.message || "Failed to decrypt.";
        revealBtn.disabled = false;
      }
    });

    copyBtn.addEventListener("click", async () => {
      try {
        await navigator.clipboard.writeText(out.textContent);
        copyBtn.textContent = "Copied!";
        setTimeout(() => (copyBtn.textContent = "Copy"), 1500);
      } catch {
        status.className = "status error";
        status.textContent = "Copy failed — select text manually.";
      }
    });
  }

  document.addEventListener("DOMContentLoaded", init);
})();
