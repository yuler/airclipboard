// Thin manifest for AirClipboard Group Sync Redesign layout board (macOS × iOS).
(function () {
  window.ROWS = [
    {
      id: 'main',
      no: '01',
      title: '主界面 · 共享历史流',
      group: 'Core Group Sync · 核心广播与共享历史',
      notes: [
        '去掉旧版 Current · from iPhone 卡片与主界面 Push/Pull 按钮，直接展示组内共享历史',
        '相同内容广播时自动去重置顶并更新来源设备与时间',
        '纯组内共享历史：不混入本机普通 ⌘C，所有设备看到的清单完全一致',
      ],
    },
    {
      id: 'trigger',
      no: '02',
      title: '快捷广播与浮窗 / 扩展',
      group: 'Core Group Sync · 核心广播与共享历史',
      notes: [
        'macOS 平时 ⌘C 只留本地，按 ⌥⇧C 一键广播到当前组；⌘⇧V 呼出历史浮窗检索粘贴',
        'iOS 快捷指令 / 控制中心保留「广播剪贴板」+「复制组内最新」两个后台动作',
        '修复 iOS Share Extension 仅用 loadTransferable 导致的文本/链接误报',
      ],
    },
    {
      id: 'group',
      no: '03',
      title: '多组切换与扫码入组',
      group: 'Group Mesh · 设备组与全组同步',
      notes: [
        '支持多组切换（如个人组 / 公司组），每组独立 Master Secret、channel_id 与历史队列',
        '任意已入组设备均可展示二维码邀请新设备入组，彻底取代 iOS 单设备切换器',
      ],
    },
    {
      id: 'delete',
      no: '04',
      title: '全组广播删除与清空',
      group: 'Group Mesh · 设备组与全组同步',
      notes: [
        '单条删除与清空全部均向组内广播删除事件，并同步清理 Relay 加密缓存队列',
        '离线设备上线后按删除墓碑 / 清空水位线合并，已删敏感信息不会复活',
      ],
    },
    {
      id: 'settings',
      no: '05',
      title: '设置与同步偏好',
      group: 'Settings · 偏好与队列策略',
      notes: [
        'macOS 默认“主动快捷键广播 + 收到自动写入系统剪贴板”，两项均提供设置开关',
        'Relay 维持纯内存盲中继，每组最多缓存 50 条加密历史、默认 24 小时 TTL',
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
      name: 'macOS · MenuBarExtra & Panel',
      concept: '以「组内共享历史」为核心的菜单栏浮层与全局浮窗，默认快捷键主动广播、收到自动写入系统剪贴板。',
      traits: [
        '顶部多组切换 + 路由状态，移除 Current from iPhone 与 Push/Pull',
        '默认 ⌥⇧C 主动广播（设置可开自动广播），⌘⇧V 呼出共享历史浮窗',
        '收到远端广播默认自动写入系统剪贴板，单条/清空均全组广播删除',
      ],
      cls: 'v-mac',
      meta: 'macOS 14+ · Menu Bar & Panel',
      screens: wire('mac'),
    },
    {
      name: 'iOS · App, Shortcuts & Share Ext',
      concept: '无手动 Pull 的极简组内共享历史流，打开即自动同步，后台快捷指令保留广播与取最新双动作。',
      traits: [
        '顶部多组切换取代旧版单台电脑切换器，主动作收敛为「广播剪贴板」',
        '打开 App / 下拉自动从 LAN 或 Relay 加密队列（50 条 / 24h）同步历史',
        '控制中心保留「广播 + 复制最新」；修复 Share Extension 文本/链接误报',
      ],
      cls: 'v-ios',
      meta: 'iPhone · 390×844',
      screens: wire('ios'),
    },
  ]
})()
