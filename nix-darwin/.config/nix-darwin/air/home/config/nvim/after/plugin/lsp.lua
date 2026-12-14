-- Reserve a space in the gutter
-- This will avoid an annoying layout shift in the screen
vim.opt.signcolumn = 'yes'

-- Add cmp_nvim_lsp capabilities settings to lspconfig
-- This should be executed before you configure any language server
local lspconfig_defaults = require('lspconfig').util.default_config
lspconfig_defaults.capabilities = vim.tbl_deep_extend(
  'force',
  lspconfig_defaults.capabilities,
  require('cmp_nvim_lsp').default_capabilities()
)

-- Peek the type definition of the symbol under the cursor in a float
-- (shows every property, optional ones marked with `?`)
function PeekTypeDefinition()
  local client = vim.lsp.get_clients({bufnr = 0, method = 'textDocument/typeDefinition'})[1]
  if not client then
    return vim.notify('No LSP with typeDefinition support', vim.log.levels.WARN)
  end
  local params = vim.lsp.util.make_position_params(0, client.offset_encoding)
  client:request('textDocument/typeDefinition', params, function(err, result)
    if err or not result or vim.tbl_isempty(result) then
      return vim.notify('No type definition found', vim.log.levels.WARN)
    end
    local loc = vim.islist(result) and result[1] or result
    local uri = loc.targetUri or loc.uri
    local range = loc.targetRange or loc.range
    local bufnr = vim.uri_to_bufnr(uri)
    vim.fn.bufload(bufnr)

    local first, last = range.start.line + 1, range['end'].line + 1
    -- If the range is just the name, extend it to the matching closing brace
    if first == last then
      vim.api.nvim_buf_call(bufnr, function()
        local view = vim.fn.winsaveview()
        vim.api.nvim_win_set_cursor(0, {first, range.start.character})
        if vim.fn.search('{', 'cW', first + 5) > 0 then
          local close = vim.fn.searchpairpos('{', '', '}', 'nW')[1]
          if close > 0 then last = close end
        end
        vim.fn.winrestview(view)
      end)
    end

    local lines = vim.api.nvim_buf_get_lines(bufnr, first - 1, last, false)
    vim.lsp.util.open_floating_preview(lines, vim.bo[bufnr].filetype, {border = 'rounded', focus_id = 'peek_type'})
  end, 0)
end

-- List every expected property (with `?` and type) of the object literal
-- at the cursor, using completion + resolve to get the types
local function show_object_props(opts)
  opts = opts or {}
  local bufnr = vim.api.nvim_get_current_buf()
  local client = vim.lsp.get_clients({bufnr = bufnr, method = 'textDocument/completion'})[1]
  if not client then return end
  local params = vim.lsp.util.make_position_params(0, client.offset_encoding)
  client:request('textDocument/completion', params, function(err, result)
    if err or not result then return end
    local items = result.items or result
    local props = vim.tbl_filter(function(i) return i.kind == 5 or i.kind == 10 end, items)
    -- When auto-triggered, stay silent unless this really is an object literal
    if #props == 0 or (opts.auto and #props < #items * 0.8) then
      if not opts.auto then vim.notify('No properties found', vim.log.levels.WARN) end
      return
    end
    table.sort(props, function(a, b) return (a.sortText or a.label) < (b.sortText or b.label) end)

    local entries, pending = {}, #props
    for idx, item in ipairs(props) do
      client:request('completionItem/resolve', item, function(_, resolved)
        local detail = resolved and resolved.detail
        entries[idx] = detail and (detail:gsub('^%(%w+%)%s*', ''):gsub('^[%w_$]+%.', '')) or item.label
        pending = pending - 1
        if pending == 0 then
          local lines = {}
          for _, e in ipairs(entries) do vim.list_extend(lines, vim.split(e, '\n')) end
          vim.lsp.util.open_floating_preview(lines, vim.bo[bufnr].filetype, {
            border = 'rounded',
            focus_id = 'object_props',
            close_events = {'InsertLeave', 'BufLeave'},
          })
        end
      end, bufnr)
    end
  end, bufnr)
end

