// AirClipboard · Omarchy Unified Clipboard (Takeover of omarchy.clipboard)
;(function () {
  function qrHtml() {
    const bits = [
      1,1,1,0,1,
      1,0,1,1,0,
      1,1,1,0,1,
      0,1,0,1,1,
      1,0,1,1,1,
    ]
    return '<div class="om-qr">' + bits.map(b => `<i class="${b ? '' : 'w'}"></i>`).join('') + '</div>'
  }

  function renderUnifiedOverlay(opts) {
    const offline = !!opts.offline
    const guestMode = !!opts.guestMode

    const rows = [
      { pin: true, dir: 'local', text: 'ssh yule@100.64.0.12 -p 2222', tag: '', time: 'PIN', sel: false },
      { pin: false, dir: 'recv', text: 'https://www.youtube.com/watch?v=nPBJCDa0pms', tag: 'iPhone', time: '2m', sel: !offline },
      { pin: false, dir: 'local', text: 'omarchy-shell shell listPlugins', tag: '', time: '5m', sel: offline },
      { pin: false, dir: 'sent', text: 'Screenshot 2026-12-25.png', tag: 'LAN', time: '9m', sel: false },
      { pin: false, dir: 'local', text: 'git fetch origin main && git status', tag: '', time: '14m', sel: false },
      { pin: false, dir: 'recv', text: 'OTP: 482910 (expires in 5 min)', tag: 'MacBook', time: '21m', sel: false },
    ]

    const listHtml = rows.map(r => {
      const ico = r.pin
        ? '<span class="om-ico pin">★</span>'
        : r.dir === 'recv'
          ? '<span class="om-ico recv">↙</span>'
          : r.dir === 'sent'
            ? '<span class="om-ico sent">↑</span>'
            : '<span class="om-ico local">•</span>'
      const tag = (!offline && r.tag) ? `<span class="om-row-tag">${r.tag}</span>` : ''
      return `
        <div class="om-row ${r.sel ? 'sel' : ''} ${r.pin ? 'pinned' : ''}">
          ${ico}
          <span class="om-row-text">${r.text}</span>
          ${tag}
          <span class="om-row-time">${r.time}</span>
        </div>`
    }).join('')

    const previewBody = guestMode
      ? `
        <div class="om-guest-sheet">
          ${qrHtml()}
          <div class="om-guest-title">Read-Once Guest QR · 04:58</div>
          <div class="om-guest-url">https://relay.yuler.dev/guest#c=9f2a…&amp;m=r</div>
          <div class="om-actions">
            <span class="om-btn primary">Copy Link <kbd>C</kbd></span>
            <span class="om-btn">Back <kbd>Esc</kbd></span>
          </div>
        </div>`
      : offline
        ? `omarchy-shell shell listPlugins`
        : `https://www.youtube.com/watch?v=nPBJCDa0pms`

    const metaSrc = offline
      ? '<span class="om-meta-src local">Local clipboard</span>'
      : '<span class="om-meta-src">iPhone 16 Pro · LAN Direct</span>'

    const metaRight = offline ? '5m ago · 31 B' : '2m ago · 43 B'

    const pin1 = (!offline && !guestMode)
      ? '<button class="pin" style="top:8px;left:220px" data-note="完整 2px 边框包裹整个弹窗（含搜索栏），修复此前顶部边框错位问题。">1</button>'
      : ''
    const pin2 = (!offline && !guestMode)
      ? '<button class="pin" style="top:46px;left:320px" data-note="统一时间线四态筛选：All / Local / Received / Sent，同内容自动去重并保留跨设备来源角标。">2</button>'
      : ''
    const pin3 = (!offline && !guestMode)
      ? '<button class="pin-r" style="bottom:8px;right:16px" data-note="底部动作栏紧凑单行：Enter 直接粘贴、C 仅复制、P 静默推送、O 打开、G 转 Guest QR、S 置顶、D 删除。">3</button>'
      : ''

    return `
      <div class="om-modal">
        ${pin1}
        <div class="om-search">
          <span class="om-search-icon">⌕</span>
          <span class="om-search-ph">Filter clipboard history…</span>
          <div class="om-search-meta">
            ${offline ? '<span class="om-badge-offline">Offline · Local only</span>' : '<span>Personal · 42 items</span>'}
          </div>
        </div>
        ${pin2}
        <div class="om-filter">
          <div class="om-chips">
            <span class="om-chip on">All (42)</span>
            <span class="om-chip">Local (28)</span>
            <span class="om-chip ${offline ? 'dimmed' : ''}">Received (${offline ? 0 : 8})</span>
            <span class="om-chip ${offline ? 'dimmed' : ''}">Sent (${offline ? 0 : 6})</span>
          </div>
          <span class="om-clear">Clear all</span>
        </div>
        <div class="om-split">
          <div class="om-list">${listHtml}</div>
          <div class="om-preview">
            <div class="om-meta-bar">
              ${metaSrc}
              <span class="om-meta-dim">${metaRight}</span>
            </div>
            <div class="om-box">${previewBody}</div>
            <div class="om-actions">
              <span class="om-btn primary">Paste <kbd>↵</kbd></span>
              <span class="om-btn">Copy <kbd>C</kbd></span>
              <span class="om-btn ${offline ? 'disabled' : ''}">Broadcast <kbd>B</kbd></span>
              <span class="om-btn">Open <kbd>O</kbd></span>
              <span class="om-btn ${offline ? 'disabled' : ''}">Guest <kbd>G</kbd></span>
              <span class="om-btn">Pin <kbd>P</kbd></span>
              <span class="om-btn danger">Del <kbd>D</kbd></span>
              <span class="om-spacer"></span>
              <span class="om-btn">?</span>
            </div>
          </div>
        </div>
        <div class="om-footer">
          ${offline
            ? '<span>v0.4.2</span>'
            : '<span class="om-dev-pill">DEV</span><span>main@ca7a744*</span><span>↻</span>'}
        </div>
        ${pin3}
      </div>
    `
  }

  function renderSettingsTakeover(enabled) {
    return `
      <div class="om-modal is-settings">
        <div class="om-set-head">
          <span>← Settings · General</span>
          <span class="om-meta-dim">Omarchy</span>
        </div>
        <div class="om-set-body">
          <div class="om-toggle-row hi">
            <div>
              <div class="om-toggle-title">Take over system clipboard panel</div>
              <div class="om-toggle-sub">SUPER + CTRL + V opens AirClipboard unified history</div>
            </div>
            <div class="om-switch ${enabled ? 'on' : ''}"></div>
          </div>
          <div class="om-toggle-row">
            <div>
              <div class="om-toggle-title">Auto-write incoming to clipboard</div>
              <div class="om-toggle-sub">Write received items to system clipboard</div>
            </div>
            <div class="om-switch on"></div>
          </div>
          <div class="om-toggle-row">
            <div>
              <div class="om-toggle-title">Auto-broadcast local copies</div>
              <div class="om-toggle-sub">Push copied text to paired devices</div>
            </div>
            <div class="om-switch on"></div>
          </div>
          <div class="om-kbd-hint">
            ${enabled
              ? 'Active: SUPER + CTRL + V → AirClipboard Unified Overlay (omarchy.clipboard disabled, restored on uninstall).'
              : 'Native mode: SUPER + CTRL + V → Omarchy built-in clipboard panel. AirClipboard overlay still reachable from bar.'}
          </div>
        </div>
      </div>
    `
  }

  window.ROWS = [
    {
      id: 'unified-overlay',
      no: '01',
      title: '统一剪贴板 Overlay（SUPER + CTRL + V）',
      group: 'Omarchy · omarchy.clipboard Takeover',
      notes: [
        '通过 manifest.json clonedFrom: "omarchy.clipboard" 接管系统默认 SUPER + CTRL + V 快捷键。',
        '统一时间线合并 ~/.local/state/omarchy/clipboard-history.json 与 daemon.recent，去重保留来源设备角标与 Pin 置顶。',
        'Daemon 离线或未配对时静默降级为完整可用的本机剪贴板历史，不阻塞日常复制粘贴。',
      ],
      states: [
        { id: 'unified-default', label: 'All 混合时间线 + Pin' },
        { id: 'unified-guest', label: '按 G 单条转 Guest QR' },
        { id: 'unified-offline', label: 'Daemon 离线降级态' },
      ],
    },
    {
      id: 'settings-takeover',
      no: '02',
      title: '设置页 · 系统剪贴板接管开关',
      group: 'Settings · General Tab',
      notes: [
        '默认安装即接管 omarchy.clipboard；关闭开关时即时切回原生 Clipboard.qml，卸载插件时自动恢复 omarchy.clipboard。',
      ],
      states: [
        { id: 'takeover-on', label: '接管开启（默认）' },
        { id: 'takeover-off', label: '切回原生面板' },
      ],
    },
  ]

  window.VARIANTS = [
    {
      name: 'Omarchy · Unified Clipboard',
      concept: '接管 omarchy.clipboard 单入口，融合本机历史与 AirClipboard 跨设备同步、静默推送、Guest QR 与 Pin 置顶。',
      traits: [
        'Enter 直接粘贴到当前窗口，Ctrl+C 仅复制，P 静默推送（不污染剪贴板）',
        'O 快速打开 URL/文件，G 单条一键生成 read-once Guest 分享二维码，S 置顶收藏',
        '兼容 ~/.local/state/omarchy/clipboard-history.json，删除/清空双边联动零残留',
        'Daemon 离线时静默降级为本机历史面板，设置中可一键切回原生面板',
      ],
      cls: 'col-omarchy',
      meta: 'Omarchy · Tokyo Night',
      screens: {
        'unified-default': () => renderUnifiedOverlay({ offline: false, guestMode: false }),
        'unified-guest': () => renderUnifiedOverlay({ offline: false, guestMode: true }),
        'unified-offline': () => renderUnifiedOverlay({ offline: true, guestMode: false }),
        'takeover-on': () => renderSettingsTakeover(true),
        'takeover-off': () => renderSettingsTakeover(false),
      },
    },
  ]
})()
