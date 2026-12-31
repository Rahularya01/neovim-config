-- Code actions: a clean <leader>ca menu, and source actions (organize imports,
-- fix all, …) that apply directly on every server that offers them.
local M = {}

local METHOD = "textDocument/codeAction"

local function is_kind(action, kind)
  return action.kind ~= nil and (action.kind == kind or vim.startswith(action.kind, kind .. "."))
end

-- In ESLint projects, TypeScript's "unused" diagnostics duplicate ESLint's
-- no-unused-vars, so they aren't shown. They're kept here because tsserver only
-- offers its fixes (which also cover variables and functions) when sent them.
local ts_unused_codes = { [6133] = true, [6192] = true, [6196] = true, [6198] = true, [6199] = true }
local ts_unused = {} ---@type table<integer, lsp.Diagnostic[]>

-- textDocument/publishDiagnostics handler for vtsls.
function M.on_ts_diagnostics(err, params, ctx)
  local buf = vim.uri_to_bufnr(params.uri)
  ts_unused[buf] = nil
  if #vim.lsp.get_clients({ bufnr = buf, name = "eslint" }) > 0 then
    local shown, unused = {}, {}
    for _, d in ipairs(params.diagnostics) do
      table.insert(ts_unused_codes[d.code] and unused or shown, d)
    end
    ts_unused[buf] = unused
    params.diagnostics = shown
  end
  vim.lsp.diagnostic.on_publish_diagnostics(err, params, ctx)
end

vim.api.nvim_create_autocmd("BufWipeout", {
  group = vim.api.nvim_create_augroup("user_ts_unused", { clear = true }),
  callback = function(ev)
    ts_unused[ev.buf] = nil
  end,
})

-- LSP diagnostics under the cursor plus the unshown TypeScript ones, or nil if
-- there are none of the latter (Neovim then collects diagnostics itself).
local function ts_context()
  local buf = vim.api.nvim_get_current_buf()
  local pos = vim.lsp.util.make_position_params(0, "utf-16").position
  local function at_cursor(d)
    local s, e = d.range.start, d.range["end"]
    local after_start = pos.line > s.line or (pos.line == s.line and pos.character >= s.character)
    local before_end = pos.line < e.line or (pos.line == e.line and pos.character <= e.character)
    return after_start and before_end
  end
  local found = vim.tbl_filter(at_cursor, ts_unused[buf] or {})
  if #found == 0 then
    return nil
  end
  for _, d in ipairs(vim.diagnostic.get(buf)) do
    local lsp = d.user_data and d.user_data.lsp
    if lsp and at_cursor(lsp) then
      table.insert(found, lsp)
    end
  end
  return { diagnostics = found }
end

-- Actions for the cursor / selection. Hidden: refactors the server marks as not
-- applicable here (vtsls sends ~15 per line), whole-file source actions (they
-- have <leader>cA), and repeats.
function M.menu()
  local seen = {}
  local context = ts_context()
  vim.lsp.buf.code_action({
    context = context,
    filter = function(action)
      if action.disabled or is_kind(action, "source") or seen[action.title] then
        return false
      end
      -- TypeScript offers the same removal.
      if context and action.title:match("^Remove unused .*no%-unused%-vars%)$") then
        return false
      end
      seen[action.title] = true
      return true
    end,
  })
end

function M.source_menu()
  vim.lsp.buf.code_action({
    context = { only = { "source" }, diagnostics = {} },
    filter = function(action)
      return not action.disabled
    end,
  })
end

