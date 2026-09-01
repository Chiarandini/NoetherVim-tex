--
--@diagnostic disable: unused-local
local ls = require("luasnip")
local s = ls.snippet
local sn = ls.snippet_node
local isn = ls.indent_snippet_node
local t = ls.text_node
local i = ls.insert_node
local f = ls.function_node
local r = ls.restore_node
local events = require("luasnip.util.events")
local extras = require("luasnip.extras")
local l = extras.lambda
local rep = extras.rep
local p = extras.partial
local m = extras.match
local n = extras.nonempty
local dl = extras.dynamic_lambda
local fmt = require("luasnip.extras.fmt").fmt
local fmta = require("luasnip.extras.fmt").fmta
local conds = require("luasnip.extras.expand_conditions")
local postfix = require("luasnip.extras.postfix").postfix
local types = require("luasnip.util.types")
local parse = require("luasnip.util.parser").parse_snippet
local line_begin = require("luasnip.extras.expand_conditions").line_begin

local M = {}

-- ----------------------------------------------------------------------------
-- Summary: When `LS_SELECT_RAW` is populated with a visual selection, the function
-- returns an insert node whose initial text is set to the visual selection.
-- When `LS_SELECT_RAW` is empty, the function simply returns an empty insert node.

local function modifyInitialWhiteSpace(text)
	return ' ' .. text:gsub("^%s*(.+)", "%1")
end

function M.get_visual_node(args, parent)
	if #parent.snippet.env.LS_SELECT_RAW > 0 then
		return sn(nil, t(parent.snippet.env.LS_SELECT_RAW))
	else -- If LS_SELECT_RAW is empty, return a blank insert node
		return sn(nil, i(1))
	end
end


function M.get_visual_insert_node(args, parent)
	if #parent.snippet.env.LS_SELECT_RAW > 0 then
		return sn(nil, i(1, parent.snippet.env.LS_SELECT_RAW))
	else -- If LS_SELECT_RAW is empty, return a blank insert node
		return sn(nil, i(1))
	end
end

function M.get_visual_space_insert_node(args, parent)
	if #parent.snippet.env.LS_SELECT_RAW > 0 then
		return sn(nil, i(1, modifyInitialWhiteSpace(parent.snippet.env.LS_SELECT_RAW)))
	else -- If LS_SELECT_RAW is empty, return a blank insert node
		return sn(nil, i(1))
	end
end

function M.get_visual_text(args, parent)
	return parent.snippet.env.LS_SELECT_RAW
end

--- Text on the current line before the cursor.
local function before_cursor()
	return vim.api
		.nvim_get_current_line()
		:sub(1, vim.api.nvim_win_get_cursor(0)[2])
end

--- Whether nothing but the trigger (and indentation) precedes the cursor.
---
--- These used to test `before:gsub(pattern, ''):match('^$')`, which is only
--- empty when there is no leading whitespace at all, so every one of them
--- answered false on an indented line. LuaSnip's own `line_begin` allows
--- indentation, and so does this.
---@param before string
---@param trigger_pattern string  what the trigger itself may have left behind
---@return boolean
local function only_trigger_before(before, trigger_pattern)
	return before:gsub(trigger_pattern, ''):match('^%s*$') ~= nil
end

---Whether the cursor is at the start of a line, allowing a `:` trigger, and
---inside the document. For the `:thm` / `:defn` family.
---@return boolean
function M.at_line_start_tcolor(_, _)
	local in_doc = vim.fn["vimtex#env#is_inside"]('document')
	return only_trigger_before(before_cursor(), ':%w*')
		and (in_doc[1] > 0 and in_doc[2] > 0)
end

---Whether the cursor is at the start of a line and inside the document.
---
---Public: personal snippet files use it as a `show_condition`, so that a
---line-opening trigger does not clutter the menu mid-sentence.
---@return boolean
function M.at_line_start(_, _)
	local in_doc = vim.fn["vimtex#env#is_inside"]('document')
	return only_trigger_before(before_cursor(), '%w*')
		and (in_doc[1] > 0 and in_doc[2] > 0)
end

---Whether the cursor is at the start of a line, with no LaTeX test at all.
---
---Public, and used outside this plugin: it is the one line-start predicate
---that works in any filetype, which is what a snippet file for a language
---with meaningful indentation wants.
---@return boolean
function M.line_start(_, _)
	return only_trigger_before(before_cursor(), '%w*')
