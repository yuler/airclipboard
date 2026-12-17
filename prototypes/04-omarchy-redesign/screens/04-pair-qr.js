// Row 04: Pair / Invite QR — 04a (Clean Default) & 04b (? Corner Hotkey Hints ON)
;(function () {
  const { ic, hkd, pin, panel, qr } = window.OM

  function renderPair(showHkd) {
    return panel(
      `
      <div class="om-head">
        <span style="position:relative;display:inline-flex;align-items:center;gap:6px;padding-right:24px;">
          ${ic('arrow-left', 'ic-sm om-dim')}
          <span class="om-bold">Invite to Personal</span>
          ${hkd('Esc', showHkd, 'corner')}
        </span>
        <span class="om-grow"></span>
        <span class="om-ok om-xs" style="display:inline-flex;align-items:center;gap:4px;">${ic('shield', 'ic-xs')} AES-256-GCM</span>
      </div>
      <div class="om-sep"></div>

      ${qr()}
      <div style="text-align:center;margin:6px 0 10px;position:relative;">
        <div class="om-sm">Scan with AirClipboard on iOS / macOS</div>
        <div class="om-xs om-warn" style="margin-top:2px;">Contains group master secret · keep private</div>
        ${!showHkd ? pin(1, '居中大 QR 方便手机扫码，安全提示降为 Tokyo Night 琥珀色副标题，去掉刺眼大红框', 'top: -6px; right: 2px;', true) : ''}
      </div>

      <div class="om-row hover om-row-between">
        <span class="om-dim om-xs om-trunc">airclipboard://pair?g=Personal&amp;k=••••</span>
        <span class="om-acc om-xs om-bold" style="display:inline-flex;align-items:center;gap:4px;">${ic('copy', 'ic-xs')} Copy URI</span>
        ${hkd('c', showHkd, 'row')}
      </div>
      <div class="om-sep"></div>
      <div class="om-foot-row" style="padding-top:${showHkd ? '6px' : '0'};">
        <span class="om-urg om-xs" style="position:relative;display:inline-flex;align-items:center;gap:4px;padding:2px 4px;">
          ${ic('refresh', 'ic-xs')} Reset Key…
          ${hkd('Shift+R', showHkd, 'above')}
        </span>
        <span class="om-help-trigger ${showHkd ? 'on' : ''}" title="Toggle ? shortcuts">${ic('help', 'ic-sm')}</span>
        ${showHkd ? pin(1, '右上角角标覆盖 Esc 返回、c 复制 URI、Shift+R 重置密钥（防误触需二次确认）', 'top: -12px; right: 26px;', true) : ''}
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
            '? 开启态：Esc 返回、c 复制 URI、Shift+R 触发密钥重置二次确认，原图标与排版零位移',
          ]
        : [
            '所有子页统一左上角 ← 返回，默认界面聚焦高对比度 QR 与单行复制',
          ]
    )
  }

  window.SCREENS['pair-default'] = () => renderPair(false)
  window.SCREENS['pair-hkd'] = () => renderPair(true)
})()
