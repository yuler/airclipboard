// Row 02 — iOS App (iPhone 14 Pro · Liquid Glass + Grouped Cards) · 5 States
(function () {
  const { ico, pin, wrapPhone } = window.LAN

  function iosNav(title, { back = false, rightIcon = 'gear', device = 'MacBook Pro' } = {}) {
    if (back) {
      return `
        <div class="ios-nav">
          <span class="ios-glass-icon">${ico('chevL')}</span>
          <span class="ios-nav-title">${title}</span>
          <span class="ios-glass-icon">${ico(rightIcon, 'sm')}</span>
        </div>`
    }
    return `
      <div class="ios-nav">
        <span class="ios-glass-pill">
          ${ico('switch', 'sm')}
          <span class="ios-dot"></span>
          <span>${device}</span>
        </span>
        <span class="ios-nav-title">${title}</span>
        <span class="ios-glass-icon">${ico('gear')}</span>
      </div>`
  }

  // 02a — History List
  window.SCREENS['ios-history'] = () => wrapPhone(`
    ${iosNav('History')}
    <div class="ios-scroll">
      <div class="ios-callout teal" style="padding:8px 11px">
        ${ico('wifi', 'sm')}
        <span><strong>LAN Direct connected</strong> · Up to 100 MB media &amp; files</span>
      </div>

      <div>
        <div class="ios-sec-head">
          <span class="ios-sec-title">Recent Items</span>
          <span style="font-size:11.5px;color:var(--lan-blue);font-weight:550">Personal · 42 items</span>
        </div>
        <div class="ios-filters">
          <span class="ios-chip active">All</span>
          <span class="ios-chip">${ico('video', 'xs')} Media</span>
          <span class="ios-chip">${ico('file', 'xs')} Files</span>
          <span class="ios-chip">${ico('wifi', 'xs')} LAN</span>
        </div>

        <div class="ios-card">
          <div class="h-row">
            <div class="h-thumb video">
              ${ico('play', 'xs')}
              <span class="h-dur">0:42</span>
            </div>
            <div class="h-body">
              <div class="h-title">demo.mp4</div>
              <div class="h-sub">
                <span>64 MB · 0:42</span>
                <span class="lan-badge teal">LAN</span>
              </div>
            </div>
            <span class="h-cloud-btn">${ico('cloudDown', 'sm')}</span>
            ${pin(1, 'Undownloaded LAN video shows first-frame thumbnail, 0:42 badge, LAN pill, and download cloud icon.', 'top:6px;right:46px', true)}
          </div>

          <div class="h-row">
            <div class="h-thumb file">${ico('archive', 'sm')}</div>
            <div class="h-body">
              <div class="h-title">build-logs.zip</div>
              <div class="h-sub">
                <span>18 MB · MacBook Pro</span>
                <span class="lan-badge teal">LAN</span>
              </div>
            </div>
            <span class="h-cloud-btn">${ico('cloudDown', 'sm')}</span>
            ${pin(2, 'Archive row displays file icon, size, source peer, and LAN badge for on-demand fetch.', 'bottom:6px;right:46px', true)}
          </div>

          <div class="h-row">
            <div class="h-thumb image">${ico('image', 'sm')}</div>
            <div class="h-body">
              <div class="h-title">design-board.png</div>
              <div class="h-sub"><span>1800×1200 · 1.8 MB · Synced</span></div>
            </div>
          </div>

          <div class="h-row">
            <div class="h-thumb text">${ico('text', 'sm')}</div>
            <div class="h-body">
              <div class="h-title">https://github.com/yuler/airclipboard/pull/88</div>
              <div class="h-sub"><span>MacBook Pro · 12m ago</span></div>
            </div>
          </div>

          <div class="h-row">
            <div class="h-thumb text">${ico('text', 'sm')}</div>
            <div class="h-body">
              <div class="h-title">ffmpeg -i input.mov -c:v libx264 -crf 22 demo.mp4</div>
              <div class="h-sub"><span>MacBook Pro · 24m ago</span></div>
            </div>
          </div>
        </div>
      </div>
    </div>
    <div class="ios-dock">
      <div class="ios-search-bar">
        ${ico('search', 'sm')}
        <span>Search history…</span>
      </div>
      <span class="ios-glass-icon" style="width:38px;height:38px;color:var(--lan-blue)">${ico('upload', 'sm')}</span>
    </div>
  `, [
    'Unified history mixes video (demo.mp4 · 64 MB · 0:42 · LAN + cloud icon), archive (build-logs.zip · 18 MB · LAN), image, and text.',
    'Tapping an undownloaded LAN item opens its detail screen without auto-fetching large blobs over Wi-Fi.',
  ])

  // 02b — Video Detail — Undownloaded (LAN)
  window.SCREENS['ios-video-undownloaded'] = () => wrapPhone(`
    ${iosNav('demo.mp4', { back: true, rightIcon: 'trash' })}
    <div class="ios-scroll">
      <div class="ios-video-stage">
        <div class="ios-video-top">
          <span class="ios-video-pill">${ico('laptop', 'xs')} MacBook Pro</span>
          <span class="lan-badge teal" style="background:rgba(13,148,136,0.88);color:#fff">${ico('wifi', 'xs')} LAN</span>
        </div>
        <div class="ios-play-orb">${ico('cloudDown', 'lg')}</div>
        <div style="position:absolute;bottom:10px;left:10px;right:10px;display:flex;justify-content:space-between">
          <span class="ios-video-pill">1920×1080 · 0:42</span>
          <span class="ios-video-pill">64.2 MB</span>
        </div>
        ${pin(1, 'Video cover preview arrives with metadata; full 64.2 MB payload is fetched only when tapped.', 'top:42px;right:10px', true)}
      </div>

      <div class="ios-card">
        <div class="ios-kv"><span class="ios-kv-k">File</span><span class="ios-kv-v">demo.mp4</span></div>
        <div class="ios-kv"><span class="ios-kv-k">Specs</span><span class="ios-kv-v">1920×1080 · 0:42 · 64.2 MB</span></div>
        <div class="ios-kv">
          <span class="ios-kv-k">Transport</span>
          <span class="ios-kv-v"><span class="lan-badge teal">${ico('wifi', 'xs')} LAN Direct</span></span>
        </div>
      </div>

      <div class="ios-callout teal">
        ${ico('wifi', 'sm')}
        <span><strong>Only available on same LAN.</strong> Files over 4 MB transfer peer-to-peer and never upload to the relay.</span>
        ${pin(2, 'Sets clear expectation that >4 MB media requires both devices on the same local network.', 'top:-9px;right:8px', true)}
      </div>

      <div class="ios-cta primary">
        ${ico('download', 'sm')}
        <span>Download (64.2 MB)</span>
      </div>

      <div class="ios-callout red" style="margin-top:2px">
        ${ico('wifiOff', 'sm')}
        <div>
          <strong>Offline-LAN error example:</strong>
          <div>MacBook Pro is unreachable on local Wi-Fi. Reconnect to the same network and tap Retry.</div>
        </div>
        ${pin(3, 'Graceful offline-LAN error callout shown if peer leaves Wi-Fi before download completes.', 'top:-9px;right:8px', true)}
      </div>
    </div>
  `, [
    'Undownloaded LAN video shows cover thumbnail, metadata card, "Only available on same LAN" hint, and prominent Download (64.2 MB) CTA.',
    'Includes the offline-LAN error callout example when the source peer is no longer reachable on Wi-Fi.',
  ])

  // 02c — Video Detail — Downloading
  window.SCREENS['ios-video-downloading'] = () => wrapPhone(`
    ${iosNav('demo.mp4', { back: true, rightIcon: 'trash' })}
    <div class="ios-scroll">
      <div class="ios-video-stage">
        <div class="ios-video-top">
          <span class="ios-video-pill">${ico('laptop', 'xs')} MacBook Pro</span>
          <span class="ios-video-pill" style="background:rgba(10,132,255,0.85)">Downloading · 62%</span>
        </div>
        <div class="ios-play-orb" style="background:rgba(0,0,0,0.45)">${ico('download', 'lg')}</div>
        <div style="position:absolute;bottom:10px;left:10px;right:10px;display:flex;justify-content:space-between">
          <span class="ios-video-pill">1920×1080 · 0:42</span>
          <span class="ios-video-pill">E2EE · AES-256-GCM</span>
        </div>
      </div>

      <div class="ios-transfer-card">
        <div style="display:flex;align-items:center;justify-content:space-between">
          <span style="font-weight:650;font-size:13.5px;display:flex;align-items:center;gap:6px">
            ${ico('wifi', 'sm')} Downloading Video
          </span>
          <span class="lan-badge blue">62%</span>
        </div>
        <div class="lan-progress-track" style="height:8px">
          <div class="lan-progress-fill" style="width:62%"></div>
        </div>
        <div style="display:flex;align-items:center;justify-content:space-between;font-size:11.5px;color:var(--ios-sub);font-variant-numeric:tabular-nums">
          <span>39.8 / 64.2 MB · 62% · LAN Direct</span>
          <span>~1s left</span>
        </div>
        ${pin(1, 'Live linear progress bar streams chunks directly into the local 500 MB LRU cache with byte/percentage readout.', 'top:-10px;right:8px', true)}
      </div>

      <div class="ios-card">
        <div class="ios-kv"><span class="ios-kv-k">Peer</span><span class="ios-kv-v">MacBook Pro (192.168.1.18)</span></div>
        <div class="ios-kv"><span class="ios-kv-k">Speed</span><span class="ios-kv-v">24.6 MB/s · Direct TCP</span></div>
        <div class="ios-kv"><span class="ios-kv-k">Integrity</span><span class="ios-kv-v">SHA-256 verified on finish</span></div>
      </div>

      <div class="ios-cta danger" style="margin-top:auto">
        ${ico('x', 'sm')}
        <span>Cancel Download</span>
        ${pin(2, 'Cancel aborts the LAN stream immediately and removes the partial temporary file.', 'top:-10px;right:8px', true)}
      </div>
    </div>
  `, [
    'Live linear progress bar reports 39.8 / 64.2 MB · 62% · LAN Direct with estimated remaining time and throughput.',
    'Prominent Cancel button aborts transfer cleanly and discards partial cache chunks.',
  ])

  // 02d — Video Detail — Downloaded
  window.SCREENS['ios-video-downloaded'] = () => wrapPhone(`
    ${iosNav('demo.mp4', { back: true, rightIcon: 'trash' })}
    <div class="ios-scroll">
      <div class="ios-video-stage">
        <div class="ios-video-top">
          <span class="ios-video-pill">${ico('check', 'xs')} Cached locally</span>
          <span class="ios-video-pill">${ico('volume', 'xs')} 1080p</span>
        </div>
        <div class="ios-play-orb">${ico('pause', 'md')}</div>
        <div class="ios-player-bar">
          ${ico('pause', 'xs')}
          <span>0:18</span>
          <div class="ios-scrubber"><div class="ios-scrubber-fill"></div></div>
          <span>0:42</span>
        </div>
        ${pin(1, 'Inline AVPlayer frame with play/pause and scrubber controls once downloaded locally.', 'top:42px;right:10px', true)}
      </div>

      <div class="ios-cta primary">
        ${ico('photos', 'sm')}
        <span>Save to Photos</span>
        ${pin(2, 'Primary action exports downloaded video directly to the iOS Photos library.', 'top:-10px;right:8px', true)}
      </div>

      <div class="ios-cta">
        ${ico('share', 'sm')}
        <span>Share / Save to Files</span>
      </div>

      <div class="ios-card">
        <div class="ios-kv"><span class="ios-kv-k">File</span><span class="ios-kv-v">demo.mp4 · 64.2 MB</span></div>
        <div class="ios-kv"><span class="ios-kv-k">Received from</span><span class="ios-kv-v">MacBook Pro · LAN Direct</span></div>
      </div>

      <div class="ios-cache-bar" style="margin-top:auto">
        <span style="display:flex;align-items:center;gap:6px">
          ${ico('hardDrive', 'sm')}
          <span><strong>500 MB LRU cache</strong> · 184 / 500 MB used</span>
        </span>
        <span class="lan-badge muted">Auto-evict</span>
        ${pin(3, 'Downloaded LAN media lives in a bounded 500 MB LRU cache; oldest files evict automatically.', 'top:-10px;right:8px', true)}
      </div>
    </div>
  `, [
    'Downloaded state switches the cover into an inline video player with play/pause and scrubber controls.',
    'Provides prominent Save to Photos, Share / Save to Files, and a 500 MB LRU cache usage indicator.',
  ])

  // 02e — iOS → Mac Upload (4–100 MB)
  window.SCREENS['ios-upload-lan'] = () => wrapPhone(`
    ${iosNav('Send to Mac', { back: true, rightIcon: 'wifi' })}
    <div class="ios-scroll">
      <div class="ios-video-stage uploading">
        <div class="ios-video-top">
          <span class="ios-video-pill">${ico('phone', 'xs')} Screen Recording</span>
          <span class="ios-video-pill">0:31 · 52.0 MB</span>
        </div>
        <div class="ios-play-orb" style="background:rgba(0,0,0,0.45)">${ico('upload', 'lg')}</div>
        <div style="position:absolute;bottom:10px;left:10px;right:10px;display:flex;justify-content:space-between">
          <span class="ios-video-pill">RPReplay_Final.mp4</span>
          <span class="ios-video-pill">1179×2556</span>
        </div>
      </div>

      <div class="ios-transfer-card">
        <div class="ios-route-strip">
          <span style="display:flex;align-items:center;gap:5px;font-weight:600">
            ${ico('phone', 'sm')} This iPhone
          </span>
          <span class="lan-badge teal">${ico('wifi', 'xs')} LAN Direct</span>
          <span style="display:flex;align-items:center;gap:5px;font-weight:600">
            ${ico('laptop', 'sm')} MacBook Pro
          </span>
        </div>

        <div style="display:flex;align-items:center;justify-content:space-between">
          <span style="font-weight:650;font-size:13.5px;color:var(--lan-blue)">Uploading over LAN · 74%</span>
          <span style="font-size:11.5px;color:var(--ios-sub);font-variant-numeric:tabular-nums">38.5 / 52.0 MB</span>
        </div>
        <div class="lan-progress-track" style="height:8px">
          <div class="lan-progress-fill green" style="width:74%"></div>
        </div>
        <div style="display:flex;align-items:center;justify-content:space-between;font-size:11px;color:var(--ios-sub)">
          <span>Encrypted stream · 4–100 MB LAN lane</span>
          <span>28.4 MB/s</span>
        </div>
        ${pin(1, 'iOS → Mac uploads between 4 MB and 100 MB stream directly over LAN with live progress (74%).', 'top:-10px;right:8px', true)}
      </div>

      <div class="ios-callout muted">
        ${ico('laptop', 'sm')}
        <span>Will appear in <strong>MacBook Pro ⌘⇧V</strong> history immediately when transfer finishes.</span>
      </div>

      <div class="ios-cta danger" style="margin-top:auto">
        ${ico('x', 'sm')}
        <span>Cancel Upload</span>
        ${pin(2, 'Canceling stops the LAN stream and prevents a partial entry from committing on Mac.', 'top:-10px;right:8px', true)}
      </div>
    </div>
  `, [
    'Sending a 52 MB iPhone screen recording to MacBook Pro over LAN Direct with live progress bar (Uploading over LAN · 74%).',
    'Shows source → target LAN Direct route strip, throughput, encrypted stream note, and Cancel Upload button.',
  ])
})()
