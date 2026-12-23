// Thin manifest for AirClipboard Video & File LAN Sync (100 MB) layout board.
(function () {
  window.ROWS = [
    {
      no: '01',
      title: 'macOS ⌘⇧V Panel (740×480)',
      group: 'macOS · Floating History Panel · 100 MB LAN Sync',
      notes: [
        '740×480 SwiftUI ultraThickMaterial floating panel: 310 px left list + right preview pane + metadata strip + action bar.',
        'Local files 4–100 MB stay LAN-eligible with Broadcast ⌘⏎ enabled; files >100 MB stay local only with an inline limit notice.',
        'Remote LAN items arrive with cover thumbnail + LAN only badge and download on demand with 62% · Cancel progress.',
      ],
      states: [
        { id: 'mac-video-local', label: 'Video Selected (Local, 64 MB)' },
        { id: 'mac-archive-synced', label: 'Archive / File (Synced, 18 MB)' },
        { id: 'mac-oversized', label: 'Oversized (>100 MB, Local)' },
        { id: 'mac-missing', label: 'Source File Missing (Local)' },
        { id: 'mac-remote-lan', label: 'Remote LAN (Undownloaded & 62%)' },
      ],
    },
    {
      no: '02',
      title: 'iOS App (iPhone 14 Pro)',
      group: 'iOS · Liquid Glass & Grouped Cards · 100 MB LAN Sync',
      notes: [
        'Unified history list mixes text, image, video (thumbnail + 0:42 + LAN + cloud icon), and archive (.zip + LAN).',
        'Large LAN media (>4 MB, ≤100 MB) downloads on demand into a 500 MB LRU cache with inline playback & Save to Photos.',
        'iOS → Mac uploads (4–100 MB) stream directly over LAN with live progress and instant delivery to macOS ⌘⇧V.',
      ],
      states: [
        { id: 'ios-history', label: 'History List' },
        { id: 'ios-video-undownloaded', label: 'Video Detail — Undownloaded (LAN)' },
        { id: 'ios-video-downloading', label: 'Video Detail — Downloading (62%)' },
        { id: 'ios-video-downloaded', label: 'Video Detail — Downloaded' },
        { id: 'ios-upload-lan', label: 'iOS → Mac Upload (52 MB · 74%)' },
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
      name: '100 MB LAN Video & File Sync',
      concept: 'End-to-end encrypted peer-to-peer LAN transfers (4–100 MB) across macOS ⌘⇧V and iOS with on-demand download and 500 MB LRU cache.',
      traits: [
        'macOS 740×480 floating panel · 5 states side by side',
        'iOS iPhone 14 Pro Liquid Glass · 5 states side by side',
        'Supports light & dark mode (T) and inline notes (N)',
      ],
      cls: 'v-lan',
      meta: 'macOS 740×480 · iOS 393×852 pt',
      screens: allScreens,
    },
  ]
})()
