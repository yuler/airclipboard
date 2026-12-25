// Linux Omarchy plugin & CLI screens for Multi-Photo & File Batch Sync layout board.
(function () {
  const { pin, notes } = window.BATCH

  window.SCREENS['linux-omarchy'] = () => `
    <div class="omarchy-panel">
      <div class="omarchy-head">
        <span>AirClipboard · Personal · LAN</span>
        <span style="color:#38bdf8">50 items</span>
      </div>
      <div class="omarchy-body">
        <div class="omarchy-left">
          <div class="omarchy-row sel" style="position:relative">
            <div style="font-weight:700">📦 5 files · 32.0 MB</div>
            <div style="color:#94a3b8;font-size:11px">iPhone 16 · 2m ago</div>
            ${pin(1, 'Collapsed batch row in Omarchy History Overlay. Enter expands individual files.', 'top:6px;right:6px', true)}
          </div>
          <div class="omarchy-row">
            <div>📦 3 local files (uri-list)</div>
            <div style="color:#94a3b8;font-size:11px">Local · Enter to broadcast</div>
          </div>
          <div class="omarchy-row">
            <div>curl -s https://relay/healthz</div>
            <div style="color:#94a3b8;font-size:11px">MacBook Pro · 11m ago</div>
          </div>
        </div>
        <div class="omarchy-right" style="position:relative">
          <div style="display:flex;justify-content:space-between;align-items:center">
            <strong>Batch · 5 files (32.0 MB)</strong>
            <span class="b-badge teal">1 LAN-only</span>
          </div>
          <div style="display:flex;flex-direction:column;gap:5px;font-size:11.5px">
            <div>[1/5] IMG_1021.jpg · 2.1 MB · ready</div>
            <div>[2/5] IMG_1022.jpg · 1.8 MB · ready</div>
            <div>[3/5] Clip.mov · 24.0 MB · LAN blob</div>
            <div>[4/5] Deck.pdf · 3.2 MB · ready</div>
            <div>[5/5] Receipt.png · 0.9 MB · ready</div>
          </div>
          ${pin(2, 'Press s to Save All into ~/Downloads/AirClipboard-YYYYMMDD-HHMM/, or c to copy text/uri-list to Wayland/X11 clipboard.', 'bottom:10px;right:10px', true)}
        </div>
      </div>
      <div class="omarchy-foot">
        <span>[Enter] Expand</span><span>[s] Save All</span><span>[c] Copy uri-list</span><span>[b] Broadcast</span>
      </div>
    </div>
  ` + notes([
    'Daemon detects Linux text/uri-list multi-file copy as a local batch without auto-pushing.',
    'Single desktop summary notification per batch_id.',
  ])

  window.SCREENS['cli-batch'] = () => `
    <div class="cli-term" style="position:relative">
      <div class="cli-head">CLI — airclipboard push &amp; pull (batch)</div>
      <div class="cli-body code"><span class="c-blue">$</span> airclipboard push --files ./photos/*.jpg ./Clip.mov ./folder
<span class="c-amber">skip</span> ./folder (directory not supported)
<span class="c-dim">Pre-flight: 4 valid files (28.8 MiB) · batch=b_9f3a1c</span>
<span class="c-green">[1/4]</span> Sent IMG_1021.jpg (2.1 MiB · lan)
<span class="c-green">[2/4]</span> Sent IMG_1022.jpg (1.8 MiB · lan)
<span class="c-green">[3/4]</span> Sent Clip.mov (24.0 MiB · lan_only blob)
<span class="c-green">[4/4]</span> Sent Receipt.png (0.9 MiB · lan)
Done: 4 sent, 1 skipped (batch_id=b_9f3a1c)

<span class="c-blue">$</span> airclipboard pull -o ./received
<span class="c-dim">Detected batch b_9f3a1c (4 items from iPhone 16)</span>
<span class="c-green">[1/4]</span> Saved ./received/IMG_1021.jpg
<span class="c-green">[2/4]</span> Saved ./received/IMG_1022.jpg
<span class="c-green">[3/4]</span> Downloaded LAN blob -> ./received/Clip.mov
<span class="c-green">[4/4]</span> Saved ./received/Receipt.png
Done: saved 4 files to ./received (use --latest for single item)</div>
      ${pin(1, 'Supports repeatable -f/--file and --files glob; pull fetches full batch by default and supports --latest.', 'top:36px;right:12px', true)}
    </div>
  ` + notes([
    'CLI push supports 4–100 MiB LAN-only blobs via daemon socket or direct endpoints.',
  ])
})()
