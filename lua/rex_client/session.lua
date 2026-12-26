local agents = require("rex_client.agents")
local layout = require("rex_client.layout")
local sidebar = require("rex_client.sidebar")
local terminal_view = require("rex_client.view")

local M = {}

local TERMINAL_CREATOR = "com.superlogical.terminal"
local SETTLE_MS = 100
local TAB_NAME_WIDTH = 30
local DEFAULT_LABEL = "^Window " .. ("%x"):rep(8) .. "$"

local sessions = {}
local recent

local function notify(message, level)
  vim.notify("Rex: " .. message, level or vim.log.levels.ERROR)
end

local function layout_windows(tab)
  return vim.tbl_filter(function(window)
    return vim.api.nvim_win_get_config(window).relative == "" and not sidebar.is_sidebar(window)
  end, vim.api.nvim_tabpage_list_wins(tab))
end

local function close_window(window)
  if not vim.api.nvim_win_is_valid(window) then
    return
  end
  local tab = vim.api.nvim_win_get_tabpage(window)
  if #vim.api.nvim_list_tabpages() == 1 and #layout_windows(tab) == 1 then
    vim.api.nvim_win_set_buf(window, vim.api.nvim_create_buf(true, false))
  else
    vim.api.nvim_win_close(window, true)
  end
end

local function wipe(view)
  if vim.api.nvim_buf_is_valid(view.buffer) then
    for _, window in ipairs(vim.fn.win_findbuf(view.buffer)) do
      close_window(window)
    end
    vim.api.nvim_buf_delete(view.buffer, { force = true })
  end
  view.close()
end

local function tiled_layout(window)
  for _, layer in ipairs(window.layers) do
    if layer.kind == "tiled" then
      return layer.layout
    end
  end
end

local function tab_name(window)
  local title = window.label:match(DEFAULT_LABEL) and agents.title(window.focused_block_id)
  return (sidebar.fit(title or window.label, TAB_NAME_WIDTH):gsub("%%", "%%%%"))
end

-- bufferline hides itself when few files are listed, and Rex terminals aren't listed.
local function show_tab_line()
  local bufferline = package.loaded["bufferline.config"]
  if bufferline and bufferline.options then
    bufferline.options.always_show_bufferline = true
    vim.o.showtabline = 2
  end
end

