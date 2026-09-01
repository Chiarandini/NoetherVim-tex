--- Colour the label of a two-argument theorem environment.
---
--- Environments written in the form
---
---     \begin{theorem}{Human Name}{label}
---
--- carry two curly arguments: a name and a label. The name is prose and the
--- label is machinery, so leaving them the same colour makes the line read as
--- one undifferentiated blob. The second argument is painted with
--- `texRefArg`, VimTeX's group for the argument of a reference, which is apt
--- because a label is precisely what a reference points at, and which is
--- therefore already themed by whatever colourscheme is loaded.
---
--- The query is predicate-free and deliberately says nothing about which
--- environment names qualify, so it works whatever the reader calls their
--- theorems. It is built once, lazily, on first use.

local M = {}

local ns = vim.api.nvim_create_namespace("noethervim_tex_theorem_highlight")

--- Predicate-free on purpose. Evaluating `#eq?` or `#match?` forces
--- `get_node_text` on every candidate, which raises "Index out of bounds" on
--- a buffer that is still settling right after BufRead.
local query_cache
local function get_query()
	if query_cache == nil then
		local ok, q = pcall(vim.treesitter.query.parse, "latex", [[
			(generic_environment
			  . (begin)
			  . (curly_group)
			  . (curly_group (text) @theorem_tag))
		]])
		query_cache = ok and q or false
	end
	return query_cache or nil
end

---@param bufnr integer
function M.refresh(bufnr)
	if not vim.api.nvim_buf_is_loaded(bufnr) then return end
	-- get_parser throws when the latex parser is not installed.
	local ok, parser = pcall(vim.treesitter.get_parser, bufnr, "latex")
	if not ok or not parser then return end
	local query = get_query()
	if not query then return end
	local tree = parser:parse()[1]
	if not tree then return end

	vim.api.nvim_buf_clear_namespace(bufnr, ns, 0, -1)
	for id, node in query:iter_captures(tree:root(), bufnr) do
		if query.captures[id] == "theorem_tag" then
			local r1, c1, r2, c2 = node:range()
			-- pcall: a node range can momentarily outrun the buffer when the
			-- tree lags an edit, which makes set_extmark raise "Invalid 'col':
			-- out of range". One stale node must not abort the whole pass.
			pcall(vim.api.nvim_buf_set_extmark, bufnr, ns, r1, c1, {
				end_row  = r2,
				end_col  = c2,
				hl_group = "texRefArg",
				spell    = false,
			})
		end
	end
end

--- `opts` is the `theorem_highlight` option verbatim: `false` switches it off.
--- The augroup is cleared on the disabled path too, so a second `setup()` that
--- turns it off genuinely turns it off.
function M.setup(opts)
	local group = vim.api.nvim_create_augroup("noethervim_tex_theorem_highlight", { clear = true })
	if opts == false then
		for _, bufnr in ipairs(vim.api.nvim_list_bufs()) do
			if vim.api.nvim_buf_is_loaded(bufnr) then
				vim.api.nvim_buf_clear_namespace(bufnr, ns, 0, -1)
			end
		end
		return
	end

	vim.api.nvim_create_autocmd({ "BufRead", "BufWritePost" }, {
		group   = group,
		pattern = { "*.tex", "*.latex" },
		-- Deferred off the BufRead critical path: parsing synchronously while
		-- the buffer is still being read is what raced into the out-of-bounds
		-- errors the pcall above guards.
		callback = function(args)
			local buf = args.buf
			vim.schedule(function() M.refresh(buf) end)
		end,
	})

	-- setup() runs when the plugin loads, which is after BufRead has already
	-- fired for the file that triggered the load. Paint those buffers now, or
	-- the tags are uncoloured in exactly the document that was opened first.
	for _, bufnr in ipairs(vim.api.nvim_list_bufs()) do
		local ft = vim.bo[bufnr].filetype
		if ft == "tex" or ft == "latex" then
			local buf = bufnr
			vim.schedule(function() M.refresh(buf) end)
		end
	end
end

return M
