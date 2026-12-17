// Shared helpers + standard Lucide SVG icons for AirClipboard · Omarchy Shell Redesign v2.
window.SCREENS = window.SCREENS || {}

window.OM = (function () {
  function esc(s) {
    return String(s).replace(/&/g, '&amp;').replace(/"/g, '&quot;').replace(/</g, '&lt;')
  }

  // Standard Lucide (ISC) inline SVG icon paths
  const ICONS = {
    'chevron-down': '<path d="m6 9 6 6 6-6"/>',
    'chevron-up': '<path d="m18 15-6-6-6 6"/>',
    'arrow-left': '<path d="m12 19-7-7 7-7"/><path d="M19 12H5"/>',
    'arrow-up-right': '<path d="M7 7h10v10"/><path d="M7 17 17 7"/>',
    'arrow-down-left': '<path d="M17 7 7 17"/><path d="M17 17H7V7"/>',
    'arrow-up': '<path d="m5 12 7-7 7 7"/><path d="M12 19V5"/>',
    'pause': '<rect x="6" y="4" width="4" height="16"/><rect x="14" y="4" width="4" height="16"/>',
    'settings': '<path d="M12.22 2h-.44a2 2 0 0 0-2 2v.18a2 2 0 0 1-1 1.73l-.43.25a2 2 0 0 1-2 0l-.15-.08a2 2 0 0 0-2.73.73l-.22.38a2 2 0 0 0 .73 2.73l.15.1a2 2 0 0 1 1 1.72v.51a2 2 0 0 1-1 1.74l-.15.09a2 2 0 0 0-.73 2.73l.22.38a2 2 0 0 0 2.73.73l.15-.08a2 2 0 0 1 2 0l.43.25a2 2 0 0 1 1 1.73V20a2 2 0 0 0 2 2h.44a2 2 0 0 0 2-2v-.18a2 2 0 0 1 1-1.73l.43-.25a2 2 0 0 1 2 0l.15.08a2 2 0 0 0 2.73-.73l.22-.39a2 2 0 0 0-.73-2.73l-.15-.08a2 2 0 0 1-1-1.74v-.5a2 2 0 0 1 1-1.74l.15-.09a2 2 0 0 0 .73-2.73l-.22-.38a2 2 0 0 0-2.73-.73l-.15.08a2 2 0 0 1-2 0l-.43-.25a2 2 0 0 1-1-1.73V4a2 2 0 0 0-2-2z"/><circle cx="12" cy="12" r="3"/>',
    'send': '<path d="m22 2-7 20-4-9-9-4Z"/><path d="M22 2 11 13"/>',
    'search': '<circle cx="11" cy="11" r="8"/><path d="m21 21-4.3-4.3"/>',
    'qr-code': '<rect width="5" height="5" x="3" y="3" rx="1"/><rect width="5" height="5" x="16" y="3" rx="1"/><rect width="5" height="5" x="3" y="16" rx="1"/><path d="M21 16h-3a2 2 0 0 0-2 2v3"/><path d="M21 21v.01"/><path d="M12 7v3a2 2 0 0 1-2 2H7"/><path d="M3 12h.01"/><path d="M12 3h.01"/><path d="M12 16v.01"/><path d="M16 12h1"/><path d="M21 12v.01"/><path d="M12 21v-1"/>',
    'link': '<path d="M10 13a5 5 0 0 0 7.54.54l3-3a5 5 0 0 0-7.07-7.07l-1.72 1.71"/><path d="M14 11a5 5 0 0 0-7.54-.54l-3 3a5 5 0 0 0 7.07 7.07l1.71-1.71"/>',
    'copy': '<rect width="14" height="14" x="8" y="8" rx="2" ry="2"/><path d="M4 16c-1.1 0-2-.9-2-2V4c0-1.1.9-2 2-2h10c1.1 0 2 .9 2 2"/>',
    'trash': '<path d="M3 6h18"/><path d="M19 6v14c0 1-1 2-2 2H7c-1 0-2-1-2-2V6"/><path d="M8 6V4c0-1 1-2 2-2h4c1 0 2 1 2 2v2"/>',
    'refresh': '<path d="M3 12a9 9 0 0 1 9-9 9.75 9.75 0 0 1 6.74 2.74L21 8"/><path d="M21 3v5h-5"/><path d="M21 12a9 9 0 0 1-9 9 9.75 9.75 0 0 1-6.74-2.74L3 16"/><path d="M8 16H3v5"/>',
    'check': '<path d="M20 6 9 17l-5-5"/>',
    'plus': '<path d="M5 12h14"/><path d="M12 5v14"/>',
    'help': '<circle cx="12" cy="12" r="10"/><path d="M9.09 9a3 3 0 0 1 5.83 1c0 2-3 3-3 3"/><path d="M12 17h.01"/>',
    'history': '<path d="M3 12a9 9 0 1 0 9-9 9.75 9.75 0 0 0-6.74 2.74L3 8"/><path d="M3 3v5h5"/><path d="M12 7v5l4 2"/>',
    'smartphone': '<rect width="14" height="20" x="5" y="2" rx="2" ry="2"/><path d="M12 18h.01"/>',
    'shield': '<path d="M20 13c0 5-3.5 7.5-7.66 8.95a1 1 0 0 1-.67-.01C7.5 20.5 4 18 4 13V6a1 1 0 0 1 1-1c2 0 4.5-1.2 6.24-2.72a1.17 1.17 0 0 1 1.52 0C14.51 3.81 17 5 19 5a1 1 0 0 1 1 1z"/>',
    'x': '<path d="M18 6 6 18"/><path d="m6 6 12 12"/>',
  }

  function ic(name, cls) {
    const d = ICONS[name] || ''
    return `<svg class="ic ${cls || ''}" viewBox="0 0 24 24" aria-hidden="true">${d}</svg>`
  }

  // mode: 'corner' (buttons/icons) | 'above' (wide labels like Shift+Del) | 'row' (full-width list rows)
  function hkd(key, show, mode) {
    if (!show) return ''
    const m = mode === 'row' ? ' hkd-row' : (mode === 'above' ? ' hkd-above' : ' hkd-corner')
    return `<kbd class="hkd${m}">${esc(key)}</kbd>`
  }

  function pin(n, note, style, right) {
    const cls = right ? 'pin pin-r' : 'pin'
    return `<span class="${cls}" style="${style}" data-note="${esc(note)}">${n}</span>`
  }

  function notes(items, wide) {
    if (!items || !items.length) return ''
    const cls = wide ? 'note note-list wide' : 'note note-list'
    return `<ol class="${cls}">${items.map(t => `<li>${t}</li>`).join('')}</ol>`
  }

  function panel(body, noteItems) {
    return `<div class="om-panel">${body}</div>` + notes(noteItems)
  }

  function overlay(body, noteItems) {
    return (
      `<div class="om-overlay-stage">` +
      `<div class="om-overlay">${body}</div>` +
      `</div>` +
      notes(noteItems, true)
    )
  }

  // Deterministic 9x9 QR placeholder pattern (never encodes real secrets)
  const QR_BITS = [
    1,1,1,0,1,0,1,1,1,
    1,0,1,0,0,1,1,0,1,
    1,1,1,0,1,0,1,1,1,
    0,0,0,1,0,1,0,0,0,
    1,0,1,1,1,0,1,1,0,
    0,1,0,0,1,1,0,0,1,
    1,1,1,0,1,0,1,0,1,
    1,0,1,1,0,1,0,1,0,
    1,1,1,0,1,0,1,1,1,
  ]

  function qr() {
    return `<div class="om-qr">${QR_BITS.map(b => `<i class="${b ? '' : 'w'}"></i>`).join('')}</div>`
  }

  return { ic, hkd, pin, notes, panel, overlay, qr }
})()
