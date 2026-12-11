// Shared frame wrappers and lightweight UI helpers for airclipboard layout board.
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

  function macFrame(body, opts = {}) {
    const statusText = opts.status || 'LAN'
    const iconCls = opts.paused ? 'mac-mb-icon paused' : 'mac-mb-icon'
    const iconPin = opts.iconPin || ''
    return `
      <div class="mac-desk">
        <div class="mac-menubar">
          <div class="mac-mb-left"><span></span><span>AirClip</span><span class="mac-mb-dim">File · Edit</span></div>
          <div class="mac-mb-right">
            <span class="${iconCls}">⌘ ${statusText}${iconPin}</span>
            <span class="mac-mb-dim">01:24</span>
          </div>
        </div>
        <div class="mac-stage">${body}</div>
      </div>`
  }

  function linuxFrame(body, opts = {}) {
    const pillText = opts.pill || '󰅌 LAN · synced'
    const pillCls = opts.pillCls ? `wb-pill ${opts.pillCls}` : 'wb-pill'
    const pillPin = opts.pillPin || ''
    return `
      <div class="linux-desk">
        <div class="waybar">
          <div class="wb-ws"><span class="act">[1]</span><span>2</span><span>3</span><span>4</span></div>
          <span class="${pillCls}">${pillText}${pillPin}</span>
          <span class="mac-mb-dim">01:24</span>
        </div>
        <div class="linux-stage">${body}</div>
      </div>`
  }

  function phoneWrap(body, noteItems) {
    return `${window.BOARD.frame('phone', `<div class="p-body">${body}</div>`)}${notes(noteItems)}`
  }

  function webWrap(urlPrefix, urlFrag, body, noteItems, barPin = '') {
    const inner = `
      <div class="p-body">
        <div class="web-bar"><span>🔒</span><span>${urlPrefix}<span class="frag">${urlFrag}</span></span>${barPin}</div>
        ${body}
      </div>`
    return `${window.BOARD.frame('phone', inner)}${notes(noteItems)}`
  }

  return { pin, notes, qr, macFrame, linuxFrame, phoneWrap, webWrap }
})()
