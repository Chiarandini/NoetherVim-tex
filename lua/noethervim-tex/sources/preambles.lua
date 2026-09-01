-- blink.cmp source for preamble fragments.
--
-- Type `@` at the start of a line above `\begin{document}` to list the `.tex`
-- files in your preamble folders.
--
-- Two operations, chosen by where the fragment lives, because the right answer
-- differs and it is not a preference:
--
--   library (an absolute folder)   insert the contents. `\input` of a path on
--                                  your own machine breaks the moment the
--                                  `.tex` goes to a co-author or to arXiv, so
--                                  a document that borrows from your library
--                                  has to carry what it borrowed.
--
--   project (a relative folder,    write `\input{...}`. The file ships with
--   found by walking up from       the document, and twelve chapters sharing
--   the document)                  one preamble is what `\input` is for.
--
-- Configure with:
--   require("noethervim-tex").setup({
--     preamble = {
--       folders = { "preamble", "~/Documents/LaTeX/preamble" },
--       action  = "insert",   -- or "input", to override the rule above
--     },
--   })

local DEFAULT_FOLDERS = { "preamble", vim.fn.stdpath("config") .. "/preamble/" }

--- How far up from the document to look for a relative folder. A book keeps
--- its preamble at the root and its prose a level or two down; beyond that we
--- would start finding unrelated directories in the reader's home.
local WALK_LIMIT = 5

--- Documentation windows are for reading, not for scrolling 700 lines.
local PREVIEW_LINES = 40

local function config()
	local ok, ntex = pcall(require, "noethervim-tex")
	local cfg = (ok and ntex.config and ntex.config.preamble) or {}
	return {
		folders = cfg.folders or DEFAULT_FOLDERS,
		action  = cfg.action,
	}
end

local function is_absolute(path)
	return path:sub(1, 1) == "/" or path:match("^%a:[\\/]") ~= nil
end

--- Collapse symlinks so two paths that name the same file compare equal.
--- Without this, a project reached through a symlinked directory (`/tmp` on
--- macOS, an iCloud `Documents`, a symlinked checkout) has a root and a
--- fragment path that share no prefix, and every `\input` comes out absolute.
local function canonical(path)
	return vim.uv.fs_realpath(path) or vim.fs.normalize(path)
end

