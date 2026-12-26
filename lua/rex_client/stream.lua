local ffi = require("ffi")
local string_buffer = require("string.buffer")
local websocket = require("rex_client.websocket")

local M = {}

local HELLO, RESUME, WELCOME, REJECT = "\1", "\2", 0x81, 0x82
local SNAPSHOT_MAGIC, SNAPSHOT_HEADER, RECORD_HEADER, FINISH_TAG = "GHOSTSNP", 10, 10, 6
local BLOCK_CLOSED, STREAM_ENDED = 4000, 1000
local FIRST_RETRY_MS, LAST_RETRY_MS = 50, 5000

function M.parser(nonce, handlers)
  local snapshot, scanned = string_buffer.new(), 0
  local prefix, terminator = "\27_rex1;" .. nonce .. ";", "\27\\"
  local held = ""
  local parser = {}

  local function snapshot_size()
    local bytes, available = snapshot:ref()
    if scanned == 0 then
      if available < SNAPSHOT_HEADER then
        return
      end
      if ffi.string(bytes, #SNAPSHOT_MAGIC) ~= SNAPSHOT_MAGIC then
        error("Rex's terminal stream didn't start with a snapshot", 0)
      end
      scanned = SNAPSHOT_HEADER
    end
    while available >= scanned + RECORD_HEADER do
      local record = bytes + scanned
      local tag = record[0] + record[1] * 256
      local size = record[2] + record[3] * 256 + record[4] * 65536 + record[5] * 16777216
      local record_end = scanned + RECORD_HEADER + size
      if available < record_end then
        return
      end
      scanned = record_end
      if tag == FINISH_TAG then
        return record_end
      end
    end
  end

  local function partial_prefix_start(text)
    for length = math.min(#prefix - 1, #text), 1, -1 do
      if text:sub(-length) == prefix:sub(1, length) then
        return #text - length + 1
      end
    end
  end

  local function feed_live(chunk)
    local text, position = held .. chunk, 1
    held = ""
    while true do
      local start, prefix_end = text:find(prefix, position, true)
      if not start then
        break
      end
      if start > position then
        handlers.on_output(text:sub(position, start - 1))
      end
      local stop, stop_end = text:find(terminator, prefix_end + 1, true)
      if not stop then
        held = text:sub(start)
        return
      end
      handlers.on_message(vim.json.decode(text:sub(prefix_end + 1, stop - 1), {
        luanil = { object = true, array = true },
      }))
      position = stop_end + 1
    end
    local rest = text:sub(position)
    local partial = partial_prefix_start(rest)
    if partial then
      held = rest:sub(partial)
      rest = rest:sub(1, partial - 1)
    end
    if rest ~= "" then
      handlers.on_output(rest)
    end
  end

  function parser.feed(chunk)
    if not snapshot then
      return feed_live(chunk)
    end
    snapshot:put(chunk)
    local size = snapshot_size()
    if size then
      local complete, rest = snapshot:get(size), snapshot:get()
      snapshot = nil
      handlers.on_snapshot(complete)
      if rest ~= "" then
        feed_live(rest)
      end
    end
  end

  return parser
end

local function u64(bytes)
  local value = ffi.new("uint64_t[1]")
  ffi.copy(value, bytes, 8)
  return (tostring(value[0]):gsub("ULL$", ""))
end

function M.open(path, handlers)
  local stream = { resumes = 0, reloads = 0 }
  local socket, token, parser, received, stopped, loaded
  local retry_ms = FIRST_RETRY_MS
  local start_fresh, resume

  local function retry(action)
    vim.defer_fn(function()
      if not stopped then
        action()
      end
    end, retry_ms)
    retry_ms = math.min(retry_ms * 2, LAST_RETRY_MS)
  end

  local function stop(reason)
    stopped = true
    handlers.on_end(reason)
  end

  local function on_welcome(bytes, resuming)
    token, retry_ms = bytes:sub(2, 17), FIRST_RETRY_MS
    if resuming then
      stream.resumes = stream.resumes + 1
    else
      if loaded then
        stream.reloads = stream.reloads + 1
      end
      loaded, received = true, 0
      parser = M.parser(u64(bytes:sub(25, 32)), handlers)
    end
    handlers.on_live()
  end

  local function connect(greeting, resuming)
    local welcomed, rejection
    socket = websocket.connect(path, "/api/data", "rex.data.terminal.v1", {
      on_open = function()
        socket.send_binary(greeting)
      end,
      on_message = function(bytes)
        if welcomed then
          received = received + #bytes
          return parser.feed(bytes)
        end
        if bytes:byte(1) == WELCOME then
          welcomed = true
          on_welcome(bytes, resuming)
        elseif bytes:byte(1) == REJECT then
          rejection = bytes:byte(2)
        end
      end,
      on_close = vim.schedule_wrap(function(code, reason)
        if stopped then
          return
        end
        if code == BLOCK_CLOSED or code == STREAM_ENDED then
          return stop()
        end
        handlers.on_lost()
        local can_resume = token and not rejection and (code == 1006 or reason:find("keepalive"))
        retry(can_resume and resume or start_fresh)
      end),
    })
  end

  function resume()
    if not token then
      return start_fresh()
    end
    local count = ffi.new("uint64_t[1]", received)
    connect(RESUME .. token .. ffi.string(count, 8), true)
  end

  function start_fresh()
    token = nil
    handlers.request_ticket(function(err, ticket)
      if stopped then
        return
      end
      if not err then
        local base64 = ticket:gsub("-", "+"):gsub("_", "/") .. "=="
        connect(HELLO .. vim.base64.decode(base64), false)
      elseif err.code == "disconnected" then
        retry(start_fresh)
      else
        stop(err.message)
      end
    end)
  end

  function stream.close()
    stopped = true
    if socket then
      socket.close()
    end
  end

  function stream.drop()
    socket.drop()
  end

  function stream.forget_token()
    token = ("\0"):rep(16)
  end

  start_fresh()
  return stream
end

return M
