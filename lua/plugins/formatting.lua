local gh = require("config.pack").gh
vim.pack.add({ gh("stevearc/conform.nvim") })

local web = { "prettierd", "prettier", stop_after_first = true }
-- Projects with a Biome config get Biome (from node_modules/.bin); others Prettier.
local function biome_or_web(buf)
  if vim.fs.root(buf, { "biome.json", "biome.jsonc" }) then
    return { "biome" }
  end
  return web
end

-- Does the project use Prettier: a config file, or prettier installed? Otherwise
-- saving would restyle code that was never formatted with it.
local function uses_prettier(buf)
  local dir = vim.fs.dirname(vim.api.nvim_buf_get_name(buf))
  return require("conform.formatters.prettierd").cwd(nil, { dirname = dir }) ~= nil
    or vim.fs.root(dir, function(name, path)
        return name == "node_modules" and vim.fn.executable(vim.fs.joinpath(path, name, ".bin/prettier")) == 1
      end)
      ~= nil
end

-- ESLint auto-fixes, run synchronously before the formatter so it has the last word.
local function eslint_fix(buf)
  local client = vim.lsp.get_clients({ bufnr = buf, name = "eslint" })[1]
  if not client then
    return
  end
  client:request_sync("workspace/executeCommand", {
    command = "eslint.applyAllFixes",
    arguments = { { uri = vim.uri_from_bufnr(buf), version = vim.lsp.util.buf_versions[buf] } },
  }, 1000, buf)
end

require("conform").setup({
  formatters = {
    -- Only run by <leader>cu (config/code_actions.lua), never on save.
    ruff_unused_imports = { inherit = "ruff_fix", append_args = { "--select=F401" } },
  },
  formatters_by_ft = {
    lua = { "stylua" },
    javascript = biome_or_web,
    javascriptreact = biome_or_web,
    typescript = biome_or_web,
    typescriptreact = biome_or_web,
    vue = web,
    svelte = web,
    astro = web,
    css = biome_or_web,
    scss = web,
    less = web,
    html = web,
    json = biome_or_web,
    jsonc = biome_or_web,
    json5 = web,
    yaml = web,
    markdown = web,
    graphql = web,
    python = { "ruff_organize_imports", "ruff_format" },
    go = { "goimports", "gofumpt" },
    rust = { lsp_format = "prefer" }, -- rust-analyzer (rustfmt)
    c = { "clang-format" },
    cpp = { "clang-format" },
    sh = { "shfmt" },
    bash = { "shfmt" },
    zsh = { "shfmt" },
    toml = { "taplo" },
    -- "prefer": servers like prismals/dockerls format these; trim only when none attached.
    ["_"] = { "trim_whitespace", lsp_format = "prefer" },
  },
  default_format_opts = { lsp_format = "fallback" },
  -- editor.formatOnSave = true
  format_on_save = function(buf)
    if vim.g.autoformat == false or vim.b[buf].autoformat == false then
      return
    end
    eslint_fix(buf)
    local formatters = require("conform").formatters_by_ft[vim.bo[buf].filetype]
    if type(formatters) == "function" then
      formatters = formatters(buf)
    end
    if formatters == web and not uses_prettier(buf) then
      return -- <leader>cf still formats on request
    end
    return { timeout_ms = 1500 }
  end,
})
vim.o.formatexpr = "v:lua.require'conform'.formatexpr()"

vim.keymap.set({ "n", "x" }, "<leader>cf", function()
  require("conform").format({ async = true })
end, { desc = "Format" })
Snacks.toggle({
  name = "Format on save",
  get = function()
    return vim.g.autoformat ~= false
  end,
  set = function(on)
    vim.g.autoformat = on
  end,
}):map("<leader>uf")
