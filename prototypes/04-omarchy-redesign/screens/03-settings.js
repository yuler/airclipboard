// Row 03: Settings — 03a (General Clean), 03b (General ? Hotkey Hints ON), 03c (Network ? Hotkey Hints ON)
;(function () {
  const { ic, hkd, pin, panel } = window.OM

  function renderGeneral(showHkd) {
    return panel(
      `
      <div class="om-head">
        <span style="position:relative;display:inline-flex;align-items:center;gap:6px;padding-right:24px;">
          ${ic('arrow-left', 'ic-sm om-dim')}
          <span class="om-bold">Settings</span>
          ${hkd('Esc', showHkd, 'corner')}
        </span>
        <span class="om-grow"></span>
        <span class="om-dot ok"></span>
        <span class="om-dim om-xs">dev · 192.168.20.189</span>
        ${!showHkd ? pin(1, '单行返回头替代三层堆叠，Daemon 版本与 LAN IP 并入右端，省去独立 About 卡片', 'top: -12px; right: 6px;', true) : ''}
      </div>
      <div class="om-tabs">
        <span class="om-tab on" style="position:relative;padding-right:${showHkd ? '16px' : '2px'};">General${hkd('1', showHkd, 'corner')}</span>
        <span class="om-tab" style="position:relative;padding-right:${showHkd ? '16px' : '2px'};">Network${hkd('2', showHkd, 'corner')}</span>
        <span class="om-grow"></span>
        <span class="om-dim om-xs" style="position:relative;display:inline-flex;align-items:center;gap:4px;padding:2px ${showHkd ? '16px' : '4px'} 4px 4px;">
          ${ic('refresh', 'ic-xs')} Restart
          ${hkd('r', showHkd, 'corner')}
        </span>
      </div>

      <div class="om-sec"><span>Behavior</span></div>
      <div class="om-row om-row-between ${showHkd ? 'sel' : ''}">
        <span>Launch at login (systemd)</span>
        <span class="om-toggle on"></span>
      </div>
      <div class="om-row om-row-between">
        <span>Auto-write incoming</span>
        <span class="om-toggle on"></span>
      </div>
      <div class="om-row om-row-between">
        <span>Auto-broadcast every copy</span>
        <span class="om-toggle on"></span>
        ${!showHkd ? pin(2, 'Omarchy 原生扁平开关与输入框，零嵌套卡片，一屏展示完毕无需滚动', 'top: 3px; right: 42px;', true) : pin(1, '核心动作键（Esc/1/2/r/c/Shift+Del）用右上角角标标注；行为开关通过 ↑↓ + Space 聚焦切换', 'top: 3px; right: 42px;', true)}
      </div>

      <div class="om-sep"></div>
      <div class="om-sec"><span>Device</span></div>
      <div style="display:flex;gap:6px;align-items:center;">
        <div class="om-input om-grow">yule-omarchy</div>
        <span class="om-btn pri">Save${hkd('↵', showHkd, 'corner')}</span>
      </div>

      <div class="om-sec">
        <span>Hyprland Shortcuts</span>
        <span class="om-acc om-xs" style="position:relative;display:inline-flex;align-items:center;gap:4px;padding:2px ${showHkd ? '16px' : '4px'} 2px 4px;">
          ${ic('copy', 'ic-xs')} Copy
          ${hkd('c', showHkd, 'corner')}
        </span>
      </div>
      <code class="code om-code">o.bind("SUPER SHIFT, V", "omarchy-shell airclipboard overlay")<br/>o.bind("SUPER SHIFT, B", "airclipboard push")</code>

      <div class="om-sep"></div>
      <div class="om-foot-row" style="padding-top:${showHkd ? '6px' : '0'};">
        <span class="om-dim om-sm">Shared history (20)</span>
        <span class="om-urg om-sm om-bold" style="position:relative;display:inline-flex;align-items:center;gap:4px;padding:2px 4px;">
          ${ic('trash', 'ic-xs')} Clear All
          ${hkd('Shift+Del', showHkd, 'above')}
        </span>
        <span class="om-help-trigger ${showHkd ? 'on' : ''}" title="Toggle ? shortcuts">${ic('help', 'ic-sm')}</span>
      </div>

      ${showHkd ? `
      <div class="om-tip-bar" style="justify-content:space-between;">
        <span><kbd>↑↓</kbd>select · <kbd>Space</kbd>toggle</span>
        <span><kbd>?</kbd>hide</span>
      </div>
      ` : ''}
      `,
      showHkd
        ? [
            'Settings ? 开启态：Tab（1/2）、重启（r）、复制绑定（c）、清空历史（Shift+Del）均带右上角角标',
            '底部提示条仅保留开关导航提示（↑↓ 选中 · Space 切换 · ? 隐藏）',
          ]
        : [
            '默认干净态：零角标干扰，一屏看完常用设置与 bindings.lua 快捷键片段',
          ]
    )
  }

  window.SCREENS['settings-general'] = () => renderGeneral(false)
  window.SCREENS['settings-general-hkd'] = () => renderGeneral(true)

  window.SCREENS['settings-network'] = function () {
    return panel(
      `
      <div class="om-head">
        <span style="position:relative;display:inline-flex;align-items:center;gap:6px;padding-right:24px;">
          ${ic('arrow-left', 'ic-sm om-dim')}
          <span class="om-bold">Settings</span>
          ${hkd('Esc', true, 'corner')}
        </span>
        <span class="om-grow"></span>
        <span class="om-dot ok"></span>
        <span class="om-dim om-xs">LAN :47890</span>
      </div>
      <div class="om-tabs">
        <span class="om-tab" style="position:relative;padding-right:16px;">General${hkd('1', true, 'corner')}</span>
        <span class="om-tab on" style="position:relative;padding-right:16px;">Network${hkd('2', true, 'corner')}</span>
      </div>

      <div class="om-sec"><span>LAN Direct</span><span class="om-ok om-xs">● Listening</span></div>
      <div style="display:flex;gap:6px;align-items:center;margin-bottom:4px;">
        <span class="om-dim om-sm" style="width:40px;">Port</span>
        <div class="om-input om-grow">47890</div>
        <span class="om-btn">Apply</span>
      </div>
      <div class="om-dim om-xs" style="padding-left:46px;">http://192.168.20.189:47890 · UFW allowed</div>

      <div class="om-sep"></div>
      <div class="om-sec"><span>Blind Relay</span></div>
      <div class="om-row om-row-between sel">
        <span>Enable cross-network relay</span>
        <span class="om-toggle on"></span>
      </div>
      <div style="display:flex;flex-direction:column;gap:6px;margin-top:6px;">
        <div class="om-input">https://relay.example.com</div>
        <div class="om-input om-dim">•••••••••• (token configured)</div>
      </div>
      <div style="display:flex;gap:8px;margin-top:10px;position:relative;">
        <span class="om-btn om-grow">Test${hkd('t', true, 'corner')}</span>
        <span class="om-btn pri om-grow">Save${hkd('↵', true, 'corner')}</span>
        ${pin(1, 'Network 页支持 [t] 测试 Relay 连通性与 [↵] 保存；UFW 仅拦截时展开告警条', 'top: -22px; right: 6px;', true)}
      </div>

      <div class="om-sep"></div>
      <div class="om-foot-row">
        <span class="om-muted om-xs">LAN-first · E2EE</span>
        <span class="om-help-trigger on" title="Toggle ? shortcuts">${ic('help', 'ic-sm')}</span>
      </div>

      <div class="om-tip-bar" style="justify-content:space-between;">
        <span><kbd>↑↓</kbd>select · <kbd>Space</kbd>toggle</span>
        <span><kbd>?</kbd>hide</span>
      </div>
      `,
      [
        'Network 页同步演示 ? 开启态（t 测试、↵ 保存、1/2 切 Tab、Esc 返回）',
      ]
    )
  }
})()
