local source_dir = vim.env.HOME .. "/.local/share/chezmoi"

return {
  {
    "folke/which-key.nvim",
    opts = { spec = { { "<leader>z", group = "chezmoi" } } },
  },
  {
    "alker0/chezmoi.vim",
    init = function()
      vim.g["chezmoi#use_tmp_buffer"] = 1
      vim.g["chezmoi#source_dir_path"] = source_dir
    end,
  },
  {
    url = "https://codeberg.org/countmancy/chezmoi-snacks.nvim",
    dependencies = { "folke/snacks.nvim" },
    cmd = {
      "ChezmoiDotfiles",
      "ChezmoiAdd",
      "ChezmoiReAdd",
      "ChezmoiForget",
      "ChezmoiUpdate",
    },
    keys = {
      { "<leader>sz", "<cmd>ChezmoiDotfiles<cr>", desc = "Chezmoi" },
      { "<leader>zz", "<cmd>ChezmoiDotfiles<cr>", desc = "Find chezmoi file" },
      { "<leader>zs", "<cmd>ChezmoiStatus<cr>", desc = "Status tree" },
      {
        "<leader>zg",
        function()
          Snacks.lazygit({ cwd = source_dir })
        end,
        desc = "Lazygit in chezmoi repo",
      },
      {
        "<leader>za",
        function()
          require("chezmoi_status").current("add")
        end,
        desc = "Add this file",
      },
      {
        "<leader>zr",
        function()
          require("chezmoi_status").current("re_add")
        end,
        desc = "Re-add this file",
      },
      {
        "<leader>zf",
        function()
          require("chezmoi_status").current("forget")
        end,
        desc = "Forget this file",
      },
      {
        "<leader>zm",
        function()
          require("chezmoi_status").current("merge")
        end,
        desc = "Merge this file",
      },
      {
        "<leader>zA",
        function()
          require("chezmoi_status").current("apply")
        end,
        desc = "Apply to this file",
      },
    },
    init = function()
      vim.api.nvim_create_user_command("ChezmoiStatus", function()
        require("chezmoi_status").open()
      end, {})
      vim.api.nvim_create_autocmd("BufWritePost", {
        group = vim.api.nvim_create_augroup("ChezmoiApplyOnSave", {}),
        pattern = source_dir .. "/*",
        callback = function(event)
          require("chezmoi_status").apply_on_save(source_dir, event.match)
        end,
      })
    end,
    config = function()
      require("chezmoi").setup()
    end,
  },
}
