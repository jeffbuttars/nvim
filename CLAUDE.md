# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Repository Overview

This is a customized NeoVim configuration built on LazyVim. It uses lazy.nvim for plugin management and includes extensive customizations for Go development, LLM integration (sidekick.nvim + native LSP inline completion), aggressive auto-saving, and dynamic UI behavior.

## Code Architecture

### Core Structure

- **init.lua**: Bootstrap entry point - loads lazy.nvim and conditional neovide config
- **lua/config/**: Core configuration directory
  - `lazy.lua`: Plugin manager initialization and plugin imports from `lua/plugins/`
  - `options.lua`: Global NeoVim settings (Python host, updatetime, clipboard, diffopt, etc.)
  - `keymaps.lua`: Custom key mappings and deleted default LazyVim keymaps
  - `autocmds.lua`: Autocmd group `ButtarsCustomAutocmds` with auto-save and cursor behavior
- **lua/plugins/**: Individual plugin configuration files (one plugin per file)
- **after/ftplugin/**: Filetype-specific settings (`qf.lua` sizes the quickfix window,
  `htmldjango.lua` sets 2-space indent)
- **snippets/**: Custom snippet files for mini.snippets

### Key Architectural Patterns

1. **Plugin Organization**: Each plugin configuration is in its own file under `lua/plugins/`, not nested subdirectories. Plugin files return a table with plugin spec(s).

2. **Aggressive Auto-saving**: The `AutoSave()` function in `autocmds.lua` saves modified buffers on multiple events (CursorHold, BufLeave, FocusLost, WinLeave, VimLeave). Swapfiles are disabled in favor of this approach.

3. **Dynamic Cursor Behavior**: Autocmds toggle `cursorline`, `cursorcolumn`, and `relativenumber` (window-local) based on editing mode and window focus. In insert mode, cursorcolumn and relativenumber are disabled. Only normal file buffers (`buftype == ""`) are touched.

4. **Completion System**: Uses blink.cmp with custom keymap behavior:
   - Tab/Shift-Tab for navigation
   - Enter only accepts if item is explicitly selected (not pre-selected)
   - Custom handling for visual mode movement (Ctrl-j/k) that checks if blink is visible
   - LSP inline completion (native `vim.lsp.inline_completion`, LazyVim `copilot-native` extra):
     `<C-i>` accepts (needs a terminal that tells `<C-i>` from `<Tab>`), `<C-n>`/`<C-p>` cycle
     suggestions in buffers whose LSP client supports it

5. **Go Development**:
   - Uses ray-x/go.nvim plugin (configured in `lua/plugins/vim-go.lua`) with custom keymaps
     under `<leader>G`
   - Extensive Go-specific commands (GoAddTag, GoFillStruct, GoBuild, GoAddTest, etc.)
   - `golangcilint` and `errortype` run through nvim-lint on Go buffers (inline diagnostics for
     the buffer's package); `<leader>Ge` runs errortype on the whole module into the quickfix list

## Development Commands

### Formatting
```bash
# Format all Lua files using stylua (indent: 2 spaces, column width: 100)
stylua .
```

### Testing Changes
After modifying configuration files, restart NeoVim (`<leader>qR`) or reload the specific module.

Plenary busted specs live in `tests/` (currently `lua/just_recipes/`):
```bash
nvim --headless --noplugin -u tests/minimal_init.lua \
  -c "PlenaryBustedDirectory tests/ { minimal_init = 'tests/minimal_init.lua' }"
```

## Important Configuration Details

### Python Host
The config attempts to use `uv` to find the Python interpreter, falling back to `~/.venv/bin/python` if available.

### Clipboard
`clipboard = unnamedplus`. Over SSH (`SSH_TTY`) and inside herdr (`HERDR_ENV`) the `+`/`*`
registers use OSC 52 (herdr pastes from the unnamed register). `<leader>y`/`<leader>p` also
yank/paste via `+` explicitly.

### Formatters (conform.nvim)
- **Go**: LazyVim `lang.go` extra defaults (goimports, gofumpt); no override here
- **JavaScript/TypeScript/Svelte**: prettier, then trim_whitespace
- **YAML**: yamlfix env tuned in `conform.lua` (block style, 100 cols)

### Linters (nvim-lint)
- **All files**: `typos`, report-only. It was a conform formatter once; that rewrote identifiers
  file-locally and broke cross-file references, so keep it out of conform.
- **Go**: `golangcilint`, `errortype`
- Lint runs on LazyVim's events (BufWritePost, BufReadPost, InsertLeave), so autosave also
  triggers it.

### LSP Configuration
- Inlay hints are disabled by default
- Diagnostic virtual text is off; `tiny-inline-diagnostic.nvim` renders diagnostics instead

### Colorscheme and Highlights
- `lua/plugins/colors.lua` follows the system light/dark mode (DankMaterialShell if `dms` is
  present, else the XDG desktop portal) and switches between `vim.g.color_light` and
  `vim.g.color_dark` live.
- `:colorscheme` resets highlights, so custom `nvim_set_hl` overrides must run in a
  `ColorScheme` autocmd (see `options.lua`, `snippets.lua`, `autocmds.lua`), not at load time.

### Disabled LazyVim Keymaps
Many default LazyVim keymaps are explicitly deleted in `keymaps.lua` (buffer navigation, Alt-based movement, etc.). Check the `vim.keymap.del()` calls before adding LazyVim features that might conflict.

## Working with This Configuration

1. **Adding Plugins**: Create a new file in `lua/plugins/` that returns a plugin spec table
2. **Modifying Keymaps**: Add custom keymaps to `lua/config/keymaps.lua` - be aware of deleted defaults
3. **Filetype Settings**: Add filetype-specific behavior to `after/ftplugin/{filetype}.lua`
4. **Snippets**: Add snippets to `snippets/` directory (loaded by mini.snippets)
5. **Auto-commands**: Add to the `ButtarsCustomAutocmds` group in `autocmds.lua`

## Chezmoi

- `lua/plugins/chezmoi-snacks.lua`: file picker (`<leader>sz`) and apply-on-save for files in the
  chezmoi source folder. It replaces LazyVim's chezmoi extra, whose plugin has the same Lua module
  name (`chezmoi`), so do not enable both.
- `lua/chezmoi_status.lua`: `chezmoi status` data and the add, re-add, forget and apply actions.
- `lua/chezmoi_explorer.lua`: `:ChezmoiStatus` / `<leader>zs`, a tab with the status tree on the
  left and a CodeDiff diff (home file | chezmoi's copy) on the right. It uses CodeDiff internals
  (`codediff.ui.view`), so check it after updating CodeDiff.
- `<leader>z` group: `zz` find file, `zs` status, `za`/`zr`/`zf`/`zm`/`zA` add, re-add, forget,
  merge or apply the current file, `zg` lazygit in the chezmoi source repo.
- Tests: `nvim --headless --noplugin -u tests/minimal_init.lua -c "PlenaryBustedDirectory
  tests/chezmoi/ { minimal_init = 'tests/minimal_init.lua' }"`. They use a temporary home folder.

## Rex client

`lua/rex_client/` shows terminals from a Rex server inside Neovim. `:Rex` / `<leader>rr` picks a
session, and `:Rex NAME` opens or creates one. Quitting Neovim only detaches.

- `websocket.lua`, `control.lua`, `stream.lua`: the connection. The running server documents its
  protocol: `curl --unix-socket $XDG_RUNTIME_DIR/rex/server.sock http://localhost/llms.txt`.
- `ghostty.lua`: LuaJIT FFI to `libghostty-vt.so.0` (from the `ghostty` package), which decodes the
  snapshot Rex sends first. Its struct layouts are copied from the ghostty 1.4.0 headers, so check
  them after a ghostty update.
- `session.lua`: keeps a Rex session's windows and panes matched with Neovim's tabs and splits. Rex
  is the source of truth: keys only send a request, and the change shows up when Rex's new view
  arrives. `:q` hides a pane, and `<leader>rx` ends its program.
- `agents.lua`: the status each terminal reports (OSC 7501, which Claude Code sends by itself), from
  every session. `sidebar.lua` draws them (`<leader>ra`), and `<leader>rn` goes to the next blocked
  one. A done agent counts as idle once you visit it, which only this Neovim remembers.
- `prefix.lua`: herdr's keys after `Ctrl-b`, in Rex terminals only. They work while typing.
- `claude.lua`: replaces `toggle` and `send` in `sidekick.cli` once Rex is connected, so
  `<leader>ac` and the send keys use a Claude running in Rex. Check it after updating sidekick.
- `layout.lua`: compares, builds and measures split trees. It doesn't talk to Rex.
- `<leader>r` group: `rr` sessions, `rt` new tab, `rv`/`rs` split right or below, `rz` zoom, `rx`
  end the program, `ru` undo that (for about a minute).
- `help.lua`: `:RexHelp` / `<leader>r?`. Its key list comes from the real keymaps, but the rest is
  written by hand, so update it when behavior changes.
- `view.lua`: the terminal buffer. `vim.b.rex_state` is `live`, `reconnecting` or `exited`.
- Tests: `nvim --headless --noplugin -u tests/minimal_init.lua -c "PlenaryBustedDirectory
  tests/rex_client/ { minimal_init = 'tests/minimal_init.lua' }"`. The live tests start their own
  private Rex server.

## Claude Code Integration

Claude Code runs through `folke/sidekick.nvim` (`lua/plugins/llm.lua`; the `coder/claudecode.nvim`
spec there is commented out). Keymaps under `<leader>a`, plus LazyVim's sidekick extra defaults:
- `<leader>ac`: Toggle the Claude CLI (right split, focused)
- `<leader>aR`: Send `/pr-review-diff` to Claude
- `<leader>aS`: Send `/pr-sum-desc` to Claude
- `<leader>an`: Toggle Next Edit Suggestions (NES)
- `<leader>au`: Request an NES update

Inside herdr (`HERDR_ENV=1`), `herdr-sidekick-agents.nvim` is also loaded.
