// Thin manifest for AirClipboard iOS Redesign layout board (single-column multi-state).
(function () {
  window.ROWS = [
    {
      no: '01',
      title: '首页 · 广播卡片与历史',
      group: 'Home & Pairing · 首页核心流与配对空态',
      notes: [
        '顶栏移除右侧重复扫码按钮（仅留 Settings）；无设备时左侧胶囊直接变为 Scan QR',
        '顶部 Broadcast 卡片自动读取当前剪贴板（支持文本/图片/文件）并一键直发；未授权 Allow Paste 时降级为原生 PasteButton',
        'Routes 与 Allow Paste 迁入 Settings；首页底部只留轻量 Shortcuts 快捷触发入口',
      ],
      states: [
        { id: 'home-ready', label: '已授权自动读取' },
        { id: 'home-unverified', label: '未授权降级 / 多格式' },
        { id: 'home-unpaired', label: '无设备空态' },
      ],
    },
    {
      no: '02',
      title: '设备切换与广播确认',
      group: 'Home & Pairing · 首页核心流与配对空态',
      notes: [
        '左上角胶囊下拉菜单统一展示多设备实时状态（LAN/Relay/Offline）与 Scan New Device 入口',
        '广播确认 Sheet 支持文本、图片缩略图/尺寸与文件体积校验，用于 PasteButton 降级及富媒体发送前确认',
      ],
      states: [
        { id: 'switcher-menu', label: '顶部设备切换菜单' },
        { id: 'broadcast-confirm', label: '广播确认 Sheet（图片/大文本）' },
      ],
    },
    {
      no: '03',
      title: 'History · Gmail 式交互',
      group: 'History & Live Receive · 持久化历史与实时接收',
      notes: [
        'Recent 更名为 History，去掉行内冗余 Copy/Star 按钮，顶部提供 All / Starred / Archived 筛选与搜索',
        'Gmail 式双向滑动：左滑 Archive + Delete，右滑 Star + Re-broadcast；点击整行展开 Detail Sheet',
        '支持触底分页加载（每页 20 条）与长按激活多选模式（液态玻璃批量 Star / Archive / Delete）',
      ],
      states: [
        { id: 'history-swipe', label: '滑动手势与分页加载' },
        { id: 'history-filtered', label: '标星 / 归档与液态玻璃顶栏' },
        { id: 'history-detail', label: '详情 Detail Sheet' },
        { id: 'history-selection', label: '长按多选模式' },
      ],
    },
    {
      no: '04',
      title: 'Settings · 路由与权限状态',
      group: 'Settings · 实时同步、路由诊断与权限',
      notes: [
        '新增 Live Receive 分区（WebSocket + LAN 实时同步、收到自动写入剪贴板开关）',
        'Allow Paste from Other Apps 移入 Settings，带 Not Verified / Configured 状态徽标、系统设置跳转与一键测试验证',
        'Routes（LAN / Tailscale / Relay + Test）整体迁入 Settings，保持首页简洁',
      ],
      states: [
        { id: 'settings-general', label: '实时同步与 Paste 状态' },
        { id: 'settings-routes', label: 'Routes 路由与诊断' },
      ],
    },
    {
      no: '05',
      title: 'Shortcuts 可视化引导',
      group: 'Onboarding · 快捷触发与权限向导',
      notes: [
        '用带脉冲微动画的 3 张步骤卡片取代原版晦涩纯文字，清晰引导 Control Center / Action Button / Back Tap 配置',
        'Allow Paste 引导直观模拟系统 Ask / Deny / Allow 选项，并支持 Test Paste Now 一键验证',
      ],
      states: [
        { id: 'shortcuts-guide', label: '可视化触发指南 Sheet' },
        { id: 'shortcuts-paste-check', label: 'Allow Paste 一步步验证' },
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
      name: 'iOS · Phone Redesign (v3)',
      concept: '以「一键广播 + Gmail 式持久历史 + 前台实时接收」为核心的极简 iOS 体验，低频路由与权限收拢进 Settings，快捷触发配可视化引导。',
      traits: [
        '顶栏去冗余：移除右侧重复扫码，无设备时左侧直接变为 Scan QR',
        'Live Broadcast 卡片自动预览文本/图片/文件一键广播，未授权优雅降级 PasteButton',
        'History 仿 Gmail：点击开详情 Sheet，左滑归档/删除，右滑标星/重发，支持 All/Starred/Archived',
        '前台 WebSocket + LAN 轮询兜底自动接收 PC 推送，默认自动写入 iPhone 剪贴板',
        'Routes & Allow Paste（带状态验证）迁入 Settings；Shortcuts 提供带动画图标的步骤指南',
      ],
      cls: 'v-ios',
      meta: 'iPhone · 390×844 pt',
      screens: allScreens,
    },
  ]
})()