--- Path of `to` relative to directory `from`, climbing with `..` when needed,
--- or nil when it cannot be expressed within `WALK_LIMIT` levels.
--- `vim.fs.relpath` would do this, but it landed after the 0.10 this plugin
--- supports.
---@return string?
local function relpath(from, to)
	from = (canonical(from):gsub("/+$", ""))
	to = canonical(to)
	if vim.startswith(to, from .. "/") then
		return to:sub(#from + 2)
	end
	local up, at = {}, from
	for _ = 1, WALK_LIMIT do
		local parent = vim.fs.dirname(at)
		if not parent or parent == at then break end
		at = parent
		up[#up + 1] = ".."
		if vim.startswith(to, at .. "/") then
			return table.concat(up, "/") .. "/" .. to:sub(#at + 2)
		end
	end
	return nil
end

--- The directory `\input` resolves against: the main file's, which is where
--- latexmk runs. VimTeX knows it for a multi-file project; without VimTeX the
--- document's own directory is the best available answer.
local function project_root(bufnr)
	local ok, vimtex = pcall(vim.api.nvim_buf_get_var, bufnr, "vimtex")
	if ok and type(vimtex) == "table" and type(vimtex.root) == "string" and vimtex.root ~= "" then
		return vimtex.root
	end
	local doc = vim.api.nvim_buf_get_name(bufnr)
	return doc ~= "" and vim.fn.fnamemodify(doc, ":p:h") or (vim.uv.cwd() or ".")
end

--- Folders to search, nearest first.
---@return { path: string, origin: string, action: string }[]
local function resolve_folders(bufnr)
	local cfg = config()
	local doc = vim.api.nvim_buf_get_name(bufnr)
	local dir = doc ~= "" and vim.fn.fnamemodify(doc, ":p:h") or (vim.uv.cwd() or ".")

	local out = {}
	for _, entry in ipairs(cfg.folders) do
		local path = vim.fn.expand(entry)
		if is_absolute(path) then
			if vim.fn.isdirectory(path) == 1 then
				out[#out + 1] = { path = path, origin = "library", action = cfg.action or "insert" }
			end
		else
			local at = dir
			for _ = 1, WALK_LIMIT do
				local candidate = at .. "/" .. path
				if vim.fn.isdirectory(candidate) == 1 then
					out[#out + 1] = { path = candidate, origin = "project", action = cfg.action or "input" }
					break
				end
				local parent = vim.fs.dirname(at)
				if not parent or parent == at then break end
				at = parent
			end
		end
	end
	return out
end

--- A fragment's own one-line summary: its first comment line, if it opens with
--- one. Costs a couple of lines of IO and turns a column of bare filenames
--- into a menu that says what each one is for.
local function description(path)
	local file = io.open(path, "r")
	if not file then return nil end
	for _ = 1, 3 do
		local line = file:read("l")
		if not line then break end
		local text = line:match("^%s*%%+%s*(.-)%s*$")
		if text and text ~= "" then
			file:close()
			return text
		end
		if line:match("%S") then break end
	end
	file:close()
	return nil
end

--- Every fragment across every folder, nearest first. A name found in an
--- earlier folder wins, so a project's `packages.tex` shadows the library's
--- rather than the menu offering the same word twice with different meanings.
local function collect(bufnr)
	local seen, out = {}, {}
	for _, folder in ipairs(resolve_folders(bufnr)) do
		local names = {}
		for entry, kind in vim.fs.dir(folder.path) do
			if kind == "file" and entry:match("%.tex$") then
				names[#names + 1] = entry
			end
		end
		table.sort(names)
		for _, entry in ipairs(names) do
			local name = (entry:gsub("%.tex$", ""))
			if not seen[name] then
				seen[name] = true
				out[#out + 1] = {
					name   = name,
					path   = folder.path .. "/" .. entry,
					origin = folder.origin,
					action = folder.action,
				}
			end
		end
	end
	return out
end

--- Whether the cursor is above `\begin{document}`.
---
--- The VimTeX call is exact, but it is not always there: this source is
--- optional and a reader can have blink without VimTeX. Falling back to `true`
--- (as this used to) meant `@` offered preamble fragments anywhere in the
--- document; scanning for `\begin{document}` above the cursor answers it
--- properly with no dependency at all.
local function in_preamble(bufnr, row0)
	local ok, inside = pcall(vim.fn["vimtex#env#is_inside"], "document")
	if ok and type(inside) == "table" and inside[1] and inside[2] then
		return not (inside[1] > 0 and inside[2] > 0)
	end
	for _, line in ipairs(vim.api.nvim_buf_get_lines(bufnr, 0, row0 + 1, false)) do
		if line:find("\\begin%s*{document}") then return false end
	end
	return true
end

local function preview(body, extra)
	local lines = vim.split(body, "\n", { plain = true })
	local shown = lines
	local trailer = ""
	if #lines > PREVIEW_LINES then
		shown = vim.list_slice(lines, 1, PREVIEW_LINES)
		trailer = ("\n\n_%d more lines_"):format(#lines - PREVIEW_LINES)
	end
	return (extra and (extra .. "\n\n") or "")
		.. "```tex\n" .. table.concat(shown, "\n") .. "\n```" .. trailer
end

local Source = {}

function Source.new(_, _config)
	return setmetatable({}, { __index = Source })
end

function Source:get_trigger_characters()
	return { "@" }
end

function Source:get_completions(context, callback)
	local bufnr = vim.api.nvim_get_current_buf()
	local col   = context.cursor[2]
	local row0  = context.cursor[1] - 1

	local function done(items)
		callback({ is_incomplete_forward = true, is_incomplete_backward = true, items = items })
	end

	-- Only when the line so far is exactly "@" plus name characters, and the
	-- cursor is above \begin{document}.
	local before = string.sub(context.line, 1, col)
	if not before:match("^@[%w%-_]*$") or not in_preamble(bufnr, row0) then
		return done({})
	end

	local function edit(newText)
		return {
			newText = newText,
			range = {
				start   = { line = row0, character = 0 },
				["end"] = { line = row0, character = col },
			},
		}
	end

	-- Rescanned per request, so a fragment added mid-session shows up without
	-- restarting Neovim.
	local fragments = collect(bufnr)

	if #fragments == 0 then
		-- Name the remedy rather than showing an empty menu. Accepting puts
		-- back the `@` that was typed, so this cannot cost anything.
		local folders = config().folders
		local lines = { "No preamble fragments found.", "", "Create a `.tex` file in one of:", "" }
		for _, entry in ipairs(folders) do
			lines[#lines + 1] = ("- `%s`%s"):format(
				entry, is_absolute(vim.fn.expand(entry)) and " (your library, inserted inline)"
					or " (beside or above the document, referenced with `\\input`)")
		end
		lines[#lines + 1] = ""
		lines[#lines + 1] = "Its first `%` comment line becomes its description here."
		return done({ {
			label         = "no preamble fragments",
			filterText    = "",
			kind          = require("blink.cmp.types").CompletionItemKind.Text,
			labelDetails  = { description = "noethervim-tex" },
			documentation = { kind = "markdown", value = table.concat(lines, "\n") },
			textEdit      = edit("@"),
		} })
	end

	local root  = project_root(bufnr)
	local items = {}
	for _, fragment in ipairs(fragments) do
		local ok, read = pcall(vim.fn.readfile, fragment.path)
		if ok then
			local body = table.concat(read, "\n")
			local desc = description(fragment.path)
			local newText, detail, note

			-- An `\input` that can only be written absolutely is worse than no
			-- `\input` at all: it names a path on this machine, so the document
			-- stops compiling anywhere else. Insert the contents instead.
			local rel = fragment.action == "input" and relpath(root, fragment.path) or nil

			if rel then
				rel = (rel:gsub("%.tex$", ""))
				newText = ("\\input{%s}"):format(rel)
				detail  = "  \\input"
				note    = ("Writes `\\input{%s}`, resolved from the main file."):format(rel)
			else
				newText = body
				detail  = "  insert"
				note    = "Inserts the contents, so the document stays self-contained."
			end

			items[#items + 1] = {
				label         = fragment.name,
				filterText    = fragment.name,
				kind          = require("blink.cmp.types").CompletionItemKind.Snippet,
				labelDetails  = { detail = detail, description = fragment.origin },
				documentation = {
					kind  = "markdown",
					value = preview(body, desc and (desc .. "\n\n" .. note) or note),
				},
				textEdit      = edit(newText),
			}
		end
	end

	done(items)
end

return Source