end


-- s(
-- 	"test_selected_text",
-- 	f(function(args, snip)
-- 		local res, env = {}, snip.env
-- 		table.insert(res, "Selected Text (current line is " .. env.TM_LINE_NUMBER .. "):")
-- 		for _, ele in ipairs(env.LS_SELECT_RAW) do
-- 			table.insert(res, ele)
-- 		end
-- 		return res
-- 	end, {})
-- ),

-- ┌────────────────────────────┐
-- │ for detecting environments │
-- └────────────────────────────┘

local tex_utils = {}
tex_utils.in_env = function(name) -- generic environment detection (within document)
	local is_inside = vim.fn["vimtex#env#is_inside"](name)
	local in_doc = vim.fn["vimtex#env#is_inside"]('document')
	return (is_inside[1] > 0 and is_inside[2] > 0) and (in_doc[1] > 0 and in_doc[2] > 0)
end

tex_utils.in_mathzone = function() -- math context detection
	return ( vim.fn["vimtex#syntax#in_mathzone"]() == 1 )
end

--- True when the cursor sits inside an argument group that immediately
--- follows a `\begin{...}` on this line: the column spec of
--- `\begin{array}{c||c}` and its kin. Those groups are a specification, so a
--- math snippet firing there corrupts the environment rather than helping;
--- `\begin{array}{cc}` used to become `\begin{array}{\subseteq}`.
---
--- "Inside braces" is the wrong test, because `\frac{\left|a\right|}{...}`
--- is braced and is ordinary content. The scan therefore starts after the
--- environment name and stops the moment the argument groups close, so
--- anything later on the line reads as content.
---
--- Line-local on purpose. Conditions run mid-typing, and `\begin{array}{cc`
--- with no closing brace and no `\end` does not parse into a `begin` node,
--- so treesitter would answer this wrongly exactly when it is asked.
---@param line_to_cursor string?
---@return boolean
tex_utils.in_env_spec = function(line_to_cursor)
	line_to_cursor = line_to_cursor or ""
	local pos, init = nil, 1
	while true do
		local _, e = line_to_cursor:find("\\begin%s*{[^}]*}", init)
		if not e then break end
		pos, init = e + 1, e + 1
	end
	if not pos then return false end

	local depth = 0
	for idx = pos, #line_to_cursor do
		local ch = line_to_cursor:sub(idx, idx)
		if ch == "{" or ch == "[" then
			depth = depth + 1
		elseif ch == "}" or ch == "]" then
			depth = depth - 1
			if depth < 0 then return false end
		elseif depth == 0 and not ch:match("%s") then
			return false
		end
	end
	return depth > 0
end

--- In a math zone, in content rather than an environment's argument list.
--- What triggers whose text is also a legal column spec (`cc`, `||`, `<<`,
--- `[[`, `pp`) should use in place of `in_mathzone`.
---@param line_to_cursor string?
---@return boolean
tex_utils.math_outside_spec = function(line_to_cursor)
	return tex_utils.in_mathzone() and not tex_utils.in_env_spec(line_to_cursor)
end

--- Check if in preamble
---@return boolean
tex_utils.in_document = function()
	local in_doc = vim.fn["vimtex#env#is_inside"]('document')
	return (in_doc[1] > 0 and in_doc[2] > 0)
end

tex_utils.in_text = function()
	local in_doc = vim.fn["vimtex#env#is_inside"]('document')
	return ( not tex_utils.in_mathzone() ) and (in_doc[1] > 0 and in_doc[2] > 0)
end

--- Line start, in text, inside the document. Takes the LuaSnip condition
--- signature because `line_begin` is a condition object: it has to be called
--- with (line_to_cursor, matched_trigger), and referencing it bare is merely
--- truthy, which is what let this fire mid-sentence.
tex_utils.beginning_text = function(line_to_cursor, matched_trigger, _captures)
	return (not tex_utils.in_mathzone())
		and tex_utils.in_document()
		and line_begin(line_to_cursor, matched_trigger) ~= nil
end

tex_utils.in_comment = function() -- comment detection
	return vim.fn["vimtex#syntax#in_comment"]() == 1
end

tex_utils.in_equation = function() -- equation environment detection
	return tex_utils.in_env("equation")
end

tex_utils.in_align = function() -- equation environment detection
	return tex_utils.in_env("align*") or tex_utils.in_env("align")
