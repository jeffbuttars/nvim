local M = {}

local function run(args)
  local cmd = vim.list_extend({ "chezmoi", "--no-tty" }, args)
  return vim.system(cmd, { text = true }):wait()
end

local function report_failure(command, result)
  -- when chezmoi cannot prompt, the reason is on stdout and stderr only says "EOF"
  local reason = vim.trim(result.stdout .. "\n" .. result.stderr)
  vim.notify("chezmoi " .. command .. " failed: " .. reason, vim.log.levels.ERROR)
end

local function query(args)
  local result = run(args)
  if result.code ~= 0 then
    report_failure(args[1], result)
    return nil
  end
  if result.stderr ~= "" then
    vim.notify_once(vim.trim(result.stderr), vim.log.levels.WARN)
  end
  return result.stdout
end

local function act(args, text)
  local result = run(args)
  if result.code ~= 0 then
    report_failure(args[1], result)
  elseif result.stderr ~= "" then
    local warning = vim.trim(result.stderr)
    vim.notify("chezmoi " .. args[1] .. " " .. text .. ": " .. warning, vim.log.levels.WARN)
  else
    vim.notify("chezmoi " .. args[1] .. ": " .. text)
  end
end

function M.source_path(path)
  local out = query({ "source-path", path })
  return out and vim.trim(out)
end

-- like source_path, but having no chezmoi copy is an expected answer
function M.find_source(path)
  local result = run({ "source-path", path })
  return result.code == 0 and vim.trim(result.stdout) or nil
end

