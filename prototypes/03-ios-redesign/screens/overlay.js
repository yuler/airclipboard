// Row 02 — Device Switcher Menu & Broadcast Confirm Sheet
(function () {
  const { ico, pin, wrapPhone } = window.IOS

  window.SCREENS['switcher-menu'] = () => wrapPhone(`
    ${IOS.home()}
    <div class="ios-backdrop"></div>
    <div class="ios-popover">
      <div class="pop-item active" style="font-weight:600;position:relative">
        <div style="display:flex;align-items:center;gap:8px">
          <span class="ios-dot green"></span>
          <div>
            <div>macmini</div>
            <div style="font-size:10.5px;color:var(--ios-green);font-weight:500">LAN · 19 ms</div>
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

  SCREENS['broadcast-confirm'] = () => wrapPhone(`
    ${IOS.home()}
    <div class="ios-backdrop"></div>
    <div class="ios-sheet confirm">
      <div class="sheet-grab"></div>
      <div class="line"><span class="glass-pill-sm blue">Cancel</span><b>Send to macmini</b>${ico('shield')}</div>
      <div class="landscape">${ico('image','lg')}${pin(1,'上拉展开预览，向下滑动取消','right:10px;top:10px',true)}</div>
      <div class="line"><b>Garden.png</b><span>1170 × 840 · 42 KB</span></div>
      <div class="ios-cta">${ico('send')} Broadcast</div>
    </div>
  `, [
    '普通文本直接发送。手动粘贴或发送附件时，先确认目标和预览。',
    '超限时在文件名下说明原因并禁用发送。取消后保留原内容。',
  ])
})()
