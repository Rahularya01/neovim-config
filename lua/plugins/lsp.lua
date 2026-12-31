local gh = require("config.pack").gh
local actions = require("config.code_actions")
local M = {}
vim.pack.add({
  gh("neovim/nvim-lspconfig"), -- server defaults in lsp/*.lua, consumed by vim.lsp.enable()
  gh("mason-org/mason.nvim"),
  gh("b0o/SchemaStore.nvim"),
  gh("folke/lazydev.nvim"),
})

-- Supply chain: the registry is pinned to a fixed release, so package download
-- URLs/versions can't change underneath us. Tool versions are pinned in
-- plugins/tools.lua. Bump both deliberately (see README.md → Updating).
require("mason").setup({
  registries = { "github:mason-org/mason-registry@2026-09-26-watery-cerium" },
  ui = { border = "rounded" },
})
require("lazydev").setup({
  library = { { path = "${3rd}/luv/library", words = { "vim%.uv" } }, { path = "snacks.nvim", words = { "Snacks" } } },
})

-- Server overrides (merged on top of nvim-lspconfig's defaults) ----------------
-- Completion capabilities for "*" are registered by blink.cmp's plugin/ file.
vim.lsp.config("lua_ls", {
  settings = {
    Lua = {
      workspace = { checkThirdParty = false },
      completion = { callSnippet = "Replace" },
      hint = { enable = true },
    },
  },
})

local ts_settings = {
  preferGoToSourceDefinition = true,
  updateImportsOnFileMove = { enabled = "always" },
  -- Suggest imports from every package in package.json, not only ones already used.
  preferences = { includePackageJsonAutoImports = "auto" },
  -- Accepting a function inserts its name only, not `useState(initialState)`.
  suggest = { completeFunctionCalls = false, autoImports = true },
  inlayHints = {
    parameterNames = { enabled = "literals" },
    variableTypes = { enabled = false },
    functionLikeReturnTypes = { enabled = true },
  },
}
vim.lsp.config("vtsls", {
  handlers = { ["textDocument/publishDiagnostics"] = actions.on_ts_diagnostics },
  -- VSCode telemetry hook sent with every organize imports; nothing to do.
  commands = { ["_typescript.didOrganizeImports"] = function() end },
  settings = {
    vtsls = {
      enableMoveToFileCodeAction = true,
      autoUseWorkspaceTsdk = true,
      experimental = { completion = { enableServerSideFuzzyMatch = true } },
    },
    -- Big monorepos run tsserver out of memory at the 3 GB default.
    typescript = vim.tbl_extend("force", ts_settings, { tsserver = { maxTsServerMemory = 8192 } }),
    javascript = ts_settings,
  },
})

vim.lsp.config("tailwindcss", {
  settings = {
    tailwindCSS = {
      experimental = {
        classRegex = {
          { "cva\\(([^)]*)\\)", "[\"'`]([^\"'`]*).*?[\"'`]" },
          { "cx\\(([^)]*)\\)", "(?:'|\"|`)([^']*)(?:'|\"|`)" },
        },
      },
    },
  },
})

-- SchemaStore's catalog is large: load it only when the server starts.
vim.lsp.config("jsonls", {
  settings = { json = { validate = { enable = true } } },
  before_init = function(_, config)
    config.settings.json.schemas = require("schemastore").json.schemas()
  end,
})
vim.lsp.config("yamlls", {
  settings = { yaml = { schemaStore = { enable = false, url = "" }, keyOrdering = false } },
  before_init = function(_, config)
    config.settings.yaml.schemas = require("schemastore").yaml.schemas()
  end,
})

vim.lsp.config("rust_analyzer", {
  settings = {
    ["rust-analyzer"] = {
      check = { command = "clippy" }, -- rust-analyzer.check.command = clippy
      checkOnSave = true,
      diagnostics = { enable = true },
      -- Not allFeatures: it breaks crates with mutually exclusive features and
      -- makes clippy slower. Set per project in rust-analyzer.toml if needed.
      cargo = { buildScripts = { enable = true } },
      procMacro = { enable = true },
      inlayHints = {
        closureReturnTypeHints = { enable = "with_block" },
        lifetimeElisionHints = { enable = "skip_trivial" },
      },
      lens = { enable = true, debug = { enable = false }, references = { method = { enable = true } } },
    },
  },
  -- rust-analyzer's lenses call client-side commands. Registered in on_init
  -- because nvim-lspconfig's before_init installs a runSingle that blocks the
  -- editor until cargo exits.
  on_init = function()
    -- ▶ Run / Run test → cargo in a terminal that stays open.
    vim.lsp.commands["rust-analyzer.runSingle"] = function(command)
      local r = command.arguments[1].args
      local cmd = { r.overrideCargo ~= vim.NIL and r.overrideCargo or "cargo" }
      vim.list_extend(cmd, r.cargoArgs or {})
      if r.executableArgs and #r.executableArgs > 0 then
        table.insert(cmd, "--")
        vim.list_extend(cmd, r.executableArgs)
      end
      Snacks.terminal.open(cmd, { cwd = r.cwd or r.workspaceRoot, env = r.environment, auto_close = false })
    end
    -- "N references / implementations" → quickfix.
    vim.lsp.commands["rust-analyzer.showReferences"] = function(command, ctx)
      local client = assert(vim.lsp.get_client_by_id(ctx.client_id))
      local items = vim.lsp.util.locations_to_items(command.arguments[3] or {}, client.offset_encoding)
      if #items == 0 then
        return vim.notify("No references")
      end
      vim.fn.setqflist({}, " ", { title = "References", items = items })
      vim.cmd("botright copen")
    end
  end,
})

vim.lsp.config("gopls", {
  settings = {
    gopls = {
      gofumpt = true,
      usePlaceholders = false, -- don't fill in argument names on accept
      completeUnimported = true,
      staticcheck = true,
      semanticTokens = true,
      directoryFilters = { "-.git", "-node_modules", "-.vscode", "-.idea" },
      analyses = { unusedparams = true, unusedwrite = true, nilness = true, shadow = true, useany = true },
      -- gopls sends no inlay hints unless each kind is turned on.
      hints = {
        assignVariableTypes = true,
        compositeLiteralFields = true,
        compositeLiteralTypes = true,
        constantValues = true,
        functionTypeParameters = true,
        parameterNames = true,
        rangeVariableTypes = true,
      },
      codelenses = { generate = true, test = true, tidy = true, upgrade_dependency = true, vendor = true },
    },
  },
})

vim.lsp.config("basedpyright", {
  settings = {
    basedpyright = {
      disableOrganizeImports = true, -- ruff does it
      analysis = { typeCheckingMode = "standard" },
    },
  },
})
-- Undefined names: basedpyright already reports them. Added to the project's own ignores.
vim.lsp.config("ruff", {
  init_options = { settings = { lint = { ignore = { "F821" } } } },
})

vim.lsp.config("clangd", {
  -- Needs compile_commands.json: CMake -DCMAKE_EXPORT_COMPILE_COMMANDS=ON, or
  -- `bear -- make` for Makefile projects.
  cmd = {
    "clangd",
    "--background-index",
    "--clang-tidy",
    "--header-insertion=iwyu",
    "--completion-style=detailed",
    "--function-arg-placeholders=0",
    "--fallback-style=llvm",
    "--pch-storage=memory",
  },
  init_options = { usePlaceholders = false, completeUnimported = true, clangdFileStatus = true },
})

-- Enable servers ---------------------------------------------------------------
-- Only servers whose binary exists are enabled; plugins/tools.lua re-runs this
-- after Mason finishes installing, so new servers attach without a restart.
M.servers = {
  "lua_ls",
  "vtsls",
  "eslint",
  "tailwindcss",
  "cssls",
  "html",
  "emmet_language_server",
  "jsonls",
  "yamlls",
  "basedpyright",
  "ruff",
  "gopls",
  "rust_analyzer",
  "clangd",
  "neocmake",
  "bashls",
  "dockerls",
  "docker_compose_language_service",
  "marksman",
  "taplo",
  "prismals",
}

function M.enable_installed()
  for _, name in ipairs(M.servers) do
    local cmd = (vim.lsp.config[name] or {}).cmd
    if type(cmd) == "function" or (type(cmd) == "table" and vim.fn.executable(cmd[1]) == 1) then
      vim.lsp.enable(name)
    end
  end
end
M.enable_installed()

-- Keymaps on attach (Cursor: gd, gD, gi, gr, <leader>rn, <leader>ca, <leader>oi)
vim.api.nvim_create_autocmd("LspAttach", {
  group = vim.api.nvim_create_augroup("user_lsp_attach", { clear = true }),
  callback = function(ev)
    local client = vim.lsp.get_client_by_id(ev.data.client_id)
    local function map(mode, lhs, rhs, desc, extra)
      vim.keymap.set(mode, lhs, rhs, vim.tbl_extend("force", { buffer = ev.buf, desc = desc }, extra or {}))
    end

    map("n", "gd", function()
      Snacks.picker.lsp_definitions()
    end, "Goto definition")
    map("n", "gD", function()
      Snacks.picker.lsp_declarations()
    end, "Goto declaration")
    map("n", "gi", function()
      Snacks.picker.lsp_implementations()
    end, "Goto implementation")
    map("n", "gy", function()
      Snacks.picker.lsp_type_definitions()
    end, "Goto type definition")
    map("n", "gr", function()
      Snacks.picker.lsp_references()
    end, "References", { nowait = true })
    map("n", "<leader>rn", vim.lsp.buf.rename, "Rename symbol")
    map({ "n", "x" }, "<leader>ca", actions.menu, "Code action")
    map("n", "<leader>cA", actions.source_menu, "Source action (whole file)")
    map("n", "<leader>cu", actions.remove_unused_imports, "Remove unused imports")
    map("n", "<leader>oi", actions.organize_imports, "Organize imports")
    map("n", "<leader>of", actions.fix_all, "Fix all")
    map("n", "<leader>li", "<cmd>checkhealth vim.lsp<cr>", "LSP info")
    map("n", "<leader>lr", "<cmd>lsp restart<cr>", "Restart LSP")

    if client and client.name == "vtsls" then
      map("n", "<leader>cM", actions.add_missing_imports, "Add missing imports")
      map("n", "<leader>cR", function()
        client:exec_cmd({ command = "typescript.selectTypeScriptVersion", title = "Select TS version" })
      end, "Select TS version")
    end
    if client and client.name == "ruff" then
      client.server_capabilities.hoverProvider = false -- leave hover to basedpyright
    end
    if client and client.name == "clangd" then
      map("n", "<leader>ch", "<cmd>LspClangdSwitchSourceHeader<cr>", "Switch source / header")
      map("n", "<leader>cs", "<cmd>LspClangdShowSymbolInfo<cr>", "Symbol info")
      -- LSP folding understands #if / #ifdef blocks; treesitter's doesn't.
      if client:supports_method("textDocument/foldingRange") then
        vim.wo[vim.api.nvim_get_current_win()][0].foldexpr = "v:lua.vim.lsp.foldexpr()"
      end
    end
  end,
})

-- Code lenses: run test / go mod tidy (gopls), run / references (rust-analyzer).
-- Built-in grx also runs one, but the buffer-local `gr` above shadows it.
vim.lsp.codelens.enable(true)
vim.keymap.set("n", "<leader>cl", vim.lsp.codelens.run, { desc = "Run code lens" })
Snacks.toggle({
  name = "Code lens",
  get = function()
    return vim.lsp.codelens.is_enabled()
  end,
  set = function(on)
    vim.lsp.codelens.enable(on)
  end,
}):map("<leader>uv")

return M
