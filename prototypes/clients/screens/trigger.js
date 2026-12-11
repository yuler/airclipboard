// Row 02: 无感快捷触发 (Quick Trigger & Send/Pull)
window.SCREENS = window.SCREENS || {}

window.SCREENS.trigger = function (v) {
  const { pin, notes, macFrame, linuxFrame, phoneWrap, webWrap } = window.UI

  if (v === 'mac') {
    const body = `
      <div class="card" style="width:100%; position:relative;">
        <div class="row-between">
          <span class="val" style="font-size:11.5px;">🔔 系统通知 · 已收到剪贴板</span>
          <span class="sub">刚刚</span>
        </div>
        <div class="sub">来自 <b>iPhone 16</b> · 经 LAN Direct (6ms)</div>
        <div class="code">验证码 482910（已写入剪贴板，直接 ⌘V）</div>
        ${pin(1, '桌面端收到密文后本地解密并静默写入系统剪贴板，带来源设备名提示', 'top:8px; right:36px;', true)}
      </div>

      <div class="card dashed" style="width:100%; flex:1; justify-content:center; gap:10px; position:relative;">
        <div class="val" style="text-align:center;">任意应用内操作（零窗口打扰）</div>
        <div class="row-between sub"><span>⌘C 复制文本</span><span>→ 自动加密推送至其它设备</span></div>
        <div class="row-between sub"><span>⌘⇧V 拉取最新</span><span>→ 手动强制从 Relay 拉取</span></div>
        <div class="row-between sub"><span>⌘⇧P 暂停/恢复</span><span>→ 临时关闭自动监听</span></div>
        ${pin(2, '写入剪贴板时自动标记 sender_id / 内容哈希，防止回环死循环', 'bottom:10px; right:10px;', true)}
      </div>`
    return `${macFrame(body, { status: '↓ iPhone' })}${notes([
      '<b>自动监听</b>：⌘C 后 Go Headless Daemon 静默加密推送到直连与 Relay',
      '<b>无感落盘剪贴板</b>：手机推送到达后直接 ⌘V 即可粘贴',
    ])}`
  }

  if (v === 'linux') {
    const body = `
      <div class="card" style="position:relative;">
        <div class="row-between">
          <span class="val" style="font-size:11.5px;">mako / dunst 桌面通知</span>
          <span class="badge ok">LAN · 5ms</span>
        </div>
        <div class="sub">AirClip · 来自 iPhone 16：「ssh root@8.140.245.144」</div>
        ${pin(1, '通过 ext-data-control-v1 / wl-copy 静默写入 Wayland 剪贴板并触发 notify-send', 'top:8px; right:82px;', true)}
      </div>

      <div class="tui-win" style="flex:1;">
        <div class="tui-head"><span>Hyprland Keybinds · Omarchy Plugin</span><span>hyprland.conf</span></div>
        <div class="code">bind = SUPER SHIFT, V, exec, airclip pull</div>
        <div class="code">bind = SUPER SHIFT, C, exec, airclip push</div>
        <div class="code">bind = SUPER SHIFT, A, exec, ghostty --class=airclip-tui -e airclip tui</div>
        <div class="code">bind = SUPER SHIFT, P, exec, airclip pause --toggle</div>
        ${pin(2, 'Omarchy 插件仅需几条 Hyprland 快捷键 + Waybar 配置，核心全走 airclip CLI', 'bottom:42px; right:10px;', true)}
        <div class="tui-foot"><span>Waybar click → <b>airclip tui</b></span><span>Right click → <b>pause toggle</b></span></div>
      </div>`
    return `${linuxFrame(body, { pill: '󰅌 ↓ iPhone · 5ms' })}${notes([
      '<b>Omarchy 零侵入集成</b>：Waybar JSON 模块 + 4 条 Hyprland 快捷键',
      '<b>CLI 即核心</b>：单次命令直接与本地 Daemon Unix Socket 通信',
    ])}`
  }

  if (v === 'ios') {
    const body = `
      <div class="toast-pill" style="position:relative;">
        ✓ 已加密发送到 MacBook (LAN · 11ms)
        ${pin(1, 'Action Button / 控制中心 / 轻点背面触发 AppIntent，全程不切出当前 App', 'top:28px; right:8px;', true)}
      </div>

      <div class="card dashed" style="margin-top:8px;">
        <div class="lbl">背景页面（Safari / 微信 / 短信）</div>
        <div class="bar w80"></div>
        <div class="bar w60"></div>
        <div class="sub" style="margin-top:4px;">选中文本或链接 → 点「共享」</div>
      </div>

      <div class="sheet">
        <div class="sheet-handle"></div>
        <div class="row-between">
          <span class="val" style="font-size:11.5px;">iOS Share Sheet</span>
          <span class="sub">免复制直发</span>
        </div>
        <div class="card accent" style="position:relative;">
          <div class="row-between">
            <span class="val" style="font-size:11.5px;">⚡ Send to PC (AirClip)</span>
            <span class="badge ok">E2EE</span>
          </div>
          <div class="sub">Share Extension 直接读取选中文本，完全绕过粘贴权限弹窗。</div>
          ${pin(2, 'Share Extension 不碰 UIPasteboard，零弹窗、1 秒内发完即关', 'top:-8px; right:8px;', true)}
        </div>
        <div class="row-gap">
          <span class="btn sm" style="flex:1;">拷贝</span>
          <span class="btn sm" style="flex:1;">备忘录</span>
          <span class="btn sm" style="flex:1;">更多</span>
        </div>
      </div>`
    return phoneWrap(body, [
      '<b>路径 1（Shortcuts/AppIntent）</b>：绑定控制中心/轻点背面，一键 Push/Pull',
      '<b>路径 2（Share Extension）</b>：免复制直发选中文本，绕过系统粘贴弹窗',
    ])
  }

  if (v === 'android') {
    const body = `
      <div class="lbl">下拉快捷设置（Quick Settings）</div>
      <div class="qs-grid">
        <div class="qs-tile">Wi-Fi<span>Home-5G</span></div>
        <div class="qs-tile on" style="position:relative;">
          ⚡ 发剪贴板到 PC<span>点击即发即退</span>
          ${pin(1, 'TileService 拉起无动画透明 GhostPushActivity，读取剪贴板后立刻 finish()', 'top:-6px; right:-4px;', true)}
        </div>
      </div>

      <div class="toast-pill">✓ 已推送至 MacBook &amp; Omarchy</div>

      <div class="card dashed" style="margin-top:auto; gap:8px; position:relative;">
        <div class="lbl">任意 App 长按选中文本（免复制直发）</div>
        <div class="sel-bar">
          <span>复制</span><span>分享</span><span class="hl">⚡ 发到电脑</span>
          ${pin(2, 'ACTION_PROCESS_TEXT 菜单项，不经剪贴板直接加密发送', 'top:-10px; right:-6px;', true)}
        </div>
        <div class="bar w80"></div>
        <div class="bar w60"></div>
      </div>`
    return phoneWrap(body, [
      '<b>TileService 透明跳板</b>：解决 Android 10+ 后台禁读剪贴板限制，发完即退',
      '<b>ACTION_PROCESS_TEXT</b>：选中文本菜单直发，连复制都省掉',
    ])
  }

  // Guest Web
  const body = `
    <div class="row-between">
      <span class="val">AirClip Guest</span>
      <span class="badge ok">✓ 已送达</span>
    </div>

    <div class="card accent" style="margin:auto 0; padding:16px; text-align:center; gap:8px; position:relative;">
      <div style="font-size:26px;">✅</div>
      <div class="val">已加密发送到对方剪贴板</div>
      <div class="sub">使用 Web Crypto AES-256-GCM 本地加密，密文已直达桌面端。</div>
      ${pin(1, '桌面端收到后直接写入系统剪贴板，访客侧可选择继续发送或直接关闭网页', 'top:8px; right:8px;', true)}
    </div>

    <div class="btn sm" style="margin-top:auto;">再发一条（剩余 07:55）</div>`
  return webWrap('relay.yuler.cc/guest', '#c=9f2a&k=•••&m=w', body, [
    '<b>极简回执</b>：发完即给明确反馈，无多余页面跳转',
  ])
}
