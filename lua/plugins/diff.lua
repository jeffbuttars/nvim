local M = {}

function M.find_window_by_filetype(filetype)
  for i = 1, vim.fn.winnr("$") do
    local winid = vim.fn.win_getid(i)
    local bufnr = vim.api.nvim_win_get_buf(winid)
    if vim.bo[bufnr].filetype == filetype then
      return winid, bufnr
    end
  end
  return nil, nil
end

function M.focus_window(winid)
  if winid and vim.api.nvim_win_is_valid(winid) then
    vim.api.nvim_set_current_win(winid)
    return true
  end
  return false
end

function M.focus_explorer()
  local winid = M.find_window_by_filetype("codediff-explorer")
  return M.focus_window(winid)
end

-- AIDEV-NOTE: branch-vs-working diff has no built-in "create file missing in working tree".
-- Source side is a read-only codediff:// buffer; restore_entry only does unstaged/HEAD.
-- This writes the source-revision content of the explorer's selected file to disk.
function M.create_from_source()
  local lifecycle = require("codediff.ui.lifecycle")
  local git = require("codediff.core.git")
  local refresh = require("codediff.ui.refresh")

  local tabpage = vim.api.nvim_get_current_tabpage()
  local explorer = lifecycle.get_panel_name(tabpage) == "explorer"
    and lifecycle.get_panel_view(tabpage)
  if not explorer or not explorer.data.git_root then
    vim.notify("Not in a CodeDiff explorer", vim.log.levels.WARN)
    return
  end

  -- Only meaningful when the target side is the working tree (writable on disk).
  local data = explorer.data
  if data.target_revision and data.target_revision ~= "WORKING" then
    vim.notify(
      "Create-on-disk needs one side to be the working tree (use CodeDiff <branch>)",
      vim.log.levels.WARN
    )
    return
  end

  local source_rev = data.base_revision
  if not source_rev then
    vim.notify("No source revision in this session", vim.log.levels.WARN)
    return
  end

  local node = explorer.tree:get_node()
  if not node or not node.data or not node.data.path then
    vim.notify("No file selected in explorer", vim.log.levels.WARN)
    return
  end
  local rel = node.data.path
  local abs = data.git_root .. "/" .. rel

  if (vim.uv or vim.loop).fs_stat(abs) then
    vim.notify("File already exists: " .. rel, vim.log.levels.WARN)
    return
  end

  git.get_file_content(source_rev, data.git_root, rel, function(err, lines)
    vim.schedule(function()
      if err then
        vim.notify(err, vim.log.levels.ERROR)
        return
      end
      vim.fn.mkdir(vim.fn.fnamemodify(abs, ":h"), "p")
      if vim.fn.writefile(lines, abs) == -1 then
        vim.notify("Failed to write " .. rel, vim.log.levels.ERROR)
        return
      end
      vim.notify("Created " .. rel .. " from " .. source_rev:sub(1, 8), vim.log.levels.INFO)
      refresh.request(tabpage, { full = true })
    end)
  end)
end

-- AIDEV-NOTE: buffer-local map in codediff explorer; <leader>Dc creates the selected
-- missing file on disk from the source revision (see M.create_from_source).
vim.api.nvim_create_autocmd("FileType", {
  pattern = "codediff-explorer",
  callback = function(args)
    vim.keymap.set("n", "<leader>Dc", M.create_from_source, {
      buffer = args.buf,
      silent = true,
      desc = "CodeDiff create file from source",
    })
    vim.schedule(function()
      for _, winid in ipairs(vim.fn.win_findbuf(args.buf)) do
        vim.wo[winid].number = true
        vim.wo[winid].relativenumber = true
      end
    end)
  end,
})

