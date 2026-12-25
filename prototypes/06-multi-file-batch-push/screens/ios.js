// iOS screens for Multi-Photo & File Batch Sync layout board.
(function () {
  const { pin, collage, phone } = window.BATCH

  window.SCREENS['ios-confirm'] = () => phone(`
    <div class="ios-sheet">
      <div class="ios-row" style="position:relative">
        <span class="b-btn sm">Cancel</span>
        <strong style="font-size:14px">Send 5 items to Mac</strong>
        <span class="b-badge blue">E2EE</span>
        ${pin(1, 'Pre-flight filters directories, >100 MB, and >4 MB off-LAN before computing batch_total.', 'top:-6px;right:48px', true)}
      </div>
      <div class="ios-grid" style="position:relative">
        <div class="ios-thumb" style="background:linear-gradient(135deg,#38bdf8,#2563eb)">
          <span class="rm">×</span><span>IMG_1021.jpg</span><span>2.1 MB</span>
        </div>
        <div class="ios-thumb" style="background:linear-gradient(135deg,#f472b6,#db2777)">
          <span class="rm">×</span><span>IMG_1022.jpg</span><span>1.8 MB</span>
        </div>
        <div class="ios-thumb" style="background:linear-gradient(135deg,#fb923c,#ea580c)">
          <span class="rm">×</span><span class="b-badge teal" style="width:fit-content">LAN</span><span>Clip.mov · 24 MB</span>
        </div>
        <div class="ios-thumb" style="background:linear-gradient(135deg,#6366f1,#4338ca)">
          <span class="rm">×</span><span>Deck.pdf</span><span>3.2 MB</span>
        </div>
        <div class="ios-thumb" style="background:linear-gradient(135deg,#34d399,#059669)">
          <span class="rm">×</span><span>Receipt.png</span><span>0.9 MB</span>
        </div>
        ${pin(2, 'Tap × on any tile to remove it before sending; max 20 items per batch.', 'bottom:-8px;left:4px')}
      </div>
      <div class="ios-card" style="background:var(--b-amber-soft);border-color:transparent;padding:8px 10px">
        <div style="font-size:11px;color:var(--b-amber);font-weight:600">Skipped 1 item (>100 MB): RawExport.mov (142 MB)</div>
      </div>
      <div class="ios-row" style="font-size:12px;color:var(--dim)">
        <span>5 items · 32.0 MB total</span>
        <span>4 Relay/LAN · 1 LAN-only</span>
      </div>
      <div class="b-btn primary" style="width:100%;padding:11px">Broadcast 5 Items</div>
    </div>
  `, [
    'PhotosPicker(maxSelectionCount: 20) and fileImporter(allowsMultipleSelection: true) open this multi-item confirmation sheet.',
    'Mixed sizes route per item: ≤4 MiB inline, 4–100 MiB LAN-only blob.',
  ])

  window.SCREENS['ios-share-progress'] = () => phone(`
    <div style="flex:1;display:flex;align-items:center;justify-content:center;background:rgba(0,0,0,0.22);border-radius:18px;position:relative">
      <div class="ios-hud" style="position:relative">
        <span class="b-badge blue">Share Extension</span>
        <strong style="font-size:15px">Pushing 3 / 5…</strong>
        <div style="font-size:12px;color:var(--dim)">Clip.mov (24 MB · LAN direct)</div>
        <div class="b-prog-track"><div class="b-prog-fill" style="width:60%"></div></div>
        <div class="ios-row" style="width:100%;font-size:11px;color:var(--dim)">
          <span>2 sent · 1 skipped</span>
          <span class="b-btn sm danger">Cancel</span>
        </div>
        ${pin(1, 'Zero confirmation friction in Share Extension: streams sequentially with shared batch_id and shows summary toast.', 'top:10px;right:10px', true)}
      </div>
    </div>
  `, [
    'Share Extension extracts up to 20 shared images/files without touching UIPasteboard.',
    'Cancelling mid-batch keeps already-sent items intact on receivers (e.g. 2/5).',
  ])

  window.SCREENS['ios-history-batch'] = () => phone(`
    <div class="ios-row">
      <strong style="font-size:18px">History</strong>
      <span class="b-badge green">LAN Connected</span>
    </div>
    <div class="ios-card" style="position:relative">
      <div class="ios-row">
        <div style="display:flex;align-items:center;gap:10px">
          ${collage('+2')}
          <div>
            <div style="font-weight:650;font-size:13.5px">5 items · 32.0 MB</div>
            <div style="font-size:11px;color:var(--dim)">MacBook Pro · 2m ago · 1 LAN-only</div>
          </div>
        </div>
        <span class="b-btn sm primary">Save All</span>
      </div>
      ${pin(1, 'Items sharing batch_id fold into one collage card. Pure media saves to Photos; mixed batches open Files/Share.', 'top:8px;right:8px', true)}
    </div>
    <div class="ios-card">
      <div style="font-size:12.5px;font-weight:500">https://airclipboard.dev/docs</div>
      <div style="font-size:11px;color:var(--dim)">MacBook Pro · 14m ago</div>
    </div>
    <div class="ios-sheet" style="flex:1">
      <div class="ios-row">
        <strong style="font-size:13.5px">Batch Detail (5 items)</strong>
        <span class="b-btn sm primary">Save All to Photos</span>
      </div>
      <div class="ios-grid">
        <div class="ios-thumb" style="background:linear-gradient(135deg,#38bdf8,#2563eb)"><span>IMG_1021</span><span>2.1 MB</span></div>
        <div class="ios-thumb" style="background:linear-gradient(135deg,#f472b6,#db2777)"><span>IMG_1022</span><span>1.8 MB</span></div>
        <div class="ios-thumb" style="background:linear-gradient(135deg,#fb923c,#ea580c)"><span class="b-badge teal" style="width:fit-content">LAN ↓</span><span>Clip.mov</span></div>
      </div>
      <div style="font-size:11px;color:var(--dim)">Tap any item to preview, copy, save, or delete individually.</div>
    </div>
  `, [
    'Batch Detail Sheet auto-fetches undownloaded LAN-only blobs when tapping Save All.',
  ])
})()
