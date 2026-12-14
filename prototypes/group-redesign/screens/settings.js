// Row 05: 设置与同步偏好 (Settings & Relay Retention)
(function () {
  const { pin, notesList, macDesktop } = window.UI

  function renderMac() {
    const inner = `
      <div class="mac-settings">
        <div class="set-title">设置 · AirClipboard</div>

        <div class="set-group" style="position:relative">
          <div class="set-row">
            <div><strong>广播当前剪贴板快捷键</strong><span>复制后按此键确认广播到当前组</span></div>
            <kbd class="kbd-chip">⌥⇧C</kbd>
          </div>
          <div class="set-row">
            <div><strong>呼出共享历史浮窗</strong><span>检索并回车粘贴组内历史</span></div>
            <kbd class="kbd-chip">⌘⇧V</kbd>
          </div>
          ${pin(1, '快捷键可自定义：将“广播”与“历史浮窗”职责分开，手感清晰', 'top:-8px;right:8px', true)}
        </div>

        <div class="set-group" style="position:relative">
          <div class="set-row">
            <div><strong>收到广播时自动写入系统剪贴板</strong><span>默认开启；关闭后仅写入共享历史顶部</span></div>
            <span class="tog on"><i></i></span>
          </div>
          <div class="set-row">
            <div><strong>自动广播每次 ⌘C 复制</strong><span>默认关闭；开启后无需按 ⌥⇧C（自动过滤密码管理器）</span></div>
            <span class="tog"><i></i></span>
          </div>
          ${pin(2, '核心行为双开关：默认“主动广播 + 收到自动写入”，同时允许重度用户切换回全自动或纯历史模式', 'bottom:-10px;right:8px', true)}
        </div>

        <div class="set-group compact">
          <div class="set-row">
            <div><strong>当前组 Relay 缓存策略</strong><span>纯内存盲中继 · 仅存客户端密文</span></div>
            <span class="muted-val">50 条 / 24h TTL</span>
          </div>
          <div class="set-row">
            <div><strong>本机设备名</strong><span>显示在组内共享历史来源标签中</span></div>
            <span class="muted-val">MacBook Pro</span>
          </div>
        </div>
      </div>`

    return (
      macDesktop(inner, { status: '个人组 · LAN' }) +
      notesList([
        '默认“主动快捷键广播 + 收到自动写入剪贴板”，两项均提供清晰开关满足不同习惯。',
        '明确展示 Relay 纯内存队列上限（50 条 / 24h TTL），保持零账号与盲中继透明度。',
      ])
    )
  }

  function renderIos() {
    const html = `
      <div class="ios-app">
        <div class="ios-nav">
          <span class="ios-back">‹ 返回</span>
          <strong style="font-size:15px">设置</strong>
          <span style="width:36px"></span>
        </div>

        <div class="ios-form">
          <div class="ios-form-sec">
            <div class="ios-form-hd">本机</div>
            <div class="ios-form-row"><span>设备名称</span><span class="muted-val">iPhone 16 Pro</span></div>
          </div>

          <div class="ios-form-sec" style="position:relative">
            <div class="ios-form-hd">快捷指令与无感广播</div>
            <div class="ios-form-row link"><span>允许从其他 App 粘贴</span><span>›</span></div>
            <div class="ios-form-row link"><span>在「快捷指令」中配置广播 / 取最新</span><span>›</span></div>
            ${pin(1, '引导开启“允许从其他 App 粘贴”，让控制中心 / Action Button 广播零弹窗完成', 'top:6px;right:8px', true)}
          </div>

          <div class="ios-form-sec" style="position:relative">
            <div class="ios-form-hd">当前组 · 个人组</div>
            <div class="ios-form-row"><span>直连状态</span><span class="ok-val">LAN 12 ms</span></div>
            <div class="ios-form-row"><span>Relay 队列</span><span class="muted-val">内存 · 50 条 / 24h</span></div>
            <div class="ios-form-row danger"><span>清空「个人组」全部历史</span></div>
            ${pin(2, '移除旧版“打开 App 自动读本机剪贴板”等容易引发粘贴弹窗的设置，专注组内共享历史', 'bottom:-8px;left:10px')}
          </div>
        </div>
      </div>`

    return (
      BOARD.frame('phone', html) +
      notesList([
        '精简设置项：去掉旧版“按设备列表管理”与“打开自动读剪贴板”，聚焦设备名、快捷指令与当前组状态。',
        '展示直连延迟与 Relay 加密队列参数（50 条 / 24h TTL）。',
      ])
    )
  }

  window.SCREENS['settings'] = (v) => (v === 'mac' ? renderMac() : renderIos())
})()
