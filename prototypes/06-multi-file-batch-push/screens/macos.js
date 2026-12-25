// macOS screens for Multi-Photo & File Batch Sync layout board.
(function () {
  const { pin, notes, collage } = window.BATCH

  window.SCREENS['mac-history-batch'] = () => `
    <div class="mac-panel">
      <div class="mac-bar">
        <span style="color:var(--dim)">🔍 Search clipboard history…</span>
        <span class="b-badge green">Personal · LAN</span>
      </div>
      <div class="mac-split">
        <div class="mac-list">
          <div class="mac-item sel">
            ${collage('+2')}
            <div style="min-width:0;flex:1">
              <div style="font-weight:650;font-size:12.5px">5 items · 32.0 MB</div>
              <div style="font-size:11px;color:var(--dim)">iPhone 16 · Just now</div>
            </div>
            ${pin(1, 'Single aggregated row per batch_id; 1 summary notification instead of 5.', 'top:4px;right:4px', true)}
          </div>
          <div class="mac-item">
            ${collage('')}
            <div style="min-width:0;flex:1">
              <div style="font-weight:600;font-size:12px">3 local files (Finder ⌘C)</div>
              <div style="font-size:10.5px;color:var(--dim)">Local · Not broadcast yet</div>
            </div>
          </div>
          <div class="mac-item">
            <div style="font-size:12px;color:var(--dim)">SELECT * FROM clips LIMIT 50;</div>
          </div>
        </div>
        <div class="mac-preview" style="position:relative">
          <div class="ios-row">
            <div>
              <strong style="font-size:13.5px">5 items from iPhone 16</strong>
              <div style="font-size:11px;color:var(--dim)">32.0 MB · 4 ready · 1 LAN-only</div>
            </div>
            <div style="display:flex;gap:6px">
              <span class="b-btn sm">Copy All ⌘C</span>
              <span class="b-btn sm primary">Save All</span>
            </div>
          </div>
          <div class="mac-grid">
            <div class="mac-tile"><div class="thumb" style="background:linear-gradient(135deg,#38bdf8,#2563eb)">2.1 MB</div><span>IMG_1021.jpg</span></div>
            <div class="mac-tile"><div class="thumb" style="background:linear-gradient(135deg,#f472b6,#db2777)">1.8 MB</div><span>IMG_1022.jpg</span></div>
            <div class="mac-tile"><div class="thumb" style="background:linear-gradient(135deg,#fb923c,#ea580c)">LAN · 24 MB</div><span>Clip.mov</span></div>
            <div class="mac-tile"><div class="thumb" style="background:linear-gradient(135deg,#6366f1,#4338ca)">PDF · 3.2 MB</div><span>Deck.pdf</span></div>
            <div class="mac-tile"><div class="thumb" style="background:linear-gradient(135deg,#34d399,#059669)">0.9 MB</div><span>Receipt.png</span></div>
          </div>
          ${pin(2, 'Save All writes ≥2 files into ~/Downloads/AirClipboard-YYYYMMDD-HHMM/ and auto-fetches LAN-only items.', 'bottom:14px;right:14px', true)}
          <div style="margin-top:auto;font-size:11px;color:var(--dim)">Click any tile to Quick Look, save, copy, or delete individually.</div>
        </div>
      </div>
    </div>
  ` + notes([
    'Finder ⌘C of multiple files creates a local batch item without auto-pushing; click Broadcast ⌘⏎ to send.',
    'Copy All writes multi-file NSURLs to NSPasteboard (with internal marker) for instant ⌘V into Finder/Slack.',
  ])

  window.SCREENS['mac-popover-drop'] = () => `
    <div class="mac-popover" style="position:relative">
      <div class="ios-row">
        <strong style="font-size:13px">Personal · Connected</strong>
        <span class="b-badge blue">⌘⇧V History</span>
      </div>
      <div class="drop-zone" style="position:relative">
        Drop 4 files to broadcast to Personal (18.4 MB)
        ${pin(1, 'Dropping multiple files onto the menu bar popover or History Panel pre-flights and broadcasts as a batch.', 'top:-8px;right:8px', true)}
      </div>
      <div class="ios-card" style="padding:10px">
        <div class="ios-row">
          <strong style="font-size:12px">Broadcasting 2 / 4…</strong>
          <span class="b-btn sm danger">Cancel</span>
        </div>
        <div class="b-prog-track"><div class="b-prog-fill green" style="width:50%"></div></div>
        <div style="font-size:11px;color:var(--dim)">Uploading report.pdf (LAN direct)</div>
      </div>
      <div class="mac-item" style="background:var(--b-surface)">
        ${collage('+2')}
        <div style="flex:1">
          <div style="font-weight:600;font-size:12px">5 items · 32.0 MB</div>
          <div style="font-size:10.5px;color:var(--dim)">iPhone 16 · 2m ago</div>
        </div>
        <span class="b-btn sm primary">Save All</span>
      </div>
    </div>
  ` + notes([
    'Popover shows both live drag-drop batch upload progress and aggregated recent batch cards.',
  ])
})()
