(function () {
  const { ico, pin, wrapPhone } = IOS
  function guide(step,icon,title,example,steps,button,notes) {
    return wrapPhone(`
      <div class="phone-nav"><div class="ios-icon-btn">${ico('chevL')}</div><b>快捷指令</b>
        ${step<3 ? '<span class="glass-pill-sm forward">下一步</span>' : ''}</div>
      <div class="ios-scroll guide">
        <div class="progress">${[1,2,3].map(i=>`<i class="${i<=step?'done':''}"></i>`).join('')}</div>
        <strong>第 ${step} 步，共 3 步</strong>
        ${step===3 ? `<div class="pick">${['轻点背面','操作按钮','控制中心'].map(t=>t===title?`<b>${t}</b>`:`<span>${t}</span>`).join('')}</div>` : ''}
        <h2>${title}</h2>
        <div class="example"><i class="tile purple">${ico(icon)}</i>${example}</div>
        <div class="paper">${steps.map(([heading,detail],i)=>`
          <div class="instruction"><b>${i+1}</b><div><b>${heading}</b><p>${detail}</p></div></div>`).join('')}</div>
        ${step===1 ? '<div class="split"><div class="ios-cta soft">打开系统设置</div><div class="ios-cta">快速测试</div></div>' : `<div class="ios-cta">${ico(step === 3 ? 'check' : 'bolt')}${button}</div>`}
        <div class="manual">查看完整使用指南 ${ico('chevR','sm')}</div>
      </div>`,notes)
  }
  SCREENS['shortcuts-paste-check'] = () => guide(1,'paste','先试一次粘贴',
    '在备忘录复制一句「测试同步」。快速测试只读取，不会发给其他设备。',[
      ['轻点「快速测试」','若看到 AirClipboard 请求从「备忘录」粘贴，选择「允许粘贴」。'],
      ['想减少重复询问？','打开「设置」›「App」› AirClipboard ›「从其他 App 粘贴」，选择「允许」。'],
      ['返回后重新测试','读取成功后继续。如果没读到内容，先重新复制文字，再检查权限。'],
    ],null,[
      '首页快速测试与这里共用流程。首次访问后才可能出现系统设置项。',
      '本次读取成功不代表永久授权。只用 Pull 时可跳过。',
    ])
  SCREENS['paste-system'] = () => wrapPhone(`
    <div class="phone-nav"><div class="ios-icon-btn">${ico('chevL')}</div><b>从其他 App 粘贴</b></div>
    <div class="ios-scroll preferences">
      <div class="paper">
        <div class="pref">询问</div><div class="pref">拒绝</div>
        <div class="pref">允许<span>${ico('check')}</span>${pin(1,'选中后返回 AirClipboard 复测','right:33px;top:16px',true)}</div>
      </div>
    </div>
  `, ['系统设置示意。设置 › App › AirClipboard › 从其他 App 粘贴。若入口未出现，先从备忘录复制文字并在首页测试。'])
  SCREENS['shortcuts-create'] = () => guide(2,'bolt','创建「发到电脑」',
    '保存到系统「快捷指令」，再绑定到轻点背面或操作按钮。',[
      ['在「快捷指令」中点 ＋','在「所有快捷指令」中新建。'],
      ['搜索 AirClipboard','添加 Push Clipboard。Text 留空，每次都会读取当前剪贴板。'],
      ['命名并试运行','命名为「发到电脑」，保存后复制一段文字并运行。在电脑上粘贴核对。'],
      ['也想反向接收？','再建一条「从电脑取回」，只添加 Pull Clipboard。'],
    ],'打开系统「快捷指令」'+pin(1,'由用户在系统编辑器中保存','top:-8px;right:6px',true),[
      '跳转系统快捷指令 App，用户自行添加并保存。已有指令可直接选触发方式。',
    ])
  SCREENS['shortcuts-guide'] = () => guide(3,'tap','轻点背面',
    '例如在 Safari 复制网址，轻点两下手机背面，随后在电脑浏览器中粘贴。',[
      ['打开「设置」›「辅助功能」','进入「触控」，滚到页面底部，轻点「轻点背面」。'],
      ['选择「轻点两下」','在列表的「快捷指令」区域选择刚创建的「发到电脑」。'],
      ['可以再配一个取回动作','将「轻点三下」绑定到「从电脑取回」。电脑复制新内容后，轻点三下并在备忘录粘贴。'],
    ],'完成设置',['第三步任选一种触发方式。iPhone 14 Pro 可使用轻点背面或控制中心。'])
  SCREENS.action = () => guide(3,'phone','操作按钮',
    '适用于配有操作按钮的 iPhone。例如在电脑复制收件地址，长按按钮后直接在手机粘贴。',[
      ['打开「设置」›「操作按钮」','左右轻扫，找到「快捷指令」。'],
      ['轻点「选取快捷指令」','搜索并选择「从电脑取回」。若更常向电脑发送，就选「发到电脑」。'],
      ['长按操作按钮','等取回操作完成，再在收件地址栏长按并选择「粘贴」。'],
    ],'完成设置',['无操作按钮的机型隐藏该选项。'])
  SCREENS.center = () => guide(3,'sliders','控制中心',
    '直接添加 AirClipboard 控件。无需先建个人快捷指令，也能分别发送和取回。',[
      ['从屏幕右上角向下轻扫','长按控制中心空白处进入编辑，轻点「添加控制」。'],
      ['搜索 AirClipboard','添加 Push Clipboard，再重复一次添加 Pull Clipboard。拖动到顺手的位置。'],
      ['试着传一段文字','手机复制会议链接，点 Push 发给电脑。电脑复制会议号后，点 Pull 并粘贴到手机。'],
    ],'完成设置',['可从第一步直接进入。系统控件使用当前选中的配对目标。'])
})()