local function new(connection, path, session_id, label)
  local session = { session_id = session_id }
  local views, hidden, tabs, warned = {}, {}, {}, {}
  local newest = layout.newest()
  local current, focus, dormant, follow, opening_window, ended
  local known_blocks = {}
  local pending, fetching, fetch_again = 0, false, false
  local settle_timer = assert(vim.uv.new_timer())
  local apply, check

  local function find_panes(tab)
    local panes = {}
    if vim.api.nvim_tabpage_is_valid(tab.page) then
      for _, window in ipairs(layout_windows(tab.page)) do
        local block_id = vim.b[vim.api.nvim_win_get_buf(window)].rex_block
        if block_id and views[block_id] and not panes[block_id] then
          panes[block_id] = window
        end
      end
    end
    return panes
  end

  local function is_known()
    return true
  end

  local function focused_pane()
    local block_id = vim.b.rex_block
    return block_id and views[block_id] and block_id
  end

  local function refresh()
    if fetching then
      fetch_again = true
      return
    end
    if pending > 0 or dormant then
      return
    end
    fetching = true
    connection.call("session.view", { session_id = session_id }, function(err, view)
      fetching = false
      if fetch_again then
        fetch_again = false
        return refresh()
      end
      if err and err.code == "session_not_found" then
        return apply({ revision = math.huge, windows = {} })
      elseif err then
        if err.code ~= "disconnected" then
          notify(err.message)
        end
        return
      end
      if settle_timer:is_active() then
        check()
      end
      -- Rex's answer to our own change is still coming, and this view may be from before it.
      if pending == 0 then
        apply(view)
      end
    end)
  end

  local function change(method, payload, quiet, on_done)
    if method ~= "client.undo_close" then
      payload.session_id = session_id
    end
    pending = pending + 1
    connection.call(method, payload, function(err, result)
      pending = pending - 1
      if on_done then
        on_done(result)
      end
      if err and not (quiet and err.code == "disconnected") then
        notify(err.message)
      end
      if pending == 0 then
        refresh()
      end
    end)
  end

  local function place(window, block_id)
    if not views[block_id] then
      views[block_id] = terminal_view.create(connection, path, {
        session_id = session_id,
        block_id = block_id,
        label = label,
      })
    end
    terminal_view.show(views[block_id], window)
  end

  local function shown_trees(view)
    local terminals, trees = {}, {}
    for _, window in ipairs(view.windows or {}) do
      for _, layer in ipairs(window.layers) do
        for _, block in ipairs(layer.blocks or {}) do
          local floating = layer.kind ~= "tiled"
          local supported = block.creator_name == TERMINAL_CREATOR
          terminals[block.block_id] = supported and not floating
          if (floating or not supported) and not warned[block.block_id] then
            warned[block.block_id] = true
            local kind = floating and "a floating pane" or "a pane that isn't a terminal"
            notify(label .. " has " .. kind .. ", which can't be shown yet", vim.log.levels.WARN)
          end
        end
      end
      local function is_shown(block_id)
        return terminals[block_id] and not hidden[block_id]
      end
      local zoomed = window.tiled_zoomed_block_id
      if zoomed and is_shown(zoomed) then
        trees[window.window_id] = { block_id = zoomed }
      else
        trees[window.window_id] = layout.prune(tiled_layout(window), is_shown)
      end
    end
    return trees, terminals
  end

  local function replace_ended_views(terminals)
    for block_id, view in pairs(views) do
      local gone = not vim.api.nvim_buf_is_valid(view.buffer)
      if terminals[block_id] and (gone or view.ended) then
        views[block_id] = nil
        if not gone then
          for _, window in ipairs(vim.fn.win_findbuf(view.buffer)) do
            place(window, block_id)
          end
        end
        wipe(view)
      end
    end
  end

  local function keep_other_sizes(action)
    local restore = {}
    for _, tab in pairs(tabs) do
      if vim.api.nvim_tabpage_is_valid(tab.page) then
        local panes = vim.tbl_values(find_panes(tab))
        for _, window in ipairs(layout_windows(tab.page)) do
          if not vim.list_contains(panes, window) then
            local options = vim.wo[window]
            restore[window] = { options.winfixwidth, options.winfixheight }
            options.winfixwidth, options.winfixheight = true, true
          end
        end
      end
    end
    local ok, err = pcall(action)
    for window, fixed in pairs(restore) do
      if vim.api.nvim_win_is_valid(window) then
        vim.wo[window].winfixwidth, vim.wo[window].winfixheight = fixed[1], fixed[2]
      end
    end
    if not ok then
      error(err, 0)
    end
  end

  local function update_tab(tab, tree)
    local panes = find_panes(tab)
    local shown = {}
    for _, block_id in ipairs(layout.leaves(tree)) do
      shown[block_id] = true
    end
    local old = tab.tree and layout.filter(tab.tree, vim.tbl_keys(panes))
    local anchor
    if old then
      old = layout.filter(old, layout.leaves(tree))
    end
    if tree and not old then
      anchor = vim.api.nvim_open_win(vim.api.nvim_create_buf(false, true), false, {
        win = layout_windows(tab.page)[1] or vim.api.nvim_tabpage_get_win(tab.page),
        split = "right",
      })
      vim.bo[vim.api.nvim_win_get_buf(anchor)].bufhidden = "wipe"
      layout.build(tree, anchor, place)
    end
    local kept = layout.leaves(old)
    for block_id, window in pairs(panes) do
      if not shown[block_id] or not vim.list_contains(kept, block_id) then
        close_window(window)
      end
    end
    if tree and old then
      layout.update(old, tree, panes, place, close_window)
    end
    tab.tree = tree
  end

  local function add_tab(window_id, tree, after)
    if opening_window and vim.api.nvim_win_is_valid(opening_window) then
      local window = opening_window
      opening_window = nil
      tabs[window_id] = { page = vim.api.nvim_win_get_tabpage(window), tree = tree }
      return layout.build(tree, window, place)
    end
    local scratch = vim.api.nvim_create_buf(false, true)
    vim.bo[scratch].bufhidden = "wipe"
    local page = vim.api.nvim_open_tabpage(scratch, false, { after = after })
    tabs[window_id] = { page = page, tree = tree }
    layout.build(tree, vim.api.nvim_tabpage_get_win(page), place)
  end

  local function update_tabs(view, trees)
    local kept = {}
    for _, window in ipairs(view.windows or {}) do
      kept[window.window_id] = true
    end
    if opening_window and trees[view.active_window_id] and not tabs[view.active_window_id] then
      add_tab(view.active_window_id, trees[view.active_window_id])
    end
    opening_window = nil
    for index, window in ipairs(view.windows or {}) do
      local tab, tree = tabs[window.window_id], trees[window.window_id]
      if tab and vim.api.nvim_tabpage_is_valid(tab.page) then
        update_tab(tab, tree)
      elseif tree then
        local after = #vim.api.nvim_list_tabpages()
        for other = #view.windows, 1, -1 do
          local neighbor = tabs[view.windows[other].window_id]
          if other ~= index and neighbor and vim.api.nvim_tabpage_is_valid(neighbor.page) then
            local number = vim.api.nvim_tabpage_get_number(neighbor.page)
            after = other > index and number - 1 or number
            if other < index then
              break
            end
          end
        end
        add_tab(window.window_id, tree, after)
      end
      tab = tabs[window.window_id]
      if tab and vim.api.nvim_tabpage_is_valid(tab.page) then
        vim.t[tab.page].name = tab_name(window)
      end
    end
    if #(view.windows or {}) > 1 then
      show_tab_line()
    end
    for window_id, tab in pairs(tabs) do
      if not kept[window_id] then
        for _, window in pairs(find_panes(tab)) do
          close_window(window)
        end
        if vim.api.nvim_tabpage_is_valid(tab.page) then
          vim.t[tab.page].name = nil
        end
        tabs[window_id] = nil
      elseif not vim.api.nvim_tabpage_is_valid(tab.page) then
        tabs[window_id] = nil
      end
    end
  end

  local function other_windows(tab, panes)
    local others = vim.tbl_filter(function(window)
      return not vim.list_contains(vim.tbl_values(panes), window)
    end, layout_windows(tab.page))
    table.sort(others)
    return table.concat(others, " ")
  end

  local function resize_tabs()
    for _, tab in pairs(tabs) do
      if tab.tree then
        local panes = find_panes(tab)
        layout.resize(tab.tree, panes)
        tab.sizes = layout.sizes(tab.tree, panes)
        tab.others = other_windows(tab, panes)
      end
    end
  end

  local function focus_windows(view, previous_block)
    local wanted
    for _, window in ipairs(view.windows or {}) do
      local tab = tabs[window.window_id]
      local pane = tab and find_panes(tab)[window.focused_block_id]
      if window.window_id == view.active_window_id then
        wanted = window.focused_block_id
      end
      if pane and tab.page ~= vim.api.nvim_get_current_tabpage() then
        vim.api.nvim_tabpage_set_win(tab.page, pane)
      end
    end
    local target
    if follow or (previous_block and wanted ~= focus) then
      target = wanted
    elseif previous_block ~= focused_pane() then
      target = previous_block
    end
    focus = wanted
    for _, tab in pairs(target and tabs or {}) do
      local window = find_panes(tab)[target]
      if window then
        vim.api.nvim_set_current_win(window)
      end
    end
  end

  function apply(view)
    if ended or not newest.accept(view.revision) then
      return
    end
    current = view
    label = view.label or label
    local was_typing = vim.fn.mode() == "t" or follow == "type"
    local previous_block = focused_pane()
    local trees, terminals = shown_trees(view)
    keep_other_sizes(function()
      replace_ended_views(terminals)
      update_tabs(view, trees)
    end)
    for block_id, block_view in pairs(views) do
      if not terminals[block_id] then
        views[block_id] = nil
        wipe(block_view)
      end
    end
    focus_windows(view, previous_block)
    -- After focusing, because Neovim widens a narrow window when it is entered ('winwidth').
    resize_tabs()
    follow = nil
    if was_typing and focused_pane() then
      vim.cmd.startinsert()
    end
    for block_id in pairs(vim.tbl_extend("keep", known_blocks, terminals)) do
      agents.set_closed(block_id, terminals[block_id] == nil)
    end
    known_blocks = terminals
    if #(view.windows or {}) == 0 then
      ended = true
      sessions[session_id] = nil
      settle_timer:close()
      notify(label .. " has no terminals left", vim.log.levels.INFO)
    end
  end

  local function update_hidden()
    local changed = false
    for _, window in ipairs(current.windows or {}) do
      local tab = tabs[window.window_id]
      if tab and not vim.api.nvim_tabpage_is_valid(tab.page) then
        for _, block_id in ipairs(layout.leaves(layout.prune(tiled_layout(window), is_known))) do
          hidden[block_id], changed = true, true
        end
        tabs[window.window_id] = nil
      end
    end
    for _, tab in pairs(tabs) do
      local panes = find_panes(tab)
      for _, block_id in ipairs(layout.leaves(tab.tree)) do
        if not panes[block_id] then
          hidden[block_id], changed = true, true
        end
      end
      for block_id in pairs(panes) do
        if hidden[block_id] then
          hidden[block_id], changed = nil, true
        end
      end
    end
    if changed then
      dormant = next(vim.tbl_map(function(tree)
        return tree
      end, (shown_trees(current)))) == nil
      if dormant then
        for _, tab in pairs(tabs) do
          tab.tree = nil
        end
      else
        apply(current)
      end
    end
  end

  local function update_borders()
    for _, tab in pairs(tabs) do
      if tab.tree and vim.api.nvim_tabpage_is_valid(tab.page) then
        local panes = find_panes(tab)
        local sizes = layout.sizes(tab.tree, panes)
        local others = other_windows(tab, panes)
        if
          sizes.width ~= tab.sizes.width
          or sizes.height ~= tab.sizes.height
          or others ~= tab.others -- Neovim evens out all windows when one opens or closes.
        then
          layout.resize(tab.tree, panes)
          sizes = layout.sizes(tab.tree, panes)
        else
          for _, border in ipairs(layout.moved_borders(tab.sizes, sizes)) do
            change("session.resize_pane", border, true)
          end
        end
        tab.sizes, tab.others = sizes, others
      end
    end
  end

  function check()
    settle_timer:stop()
    if not current then
      return
    end
    update_hidden()
    update_borders()
    local block_id = focused_pane()
    if block_id then
      recent = session
    end
    if block_id and not dormant and not hidden[block_id] and block_id ~= focus then
      focus = block_id
      change("session.focus_block", { block_id = block_id }, true)
    end
  end

  function session.check_soon()
    settle_timer:start(
      SETTLE_MS,
      0,
      vim.schedule_wrap(function()
        if sessions[session_id] == session then
          check()
        end
      end)
    )
  end

  function session.attach(window, block_id)
    connection.call("session.attach", { session_id = session_id }, function(err, result)
      if err then
        if err.code == "session_not_found" then
          return apply({ revision = math.huge, windows = {} })
        elseif err.code ~= "disconnected" then
          notify(err.message)
        end
        return
      end
      opening_window = window
      if not dormant then
        apply(result.view)
      end
      if block_id then
        session.go_to(block_id)
      end
    end)
  end

  function session.go_to(block_id)
    check()
    hidden[block_id], dormant, follow = nil, false, "type"
    change("session.focus_block", { block_id = block_id })
  end

  function session.reopen()
    hidden, dormant, follow = {}, false, "type"
    session.attach()
  end

  function session.open(window, block_id)
    follow = "type"
    session.attach(window, block_id)
  end

  function session.on_change(revision)
    if revision > newest.revision then
      refresh()
    end
  end

  function session.on_destroyed()
    apply({ revision = math.huge, windows = {} })
  end

  function session.owns_tab(page)
    for _, tab in pairs(tabs) do
      if tab.page == page then
        return true
      end
    end
    return false
  end

  local function rex_window(page)
    for _, window in ipairs(current and current.windows or {}) do
      local tab = tabs[window.window_id]
      if tab and tab.page == page then
        return window, tab
      end
    end
  end

  function session.tab_blocks(page)
    local window = rex_window(page)
    return window and layout.leaves(layout.prune(tiled_layout(window), is_known)) or {}
  end

  function session.anchor(page)
    local _, tab = rex_window(page)
    return focused_pane() or (tab and layout.leaves(tab.tree)[1])
  end

  local function visible_window(block_id)
    return find_panes({ page = vim.api.nvim_get_current_tabpage() })[block_id]
  end

  function session.is_visible(block_id)
    return visible_window(block_id) ~= nil
  end

  function session.hide(block_id)
    local page = vim.api.nvim_get_current_tabpage()
    if #vim.api.nvim_list_tabpages() == 1 and #layout_windows(page) == 1 then
      return false
    end
    vim.api.nvim_win_close(visible_window(block_id), true)
    check()
    return true
  end

  function session.write(block_id, data)
    connection.call("client.action", {
      action = "com.superlogical.terminal.write",
      session_id = session_id,
      block_id = block_id,
      args = { data = data },
    })
  end

  function session.running_pids(block_id, callback)
    connection.call("com.superlogical.terminal.process", {
      session_id = session_id,
      block_id = block_id,
      args = vim.empty_dict(),
    }, function(err, result)
      local pids = {}
      if result then
        for _, process in ipairs(result.ancestors or {}) do
          pids[process.pid] = true
        end
        for _, process in pairs({ result.child, result.foreground }) do
          pids[process.pid] = true
        end
      end
      callback(err, pids)
    end)
  end

  function session.activate()
    if dormant or hidden[focus] then
      return session.reopen()
    end
    check()
    follow = "type"
    refresh()
  end

  function session.update_names()
    for _, window in ipairs(current and current.windows or {}) do
      local tab = tabs[window.window_id]
      if tab and vim.api.nvim_tabpage_is_valid(tab.page) then
        local name = tab_name(window)
        if vim.t[tab.page].name ~= name then
          vim.t[tab.page].name = name
          vim.cmd.redrawtabline()
        end
      end
    end
  end

  function session.focused_pane()
    return focused_pane()
  end

  function session.command(method, payload, typing, on_done)
    -- A focus change that is still waiting must reach Rex first, or it would undo this one.
    check()
    follow, dormant = typing and "type" or true, false
    change(method, payload, false, on_done)
  end

  return session