-- This is where you enable features that only work
-- if there is a language server active in the file
vim.api.nvim_create_autocmd('LspAttach', {
  desc = 'LSP actions',
  callback = function(event)
    local opts = {buffer = event.buf}

    vim.keymap.set('n', 'K', '<cmd>lua vim.lsp.buf.hover()<cr>', opts)
    vim.keymap.set('n', 'gd', '<cmd>lua vim.lsp.buf.definition()<cr>', opts)
    vim.keymap.set('n', 'gD', '<cmd>lua vim.lsp.buf.declaration()<cr>', opts)
    vim.keymap.set('n', 'gi', '<cmd>lua vim.lsp.buf.implementation()<cr>', opts)
    vim.keymap.set('n', 'go', '<cmd>lua vim.lsp.buf.type_definition()<cr>', opts)
    vim.keymap.set('n', 'gr', '<cmd>lua vim.lsp.buf.references()<cr>', opts)
    vim.keymap.set('n', 'gs', '<cmd>lua vim.lsp.buf.signature_help()<cr>', opts)
    vim.keymap.set('n', 'vr', '<cmd>lua vim.lsp.buf.rename()<cr>', opts)
    vim.keymap.set({'n', 'x'}, '<F3>', '<cmd>lua vim.lsp.buf.format({async = true})<cr>', opts)
    vim.keymap.set('n', 'va', '<cmd>lua vim.lsp.buf.code_action()<cr>', opts)
    vim.keymap.set('v', 'va', '<cmd>lua vim.lsp.buf.code_action()<cr>', opts)
    vim.keymap.set('n', 'vd', '<cmd>lua vim.diagnostic.open_float()<cr>', opts)
    vim.keymap.set('n', 'gp', PeekTypeDefinition, opts)
    vim.keymap.set('i', '<C-k>', show_object_props, opts)

    -- Show the property list automatically after typing `{`
    vim.api.nvim_create_autocmd('InsertCharPre', {
      group = vim.api.nvim_create_augroup('ObjectProps' .. event.buf, {clear = true}),
      buffer = event.buf,
      callback = function()
        if vim.v.char ~= '{' then return end
        vim.defer_fn(function()
          if vim.fn.mode() == 'i' then show_object_props({auto = true}) end
        end, 50)
      end,
    })
  end,
})

-- Lua config
-- vim.lsp.config['lua_ls'].setup {
--   settings = {
--     Lua = {
--       diagnostics = {
--         -- Get the language server to recognize the `vim` global
--         globals = {'vim'},
--       },
--     },
--   },
-- }
local cmp = require('cmp')
local cmp_select = {behavior = cmp.SelectBehavior.Select}
-- local cmp_mappings = lsp.defaults.cmp_mappings({
--     ['<C-p>'] = cmp.mapping.select_prev_item(cmp_select),
--     ['<C-n>'] = cmp.mapping.select_next_item(cmp_select),
--     ['<CR>'] = cmp.mapping.confirm({ select = true }),
--     ['<C-Space>'] = cmp.mapping.complete(),
-- })

cmp.setup({
  sources = {
    {name = 'nvim_lsp'},
  },
  snippet = {
    expand = function(args)
      -- You need Neovim v0.10 to use vim.snippet
      vim.snippet.expand(args.body)
    end,
  },
  window = {
    documentation = cmp.config.window.bordered(),
  },
  mapping = cmp.mapping.preset.insert({
    ['<C-p>'] = cmp.mapping.select_prev_item(cmp_select),
    ['<C-n>'] = cmp.mapping.select_next_item(cmp_select),
    ['<CR>'] = cmp.mapping.confirm({ select = true }),
    ['<C-Space>'] = cmp.mapping.complete(),
    ['<Tab>'] = cmp.mapping(function(fallback)
            if cmp.visible() then
                cmp.select_next_item();
            else
                fallback()
            end
    end),
  }),
})

-- local lsp = require("lsp-zero")
--
-- lsp.preset("recommended")
--
-- lsp.ensure_installed({
-- 	-- 'tsserver',
-- 	'eslint',
-- 	'lua_ls',
-- 	'rust_analyzer',
-- 	'cssls',
-- 	'html',
-- 	'jsonls',
-- 	'elmls',
-- });
--
-- require'lspconfig'.lua_ls.setup {
--   settings = {
--     Lua = {
--       diagnostics = {
--         -- Get the language server to recognize the `vim` global
--         globals = {'vim'},
--       },
--     },
--   },
-- }
--
-- local cmp = require('cmp')
-- local cmp_select = {behavior = cmp.SelectBehavior.Select}
-- local cmp_mappings = lsp.defaults.cmp_mappings({
--     ['<C-p>'] = cmp.mapping.select_prev_item(cmp_select),
--     ['<C-n>'] = cmp.mapping.select_next_item(cmp_select),
--     ['<CR>'] = cmp.mapping.confirm({ select = true }),
--     ['<C-Space>'] = cmp.mapping.complete(),
-- })
--
-- cmp.setup({
--     mapping = cmp_mappings
-- })
--
-- lsp.on_attach(function (client, bufnr)
--     local opts = {buffer = bufnr, remap = false}
--
--     vim.keymap.set('n', '<leader>vr', function () vim.lsp.buf.rename() end, opts)
--     vim.keymap.set("n", "<leader>vca", function() vim.lsp.buf.code_action() end, opts)
--     vim.keymap.set("n", "<leader>vd", function() vim.diagnostic.open_float() end, opts)
-- end)
--
-- -- lsp.setup_nvim_cmp({
-- --     mapping = cmp_mappings
-- -- })
--
-- lsp.setup()
