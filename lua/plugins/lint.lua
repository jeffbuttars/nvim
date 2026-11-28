local function parse_errortype(output, bufnr)
  if output == "" then
    return {}
  end

  local buffer_path = vim.fs.normalize(vim.api.nvim_buf_get_name(bufnr))
  local diagnostics = {}
  local seen = {}

  for _, analyzers in pairs(vim.json.decode(output)) do
    -- A package that fails to compile yields { error = "..." }; gopls reports those.
    local findings = vim.islist(analyzers.errortype) and analyzers.errortype or {}
    for _, finding in ipairs(findings) do
      local path, line, column = finding.posn:match("^(.*):(%d+):(%d+)$")
      local key = finding.posn .. finding.message
      if not seen[key] and vim.fs.normalize(path) == buffer_path then
        seen[key] = true
        local end_line, end_column = (finding["end"] or finding.posn):match(":(%d+):(%d+)$")
        table.insert(diagnostics, {
          lnum = line - 1,
          col = column - 1,
          end_lnum = end_line - 1,
          end_col = end_column - 1,
          severity = vim.diagnostic.severity.WARN,
          source = "errortype",
          message = finding.message,
        })
      end
    end
  end

  return diagnostics
end

return {
  {
    "mfussenegger/nvim-lint",
    optional = true,
    opts = {
      linters_by_ft = {
        -- "*" runs on all filetypes, in addition to any filetype-specific linters.
        ["*"] = { "typos" },
        go = { "golangcilint", "errortype" },
      },
      linters = {
        errortype = function()
          local package_directory = vim.fn.expand("%:p:h")
          -- Diff and review buffers (fugitive://, octo://) have no directory to analyze.
          local is_on_disk = vim.fn.isdirectory(package_directory) == 1
          return {
            cmd = is_on_disk and "errortype" or "true",
            args = { "-recommended", "-json", "." },
            cwd = is_on_disk and package_directory or nil,
            stdin = false,
            append_fname = false,
            stream = "stdout",
            ignore_exitcode = true,
            parser = parse_errortype,
          }
        end,
      },
    },
  },
  -- {
  --   "mfussenegger/nvim-lint",
  --   event = { "BufWritePost", "BufReadPost", "InsertLeave" },
  --   config = function()
  --     require("lint").linters_by_ft = {
  --       go = { "golangcilint" }, -- Configure golangcilint for Go files
  --     }
  --   end,
  -- },
}
