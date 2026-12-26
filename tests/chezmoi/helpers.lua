local M = {}

local variables = { "HOME", "XDG_CONFIG_HOME", "XDG_DATA_HOME", "XDG_STATE_HOME", "XDG_CACHE_HOME" }
local original_notify, original_confirm = vim.notify, vim.fn.confirm

function M.chezmoi(...)
  local result = vim.system({ "chezmoi", "--no-tty", ... }, { text = true }):wait()
  assert(result.code == 0, result.stderr)
  return vim.trim(result.stdout)
end

function M.write(path, text)
  vim.fn.mkdir(vim.fs.dirname(path), "p")
  vim.fn.writefile(vim.split(text, "\n"), path)
end

function M.read(path)
  return vim.uv.fs_stat(path) and table.concat(vim.fn.readfile(path), "\n") or nil
end

-- points chezmoi at an empty home folder, and records messages instead of showing them
function M.new_home()
  local home = { path = vim.uv.fs_realpath(vim.fn.tempname():match("^(.*)/")) .. "/home" }
  vim.fn.mkdir(home.path, "p")
  home.source = home.path .. "/.local/share/chezmoi"
  home.messages, home.answer, home.questions = {}, 1, 0

  local saved = {}
  for _, name in ipairs(variables) do
    saved[name] = vim.env[name]
    vim.env[name] = nil
  end
  vim.env.HOME = home.path
  assert(M.chezmoi("target-path") == home.path, "chezmoi is not using the temporary home")

  vim.notify = function(message)
    table.insert(home.messages, message)
  end
  vim.fn.confirm = function()
    home.questions = home.questions + 1
    return home.answer
  end

  function home.item(name)
    return { path = home.path .. "/" .. name, text = name }
  end

  function home.track(name, text)
    M.write(home.path .. "/" .. name, text)
    M.chezmoi("add", home.path .. "/" .. name)
  end

  function home.said(text)
    return table.concat(home.messages, "\n"):find(text, 1, true) ~= nil
  end

  function home.close()
    vim.notify, vim.fn.confirm = original_notify, original_confirm
    for _, name in ipairs(variables) do
      vim.env[name] = saved[name]
    end
    vim.fn.delete(home.path, "rf")
  end

  return home
end

return M
