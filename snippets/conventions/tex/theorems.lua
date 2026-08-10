--- Theorem-family snippets, in the two-argument form.
---
--- Split out of environments.lua because these are the ones that do not
--- work in a document whose preamble you have never seen. They emit
--- `\\begin{defn}{label}{Name}` plus an `\\index{}` entry, which needs the
--- amsthm declarations `:thmset` writes -- `defn` is not a LaTeX
--- environment and the two-argument signature is a local convention.
---
--- Loaded only when `snippets.conventions = true`. See the write-up at
--- https://nathanaelsrawley.com/noethervim/guides/latex-setup/

---@diagnostic disable: undefined-global, unused-local
-- ========================================================================
--   ______   ___ __ __       _________  ____ ____  ____   ___ ______  _____
-- |      | /  _|  |  |     / ___|    \|    |    \|    \ /  _|      |/ ___/
-- |      |/  [_|  |  |    (   \_|  _  ||  ||  o  |  o  /  [_|      (   \_
-- |_|  |_|    _|_   _|     \__  |  |  ||  ||   _/|   _|    _|_|  |_|\__  |
--   |  | |   [_|     |     /  \ |  |  ||  ||  |  |  | |   [_  |  |  /  \ |
--   |  | |     |  |  |     \    |  |  ||  ||  |  |  | |     | |  |  \    |
--   |__| |_____|__|__|      \___|__|__|____|__|  |__| |_____| |__|   \___|
-- ========================================================================
-- Abbreviations used in this article and the LuaSnip docs
local ls = require("luasnip")
local s = ls.snippet
local sn = ls.snippet_node
local t = ls.text_node
local i = ls.insert_node
local f = ls.function_node
local d = ls.dynamic_node
local fmt = require("luasnip.extras.fmt").fmt
local fmta = require("luasnip.extras.fmt").fmta
local rep = require("luasnip.extras").rep
local line_begin = require("luasnip.extras.expand_conditions").line_begin
local helper = require('noethervim-tex.luasnip_helper')
local get_visual = helper.get_visual_node
local get_visual_insert = helper.get_visual_insert_node
local tex_utils = helper.tex_utils

-- NOTE: For Debugging Purposes
---@diagnostic disable-next-line: unused-function
local function serialize(tabl)
  local serializedValues = {}
  local value, serializedValue
  for entry=1,#tabl do
    value = tabl[entry]
    serializedValue = type(value)=='table' and serialize(value) or value
    table.insert(serializedValues, serializedValue)
  end
  return string.format("{ %s }", table.concat(serializedValues, ', ') )
end


-- ┌───────────────────────────────┐
-- │ For Further Inspiration, see: │
-- └───────────────────────────────┘
-- https://castel.dev/post/lecture-notes-1/

-- capitalize title and remove white space
local function makeTitle(args, parent)
	return sn(nil,{ i(1,helper.titlecase(parent.snippet.captures[1]):match('^%s*(.*%S)') or 'Environment Title')})
end


-- make first word capitalized except the first, delete white space, preserve Roman
-- numbers capitalization
local function makeTitleRef(args, parent)
	local label_text =  helper.makeRefTag(parent.snippet.captures[1])
	-- if label_text == '' or l then
	-- 	return 'label'
	-- end
	return sn(nil, {i(1, label_text)})
end

-- to not repeat between many environments
local regTrigger = '([:%w-\'%$%(%)%[%]%s,]*)'

return {
		s(
			{ trig = ':thm%s?' .. regTrigger, regTrig = true, wordTrig= false, name = 'Create Theorem', dscr = 'Create theorem with auto-generated tag and optional Proof Environment (and conceal label)' },
			fmta([[
			\begin{thm}{<>}{<>}
				<>
			\end{thm}

			<>
			]],
			{
				d(2, makeTitle), d(3, makeTitleRef),
				d(1, get_visual_insert),
				c(4, {
					sn( nil,
					{
					t({ '\\begin{Proof}', '\t' }),
						i(1),
					t({ '', '\\end{Proof}' })
					}),
					i(1)
				}),
			}
			)
		),
	--
	-- 	-- definition environment
		s(
			{ trig = ":defn%s?" .. regTrigger, regTrig = true, wordTrig= false, name = 'Create Definition', dscr = 'Create definition with auto-generated tag (and conceal label)' },
			fmta([[
				\index{<>}
				\begin{defn}{<>}{<>}
					<>
				\end{defn}

				<>
				]],
				{
					d(4, makeTitle),
					d(2, makeTitle), d(3, makeTitleRef),
					d(1, get_visual_insert),
					i(0),
				}
				)
			),
	--
	-- 	-- proposition environment
		s(
			{ trig = ":prop%s?" .. regTrigger, regTrig = true, wordTrig= false, name = 'Create Proposition', dscr = 'Create proposition with auto-generated tag and Proof environment (and conceal label)' },
			fmta([[
			\begin{prop}{<>}{<>}
				<>
			\end{prop}

			\begin{Proof}
				<>
			\end{Proof}
			]],
			{
				d(2, makeTitle), d(3, makeTitleRef),
				d(1, get_visual_insert),
				i(0),
			}
			)		),
	--
	-- 	-- corollary environment
		s(
			{ trig = ':cor%s?' .. regTrigger, regTrig = true, wordTrig= false, name = 'Create Corollary', dscr = 'Create corollary with auto-generated tag and Proof environment (and conceal label)' },
			fmta([[
			\begin{cor}{<>}{<>}
				<>
			\end{cor}

			\begin{Proof}
				<>
			\end{Proof}
			]],
			{
				d(2, makeTitle), d(3, makeTitleRef),
				i(1),
				i(0),
			}
			)		),


		-- lemma environment
		s(
			{ trig = ":lem%s?" .. regTrigger, regTrig = true, wordTrig= false, name = 'Create Lemma', dscr = 'Create lemma with auto-generated tag and Proof environment (and conceal label)' },
			fmta([[
			\begin{lem}{<>}{<>}
				<>
			\end{lem}

			\begin{Proof}
				<>
			\end{Proof}
			]],
			{
				d(2, makeTitle), d(3, makeTitleRef),
				d(1, get_visual_insert),
				i(0),
			}
			)		),

		-- example
		s(
			{trig = ':example%s?' .. regTrigger, regTrig=true, name='example environment'},
			fmta([[
			\begin{example}{<>}{<>}
				<>
			\end{example}
			]],
			{
				d(1, makeTitle), d(2, makeTitleRef),
				d(3, get_visual_insert),
			}
			)		),
		-- exercise
		s(
			{trig = ':exercise', regTrig=true, name='exercise environment'},
			fmta([[
			\begin{Exercise}[label=qu:<>]
			  \Question <>
			\end{Exercise}
			\begin{Answer}[ref={qu:<>}]
			  \Question
			\end{Answer}
			]],
			{
				i(1), i(0), rep(1)
			}),
			{
				condition = line_begin,
				show_condition = helper.at_line_start_tcolor,
			}
		),

		s(
			{ trig = ':box%s?' .. regTrigger, regTrig = true, wordTrig= false, name = 'Create TitledBox', dscr = 'Create a box with auto-generated tag ' },
			fmta([[
			\begin{titledBox}{<>}{<>}
				<>
			\end{titledBox}
			]],
			{
				d(2, makeTitle), d(3, makeTitleRef),
				d(1, get_visual_insert),
			}
			)
		),
}
