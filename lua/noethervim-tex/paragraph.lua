--- Writing-paragraph text object for LaTeX.
---
--- Vim's `ip` is delimited by blank lines and nothing else, which is the wrong
--- notion of "paragraph" in a tex document. Display math, list environments
--- and theorem bodies are routinely written with no blank line around them, so
--- `vip` on a line of writing swallows the equation below it and the writing
--- after that -- three unrelated things, one selection.
---
--- This object breaks on structure as well as on blank lines. A paragraph is a
--- maximal run of consecutive lines that does not cross:
---
---   • a blank line                    (as before)
---   • `\[`, `\]`, `$$`                display-math delimiters
---   • `\begin{...}`, `\end{...}`      any environment boundary
---   • `\section{...}` and family      part … subparagraph, starred or not
---   • `\item`                         which *opens* a paragraph rather than
---                                     ending one, so the item's own text is
---                                     included and the next `\item` ends it
---
--- Falling out of that definition: with the cursor inside `align*` the object
--- is the math body (the `\begin`/`\end` lines bound it), and inside `itemize`
--- it is one item. Both are what you want and neither needed a special case.
---
--- Boundaries are recognised line-wise, anchored at the first non-blank
--- character. `text \[` on one shared line is not seen as a boundary; in
--- practice display math opens its own line, and keeping the test line-wise
--- keeps the object linewise and predictable.
---
--- Install: `require("noethervim-tex").setup({ paragraph = { ... } })`.
---
--- Bound to `ig`/`ag`. With `override_paragraph` the two objects trade keys:
--- `ip`/`ap` become the structural paragraph and `ig`/`ag` become the plain
--- blank-line one, so whichever notion you want is a keystroke away and
--- neither key is a duplicate of the other. See `M.defaults` for the options.

local M = {}

--- Default options, merged with whatever `setup()` is handed.
M.defaults = {
  enabled = true,

  --- Letter the objects are bound under, as `i<key>` / `a<key>`. `g` for
  --- paraGraph: free in mini.ai's builtin set, free in vimtex's (which uses
  --- c, d, e, $ and P), and not a search modifier (mini.ai takes n and N).
  key = "g",

  --- Move the structural paragraph onto `ip`/`ap`, and the plain blank-line
  --- paragraph it displaces onto `i<key>`/`a<key>`. Off by default because
  --- shadowing a builtin text object is the reader's call, not the plugin's --
  --- but it is the whole point of the feature, so turn it on if `vip` is the
  --- motion your hands already know.
  ---
  --- `iP`/`aP` is deliberately not used for the displaced object: in a vimtex
  --- buffer that is already the section text object.
  override_paragraph = false,

  --- Which environments break a paragraph. `"all"` treats every
  --- `\begin{...}` / `\end{...}` as a boundary, which is the useful default:
  --- math, lists and theorem bodies all want it and the rule is one sentence
  --- long. A list of names (`{ "align", "itemize" }`) restricts it to those,
  --- starred variants included.
  environments = "all",

  --- `\item` opens a new paragraph.
  items = true,

  --- Sectioning commands break a paragraph.
  sections = true,
}

--- Resolved options, filled by `setup()`.
local opts = vim.deepcopy(M.defaults)

--- Compiled boundary patterns, rebuilt whenever `setup()` runs. Matched
--- against the line with leading whitespace already stripped.
local pats = { stop = {}, open = {} }

local SECTIONING = {
  "part", "chapter", "section", "subsection", "subsubsection",
  "paragraph", "subparagraph",
}

