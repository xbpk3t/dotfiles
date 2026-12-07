-- Rex 自动命名（tab 名 = 当前 pane 的目录名，pane 名 = 自己的目录名）。
--
-- 来源：the-nix-way/nome 的 home-manager/config/rex/autoname.lua。
--
-- ── 为什么是独立文件，而不是并进 init.lua ──────────────────────────────────
-- 它靠 rex.on(...) 长驻监听 process_changed / session_view_changed；而这个
-- 版本的 Rex **不会**从 init.lua 里跑 rex.on。上游的用法是把它当成一个
-- watcher 单独起：
--
--     rex do ~/Desktop/dotfiles/home/base/devops/rex/autoname.lua --all
--
-- 所以 programs.rex.config 只写 init.lua（actions/binds），本文件手动跑。
-- 规则：手输的名字优先；改成空则回到自动名；重启后按「当前目录名」判断
-- 某个名字是不是自动起的。
--
-- ⚠ 本文件不进 ~/.config/rex/：被写进 store 是只读路径，watcher 需要的是
-- 仓库里的可改副本（和 herdr-app 的 mods 同一个理由）。本目录有自己的
-- default.nix，所以 mylib.scanPaths 不会把它当成没有入口的裸目录。

local terminal = "com.superlogical.terminal"

-- Call a server method, returning nil instead of raising if it fails
local function call(method, args)
  local ok, result = pcall(rex.call, method, args)
  if ok then
    return result
  end
  return nil
end

-- The working directory of a shell's foreground process, or nil if Rex can't tell
local function block_cwd(session_id, block_id)
  local process = call(terminal .. ".process", { session_id = session_id, block_id = block_id, args = {} })
  return process and process.foreground and process.foreground.cwd or nil
end

-- The last part of a path: /foo/bar/baz is baz, and / is /
local function basename(path)
  if path == nil or path == "" then
    return nil
  end
  local trimmed = path:gsub("/+$", "")
  if trimmed == "" then
    return "/"
  end
  return trimmed:match("([^/]+)$")
end

-- Each pane's directory as last seen, and the name this script last gave each pane and tab.
-- IDs are unique across sessions, so one table covers them all.
local last_cwd = {}
local auto_label = {}
-- id -> 所属 session。清理时只删本 session 的条目，不能误删其它 session 的。
local id_session = {}

-- Rex's own labels: "shell" for a new pane, and "Block 89abcdef" or "Window 89abcdef" after a reset
local function is_default(label)
  return label == "" or label == "shell" or label:match("^Block %x+$") ~= nil or label:match("^Window %x+$") ~= nil
end

-- A label is automatic unless someone typed it: Rex's default, the name this script gave it, or
-- the name of a directory it was in. The last case covers names given before a restart.
local function is_automatic(id, label, cwds)
  if is_default(label) or auto_label[id] == label then
    return true
  end
  for _, cwd in ipairs(cwds) do
    if basename(cwd) == label then
      return true
    end
  end
  return false
end

-- Bring every automatic name in a session up to date. A label is written only when it changes,
-- so the session_view_changed this causes finds nothing left to do.
local function sync_names(session_id, changed_block_id, old_cwd)
  if session_id == nil then
    return
  end
  local view = call("session.view", { session_id = session_id })
  if view == nil or view.windows == nil then
    return
  end

  -- 本次 view 里出现过的 block / window id。watcher 是长驻的，pane/tab 关闭后
  -- 旧条目必须清掉，否则 last_cwd / auto_label 会随会话一直增长。
  local seen = {}

  for _, window in ipairs(view.windows) do
    local window_cwds = {}
    seen[window.window_id] = true
    id_session[window.window_id] = session_id

    for _, layer in ipairs(window.layers or {}) do
      for _, block in ipairs(layer.blocks or {}) do
        local id = block.block_id
        seen[id] = true
        id_session[id] = session_id
        -- 只给 shell block 记录 cwd：process_changed 对任何 flavor 都会触发，
        -- 若无条件写 last_cwd，编辑器/herdr 之类的 pane 也会被改成目录名。
        if last_cwd[id] == nil and block.flavor == terminal .. ".shell" then
          last_cwd[id] = block_cwd(session_id, id)
        end

        local cwd = last_cwd[id]
        if cwd ~= nil then
          local cwds = { cwd }
          if id == changed_block_id and old_cwd ~= nil then
            table.insert(cwds, old_cwd)
          end
          for _, c in ipairs(cwds) do
            table.insert(window_cwds, c)
          end

          local name = basename(cwd)
          local label = block.label or ""
          if label == name then
            auto_label[id] = name
          elseif is_automatic(id, label, cwds) then
            -- 只有写入成功才记 auto_label：失败时仍记，会让 is_automatic 以后
            -- 判 false，这个 pane 永久停在旧自动名上。
            if call("session.set_block_label", { session_id = session_id, block_id = id, label = name }) ~= nil then
              auto_label[id] = name
            end
          end
        end
      end
    end

    local name = basename(window.focused_block_id and last_cwd[window.focused_block_id])
    local label = window.label or ""
    if name ~= nil and label == name then
      auto_label[window.window_id] = name
    elseif name ~= nil and is_automatic(window.window_id, label, window_cwds) then
      if
        call("session.set_window_label", { session_id = session_id, window_id = window.window_id, label = name }) ~= nil
      then
        auto_label[window.window_id] = name
      end
    end
  end

  -- 清理本 session 里已经消失的 id（关闭的 pane/tab）。
  -- 只删 id_session 指向本 session 的条目；其它 session 的条目不能动。
  for id, sid in pairs(id_session) do
    if sid == session_id and not seen[id] then
      id_session[id] = nil
      last_cwd[id] = nil
      auto_label[id] = nil
    end
  end
end

-- A shell's directory changed, or its foreground process did
rex.on(terminal .. ".process_changed", function(ev)
  local old_cwd = last_cwd[ev.block_id]
  -- 只为已知的 shell block 更新 cwd；未知 block 交给 sync_names 按 flavor 判断，
  -- 否则非 shell 的 pane 也会被自动改名成目录名。
  if old_cwd ~= nil then
    local new_cwd = block_cwd(ev.session_id, ev.block_id)
    -- cwd 没变时标签不可能变，跳过整个 session 遍历（这是最常见的情况）。
    if new_cwd == old_cwd then
      return
    end
    last_cwd[ev.block_id] = new_cwd
  end
  sync_names(ev.session_id, ev.block_id, old_cwd)
end)

-- Focus moved, or a pane or tab opened, closed, or was renamed
rex.on("session_view_changed", function(ev)
  sync_names(ev.session_id)
end)

-- Name what's already open, and note each pane's directory so that names given before this
-- watcher started still count as automatic
local sessions = call("session.list", {})
for _, session in ipairs(sessions and sessions.sessions or {}) do
  sync_names(session.session_id)
end
