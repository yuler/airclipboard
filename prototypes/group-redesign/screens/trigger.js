// Row 02: 快捷广播与浮窗 / 扩展触发 (macOS Hotkey + Floating Panel vs iOS Control Center + Share Ext)
(function () {
  const { pin, notesList, macDesktop, historyRow } = window.UI

  function renderMac() {
    const inner = `
      <div class="mac-toast" style="position:relative">
        <span class="toast-ic">✓</span>
        <div>
          <strong>已广播到「个人组」</strong>
          <span>来自 MacBook Pro · 3 台设备 · ⌥⇧C</span>
        </div>
        ${pin(1, '日常在任意 App 复制后按 ⌥⇧C 确认广播，顶部弹出轻量反馈，不打断当前焦点', 'top:-8px;right:-8px', true)}
      </div>

      <div class="mac-panel" style="position:relative">
        <div class="panel-search">
          <span class="search-ic">⌕</span>
          <span class="search-ph">搜索「个人组」共享历史（按内容或设备名）…</span>
          <kbd class="kbd-chip">⌘⇧V</kbd>
          ${pin(2, '全局浮窗检索：只搜索当前组的共享历史，支持按设备名过滤', 'top:-10px;left:12px')}
        </div>
        <div class="h-list">
          ${historyRow({
            text: 'https://github.com/yuler/airclipboard/pull/54',
            dev: 'iPhone',
            time: '刚刚',
            active: true,
            pinHtml: pin(3, 'Enter 复制并自动粘贴，⌫ 全组广播删除，Esc 关闭浮窗', 'top:6px;right:8px', true),
          })}
          ${historyRow({
            text: '验证码 482910（5 分钟内有效）',
            dev: 'iPhone',
            time: '3 分钟前',
          })}
          ${historyRow({
            text: 'git worktree add -b feat/group .worktree/group origin/main',
            dev: 'MacBook Pro',
            time: '18 分钟前',
          })}
        </div>
        <div class="panel-hints">
          <span><kbd>↵</kbd> 粘贴</span>
          <span><kbd>⌘C</kbd> 仅复制</span>
          <span><kbd>⌫</kbd> 全组删除</span>
          <span><kbd>Tab</kbd> 切换组</span>
        </div>
      </div>`

    return (
      macDesktop(inner, { status: '个人组 · LAN' }) +
      notesList([
        '收到远端主动广播时默认自动写入系统剪贴板（可直接 ⌘V），同时写入共享历史顶部。',
        '浮窗快捷键 ⌘⇧V 用于回溯较早记录，支持键盘直达粘贴与全组删除。',
      ])
    )
  }

  function renderIos() {
    const html = `
      <div class="ios-split">
        <div class="ios-card-block" style="position:relative">
          <div class="block-label">控制中心 / Action Button / 轻点背面</div>
          <div class="cc-grid">
            <div class="cc-tile pri">
              <span class="cc-ic">↗</span>
              <strong>广播剪贴板</strong>
              <span>发送到「个人组」</span>
            </div>
            <div class="cc-tile">
              <span class="cc-ic">↙</span>
              <strong>复制组内最新</strong>
              <span>不切 App 取最新</span>
            </div>
          </div>
          ${pin(1, '后台快捷指令保留两个动作：广播剪贴板 + 复制组内最新一条，兼顾微信/浏览器内零切换取内容', 'top:-8px;right:8px', true)}
        </div>

        <div class="ios-card-block share-sheet" style="position:relative">
          <div class="block-label">Share Extension（修复兼容性）</div>
          <div class="share-pill">
            <span class="share-ok">✓</span>
            <strong>已广播到「个人组」</strong>
            <span class="share-preview">https://x.com/yuler/status/…</span>
            <span class="share-sub">LAN 直连 · 自动关闭</span>
          </div>
          ${pin(2, '修复原版仅用 loadTransferable 导致部分 App 误报 "Only text and links can be pushed."：依次回退 loadItem 与 attributedContentText', 'bottom:-10px;left:10px')}
        </div>
      </div>`

    return (
      BOARD.frame('phone', html) +
      notesList([
        '控制中心 / 快捷指令保留「广播剪贴板」和「复制组内最新」双动作，主界面保持无 Pull 极简。',
        'Share Extension 保持纯文本与链接范围，补齐 NSItemProvider 多种文本/URL 载入路径。',
      ])
    )
  }

  window.SCREENS['trigger'] = (v) => (v === 'mac' ? renderMac() : renderIos())
})()
