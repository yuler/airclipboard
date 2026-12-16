// Row 02: 无感快捷触发 (Quick Trigger & Send/Pull)
window.SCREENS = window.SCREENS || {}

window.SCREENS.trigger = function (v) {
  const { pin, notes, macFrame, linuxFrame, iosWrap, androidWrap, webDualWrap } = window.UI

  if (v === 'mac') {
    const leftCtx = `
      <div class="lbl">ACTIVE APP · Safari / Terminal</div>
      <div class="code">$ ssh root@8.140.245.144</div>
      <div class="sub" style="margin-top:6px;">你在电脑任意窗口按下 <b>⌘C</b>，内置 Go Daemon 自动加密并推给其它设备；手机推来内容后直接按 <b>⌘V</b> 粘贴。</div>
      <div class="card dashed" style="margin-top:auto;">
        <div class="row-between sub"><span>⌘C 复制</span><span>→ 自动监听推送</span></div>
        <div class="row-between sub"><span>⌘⇧V 拉取</span><span>→ 强制同步最新</span></div>
        <div class="row-between sub"><span>⌘⇧P 暂停</span><span>→ 临时停止监听</span></div>
      </div>`
    const right = `
      <div class="stack" style="width:100%; gap:10px;">
        <div class="mac-popover" style="position:relative;">
          <div class="row-between">
            <span class="val" style="font-size:11.5px;">🔔 系统通知 · 已写入剪贴板</span>
            <span class="sub">刚刚</span>
          </div>
          <div class="sub">来自 <b>iPhone 16</b> · LAN Direct (6ms)</div>
          <div class="code">验证码 482910（直接 ⌘V 即可粘贴）</div>
          ${pin(1, '桌面端收到密文后本地解密并静默写入系统剪贴板，带来源设备名提示', 'top:10px; right:38px;', true)}
        </div>
        <div class="card" style="position:relative;">
          <div class="lbl">防回环保护（Echo Prevention）</div>
          <div class="sub">写入系统剪贴板时记录消息 <span class="mono">id</span> 与 <span class="mono">sender_id</span>，绝不重复广播。</div>
          ${pin(2, '直连与 Relay 双通道并行推送时靠消息 id 自动去重', 'top:8px; right:8px;', true)}
        </div>
      </div>`
    return `${macFrame(leftCtx, right, { status: '↓ iPhone' })}${notes([
      '<b>零窗口打扰</b>：日常收发只需 ⌘C / ⌘V 与右上角轻通知，不抢焦点',
    ])}`
  }

  if (v === 'linux') {
    const leftTile = `
      <div style="color:var(--fg); font-weight:700;">mako 通知</div>
      <div class="card" style="padding:7px;">
        <div class="val" style="font-size:10px;">AirClipboard · iPhone 16</div>
        <div class="sub" style="font-size:9.5px;">已写入 Wayland 剪贴板 (5ms)</div>
      </div>
      <div style="margin-top:auto;">ext-data-control-v1 / wl-copy 静默写入</div>`
    const win = `
      <div class="tui-win">
        <div class="tui-head"><span>Hyprland Keybinds · Omarchy Plugin</span><span>hyprland.conf</span></div>
        <div class="code">bind = SUPER SHIFT, V, exec, airclipboard pull</div>
        <div class="code">bind = SUPER SHIFT, C, exec, airclipboard push</div>
        <div class="code">bind = SUPER SHIFT, A, exec, ghostty --class=airclipboard-tui -e airclipboard tui</div>
        <div class="code">bind = SUPER SHIFT, P, exec, airclipboard pause --toggle</div>
        ${pin(1, 'Omarchy 插件仅需几条 Hyprland 快捷键 + Waybar 配置，核心全走 airclipboard CLI', 'bottom:48px; right:10px;', true)}
        <div class="tui-foot"><span>Waybar click → <b>airclipboard tui</b></span><span>Right click → <b>pause toggle</b></span></div>
      </div>`
    return `${linuxFrame(leftTile, win, { pill: '󰅌 ↓ iPhone · 5ms' })}${notes([
      '<b>Omarchy 零侵入集成</b>：Waybar JSON 模块 + 4 条 Hyprland 快捷键',
    ])}`
  }

  if (v === 'ios') {
    const body = `
      <div class="lg-pill pri" style="position:relative; padding:9px 12px; font-size:11px;">
        ✓ 已加密发送到 MacBook (LAN · 11ms)
        ${pin(1, 'Action Button / 控制中心 / 轻点背面触发 AppIntent，全程不切出当前 App', 'top:30px; right:8px;', true)}
      </div>

      <div class="lg-card" style="margin-top:6px;">
        <div class="lbl">背景 App（Safari / 微信 / 短信）</div>
        <div class="bar w80"></div>
        <div class="bar w60"></div>
        <div class="sub" style="margin-top:4px;">选中文本或链接 → 点击「共享」</div>
      </div>

      <div class="lg-card" style="margin-top:auto; border-radius:24px; padding:12px;">
        <div style="width:34px; height:3.5px; border-radius:2px; background:var(--line-strong); margin:0 auto 4px;"></div>
        <div class="row-between">
          <span class="val" style="font-size:11.5px;">iOS Share Sheet</span>
          <span class="sub">免复制直发</span>
        </div>
        <div class="lg-card tint" style="position:relative;">
          <div class="row-between">
            <span class="val" style="font-size:11.5px;">⚡ Send to PC (AirClipboard)</span>
            <span class="badge ok">E2EE</span>
          </div>
          <div class="sub">Share Extension 直接读取选中文本，完全绕过粘贴权限弹窗。</div>
          ${pin(2, 'Share Extension 不碰 UIPasteboard，零弹窗、1 秒内发完即关', 'top:-8px; right:8px;', true)}
        </div>
        <div class="row-gap">
          <span class="lg-pill" style="flex:1; padding:6px;">拷贝</span>
          <span class="lg-pill" style="flex:1; padding:6px;">备忘录</span>
          <span class="lg-pill" style="flex:1; padding:6px;">更多</span>
        </div>
      </div>`
    return iosWrap(body, [
      '<b>Shortcuts + Share Sheet 双路径</b>：零 App 切换、零粘贴弹窗摩擦',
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

      <div class="m3-card" style="margin-top:auto; gap:8px; position:relative;">
        <div class="lbl">任意 App 长按选中文本（免复制直发）</div>
        <div class="sel-bar">
          <span>复制</span><span>分享</span><span class="hl">⚡ 发到电脑</span>
          ${pin(2, 'ACTION_PROCESS_TEXT 菜单项，不经剪贴板直接加密发送', 'top:-10px; right:-6px;', true)}
        </div>
        <div class="bar w80"></div>
        <div class="bar w60"></div>
      </div>`
    return androidWrap(body, [
      '<b>TileService 透明跳板 + PROCESS_TEXT</b>：发完即退，不占前台',
    ])
  }

  // Guest Web dual
  const mob = `
    <div class="row-between"><span class="val" style="font-size:11px;">AirClipboard Guest</span><span class="badge ok">✓ 已送达</span></div>
    <div class="card accent" style="margin:auto 0; text-align:center; padding:14px;">
      <div style="font-size:22px;">✅</div>
      <div class="val" style="font-size:11.5px;">已加密发送到电脑</div>
      <div class="sub" style="font-size:10px;">密文已直达对方剪贴板。</div>
    </div>
    <div class="btn sm" style="margin-top:auto;">再发一条 (07:55)</div>`
  const desk = `
    <div class="row-between"><span class="val" style="font-size:14px;">AirClipboard · Guest Channel</span><span class="badge ok">✓ 已送达</span></div>
    <div class="card accent" style="margin:auto 0; padding:24px; text-align:center; gap:10px; position:relative;">
      <div style="font-size:30px;">✅</div>
      <div class="val" style="font-size:15px;">已通过 Web Crypto 加密并送达对方剪贴板</div>
      <div class="sub">对方桌面端收到后会自动本地解密并写入系统剪贴板，你可以直接关闭此标签页或继续发送。</div>
      ${pin(1, '支持继续发送下一条（覆盖该 Guest Channel 内存单槽）或直接关闭标签页', 'top:10px; right:10px;', true)}
    </div>
    <div class="row-between" style="margin-top:auto;">
      <span class="sub">剩余有效期 07:55</span>
      <span class="btn">再发送一条</span>
    </div>`
  return webDualWrap('relay.yuler.cc/guest', '#c=9f2a&k=•••&m=w', mob, desk, [
    '<b>极简回执</b>：手机端与桌面浏览器发完即给明确反馈',
  ])
}
