// Shared by the home states and their overlays.
(function () {
  const { ico, pin, navBar, wrapPhone } = IOS
  IOS.dock = (home = true, annotated = false) => `
    <div class="dock">
      <div class="ios-pill-btn">${ico('search')}Search history</div>
      ${home ? `<div class="ios-icon-btn">${ico('bolt')}
        ${annotated ? pin(2, '打开系统快捷指令创建指南', 'right:-5px;top:-8px', true) : ''}
      </div>` : ''}
    </div>`

  const entries = [
    ['link', 'developer.apple.com/shortcuts', 'macmini · 2 min ago'],
    ['image', 'Garden.png', 'This iPhone · 42 KB · 9 min ago'],
    ['file', 'Release notes.pdf', 'macmini · 218 KB · 1 hr ago'],
    ['paste', '明天 10 点在一楼咖啡厅见', 'This iPhone · Yesterday'],
  ]
  IOS.home = (test = false, annotated = false) => `
    <div class="phone-nav">${navBar({ device: 'macmini' })}<b>AirClipboard</b></div>
    <div class="ios-scroll fresh">
      <section class="paper compose">
        <div class="line"><strong>${ico('paste')} Clipboard</strong>
          ${test ? '<span>Not tested</span>' : ico('reload')}</div>
        ${test ? `<div class="test-line">Paste from Other Apps
          <b class="glass-pill-sm blue">Quick Test</b>${pin(1,'只读测试，不发送内容','right:-8px;top:-11px',true)}</div>`
          : '<div class="snippet">周五发布前，记得更新快捷指令指南。</div>'}
        <div class="line actions"><span class="glass-pill-sm">${ico('image')} Photo ${ico('file')} File</span>
          <div class="ios-cta">${test ? 'Paste &amp; Preview' : ico('send')+' Broadcast'}</div>
        </div>
      </section>
      <div class="line history-head"><b>History</b><span>View All ${ico('chevR','sm')}</span></div>
      <div class="segments"><b>All</b><span>${ico('star','sm')} Starred</span><span>${ico('archive','sm')} Archived</span></div>
      <section class="paper">${entries.map(([icon,title,meta],i)=>`
        <div class="entry"><i class="tile">${ico(icon)}</i>
          <div>${title}<small>${ico(i%2?'arrowUp':'arrowDown','sm')} ${meta}</small></div>
          ${i===0 && annotated ? pin(1,'轻点详情，长按多选，左右滑动操作','top:10px;right:8px',true) : ''}
        </div>`).join('')}</section>
    </div>${IOS.dock(true,annotated)}`

  SCREENS['home-ready'] = () => wrapPhone(IOS.home(false,true), [
    '底部搜索覆盖所有历史，支持文本、链接和设备名。筛选后保留查询。',
    '闪电打开 05。发送后短暂显示路径与耗时，随后收起。',
  ])
  SCREENS['home-unverified'] = () => wrapPhone(IOS.home(true), [
    '未验证或读取失败才显示快速测试。成功后收起，可从设置复测。',
    '也可手动粘贴，进入 02b 核对内容后发送。',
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
