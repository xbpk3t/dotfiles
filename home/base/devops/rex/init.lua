-- Rex 配置：https://superlogical.com/rex/docs/reference/lua
--
-- 来源：the-nix-way/nome 的 home-manager/config/rex/init.lua（个人 dotfiles，
-- 按原样搬来做实验）。改写前先读官方 Lua 参考。
--
-- 这份配置在「只有 server、没有客户端」的 Linux 上也安全：
-- 每个用到 rex.ui.input 的地方都先判 rex.ui == nil，无客户端时直接跳过，
-- 退化成「开一个普通 tab」。action/bind 本身由 server 注册，CLI 可以
-- `rex do <action>` 调用。
--
-- 自动命名不在这里：它依赖 rex.on 长驻 watcher，而这个版本的 Rex 不跑
-- init.lua 里的 rex.on。见同目录 autoname.lua。

local terminal = "com.superlogical.terminal"

-- The working directory of a block's foreground process, or nil if Rex can't tell
local function block_cwd(block_id)
  if block_id == nil then
    return nil
  end
  local ok, process = pcall(rex.block.call, terminal, "process", { block_id = block_id })
  return ok and process and process.foreground and process.foreground.cwd or nil
end

-- Open a tab in the focused terminal's directory, then offer to name it.
-- Submitting an empty name or pressing Escape leaves it to the automatic name.
rex.action({
  name = "new_tab",
  title = "New Named Tab…",
  description = "Open a new tab and ask for its name",
  run = function(ctx)
    local window, err = rex.session.new_window({
      layout = rex.layout.block({
        flavor = terminal .. ".shell",
        options = { cwd = block_cwd(ctx.block_id) },
      }),
    })
    if err ~= nil then
      error(err, 0)
    end

    -- Prompts need Rex 0.1.0-preview.21 or later; on older servers this is a plain new tab
    if rex.ui == nil then
      return
    end

    local name = rex.ui.input({
      title = "Name this tab",
      placeholder = "Return or Escape to name it after its directory",
      confirm = "Name tab",
    })
    name = name and name:match("^%s*(.-)%s*$")
    if name == nil or name == "" then
      return
    end

    local _, label_err = rex.session.set_window_label({
      window_id = window.window_id,
      label = name,
    })
    if label_err ~= nil then
      error(label_err, 0)
    end
  end,
})

rex.bind("cmd+t", "new_tab")

-- Ask for a new label, trimmed. Returns nil on Escape; an empty string resets
-- the label to Rex's default.
local function prompt_label(title)
  if rex.ui == nil then
    return nil
  end
  local name = rex.ui.input({
    title = title,
    placeholder = "Leave empty to name it after its directory",
    confirm = "Rename",
  })
  return name and name:match("^%s*(.-)%s*$")
end

-- The window (tab) that holds a block, or else the session's active window.
-- Actions only get ctx.block_id, so look it up in the session view.
-- 失败/缺字段时返回 nil，而不是直接对 nil 做索引。
local function window_of(block_id)
  local view = rex.session.view({})
  if view == nil then
    return nil
  end
  for _, window in ipairs(view.windows or {}) do
    for _, layer in ipairs(window.layers or {}) do
      for _, block in ipairs(layer.blocks or {}) do
        if block.block_id == block_id then
          return window.window_id
        end
      end
    end
  end
  return view.active_window_id
end

rex.action({
  name = "rename_tab",
  title = "Rename Tab…",
  description = "Rename the focused tab",
  run = function(ctx)
    local name = prompt_label("Rename this tab")
    if name == nil then
      return
    end
    local window_id = window_of(ctx.block_id)
    if window_id == nil then
      return
    end
    local _, err = rex.session.set_window_label({
      window_id = window_id,
      label = name,
    })
    if err ~= nil then
      error(err, 0)
    end
  end,
})

rex.action({
  name = "rename_pane",
  title = "Rename Pane…",
  description = "Rename the focused pane",
  run = function(ctx)
    local name = prompt_label("Rename this pane")
    if name == nil then
      return
    end
    local _, err = rex.session.set_block_label({
      block_id = ctx.block_id,
      label = name,
    })
    if err ~= nil then
      error(err, 0)
    end
  end,
})

rex.bind("cmd+shift+r", "rename_tab")
rex.bind("cmd+r", "rename_pane")
