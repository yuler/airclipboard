(function () {
  const { ico, wrapPhone } = IOS
  const next = ico('chevR','sm')
  const toggle = '<div class="ios-switch on"></div>'
  const system = ['Follow System', ico('theme')]
  const languages = [system, ['简体中文', '🇨🇳 中'], ['English', '🇺🇸 EN']]
  const themes = [system, ['Light', ico('sun')], ['Dark', ico('moon')]]

  function buttons(options, selected) {
    return `<span class="option-group">${options.map(([label, icon], index) =>
      `<button aria-label="${label}" title="${label}" aria-pressed="${index === selected}">${icon}</button>`
    ).join('')}</span>`
  }
  const page = (title,content) => `
    <div class="phone-nav"><div class="ios-icon-btn">${ico('chevL')}</div><b>${title}</b></div>
    <div class="ios-scroll preferences">${content}</div>`
  const group = (title,rows) => `
    <section><div class="group-title">${title}</div>
    <div class="paper">${rows.map(([icon,label,value,color])=>`
      <div class="pref"><i class="tile ${color || ''}">${ico(icon)}</i>${label}
        <div class="pref-value">${value}</div></div>`).join('')}</div></section>`

  const general = (language = 0, theme = 0) => {
    const label = (en, zh) => language === 1 ? zh : en
    return page(label('Settings','设置'),
    group(label('Appearance','外观'), [
      ['globe',label('Language','语言'),buttons(languages, language)],
      ['sunFilled',label('Theme','主题'),buttons(themes, theme),'purple'],
    ]) + group(label('Clipboard','剪贴板'), [
      ['switch',label('Real-time Sync','实时同步'),toggle,'mint'],
      ['copy',label('Auto-copy Incoming','自动复制收到的内容'),toggle],
      ['paste',label('Auto-read on Open','打开时自动读取'),toggle,'purple'],
      ['shield',label('Paste Test','粘贴测试'),label('Passed','已通过') + next,'mint'],
    ]) + group(label('Devices','设备'), [
      ['phone',label('This iPhone','本机名称'),'iPhone 14 Pro' + next],
      ['mesh',label('Paired Devices','已配对设备'),'macmini' + next,'purple'],
      ['wifi',label('Routes','路由'),'LAN · 27 ms' + next,'mint'],
    ]) + group(label('Shortcuts','快捷指令'), [
      ['bolt',label('System Shortcuts','系统快捷指令'),label('Set Up','配置') + next,'purple'],
    ]))
  }

  SCREENS['settings-general'] = () => wrapPhone(general(), [
    '首屏只显示单行设置。Paste Test 表示上次读取结果，轻点进入 05a 复测。',
    '本机名称可编辑。设备管理、路由诊断和快捷指令各有独立入口。',
  ])
  SCREENS.language = () => wrapPhone(general(1, 0), [
    '语言从左到右为跟随系统、简体中文、English。',
  ])
  SCREENS.theme = () => wrapPhone(`<div class="dark-example">${general(2, 2)}</div>`, [
    '主题从左到右为跟随系统、浅色、深色。语言和主题可独立切换。',
  ])
  SCREENS['settings-routes'] = () => wrapPhone(page('Routes',
    group('Paths to macmini', [
      ['wifi','LAN · 192.168.50.110','27 ms','mint'],
      ['mesh','Tailscale · 100.89.71.28','Unreachable'],
      ['wifi','LAN · 198.18.0.1','Unreachable'],
      ['cloud','Relay · 127.0.0.1','Unreachable'],
      ['reload','Test All Routes',next],
    ]) + group('Active Channel', [
      ['phone','Target','macmini'],['cloud','Relay','http://127.0.0.1'],
      ['link','Channel','ab72e9…'],['mesh','Direct Endpoints','3'],
    ])),['保留真机上的四条路径。重测只更新延迟和可达状态。'])
  SCREENS.devices = () => wrapPhone(page('Paired Devices',
    group('Devices', [
      ['phone','macmini','Active '+ico('check'),'mint'],
      ['phone','studio-linux',next],['qr','Scan New Device',next],
    ]) + group('Shared History', [
      ['trash','Clear History for All Devices',next,'red'],
    ])),['轻点切换设备，左滑改名或移除。清空所有设备的历史需要再次确认。'])
})()
