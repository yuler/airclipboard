// Row 03 — History (Gmail-Style Swipes & Pagination · Filtered & Search · Detail Sheet · Long-press Selection)
(function () {
  const { ico, pin, navBar, wrapPhone } = window.IOS

  window.SCREENS['history-swipe'] = () => wrapPhone(`
    ${navBar({ device: 'yule-omarchy', dot: 'green' })}
    <div class="ios-scroll">
      <div class="ios-toast">
        ${ico('arrowDown', 'sm')}<span>Received from yule-omarchy · Copied to iPhone</span>
        ${pin(1, 'PC 推送到达时自动插入列表顶部并弹出轻提示；默认自动写入系统剪贴板（设置可关）', 'top:-9px;right:6px', true)}
      </div>

      <div>
        <div class="ios-sec-head">
          <span class="ios-sec-title">History</span>
          <span class="ios-link">View All (86) ›</span>
        </div>
        <div class="ios-filters">
          <span class="ios-chip active">All</span>
          <span class="ios-chip">${ico('star', 'sm')} Starred</span>
          <span class="ios-chip">${ico('archive', 'sm')} Archived</span>
        </div>

        <div class="ios-card">
          <div class="swipe-wrap">
            <div class="h-row">
              <div class="h-body">
                <div class="h-title">Opening in existing browser session...</div>
                <div class="h-sub">${ico('arrowDown', 'sm')}<span>yule-omarchy · 2m ago</span></div>
              </div>
            </div>
            <div class="swipe-act archive">${ico('archive', 'sm')}<span>Archive</span></div>
            <div class="swipe-act delete">${ico('trash', 'sm')}<span>Delete</span></div>
            ${pin(2, '左滑（Trailing）：归档 Archive（靛蓝）+ 删除 Delete（红），仿 Gmail 手势', 'top:6px;right:6px', true)}
          </div>

          <div class="swipe-wrap">
            <div class="swipe-act star">${ico('star', 'sm')}<span>Star</span></div>
            <div class="swipe-act push">${ico('send', 'sm')}<span>Send</span></div>
            <div class="h-row">
              <div class="h-body">
                <div class="h-title">https://github.com/yuler/airclipboard/pull/54</div>
                <div class="h-sub">${ico('arrowDown', 'sm')}<span>yule-omarchy · 4m ago</span></div>
              </div>
            </div>
            ${pin(3, '右滑（Leading）：标星 Star（琥珀）+ 重新广播 Send（蓝）', 'top:6px;left:6px')}
          </div>

          <div class="h-row">
            <div class="h-body">
              <div class="h-title">修复 Disable Relay 保存不生效 + 纯 LAN 自动广播失效</div>
              <div class="h-sub">${ico('arrowDown', 'sm')}<span>yule-omarchy · 8m ago</span><span class="star-inline">${ico('star', 'sm')}</span></div>
            </div>
          </div>

          <div class="h-row">
            <div class="h-thumb">${ico('image')}</div>
            <div class="h-body">
              <div class="h-title">design-board-export.png</div>
              <div class="h-sub">${ico('arrowUp', 'sm')}<span>This iPhone · 1800×1200 · 16m ago</span></div>
            </div>
          </div>

          <div class="load-more-row">
            <span class="ios-spinner"></span>
            <span>Loading more · 20 / 86</span>
            ${pin(4, '触底分页自动加载（每页 20 条），支持长按任意条目激活多选批量操作（见 03d）', 'top:6px;right:8px', true)}
          </div>
        </div>
        <div class="ios-footer">Tap for Detail Sheet · Long-press any item to enter Selection Mode.</div>
      </div>
    </div>
  `, [
    'Gmail 式双向滑动：左滑 Archive / Delete，右滑 Star / Re-broadcast；行内去掉冗余 Copy/Star 按钮。',
    '列表底部支持触底分页加载（20 / 86），长按任意条目激活多选模式（见 03d）。',
  ])

  window.SCREENS['history-filtered'] = () => wrapPhone(`
    <div class="ios-nav">
      <div class="ios-icon-btn">${ico('chevL')}${pin(1, 'iOS 26 液态玻璃圆形导航按钮（返回 + 顶部右侧清空图标）', 'top:-8px;left:22px')}</div>
      <span class="ios-nav-title">History</span>
      <div class="ios-icon-btn danger">${ico('trash', 'sm')}</div>
    </div>
    <div class="ios-scroll">
      <div class="ios-search">${ico('search', 'sm')}<span>Search text, links, or device…</span></div>

      <div class="ios-filters" style="position:relative">
        <span class="ios-chip">All (86)</span>
        <span class="ios-chip active">${ico('star', 'sm')} Starred (3)</span>
        <span class="ios-chip">${ico('archive', 'sm')} Archived (5)</span>
        ${pin(2, 'All / Starred / Archived 筛选胶囊，持久化历史随时按标星与归档检索', 'top:-9px;right:2px', true)}
      </div>

      <div class="ios-card">
        <div class="h-row">
          <div class="h-body">
            <div class="h-title">修复 Disable Relay 保存不生效 + 纯 LAN 自动广播失效</div>
            <div class="h-sub">${ico('arrowDown', 'sm')}<span>yule-omarchy · 8m ago</span><span class="star-inline">${ico('star', 'sm')}</span></div>
          </div>
        </div>
        <div class="h-row">
          <div class="h-thumb file">${ico('file')}</div>
          <div class="h-body">
            <div class="h-title">airclipboard-spec-v2.md</div>
            <div class="h-sub">${ico('arrowUp', 'sm')}<span>This iPhone · 18 KB · Yesterday</span><span class="star-inline">${ico('star', 'sm')}</span></div>
          </div>
        </div>
        <div class="h-row">
          <div class="h-body">
            <div class="h-title">ssh -L 8080:localhost:8080 yule@192.168.20.189</div>
            <div class="h-sub">${ico('arrowDown', 'sm')}<span>studio-linux · 2 days ago</span><span class="star-inline">${ico('star', 'sm')}</span></div>
          </div>
        </div>
        <div class="load-more-row">
          <span class="ios-spinner"></span>
          <span>Loading more · 20 / 86</span>
        </div>
      </div>

      <div class="ios-footer">Archived items stay hidden from the main feed until you switch to Archived.</div>
    </div>
  `, [
    '03b 顶栏改为液态玻璃圆形 icon button（返回与清空），列表行彻底精简无尾随按钮。',
    '支持搜索 + All / Starred / Archived 筛选与底部触底分页加载。',
  ])

  window.SCREENS['history-detail'] = () => wrapPhone(`
    ${navBar({ device: 'yule-omarchy', dot: 'green' })}
    <div class="ios-backdrop"></div>
    <div class="ios-sheet">
      <div class="sheet-grab"></div>
      <div class="sheet-head">
        <span style="font-size:14px;font-weight:650">Clipboard Item</span>
        <span class="glass-pill-sm blue">Done</span>
      </div>
      <div class="sheet-body">
        <div class="ios-card ios-card-pad" style="display:flex;flex-direction:column;gap:5px">
          <div style="display:flex;align-items:center;justify-content:space-between">
            <span style="font-weight:600;display:inline-flex;align-items:center;gap:5px">${ico('arrowDown', 'sm')} yule-omarchy</span>
            <span class="bc-badge green">LAN · 19 ms</span>
          </div>
          <div style="font-size:11px;color:var(--ios-sub)">Received 2 minutes ago · Text · 284 bytes</div>
        </div>

        <div class="ios-card ios-card-pad" style="flex:1;position:relative">
          <div class="code" style="font-family:ui-monospace,SFMono-Regular,Menlo,monospace;font-size:12px;line-height:1.55;white-space:pre-wrap">airclipboard feat/omarchy-plugin &gt;
mise run plugin:omarchy:reload -- --restart

# Verified LAN auto-broadcast with Relay disabled
# Peers: yule-omarchy (192.168.20.189)</div>
          ${pin(1, '详情 Sheet 支持完整全文查看与原生局部文本选中（图片则支持缩放预览）', 'bottom:8px;right:8px', true)}
        </div>
      </div>

      <div class="sheet-dock" style="position:relative">
        <div class="dock-btn pri">${ico('copy', 'sm')}<span>Copy</span></div>
        <div class="dock-btn">${ico('send', 'sm')}<span>Send</span></div>
        <div class="dock-btn star">${ico('star', 'sm')}<span>Star</span></div>
        <div class="dock-btn">${ico('archive', 'sm')}<span>Archive</span></div>
        <div class="dock-btn del">${ico('trash', 'sm')}<span>Delete</span></div>
        ${pin(2, '底部 5 键操作坞：Copy / Broadcast / Star / Archive / Delete，一次触达', 'top:-11px;right:10px', true)}
      </div>
    </div>
  `, [
    '点击任意 History 行弹出中/大尺寸 Detail Sheet，解决原版列表截断无法看全文/局部选中的痛点。',
    '底部集中提供 Copy、Broadcast、Star、Archive、Delete 五项核心动作。',
  ])

  window.SCREENS['history-selection'] = () => wrapPhone(`
    <div class="ios-nav">
      <div class="glass-pill-sm">Cancel</div>
      <span class="ios-nav-title">2 Selected</span>
      <div class="glass-pill-sm blue">Select All${pin(1, '长按任意条目即激活多选模式：顶部切换为液态玻璃 Cancel / 已选数量 / Select All', 'top:-8px;right:-6px', true)}</div>
    </div>
    <div class="ios-scroll">
      <div class="ios-card">
        <div class="h-row selected">
          <span class="sel-check on">${ico('check', 'sm')}</span>
          <div class="h-body">
            <div class="h-title">修复 Disable Relay 保存不生效 + 纯 LAN 自动广播失效</div>
            <div class="h-sub">${ico('arrowDown', 'sm')}<span>yule-omarchy · Just now</span><span class="star-inline">${ico('star', 'sm')}</span></div>
          </div>
          ${pin(2, '左侧出现圆形勾选框，选中条目带浅蓝底色高亮，单击继续增减选区', 'top:8px;right:8px', true)}
        </div>
        <div class="h-row selected">
          <span class="sel-check on">${ico('check', 'sm')}</span>
          <div class="h-thumb">${ico('image')}</div>
          <div class="h-body">
            <div class="h-title">design-board-export.png</div>
            <div class="h-sub">${ico('arrowUp', 'sm')}<span>This iPhone · 1800×1200 · 16m ago</span></div>
          </div>
        </div>
        <div class="h-row">
          <span class="sel-check"></span>
          <div class="h-body">
            <div class="h-title">https://github.com/yuler/airclipboard/pull/54</div>
            <div class="h-sub">${ico('arrowDown', 'sm')}<span>yule-omarchy · 4m ago</span></div>
          </div>
        </div>
        <div class="h-row">
          <span class="sel-check"></span>
          <div class="h-body">
            <div class="h-title">airclipboard feat/omarchy-plugin &gt; mise run plugin:omarchy:reload</div>
            <div class="h-sub">${ico('arrowDown', 'sm')}<span>yule-omarchy · 12m ago</span></div>
          </div>
        </div>
      </div>

      <div class="glass-batch-bar">
        <div class="batch-btn star">${ico('star', 'sm')}<span>Star (2)</span></div>
        <div class="batch-btn arch">${ico('archive', 'sm')}<span>Archive (2)</span></div>
        <div class="batch-btn del">${ico('trash', 'sm')}<span>Delete (2)</span></div>
        ${pin(3, '底部悬浮液态玻璃批量操作栏：一键批量标星、归档或全组删除', 'top:-10px;right:8px', true)}
      </div>
    </div>
  `, [
    '长按任意 History 条目（伴随轻触觉反馈）直接进入多选模式，无需先点编辑按钮。',
    '顶部与底部均采用液态玻璃浮层，批量支持 Star / Archive / Delete。',
  ])
})()
