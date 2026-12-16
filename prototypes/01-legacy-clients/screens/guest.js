// Row 04: 临时 Guest 分享 (Guest Channel)
window.SCREENS = window.SCREENS || {}

window.SCREENS.guest = function (v) {
  const { pin, notes, qr, macFrame, linuxFrame, iosWrap, androidWrap, webDualWrap } = window.UI

  if (v === 'mac') {
    const leftCtx = `
      <div class="lbl">GUEST DELEGATION · 临时访客通道</div>
      <div class="sub">适用场景：同事用手机给你发一段文字，或你把当前剪贴板（如 Wi-Fi 密码）发给对方看一次。</div>
      <div class="card" style="margin-top:auto;">
        <div class="lbl">服务端约束</div>
        <div class="sub">• 权限：write-only / read-once<br/>• 过期：10 分钟 TTL 自动销毁</div>
      </div>`
    const pop = `
      <div class="mac-popover">
        <div class="row-between"><span class="val">临时 Guest 分享</span><span class="badge pri">剩余 09:58</span></div>
        <div class="btn-grid" style="position:relative;">
          <span class="btn pri sm">对方发给我 (Write)</span>
          <span class="btn sm">发给对方看 (Read-Once)</span>
          ${pin(1, '支持 write-only 与 read-once 两种模式，均不暴露 Master Secret', 'top:-8px; right:4px;', true)}
        </div>
        ${qr()}
        <div class="code">https://relay.yuler.cc/guest#c=9f2a&amp;k=x8Q...&amp;m=w</div>
        <div class="sub" style="text-align:center;">已订阅临时通道 · 等待访客发送…</div>
        <div class="btn-grid">
          <span class="btn sm">复制链接</span>
          <span class="btn sm" style="color:var(--err);">立即销毁</span>
        </div>
      </div>`
    return `${macFrame(leftCtx, pop, { status: 'Guest' })}${notes([
      '<b>按需生成、自动销毁</b>：10 分钟 TTL 到期或 read-once 被拉取后立即清除',
    ])}`
  }

  if (v === 'linux') {
    const leftTile = `
      <div style="color:var(--fg); font-weight:700;">CLI 快捷生成</div>
      <div class="code">airclipboard guest -m write</div>
      <div class="code">airclipboard guest -m read</div>
      <div class="sub" style="margin-top:auto;">收到密文自动写入剪贴板后退出。</div>`
    const win = `
      <div class="tui-win">
        <div class="tui-head"><span>airclipboard guest --mode write --ttl 10m</span><span class="badge pri">09:54</span></div>
        ${qr()}
        <div class="tui-box" style="position:relative;">
          <div class="tui-box-title">GUEST URL (#FRAGMENT STAYS IN BROWSER)</div>
          <div class="code">https://relay.yuler.cc/guest#c=9f2a&amp;k=x8Q...&amp;m=w</div>
          ${pin(1, 'CLI 一行命令创建 Guest 通道并输出二维码与可复制链接', 'top:6px; right:8px;', true)}
        </div>
        <div class="tui-box"><div>Mode: write-only · Status: waiting for guest payload...</div></div>
        <div class="tui-foot"><span><b>[m]</b> switch write/read-once</span><span><b>[c]</b> copy URL</span><span><b>[x]</b> revoke</span></div>
      </div>`
    return `${linuxFrame(leftTile, win, { pill: '󰅌 Guest · 09:54' })}${notes([
      '<b>命令行一键分享</b>：终端同时出二维码（手机扫）与链接（电脑浏览器开）',
    ])}`
  }

  if (v === 'ios') {
    const body = `
      <div class="row-between"><span class="val">临时 Guest 分享</span><span class="badge">v1 桌面发起</span></div>
      <div class="lg-card" style="margin:auto 0; padding:16px; gap:8px; position:relative;">
        <div class="val">保持 iOS 单屏克制</div>
        <div class="sub">v1 由桌面端（macOS / <span class="mono">airclipboard guest</span>）发起 Guest 二维码；收到他人 Guest 链接直接用 Safari 打开即可。</div>
        ${pin(1, '显式裁剪：移动端 v1 不做 Guest 生成器，避免膨胀', 'top:8px; right:8px;', true)}
      </div>`
    return iosWrap(body, ['<b>范围克制</b>：移动端专注高频 Push/Pull'])
  }

  if (v === 'android') {
    const body = `
      <div class="row-between"><span class="val">临时 Guest 分享</span><span class="badge">v1 桌面发起</span></div>
      <div class="m3-card" style="margin:auto 0; padding:16px; gap:8px; position:relative;">
        <div class="val">保持 Android 单屏克制</div>
        <div class="sub">v1 由桌面端发起 Guest 二维码；收到他人链接直接用 Chrome 打开（走右侧 Guest Web）。</div>
        ${pin(1, '显式裁剪：与 iOS 保持一致的单屏信息密度', 'top:8px; right:8px;', true)}
      </div>`
    return androidWrap(body, ['<b>范围克制</b>：Guest 分享由桌面端承担'])
  }

  // Guest Web dual: Read-Once view
  const mob = `
    <div class="row-between"><span class="val" style="font-size:11px;">AirClipboard Guest</span><span class="badge warn" style="font-size:9px;">阅后即焚</span></div>
    <div class="card" style="flex:1;">
      <span class="lbl">已本地解密：</span>
      <div class="code" style="margin-top:4px;">Wi-Fi: AirClipboard-2026!</div>
      <div class="sub" style="margin-top:auto; font-size:10px;">服务端密文已销毁。</div>
    </div>
    <div class="btn pri" style="padding:10px; font-size:11px;">📋 复制文本</div>`
  const desk = `
    <div class="row-between">
      <span class="val" style="font-size:14px;">AirClipboard · Read-Once 一次性接收</span>
      <span class="badge warn">Read-Once · 已销毁服务端密文</span>
    </div>
    <div class="card" style="flex:1; position:relative;">
      <span class="lbl">已使用地址栏 #fragment 中的 guest_key 本地解密：</span>
      <div class="code" style="margin-top:8px; padding:12px; font-size:12px;">Wi-Fi 密码：AirClipboard-Guest-2026!</div>
      <div class="sub" style="margin-top:auto;">注意：GET 拉取密文的瞬间服务端内存槽位已被清除，刷新页面无法再次读取。</div>
      ${pin(1, '同一静态页按 #fragment 的 m=w / m=r 自动切换写入或阅后即焚模式', 'top:10px; right:10px;', true)}
    </div>
    <div class="row-between">
      <span class="sub">安全提示：请及时复制保存</span>
      <span class="btn pri">📋 一键复制到剪贴板</span>
    </div>`
  return webDualWrap('relay.yuler.cc/guest', '#c=4b1e&k=•••&m=r', mob, desk, [
    '<b>双向单页</b>：手机浏览器与电脑浏览器均支持 Read-Once 阅后即焚查看',
  ])
}
