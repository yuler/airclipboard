// Row 03: 设备配对 (Pairing & QR Scan)
window.SCREENS = window.SCREENS || {}

window.SCREENS.pair = function (v) {
  const { pin, notes, qr, macFrame, linuxFrame, iosWrap, androidWrap, webDualWrap } = window.UI

  if (v === 'mac') {
    const leftCtx = `
      <div class="lbl">PAIRING GUIDE · 零账号配对</div>
      <div class="sub">1. 本地随机生成 256-bit <b>Master Secret</b>。</div>
      <div class="sub">2. 经 HKDF 派生出路由用 <span class="mono">channel_id</span> 与本地 <span class="mono">enc_key</span>。</div>
      <div class="sub">3. 其它设备扫码后即可加入同一 Channel，Relay 全程零账号。</div>`
    const pop = `
      <div class="mac-popover">
        <div class="row-between"><span class="val">配对新设备</span><span class="sub">← 返回</span></div>
        <div style="position:relative;">
          ${qr()}
          ${pin(1, '二维码编码 Pairing URI：含 256-bit Master Secret + Relay URL + Tailscale/LAN 提示', 'top:6px; right:18px;', true)}
        </div>
        <div class="code">airclipboard://pair?s=K9x...&amp;r=https://relay.yuler.cc&amp;t=100.88.12.9:8765</div>
        <div class="card warn" style="position:relative;">
          <div class="sub" style="color:var(--warn);">⚠ 含 Master Secret，仅限本人设备扫描。给他人请用「临时 Guest 码」。</div>
          ${pin(2, '强视觉区隔：明确区分永久配对码与临时 Guest 码', 'top:6px; right:8px;', true)}
        </div>
        <div class="btn-grid">
          <span class="btn sm">复制 Pairing URI</span>
          <span class="btn sm">重置密钥</span>
        </div>
      </div>`
    return `${macFrame(leftCtx, pop, { status: 'Pair', winTitle: 'AirClipboard Pairing' })}${notes([
      '<b>零账号配对</b>：仅在本人设备间扫描，不经过任何云端注册流程',
    ])}`
  }

  if (v === 'linux') {
    const leftTile = `
      <div style="color:var(--fg); font-weight:700;">终端配对命令</div>
      <div class="code">airclipboard init</div>
      <div class="code">airclipboard pair</div>
      <div class="sub" style="margin-top:auto;">SSH 或无 GUI 服务器也能直接导入 Pairing URI。</div>`
    const win = `
      <div class="tui-win">
        <div class="tui-head"><span>airclipboard pair · Terminal QR</span><span class="badge pri">Master Secret</span></div>
        <div style="position:relative; padding:2px 0;">
          ${qr()}
          ${pin(1, 'CLI 直接在终端用 Unicode 半块字符渲染二维码', 'top:8px; right:36px;', true)}
        </div>
        <div class="tui-box">
          <div class="tui-box-title">PAIRING URI</div>
          <div class="code">airclipboard pair "airclipboard://pair?s=K9x...&amp;r=https://relay.yuler.cc"</div>
        </div>
        <div class="tui-box">
          <div class="tui-box-title">ENDPOINTS ADVERTISED</div>
          <div>LAN (mDNS): _airclipboard._tcp · 192.168.1.42:8765</div>
          <div>Tailscale:  100.88.12.9:8765 · Relay: relay.yuler.cc</div>
        </div>
        <div class="tui-foot"><span><b>[c]</b> copy URI</span><span><b>[Esc]</b> back</span></div>
      </div>`
    return `${linuxFrame(leftTile, win, { pill: '󰅌 Pair QR' })}${notes([
      '<b>纯终端配对</b>：<span class="code">airclipboard pair</span> 同时支持展示扫码与命令行导入',
    ])}`
  }

  if (v === 'ios') {
    const body = `
      <div class="row-between"><span class="val">扫码配对</span><span class="sub">取消</span></div>
      <div class="cam-box">
        <div class="cam-reticle">对准电脑端配对码</div>
        ${pin(1, '解析 airclipboard://pair URI 后将 Master Secret 写入 App Group Keychain', 'top:10px; right:10px;', true)}
      </div>
      <div class="lg-card">
        <div class="lbl">自动校验端点</div>
        <div class="row-between sub"><span>Master Secret → Keychain</span><span style="color:var(--ok);">✓</span></div>
        <div class="row-between sub"><span>LAN / Tailscale / Relay</span><span style="color:var(--ok);">3/3 可达</span></div>
      </div>
      <div class="lg-pill" style="padding:8px 12px; font-size:11px;">粘贴 Pairing URI 手动导入</div>`
    return iosWrap(body, ['<b>App Group Keychain</b>：主 App 与 AppIntent / Share Ext 共享本地密钥'])
  }

  if (v === 'android') {
    const body = `
      <div class="row-between"><span class="val">扫码配对</span><span class="sub">取消</span></div>
      <div class="cam-box">
        <div class="cam-reticle">对准电脑端配对码</div>
        ${pin(1, '解析 Pairing URI 后存入 Android Keystore (EncryptedSharedPreferences)', 'top:10px; right:10px;', true)}
      </div>
      <div class="m3-card">
        <div class="lbl">自动校验端点</div>
        <div class="row-between sub"><span>Master Secret → Keystore</span><span style="color:var(--ok);">✓</span></div>
        <div class="row-between sub"><span>LAN NsdManager / TS / Relay</span><span style="color:var(--ok);">3/3 可达</span></div>
      </div>
      <div class="m3-btn outlined">粘贴 Pairing URI 手动导入</div>`
    return androidWrap(body, ['<b>Android Keystore</b>：TileService 与 PROCESS_TEXT 直接读取加密密钥'])
  }

  // Guest Web dual
  const mob = `
    <div class="row-between"><span class="val" style="font-size:11px;">无需配对</span><span class="badge pri">零安装</span></div>
    <div class="card dashed" style="margin:auto 0; padding:12px;">
      <div class="val" style="font-size:11px;">微信 / 相机扫码即开</div>
      <div class="sub" style="font-size:10px;">不装 App，绝不接触机主 Master Secret。</div>
    </div>`
  const desk = `
    <div class="row-between"><span class="val" style="font-size:14px;">无需配对 · 直接打开 Guest 链接</span><span class="badge pri">严格隔离</span></div>
    <div class="card dashed" style="margin:auto 0; padding:20px; gap:10px; position:relative;">
      <div class="val" style="font-size:14px;">手机扫码 或 电脑浏览器粘贴链接即可使用</div>
      <div class="sub">访客通道由桌面端按需生成独立的 <span class="mono">(guest_channel, guest_key)</span>，完全隔离于机主本人的主 Channel。</div>
      <div class="code">https://relay.yuler.cc/guest#c=9f2a&amp;k=x8Q...&amp;m=w</div>
      ${pin(1, '临时链接既支持手机扫码打开，也支持在别人电脑浏览器里直接打开互传一段文字', 'top:10px; right:10px;', true)}
    </div>`
  return webDualWrap('relay.yuler.cc/guest', '#c=guest&k=•••', mob, desk, [
    '<b>零配对隔离</b>：手机扫码与电脑浏览器打开均不触碰机主主密钥',
  ])
}
