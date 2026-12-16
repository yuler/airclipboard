// Row 04: 全组广播删除与清空历史 (Broadcast Tombstone & Clear All)
(function () {
  const { pin, notesList, macDesktop, historyRow } = window.UI

  function renderMac() {
    const inner = `
      <div class="mac-popover">
        <div class="pop-head">
          <div class="grp-btn"><i class="dot ok"></i><span>个人组</span></div>
          <span class="route-pill">已同步删除</span>
        </div>

        <div class="del-toast" style="position:relative">
          <span>🗑 已从「个人组」全组删除 1 条记录</span>
          ${pin(1, '单条删除：发送加密 tombstone 事件到组内并清理 Relay 队列，在线设备立即移除，离线设备上线后也不会复活', 'top:-10px;right:-8px', true)}
        </div>

        <div class="h-list dimmed">
          ${historyRow({
            text: 'git worktree add -b feat/group .worktree/group origin/main',
            dev: 'MacBook Pro',
            time: '18 分钟前',
          })}
          ${historyRow({
            text: 'ssh yule@100.64.0.12 -p 2222',
            dev: 'Linux Desktop',
            time: '1 小时前',
          })}
        </div>

        <div class="confirm-card" style="position:relative">
          <strong>清空「个人组」全部共享历史？</strong>
          <p>将同步清除本机、组内其他设备以及 Relay 缓存队列（最多 50 条 / 24h）中的历史记录，此操作不可撤销。</p>
          <div class="confirm-btns">
            <span class="btn-ghost">取消</span>
            <span class="btn-danger">全组清空</span>
          </div>
          ${pin(2, '清空全部同样广播 clear_all(before_ts) 事件，确保验证码、Token 等敏感片段全端彻底抹除', 'bottom:-10px;right:8px', true)}
        </div>
      </div>`

    return (
      macDesktop(inner, { active: true, status: '个人组 · LAN' }) +
      notesList([
        '单条删除与清空全部均为全组广播同步，防止已删敏感记录从 Relay 或其他设备回流复活。',
        '清空全部带二次确认，明确提示作用范围为当前设备组与 Relay 缓存。',
      ])
    )
  }

  function renderIos() {
    const html = `
      <div class="ios-app">
        <div class="ios-nav">
          <div class="ios-grp-pill"><i class="dot ok"></i><span>个人组</span></div>
          <span class="link-danger" style="font-size:13px">清空</span>
        </div>

        <div class="ios-list" style="position:relative">
          ${historyRow(
            {
              text: '验证码 482910（5 分钟内有效）',
              dev: 'iPhone',
              time: '3 分钟前',
              swiped: true,
              pinHtml: pin(1, '左滑单条立即广播删除到全组并清理 Relay 缓存', 'top:-10px;right:6px', true),
            },
            { ios: true }
          )}
          ${historyRow(
            {
              text: 'git worktree add -b feat/group .worktree/group origin/main',
              dev: 'MacBook Pro',
              time: '18 分钟前',
            },
            { ios: true }
          )}
        </div>

        <div class="ios-sheet-mask">
          <div class="ios-action-sheet" style="position:relative">
            <div class="as-head">
              <strong>清空「个人组」全部历史？</strong>
              <span>将从组内所有设备及 Relay 缓存中同步移除。</span>
            </div>
            <div class="as-danger">清空全组历史</div>
            <div class="as-cancel">取消</div>
            ${pin(2, 'iOS 原生底部确认弹窗：明确说明是全组清空，而非仅清除本机', 'top:-10px;left:10px')}
          </div>
        </div>
      </div>`

    return (
      BOARD.frame('phone', html) +
      notesList([
        'iOS 端左滑直接触发全组删除，顶部「清空」弹出底部确认表。',
        '协议层记录带时间戳的清空水位线（clear_before_ts），离线手机上线后自动丢弃旧条目。',
      ])
    )
  }

  window.SCREENS['delete'] = (v) => (v === 'mac' ? renderMac() : renderIos())
})()
