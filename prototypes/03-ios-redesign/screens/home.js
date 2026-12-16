// Row 01 — Home (Ready · Unverified Paste · Unpaired)
(function () {
  const { ico, pin, navBar, wrapPhone } = window.IOS

  window.SCREENS['home-ready'] = () => wrapPhone(`
    ${navBar({
      device: 'yule-omarchy',
      dot: 'green',
      leftPin: pin(1, '左侧胶囊同时承担设备切换与实时连通状态（绿点 = LAN/WS 已连）；菜单内自带 Scan New Device', 'top:-8px;right:-10px'),
      rightPin: pin(2, '移除旧版顶部重复的扫码图标，右上角只保留设置入口', 'top:-8px;right:-8px', true),
    })}
    <div class="ios-scroll">
      <div class="bc-card">
        <div class="bc-top">
          <span class="bc-badge">${ico('bolt', 'sm')} NEW · From Clipboard</span>
          <span style="font-size:11px;color:var(--ios-sub)">Text · 142 chars</span>
        </div>
        <div class="bc-preview">
          <div style="flex:1;min-width:0">
            <div class="bc-preview-text">https://github.com/yuler/airclipboard/pull/54 — fix LAN auto-broadcast &amp; disable relay save</div>
            <div class="bc-meta">Auto-read on open · Ready to send to yule-omarchy</div>
          </div>
        </div>
        <div class="bc-actions">
          <div class="bc-formats">
            <span class="bc-fmt-chip">Text</span>
            <span class="bc-fmt-chip">Image</span>
            <span class="bc-fmt-chip">File</span>
          </div>
          <div class="ios-cta">${ico('send', 'sm')}<span>Broadcast</span>${pin(3, '已授权 Allow Paste 时直接展示当前剪贴板预览，点一下立刻广播，无需二次确认弹窗', 'top:-10px;right:-6px', true)}</div>
        </div>
      </div>

      <div>
        <div class="ios-sec-head">
          <span class="ios-sec-title">History</span>
          <span class="ios-link">View All (11) ›</span>
        </div>
        <div class="ios-filters">
          <span class="ios-chip active">All</span>
          <span class="ios-chip">${ico('star', 'sm')} Starred</span>
          <span class="ios-chip">${ico('archive', 'sm')} Archived</span>
        </div>
        <div class="ios-card">
          <div class="h-row incoming">
            <div class="h-body">
              <div class="h-title">修复 Disable Relay 保存不生效 + 纯 LAN 自动广播失效</div>
              <div class="h-sub">${ico('arrowDown', 'sm')}<span>yule-omarchy · Just now · Auto-copied</span><span class="star-inline">${ico('star', 'sm')}</span></div>
            </div>
            ${pin(4, 'PC 推来新内容时前台 WS/轮询自动接收置顶高亮，并默认写入 iPhone 剪贴板；去掉行尾冗余按钮，保持极简', 'top:6px;right:8px', true)}
          </div>
          <div class="h-row">
            <div class="h-body">
              <div class="h-title">airclipboard feat/omarchy-plugin &gt; mise run plugin:omarchy:reload</div>
              <div class="h-sub">${ico('arrowDown', 'sm')}<span>yule-omarchy · 4m ago</span></div>
            </div>
          </div>
          <div class="h-row">
            <div class="h-body">
              <div class="h-title">之前设计「已连接设备 / Connected Devices」卡片说明...</div>
              <div class="h-sub">${ico('arrowUp', 'sm')}<span>This iPhone · 12m ago</span></div>
            </div>
          </div>
        </div>
      </div>

      <div class="sc-compact">
        <div class="sc-icon-badge">${ico('bolt', 'sm')}</div>
        <div style="flex:1;min-width:0">
          <div style="font-size:12.5px;font-weight:600">Shortcuts Quick Triggers</div>
          <div style="font-size:11px;color:var(--ios-sub)">Control Center · Action Button · Back Tap</div>
        </div>
        ${ico('chevR', 'sm')}
        ${pin(5, 'Routes 与 Allow Paste 已移入 Settings；首页底部只留轻量引导卡片，点击打开可视化触发指南', 'top:-8px;right:10px', true)}
      </div>
    </div>
  `, [
    '顶栏精简：去掉右侧重复扫码按钮；绿点代表实时通道已连接。',
    'Broadcast 卡片自动读取剪贴板（支持文本/图片/文件）并一键直发。',
    'Recent 改名 History：支持 All/Starred/Archived 筛选，收到 PC 推送自动置顶并写入系统剪贴板。',
    'Routes 与 Allow Paste 迁入 Settings；底部仅留可收起的 Shortcuts 引导入口。',
  ])

  window.SCREENS['home-unverified'] = () => wrapPhone(`
    ${navBar({ device: 'yule-omarchy', dot: 'green' })}
    <div class="ios-scroll">
      <div class="bc-card muted">
        <div class="bc-top">
          <span class="bc-badge amber">${ico('paste', 'sm')} Paste Prompt Guard</span>
          <span class="ios-link">Configure ›</span>
        </div>
        <div style="font-size:12px;color:var(--ios-sub)">
          Allow Paste is not verified yet. Tap the native Paste button below to read without system prompts.
        </div>
        <div class="bc-actions">
          <div class="bc-formats">
            <span class="bc-fmt-chip">Text</span>
            <span class="bc-fmt-chip">Image</span>
            <span class="bc-fmt-chip">File</span>
          </div>
          <div class="ios-cta">${ico('paste', 'sm')}<span>Paste &amp; Preview</span>${pin(1, '未开启 Allow Paste 时不静默读剪贴板，改用原生 PasteButton 读取并弹出 Confirm Sheet', 'top:-10px;right:-6px', true)}</div>
        </div>
      </div>

      <div>
        <div class="ios-sec-head">
          <span class="ios-sec-title">History · Rich Formats</span>
          <span class="ios-link">View All (11) ›</span>
        </div>
        <div class="ios-filters">
          <span class="ios-chip active">All</span>
          <span class="ios-chip">${ico('star', 'sm')} Starred</span>
          <span class="ios-chip">${ico('archive', 'sm')} Archived</span>
        </div>
        <div class="ios-card">
          <div class="h-row">
            <div class="h-thumb">${ico('image')}</div>
            <div class="h-body">
              <div class="h-title">Screenshot_2026-12-16.png</div>
              <div class="h-sub">${ico('arrowDown', 'sm')}<span>yule-omarchy · 1170×840 · 42 KB</span></div>
            </div>
            ${pin(2, 'History 行内原生支持图片缩略图、尺寸与文件大小预览，点击展开大图详情 Sheet', 'top:6px;right:8px', true)}
          </div>
          <div class="h-row">
            <div class="h-thumb file">${ico('file')}</div>
            <div class="h-body">
              <div class="h-title">airclipboard-spec-v2.md</div>
              <div class="h-sub">${ico('arrowUp', 'sm')}<span>This iPhone · File · 18 KB · 6m ago</span><span class="star-inline">${ico('star', 'sm')}</span></div>
            </div>
          </div>
          <div class="h-row">
            <div class="h-thumb file">${ico('link')}</div>
            <div class="h-body">
              <div class="h-title">https://github.com/yuler/airclipboard/pull/54</div>
              <div class="h-sub">${ico('arrowDown', 'sm')}<span>yule-omarchy · URL · 9m ago</span></div>
            </div>
          </div>
        </div>
      </div>

      <div class="ios-toast blue">${ico('shield', 'sm')} E2EE · LAN 19ms · WebSocket Live</div>
    </div>
  `, [
    '未配置 Allow Paste 时优雅降级为 PasteButton，彻底避免 iOS 系统粘贴弹窗骚扰。',
    'History 支持文本、图片（带缩略图）、文件、链接等多格式条目。',
  ])

  window.SCREENS['home-unpaired'] = () => wrapPhone(`
    ${navBar({
      unpaired: true,
      leftPin: pin(1, '无已配对设备时，左上角胶囊直接变为「Scan QR」主操作按钮', 'top:-8px;right:-10px'),
    })}
    <div class="empty-box">
      <div class="empty-orb">${ico('qr', 'lg')}</div>
      <div style="font-size:17px;font-weight:700;letter-spacing:-0.01em">Pair Your First Device</div>
      <div style="font-size:12.5px;color:var(--ios-sub);max-width:250px">
        Scan the QR code from AirClipboard on your Mac, Linux, or Windows PC to sync clipboards end-to-end encrypted.
      </div>
      <div class="ios-cta full" style="max-width:240px;margin-top:4px">
        ${ico('qr', 'sm')}<span>Scan QR Code</span>
        ${pin(2, '空态主 CTA 与顶栏扫码入口保持一致，直接唤起相机扫码配对', 'top:-10px;right:-6px', true)}
      </div>
      <div class="ios-cta soft full" style="max-width:240px">
        ${ico('paste', 'sm')}<span>Paste Pairing URI</span>
      </div>
      <div style="font-size:11px;color:var(--ios-muted);margin-top:8px">
        Direct LAN · Tailscale · Blind E2EE Relay
      </div>
    </div>
  `, [
    '无设备时顶栏左侧自动切换为「Scan QR」，去掉空壳设备切换器。',
    '提供扫码与粘贴 Pairing URI 双入口，首次配对路径最短。',
  ])
})()
