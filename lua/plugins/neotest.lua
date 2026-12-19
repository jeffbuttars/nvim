return {
  "nvim-neotest/neotest",
  opts = {
    adapters = {
      ["neotest-golang"] = {
        dap_go_enabled = false,
      },
    },
  },
}
