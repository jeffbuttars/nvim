vim.api.nvim_create_user_command("Rex", function(command)
  local rex = require("rex_client")
  if command.args == "" then
    rex.pick()
  else
    rex.open(command.args)
  end
end, { nargs = "?", desc = "Open a Rex session" })

vim.api.nvim_create_user_command("RexHelp", function()
  require("rex_client.help").open()
end, { desc = "Show how to use Rex in Neovim" })

return {
  {
    "folke/which-key.nvim",
    opts = { spec = { { "<leader>r", group = "rex" } } },
  },
  {
    "folke/snacks.nvim",
    keys = {
      { "<leader>rr", "<cmd>Rex<cr>", desc = "Rex sessions" },
      {
        "<leader>ra",
        function()
          require("rex_client").toggle_agents()
        end,
        desc = "Show or hide agents",
      },
      {
        "<leader>rn",
        function()
          require("rex_client").next_blocked()
        end,
        desc = "Next blocked agent",
      },
      { "<leader>r?", "<cmd>RexHelp<cr>", desc = "Rex help" },
      {
        "<leader>rt",
        function()
          require("rex_client").new_tab()
        end,
        desc = "New Rex tab",
      },
      {
        "<leader>rv",
        function()
          require("rex_client").split_right()
        end,
        desc = "Split right",
      },
      {
        "<leader>rs",
        function()
          require("rex_client").split_below()
        end,
        desc = "Split below",
      },
      {
        "<leader>rz",
        function()
          require("rex_client").zoom()
        end,
        desc = "Zoom pane",
      },
      {
        "<leader>rx",
        function()
          require("rex_client").end_program()
        end,
        desc = "End program",
      },
      {
        "<leader>ru",
        function()
          require("rex_client").undo()
        end,
        desc = "Undo end program",
      },
    },
  },
}
