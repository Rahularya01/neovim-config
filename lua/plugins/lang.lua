-- Language extras that aren't an LSP server.
local gh = require("config.pack").gh
vim.pack.add({ gh("saecki/crates.nvim") })

-- Cargo.toml: versions inline, completion / hover / code actions through an
-- in-process LSP (so blink.cmp, K and <leader>ca just work).
require("crates").setup({
  lsp = { enabled = true, actions = true, completion = true, hover = true },
})
vim.api.nvim_create_autocmd("BufRead", {
  group = vim.api.nvim_create_augroup("user_crates", { clear = true }),
  pattern = "Cargo.toml",
  callback = function(ev)
    local crates = require("crates")
    local function map(lhs, rhs, desc)
      vim.keymap.set("n", lhs, rhs, { buffer = ev.buf, desc = desc })
    end
    map("<leader>cU", crates.upgrade_all_crates, "Upgrade all crates")
    map("<leader>cF", crates.show_features_popup, "Crate features")
    map("<leader>cV", crates.show_versions_popup, "Crate versions")
  end,
})
