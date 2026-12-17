// Row 02: Global Shared History Overlay — 02a (Clean Default) & 02b (? Corner Hotkey Hints ON)
;(function () {
  const { ic, hkd, pin, overlay } = window.OM

  function renderOverlay(showHkd) {
    return overlay(
      `
      <div class="ov-search">
        ${ic('search', 'ic-sm om-acc')}
        <span class="om-grow om-dim">Filter shared history…</span>
        <span class="om-dim om-xs">Personal · 20 items</span>
        ${hkd('/', showHkd, 'row')}
        ${!showHkd ? pin(1, '居中分栏 Overlay（复用 Omarchy [menu] 2px 主题框）：左 44% 列表 + 右 56% 全文预览', 'top: 8px; right: 132px;', true) : ''}
      </div>
      <div class="ov-chips">
        <span style="position:relative;display:inline-flex;gap:6px;">
          <span class="ov-chip on">All (20)</span>
          <span class="ov-chip">Received (8)</span>
          <span class="ov-chip">Sent (12)</span>
          ${hkd('Tab', showHkd, 'corner')}
        </span>
        <span class="om-grow"></span>
        <span class="om-row" style="margin:0;padding:2px 6px;gap:5px;">
          ${ic('trash', 'ic-xs om-urg')}
          <span class="om-urg om-xs">Clear group</span>
          ${hkd('Shift+Del', showHkd, 'above')}
        </span>
      </div>
      <div class="ov-split">
        <div class="ov-pane-l">
          <div class="ov-item sel">
            ${ic('arrow-down-left', 'ic-xs om-acc')}
            <span class="om-grow om-bold om-trunc">Phase 2 | 9d4c9ce | 湿滑/砂石…</span>
            <span class="om-dim om-xs">12m</span>
            ${hkd('1', showHkd, 'row')}
          </div>
          <div class="ov-item">
            ${ic('arrow-up', 'ic-xs om-dim')}
            <span class="om-grow om-trunc">/tmp/recap-poster-receipt.png</span>
            <span class="om-muted om-xs">18m</span>
            ${hkd('2', showHkd, 'row')}
          </div>
          <div class="ov-item">
            ${ic('arrow-up', 'ic-xs om-dim')}
            <span class="om-grow om-trunc">/tmp/recap.md</span>
            <span class="om-muted om-xs">18m</span>
            ${hkd('3', showHkd, 'row')}
          </div>
          <div class="ov-item">
            ${ic('arrow-down-left', 'ic-xs om-acc')}
            <span class="om-grow om-trunc">ssh -J bastion deploy@10.0.4.12</span>
            <span class="om-muted om-xs">1h</span>
            ${hkd('4', showHkd, 'row')}
          </div>
          <div class="ov-item">
            ${ic('arrow-down-left', 'ic-xs om-acc')}
            <span class="om-grow om-trunc">https://docs.omarchy.org/shell/…</span>
            <span class="om-muted om-xs">2h</span>
            ${hkd('5', showHkd, 'row')}
          </div>
        </div>
        <div class="ov-pane-r">
          <div style="display:flex;justify-content:space-between;align-items:center;gap:8px;">
            <span style="display:inline-flex;align-items:center;gap:6px;" class="om-acc om-bold om-sm">
              ${ic('smartphone', 'ic-sm om-acc')}
              iPhone 14 Pro · LAN Direct
            </span>
            <span class="om-dim om-xs">12m ago · 148 B</span>
          </div>
          <div class="ov-preview-box">Phase 2 | 9d4c9ce | 湿滑/砂石/结冰路面附着力物理、赛道加速带、路障碰撞与多端状态同步验证记录。</div>
          <div style="position:relative;display:flex;align-items:center;gap:8px;">
            <span class="om-btn pri">${ic('copy', 'ic-xs')} Copy${hkd('↵', showHkd, 'corner')}</span>
            <span class="om-btn">${ic('send', 'ic-xs')} Re-broadcast${hkd('b', showHkd, 'corner')}</span>
            <span class="om-btn urg">${ic('trash', 'ic-xs')} Delete${hkd('d', showHkd, 'corner')}</span>
            <span class="om-grow"></span>
            <span class="om-help-trigger ${showHkd ? 'on' : ''}" title="Toggle ? shortcuts">${ic('help', 'ic-sm')}</span>
            ${showHkd ? pin(1, '所有按钮与列表行均采用右上角浮动角标，原左侧方向图标与文字完全不动，底部仅留无按钮导航提示', 'top: -28px; right: 26px;', true) : pin(2, '默认干净态零角标干扰；按 ? 切换至 02b 展示全部右上角快捷键角标', 'top: -28px; right: 26px;', true)}
          </div>
        </div>
      </div>
      ${showHkd ? `
      <div class="ov-foot">
        <span><kbd>↑↓</kbd>/<kbd>jk</kbd> move · <kbd>Esc</kbd> close</span>
        <span><kbd>?</kbd> hide</span>
      </div>
      ` : ''}
      `,
      showHkd
        ? [
            '右上角浮动角标覆盖 /、Tab、Shift+Del、1-9、↵、b、d；底栏精简为仅留 ↑↓/jk 移动、Esc 关闭、? 隐藏',
          ]
        : [
            '默认干净态：聚焦「即时搜索 + 列表 + 全文预览」，打开即自动聚焦搜索框',
            'manifest 新增 kinds: ["bar-widget", "overlay"]，支持 Hyprland 快捷键全局唤起',
          ]
    )
  }

  window.SCREENS['overlay-default'] = () => renderOverlay(false)
  window.SCREENS['overlay-hkd'] = () => renderOverlay(true)
})()