-- returns nil when chezmoi fails, so a failure is not mistaken for a clean status
function M.items()
  local root = query({ "target-path" })
  local out = root and query({ "status", "--path-style", "absolute", "--exclude", "scripts" })
  local folders_out = out and query({ "status", "--path-style", "absolute", "--include", "dirs" })
  if not folders_out then
    return nil
  end
  local folders = {}
  for _, line in ipairs(vim.split(folders_out, "\n", { trimempty = true })) do
    folders[line:sub(4)] = true
  end
  root = vim.trim(root)

  local entries = {}
  for _, line in ipairs(vim.split(out, "\n", { trimempty = true })) do
    local path = line:sub(4)
    local parts = vim.split(path:sub(#root + 2), "/", { plain = true })
    local status = line:sub(1, 2)
    -- a folder chezmoi wants to remove is not listed under --include dirs
    local folder = folders[path] or (status:sub(2) == "D" and vim.fn.isdirectory(path) == 1)
    table.insert(entries, { status = status, folder = folder, parts = parts })
  end
  table.sort(entries, function(a, b)
    return table.concat(a.parts, "\1") < table.concat(b.parts, "\1")
  end)

  local items, nodes, last_child = {}, {}, {}
  for _, entry in ipairs(entries) do
    local parent, relative = nil, ""
    for depth, name in ipairs(entry.parts) do
      relative = depth == 1 and name or (relative .. "/" .. name)
      local node = nodes[relative]
      if not node then
        node = { text = relative, name = name, path = root .. "/" .. relative, parent = parent }
        nodes[relative] = node
        table.insert(items, node)
        if parent then
          if last_child[parent] then
            last_child[parent].last = false
          end
          node.last = true
          last_child[parent] = node
        end
      end
      parent = node
    end
    parent.status = entry.status
    parent.folder = entry.folder
  end

  local top_level = vim.tbl_filter(function(node)
    return not node.parent
  end, items)
  local tree_root = { text = "", name = vim.fn.fnamemodify(root, ":~"), path = root }
  for index, node in ipairs(top_level) do
    node.parent = tree_root
    node.last = index == #top_level
  end
  if #items > 0 then
    table.insert(items, 1, tree_root)
  end
  return items
end

local function confirmed(message)
  return vim.fn.confirm(message, "&Yes\n&No", 2) == 1
end

-- what chezmoi remembers writing to a home file, or nil if it never wrote it
local function last_written(path)
  local out = query({ "state", "get", "--bucket=entryState", "--key=" .. path })
  return out and out ~= "" and vim.json.decode(out) or nil
end

local function source_has_edits(path)
  local written = last_written(path)
  local copy = vim.system({ "chezmoi", "--no-tty", "cat", path }):wait()
  return not written or copy.code ~= 0 or vim.fn.sha256(copy.stdout) ~= written.contentsSHA256
end

local function copy_to_source(command, item)
  if not vim.uv.fs_lstat(item.path) then
    vim.notify(item.text .. " is deleted, so there is nothing to " .. command, vim.log.levels.WARN)
    return
  end
  if vim.fn.isdirectory(item.path) == 1 then
    local message = "Pick a file: " .. command .. " on a folder takes everything in it"
    vim.notify(message, vim.log.levels.WARN)
    return
  end

  local source = M.find_source(item.path)
  local name = source and vim.fs.basename(source) or ""
  local refusal
  if name:find("^create_") or name:find("^modify_") then
    refusal = "chezmoi's copy is a special " .. name:match("^%a+") .. "_ file, edit it by hand"
  elseif command == "re-add" and not source then
    refusal = "it is not in chezmoi yet, use add"
  elseif command == "re-add" and name:find("%.tmpl$") then
    refusal = "chezmoi does not re-add templates, use merge"
  elseif command == "re-add" and name:find("^symlink_") then
    refusal = "chezmoi does not re-add links, use add"
  elseif command == "re-add" and name:find("^remove_") then
    refusal = "chezmoi is set to delete it, use add to keep it"
  end
  if refusal then
    vim.notify(item.text .. ": " .. refusal, vim.log.levels.WARN)
    return
  end
  local question = "chezmoi's copy of " .. item.text .. " may have its own edits. Replace it?"
  if source and not item.confirmed and source_has_edits(item.path) and not confirmed(question) then
    return
  end
  act({ command, item.path }, item.text)
end

-- autosave would recreate a forgotten copy from a buffer that is still open
local function retire_buffers(source)
  if vim.uv.fs_lstat(source) then
    return
  end
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    local name = vim.api.nvim_buf_get_name(buf)
    if name == source or vim.startswith(name, source .. "/") then
      if #vim.fn.win_findbuf(buf) == 0 then
        vim.api.nvim_buf_delete(buf, { force = true })
      else
        vim.bo[buf].modifiable = false
        vim.bo[buf].bufhidden = "wipe"
      end
    end
  end
end

M.operations = {
  add = function(item)
    copy_to_source("add", item)
  end,
  re_add = function(item)
    copy_to_source("re-add", item)
  end,
  forget = function(item)
    local source = M.source_path(item.path)
    if not source then
      return
    end
    local scope = vim.fn.isdirectory(source) == 1 and " and everything in it" or ""
    if confirmed("Stop tracking " .. item.text .. scope .. "? chezmoi's copy is deleted.") then
      act({ "forget", "--force", item.path }, item.text)
      retire_buffers(source)
    end
  end,
  apply = function(item)
    local status = query({ "status", "--recursive=false", item.path })
    if not status then
      return
    end
    if status == "" then
      vim.notify(item.text .. " already matches chezmoi's copy")
      return
    end
    local effect = ({
      A = "Create " .. item.text .. " from chezmoi's copy?",
      D = "DELETE " .. item.text .. " from your home folder?",
    })[status:sub(2, 2)] or ("Overwrite " .. item.text .. " with chezmoi's copy?")
    if confirmed(effect) then
      act({ "apply", "--force", "--recursive=false", "--parent-dirs", item.path }, item.text)
    end
  end,
}

local saving = false

local function buffer_for(path)
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_get_name(buf) == path then
      return buf
    end
  end
end

function M.save_without_applying(paths)
  saving = true
  local ok, message = pcall(function()
    for _, path in ipairs(paths) do
      local buf = buffer_for(path)
      if buf and vim.bo[buf].modified then
        vim.api.nvim_buf_call(buf, function()
          vim.cmd.write()
        end)
      end
    end
  end)
  saving = false
  if not ok then
    vim.notify(message, vim.log.levels.ERROR)
  end
  return ok
end

function M.apply_on_save(source_dir, path)
  if saving then
    return
  end
  local relative = path:sub(#source_dir + 2)
  local is_script = vim.fs.basename(path):find("^run_") ~= nil
  if is_script or ("/" .. relative):find("/.chezmoi", 1, true) then
    vim.notify("Saved, not applied: " .. relative)
    return
  end
  -- chezmoi ignores dot-named files in its source folder, such as .git and .gitignore
  if ("/" .. relative):find("/.", 1, true) then
    return
  end
  local explorer = package.loaded.chezmoi_explorer
  if explorer and explorer.guarded[path] then
    if not explorer.is_current() then
      vim.notify("Saved, not applied: " .. relative .. " is open in the chezmoi status tab")
    end
    return
  end
  local target = query({ "target-path", path })
  if not target then
    return
  end
  target = vim.trim(target)
  -- chezmoi asks before overwriting a changed file only if it wrote that file before
  if
    vim.uv.fs_lstat(target)
    and not last_written(target)
    and run({ "status", "--recursive=false", target }).stdout ~= ""
  then
    local text = vim.fn.fnamemodify(target, ":~")
    local message = "Saved, not applied: chezmoi has never written %s. <leader>zA overwrites it"
    vim.notify(message:format(text), vim.log.levels.WARN)
    return
  end
  local result = run({ "apply", "--source-path", path })
  if result.code ~= 0 then
    report_failure("apply", result)
  elseif result.stderr ~= "" then
    vim.notify_once(vim.trim(result.stderr), vim.log.levels.WARN)
  end
end

-- runs an action on the file in the current buffer, whether it is the home file or chezmoi's copy
function M.current(action)
  local explorer = package.loaded.chezmoi_explorer
  if explorer and explorer.in_tree() then
    explorer.run(action)
    return
  end
  local path = vim.api.nvim_buf_get_name(0)
  if path == "" or vim.bo.buftype ~= "" then
    vim.notify("This buffer is not a file", vim.log.levels.WARN)
    return
  end
  local source_root = query({ "source-path" })
  if not source_root then
    return
  end
  local buffer_path = path
  local in_source = vim.startswith(path, vim.trim(source_root) .. "/")
  if in_source then
    local target = query({ "target-path", path })
    if not target then
      return
    end
    path = vim.trim(target)
  end
  if action ~= "add" and not M.source_path(path) then
    return
  end
  if not M.save_without_applying({ buffer_path, path, M.find_source(path) }) then
    return
  end

  local item = { path = path, text = vim.fn.fnamemodify(path, ":~") }
  if action == "merge" then
    require("chezmoi_explorer").open(path)
    return
  end
  local overwrites_buffer = in_source and (action == "add" or action == "re_add")
  if overwrites_buffer and not confirmed("Replace this chezmoi copy with your home file?") then
    return
  end
  item.confirmed = overwrites_buffer
  M.operations[action](item)
  vim.cmd.checktime()
  if explorer and explorer.is_current() then
    explorer.refresh(path)
  end
end

function M.open()
  require("chezmoi_explorer").open()
end

return M