end

tex_utils.in_itemize = function() -- itemize environment detection
	return tex_utils.in_env("itemize")
end

tex_utils.in_cases = function() -- itemize environment detection
	return tex_utils.in_env("cases")
end

tex_utils.in_tikz = function() -- TikZ picture environment detection
	return tex_utils.in_env("tikzpicture")
end
--- Beginning of a line, above `\begin{document}`. Indentation is allowed, so
--- a preamble snippet still fires inside an indented conditional block.
---@return boolean
tex_utils.in_preamble = function()
	return only_trigger_before(before_cursor(), '%w*')
		and (not tex_utils.in_document())
end

M.tex_utils = tex_utils


-- ┌──────────────────────────────────┐
-- │ For creating tables and matrices │
-- └──────────────────────────────────┘

function M.mat(args, snip, opts)
	local rows = tonumber(snip.captures[2])
	local cols = tonumber(snip.captures[3])
	local nodes = {}
	local ins_indx = 1
	for j = 1, rows do
		table.insert(nodes, r(ins_indx, tostring(j) .. "x1", i(1)))
		ins_indx = ins_indx + 1
		for k = 2, cols do
			table.insert(nodes, t(" & "))
			table.insert(nodes, r(ins_indx, tostring(j) .. "x" .. tostring(k), i(1)))
			ins_indx = ins_indx + 1
		end
		table.insert(nodes, t({ "\\\\", "" }))
	end
	return sn(nil, nodes)
end

function M.square_mat(args, snip, opts)
	local rows = tonumber(snip.captures[2])
	local cols = tonumber(snip.captures[2])
	local nodes = {}
	local ins_indx = 1
	for j = 1, rows do
		table.insert(nodes, r(ins_indx, tostring(j) .. "x1", i(1)))
		ins_indx = ins_indx + 1
		for k = 2, cols do
			table.insert(nodes, t(" & "))
			table.insert(nodes, r(ins_indx, tostring(j) .. "x" .. tostring(k), i(1)))
			ins_indx = ins_indx + 1
		end
		table.insert(nodes, t({ "\\\\", "" }))
	end
	return sn(nil, nodes)
end


-- ┌────────────────┐
-- │ Make a ref Tag │
-- └────────────────┘

function M.titlecase(str)
	local result = ""
	for word in string.gmatch(str, "%S+") do
		local first = string.sub(word, 1, 1)
		result = (result .. string.upper(first) .. string.lower(string.sub(word, 2)) .. " ")
	end
	result = result:gsub(" Iii", " III")
	result = result:gsub(" Ii", " II")
	result = result:gsub(" Iv", " IV")
	result = result:gsub("Dvr", "DVR")
	result = result:gsub(" Of ", " of ")
	result = result:gsub(" And ", " and ")
	result = result:gsub(" Only ", " only ")
	result = result:gsub(" Then ", " then ")
	result = result:gsub(" Using ", " using ")
	result = result:gsub(" In ", " in ")
	result = result:gsub(" Is ", " is ")
	return result
end

