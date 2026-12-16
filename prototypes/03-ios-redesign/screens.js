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
        '底部固定搜索历史和快捷指令入口。未验证时在卡片显示快速测试。',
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
        'Recent 更名为 History，去掉行内冗余 Copy/Star 按钮，保留分类筛选和底部搜索',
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
      title: '设置 · 单行列表',
      group: 'Settings · 设置',
      notes: ['行内按钮直接切换，首项半填充圆图标表示跟随系统。', '路径地址、延迟和通道信息下沉到路由页。'],
      states: [
        { id: 'settings-general', label: '语言与主题均跟随系统' },
        { id: 'language', label: '简体中文 · 跟随系统' },
        { id: 'theme', label: 'English · 深色' },
        { id: 'settings-routes', label: '路由诊断' },
        { id: 'devices', label: '设备管理' },
      ],
    },
    {
      no: '05',
      title: '设置系统快捷指令',
      group: 'Shortcuts · 创建与使用',
      notes: ['首次先测试粘贴，随后在系统中创建指令。', '最后三屏任选其一。控制中心可跳过创建。'],
      states: [
        { id: 'shortcuts-paste-check', label: '① 粘贴权限' },
        { id: 'paste-system', label: '① 系统设置示意' },
        { id: 'shortcuts-create', label: '② 创建个人快捷指令' },
        { id: 'shortcuts-guide', label: '③ 轻点背面' },
        { id: 'action', label: '③ 操作按钮' },
        { id: 'center', label: '③ 控制中心' },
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
      name: 'AirClipboard · iOS v4',
      concept: '首页保留预览和历史，拇指可直接搜索或打开系统快捷指令指南。',
      traits: ['按 iPhone 14 Pro 尺寸绘制', '单行设置与独立诊断页', '引导展示中文文案，主界面展示英文文案'],
      cls: 'v-ios',
      meta: 'iPhone · 393×852 pt',
      screens: allScreens,
    },
  ]
})()
