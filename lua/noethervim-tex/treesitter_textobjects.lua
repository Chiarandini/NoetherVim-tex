--- LaTeX treesitter navigation.
--- Uses vim.treesitter directly, with no dependency on
--- nvim-treesitter-textobjects or on nvim-treesitter highlight being active
--- for tex buffers.
---
--- Motions are declared in a table rather than frozen into a query, because
--- the environment names in a document are the reader's, not ours. Standard
--- amsthm writes `theorem` and `proof`; the two-argument convention writes
--- `thm` and `Proof`. A `#match?` predicate is a literal in a static file, so
--- a shipped list can only ever know one of those, and the motions silently
--- do nothing against the other. Matching therefore happens here, where it
--- can be configured.

local M = {}

--- The motion set.
---
--- Each entry names the environments it matches, the keys it binds, and
--- whether it lands on `\begin` or `\end`. Set an entry to `false` to drop
--- it, or add your own:
--- >lua
---   textobjects = {
---     exercise = { envs = { "Exercise" }, next = "]e", prev = "[e",
---                  desc = "exercise" },
---   }
--- <
--- The default environment lists are every environment this plugin's own
--- snippets declare or emit, in both spellings: `thmset` and `amsart` write
--- theorem, lemma, proposition, corollary, definition, example and remark,
--- while the `conventions` set emits thm, defn, prop, cor, lem, example and
--- titledBox. Shipping a starter preamble whose environments our own motions
--- cannot find is the bug this replaces.
local DEFAULTS = {
	theorem = {
		envs = { "theorem", "thm", "definition", "defn", "lemma", "lem",
			"proposition", "prop", "corollary", "cor", "remark", "titledBox" },
		next = "]g", prev = "[g", desc = "theorem environment",
	},
	proof = {
		envs = { "proof", "Proof" },
		next = "]p", prev = "[p", desc = "\\begin{proof}",
	},
	proof_end = {
		envs = { "proof", "Proof" }, target = "end",
		next = "]P", prev = "[P", desc = "\\end{proof}",
	},
	example = {
		envs = { "example" },
		next = "]x", prev = "[x", desc = "\\begin{example}",
	},
	example_end = {
		envs = { "example" }, target = "end",
		next = "]X", prev = "[X", desc = "\\end{example}",
	},
	-- Chapters are off by default. `]c` and `[c` are Vim's diff-mode change
	-- motions and gitsigns' hunk motions, and a tex file is no less likely to
	-- sit in a git repository than any other. Bind it yourself with:
	--   textobjects = {
	--     chapter = { node = "chapter", next = "]c", prev = "[c",
	--                 desc = "chapter" },
	--   }
	chapter = false,
}

--- One predicate-free query for everything the motions can reach.
---
--- Predicate-free on purpose: evaluating `#match?` forces `get_node_text` on
--- every candidate, which raises "Index out of bounds" on a buffer that is
--- still settling right after BufRead. Parsed once and cached.
local query_cache
local function get_query()
	if query_cache == nil then
		local ok, q = pcall(vim.treesitter.query.parse, "latex", [[
			(generic_environment) @env
			(chapter) @chapter
		]])
		query_cache = ok and q or false
	end
	return query_cache or nil
end

--- The environment name of a `generic_environment`, e.g. "theorem".
--- `begin`'s `name` field is a `curly_group_text`, whose text carries the
--- braces, so `\begin{align*}` reads as `{align*}`.
---@return string?
local function env_name(env, bufnr)
	local begin_node = env:field("begin")[1]
	if not begin_node then return nil end
	local name_node = begin_node:field("name")[1]
	if not name_node then return nil end
	local text = vim.treesitter.get_node_text(name_node, bufnr)
	return text and text:match("^{(.-)}$")
end