function M.makeRefTag(envTitle)
	-- This method definitely has flaws, namely there are overlaps that could happen when certain combinations occur, but it works 98% of the time and that is good enough for my purposes
	local indexName = M.titlecase(envTitle)
	indexName = indexName:gsub("'S", "'s")
	indexName = indexName:gsub(",", "")
	indexName = indexName:gsub("Transformation", "Trans")
	indexName = indexName:gsub("Totally", "Tot")
	indexName = indexName:gsub("Cohomology", "Cohom")
	indexName = indexName:gsub("Homology", "Homol")
	indexName = indexName:gsub("Total", "Tot")
	indexName = indexName:gsub("Absolutely", "Abs")
	indexName = indexName:gsub("Absolute", "Abs")
	indexName = indexName:gsub("Continuous", "Cont")
	indexName = indexName:gsub("Distribution", "Distrib")
	indexName = indexName:gsub("Continuity", "Cont")
	indexName = indexName:gsub("Differentiable", "Diffble")
	indexName = indexName:gsub("Linear", "Lin")
	indexName = indexName:gsub("Decomposition", "Decomp")
	indexName = indexName:gsub("Singular", "Sing")
	indexName = indexName:gsub("Measureable", "Measble")
	indexName = indexName:gsub("Measurable", "Measble")
	indexName = indexName:gsub("Measure", "Meas")
	indexName = indexName:gsub("Integrable", "Intble")
	indexName = indexName:gsub("Integral", "Int")
	indexName = indexName:gsub("Diffeomorphism", "Diffeo")
	indexName = indexName:gsub("Equivalent", "Equiv")
	indexName = indexName:gsub("Condition", "Cond")
	indexName = indexName:gsub("Category", "Cat")
	indexName = indexName:gsub("Categories", "Cat")
	indexName = indexName:gsub("Categories", "Cat")
	indexName = indexName:gsub("Functions", "Func")
	indexName = indexName:gsub("Function", "Func")
	indexName = indexName:gsub("Functors", "Funct")
	indexName = indexName:gsub("Functor", "Funct")
	indexName = indexName:gsub("Degree", "Deg")
	indexName = indexName:gsub("Extension", "Ext")
	indexName = indexName:gsub("Equivalence", "Equiv")
	indexName = indexName:gsub("Separable", "Sep")
	indexName = indexName:gsub("Connected", "Conn")
	indexName = indexName:gsub("Polynomial", "Poly")
	indexName = indexName:gsub("Characteristic", "Char")
	indexName = indexName:gsub("isomorphism", "Iso")
	indexName = indexName:gsub("Isomorphism", "Iso")
	indexName = indexName:gsub("Homomorphism", "Homo")
	indexName = indexName:gsub("Compact", "Comp")
	indexName = indexName:gsub("Universal Property", "UniProp")
	indexName = indexName:gsub("'S", "")
	indexName = indexName:gsub("'s", "")
	indexName = indexName:gsub("If And Only IF", "Iff")
	indexName = indexName:gsub("Projective", "Proj")
	indexName = indexName:gsub("Spectrum", "Spec")
	indexName = indexName:gsub("Spectra", "Spec")
	indexName = indexName:gsub("Spaces", "Sp")
	indexName = indexName:gsub("Space", "Sp")
	indexName = indexName:gsub("Group", "Grp")
	indexName = indexName:gsub("Module", "Mod")
	indexName = indexName:gsub("Vector", "Vec")
	indexName = indexName:gsub("Noetherian", "Noeth")
	indexName = indexName:gsub("Correspondence", "Corresp")
	indexName = indexName:gsub("Corresponding", "Corresp")
	indexName = indexName:gsub("Galois", "Gal")
	indexName = indexName:gsub("Maximal", "Max")
	indexName = indexName:gsub("Maximally", "Maxly")
	indexName = indexName:gsub("Theorem", "Thm")
	indexName = indexName:gsub("Fundamental", "Fund")
	indexName = indexName:gsub("Of", "")
	indexName = indexName:gsub("Properties", "Prop")
	indexName = indexName:gsub("Product", "Prod")
	indexName = indexName:gsub("Product", "Prod")
	indexName = indexName:gsub("Image", "Im")
	indexName = indexName:gsub("Representation", "Rep")
	indexName = indexName:gsub("$Rw$", "Then")
	indexName = indexName:gsub("W.R.T.", "")
	indexName = indexName:gsub("When", "")
	indexName = indexName:gsub(" A ", " ")
	indexName = indexName:gsub("The", "")
	indexName = indexName:gsub("$", "")
	indexName = indexName:gsub("\\", "")
	indexName = indexName:gsub("Ii", "II")
	indexName = indexName:gsub("Iii", "III")
	indexName = indexName:gsub("dVR", "DVR")

	if #indexName > 1 then
		indexName = indexName:gsub("^%u", string.lower)
	-- all reference tags start with lowerase, with these exceptions
	indexName = indexName:gsub("dVR", "DVR")
	indexName = indexName:gsub("pID", "PID")
	indexName = indexName:gsub("uFD", "UFD")
	end
	return indexName:gsub(" ", "")
end

--  ╔══════════════════════════════════════════════════════════╗
--  ║        For detecting latex in non-latex document         ║
--  ╚══════════════════════════════════════════════════════════╝

-- NOTE: apparently this is getting depricated
-- local ts_utils = require("nvim-treesitter.ts_utils")

local MATH_NODES = {
  displayed_equation = true,
  inline_formula = true,
  math_environment = true,
}

function M.in_latex()
	local node = vim.treesitter.get_node()

	while node do
		if node:type() == "text_mode" then
			return false
		elseif MATH_NODES[node:type()] then
			return true
		end
		node = node:parent()
	end
	return false
