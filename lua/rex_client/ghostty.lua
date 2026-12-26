local ffi = require("ffi")

local M = {}

local LIBRARY = "libghostty-vt.so.0"
local DATA_ACTIVE_SCREEN, SCREEN_ALTERNATE = 6, 1
local OPT_SCROLLBACK_MAX_BYTES, OPT_SCROLLBACK_MAX_LINES = 27, 28
local DECODER_OPT_RETAIN_CONTINUATION = 1
local FORMAT_VT = 1
-- libghostty trims whole pages, so it can keep several hundred lines fewer than asked.
local TRIM_MARGIN_LINES = 1000
local LEAVE_ALTERNATE_SCREEN = "\24\27[?1049l"

-- Copied from the ghostty 1.4.0 headers in ghostty-devel (ghostty/vt/*.h).
ffi.cdef([[
typedef struct {
  size_t size;
  bool cursor, style, hyperlink, protection, kitty_keyboard, charsets;
} RexGhosttyScreenExtra;
typedef struct {
  size_t size;
  bool palette, modes, scrolling_region, tabstops, pwd, keyboard;
  RexGhosttyScreenExtra screen;
} RexGhosttyTerminalExtra;
typedef struct {
  size_t size;
  int emit;
  bool unwrap, trim;
  RexGhosttyTerminalExtra extra;
  const void *selection;
} RexGhosttyFormatOptions;
int ghostty_terminal_new(const void *, void **, uint16_t cols, uint16_t rows);
void ghostty_terminal_free(void *);
void ghostty_terminal_vt_write(void *, const uint8_t *, size_t);
int ghostty_terminal_get(void *, int, void *);
int ghostty_terminal_set(void *, int, const void *);
int ghostty_terminal_continuation_alloc(void *, const void *, uint8_t **, size_t *);
int ghostty_snapshot_encode_alloc(void *, const void *, uint8_t **, size_t *);
int ghostty_snapshot_decoder_new_buf(const void *, void **, const uint8_t *, size_t);
int ghostty_snapshot_decoder_set(void *, int, const void *);
int ghostty_snapshot_decoder_decode(void *, void **);
void ghostty_snapshot_decoder_free(void *);
int ghostty_formatter_terminal_new(const void *, void **, void *, RexGhosttyFormatOptions);
int ghostty_formatter_format_alloc(void *, const void *, uint8_t **, size_t *);
void ghostty_formatter_free(void *);
void ghostty_free(const void *, uint8_t *, size_t);
]])

local loaded

local function library()
  loaded = loaded or ffi.load(LIBRARY)
  return loaded
end

local function expect_success(result, action)
  if result ~= 0 then
    error(("libghostty-vt could not %s (error %d)"):format(action, result), 0)
  end
end

local function allocated_string(action, allocate)
  local bytes, size = ffi.new("uint8_t *[1]"), ffi.new("size_t[1]")
  expect_success(allocate(bytes, size), action)
  if size[0] == 0 then
    return ""
  end
  local text = ffi.string(bytes[0], size[0])
  library().ghostty_free(nil, bytes[0], size[0])
  return text
end

local function with_handle(handle, free, action)
  local results = { pcall(action, handle) }
  free(handle)
  if not results[1] then
    error(results[2], 0)
  end
  return unpack(results, 2)
end

local function format(terminal, include_modes)
  local lib = library()
  local options = ffi.new("RexGhosttyFormatOptions")
  options.size = ffi.sizeof("RexGhosttyFormatOptions")
  options.emit = FORMAT_VT
  local extra = options.extra
  extra.size = ffi.sizeof("RexGhosttyTerminalExtra")
  extra.modes, extra.scrolling_region = include_modes, include_modes
  extra.tabstops, extra.keyboard = include_modes, include_modes
  local screen = extra.screen
  screen.size = ffi.sizeof("RexGhosttyScreenExtra")
  screen.cursor, screen.style, screen.hyperlink = true, true, true
  screen.kitty_keyboard, screen.charsets = true, true
  local formatter = ffi.new("void *[1]")
  expect_success(
    lib.ghostty_formatter_terminal_new(nil, formatter, terminal, options),
    "prepare the screen"
  )
  return with_handle(formatter[0], lib.ghostty_formatter_free, function(handle)
    return allocated_string("read the screen", function(bytes, size)
      return lib.ghostty_formatter_format_alloc(handle, nil, bytes, size)
    end)
  end)
end

local function decode(snapshot)
  local lib = library()
  local version = snapshot:byte(9) + snapshot:byte(10) * 256
  if version ~= 1 then
    error(("Rex sent snapshot version %d, but only version 1 is supported"):format(version), 0)
  end
  local decoder, terminal = ffi.new("void *[1]"), ffi.new("void *[1]")
  expect_success(
    lib.ghostty_snapshot_decoder_new_buf(nil, decoder, snapshot, #snapshot),
    "open Rex's snapshot"
  )
  return with_handle(decoder[0], lib.ghostty_snapshot_decoder_free, function(handle)
    local retain = ffi.new("bool[1]", true)
    expect_success(
      lib.ghostty_snapshot_decoder_set(handle, DECODER_OPT_RETAIN_CONTINUATION, retain),
      "configure the snapshot decoder"
    )
    expect_success(lib.ghostty_snapshot_decoder_decode(handle, terminal), "decode Rex's snapshot")
    return terminal[0]
  end)
end

function M.to_vt(snapshot, max_history_lines)
  local lib = library()
  return with_handle(decode(snapshot), lib.ghostty_terminal_free, function(terminal)
    local limit = ffi.new("size_t[1]", max_history_lines + TRIM_MARGIN_LINES)
    expect_success(
      lib.ghostty_terminal_set(terminal, OPT_SCROLLBACK_MAX_LINES, limit),
      "limit the history"
    )
    local continuation = allocated_string("read unfinished output", function(bytes, size)
      return lib.ghostty_terminal_continuation_alloc(terminal, nil, bytes, size)
    end)
    local screen = ffi.new("int[1]")
    expect_success(
      lib.ghostty_terminal_get(terminal, DATA_ACTIVE_SCREEN, screen),
      "find the active screen"
    )
    local text = format(terminal, true)
    if screen[0] == SCREEN_ALTERNATE then
      lib.ghostty_terminal_vt_write(terminal, LEAVE_ALTERNATE_SCREEN, #LEAVE_ALTERNATE_SCREEN)
      text = format(terminal, false) .. text
    end
    return text .. continuation
  end)
end

function M.encode(columns, rows, output)
  local lib = library()
  local terminal = ffi.new("void *[1]")
  expect_success(lib.ghostty_terminal_new(nil, terminal, columns, rows), "create a terminal")
  return with_handle(terminal[0], lib.ghostty_terminal_free, function(handle)
    for _, limit in ipairs({ OPT_SCROLLBACK_MAX_BYTES, OPT_SCROLLBACK_MAX_LINES }) do
      expect_success(lib.ghostty_terminal_set(handle, limit, nil), "keep all history")
    end
    lib.ghostty_terminal_vt_write(handle, output, #output)
    return allocated_string("save a snapshot", function(bytes, size)
      return lib.ghostty_snapshot_encode_alloc(handle, nil, bytes, size)
    end)
  end)
end

function M.check(name)
  local found = pcall(ffi.load, name or LIBRARY)
  if not found then
    return "libghostty-vt was not found. It comes with the ghostty package."
  end
  local ok, result = pcall(function()
    return M.to_vt(M.encode(20, 5, "ready"), 10)
  end)
  if not ok or not result:find("ready", 1, true) then
    return "this libghostty-vt version doesn't work with rex_client: " .. tostring(result)
  end
end

return M
