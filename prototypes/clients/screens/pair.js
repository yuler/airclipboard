// Row 03: 设备配对 (Pairing & QR Scan)
window.SCREENS = window.SCREENS || {}

window.SCREENS.pair = function (v) {
  const { pin, notes, qr, macFrame, linuxFrame, phoneWrap, webWrap } = window.UI

  if (v === 'mac') {
    const pop = `
      <div class="mac-popover">
        <div class="row-between">
          <span class="val">配对新设备</span>
          <span class="sub">← 返回</span>
        </div>
        <div class="sub">用手机 AirClip 扫描二维码，或在新电脑执行 <span class="code">airclip pair</span>：</div>
        <div style="position:relative;">
          ${qr()}
          ${pin(1, '二维码编码 Pairing URI：含 256-bit Master Secret + Relay URL + Tailscale/LAN 提示', 'top:6px; right:18px;', true)}
        </div>
        <div class="code">airclip://pair?s=K9x...&amp;r=https://relay.yuler.cc&amp;t=100.88.12.9:8765</div>
        <div class="card warn" style="position:relative;">
          <div class="sub" style="color:var(--warn);">⚠ 此码包含 Master Secret，仅限本人设备扫描。给他人请用「临时 Guest 码」。</div>
          ${pin(2, '强视觉区隔：明确区分「永久配对码」与「临时 Guest 码」', 'top:6px; right:8px;', true)}
        </div>
        <div class="btn-grid">
          <span class="btn sm">复制 Pairing URI</span>
          <span class="btn sm">重置密钥</span>
        </div>
      </div>`
    return `${macFrame(pop, { status: 'Pair' })}${notes([
      '<b>零账号配对</b>：256-bit Master Secret 本地生成，经 HKDF 派生 channel_id 与 enc_key',
      '<b>安全提示</b>：明确提醒勿将 Pairing URI 分享给访客',
    ])}`
  }

  if (v === 'linux') {
    const win = `
      <div class="tui-win">
        <div class="tui-head">
          <span>airclip pair · Terminal QR</span>
          <span class="badge pri">Master Secret</span>
        </div>
        <div style="position:relative; padding:4px 0;">
          ${qr()}
          ${pin(1, 'CLI 直接在终端用 Unicode 半块字符渲染二维码，SSH / 无 GUI 环境也能配对', 'top:10px; right:36px;', true)}
        </div>
        <div class="tui-box">
          <div class="tui-box-title">PAIRING URI (COPY FOR ANOTHER PC)</div>
          <div class="code">airclip pair "airclip://pair?s=K9x...&amp;r=https://relay.yuler.cc"</div>
        </div>
        <div class="tui-box">
          <div class="tui-box-title">ENDPOINTS ADVERTISED</div>
          <div>LAN (mDNS): _airclip._tcp · 192.168.1.42:8765</div>
          <div>Tailscale:  100.88.12.9:8765</div>
          <div>Relay:      https://relay.yuler.cc</div>
        </div>
        <div class="tui-foot"><span><b>[c]</b> copy URI</span><span><b>[Esc]</b> back</span></div>
      </div>`
    return `${linuxFrame(win, { pill: '󰅌 Pair QR' })}${notes([
      '<b>纯终端配对</b>：<span class="code">airclip pair</span> 支持终端扫码或命令行导入 URI',
    ])}`
  }

  if (v === 'ios') {
    const body = `
      <div class="row-between">
        <span class="val">扫码配对</span>
        <span class="sub">取消</span>
      </div>
      <div class="cam-box">
        <div class="cam-reticle">对准电脑端配对码</div>
        ${pin(1, '解析 airclip://pair URI 后将 Master Secret 写入 iOS Keychain', 'top:10px; right:10px;', true)}
      </div>
      <div class="card">
        <div class="lbl">自动校验端点</div>
        <div class="row-between sub"><span>Master Secret → Keychain</span><span style="color:var(--ok);">✓</span></div>
        <div class="row-between sub"><span>LAN mDNS / Tailscale / Relay</span><span style="color:var(--ok);">3/3 可达</span></div>
      </div>
      <div class="btn sm">或粘贴 Pairing URI 手动导入</div>`
    return phoneWrap(body, [
      '<b>Keychain 持久化</b>：主 App 与 AppIntent / Share Extension 通过 App Group Keychain 共享密钥',
    ])
  }

  if (v === 'android') {
    const body = `
      <div class="row-between">
        <span class="val">扫码配对</span>
        <span class="sub">取消</span>
      </div>
      <div class="cam-box">
        <div class="cam-reticle">对准电脑端配对码</div>
        ${pin(1, '解析 Pairing URI 后将 Master Secret 存入 Android Keystore (EncryptedSharedPreferences)', 'top:10px; right:10px;', true)}
      </div>
      <div class="card">
        <div class="lbl">自动校验端点</div>
        <div class="row-between sub"><span>Master Secret → Keystore</span><span style="color:var(--ok);">✓</span></div>
        <div class="row-between sub"><span>LAN NsdManager / Tailscale / Relay</span><span style="color:var(--ok);">3/3 可达</span></div>
      </div>
      <div class="btn sm" style="border-radius:20px;">或粘贴 Pairing URI 手动导入</div>`
    return phoneWrap(body, [
      '<b>Keystore 安全存储</b>：TileService 与 PROCESS_TEXT 直接读取本地加密密钥',
    ])
  }

  // Guest Web
  const body = `
    <div class="row-between">
      <span class="val">无需配对</span>
      <span class="badge pri">零安装</span>
    </div>
    <div class="card dashed" style="margin:auto 0; padding:16px; gap:8px; position:relative;">
      <div class="val">Guest 通道免配对、免装 App</div>
      <div class="sub">访客只需用系统相机或微信扫桌面端生成的 <b>Guest 二维码</b>，即可直接在浏览器打开收发页。</div>
      <div class="sub">绝不接触机主的 Master Secret 与主 Channel。</div>
      ${pin(1, '严格隔离：临时 Guest Channel 独立密钥 + 服务端权限校验 + TTL 自动销毁', 'top:8px; right:8px;', true)}
    </div>`
  return webWrap('relay.yuler.cc/guest', '#c=guest&k=•••', body, [
    '<b>隔离设计</b>：访客链路与本人主 Channel 完全解耦',
  ])
}
