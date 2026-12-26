local M = {}

local TERMINAL_CREATOR = "com.superlogical.terminal"
local TERMINAL = TERMINAL_CREATOR .. "."
local URGENCY = { blocked = 1, error = 2, done = 3, working = 4, idle = 5 }

local blocks, labels, handlers = {}, {}, {}
local synced = false

local function changed()
  if handlers.on_change then
    handlers.on_change()
  end
end

local function shown_state(record)
  local state = URGENCY[record.state] and record.state or "idle"
  local finished = state == "done" or state == "error"
  return finished and record.seen and "idle" or state
end

local function most_urgent(records)
  local best, best_state
  for _, id in ipairs(vim.fn.sort(vim.tbl_keys(records))) do
    local state = shown_state(records[id])
    if not best or URGENCY[state] < URGENCY[best_state] then
      best, best_state = records[id], state
    end
  end
  return best, best_state
end

local function describe(block_id)
  local block = blocks[block_id]
  if block and block.closed then
    return nil
  end
  local record, state = most_urgent(block and block.records or {})
  if not record then
    if not (block and block.expected_app) then
      return nil
    end
    record, state = { effective_app = block.expected_app, starting = true }, "idle"
  end
  return {
    block_id = block_id,
    session_id = block.session_id,
    session = labels[block.session_id] or "",
    app = record.effective_app or (record.owner and record.owner.name) or "program",
    state = state,
    starting = record.starting,
    owner_pid = record.owner and record.owner.pid,
    message = record.msg or record.title or record.kind or block.title or "",
  }
end

local function block_for(session_id, block_id)
  blocks[block_id] = blocks[block_id] or { records = {}, version = 0 }
  blocks[block_id].session_id = session_id
  return blocks[block_id]
end

local function update(block_id, action)
  local before = describe(block_id)
  action()
  local after = describe(block_id)
  if after and after.state == "blocked" and not (before and before.state == "blocked") then
    if handlers.on_blocked then
      handlers.on_blocked(after)
    end
  end
end

function M.list()
  local list = {}
  for block_id in pairs(blocks) do
    list[#list + 1] = describe(block_id)
  end
  table.sort(list, function(one, other)
    if one.state ~= other.state then
      return URGENCY[one.state] < URGENCY[other.state]
    elseif one.session ~= other.session then
      return one.session < other.session
    end
    return one.block_id < other.block_id
  end)
  return list
end

function M.expect(session_id, block_id, app)
  block_for(session_id, block_id).expected_app = app
  changed()
end

-- Rex keeps a closed terminal for about a minute so that it can be undone.
function M.set_closed(block_id, closed)
  local block = blocks[block_id]
  if block and (block.closed or false) ~= closed then
    block.closed = closed
    changed()
  end
end

function M.title(block_id)
  return blocks[block_id] and blocks[block_id].title
end

function M.visit(block_id)
  local marked = false
  for _, record in pairs(blocks[block_id] and blocks[block_id].records or {}) do
    if not record.seen and (record.state == "done" or record.state == "error") then
      record.seen, marked = true, true
    end
  end
  if marked then
    changed()
  end
end

function M.reset()
  blocks, labels, synced = {}, {}, false
end

function M.setup(new_handlers)
  handlers = new_handlers
end

local function on_block_event(session_id, event)
  local name, payload = event.name, event.payload or {}
  if name == "title_changed" then
    block_for(session_id, event.block_id).title = payload.title ~= "" and payload.title or nil
  elseif name == "child_exited" then
    block_for(session_id, event.block_id).expected_app = nil
  elseif name == "program_status_changed" then
    local block = block_for(session_id, event.block_id)
    block.version = block.version + 1
    update(event.block_id, function()
      block.records[payload.id or ""] = payload.record
    end)
  elseif name == "program_status_removed" then
    local block = block_for(session_id, event.block_id)
    block.version = block.version + 1
    for _, id in ipairs(payload.ids or {}) do
      block.records[id] = nil
    end
  else
    return
  end
  changed()
end

function M.on_event(event)
  local payload = event.payload or {}
  if event.type == "session_created" then
    labels[payload.session.session_id] = payload.session.label
  elseif event.type == "session_destroyed" then
    labels[payload.session_id] = nil
    for block_id, block in pairs(blocks) do
      if block.session_id == payload.session_id then
        blocks[block_id] = nil
      end
    end
    changed()
  elseif event.type == "session_event" then
    local inner = payload.event
    if inner.type == "block_event" then
      on_block_event(payload.session_id, inner.payload)
    elseif inner.type == "session_label_changed" then
      labels[payload.session_id] = inner.payload.label
      changed()
    elseif inner.type == "block_closed" then
      blocks[inner.payload.block_id] = nil
      changed()
    end
  end
end

function M.sync(connection, on_error)
  local first = not synced
  local function call(method, payload, action)
    connection.call(method, payload, function(err, result)
      if not err then
        action(result)
      -- A terminal or session can close while we ask about it, and reconnecting syncs again.
      elseif
        not vim.list_contains({ "disconnected", "not_found", "session_not_found" }, err.code)
      then
        on_error(err.message)
      end
    end)
  end

  local function sync_status(session_id, block_id)
    local block = block_for(session_id, block_id)
    local version = block.version
    local target = { session_id = session_id, block_id = block_id, args = vim.empty_dict() }
    call(TERMINAL .. "program_status", target, function(result)
      if blocks[block_id] ~= block then
        return
      elseif block.version ~= version then
        return sync_status(session_id, block_id)
      end
      local records = {}
      for _, record in ipairs(result.records or {}) do
        local known = block.records[record.id or ""]
        record.seen = known and known.updated_at == record.updated_at and known.seen
        records[record.id or ""] = record
      end
      if first then
        block.records = records
      else
        update(block_id, function()
          block.records = records
        end)
      end
      changed()
    end)
  end

  call("session.attach_all", { event_scope = "all" }, function(result)
    synced, labels = true, {}
    for block_id in pairs(blocks) do
      blocks[block_id].stale = true
    end
    local waiting = #(result.sessions or {})
    local function finish()
      waiting = waiting - 1
      if waiting <= 0 then
        for block_id, block in pairs(blocks) do
          if block.stale then
            blocks[block_id] = nil
          end
        end
        changed()
      end
    end
    if waiting == 0 then
      finish()
    end
    for _, session in ipairs(result.sessions or {}) do
      labels[session.session_id] = session.label
      call("session.list_blocks", { session_id = session.session_id }, function(listed)
        for _, listed_block in ipairs(listed.blocks or {}) do
          if listed_block.creator_name == TERMINAL_CREATOR then
            local block_id = listed_block.block_id
            local block = block_for(session.session_id, block_id)
            block.stale = nil
            local target = {
              session_id = session.session_id,
              block_id = block_id,
              args = vim.empty_dict(),
            }
            call(TERMINAL .. "title", target, function(answer)
              block.title = answer.title ~= "" and answer.title or nil
              changed()
            end)
            sync_status(session.session_id, block_id)
          end
        end
        finish()
      end)
    end
  end)
end

return M
