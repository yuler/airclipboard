// Manifest for AirClipboard · Omarchy Shell Redesign v3 (Tokyo Night · Top-Right Corner ? Badges).
;(function () {
  window.ROWS = [
    {
      id: 'bar-panel',
      no: '01',
      title: 'Bar 主面板与分组切换',
      group: 'Bar Widget · KeyboardPanel',
      notes: [
        '默认 100% 干净零角标；按 ? 键（01b）在所有映射按钮/行右上角浮现快捷键角标，原左侧 SVG 图标纹丝不动。',
        '键位：b = Broadcast，Space（␣）= Pause/Resume，底部仅留无按钮的全局导航键（Tab / Esc / ?）。',
      ],
      states: [
        { id: 'bar-default', label: '默认干净态' },
        { id: 'bar-hkd', label: '? 角标开启态' },
        { id: 'bar-groups', label: '分组展开态' },
      ],
    },
    {
      id: 'history-overlay',
      no: '02',
      title: '全局共享历史 Overlay',
      group: 'Global Overlay · New',
      notes: [
        '独立 Omarchy Overlay（manifest kinds 新增 "overlay"），左列表 + 右全文预览分栏。',
        '按 ? 键（02b）在搜索/过滤/列表/动作按钮右上角浮现角标，底部精简为 ↑↓/jk、Esc、?。',
      ],
      states: [
        { id: 'overlay-default', label: '默认干净态' },
        { id: 'overlay-hkd', label: '? 角标开启态' },
      ],
    },
    {
      id: 'settings',
      no: '03',
      title: '设置（General / Network）',
      group: 'Sub-views · KeyboardPanel',
      notes: [
        '单行返回头 + 原生扁平控件，全量接入 ? 快捷键提示（1/2 切 Tab、r 重启、c 复制绑定、t 测试 Relay、↑↓+Space 切开关）。',
      ],
      states: [
        { id: 'settings-general', label: 'General · 默认' },
        { id: 'settings-general-hkd', label: 'General · ? 开启' },
        { id: 'settings-network', label: 'Network · ? 开启' },
      ],
    },
    {
      id: 'pair-qr',
      no: '04',
      title: '配对邀请 QR',
      notes: [
        '居中大 QR 方便手机扫码，统一左上角 ← 返回导航，支持 c 复制 URI、Shift+R 重置密钥（二次确认）。',
      ],
      states: [
        { id: 'pair-default', label: '默认干净态' },
        { id: 'pair-hkd', label: '? 角标开启态' },
      ],
    },
    {
      id: 'guest-share',
      no: '05',
      title: '访客临时分享',
      notes: [
        '居中大 QR + 下划线模式 Tab + 顶部实时倒计时进度条，支持 1/2 切模式、c 复制链接、x 结束会话。',
      ],
      states: [
        { id: 'guest-default', label: '默认干净态' },
        { id: 'guest-hkd', label: '? 角标开启态' },
      ],
    },
  ]

  function wireScreens() {
    const map = {}
    window.ROWS.forEach(row => {
      if (row.states) {
        row.states.forEach(st => {
          map[st.id] = () => window.SCREENS[st.id]()
        })
      } else {
        map[row.id] = () => window.SCREENS[row.id]()
      }
    })
    return map
  }

  window.VARIANTS = [
    {
      name: 'Omarchy · Tokyo Night（定稿设计 v3）',
      concept: 'Omarchy 原生极简视觉 + 分栏全文预览 + 右上角零抖动 ? 快捷键角标。',
      traits: [
        '严格跟随系统主题 Tokyo Night（#1a1b26 / #24283b / #292e42 / #7aa2f7 / #9ece6a）',
        '全量标准 Lucide SVG 图标，? 开启时角标浮于右上角，绝不替换或挤压原图标',
        'b = Broadcast、Space = Pause/Resume 无冲突；底部提示条仅保留无按钮导航键',
        'Bar / Overlay / Settings / Pair / Guest 全视图统一支持 ? 快捷键体系',
      ],
      cls: 'col-final',
      meta: 'Tokyo Night · v3',
      screens: wireScreens(),
    },
  ]
})()
