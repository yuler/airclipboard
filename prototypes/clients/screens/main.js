// Row 01: 主界面与状态 (Idle / Connected & Recent 5)
window.SCREENS = window.SCREENS || {}

window.SCREENS.main = function (v) {
  const { pin, notes, macFrame, linuxFrame, iosWrap, androidWrap, webDualWrap } = window.UI

  if (v === 'mac') {
    const leftCtx = `
      <div class="lbl">WORKSPACE · 后台工作窗口</div>
      <div class="bar w80"></div>
      <div class="bar w60"></div>
      <div class="bar w80"></div>
      <div class="code" style="margin-top:8px;">$ airclipboard status --json<br/>{"tier":"lan","peers":2,"paused":false}</div>
      <div class="sub" style="margin-top:auto;">macOS 菜单栏常驻，不占用 Dock 图标，点击右上角即呼出薄 UI 浮层。</div>`
    const pop = `
      <div class="mac-popover">
        <div class="row-between">
          <div class="row-gap">
            <span class="val">AirClipboard</span>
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
            <div class="rec-item active"><span class="rec-txt">https://github.com/yuler/airclipboard...</span><span class="rec-meta">iPhone · 12s</span></div>
            <div class="rec-item"><span class="rec-txt">ssh root@8.140.245.144</span><span class="rec-meta">Omarchy · 3m</span></div>
            <div class="rec-item"><span class="rec-txt">验证码 482910（5分钟内有效）</span><span class="rec-meta">iPhone · 9m</span></div>
            <div class="rec-item"><span class="rec-txt">git worktree add -b feat/cli ...</span><span class="rec-meta">本机 · 18m</span></div>
            <div class="rec-item"><span class="rec-txt">Placeholder · 内存会话第 5 条</span><span class="rec-meta">本机 · 25m</span></div>
          </div>
        </div>

        <div class="btn-grid" style="position:relative;">
          <span class="btn sm">📱 配对新设备</span>
          <span class="btn sm">🔗 临时 Guest 码</span>
          ${pin(3, 'SwiftUI MenuBarExtra 薄壳，无加解密逻辑；点击直接调用内置 airclipboard Daemon', 'bottom:-6px; left:6px;')}
        </div>
      </div>`
    return `${macFrame(leftCtx, pop, { status: 'LAN' })}${notes([
      '<b>桌面窗口上下文</b>：右上角菜单栏浮层呼出，不打断当前编辑器/浏览器窗口',
      '<b>Unix Socket SSE</b>：经 ~/.local/state/airclipboard/daemon.sock 实时刷新',
    ])}`
  }

  if (v === 'linux') {
    const leftTile = `
      <div style="color:var(--fg); font-weight:700;">nvim · relay/main.rs</div>
      <div class="bar w80"></div>
      <div class="bar w60"></div>
      <div class="bar w80"></div>
      <div class="bar w45"></div>
      <div style="margin-top:auto;">Hyprland 平铺工作区<br/>Super+Shift+A 唤起右侧浮动 TUI</div>`
    const win = `
      <div class="tui-win">
        <div class="tui-head">
          <span>airclipboard tui · v1</span>
          <span class="badge ok"><i class="dot"></i>LAN · 192.168.1.42:8765</span>
        </div>

        <div class="tui-box">
          <div class="tui-box-title">ROUTING &amp; PEERS (mDNS _airclipboard._tcp)</div>
          <div>● L1 LAN Direct &nbsp;&nbsp;&nbsp;&nbsp;MacBook-Pro (4ms)</div>
          <div>○ L2 Tailscale &nbsp;&nbsp;&nbsp;&nbsp;&nbsp;100.88.12.9 (standby)</div>
          <div>● L3 Blind Relay &nbsp;&nbsp;&nbsp;wss://relay.yuler.cc (ready)</div>
          ${pin(2, 'Daemon 同时维持 Relay WSS 与本地 HTTP 监听，mDNS 自动发现局域网节点', 'top:6px; right:8px;', true)}
        </div>

        <div class="tui-box" style="flex:1;">
          <div class="tui-box-title">RECENT 5 (IN-MEMORY ONLY · ENTER TO COPY)</div>
          <div class="rec-list" style="margin-top:4px;">
            <div class="rec-item active"><span class="rec-txt">&gt; https://github.com/yuler/airclipboard...</span><span class="rec-meta">iPhone · 12s</span></div>
            <div class="rec-item"><span class="rec-txt">&nbsp; ssh root@8.140.245.144</span><span class="rec-meta">本机 · 3m</span></div>
            <div class="rec-item"><span class="rec-txt">&nbsp; 验证码 482910</span><span class="rec-meta">iPhone · 9m</span></div>
            <div class="rec-item"><span class="rec-txt">&nbsp; git worktree add -b feat/cli</span><span class="rec-meta">MacBook · 18m</span></div>
            <div class="rec-item"><span class="rec-txt">&nbsp; Placeholder · 第 5 条记录</span><span class="rec-meta">本机 · 25m</span></div>
          </div>
        </div>

        <div class="tui-foot">
          <span><b>[p]</b> pause</span><span><b>[u]</b> push</span><span><b>[l]</b> pull</span>
          <span><b>[g]</b> guest</span><span><b>[r]</b> pair</span><span><b>[q]</b> quit</span>
        </div>
      </div>`
    const pillPin = pin(1, 'Waybar custom module 消费 airclipboard status --watch (JSON SSE)，点击唤起浮动 TUI', 'top:24px; left:8px;')
    return `${linuxFrame(leftTile, win, { pill: '󰅌 LAN · MacBook', pillPin })}${notes([
      '<b>Omarchy 桌面形态</b>：顶部 Waybar 实时胶囊 + Hyprland 浮动终端 TUI，纯键盘驱动',
    ])}`
  }

  if (v === 'ios') {
    const body = `
      <div class="row-between">
        <span class="val" style="font-size:15px;">AirClipboard</span>
        <span class="badge ok"><i class="dot"></i>LAN · 14ms</span>
      </div>

      <div class="lg-card">
        <div class="row-between">
          <span class="lbl">端点连通性（Liquid Glass）</span>
          <span class="sub" style="color:var(--pri); font-weight:600;">测速</span>
        </div>
        <div class="row-between sub"><span>L1 LAN Direct (HTTP)</span><span style="color:var(--ok);">● 14ms</span></div>
        <div class="row-between sub"><span>L2 Tailscale (HTTP)</span><span style="color:var(--ok);">● 38ms</span></div>
        <div class="row-between sub"><span>L3 Blind Relay (HTTPS)</span><span style="color:var(--ok);">● 62ms</span></div>
        ${pin(1, 'Apple 液态玻璃半透明卡片 + 顶部高光描边；无后台长连接，按需 150ms 探测直连', 'top:8px; right:42px;', true)}
      </div>

      <div class="stack" style="position:relative; margin-top:4px; gap:8px;">
        <div class="lg-pill pri">↑ Push 当前剪贴板到电脑</div>
        <div class="lg-pill">↓ Pull 电脑最新剪贴板</div>
        ${pin(2, '单屏极简：主 App 仅作应急收发与配对，95% 日常走 Shortcuts / Share Sheet', 'top:10px; right:8px;', true)}
      </div>

      <div class="lg-card tint" style="position:relative; margin-top:auto;">
        <div class="val" style="font-size:11.5px;">⚡ 一键导入官方 Shortcuts</div>
        <div class="sub">绑定控制中心 / Action Button / 轻点背面，零切换推送。</div>
        ${pin(3, 'iOS 专属引导：通过 Shortcuts 绕过 UIPasteboard 弹窗限制', 'top:8px; right:8px;', true)}
      </div>

      <div class="lg-pill" style="padding:8px 12px; font-size:11px;">📷 扫码配对 / 更换 Channel</div>`
    return iosWrap(body, [
      '<b>iOS 液态玻璃风格</b>：Dynamic Island + 通透毛玻璃卡片与悬浮胶囊按钮',
    ])
  }

  if (v === 'android') {
    const body = `
      <div class="row-between">
        <span class="val" style="font-size:16px; letter-spacing:-0.01em;">AirClipboard</span>
        <span class="badge ts"><i class="dot"></i>Tailscale · 32ms</span>
      </div>

      <div class="m3-card">
        <div class="row-between">
          <span class="lbl">端点连通性（Material 3）</span>
          <span class="sub" style="color:var(--pri); font-weight:600;">重试</span>
        </div>
        <div class="row-between sub"><span>L1 LAN Direct (HTTP)</span><span>○ 不在局域网</span></div>
        <div class="row-between sub"><span>L2 Tailscale (HTTP)</span><span style="color:var(--ok);">● 32ms</span></div>
        <div class="row-between sub"><span>L3 Blind Relay (HTTPS)</span><span style="color:var(--ok);">● 58ms</span></div>
        ${pin(1, '居中挖孔屏 + Google Material 3 大圆角色调容器；自动探活 LAN → Tailscale → Relay', 'top:8px; right:40px;', true)}
      </div>

      <div class="stack" style="margin-top:4px; gap:8px;">
        <div class="m3-btn filled">↑ Push 当前剪贴板</div>
        <div class="m3-btn">↓ Pull 电脑最新内容</div>
      </div>

      <div class="m3-card tonal" style="position:relative; margin-top:auto;">
        <div class="val" style="font-size:11.5px; color:inherit;">快捷入口已就绪</div>
        <div class="sub">✓ 下拉磁贴 (TileService)</div>
        <div class="sub">✓ 选中文本「发送到电脑」</div>
        ${pin(2, '不依赖无障碍服务常驻后台，零电量焦虑', 'top:8px; right:8px;', true)}
      </div>

      <div class="m3-btn outlined">📷 扫码配对 / 管理端点</div>`
    return androidWrap(body, [
      '<b>Android 原生辨识度</b>：居中单挖孔镜头 + Material 3 色调卡片与药丸按钮',
    ])
  }

  // Guest Web: Mobile + Desktop Browser side by side
  const mob = `
    <div class="row-between">
      <span class="val" style="font-size:11.5px;">AirClipboard Guest</span>
      <span class="badge pri" style="font-size:9.5px;">Write · 08:42</span>
    </div>
    <div class="card accent">
      <div class="val" style="font-size:10.5px;">🔐 零安装 E2EE</div>
      <div class="sub" style="font-size:10px;">密钥仅存于 #fragment，服务端不可见。</div>
    </div>
    <div class="card" style="flex:1;">
      <span class="lbl">粘贴纯文本（≤ 64KB）</span>
      <div class="bar w80" style="margin-top:4px;"></div>
      <div class="bar w60"></div>
      <span class="sub" style="margin-top:auto; font-size:10px;">Mobile textarea slot</span>
    </div>
    <div class="btn pri" style="padding:10px; font-size:11px;">🔒 加密并发送</div>`

  const desk = `
    <div class="row-between">
      <div>
        <div class="val" style="font-size:15px;">AirClipboard · Temporary Guest Channel</div>
        <div class="sub">无需安装任何客户端 · 浏览器原生 Web Crypto AES-256-GCM 端到端加密</div>
      </div>
      <span class="badge pri">Write-Only · 剩余 08:42</span>
    </div>

    <div class="card accent">
      <div class="row-between">
        <span class="val" style="font-size:11.5px;">🔐 零信任验证：密钥仅停留在本地 URL #fragment</span>
        <span class="badge ok">E2EE Ready</span>
      </div>
      <div class="sub">浏览器协议规定 # 后的内容永不随 HTTP 请求发送，Blind Relay 只看到密文。</div>
    </div>

    <div class="card" style="flex:1; position:relative;">
      <div class="row-between">
        <span class="lbl">粘贴要发往机主电脑剪贴板的短纯文本</span>
        <span class="mono sub">0 / 64 KB</span>
      </div>
      <div class="stack" style="margin-top:10px; gap:8px;">
        <div class="bar w80"></div>
        <div class="bar w60"></div>
        <div class="bar w45"></div>
      </div>
      <div class="sub" style="margin-top:auto;">Desktop browser textarea · 支持 ⌘+Enter 快捷发送</div>
      ${pin(2, '手机扫码与电脑临时打开共用同一份打包进 Rust Relay 的纯静态 HTML/TS', 'bottom:10px; right:10px;', true)}
    </div>

    <div class="row-between">
      <span class="sub">仅发送单条纯文本，不保留历史记录</span>
      <span class="btn pri">🔒 本地加密并发送 (⌘↵)</span>
    </div>`

  const barPin = pin(1, '#c=guest_channel&k=guest_key&m=w 永不上传服务端', 'top:22px; right:8px;', true)
  return webDualWrap('relay.yuler.cc/guest', '#c=9f2a&k=•••&m=w', mob, desk, [
    '<b>手机 + 桌面浏览器双形态</b>：同一份嵌入式静态页响应式适配手机扫码与临时借用电脑浏览器',
  ], barPin)
}
