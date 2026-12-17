// Row 05: Guest Share — 05a (Clean Default) & 05b (? Corner Hotkey Hints ON)
;(function () {
  const { ic, hkd, pin, panel, qr } = window.OM

  function renderGuest(showHkd) {
    return panel(
      `
      <div class="om-head">
        <span style="position:relative;display:inline-flex;align-items:center;gap:6px;padding-right:24px;">
          ${ic('arrow-left', 'ic-sm om-dim')}
          <span class="om-bold">Guest Share</span>
          ${hkd('Esc', showHkd, 'corner')}
        </span>
        <span class="om-grow"></span>
        <span class="om-acc om-xs om-bold">04:42 / 05:00</span>
      </div>
      <div class="om-tabs">
        <span class="om-tab on" style="position:relative;padding-right:${showHkd ? '16px' : '2px'};">Write-Only${hkd('1', showHkd, 'corner')}</span>
        <span class="om-tab" style="position:relative;padding-right:${showHkd ? '16px' : '2px'};">Read-Once${hkd('2', showHkd, 'corner')}</span>
      </div>

      <div style="position:relative;">
        <div class="om-bar-track"><div class="om-bar-fill"></div></div>
        ${!showHkd ? pin(1, '顶部实时倒计时进度条，余量一眼可见', 'top: -10px; right: 2px;', true) : ''}
      </div>

      ${qr()}
      <div style="text-align:center;margin:4px 0 8px;">
        <div class="om-xs om-dim">Guest can push text to Personal without seeing history</div>
      </div>

      <div class="om-row hover om-row-between">
        <span class="om-dim om-xs om-trunc">http://192.168.20.189:47890/g/a8f2#…</span>
        <span class="om-acc om-xs om-bold" style="display:inline-flex;align-items:center;gap:4px;">${ic('copy', 'ic-xs')} Copy</span>
        ${hkd('c', showHkd, 'row')}
      </div>
      <div class="om-sep"></div>
      <div class="om-foot-row">
        <span class="om-urg om-xs om-bold" style="position:relative;display:inline-flex;align-items:center;gap:4px;padding:2px ${showHkd ? '18px' : '4px'} 2px 4px;">
          ${ic('x', 'ic-xs')} End Session
          ${hkd('x', showHkd, 'corner')}
        </span>
        <span class="om-help-trigger ${showHkd ? 'on' : ''}" title="Toggle ? shortcuts">${ic('help', 'ic-sm')}</span>
        ${showHkd ? pin(1, '右上角角标覆盖 Esc 返回、1/2 切换模式、c 复制链接、x 立即关闭会话', 'top: -12px; right: 26px;', true) : ''}
      </div>

      ${showHkd ? `
      <div class="om-tip-bar" style="justify-content:space-between;">
        <span><kbd>Tab</kbd>next panel</span>
        <span><kbd>?</kbd>hide</span>
      </div>
      ` : ''}
      `,
      showHkd
        ? [
            '? 开启态：1/2 切 Write-Only / Read-Once、c 复制临时链接、x 立即销毁会话、Esc 返回',
          ]
        : [
            '居中大 QR + 下划线模式 Tab + 顶部实时倒计时进度条，链接单行悬停复制',
          ]
    )
  }

  window.SCREENS['guest-default'] = () => renderGuest(false)
  window.SCREENS['guest-hkd'] = () => renderGuest(true)
})()