--- Jump to the nearest match for `spec`, forwards or backwards.
---
--- Landing is on the `\begin` (or `\end`) node rather than on the name word
--- inside the braces, so an operator takes the whole command: `d]g` would
--- otherwise leave a stray `\begin{` behind.
---@param spec table    an entry in the motion set
---@param forward boolean
local function navigate(spec, forward)
	local bufnr = vim.api.nvim_get_current_buf()

	local ok, parser = pcall(vim.treesitter.get_parser, bufnr, "latex")
	if not ok or not parser then
		vim.notify("noethervim-tex: no latex treesitter parser available", vim.log.levels.WARN)
		return
	end

	local trees = parser:parse()
	if not trees or not trees[1] then return end

	local query = get_query()
	if not query then
		vim.notify("noethervim-tex: could not build the latex navigation query", vim.log.levels.WARN)
		return
	end

	local wanted = {}
	for _, name in ipairs(spec.envs or {}) do wanted[name] = true end

	local cursor  = vim.api.nvim_win_get_cursor(0)
	local cur_row = cursor[1] - 1  -- convert to 0-indexed
	local cur_col = cursor[2]

	local best_row, best_col

	for id, node in query:iter_captures(trees[1]:root(), bufnr) do
		local capture = query.captures[id]
		local target

		if spec.node then
			-- A bare grammar node, e.g. `chapter`, which is not an environment.
			if capture == spec.node then target = node end
		elseif capture == "env" and wanted[env_name(node, bufnr) or ""] then
			target = node:field(spec.target == "end" and "end" or "begin")[1]
		end

		if target then
			local sr, sc = target:start()
			if forward then
				if sr > cur_row or (sr == cur_row and sc > cur_col) then
					if not best_row or sr < best_row or (sr == best_row and sc < best_col) then
						best_row, best_col = sr, sc
					end
				end
			else
				if sr < cur_row or (sr == cur_row and sc < cur_col) then
					if not best_row or sr > best_row or (sr == best_row and sc > best_col) then
						best_row, best_col = sr, sc
					end
				end
			end
		end
	end

	if best_row then
		vim.cmd("normal! m'")  -- add current position to jumplist
		vim.api.nvim_win_set_cursor(0, { best_row + 1, best_col })
	end
end

--- Jump to the nearest environment named in `opts.envs`, for a one-off
--- keymap that does not warrant an entry in the motion set: >lua
---   vim.keymap.set({ "n", "x", "o" }, "]e", function()
---     require("noethervim-tex.treesitter_textobjects").goto_env({
---       envs = { "Exercise" }, forward = true,
---     })
---   end, { buffer = true, desc = "next exercise" })
--- <
---@param opts { envs?: string[], node?: string, target?: "begin"|"end", forward: boolean }
function M.goto_env(opts)
	navigate(opts, opts.forward ~= false)
end

local function attach_keymaps(bufnr, motions)
	-- Visual and operator-pending as well as normal: every other `[`/`]`
	-- motion in Vim composes with operators and extends a selection, so `d]g`
	-- and `v]g` are what a reader expects. The motion is exclusive and
	-- charwise, acting from the cursor to the start of the target node.
	for _, spec in pairs(motions) do
		if type(spec) == "table" then
			local function map(lhs, forward)
				if type(lhs) ~= "string" or lhs == "" then return end
				vim.keymap.set({ "n", "x", "o" }, lhs, function() navigate(spec, forward) end, {
					buffer = bufnr,
					silent = true,
					desc = (forward and "next " or "prev ") .. (spec.desc or "latex node"),
				})
			end
			map(spec.next, true)
			map(spec.prev, false)
		end
	end
end

--- Resolve the motion set: an entry given as `false` is dropped, a table is
--- merged over its default, and anything unmentioned keeps its default.
---@param opts table?
---@return table
local function resolve(opts)
	local motions = vim.deepcopy(DEFAULTS)
	if type(opts) ~= "table" then return motions end
	for name, override in pairs(opts) do
		if override == false then
			motions[name] = false
		elseif type(override) == "table" then
			local base = type(motions[name]) == "table" and motions[name] or {}
			motions[name] = vim.tbl_extend("force", base, override)
		end
	end
	return motions
end

--- The resolved motion set, for `:checkhealth` and for readers who want to
--- know which names are actually being matched.
M.motions = vim.deepcopy(DEFAULTS)

--- `opts` is the `textobjects` option verbatim: `false` to switch the motions
--- off, a table to configure them, anything else for the defaults.
---
--- The module owns the on/off decision rather than being called only when
--- enabled, so that clearing the augroup is on the disabled path too. A
--- second `setup()` that turns the motions off then genuinely turns them off,
--- instead of leaving the first call's autocmd registered.
function M.setup(opts)
	local group = vim.api.nvim_create_augroup("noethervim_tex_textobjects", { clear = true })

	if opts == false then
		M.motions = {}
		return
	end

	M.motions = resolve(opts)
	local motions = M.motions

	vim.api.nvim_create_autocmd("FileType", {
		group = group,
		pattern = { "tex", "latex" },
		callback = function(ev) attach_keymaps(ev.buf, motions) end,
	})

	-- Apply to any tex buffers already open when setup() is called.
	for _, bufnr in ipairs(vim.api.nvim_list_bufs()) do
		local ft = vim.bo[bufnr].filetype
		if ft == "tex" or ft == "latex" then
			attach_keymaps(bufnr, motions)
		end
	end
end

return M
