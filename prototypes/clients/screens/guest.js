// Row 04: 临时 Guest 分享 (Guest Channel)
window.SCREENS = window.SCREENS || {}

window.SCREENS.guest = function (v) {
  const { pin, notes, qr, macFrame, linuxFrame, phoneWrap, webWrap } = window.UI

  if (v === 'mac') {
    const pop = `
      <div class="mac-popover">
        <div class="row-between">
          <span class="val">临时 Guest 分享</span>
          <span class="badge pri">剩余 09:58</span>
        </div>
        <div class="btn-grid" style="position:relative;">
          <span class="btn pri sm">对方发给我 (Write)</span>
          <span class="btn sm">发给对方看 (Read-Once)</span>
          ${pin(1, '支持 write-only（收文字）与 read-once（发当前剪贴板，对方阅后即焚）两种模式', 'top:-8px; right:4px;', true)}
        </div>
        ${qr()}
        <div class="code">https://relay.yuler.cc/guest#c=9f2a&amp;k=x8Q...&amp;m=w</div>
        <div class="sub" style="text-align:center;">已订阅临时通道 · 等待访客扫码发送…</div>
        <div class="btn-grid">
          <span class="btn sm">复制链接</span>
          <span class="btn sm" style="color:var(--err);">立即销毁</span>
        </div>
      </div>`
    return `${macFrame(pop, { status: 'Guest' })}${notes([
      '<b>按需生成</b>：本地随机生成 (guest_channel, guest_key)，不暴露主密钥',
      '<b>自动销毁</b>：10 分钟 TTL 到期或 read-once 被读取后服务端立即清除',
    ])}`
  }

  if (v === 'linux') {
    const win = `
      <div class="tui-win">
        <div class="tui-head">
          <span>airclip guest --mode write --ttl 10m</span>
          <span class="badge pri">09:54</span>
        </div>
        ${qr()}
        <div class="tui-box" style="position:relative;">
          <div class="tui-box-title">GUEST URL (#FRAGMENT STAYS IN BROWSER)</div>
          <div class="code">https://relay.yuler.cc/guest#c=9f2a&amp;k=x8Q...&amp;m=w</div>
          ${pin(1, 'CLI 一行命令即可创建 Guest 通道并在终端展示二维码，收到密文后自动写入剪贴板并退出', 'top:6px; right:8px;', true)}
        </div>
        <div class="tui-box">
          <div>Mode:   write-only (guest → my clipboard)</div>
          <div>Status: waiting for guest payload...</div>
        </div>
        <div class="tui-foot"><span><b>[m]</b> switch write/read-once</span><span><b>[x]</b> revoke</span></div>
      </div>`
    return `${linuxFrame(win, { pill: '󰅌 Guest · 09:54' })}${notes([
      '<b>命令行一键分享</b>：<span class="code">airclip guest --mode read</span> 可把当前剪贴板生成阅后即焚码',
    ])}`
  }

  if (v === 'ios' || v === 'android') {
    const body = `
      <div class="row-between">
        <span class="val">临时 Guest 分享</span>
        <span class="badge">v1 桌面发起</span>
      </div>
      <div class="card dashed" style="margin:auto 0; padding:16px; gap:8px; position:relative;">
        <div class="val">保持移动端单屏克制</div>
        <div class="sub">v1 由桌面端（macOS / <span class="mono">airclip guest</span>）发起 Guest 二维码供他人手机浏览器扫码。</div>
        <div class="sub">若收到他人的 Guest 链接，直接用系统浏览器打开即可（走右侧 E 列静态 Web 页）。</div>
        ${pin(1, '显式裁剪：移动端 v1 不做 Guest 生成器，避免主 App 膨胀成多 Tab', 'top:8px; right:8px;', true)}
      </div>`
    return phoneWrap(body, [
      '<b>范围克制</b>：移动端专注高频 Push/Pull，Guest 分享由桌面端承担',
    ])
  }

  // Guest Web (Read-Once view)
  const body = `
    <div class="row-between">
      <span class="val">AirClip Guest</span>
      <span class="badge warn">Read-Once · 阅后即焚</span>
    </div>

    <div class="card" style="flex:1; position:relative;">
      <span class="lbl">已用本地 #fragment 密钥解密：</span>
      <div class="code" style="margin-top:4px;">Wi-Fi 密码：AirClip-Guest-2026!</div>
      <div class="sub" style="margin-top:auto;">服务端槽位已在拉取瞬间销毁，刷新页面将无法再次获取。</div>
      ${pin(1, 'Read-Once 模式：GET 拉取密文后服务端立刻删除，前端在本地解密展示', 'top:8px; right:8px;', true)}
    </div>

    <div class="btn pri" style="padding:12px;">📋 复制到手机剪贴板</div>`
  return webWrap('relay.yuler.cc/guest', '#c=4b1e&k=•••&m=r', body, [
    '<b>双向覆盖</b>：同一静态 HTML 页按 #fragment 的 m=w / m=r 切换写入或阅后即焚模式',
  ])
}