local function apply(client, buf, action, done)
  local function finish(resolved)
    if resolved.edit then
      vim.lsp.util.apply_workspace_edit(resolved.edit, client.offset_encoding)
    end
    local command = resolved.command
    if not command then
      return done()
    end
    -- Commands handled in Neovim run synchronously and never call back.
    if client.commands[command.command] or vim.lsp.commands[command.command] then
      client:exec_cmd(command, { bufnr = buf })
      return done()
    end
    client:exec_cmd(command, { bufnr = buf }, done)
  end
  if action.edit or action.command or not client:supports_method("codeAction/resolve") then
    return finish(action)
  end
  client:request("codeAction/resolve", action, function(err, resolved)
    if err then
      return vim.notify(("%s: %s"):format(client.name, err.message), vim.log.levels.ERROR)
    end
    finish(resolved)
  end, buf)
end

--- Apply one whole-file action per server, one server after another so their
--- edits never overlap.
---@param label string shown when there is nothing to do
---@param kind string code action kind to request
---@param opts? { client?: string, title?: string } limit to a server / exact title
function M.run(label, kind, opts)
  opts = opts or {}
  local buf = vim.api.nvim_get_current_buf()
  local clients = vim.lsp.get_clients({ bufnr = buf, method = METHOD, name = opts.client })
  local start_tick = vim.api.nvim_buf_get_changedtick(buf)

  local function step(i)
    if not vim.api.nvim_buf_is_valid(buf) then
      return
    end
    local tick = vim.api.nvim_buf_get_changedtick(buf)
    local client = clients[i]
    if not client then
      if tick == start_tick then
        vim.notify(label .. ": nothing to change")
      end
      return
    end

    local last = vim.api.nvim_buf_line_count(buf)
    local params = {
      textDocument = vim.lsp.util.make_text_document_params(buf),
      range = { start = { line = 0, character = 0 }, ["end"] = { line = last, character = 0 } },
      context = {
        only = { kind },
        diagnostics = {},
        triggerKind = vim.lsp.protocol.CodeActionTriggerKind.Invoked,
      },
    }
    client:request(METHOD, params, function(err, actions)
      if err then
        vim.notify(("%s: %s"):format(client.name, err.message), vim.log.levels.ERROR)
        return step(i + 1)
      end
      if not vim.api.nvim_buf_is_valid(buf) then
        return
      end
      if vim.api.nvim_buf_get_changedtick(buf) ~= tick then
        return vim.notify(label .. ": buffer changed, try again", vim.log.levels.WARN)
      end
      local action = vim.iter(actions or {}):find(function(a)
        return not a.disabled and is_kind(a, kind) and (not opts.title or a.title == opts.title)
      end)
      if not action then
        return step(i + 1)
      end
      apply(client, buf, action, function()
        step(i + 1)
      end)
    end, buf)
  end
  step(1)
end

function M.organize_imports()
  M.run("Organize imports", "source.organizeImports")
end

function M.fix_all()
  M.run("Fix all", "source.fixAll")
end

function M.add_missing_imports()
  M.run("Add missing imports", "source.addMissingImports")
end

-- Every server names this differently. Only imports are removed: not
-- `source.removeUnused.ts`, which also deletes unused variables and functions.
local unused_imports = {
  vtsls = { kind = "source.removeUnusedImports" },
  gopls = { kind = "source.organizeImports" }, -- goimports: removes, adds and sorts
  rust_analyzer = { kind = "quickfix", title = "Remove all unused imports" },
}

function M.remove_unused_imports()
  -- ruff's server has no imports-only action; its CLI does (plugins/formatting.lua).
  if vim.bo.filetype == "python" then
    return require("conform").format({
      formatters = { "ruff_unused_imports" },
      lsp_format = "never",
      async = true,
    }, function(err, did_edit)
      if not err and not did_edit then
        vim.notify("Remove unused imports: nothing to change")
      end
    end)
  end
  for _, client in ipairs(vim.lsp.get_clients({ bufnr = 0 })) do
    local spec = unused_imports[client.name]
    if spec then
      return M.run("Remove unused imports", spec.kind, { client = client.name, title = spec.title })
    end
  end
  vim.notify("Remove unused imports: not supported for this file", vim.log.levels.WARN)
end

return M
