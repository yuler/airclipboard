// Row 01 — macOS ⌘⇧V Floating Panel (740×480) · 5 States
(function () {
  const { ico, pin, wrapMac } = window.LAN

  function macChrome(listHTML, previewHTML, { filter = 'all', lanText = 'LAN Direct · 2 peers' } = {}) {
    return `
      <div class="mac-search">
        ${ico('search', 'sm')}
        <span class="mac-search-input">Search clipboard history…</span>
        <span class="mac-group-pill">
          <span class="mac-dot-green"></span>
          <span>Personal</span>
          ${ico('chevUD', 'xs')}
        </span>
      </div>
      <div class="mac-filters">
        <span class="mac-chip${filter === 'all' ? ' active' : ''}">All <kbd>⌘1</kbd></span>
        <span class="mac-chip${filter === 'local' ? ' active' : ''}">Local <kbd>⌘2</kbd></span>
        <span class="mac-chip${filter === 'group' ? ' active' : ''}">Group <kbd>⌘3</kbd></span>
        <span class="mac-filters-right">
          ${ico('wifi', 'xs')}
          <span>${lanText}</span>
        </span>
      </div>
      <div class="mac-split">
        <div class="mac-list">${listHTML}</div>
        <div class="mac-preview">${previewHTML}</div>
      </div>
      <div class="mac-footer">
        <div class="mac-footer-keys">
          <span><kbd>↑↓</kbd>Select</span>
          <span><kbd>⏎</kbd>Paste</span>
          <span><kbd>⌘⏎</kbd>Broadcast</span>
          <span><kbd>⌘O</kbd>Open</span>
          <span><kbd>⌫</kbd>Delete</span>
        </div>
        <span><kbd>Esc</kbd>Close</span>
      </div>
    `
  }

  function rowVideoLocal(selected, extraPin = '') {
    return `
      <div class="mac-row${selected ? ' selected' : ''}">
        <div class="mac-thumb video">
          ${ico('play', 'xs')}
          <span class="mac-dur-pill">0:42</span>
        </div>
        <div class="mac-row-body">
          <div class="mac-row-top">
            <span class="mac-row-title">demo-walkthrough.mp4</span>
            <span class="lan-badge teal">LAN</span>
          </div>
          <div class="mac-row-sub">64.2 MB · 0:42 · Local · 1m ago</div>
        </div>
        ${extraPin}
      </div>`
  }

  function rowArchiveSynced(selected, extraPin = '') {
    return `
      <div class="mac-row${selected ? ' selected' : ''}">
        <div class="mac-thumb file">${ico('archive', 'sm')}</div>
        <div class="mac-row-body">
          <div class="mac-row-top">
            <span class="mac-row-title">build-logs.zip</span>
            <span class="lan-badge teal">LAN</span>
          </div>
          <div class="mac-row-sub">18.4 MB · Synced · 5m ago</div>
        </div>
        ${extraPin}
      </div>`
  }

  function rowImage() {
    return `
      <div class="mac-row">
        <div class="mac-thumb image">${ico('image', 'sm')}</div>
        <div class="mac-row-body">
          <div class="mac-row-top">
            <span class="mac-row-title">design-board.png</span>
          </div>
          <div class="mac-row-sub">1800×1200 · 1.8 MB · 14m ago</div>
        </div>
      </div>`
  }

  function rowText() {
    return `
      <div class="mac-row">
        <div class="mac-thumb text">${ico('text', 'sm')}</div>
        <div class="mac-row-body">
          <div class="mac-row-top">
            <span class="mac-row-title">https://github.com/yuler/airclipboard</span>
          </div>
          <div class="mac-row-sub">Text · 38 chars · 22m ago</div>
        </div>
      </div>`
  }

  function rowOversized(selected, extraPin = '') {
    return `
      <div class="mac-row${selected ? ' selected' : ''}">
        <div class="mac-thumb file-warn">${ico('video', 'sm')}</div>
        <div class="mac-row-body">
          <div class="mac-row-top">
            <span class="mac-row-title">raw-footage.mov</span>
            <span class="lan-badge amber">&gt;100 MB</span>
          </div>
          <div class="mac-row-sub">148 MB · Local only · 2m ago</div>
        </div>
        ${extraPin}
      </div>`
  }

  function rowMissing(selected, extraPin = '') {
    return `
      <div class="mac-row dimmed${selected ? ' selected' : ''}">
        <div class="mac-thumb file-missing">${ico('fileX', 'sm')}</div>
        <div class="mac-row-body">
          <div class="mac-row-top">
            <span class="mac-row-title">export-draft.zip</span>
            <span class="lan-badge red">Missing</span>
          </div>
          <div class="mac-row-sub">42.1 MB · Local · 1h ago</div>
        </div>
        ${extraPin}
      </div>`
  }

  function rowRemoteLan(selected, extraPin = '') {
    return `
      <div class="mac-row${selected ? ' selected' : ''}">
        <div class="mac-thumb video-warm">
          ${ico('cloudDown', 'xs')}
          <span class="mac-dur-pill">0:42</span>
        </div>
        <div class="mac-row-body">
          <div class="mac-row-top">
            <span class="mac-row-title">screen-capture.mp4</span>
            <span class="lan-badge blue">LAN only</span>
          </div>
          <div class="mac-row-sub">iPhone 16 Pro · 64.2 MB · 62%</div>
        </div>
        ${extraPin}
      </div>`
  }

  // 01a — Video Selected (Local, 64 MB)
  window.SCREENS['mac-video-local'] = () => wrapMac(
    macChrome(
      rowVideoLocal(true, pin(1, 'Video row shows first-frame thumbnail, 0:42 duration pill, and LAN badge for 4–100 MB items.', 'top:-6px;right:4px', true)) +
      rowArchiveSynced(false) +
      rowImage() +
      rowText(),
      `
        <div class="mac-content">
          <div class="mac-video-cover">
            <div class="mac-cover-top">
              <span class="mac-cover-pill">${ico('video', 'xs')} demo-walkthrough.mp4</span>
              <span class="mac-cover-pill">H.264 · MP4</span>
            </div>
            <div class="mac-play-btn">${ico('play', 'md')}</div>
            <div class="mac-cover-bottom">
              <span class="mac-cover-pill">1920×1080 · 0:42 · 64.2 MB</span>
              <span class="mac-cover-pill">⌘O Quick Look</span>
            </div>
            ${pin(2, 'Large first-frame video cover with play overlay and resolution / duration / size readout.', 'top:36px;right:10px', true)}
          </div>
        </div>
        <div class="mac-meta-strip">
          <div class="mac-meta-left">
            <span class="lan-badge muted">Local only</span>
            <span>1920×1080 · 0:42 · 64.2 MB</span>
          </div>
          <span class="lan-badge teal">${ico('wifi', 'xs')} LAN eligible (≤100 MB)</span>
        </div>
        <div class="mac-actions">
          <span class="mac-btn primary">${ico('paste', 'sm')} Paste <kbd>⏎</kbd></span>
          <span class="mac-btn">${ico('send', 'sm')} Broadcast <kbd>⌘⏎</kbd>
            ${pin(3, 'Broadcast ⌘⏎ is enabled up to 100 MB and streams directly over LAN without hitting the cloud relay.', 'top:-11px;left:18px')}
          </span>
          <span class="mac-btn">${ico('open', 'sm')} Open <kbd>⌘O</kbd></span>
          <span class="mac-actions-spacer"></span>
          <span class="mac-btn danger">${ico('trash', 'sm')}</span>
        </div>
      `
    ),
    [
      'Left list mixes video (first-frame thumbnail + 0:42 badge + LAN pill), archive (.zip), image, and text rows.',
      'Right preview shows video cover + play overlay, 1920×1080 · 0:42 · 64.2 MB, Local only badge, Paste ⏎, enabled Broadcast ⌘⏎, and Open ⌘O.',
    ]
  )

  // 01b — Archive / File Selected (Synced, 18 MB)
  window.SCREENS['mac-archive-synced'] = () => wrapMac(
    macChrome(
      rowVideoLocal(false) +
      rowArchiveSynced(true, pin(1, 'Archive row uses file icon + LAN badge; synced items stay searchable in All & Group filters.', 'top:-6px;right:4px', true)) +
      rowImage() +
      rowText(),
      `
        <div class="mac-content">
          <div class="mac-file-hero">
            ${ico('archive', 'xl')}
          </div>
          <div class="mac-file-name">build-logs.zip</div>
          <div class="mac-file-meta">
            <span>ZIP Archive · 18.4 MB</span>
            <span>·</span>
            <span>~/Downloads/build-logs.zip</span>
          </div>
          <div style="display:flex;gap:6px;align-items:center;position:relative">
            <span class="lan-badge green">${ico('check', 'xs')} Synced · Personal</span>
            <span class="lan-badge teal">${ico('wifi', 'xs')} LAN</span>
            ${pin(2, 'Displays Synced · Personal status alongside LAN transport badge.', 'top:-10px;right:-26px', true)}
          </div>
          <span class="mac-btn" style="margin-top:2px">${ico('folder', 'sm')} Reveal in Finder</span>
        </div>
        <div class="mac-meta-strip">
          <div class="mac-meta-left">
            <span class="lan-badge green">Synced · Personal</span>
            <span>18.4 MB · Delivered to 2 LAN peers</span>
          </div>
          <span>5m ago</span>
        </div>
        <div class="mac-actions">
          <span class="mac-btn primary">${ico('paste', 'sm')} Paste <kbd>⏎</kbd></span>
          <span class="mac-btn">${ico('send', 'sm')} Re-broadcast <kbd>⌘⏎</kbd>
            ${pin(3, 'Already-synced files show Re-broadcast ⌘⏎ to re-announce over LAN to newly joined peers.', 'top:-11px;left:22px')}
          </span>
          <span class="mac-btn">${ico('folder', 'sm')} Reveal in Finder</span>
          <span class="mac-actions-spacer"></span>
          <span class="mac-btn danger">${ico('trash', 'sm')}</span>
        </div>
      `
    ),
    [
      'Archive (.zip) preview shows file icon, filename, size, path, Synced · Personal pill, and LAN badge.',
      'Primary actions offer Paste ⏎, Re-broadcast ⌘⏎, and Reveal in Finder.',
    ]
  )

  // 01c — Oversized File (>100 MB, Local)
  window.SCREENS['mac-oversized'] = () => wrapMac(
    macChrome(
      rowOversized(true, pin(1, 'Files above 100 MB stay in local history with an amber >100 MB warning pill.', 'top:-6px;right:4px', true)) +
      rowVideoLocal(false) +
      rowArchiveSynced(false) +
      rowImage(),
      `
        <div class="mac-content">
          <div class="mac-file-hero warn">${ico('video', 'xl')}</div>
          <div class="mac-file-name">raw-footage.mov</div>
          <div class="mac-file-meta">
            <span>QuickTime Movie · 148 MB</span>
            <span class="lan-badge amber">&gt;100 MB</span>
          </div>
          <div class="mac-notice warn">
            ${ico('warn', 'sm')}
            <span>Exceeds 100 MB LAN broadcast limit — stays local only</span>
            ${pin(2, 'Clear inline explanation why Broadcast ⌘⏎ is disabled while local Paste ⏎ remains available.', 'top:-9px;right:8px', true)}
          </div>
        </div>
        <div class="mac-meta-strip">
          <div class="mac-meta-left">
            <span class="lan-badge amber">&gt;100 MB</span>
            <span>Local only · 148 MB · 3840×2160</span>
          </div>
          <span>2m ago</span>
        </div>
        <div class="mac-actions">
          <span class="mac-btn primary">${ico('paste', 'sm')} Paste <kbd>⏎</kbd></span>
          <span class="mac-btn disabled">${ico('send', 'sm')} Broadcast <kbd>⌘⏎</kbd></span>
          ${pin(3, 'Broadcast ⌘⏎ is disabled for >100 MB files; Paste ⏎ stays enabled for local reuse.', 'top:-9px;left:134px')}
          <span class="mac-btn">${ico('open', 'sm')} Open <kbd>⌘O</kbd></span>
          <span class="mac-actions-spacer"></span>
          <span class="mac-btn danger">${ico('trash', 'sm')}</span>
        </div>
      `
    ),
    [
      'Oversized local files (>100 MB, e.g. raw-footage.mov · 148 MB) show an amber >100 MB pill and inline limit notice.',
      'Broadcast ⌘⏎ is disabled; Paste ⏎ and Open ⌘O remain enabled locally.',
    ]
  )

  // 01d — Source File Missing (Local)
  window.SCREENS['mac-missing'] = () => wrapMac(
    macChrome(
      rowMissing(true, pin(1, 'Missing source files render dimmed with a red Missing badge so broken history rows are obvious.', 'top:-6px;right:4px', true)) +
      rowVideoLocal(false) +
      rowArchiveSynced(false) +
      rowText(),
      `
        <div class="mac-content">
          <div class="mac-file-hero missing">${ico('fileX', 'xl')}</div>
          <div class="mac-file-name" style="opacity:0.65">export-draft.zip</div>
          <div class="mac-file-meta">
            <span>42.1 MB</span>
            <span class="lan-badge red">Missing</span>
          </div>
          <div class="mac-notice muted">
            ${ico('warn', 'sm')}
            <span>Original file was moved or deleted. History stores a path reference for local large files.</span>
            ${pin(2, 'Explains why content cannot be pasted or broadcast once the original file is gone.', 'top:-9px;right:8px', true)}
          </div>
        </div>
        <div class="mac-meta-strip">
          <div class="mac-meta-left">
            <span class="lan-badge red">Missing</span>
            <span>~/Desktop/export-draft.zip</span>
          </div>
          <span>1h ago</span>
        </div>
        <div class="mac-actions">
          <span class="mac-btn disabled">${ico('paste', 'sm')} Paste <kbd>⏎</kbd></span>
          <span class="mac-btn disabled">${ico('send', 'sm')} Broadcast <kbd>⌘⏎</kbd></span>
          <span class="mac-btn disabled">${ico('open', 'sm')} Open <kbd>⌘O</kbd></span>
          <span class="mac-actions-spacer"></span>
          <span class="mac-btn danger">${ico('trash', 'sm')} Delete
            ${pin(3, 'All playback/paste/broadcast actions are disabled except Delete to clean up the stale entry.', 'top:-11px;right:4px', true)}
          </span>
        </div>
      `
    ),
    [
      'Local large files are referenced by path; if moved or deleted, the row dims and shows a Missing badge.',
      'Preview explains "Original file was moved or deleted" and disables all actions except Delete.',
    ]
  )

  // 01e — Remote LAN File (Undownloaded & Downloading)
  window.SCREENS['mac-remote-lan'] = () => wrapMac(
    macChrome(
      rowRemoteLan(true, pin(1, 'Remote LAN metadata arrives immediately with thumbnail; full blob downloads on demand over LAN.', 'top:-6px;right:4px', true)) +
      rowVideoLocal(false) +
      rowArchiveSynced(false) +
      rowImage(),
      `
        <div class="mac-content" style="gap:8px;padding:11px 15px">
          <div class="mac-video-cover compact remote">
            <div class="mac-cover-top">
              <span class="mac-cover-pill">${ico('phone', 'xs')} iPhone 16 Pro</span>
              <span class="lan-badge blue" style="background:rgba(10,132,255,0.88);color:#fff">${ico('wifi', 'xs')} LAN only</span>
            </div>
            <div class="mac-play-btn" style="width:40px;height:40px">${ico('cloudDown', 'md')}</div>
            <div class="mac-cover-bottom">
              <span class="mac-cover-pill">screen-capture.mp4 · 0:42</span>
              <span class="mac-cover-pill">64.2 MB</span>
            </div>
          </div>

          <div class="mac-lan-transfer">
            <div class="mac-transfer-row">
              <span style="font-weight:600;display:flex;align-items:center;gap:5px">
                ${ico('wifi', 'sm')} Undownloaded CTA
              </span>
              <span class="mac-btn primary">${ico('download', 'xs')} Download over LAN</span>
              ${pin(2, 'Before download: prominent Download over LAN CTA pulls the encrypted stream directly from the sender peer.', 'top:-10px;right:6px', true)}
            </div>
            <div class="mac-transfer-divider"></div>
            <div style="display:flex;flex-direction:column;gap:5px;position:relative">
              <div class="mac-transfer-row">
                <span style="color:var(--lan-blue);font-weight:600">Downloading · 39.8 / 64.2 MB</span>
                <span style="display:flex;align-items:center;gap:7px">
                  <strong style="font-variant-numeric:tabular-nums">62%</strong>
                  <span class="mac-btn" style="height:22px;padding:0 8px;font-size:10.5px">${ico('x', 'xs')} Cancel</span>
                </span>
              </div>
              <div class="lan-progress-track">
                <div class="lan-progress-fill" style="width:62%"></div>
              </div>
              ${pin(3, 'While downloading: live linear progress bar (62%) with inline Cancel button.', 'bottom:-10px;left:8px')}
            </div>
          </div>
        </div>
        <div class="mac-meta-strip">
          <div class="mac-meta-left">
            <span class="lan-badge blue">LAN only</span>
            <span>From iPhone 16 Pro · 192.168.1.42</span>
          </div>
          <span>100 MB LAN limit</span>
        </div>
        <div class="mac-actions">
          <span class="mac-btn disabled">${ico('paste', 'sm')} Paste <kbd>⏎</kbd></span>
          <span class="mac-btn primary">${ico('download', 'sm')} Download over LAN</span>
          <span class="mac-actions-spacer"></span>
          <span class="mac-btn danger">${ico('trash', 'sm')}</span>
        </div>
      `
    ),
    [
      'Remote LAN items show a LAN only badge, video cover thumbnail, and sender peer info immediately.',
      'Displays both the on-demand Download over LAN CTA and the active 62% · Cancel downloading progress bar.',
    ]
  )
})()
