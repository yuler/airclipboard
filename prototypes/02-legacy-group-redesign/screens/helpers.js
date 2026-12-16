// Shared helpers and small UI primitives for AirClipboard Group Redesign board.
(function () {
  window.SCREENS = window.SCREENS || {}

  function esc(s) {
    return String(s)
      .replace(/&/g, '&amp;')
      .replace(/</g, '&lt;')
      .replace(/>/g, '&gt;')
      .replace(/"/g, '&quot;')
  }

  function pin(n, note, pos, right) {
    const cls = right ? 'pin pin-r' : 'pin'
    return `<span class="${cls}" style="${pos}" data-note="${esc(note)}">${n}</span>`
  }

  function notesList(items) {
    if (!items || !items.length) return ''
    return `<ol class="note">${items.map((t) => `<li>${esc(t)}</li>`).join('')}</ol>`
  }

  function macDesktop(inner, opts) {
    const o = opts || {}
    const statusText = o.status || '个人组 · LAN'
    return `
      <div class="mac-desk">
        <div class="mac-menubar">
          <div class="mb-left">
            <span class="mb-apple"></span>
            <strong>Finder</strong>
            <span>File</span>
            <span>Edit</span>
            <span>View</span>
          </div>
          <div class="mb-right">
            <span class="mb-pill ${o.active ? 'on' : ''}">
              <i class="dot ${o.dot || 'ok'}"></i>
              <span>${esc(statusText)}</span>
            </span>
            <span>Wi‑Fi</span>
            <span>21:52</span>
          </div>
        </div>
        <div class="mac-stage">
          ${inner}
        </div>
      </div>`
  }

  function historyRow(item, opts) {
    const o = opts || {}
    const isIos = !!o.ios
    const cls = [
      'h-row',
      item.active ? 'active' : '',
      item.swiped ? 'swiped' : '',
      item.dedup ? 'dedup' : '',
    ]
      .filter(Boolean)
      .join(' ')
    const devClass = item.dev === 'iPhone' ? 'dev-ios' : item.dev === 'Linux' ? 'dev-lin' : 'dev-mac'
    return `
      <div class="${cls}">
        <div class="h-main">
          <div class="h-text">${esc(item.text)}</div>
          <div class="h-meta">
            <span class="dev-tag ${devClass}">${esc(item.dev)}</span>
            <span>·</span>
            <span>${esc(item.time)}</span>
            ${item.dedup ? '<span class="dedup-badge">已去重置顶</span>' : ''}
          </div>
        </div>
        ${
          item.swiped
            ? `<span class="swipe-del">全组删除</span>`
            : !isIos && item.hover
              ? `<span class="row-del" title="全组删除">✕</span>`
              : ''
        }
        ${item.pinHtml || ''}
      </div>`
  }

  function qrGrid() {
    const cells = [
      1, 1, 1, 0, 1, 0, 1, 1, 1,
      1, 0, 1, 1, 0, 1, 1, 0, 1,
      1, 1, 1, 0, 1, 0, 1, 1, 1,
      0, 1, 0, 1, 1, 0, 0, 1, 0,
      1, 0, 1, 0, 1, 1, 1, 0, 1,
      0, 1, 1, 1, 0, 1, 0, 1, 0,
      1, 1, 1, 0, 1, 0, 1, 0, 1,
      1, 0, 1, 1, 0, 1, 0, 1, 1,
      1, 1, 1, 0, 1, 1, 1, 0, 1,
    ]
    return `<div class="qr-box">${cells.map((c) => `<i class="${c ? 'on' : ''}"></i>`).join('')}</div>`
  }

  window.UI = { esc, pin, notesList, macDesktop, historyRow, qrGrid }
})()
