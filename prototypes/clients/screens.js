// Thin manifest for airclipboard 5-platform × 5-screen layout board.
(function () {
  window.ROWS = [
    {
      id: 'main',
      no: '01',
      title: '主界面与状态',
      group: 'Core Sync · 核心收发',
      notes: [
        '桌面端展示连接/路由层级 + 暂停开关 + 本机内存最近 5 条（重启清空）',
        '移动端克制为单屏工具页（连通性 + Push/Pull + 配对），Guest Web 为纯静态加密页',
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
        'LAN 直连通过 mDNS (_airclip._tcp) 自动发现最新 IP，Tailscale 与 Relay 写入端点提示',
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
      concept: 'SwiftUI 菜单栏薄 UI 壳，内置 Go airclip Headless Daemon，经 Unix Socket SSE 实时通信。',
      traits: [
        '内置统一 Go Daemon，零重复同步逻辑',
        '原生检测 NSPasteboard ConcealedType',
        '本机内存最近 5 条 + 一键暂停/配对/Guest',
      ],
      cls: 'v-mac',
      meta: 'macOS · MenuBarExtra Popover',
      screens: wire('mac'),
    },
    {
      name: 'Linux · Omarchy (Waybar + TUI)',
      concept: 'Waybar 自定义 JSON 模块展示实时状态，快捷键唤起浮动终端 Bubble Tea TUI。',
      traits: [
        'airclip status --watch 驱动 Waybar',
        'Hyprland 快捷键 + 纯键盘 TUI',
        '终端直接渲染配对码与 Guest 二维码',
      ],
      cls: 'v-linux',
      meta: 'Omarchy · Waybar + TUI',
      screens: wire('linux'),
    },
    {
      name: 'iOS · AppIntent & Share Ext',
      concept: '无后台长连接；主 App 单屏极简，日常通过 Shortcuts 与 Share Extension 零切换触发。',
      traits: [
        '无状态 HTTP/HTTPS 请求（<1s 生命周期）',
        'Share Extension 绕过粘贴权限弹窗',
        '一键导入官方 Shortcuts 绑定快捷入口',
      ],
      cls: 'v-ios',
      meta: 'iOS · 393×852 pt',
      screens: wire('ios'),
    },
    {
      name: 'Android · Tile & PROCESS_TEXT',
      concept: '下拉快捷磁贴拉起透明跳板即发即退，辅以选中文本菜单免复制直发。',
      traits: [
        'TileService + 透明 GhostPushActivity',
        'ACTION_PROCESS_TEXT 免碰剪贴板直发',
        '不依赖无障碍服务常驻后台',
      ],
      cls: 'v-android',
      meta: 'Android · 393×852 dp',
      screens: wire('android'),
    },
    {
      name: 'Guest Web · 嵌入式静态页',
      concept: '直接打包在 Rust Relay 单二进制中的纯静态 HTML/TS，浏览器内 Web Crypto E2EE。',
      traits: [
        '免装 App、免配对、不接触 Master Secret',
        '密钥仅在 #fragment 中永不上传服务端',
        '同页支持 write-only 与 read-once 阅后即焚',
      ],
      cls: 'v-web',
      meta: 'Mobile Browser · Guest Web',
      screens: wire('web'),
    },
  ]
})()