end

--  ╔══════════════════════════════════════════════════════════╗
--  ║                 For creating subfigures                  ║
--  ╚══════════════════════════════════════════════════════════╝

--- One `subfigure` block, as a flat list of nodes.
---
--- `base` is the jump index to number from. Every block used to start at 1,
--- so two subfigures produced two nodes claiming tabstop 1 -- LuaSnip
--- requires them unique within a snippet node, and the expansion errored.
---@param width number   fraction of \textwidth
---@param base integer   first jump index for this block
---@return table         flat node list
local function subFigureNode(width, base)
	return {
		-- `\linewidth`, not `\textwidth`. They are equal in a one-column
		-- document and are not in two: measured under `twocolumn`,
		-- \textwidth is the full page (469pt) while the column is 229.5pt,
		-- so `0.45\textwidth` builds a 211pt box and two of them overflow
		-- the column by 84%. `0.45\linewidth` builds 103pt and two fit with
		-- the gutter to spare. Correct in both layouts, so there is no
		-- reason to prefer the other.
		t({ '\\begin{subfigure}{' .. string.format('%.2f', width) .. '\\linewidth}',
			'\\centering', '\\includegraphics[width=' }),
		-- Fill the subfigure box. The old default was a fixed `5cm`, which
		-- ignored the box it sat in: two subfigures declared at 0.45 each
		-- still rendered at whatever 5cm happened to be. Editable, so `5cm`
		-- is still one word away when a fixed size is what you want.
		i(base, '\\linewidth'),
		t(']{'),
		i(base + 1, M.figure_path() .. '/'),
		t({ '}', '\\caption{' }),
		i(base + 2),
		t({ '}', '\\label{' }),
		i(base + 3, 'fig:'),
		t({ '}', '\\end{subfigure}' }),
	}
end

--- `<n>SFIG` -> n side-by-side subfigures inside one figure environment.
---
--- Two bugs kept this from ever expanding. subFigureNode returns a LIST of
--- nodes, and it was being `table.insert`ed whole, so `sn` received a list
--- of lists rather than a flat node list. And each block reused jump indices
--- 1..4, which collide once there is more than one.
---
--- Width is derived from the count rather than fixed at 0.333, which only
--- ever suited exactly three.
function M.subfigures(_, snip)
	local count = tonumber(snip.captures[1]) or 2
	if count < 1 then count = 1 end
	local nodes = {}
	for j = 1, count do
		-- Four insert nodes per block, so `3SFIG` yields twelve distinct
		-- tabstops in reading order rather than three sets fighting over 1..4.
		for _, node in ipairs(subFigureNode(0.9 / count, (j - 1) * 4 + 1)) do
			nodes[#nodes + 1] = node
		end
		-- `\hfill` between blocks, nothing after the last. Without it the
		-- boxes are set as consecutive words and LaTeX spaces them by
		-- whatever is left over, which is what makes hand-written subfigures
		-- drift apart or wrap unexpectedly.
		nodes[#nodes + 1] = t(j < count and { '\\hfill', '' } or { '' })
	end
	return sn(nil, nodes)
end

--- The figure folder for the current document, relative to it, for use as a
--- snippet default. `FIG` used to hardcode `../images`, which is right for a
--- project whose sources sit one level below the images and wrong for every
--- other layout -- a broken path on every figure, in a snippet that looked
--- like it worked.
---
--- Resolves against `figure_folders` (the same option the figures completion
--- source uses), preferring one that exists on disk so the default matches
--- reality rather than the first name in the list.
---@return string
function M.figure_path()
  local ok, ntex = pcall(require, "noethervim-tex")
  local folders = ok and ntex.config and ntex.config.figure_folders
  if type(folders) == "function" then folders = folders() end
  if type(folders) == "string" then folders = { folders } end
  folders = folders or { "figures", "images" }

  local base = vim.fn.expand("%:p:h")
  -- Prefer a folder that is actually there, checking beside the document and
  -- one level up, which are the two layouts worth guessing between.
  for _, folder in ipairs(folders) do
    for _, prefix in ipairs({ "", "../" }) do
      local rel = prefix .. folder
      if vim.fn.isdirectory(vim.fs.normalize(base .. "/" .. rel)) == 1 then
        return rel
      end
    end
  end
  return folders[1] or "images"
end

return M
