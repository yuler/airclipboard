// Thin manifest for airclipboard 5-platform × 5-screen layout board (Linear theme).
(function () {
  window.ROWS = [
    {
      id: 'main',
      no: '01',
      title: '主界面与状态',
      group: 'Core Sync · 核心收发',
      notes: [
        '桌面端展示大尺寸桌面窗口上下文 + 路由层级 + 暂停开关 + 本机内存最近 5 条（重启清空）',
        'iOS 采用 Apple 液态玻璃风格，Android 采用居中挖孔屏 + Google Material 3 风格',
        'Guest Web 同时提供手机浏览器与桌面浏览器双变种',
      ],
    },
    {
      id: 'trigger',
      no: '02',
      title: '无感快捷触发',
      group: 'Core Sync · 核心收发',
      notes: [
        '桌面端默认自动监听剪贴板（防回环），收到推送直接写入系统剪贴板即可粘贴',
        '移动端 95% 日常不打开主 App：iOS 走 Shortcuts/Share Ext，Android 走 TileService/PROCESS_TEXT',
      ],
    },
    {
      id: 'pair',
      no: '03',
      title: '设备配对',
      group: 'Pairing & Guest · 配对与临时分享',
      notes: [
        '零账号：256-bit Master Secret 编码在 Pairing URI 二维码中，仅在本人设备间扫码',
        'LAN 直连通过 mDNS (_airclipboard._tcp) 自动发现最新 IP，Tailscale 与 Relay 写入端点提示',
      ],
    },
    {
      id: 'guest',
      no: '04',
      title: '临时 Guest 分享',
      group: 'Pairing & Guest · 配对与临时分享',
      notes: [
        '桌面端发起独立 (guest_channel, guest_key)，支持 write-only 与 read-once 模式',
        'guest_key 仅放在 URL #fragment 中，Relay 永远不可见且 TTL 到期即销毁',
      ],
    },
    {
      id: 'guard',
      no: '05',
      title: '暂停 / 离线 / 隐私保护',
      group: 'Safety & Fallback · 边界与兜底',
      notes: [
        '统一硬限 64KB 短纯文本；macOS Daemon 原生过滤密码管理器 ConcealedType',
        '直连不可达或电脑休眠时静默回退 Blind Relay（5 分钟 TTL 内存槽位）',
      ],
    },
  ]

  function wire(variantId) {
    const map = {}
    for (const r of window.ROWS) {
      map[r.id] = () => window.SCREENS[r.id](variantId)
    }
    return map
  }

  window.VARIANTS = [
    {
      name: 'macOS · MenuBarExtra',
      concept: '桌面窗口上下文 + SwiftUI 菜单栏薄壳，内置 Go airclipboard Daemon 经 Unix Socket SSE 通信。',
      traits: [
        '真实 macOS 桌面窗口比例 + 菜单栏浮层',
        '内置统一 Go Daemon，原生检测 ConcealedType',
        '本机内存最近 5 条 + 一键暂停/配对/Guest',
      ],
      cls: 'v-mac',
      meta: 'macOS Desktop · 640×580',
      screens: wire('mac'),
    },
    {
      name: 'Linux · Omarchy (Waybar + TUI)',
      concept: 'Hyprland 平铺桌面上下文 + Waybar 实时胶囊 + 浮动终端 Bubble Tea TUI。',
      traits: [
        '真实 Hyprland 桌面比例 + Waybar JSON 模块',
        'airclipboard status --watch 实时驱动状态',
        '终端直接渲染配对码与 Guest 二维码',
      ],
      cls: 'v-linux',
      meta: 'Omarchy Desktop · 640×580',
      screens: wire('linux'),
    },
    {
      name: 'iOS · Liquid Glass',
      concept: 'Apple 液态玻璃原生风格；主 App 单屏极简，日常通过 Shortcuts 与 Share Ext 零切换触发。',
      traits: [
        'iPhone 灵动岛 + 液态玻璃毛玻璃卡片/胶囊',
        '无状态 HTTP/HTTPS 请求（<1s 生命周期）',
        'Share Extension 绕过系统粘贴权限弹窗',
      ],
      cls: 'v-ios',
      meta: 'iPhone · Liquid Glass',
      screens: wire('ios'),
    },
    {
      name: 'Android · Material 3',
      concept: '居中挖孔屏 + Google Material 3 风格；下拉磁贴透明跳板即发即退 + 选中文本直发。',
      traits: [
        'Android 居中单挖孔 + Material 3 色调容器',
        'TileService + 透明 GhostPushActivity',
        'ACTION_PROCESS_TEXT 免碰剪贴板直发',
      ],
      cls: 'v-android',
      meta: 'Android · Material 3',
      screens: wire('android'),
    },
    {
      name: 'Guest Web · Mobile & Desktop',
      concept: '打包在 Rust Relay 内的纯静态页，同时展示手机浏览器扫码与桌面浏览器打开双变种。',
      traits: [
        '手机浏览器 + 桌面浏览器响应式双变种',
        '密钥仅在 #fragment 中永不上传服务端',
        '同页支持 write-only 与 read-once 阅后即焚',
      ],
      cls: 'v-web',
      meta: 'Mobile + Desktop Browser',
      screens: wire('web'),
    },
  ]
})()
