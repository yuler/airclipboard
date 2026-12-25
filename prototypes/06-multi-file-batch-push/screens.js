// Manifest for AirClipboard Multi-Photo & File Batch Sync layout board.
(function () {
  window.ROWS = [
    {
      no: '01',
      title: 'iOS App & Share Extension',
      group: 'iOS · Multi-Photo / Multi-File Send & Grouped History',
      notes: [
        'PhotosPicker (max 20) & FileImporter (multi-select) open a multi-item confirmation sheet with per-item removal and pre-flight validation.',
        'Share Extension stays zero-confirmation: pushes sequentially with shared batch_id and live progress.',
        'History folds batch items into a single collage card with one-tap Save All (Photos for pure media, Files/Share for mixed).',
      ],
      states: [
        { id: 'ios-confirm', label: 'App Multi-Select Confirm Sheet' },
        { id: 'ios-share-progress', label: 'Share Extension Progress (3/5)' },
        { id: 'ios-history-batch', label: 'Grouped History & Batch Detail' },
      ],
    },
    {
      no: '02',
      title: 'macOS Desktop (Panel & Popover)',
      group: 'macOS · Aggregated History, Finder ⌘C & Drag-Drop',
      notes: [
        'Finder multi-file ⌘C records as a local batch without auto-pushing; drag-drop onto popover/panel triggers batch broadcast directly.',
        'Receiving a batch emits 1 summary notification and folds into a collage row with Save All (subfolder in Downloads) & Copy All (multi-file NSURLs).',
      ],
      states: [
        { id: 'mac-history-batch', label: 'History Panel (720×460) — Batch Grid' },
        { id: 'mac-popover-drop', label: 'Menu Bar Popover — Drag-Drop & Progress' },
      ],
    },
    {
      no: '03',
      title: 'Linux Omarchy & CLI',
      group: 'Linux Omarchy Shell + Go CLI (push --files / pull)',
      notes: [
        'Linux daemon parses text/uri-list multi-file copy as local batch; Omarchy overlay folds batches with [s] Save All and [c] Copy uri-list.',
        'CLI push supports repeatable -f/--file, --files glob, and 4–100 MiB LAN-only blobs; pull fetches the full batch into -o/--out by default.',
      ],
      states: [
        { id: 'linux-omarchy', label: 'Omarchy History Overlay (Batch)' },
        { id: 'cli-batch', label: 'CLI push --files & pull -o' },
      ],
    },
  ]

  const allScreens = {}
  for (const r of window.ROWS) {
    for (const s of r.states) {
      allScreens[s.id] = () => window.SCREENS[s.id]()
    }
  }

  window.VARIANTS = [
    {
      name: 'Multi-Photo & File Batch Sync',
      concept: 'Sequential per-item E2EE payloads grouped by batch_id (max 20 items, ≤4 MiB inline / 4–100 MiB LAN-only) across iOS, macOS, Linux, and CLI.',
      traits: [
        'Pre-flight filtering before assigning batch_total',
        '1 summary notification + collage card + Save All',
        'Supports light & dark mode (T) and inline notes (N)',
      ],
      cls: 'v-batch',
      meta: 'iOS · macOS · Omarchy · CLI',
      screens: allScreens,
    },
  ]
})()
