// Row 05 — Shortcuts Visual Onboarding & Paste Permission Walkthrough
(function () {
  const { ico, pin, navBar, wrapPhone } = window.IOS

  window.SCREENS['shortcuts-guide'] = () => wrapPhone(`
    ${navBar({ device: 'yule-omarchy', dot: 'green' })}
    <div class="ios-backdrop"></div>
    <div class="ios-sheet tall">
      <div class="sheet-grab"></div>
      <div class="sheet-head">
        <span style="font-size:14px;font-weight:650">Quick Triggers Guide</span>
        <span class="ios-link" style="font-weight:600">Done</span>
      </div>
      <div class="sheet-body">
        <div style="font-size:12px;color:var(--ios-sub)">
          Trigger <strong>Broadcast</strong> or <strong>Pull Latest</strong> from anywhere on iOS without opening the app:
        </div>

        <div class="guide-card">
          <div class="guide-anim">
            <span class="pulse-ring"></span>
            ${ico('sliders', 'lg')}
          </div>
          <div style="flex:1;min-width:0">
            <div style="font-size:13px;font-weight:650">1. Control Center</div>
            <div style="font-size:11.5px;color:var(--ios-sub);margin-top:2px">Swipe down from top-right → tap <strong>+</strong> → search <strong>AirClipboard</strong> → add Push / Pull tile.</div>
          </div>
          ${pin(1, '用带脉冲微动画的图示卡片替代原版大段纯文字，让用户一眼看懂怎么加到控制中心', 'top:6px;right:6px', true)}
        </div>

        <div class="guide-card">
          <div class="guide-anim amber">
            <span class="pulse-ring"></span>
            ${ico('phone', 'lg')}
          </div>
          <div style="flex:1;min-width:0">
            <div style="font-size:13px;font-weight:650">2. Action Button</div>
            <div style="font-size:11.5px;color:var(--ios-sub);margin-top:2px">Settings › Action Button › Shortcut → pick <strong>Push Clipboard</strong> for instant one-press sync.</div>
          </div>
        </div>

        <div class="guide-card">
          <div class="guide-anim indigo">
            <span class="pulse-ring"></span>
            ${ico('tap', 'lg')}
          </div>
          <div style="flex:1;min-width:0">
            <div style="font-size:13px;font-weight:650">3. Back Tap</div>
            <div style="font-size:11.5px;color:var(--ios-sub);margin-top:2px">Settings › Accessibility › Touch › Back Tap → assign Double Tap to <strong>Push Clipboard</strong>.</div>
          </div>
        </div>

        <div style="margin-top:auto;display:flex;flex-direction:column;gap:8px;position:relative">
          <div class="shortcuts-sys-pill">
            <span class="sc-icon-badge" style="width:22px;height:22px;border-radius:6px">${ico('bolt', 'sm')}</span>
            <span>Open AirClipboard Shortcuts</span>
          </div>
          <div style="text-align:center;font-size:11px;color:var(--ios-sub)">
            Tip: Enable <strong>Allow Paste</strong> so shortcuts run silently.
          </div>
          ${pin(2, '原生 ShortcutsLink 系统胶囊收敛到指南底部，配合上方图文步骤不再让人迷茫', 'top:-10px;right:8px', true)}
        </div>
      </div>
    </div>
  `, [
    '把原版晦涩的纯文字说明改造成 3 张带动画图标与明确路径的步骤卡片。',
    '保留原生 AirClipboard shortcuts 系统按钮在指南底部，一键直达快捷指令 App。',
  ])

  window.SCREENS['shortcuts-paste-check'] = () => wrapPhone(`
    ${navBar({ device: 'yule-omarchy', dot: 'green' })}
    <div class="ios-backdrop"></div>
    <div class="ios-sheet tall">
      <div class="sheet-grab"></div>
      <div class="sheet-head">
        <span style="font-size:14px;font-weight:650">Allow Paste Setup</span>
        <span class="ios-link" style="font-weight:600">Done</span>
      </div>
      <div class="sheet-body">
        <div class="ios-card ios-card-pad" style="display:flex;align-items:center;justify-content:space-between">
          <div>
            <div style="font-size:13px;font-weight:650">Current Status</div>
            <div style="font-size:11px;color:var(--ios-sub)">Verified by silent paste test</div>
          </div>
          <span class="bc-badge green">${ico('check', 'sm')} Configured</span>
        </div>

        <div class="ios-card ios-card-pad" style="display:flex;flex-direction:column;gap:8px;position:relative">
          <div style="font-size:11.5px;font-weight:600;color:var(--ios-sub)">iOS Settings Path</div>
          <div style="font-size:12px;font-weight:600">Settings › AirClipboard › Paste from Other Apps</div>
          <div class="ios-card" style="background:var(--ios-card-2)">
            <div class="s-row"><span class="s-title" style="color:var(--ios-sub)">Ask</span></div>
            <div class="s-row"><span class="s-title" style="color:var(--ios-sub)">Deny</span></div>
            <div class="s-row" style="background:var(--ios-blue-soft)">
              <span class="s-title" style="color:var(--ios-blue);font-weight:700">Allow</span>
              <span style="color:var(--ios-blue)">${ico('check', 'sm')}</span>
            </div>
          </div>
          ${pin(1, '直观模拟系统设置里的 Ask / Deny / Allow 三选项，高亮提示选择 Allow', 'top:8px;right:8px', true)}
        </div>

        <div style="margin-top:auto;display:flex;flex-direction:column;gap:8px;position:relative">
          <div class="ios-cta full">${ico('gear', 'sm')}<span>Open AirClipboard in Settings</span></div>
          <div class="ios-cta soft full">${ico('shield', 'sm')}<span>Test Paste Now</span></div>
          <div style="font-size:11px;color:var(--ios-sub);text-align:center">
            If no system paste banner pops up during Test, status flips to <strong>Configured ✓</strong>.
          </div>
          ${pin(2, '由于 iOS 不开放查询接口，点击「Test Paste Now」实测无系统弹窗即可确认并标记为 Configured ✓', 'top:-10px;right:8px', true)}
        </div>
      </div>
    </div>
  `, [
    '用可视化的 iOS 设置路径模拟图指导用户把 Paste from Other Apps 设为 Allow。',
    '诚实应对 iOS API 限制：通过一键 Test Paste 实测无弹窗，将状态切换为 Configured ✓。',
  ])
})()