local function compile()
  local stop, open = {}, {}

  -- Display math. `\[`, `\]` and `$$`; `%[` and `%]` are the escaped forms.
  stop[#stop + 1] = "^\\%["
  stop[#stop + 1] = "^\\%]"
  stop[#stop + 1] = "^%$%$"

  if opts.environments == "all" then
    stop[#stop + 1] = "^\\begin%s*{"
    stop[#stop + 1] = "^\\end%s*{"
  elseif type(opts.environments) == "table" then
    for _, name in ipairs(opts.environments) do
      local esc = vim.pesc(name)
      stop[#stop + 1] = "^\\begin%s*{" .. esc .. "%*?}"
      stop[#stop + 1] = "^\\end%s*{" .. esc .. "%*?}"
    end
  end

  if opts.sections then
    for _, name in ipairs(SECTIONING) do
      -- Requiring the argument bracket is what separates `\section{Foo}` and
      -- `\section*[Short]{Foo}` from a macro that merely starts with the same
      -- letters. A `%f[%W]` frontier cannot do it: after the optional `*` the
      -- preceding character is already non-word, so the frontier never fires.
      stop[#stop + 1] = "^\\" .. name .. "%*?%s*[%[{]"
    end
  end

  if opts.items then
    open[#open + 1] = "^\\item%f[%W]"
  end

  pats.stop, pats.open = stop, open
end

-- ── Block detection ──────────────────────────────────────────────────

--- One of `"blank"`, `"stop"`, `"open"` or `"text"`.
local function classify(line, plain)
  if line:match("^%s*$") then return "blank" end
  -- `plain` is the Vim rule: blank lines delimit, nothing else does. It backs
  -- the companion object that keeps the builtin behaviour reachable once the
  -- structural one has taken over `ip`.
  if plain then return "text" end
  local body = line:match("^%s*(.-)%s*$")
  for _, p in ipairs(pats.open) do
    if body:find(p) then return "open" end
  end
  for _, p in ipairs(pats.stop) do
    if body:find(p) then return "stop" end
  end
  return "text"
end

--- First and last line (1-based, inclusive) of the paragraph containing
--- `lnum`, for `ai_type` `"i"` or `"a"`. With `plain`, only blank lines
--- delimit -- Vim's own notion of a paragraph.
---
--- A boundary line is its own single-line paragraph, and a run of blank lines
--- is one too. That keeps the object total -- it never fails to answer -- and
--- means `vip` on `\begin{align*}` selects that line rather than beeping. Use
--- vimtex's `ie`/`ae` to take the environment as a whole.
local function block(lnum, ai_type, plain)
  local buf   = vim.api.nvim_get_current_buf()
  local total = vim.api.nvim_buf_line_count(buf)

  local function class(n)
    if n < 1 or n > total then return nil end
    return classify(vim.api.nvim_buf_get_lines(buf, n - 1, n, false)[1] or "", plain)
  end

  local here = class(lnum)
  local first, last = lnum, lnum

  if here == "stop" then
    -- Single-line block; nothing to extend.
  elseif here == "blank" then
    while class(first - 1) == "blank" do first = first - 1 end
    while class(last  + 1) == "blank" do last  = last  + 1 end
  else
    -- An `open` line is already the top of its block, so only a `text` line
    -- looks upward -- and it stops *on* the `\item` that introduced it.
    if here == "text" then
      while true do
        local above = class(first - 1)
        if above == "text" then
          first = first - 1
        elseif above == "open" then
          first = first - 1
          break
        else
          break
        end
      end
    end
    while class(last + 1) == "text" do last = last + 1 end
  end

  if ai_type == "a" then
    -- Same rule as builtin `ap`: take the blank lines that follow, or the
    -- ones that precede when the block runs to the end of a section.
    local grown = last
    while class(grown + 1) == "blank" do grown = grown + 1 end
    if grown > last then
      last = grown
    else
      while class(first - 1) == "blank" do first = first - 1 end
    end
  end

  return first, last
end

-- ── Wiring ───────────────────────────────────────────────────────────

--- mini.ai textobject spec for the structural object (`plain = false`) or the
--- blank-line one (`plain = true`). Called with `("a"|"i", id, opts)` and
--- returns a linewise region; see |MiniAi-textobject-specification|.
local function miniai_spec(plain)
  return function(ai_type)
    local lnum = vim.api.nvim_win_get_cursor(0)[1]
    local first, last = block(lnum, ai_type, plain)
    local text = vim.api.nvim_buf_get_lines(0, last - 1, last, false)[1] or ""
    return {
      from     = { line = first, col = 1 },
      to       = { line = last,  col = math.max(#text, 1) },
      vis_mode = "V",
    }
  end
end

--- Fallback for setups without mini.ai: select the block directly. Entering
--- linewise Visual from an operator-pending mapping is what hands the operator
--- its range, so this serves `x` and `o` mode alike.
local function select_block(ai_type, plain)
  local lnum = vim.api.nvim_win_get_cursor(0)[1]
  local first, last = block(lnum, ai_type, plain)
  vim.cmd(("noautocmd normal! %dGV%dG"):format(first, last))
end

--- Which key carries which of the two objects.
---
--- Without the override the plugin owns one key and leaves `ip` to Vim. With
--- it, `ip` becomes the structural object and the plugin's own key picks up
--- the blank-line paragraph that `ip` no longer provides -- so both notions
--- stay reachable, the two keys never duplicate each other, and vimtex's
--- `iP`/`aP` (sections) is not disturbed either way.
local function bindings()
  if opts.override_paragraph and opts.key ~= "p" then
    return {
      { key = "p",      plain = false, label = "writing paragraph" },
      { key = opts.key, plain = true,  label = "paragraph (blank-line)" },
    }
  end
  return { { key = opts.key, plain = false, label = "writing paragraph" } }
end

local function attach(buf)
  local binds = bindings()

  -- `package.loaded` first so an already-loaded mini.ai costs nothing to
  -- detect. The `require` behind it is a genuine load, which is what we want:
  -- mini.ai lazy-loads on BufReadPost and so is absent for a scratch buffer
  -- that was given `filetype=tex` by hand, and the object should work there
  -- too. Where mini.ai is not installed at all the require simply fails.
  if package.loaded["mini.ai"] or pcall(require, "mini.ai") then
    -- mini.ai owns `a` and `i` outright and dispatches the following letter
    -- itself, so a buffer-local `ip` mapping would never be reached. Its
    -- buffer-local config table is the supported way in, and extending the
    -- existing one leaves any other per-buffer textobject in place.
    local cfg    = vim.b[buf].miniai_config or {}
    local custom = cfg.custom_textobjects or {}
    for _, b in ipairs(binds) do custom[b.key] = miniai_spec(b.plain) end
    cfg.custom_textobjects = custom
    -- Reassigned rather than mutated in place: `vim.b` hands back a copy, so
    -- the changes above are not visible until the table is written back.
    vim.b[buf].miniai_config = cfg
  else
    for _, b in ipairs(binds) do
      for _, ai_type in ipairs({ "i", "a" }) do
        vim.keymap.set({ "x", "o" }, ai_type .. b.key,
          function() select_block(ai_type, b.plain) end, {
            buffer = buf,
            silent = true,
            desc   = (ai_type == "i" and "inner " or "around ") .. b.label,
          })
      end
    end
  end
end

function M.setup(user_opts)
  opts = vim.tbl_extend("force", vim.deepcopy(M.defaults), user_opts or {})
  if not opts.enabled then return end
  compile()

  vim.api.nvim_create_autocmd("FileType", {
    group    = vim.api.nvim_create_augroup("noethervim_tex_paragraph", { clear = true }),
    pattern  = { "tex", "latex", "plaintex" },
    callback = function(ev) attach(ev.buf) end,
  })

  -- Apply to tex buffers already open when setup() runs, matching the way
  -- treesitter_textobjects.lua retro-fits its keymaps.
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    local ft = vim.bo[buf].filetype
    if ft == "tex" or ft == "latex" or ft == "plaintex" then attach(buf) end
  end
end

--- Exposed for tests and for anyone wanting the boundaries without the
--- selection.
M._block = block

return M
