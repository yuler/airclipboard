// Row 03: 多组切换与扫码入组 (Group Switcher + Invite QR)
(function () {
  const { pin, notesList, macDesktop, qrGrid } = window.UI

  function renderMac() {
    const inner = `
      <div class="mac-two-col">
        <div class="mac-menu-drop" style="position:relative">
          <div class="drop-title">设备组（完全隔离密钥与历史）</div>
          <div class="drop-item on">
            <i class="dot ok"></i>
            <div><strong>个人组</strong><span>MacBook · iPhone · Linux</span></div>
            <span class="chk">✓</span>
          </div>
          <div class="drop-item">
            <i class="dot idle"></i>
            <div><strong>公司组</strong><span>Work Mac · iPhone</span></div>
          </div>
          <div class="drop-sep"></div>
          <div class="drop-act">＋ 新建设备组…</div>
          <div class="drop-act">⊞ 扫码 / 粘贴链接加入组…</div>
          ${pin(1, '多组管理：每个组独立 256-bit Master Secret、独立 channel_id 与历史队列，切换组即切换当前广播目标与历史视图', 'top:-8px;right:-8px', true)}
        </div>

        <div class="mac-qr-card" style="position:relative">
          <div class="qr-head">
            <strong>邀请设备加入「个人组」</strong>
            <span>其他 Mac / iPhone / Linux 扫码即入组</span>
          </div>
          ${qrGrid()}
          <div class="peer-chips">
            <span class="peer-chip"><i class="dot ok"></i>iPhone · LAN</span>
            <span class="peer-chip"><i class="dot ok"></i>Linux · Tailscale</span>
          </div>
          <div class="code uri-box">airclipboard://group?n=个人组&amp;s=…</div>
          ${pin(2, '入组二维码携带组名、Master Secret 与端点提示；新设备扫码后自动加入同一加密频道并拉取当前队列', 'bottom:-10px;right:8px', true)}
        </div>
      </div>`

    return (
      macDesktop(inner, { active: true, status: '个人组 · 3 设备' }) +
      notesList([
        '支持创建多个组（如个人组、公司组），每组独立密钥与共享历史队列。',
        '所有成员地位对等，任意一台已入组设备都可以展示二维码邀请新设备加入。',
      ])
    )
  }

  function renderIos() {
    const html = `
      <div class="ios-app">
        <div class="ios-nav">
          <strong style="font-size:15px">切换或管理设备组</strong>
          <span class="ios-done">完成</span>
        </div>

        <div class="ios-group-list" style="position:relative">
          <div class="ios-grp-row on">
            <div>
              <strong>个人组</strong>
              <span>3 台设备 · LAN 直连 (12 ms)</span>
            </div>
            <span class="chk">✓</span>
          </div>
          <div class="ios-grp-row">
            <div>
              <strong>公司组</strong>
              <span>2 台设备 · Relay 待命</span>
            </div>
          </div>
          ${pin(1, '轻触切换当前活跃组：App 主界面、控制中心快捷指令和 Share Extension 都会自动指向当前活跃组', 'top:-8px;right:8px', true)}
        </div>

        <div class="ios-action-pair">
          <span class="ios-pill-btn pri">⊞ 扫码加入组</span>
          <span class="ios-pill-btn">＋ 新建组</span>
        </div>

        <div class="ios-qr-sheet" style="position:relative">
          <div class="qr-head">
            <strong>邀请新设备加入「个人组」</strong>
            <span>用新 Mac 或其他手机扫描此码</span>
          </div>
          ${qrGrid()}
          ${pin(2, 'iPhone 同样可作为建组/邀请方，不强制必须先在电脑上创建组', 'bottom:-8px;left:10px')}
        </div>
      </div>`

    return (
      BOARD.frame('phone', html) +
      notesList([
        '彻底替代旧版“按单台电脑配对并切换目标”，升级为以「组」为单位的多设备共享空间。',
        'iPhone 既可以扫码加入已有组，也可以直接新建组并亮码给 Mac 扫描。',
      ])
    )
  }

  window.SCREENS['group'] = (v) => (v === 'mac' ? renderMac() : renderIos())
})()
