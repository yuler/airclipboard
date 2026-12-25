// Shared helpers for Multi-Photo & File Batch Sync prototype board.
window.SCREENS = window.SCREENS || {}

window.BATCH = (function () {
  function esc(str) {
    return String(str).replace(/"/g, '&quot;')
  }

  function pin(num, note, style = '', right = false) {
    return `<span class="pin${right ? ' pin-r' : ''}" data-note="${esc(note)}" style="${style}">${num}</span>`
  }

  function notes(list) {
    if (!list || !list.length) return ''
    return `<div class="note-box note"><ol>${list.map(n => `<li>${n}</li>`).join('')}</ol></div>`
  }

  function collage(extraText = '+2') {
    return `
      <div class="collage">
        <div class="tile t1">IMG</div>
        <div class="tile t2">IMG</div>
        <div class="tile t3">MOV</div>
        <div class="tile ${extraText ? 'more' : 't4'}">${extraText || 'PDF'}</div>
      </div>`
  }

  function phone(inner, noteList) {
    return window.BOARD.frame('phone', `<div class="ios-shell">${inner}</div>`) + notes(noteList)
  }

  return { pin, notes, collage, phone }
})()
