// Row 01: 主界面与状态 (Idle / Connected & Recent 5)
window.SCREENS = window.SCREENS || {}

window.SCREENS.main = function (v) {
  const { pin, notes, macFrame, linuxFrame, phoneWrap, webWrap } = window.UI

  if (v === 'mac') {
    const pop = `
      <div class="mac-popover">
        <div class="row-between">
          <div class="row-gap">
            <span class="val">AirClip</span>
            <span class="badge ok"><i class="dot"></i>LAN Direct</span>
            ${pin(1, '经本地 Unix Socket (/events SSE) 实时订阅 Go Headless Daemon 路由层级，零轮询', 'top:13px; right:86px;', true)}
          </div>
          <span class="btn sm">⏸ 暂停</span>
        </div>

        <div class="card">
          <div class="row-between">
            <span class="lbl">当前剪贴板 · 来自 iPhone 16</span>
            <span class="sub">12s 前</span>
          </div>
          <div class="code">https://github.com/yuler/airclipboard/pull/1</div>
          <div class="btn-grid">
            <span class="btn pri sm">↑ 重新推送 ⌘⇧P</span>
            <span class="btn sm">↓ 拉取最新 ⌘⇧V</span>
          </div>
        </div>

        <div class="stack" style="position:relative;">
          <div class="row-between">
            <span class="lbl">最近 5 条（仅存内存，重启清空）</span>
            ${pin(2, '不落盘，仅驻留 Headless Daemon 内存；点击任意一条即可重新写入本机剪贴板', 'top:-2px; right:0;', true)}
          </div>
          <div class="rec-list">
            <div class="rec-item active"><span class="rec-txt">https://github.com/yuler/airclip...</span><span class="rec-meta">iPhone · 12s</span></div>
            <div class="rec-item"><span class="rec-txt">ssh root@8.140.245.144</span><span class="rec-meta">Omarchy · 3m</span></div>
            <div class="rec-item"><span class="rec-txt">验证码 482910（5分钟内有效）</span><span class="rec-meta">iPhone · 9m</span></div>
            <div class="rec-item"><span class="rec-txt">git worktree add -b feat/cli ...</span><span class="rec-meta">本机 · 18m</span></div>
            <div class="rec-item"><span class="rec-txt">Placeholder · 内存会话第 5 条</span><span class="rec-meta">本机 · 25m</span></div>
          </div>
        </div>

        <div class="btn-grid" style="position:relative;">
          <span class="btn sm">📱 配对新设备</span>
          <span class="btn sm">🔗 临时 Guest 码</span>
          ${pin(3, 'SwiftUI MenuBarExtra 薄壳，无加解密逻辑；点击直接调用本地 Daemon API', 'bottom:-6px; left:6px;')}
        </div>
      </div>`
    return `${macFrame(pop, { status: 'LAN' })}${notes([
      '<b>Unix Socket SSE</b>：MenuBarExtra 通过 ~/.local/state/airclipboard/daemon.sock 实时刷新',
      '<b>内存最近 5 条</b>：防误覆盖，不落盘不上传云端',
      '<b>内置 airclip</b>：所有同步/mDNS/防回环由内置 Go Daemon 接管',
    ])}`
  }

  if (v === 'linux') {
    const win = `
      <div class="tui-win">
        <div class="tui-head">
          <span>airclip tui · v1</span>
          <span class="badge ok"><i class="dot"></i>LAN · 192.168.1.42:8765</span>
        </div>

        <div class="tui-box">
          <div class="tui-box-title">ROUTING &amp; PEERS (mDNS _airclip._tcp)</div>
          <div>● L1 LAN Direct &nbsp;&nbsp;&nbsp;&nbsp;MacBook-Pro (4ms)</div>
          <div>○ L2 Tailscale &nbsp;&nbsp;&nbsp;&nbsp;&nbsp;100.88.12.9 (standby)</div>
          <div>● L3 Blind Relay &nbsp;&nbsp;&nbsp;wss://relay.yuler.cc (ready)</div>
          ${pin(2, 'Daemon 同时维持 Relay WSS 与本地 HTTP 监听，mDNS 自动发现局域网节点', 'top:6px; right:8px;', true)}
        </div>

        <div class="tui-box" style="flex:1;">
          <div class="tui-box-title">RECENT 5 (IN-MEMORY ONLY · ENTER TO COPY)</div>
          <div class="rec-list" style="margin-top:4px;">
            <div class="rec-item active"><span class="rec-txt">&gt; https://github.com/yuler/airclip...</span><span class="rec-meta">iPhone · 12s</span></div>
            <div class="rec-item"><span class="rec-txt">&nbsp; ssh root@8.140.245.144</span><span class="rec-meta">本机 · 3m</span></div>
            <div class="rec-item"><span class="rec-txt">&nbsp; 验证码 482910</span><span class="rec-meta">iPhone · 9m</span></div>
            <div class="rec-item"><span class="rec-txt">&nbsp; git worktree add -b feat/cli</span><span class="rec-meta">MacBook · 18m</span></div>
            <div class="rec-item"><span class="rec-txt">&nbsp; Placeholder · 第 5 条记录</span><span class="rec-meta">本机 · 25m</span></div>
          </div>
        </div>

        <div class="tui-foot">
          <span><b>[p]</b> pause</span>
          <span><b>[u]</b> push</span>
          <span><b>[l]</b> pull</span>
          <span><b>[g]</b> guest QR</span>
          <span><b>[r]</b> pair QR</span>
          <span><b>[q]</b> quit</span>
        </div>
      </div>`
    const pillPin = pin(1, 'Waybar custom module 消费 airclip status --watch (JSON SSE)，点击唤起浮动 TUI', 'top:22px; left:10px;')
    return `${linuxFrame(win, { pill: '󰅌 LAN · MacBook', pillPin })}${notes([
      '<b>Waybar 状态模块</b>：直接执行 <span class="code">airclip status --watch</span> 渲染图标与提示',
      '<b>浮动 TUI</b>：Omarchy 快捷键唤起浮动终端运行 <span class="code">airclip tui</span>，纯键盘操作',
    ])}`
  }

  if (v === 'ios') {
    const body = `
      <div class="row-between">
        <span class="val" style="font-size:15px;">AirClip</span>
        <span class="badge ok"><i class="dot"></i>LAN · 14ms</span>
      </div>

      <div class="card">
        <div class="row-between">
          <span class="lbl">端点连通性（三层自动探活）</span>
          <span class="sub" style="color:var(--pri);">测速</span>
        </div>
        <div class="row-between sub"><span>L1 LAN Direct (HTTP)</span><span style="color:var(--ok);">● 14ms</span></div>
        <div class="row-between sub"><span>L2 Tailscale (HTTP)</span><span style="color:var(--ok);">● 38ms</span></div>
        <div class="row-between sub"><span>L3 Blind Relay (HTTPS)</span><span style="color:var(--ok);">● 62ms</span></div>
        ${pin(1, '无后台长连接；仅在触发时 150ms 探测直连，失败自动回退 Relay', 'top:6px; right:42px;', true)}
      </div>

      <div class="stack" style="position:relative; margin-top:4px;">
        <div class="btn pri" style="padding:14px;">↑ Push 当前剪贴板到电脑</div>
        <div class="btn" style="padding:14px;">↓ Pull 电脑最新剪贴板</div>
        ${pin(2, '单屏极简：主 App 仅作应急收发与配对，95% 日常走 Shortcuts / Share Sheet', 'top:10px; right:8px;', true)}
      </div>

      <div class="card accent" style="position:relative; margin-top:auto;">
        <div class="val" style="font-size:11.5px;">⚡ 一键导入官方 Shortcuts</div>
        <div class="sub">绑定控制中心 / Action Button / 轻点背面，零切换推送。</div>
        ${pin(3, 'iOS 专属引导：通过 Shortcuts 绕过 UIPasteboard 弹窗限制', 'top:8px; right:8px;', true)}
      </div>

      <div class="btn sm">📷 扫码配对 / 更换 Channel</div>`
    return phoneWrap(body, [
      '<b>单屏极简</b>：无历史 Tab，打开即用、用完即走',
      '<b>无状态请求</b>：仅发 HTTP/HTTPS 短请求，省电不被杀后台',
    ])
  }

  if (v === 'android') {
    const body = `
      <div class="row-between">
        <span class="val" style="font-size:15px;">AirClip</span>
        <span class="badge ts"><i class="dot"></i>Tailscale · 32ms</span>
      </div>

      <div class="card">
        <div class="row-between">
          <span class="lbl">端点连通性（三层自动探活）</span>
          <span class="sub" style="color:var(--pri);">重试</span>
        </div>
        <div class="row-between sub"><span>L1 LAN Direct (HTTP)</span><span>○ 不在局域网</span></div>
        <div class="row-between sub"><span>L2 Tailscale (HTTP)</span><span style="color:var(--ok);">● 32ms</span></div>
        <div class="row-between sub"><span>L3 Blind Relay (HTTPS)</span><span style="color:var(--ok);">● 58ms</span></div>
        ${pin(1, '自动探测 LAN → Tailscale → Relay，优先直连且同时兜底同步 Relay', 'top:6px; right:40px;', true)}
      </div>

      <div class="stack" style="margin-top:4px;">
        <div class="btn pri" style="padding:14px; border-radius:20px;">↑ Push 当前剪贴板</div>
        <div class="btn" style="padding:14px; border-radius:20px;">↓ Pull 电脑最新内容</div>
      </div>

      <div class="card" style="position:relative; margin-top:auto;">
        <div class="val" style="font-size:11.5px;">快捷入口状态</div>
        <div class="sub">✓ 下拉磁贴 (TileService) 已启用</div>
        <div class="sub">✓ 选中文本「发送到电脑」已注册</div>
        ${pin(2, '不依赖无障碍服务常驻后台，零电量焦虑', 'top:8px; right:8px;', true)}
      </div>

      <div class="btn sm" style="border-radius:20px;">📷 扫码配对 / 管理端点</div>`
    return phoneWrap(body, [
      '<b>Material 3 单屏</b>：与 iOS 保持一致的极简信息密度',
      '<b>零后台常驻</b>：快捷磁贴与文本选中均由系统按需拉起',
    ])
  }

  // Guest Web
  const body = `
    <div class="row-between">
      <span class="val">AirClip Guest</span>
      <span class="badge pri">Write-Only · 08:42</span>
    </div>

    <div class="card accent">
      <div class="val" style="font-size:11px;">🔐 端到端加密（零安装）</div>
      <div class="sub">密钥仅在浏览器地址栏 #fragment 中，服务器永远看不到明文。</div>
    </div>

    <div class="card" style="flex:1; position:relative;">
      <span class="lbl">粘贴要发给对方电脑的纯文本（≤ 64KB）</span>
      <div class="stack" style="margin-top:6px;">
        <div class="bar w80"></div>
        <div class="bar w60"></div>
        <div class="bar w45"></div>
      </div>
      <span class="sub" style="margin-top:auto;">Text input slot · plain text only</span>
      ${pin(2, '浏览器原生 Web Crypto API (AES-256-GCM) 本地加密后直接 POST 密文', 'bottom:8px; right:8px;', true)}
    </div>

    <div class="btn pri" style="padding:12px;">🔒 本地加密并发送</div>`
  const barPin = pin(1, '#c=guest_channel&k=guest_key&m=w 不会发往服务端', 'top:22px; right:8px;', true)
  return webWrap('relay.yuler.cc/guest', '#c=9f2a&k=•••&m=w', body, [
    '<b>嵌入式纯静态页</b>：直接打包在 Rust Relay 二进制里，零前端框架依赖',
    '<b>#fragment 零信任</b>：密钥永不进入 HTTP 请求与服务端日志',
  ], barPin)
}
