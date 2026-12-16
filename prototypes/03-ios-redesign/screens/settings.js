// Row 04 — Settings (Live Sync & Paste Status · Routes & Diagnostics)
(function () {
  const { ico, pin, wrapPhone } = window.IOS

  window.SCREENS['settings-general'] = () => wrapPhone(`
    <div class="ios-nav">
      <div class="ios-icon-btn">${ico('chevL')}</div>
      <span class="ios-nav-title">Settings</span>
      <span style="width:32px"></span>
    </div>
    <div class="ios-scroll">
      <div>
        <div class="ios-sec-head"><span class="ios-sec-title">Live Receive</span></div>
        <div class="ios-card">
          <div class="s-row">
            <div class="s-left">
              <span class="s-ico green">${ico('bolt', 'sm')}</span>
              <div>
                <div class="s-title">Real-time Sync</div>
                <div class="s-sub">WebSocket on LAN / Relay · 2s fallback</div>
              </div>
            </div>
            <div class="ios-switch on"></div>
            ${pin(1, '新增前台实时接收：LAN/Tailscale 与 Relay 统一走 WebSocket，断连自动降级 2-3s 轻量轮询', 'top:6px;right:56px', true)}
          </div>
          <div class="s-row">
            <div class="s-left">
              <span class="s-ico">${ico('copy', 'sm')}</span>
              <div>
                <div class="s-title">Auto-copy Incoming</div>
                <div class="s-sub">Write PC pushes to iPhone clipboard</div>
              </div>
            </div>
            <div class="ios-switch on"></div>
          </div>
        </div>
      </div>

      <div>
        <div class="ios-sec-head"><span class="ios-sec-title">Paste from Other Apps</span></div>
        <div class="ios-card">
          <div class="s-row">
            <div class="s-left">
              <span class="s-ico amber">${ico('paste', 'sm')}</span>
              <div>
                <div class="s-title">Permission Status</div>
                <div class="s-sub">Avoids iOS prompt on auto-read &amp; Shortcuts</div>
              </div>
            </div>
            <span class="bc-badge amber">Not Verified</span>
            ${pin(2, '原首页 Allow Paste 移入 Settings，展示「未验证 / 已配置」状态（iOS 无系统查询 API，通过一键测试验证）', 'top:6px;right:88px', true)}
          </div>
          <div class="s-row">
            <div class="s-left"><div class="s-title" style="color:var(--ios-blue)">Open iOS Settings</div></div>
            ${ico('chevR', 'sm')}
          </div>
          <div class="s-row">
            <div class="s-left"><div class="s-title" style="color:var(--ios-blue)">Test Paste &amp; Mark Configured</div></div>
            <span class="s-val">Verify ›</span>
          </div>
        </div>
      </div>

      <div>
        <div class="ios-sec-head"><span class="ios-sec-title">Paired Devices</span></div>
        <div class="ios-card">
          <div class="s-row">
            <div class="s-left">
              <span class="ios-dot green"></span>
              <div class="s-title">yule-omarchy</div>
            </div>
            <span class="s-val ok">Active</span>
          </div>
          <div class="s-row">
            <div class="s-left" style="color:var(--ios-blue)">
              ${ico('qr', 'sm')}<div class="s-title">Add Device (Scan QR)</div>
            </div>
          </div>
        </div>
      </div>

      <div>
        <div class="ios-sec-head"><span class="ios-sec-title">Clipboard History</span></div>
        <div class="ios-card">
          <div class="s-row">
            <div class="s-title">Auto-read on open</div>
            <div class="ios-switch on"></div>
          </div>
          <div class="s-row">
            <div class="s-title" style="color:var(--ios-red)">Clear History for All Devices</div>
          </div>
        </div>
      </div>
    </div>
  `, [
    '新增 Live Receive 分区：前台实时推送 + 收到自动写入 iPhone 剪贴板开关。',
    '原首页 Allow Paste 迁入 Settings，提供状态徽标、一键跳转系统设置与一键测试验证。',
  ])

  window.SCREENS['settings-routes'] = () => wrapPhone(`
    <div class="ios-nav">
      <div class="ios-icon-btn">${ico('chevL')}</div>
      <span class="ios-nav-title">Settings</span>
      <span style="width:32px"></span>
    </div>
    <div class="ios-scroll">
      <div>
        <div class="ios-sec-head">
          <span class="ios-sec-title">Routes</span>
          <span class="ios-link">Test</span>
        </div>
        <div class="ios-card">
          <div class="s-row">
            <div class="s-left">
              <span class="s-ico">${ico('wifi', 'sm')}</span>
              <div>
                <div class="s-title">LAN</div>
                <div class="s-sub">192.168.20.189 · WS Connected</div>
              </div>
            </div>
            <span class="s-val ok">19 ms</span>
            ${pin(1, '原首页 Routes 完整迁入 Settings，展示 LAN/Tailscale/Relay 延迟、WS 状态与 Test 测速', 'top:6px;right:56px', true)}
          </div>
          <div class="s-row">
            <div class="s-left">
              <span class="s-ico indigo">${ico('mesh', 'sm')}</span>
              <div>
                <div class="s-title">Tailscale</div>
                <div class="s-sub">100.89.181.44</div>
              </div>
            </div>
            <span class="s-val">Unreachable</span>
          </div>
          <div class="s-row">
            <div class="s-left">
              <span class="s-ico gray">${ico('cloud', 'sm')}</span>
              <div>
                <div class="s-title">Relay</div>
                <div class="s-sub">relay.airclipboard.app</div>
              </div>
            </div>
            <span class="s-val">Standby</span>
          </div>
        </div>
        <div class="ios-footer">Push, Pull, and Live Sync try LAN or Tailscale first and fall back to the E2EE Relay.</div>
      </div>

      <div>
        <div class="ios-sec-head"><span class="ios-sec-title">Shortcuts &amp; Triggers</span></div>
        <div class="ios-card">
          <div class="s-row">
            <div class="s-left">
              <span class="s-ico indigo">${ico('bolt', 'sm')}</span>
              <div>
                <div class="s-title">Setup Guide &amp; Triggers</div>
                <div class="s-sub">Control Center, Action Button, Back Tap</div>
              </div>
            </div>
            ${ico('chevR', 'sm')}
            ${pin(2, '即使首页收起了 Shortcuts 卡片，仍可随时从 Settings 打开可视化引导指南', 'top:6px;right:24px', true)}
          </div>
        </div>
      </div>

      <div>
        <div class="ios-sec-head"><span class="ios-sec-title">Active Channel</span></div>
        <div class="ios-card">
          <div class="s-row"><div class="s-title">This iPhone</div><span class="s-val">Yule's iPhone</span></div>
          <div class="s-row"><div class="s-title">Target</div><span class="s-val">yule-omarchy</span></div>
          <div class="s-row"><div class="s-title">Channel</div><span class="s-val code">ch_9f4a…2c1e</span></div>
          <div class="s-row"><div class="s-title">Direct Endpoints</div><span class="s-val">2</span></div>
        </div>
      </div>
    </div>
  `, [
    'Routes 从首页整体移入 Settings，降低首页噪音，同时保留完整诊断与手动 Test 能力。',
    'Settings 内同时保留 Shortcuts 引导入口与 Active Channel 诊断信息。',
  ])
})()
