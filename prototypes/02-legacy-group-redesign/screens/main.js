// Row 01: 主界面 · 组内共享历史流 (macOS MenuBarExtra vs iOS HomeView)
(function () {
  const { pin, notesList, macDesktop, historyRow } = window.UI

  function renderMac() {
    const popover = `
      <div class="mac-popover">
        <div class="pop-head">
          <div class="grp-btn" style="position:relative">
            <i class="dot ok"></i>
            <span>个人组</span>
            <span class="chev">▾</span>
            ${pin(1, '多组切换器：一键切换个人组 / 公司组，各组密钥与历史完全隔离', 'top:-8px;left:-10px')}
          </div>
          <span class="route-pill">LAN + Relay</span>
          <div class="head-icons">
            <span class="ic-btn" title="邀请入组">⊞</span>
            <span class="ic-btn" title="设置">⚙</span>
          </div>
        </div>

        <div class="broadcast-bar" style="position:relative">
          <div class="bc-left">
            <span class="bc-icon">↗</span>
            <div class="bc-copy">
              <strong>广播当前剪贴板</strong>
              <span>仅在触发时发送到「个人组」</span>
            </div>
          </div>
          <kbd class="kbd-chip">⌥⇧C</kbd>
          ${pin(2, '双端统一主动广播：默认按快捷键确认发送，日常 ⌘C 不污染组内历史；已移除旧版 Push / Pull 与 Current from iPhone', 'top:-8px;right:-8px', true)}
        </div>

        <div class="sec-bar">
          <span>组内共享历史 · 3 台设备</span>
          <span class="link-danger" style="position:relative">
            清空全部
            ${pin(3, '清空全部：广播清空事件到组内所有设备，并清除 Relay 加密队列', 'top:-10px;right:-8px', true)}
          </span>
        </div>

        <div class="h-list">
          ${historyRow({
            text: 'https://github.com/yuler/airclipboard/pull/54',
            dev: 'iPhone',
            time: '刚刚',
            dedup: true,
            hover: true,
            pinHtml: pin(4, '纯组内共享历史：标明来源设备，相同内容自动去重置顶；点击即写入剪贴板并粘贴，右侧 ✕ 全组删除', 'top:6px;right:26px', true),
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
          ${historyRow({
            text: 'ssh yule@100.64.0.12 -p 2222',
            dev: 'Linux Desktop',
            time: '1 小时前',
          })}
        </div>

        <div class="pop-foot">
          <span class="foot-btn">⊞ 邀请入组</span>
          <span class="foot-btn">🔗 临时 Guest</span>
          <span class="foot-btn muted">浮窗检索 <kbd>⌘⇧V</kbd></span>
        </div>
      </div>`

    return (
      macDesktop(popover, { active: true, status: '个人组 · LAN' }) +
      notesList([
        '顶部为组切换器 + 路由徽标，彻底移除旧版 Current · from iPhone 卡片与 Push/Pull 双按钮。',
        '菜单栏直接展示「组内共享历史」，点击任意条即复制粘贴，不再拆成 Recent 与独立历史两套清单。',
      ])
    )
  }

  function renderIos() {
    const html = `
      <div class="ios-app">
        <div class="ios-nav">
          <div class="ios-grp-pill" style="position:relative">
            <i class="dot ok"></i>
            <span>个人组</span>
            <span class="chev">▾</span>
            ${pin(1, '组切换器取代旧版“单台电脑切换器”：所有设备在同一个组内互相广播', 'top:-8px;left:-6px')}
          </div>
          <div class="ios-nav-r">
            <span class="ios-ic">⊞</span>
            <span class="ios-ic">⚙</span>
          </div>
        </div>

        <div class="ios-bc-card" style="position:relative">
          <div class="ios-bc-text">
            <strong>广播剪贴板到「个人组」</strong>
            <span>读取当前剪贴板并广播给 3 台设备</span>
          </div>
          <span class="ios-bc-btn">广播 ↗</span>
          ${pin(2, '单一主动作（PasteButton 无粘贴权限弹窗）；去掉手动 Pull 按钮，打开 App 或下拉即自动同步组内历史', 'bottom:-10px;right:8px', true)}
        </div>

        <div class="ios-sec-head">
          <span>共享历史 · 已自动同步</span>
          <span class="link-danger">清空</span>
        </div>

        <div class="ios-list">
          ${historyRow(
            {
              text: 'https://github.com/yuler/airclipboard/pull/54',
              dev: 'iPhone',
              time: '刚刚',
              dedup: true,
            },
            { ios: true }
          )}
          ${historyRow(
            {
              text: 'git worktree add -b feat/group .worktree/group origin/main',
              dev: 'MacBook Pro',
              time: '18 分钟前',
              pinHtml: pin(3, '点击任意条目即复制到 iPhone 剪贴板（带轻触觉反馈）；左滑可全组广播删除', 'top:6px;right:6px', true),
            },
            { ios: true }
          )}
          ${historyRow(
            {
              text: '验证码 482910（5 分钟内有效）',
              dev: 'iPhone',
              time: '3 分钟前',
            },
            { ios: true }
          )}
          ${historyRow(
            {
              text: 'ssh yule@100.64.0.12 -p 2222',
              dev: 'Linux Desktop',
              time: '1 小时前',
            },
            { ios: true }
          )}
        </div>

        <div class="ios-sync-foot">
          <span>LAN 直连 · 12 ms</span>
          <span>Relay 队列 50 条 / 24h</span>
        </div>
      </div>`

    return (
      BOARD.frame('phone', html) +
      notesList([
        '打开 App 自动从局域网桌面端或 Relay 加密队列合并最新历史，去掉手动 Pull 按钮。',
        '保留顶部多组切换与单一「广播剪贴板」主按钮，心智与 macOS 完全对称。',
      ])
    )
  }

  window.SCREENS['main'] = (v) => (v === 'mac' ? renderMac() : renderIos())
})()
