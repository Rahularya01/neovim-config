-- Copilot ghost text (Cursor: github.copilot.enable). :Copilot setup signs in,
-- :Copilot status checks it, :Copilot panel lists alternatives.
-- Insert mode: <Tab> accept (completion.lua), <M-Right> accept word, <M-C-Right>
-- accept line, <M-]> / <M-[> next / previous, <M-\> suggest now, <C-]> dismiss.
local gh = require("config.pack").gh

-- Supply chain: run the Mason-pinned server (plugins/tools.lua). By default
-- copilot.vim downloads the latest 1.x with npx at startup.
vim.g.copilot_command = "copilot-language-server"
vim.g.copilot_no_tab_map = true
-- Cursor: copilot disabled for plaintext / markdown (gitcommit is off by default)
vim.g.copilot_filetypes = { text = false, markdown = false }
local root = vim.fs.root(vim.fn.getcwd(), ".git")
if root then
  vim.g.copilot_workspace_folders = { root } -- project context for suggestions
end

vim.pack.add({
  { src = gh("github/copilot.vim"), version = vim.version.range("1.*") },
  { src = gh("folke/sidekick.nvim"), version = vim.version.range("2.*") },
})

-- This module loads after startup, so copilot.vim missed VimEnter and the
-- initial buffer's FileType.
vim.fn["copilot#Init"]()
vim.fn["copilot#OnFileType"]()

-- Next edit suggestions, over copilot.vim's client: after an edit, Copilot shows
-- a diff of related changes elsewhere in the file. Normal-mode <Tab> jumps to it,
-- then applies it; <Esc> dismisses. Insert-mode <Tab> is in completion.lua.
require("sidekick").setup({
  copilot = { status = { enabled = false } }, -- copilot.vim handles status
})
vim.keymap.set("n", "<Tab>", function()
  if not require("sidekick").nes_jump_or_apply() then
    return "<Tab>"
  end
end, { expr = true, desc = "Next edit: jump / apply" })

Snacks.toggle({
  name = "Copilot",
  get = function()
    return vim.g.copilot_enabled ~= 0
  end,
  set = function(on)
    vim.cmd.Copilot(on and "enable" or "disable")
    require("sidekick.nes").enable(on)
  end,
}):map("<leader>ug")

-- tether.nvim: editor context for Claude Code, Gemini CLI, and Codex. Local
-- checkout, so edits in the repo are live on the next :restart.
local tether_dir = vim.fn.expand("~/Projects/Personal/tether.nvim")
vim.opt.rtp:prepend(tether_dir)
vim.cmd.runtime("plugin/tether.lua")

-- Claude Code in a right split (Cursor: <leader>a* → Claude sidebar) ------------
local function claude()
  Snacks.terminal.toggle("claude", { win = { position = "right", width = 0.4 } })
end
vim.keymap.set({ "n", "t", "i", "x" }, "<C-.>", claude, { desc = "Claude Code" })
vim.keymap.set("n", "<leader>ac", claude, { desc = "Claude Code" })