return {
  {
    "esmuellert/codediff.nvim",
    dependencies = { "MunifTanjim/nui.nvim" },
    cmd = "CodeDiff",
    keys = {
      { "<leader>D", desc = "diff" },
      { "<leader>De", M.focus_explorer, mode = { "n" }, desc = "Diff Explorer focus" },
      { "<leader>DD", "<cmd>CodeDiff<cr>", mode = { "n" }, desc = "CodeDiff Explorer" },
      { "<leader>Dd", ":CodeDiff ", mode = { "n" }, desc = "Diff with ..." },
      { "<leader>Df", "<cmd>CodeDiff file HEAD<cr>", mode = { "n" }, desc = "Diff file to HEAD" },
      { "<leader>Dh", "<cmd>CodeDiff history<cr>", mode = { "n" }, desc = "History of Diffs" },
      {
        "<leader>Dm",
        "<cmd>CodeDiff main<cr>",
        mode = { "n" },
        desc = "CodeDiff Explorer to main",
      },
      {
        "<leader>DU",
        "<cmd>CodeDiff upstream/main<cr>",
        mode = { "n" },
        desc = "CodeDiff Explorer to upstream/main",
      },
      {
        "<leader>Db",
        function()
          require("snacks").picker.git_branches({
            -- AIDEV-NOTE: custom format strips commit/log suffix; shows current-marker + branch only.
            format = function(item)
              local marker = item.current and { " ", "SnacksPickerGitBranchCurrent" } or { "  " }
              if item.detached then
                return { marker, { "(detached HEAD)", "SnacksPickerGitDetached" } }
              end
              return { marker, { item.branch, "SnacksPickerGitBranch" } }
            end,
            -- AIDEV-NOTE: custom previewer; header + syntax-highlighted git log via Snacks renderer.
            preview = function(ctx)
              local item = ctx.item
              if not item then
                return
              end
              local ref = item.branch or "(detached HEAD)"
              local cwd = item.cwd or vim.uv.cwd()
              local function git(args)
                local out = vim.system({ "git", "-C", cwd, unpack(args) }):wait()
                return (out.stdout or ""):gsub("%s+$", "")
              end
              local full_ref = item.branch and git({ "rev-parse", "--symbolic-full-name", ref })
                or ""
              local upstream = item.branch
                  and git({ "for-each-ref", "--format=%(upstream:short)", "refs/heads/" .. ref })
                or ""

              local label_hl = "SnacksPickerDir"
              local branch_hl = item.current and "SnacksPickerGitBranchCurrent"
                or "SnacksPickerGitBranch"
              local lines = {
                { { "Branch:   ", label_hl }, { ref, branch_hl } },
                {
                  { "Ref:      ", label_hl },
                  { full_ref ~= "" and full_ref or "-", "SnacksPickerComment" },
                },
                {
                  { "Upstream: ", label_hl },
                  { upstream ~= "" and upstream or "-", "SnacksPickerGitBranch" },
                },
                {
                  { "Commit:   ", label_hl },
                  { item.commit or "-", "SnacksPickerGitCommit" },
                  { "  " },
                  { item.msg or "", "SnacksPickerGitMsg" },
                },
                { { string.rep("─", 60), "SnacksPickerComment" } },
                { { "" } },
              }

              local log = vim
                .system({
                  "git",
                  "-C",
                  cwd,
                  "--no-pager",
                  "log",
                  "--pretty=format:%h %s (%cr) <%an>",
                  "--abbrev-commit",
                  "--decorate",
                  "--color=never",
                  "-n",
                  "50",
                  item.commit,
                }, { text = true })
                :wait()

              for _, text in ipairs(vim.split(log.stdout or "", "\n", { plain = true })) do
                local commit, msg, date, author = text:match("^(%S+) (.*) %((.*)%) <(.*)>$")
                if commit then
                  lines[#lines + 1] = Snacks.picker.format.git_log({
                    idx = 1,
                    score = 0,
                    text = "",
                    commit = commit,
                    msg = msg,
                    date = date,
                    author = author,
                  }, ctx.picker)
                elseif text ~= "" then
                  lines[#lines + 1] = { { text } }
                end
              end

              local buf = ctx.preview:scratch()
              ctx.preview:set_title(ref)
              local ns = vim.api.nvim_create_namespace("snacks_branch_preview")
              Snacks.picker.highlight.render(buf, ns, lines)
              Snacks.util.wo(ctx.win, { breakindent = true, wrap = true, linebreak = true })
            end,
            confirm = function(picker, item)
              picker:close()
              if item and item.branch then
                vim.cmd("CodeDiff " .. item.branch)
              end
            end,
          })
        end,
        mode = { "n" },
        desc = "CodeDiff branch picker",
      },
      {
        "<leader>Dt",
        function()
          local picker = require("snacks").picker
          -- AIDEV-NOTE: explorer for tree nav (h/l/<BS>); <C-y> commits highlighted dir to callback.
          local function pick_dir(title, on_pick)
            picker.explorer({
              title = title,
              auto_close = false,
              actions = {
                pick_dir = function(self)
                  local dir = self:dir()
                  self:close()
                  if dir then
                    on_pick(dir)
                  end
                end,
              },
              win = { list = { keys = { ["<C-y>"] = "pick_dir" } } },
            })
          end

          pick_dir("From directory (<C-y> to select)", function(fromDir)
            pick_dir("To directory (<C-y> to select)", function(toDir)
              -- AIDEV-NOTE: relocate next qf to a left panel; once=true so it
              -- self-cleans after DiffTool's qf opens (sync or async).
              vim.api.nvim_create_autocmd("FileType", {
                pattern = "qf",
                once = true,
                callback = function()
                  vim.cmd("wincmd H")
                  -- AIDEV-NOTE: winfixwidth locks qf so `wincmd =` only
                  -- equalizes the diff panes, leaving qf at 70 cols.
                  local qf_win = vim.api.nvim_get_current_win()
                  vim.api.nvim_win_set_width(qf_win, 70)
                  vim.wo[qf_win].winfixwidth = true
                  vim.cmd("wincmd =")
                end,
              })

              -- AIDEV-NOTE: call the Lua API (not :DiffTool) so we can pass `ignore`; the command
              -- doesn't forward opts. diffr engine maps these to `diff -x GLOB` (basename globs,
              -- NOT regex). Respects the difftool.lua vendored/bundled toggle.
              require("difftool").open(fromDir, toDir, {
                ignore = {
                  ".git",
                  "node_modules",
                  ".venv",
                  "__pycache__",
                  ".ruff_cache",
                  ".mypy_cache",
                  ".pytest_cache",
                  "dist",
                  "build",
                  "*~",
                  "*.log",
                },
              })
            end)
          end)
        end,
        mode = { "n" },
        desc = "DiffTool diff dirs",
      },
    },

    opts = {
      explorer = {
        view_mode = "tree",
        width = 60,
      },
    },
  },
}
