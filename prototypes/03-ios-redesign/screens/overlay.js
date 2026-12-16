// Row 02 — Device Switcher Menu & Broadcast Confirm Sheet
(function () {
  const { ico, pin, navBar, wrapPhone } = window.IOS

  window.SCREENS['switcher-menu'] = () => wrapPhone(`
    ${navBar({ device: 'yule-omarchy', dot: 'green' })}
    <div class="ios-scroll" style="opacity:0.42">
      <div class="bc-card muted">
        <div class="bc-top"><span class="bc-badge">Broadcast</span></div>
        <div class="bc-preview"><div class="bc-preview-text">https://github.com/yuler/airclipboard/pull/54</div></div>
      </div>
      <div class="ios-card">
        <div class="h-row"><div class="h-body"><div class="h-title">修复 Disable Relay 保存不生效</div><div class="h-sub">yule-omarchy · 2m ago</div></div></div>
        <div class="h-row"><div class="h-body"><div class="h-title">mise run plugin:omarchy:reload</div><div class="h-sub">yule-omarchy · 4m ago</div></div></div>
      </div>
    </div>
    <div class="ios-backdrop"></div>
    <div class="ios-popover">
      <div class="pop-item active" style="font-weight:600;position:relative">
        <div style="display:flex;align-items:center;gap:8px">
          <span class="ios-dot green"></span>
          <div>
            <div>yule-omarchy</div>
            <div style="font-size:10.5px;color:var(--ios-green);font-weight:500">LAN · 19 ms · Live WS</div>
          </div>
        </div>
        ${ico('check', 'sm')}
        ${pin(1, 'iOS 26 液态玻璃（Liquid Glass）弹出菜单：从左上角胶囊平滑形变展开，选中项带玻璃高光胶囊', 'top:6px;right:-8px', true)}
      </div>
      <div class="pop-item">
        <div style="display:flex;align-items:center;gap:8px">
          <span class="ios-dot amber"></span>
          <div>
            <div>studio-linux</div>
            <div style="font-size:10.5px;color:var(--ios-sub)">Relay · Standby</div>
          </div>
        </div>
      </div>
      <div class="pop-item">
        <div style="display:flex;align-items:center;gap:8px">
          <span class="ios-dot gray"></span>
          <div>
            <div>macbook-pro</div>
            <div style="font-size:10.5px;color:var(--ios-sub)">Offline</div>
          </div>
        </div>
      </div>
      <div class="pop-div"></div>
      <div class="pop-item" style="color:var(--ios-blue);font-weight:600;position:relative">
        <div style="display:flex;align-items:center;gap:8px">
          ${ico('qr', 'sm')}<span>Scan New Device</span>
        </div>
        ${pin(2, '所有新增设备扫码收敛于此菜单（及 Settings），顶栏不再重复放置 QR 图标', 'top:8px;right:8px', true)}
      </div>
    </div>
  `, [
    '点击左上角液态玻璃胶囊平滑展开悬浮玻璃菜单，一目了然看到各设备的连通状态与延迟。',
    '菜单底部统一承载「Scan New Device」，消除顶栏冗余扫码按钮。',
  ])

  window.SCREENS['broadcast-confirm'] = () => wrapPhone(`
    ${navBar({ device: 'yule-omarchy', dot: 'green' })}
    <div class="ios-backdrop"></div>
    <div class="ios-sheet">
      <div class="sheet-grab"></div>
      <div class="sheet-head">
        <span class="ios-link">Cancel</span>
        <span style="font-size:14px;font-weight:650">Confirm Broadcast</span>
        <span class="ios-link" style="font-weight:700">Broadcast</span>
      </div>
      <div class="sheet-body">
        <div class="ios-card ios-card-pad" style="display:flex;align-items:center;justify-content:space-between;position:relative">
          <div style="display:flex;align-items:center;gap:7px;font-weight:600">
            ${ico('send', 'sm')}<span>yule-omarchy</span>
          </div>
          <span class="bc-badge">PNG Image · 42 KB</span>
          ${pin(1, '支持文本、图片、文件多种剪贴板类型，顶部显示目标设备与体积摘要', 'top:-8px;right:8px', true)}
        </div>

        <div class="ios-card ios-card-pad" style="display:flex;flex-direction:column;gap:8px;position:relative">
          <div class="img-preview">
            ${ico('image', 'lg')}
            <div style="font-size:12px;font-weight:600">1170 × 840 px · PNG</div>
            <div style="font-size:10.5px;opacity:0.85">Copied from Photos · Just now</div>
          </div>
          <div style="display:flex;justify-content:space-between;font-size:11px;color:var(--ios-sub)">
            <span>Route: LAN Direct (19 ms)</span>
            <span style="color:var(--ios-green);font-weight:600">E2EE Encrypted</span>
          </div>
          ${pin(2, '当未开启 Allow Paste 使用 PasteButton 读取，或从其他 App 分享大内容时弹出此确认 Sheet', 'bottom:8px;right:8px', true)}
        </div>

        <div class="ios-card ios-card-pad" style="background:var(--ios-card-2)">
          <div style="font-size:11px;font-weight:600;color:var(--ios-sub);margin-bottom:4px">Also supports text &amp; files</div>
          <div style="font-size:11.5px;color:var(--ios-sub)">Text shows selectable full content + 64 KiB limit warning; images &amp; files show thumbnail, dimensions, and size.</div>
        </div>
      </div>
    </div>
  `, [
    '未授权自动读取时，点 PasteButton 后弹出此确认 Sheet，所见即所发。',
    '扩展支持图片缩略图、尺寸、文件大小与超限警告，不再局限于纯文本。',
  ])
})()