end

function M.open(connection, path, session_id, label, in_new_tab)
  if sessions[session_id] then
    return sessions[session_id].reopen()
  end
  local window = vim.api.nvim_get_current_win()
  local floating = vim.api.nvim_win_get_config(window).relative ~= ""
  if in_new_tab or floating or sidebar.is_sidebar(window) then
    window = nil
  end
  for _, session in pairs(sessions) do
    if session.owns_tab(vim.api.nvim_get_current_tabpage()) then
      window = nil
    end
  end
  sessions[session_id] = new(connection, path, session_id, label)
  recent = sessions[session_id]
  sessions[session_id].open(window)
end

function M.switch(connection, path, session_id, label)
  if sessions[session_id] then
    recent = sessions[session_id]
    return sessions[session_id].activate()
  end
  M.open(connection, path, session_id, label, true)
end

function M.recent()
  local page = vim.api.nvim_get_current_tabpage()
  for _, session in pairs(sessions) do
    if session.owns_tab(page) then
      return session
    end
  end
  return recent and sessions[recent.session_id] == recent and recent or nil
end

function M.update_names()
  for _, session in pairs(sessions) do
    session.update_names()
  end
end

function M.go_to(connection, path, agent)
  local session = sessions[agent.session_id]
  if session then
    return session.go_to(agent.block_id)
  end
  session = new(connection, path, agent.session_id, agent.session)
  sessions[agent.session_id] = session
  session.open(nil, agent.block_id)
end

function M.is_open(session_id)
  return sessions[session_id] ~= nil
end

function M.current()
  for _, session in pairs(sessions) do
    local block_id = session.focused_pane()
    if block_id then
      return session, block_id
    end
  end
end

function M.on_event(event)
  local payload = event.payload or {}
  local session = sessions[payload.session_id]
  if not session then
    return
  end
  if event.type == "session_destroyed" then
    session.on_destroyed()
  elseif event.type == "session_event" and payload.event.type == "session_view_changed" then
    session.on_change(payload.event.payload.revision)
  end
end

function M.attach_all()
  for _, session in pairs(sessions) do
    session.attach()
  end
end

vim.api.nvim_create_autocmd(
  { "WinResized", "WinClosed", "BufWinEnter", "WinEnter", "TabEnter", "TabClosed" },
  {
    group = vim.api.nvim_create_augroup("RexClientSessions", { clear = true }),
    callback = function()
      for _, session in pairs(sessions) do
        session.check_soon()
      end
    end,
  }
)

return M
