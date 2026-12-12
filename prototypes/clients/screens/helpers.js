// Shared platform-native frame wrappers (macOS desktop, Linux Omarchy desktop, iOS Liquid Glass, Android Pixel M3, Guest Web Mobile + Desktop)
window.SCREENS = window.SCREENS || {}

window.UI = (function () {
  function esc(str) {
    return String(str)
      .replace(/&/g, '&amp;')
      .replace(/"/g, '&quot;')
      .replace(/</g, '&lt;')
      .replace(/>/g, '&gt;')
  }

  function pin(n, note, posStyle, right = false) {
    return `<span class="pin${right ? ' pin-r' : ''}" style="${posStyle}" data-note="${esc(note)}">${n}</span>`
  }

  function notes(items) {
    if (!items || !items.length) return ''
    return `<div class="cell-notes note"><ol>${items.map(x => `<li>${x}</li>`).join('')}</ol></div>`
  }

  function qr() {
    const pattern = [
      1, 1, 1, 0, 1,
      1, 0, 1, 1, 0,
      1, 1, 0, 1, 1,
      0, 1, 1, 0, 1,
      1, 0, 1, 1, 1,
    ]
    return `<div class="qr-box" aria-label="QR Code">${pattern.map(b => `<i class="${b ? '' : 'w'}"></i>`).join('')}</div>`
  }

  // Full desktop macOS window context + MenuBarExtra popover
  function macFrame(leftContextHtml, rightPopoverHtml, opts = {}) {
    const statusText = opts.status || 'LAN'
    const iconCls = opts.paused ? 'mac-mb-icon paused' : 'mac-mb-icon'
    const leftTitle = opts.winTitle || 'Cursor — airclipboard'
    return `
      <div class="mac-desk">
        <div class="mac-menubar">
          <div class="mac-mb-left"><span></span><span>AirClipboard</span><span class="mac-mb-dim">File · Edit · View · Window</span></div>
          <div class="mac-mb-right">
            <span class="${iconCls}">⌘ ${statusText}</span>
            <span class="mac-mb-dim">Wi-Fi · 98% · Sat 01:24</span>
          </div>
        </div>
        <div class="mac-workspace">
          <div class="desk-bg-win">
            <div class="desk-bg-bar"><span class="tl-dots"><i></i><i></i><i></i></span><span>${leftTitle}</span></div>
            <div class="desk-bg-body">${leftContextHtml}</div>
          </div>
          ${rightPopoverHtml}
        </div>
      </div>`
  }

  // Full desktop Hyprland/Omarchy workspace + Waybar + tiled/floating TUI
  function linuxFrame(leftTileHtml, rightTuiHtml, opts = {}) {
    const pillText = opts.pill || '󰅌 LAN · MacBook'
    const pillCls = opts.pillCls ? `wb-pill ${opts.pillCls}` : 'wb-pill'
    const pillPin = opts.pillPin || ''
    return `
      <div class="linux-desk">
        <div class="waybar">
          <div class="wb-ws"><span class="act">[1:code]</span><span>2:web</span><span>3:term</span><span>4:chat</span></div>
          <span class="${pillCls}">${pillText}${pillPin}</span>
          <span class="mac-mb-dim">cpu 4% · 01:24</span>
        </div>
        <div class="linux-workspace">
          <div class="hypr-tile">${leftTileHtml}</div>
          ${rightTuiHtml}
        </div>
      </div>`
  }

  // iOS Liquid Glass (uses built-in Dynamic Island phone frame)
  function iosWrap(body, noteItems) {
    return `${window.BOARD.frame('phone', `<div class="p-body">${body}</div>`)}${notes(noteItems)}`
  }

  // Android Pixel / Flagship frame with centered punch-hole camera + Material 3
  function androidWrap(body, noteItems) {
    const phone = `
      <div class="and-phone">
        <div class="and-screen">
          <div class="and-status">
            <span>9:41</span>
            <span class="and-punch" aria-hidden="true"></span>
            <span>5G ▮</span>
          </div>
          <div class="p-body">${body}</div>
          <div class="and-nav"><i></i></div>
        </div>
      </div>`
    return `${phone}${notes(noteItems)}`
  }

  // Guest Web dual-variant: Mobile Browser + Desktop Browser side-by-side
  function webDualWrap(urlPrefix, urlFrag, mobileBody, desktopBody, noteItems, barPin = '') {
    const html = `
      <div class="web-pair">
        <div class="web-mob">
          <div class="web-mob-screen">
            <div class="and-status"><span>9:41</span><span class="sub" style="font-size:9.5px;">Mobile Web</span><span>5G</span></div>
            <div class="p-body" style="padding:8px 11px 10px;">
              <div class="web-bar"><span>🔒</span><span>${urlPrefix}<span class="frag">${urlFrag}</span></span></div>
              ${mobileBody}
            </div>
          </div>
        </div>
        <div class="web-desk">
          <div class="web-desk-chrome">
            <span class="tl-dots"><i></i><i></i><i></i></span>
            <div class="web-desk-url" style="position:relative;">🔒 https://${urlPrefix}<span class="frag">${urlFrag}</span>${barPin}</div>
            <span class="badge pri" style="font-size:9.5px;">Web Crypto</span>
          </div>
          <div class="web-desk-body">${desktopBody}</div>
        </div>
      </div>`
    return `${html}${notes(noteItems)}`
  }

  return { pin, notes, qr, macFrame, linuxFrame, iosWrap, androidWrap, webDualWrap }
})()
