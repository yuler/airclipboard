// Row 01: Bar Popover — 01a (Clean Default), 01b (? Corner Hotkey Hints ON), 01c (Group Switcher)
;(function () {
  const { ic, hkd, pin, panel } = window.OM

  function renderMain(showHkd) {
    return panel(
      `
      <div class="om-head">
        <span style="position:relative;display:inline-flex;align-items:center;gap:6px;padding:2px 4px 2px 0;">
          <span class="om-dot ok"></span>
          <span class="om-bold">Personal</span>
          ${ic('chevron-down', 'ic-xs om-dim')}
          ${hkd('g', showHkd, 'corner')}
        </span>
        <span class="om-dim om-sm">· LAN Ready</span>
        <span class="om-grow"></span>
        <span class="om-icon-btn" title="Pause / Resume (Space)">${ic('pause', 'ic-sm')}${hkd('␣', showHkd, 'corner')}</span>
        <span class="om-icon-btn" title="Settings (s)">${ic('settings', 'ic-sm')}${hkd('s', showHkd, 'corner')}</span>
        ${!showHkd ? pin(1, '扁平顶栏：去盒去胶囊，全标准 Lucide SVG 图标，严格跟随 Tokyo Night 色板', 'top: -12px; right: 56px;', true) : pin(1, '统一右上角角标：分组 [g]、暂停 [␣]（Space，彻底避开 p 冲突）、设置 [s]，原图标零位移', 'top: -12px; right: 56px;', true)}
      </div>
      <div class="om-sep"></div>

      <div class="om-row hover">
        ${ic('send', 'ic-sm om-acc')}
        <span class="om-grow om-bold">Broadcast Clipboard</span>
        <span class="om-acc om-xs om-bold">Auto</span>
        ${hkd('b', showHkd, 'row')}
      </div>

      <div class="om-sec"><span>Devices</span><span class="om-muted">1 online</span></div>
      <div class="om-row">
        ${ic('smartphone', 'ic-sm om-ok')}
        <span class="om-bold om-trunc">iPhone 14 Pro</span>
        <span class="om-dim om-xs om-grow">LAN Direct</span>
        <span class="om-muted om-xs">12m</span>
      </div>

      <div class="om-sec">
        <span>Recent</span>
        <span class="om-acc om-xs">20 items</span>
      </div>
      <div class="om-row hover">
        ${ic('arrow-up', 'ic-xs om-dim')}
        <span class="om-grow om-trunc">Phase 2 | 9d4c9ce | 湿滑/砂石/结冰路面…</span>
        <span class="om-muted om-xs">12m</span>
        ${hkd('1', showHkd, 'row')}
      </div>
      <div class="om-row">
        ${ic('arrow-up', 'ic-xs om-dim')}
        <span class="om-grow om-trunc">/tmp/recap-poster-receipt.png</span>
        <span class="om-muted om-xs">18m</span>
        ${hkd('2', showHkd, 'row')}
      </div>
      <div class="om-row">
        ${ic('arrow-down-left', 'ic-xs om-acc')}
        <span class="om-grow om-trunc">https://docs.omarchy.org/shell/plugins</span>
        <span class="om-muted om-xs">24m</span>
        ${hkd('3', showHkd, 'row')}
      </div>

      <div class="om-row sel" style="margin-top:4px;">
        ${ic('history', 'ic-sm om-acc')}
        <span class="om-grow om-acc om-sm om-bold">Shared History</span>
        ${ic('arrow-up-right', 'ic-xs om-acc')}
        ${hkd('h', showHkd, 'row')}
        ${showHkd ? pin(2, '不替换任何左侧 SVG 图标：所有行/按钮的快捷键全部以右上角角标浮现，开关 ? 时零抖动', 'top: 4px; right: 26px;', true) : ''}
      </div>

      <div class="om-sep"></div>
      <div class="om-foot-row">
        <span class="om-row" style="margin:0;padding:3px 6px;gap:6px;">
          ${ic('qr-code', 'ic-sm om-dim')}
          <span class="om-sm">Invite QR</span>
          ${hkd('q', showHkd, 'corner')}
        </span>
        <span class="om-row" style="margin:0;padding:3px 6px;gap:6px;">
          ${ic('link', 'ic-sm om-dim')}
          <span class="om-sm">Guest</span>
          ${hkd('x', showHkd, 'corner')}
        </span>
        <span class="om-grow"></span>
        <span class="om-help-trigger ${showHkd ? 'on' : ''}" title="Toggle ? shortcuts">${ic('help', 'ic-sm')}</span>
        ${!showHkd ? pin(2, '默认零快捷键干扰，仅右下角留极淡 ? 图标；按 ? 切换至 01b 角标态', 'top: -12px; right: 2px;', true) : ''}
      </div>

      ${showHkd ? `
      <div class="om-tip-bar" style="justify-content:space-between;">
        <span><kbd>Tab</kbd>next panel · <kbd>Esc</kbd>close</span>
        <span><kbd>?</kbd>hide</span>
      </div>
      ` : ''}
      `,
      showHkd
        ? [
            '右上角浮动角标：原左侧 SVG 图标（↑/↓/send/history/qr/link）完全保留不动，零布局位移',
            '底栏不再重复按钮上已标出的键，只留无按钮对应的全局导航键（Tab / Esc / ?）',
          ]
        : [
            '默认干净态：零嵌套卡片、零角标干扰，快捷键（b / ␣ / h / 1-3 / g / s / q / x / Esc）静默可用',
          ]
    )
  }

  window.SCREENS['bar-default'] = () => renderMain(false)
  window.SCREENS['bar-hkd'] = () => renderMain(true)

  window.SCREENS['bar-groups'] = function () {
    return panel(
      `
      <div class="om-head">
        <span class="om-dot ok"></span>
        <span class="om-bold om-acc">Personal</span>
        ${ic('chevron-up', 'ic-xs om-acc')}
        <span class="om-dim om-sm">· Switch group</span>
        <span class="om-grow"></span>
        <span class="om-icon-btn">${ic('pause', 'ic-sm')}</span>
        <span class="om-icon-btn">${ic('settings', 'ic-sm')}</span>
      </div>
      <div class="om-sep"></div>

      <div class="om-row sel">
        ${ic('check', 'ic-sm om-acc')}
        <span class="om-bold om-grow">Personal</span>
        <span class="om-dim om-xs">2 devices</span>
        ${pin(1, '扁平内联展开，零嵌套抽屉框；选中态直接用 Tokyo Night selection (#292e42)', 'top: 3px; right: 66px;', true)}
      </div>
      <div class="om-row">
        <span style="width:14px;"></span>
        <span class="om-grow">Work</span>
        <span class="om-muted om-xs">1 device</span>
      </div>
      <div class="om-row">
        ${ic('plus', 'ic-sm om-dim')}
        <span class="om-dim om-grow">New group…</span>
      </div>
      <div class="om-row">
        ${ic('qr-code', 'ic-sm om-dim')}
        <span class="om-dim om-grow">Join existing group…</span>
      </div>

      <div class="om-sep"></div>
      <div class="om-row om-muted">
        ${ic('send', 'ic-sm')}
        <span class="om-grow">Broadcast Clipboard</span>
        <span class="om-xs">Auto</span>
      </div>
      <div class="om-row om-muted">
        ${ic('history', 'ic-sm')}
        <span class="om-grow">Shared History</span>
      </div>

      <div class="om-sep"></div>
      <div class="om-foot-row">
        <span class="om-row" style="margin:0;padding:3px 6px;gap:6px;">
          ${ic('qr-code', 'ic-sm om-dim')}
          <span class="om-sm">Invite QR</span>
        </span>
        <span class="om-row" style="margin:0;padding:3px 6px;gap:6px;">
          ${ic('link', 'ic-sm om-dim')}
          <span class="om-sm">Guest</span>
        </span>
        <span class="om-grow"></span>
        <span class="om-help-trigger" title="Toggle ? shortcuts">${ic('help', 'ic-sm')}</span>
      </div>
      `,
      [
        '按 g 或点击顶栏分组名直接内联展开；支持数字键 1-9 切组、n 新建、j 加入、Esc 收起',
      ]
    )
  }
})()
