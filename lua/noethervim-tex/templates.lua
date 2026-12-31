-- Making templates: open one to edit, start a new one, or turn the current
-- document into one. Listing them and filling a document from one live in
-- noethervim-tex.preamble.
--
-- Nothing here writes a file. Each command opens the template as a buffer
-- with unsaved text in it, so `:w` keeps it and `:q!` drops it.

local preamble = require("noethervim-tex.preamble")

local M = {}

local DESCRIBE = "% Describe this template here"

local HELP = {
  "%",
  "% The first line above is what the menu shows. In the text below:",
  "%   <<title>>     a field to fill in; name it as you like, and a repeat follows the first",
  "%   <<author>>    filled in for you when `preamble.vars` has that name",
  "%   <<date>>      today's date, and <<year>> the year",
  "%   <<cursor>>    where you start writing",
  "%   \\input{name}  a preamble fragment; type @ at the start of a line to pick one",
  "% These comments, down to the first line of LaTeX, stay out of documents.",
}

local function warn(msg)
  vim.notify("noethervim-tex: " .. msg, vim.log.levels.WARN)
end

--- Where a new template goes: `templates/` in the first library folder,
--- whether or not it exists yet.
---@return string?
function M.dir()
  for _, entry in ipairs(preamble.config().folders) do
    local path = vim.fs.normalize(vim.fn.expand(entry))
    if preamble._is_absolute(path) then return (path:gsub("/+$", "")) .. "/templates" end
  end
end

--- A file name from what was typed: no extension, no directories, no spaces.
---@return string? name nil when nothing usable is left
function M.clean_name(name)
  name = vim.trim(name or ""):gsub("%.tex$", ""):gsub("[/\\]", "-"):gsub("%s+", "-")
  if name:match("^[%.%-]*$") then return nil end
  return name
end

local function has_text(path)
  local stat = vim.uv.fs_stat(path)
  return stat ~= nil and stat.size > 0
end

--- Open `path` and, when `lines` is given, put them in it unsaved. Unsaved
--- changes in it already are never replaced, nor is a file with text in it
--- unless `replace` says so: it is then only opened.
---@return boolean? filled nil when the file could not be opened
local function open(path, lines, replace)
  local keep = lines and has_text(path) and not replace
  local ok, err = pcall(vim.cmd.edit, vim.fn.fnameescape(path))
  if not ok then return warn((tostring(err):gsub("^.-(E%d+)", "%1"))) end
  local bufnr = vim.api.nvim_get_current_buf()
  preamble.clear_hint(bufnr)
  -- The library folder may not exist until the first template is saved.
  vim.api.nvim_create_autocmd("BufWritePre", {
    buffer = bufnr,
    once = true,
    callback = function() vim.fn.mkdir(vim.fs.dirname(path), "p") end,
  })
  if not lines or keep or vim.bo[bufnr].modified then return false end
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, lines)
  -- On the description, so `C` rewrites it.
  vim.api.nvim_win_set_cursor(0, { 1, math.min(2, #lines[1]) })
  return true
end

---@return string[]
function M.skeleton()
  local lines = { DESCRIBE }
  vim.list_extend(lines, HELP)
  return vim.list_extend(lines, {
    "\\documentclass{article}",
    "",
    "\\title{<<title>>}",
    "\\author{<<author>>}",
    "\\date{\\today}",
    "",
    "\\begin{document}",
    "\\maketitle",
    "",
    "<<cursor>>",
    "",
    "\\end{document}",
  })
end

-- ── A document made into a template ────────────────────────────────────

local STRUCTURE = {
  maketitle = true, tableofcontents = true, listoffigures = true, listoftables = true,
  newpage = true, clearpage = true, cleardoublepage = true,
  frontmatter = true, mainmatter = true, backmatter = true, appendix = true,
  printbibliography = true, printindex = true, bibliography = true, bibliographystyle = true,
  pagestyle = true, thispagestyle = true, titlepage = true,
}

--- A body line that is layout rather than writing: `\maketitle`,
--- `\printbibliography[...]`, `\frame{\titlepage}`, or blank.
local function is_structure(line)
  line = vim.trim(preamble._strip_comment(line))
  if line == "" or line:match("^\\frame%s*{%s*\\titlepage%s*}$") then return true end
  local name, rest = line:match("^\\(%a+)%s*(.-)$")
  if not name or not STRUCTURE[name] then return false end
  rest = rest:gsub("^%b[]", ""):gsub("^%s*%b{}", "")
  return rest == ""
end

--- The body with its writing taken out: the layout lines it opens and closes
--- with stay, and `<<cursor>>` stands for everything between them.
local function empty_body(body)
  local first, last = 1, #body
  while first <= #body and is_structure(body[first]) do first = first + 1 end
  while last >= first and is_structure(body[last]) do last = last - 1 end
  local out = {}
  local function keep(from, to)
    for i = from, to do
      local blank = not preamble._strip_comment(body[i]):match("%S")
      if not blank then out[#out + 1] = body[i] end
    end
  end
  keep(1, first - 1)
  vim.list_extend(out, { "", "<<cursor>>", "" })
  keep(last + 1, #body)
  return out
end

local DECLARATIONS = {
  bfseries = true, itshape = true, scshape = true, slshape = true, sffamily = true, rmfamily = true,
  ttfamily = true, normalfont = true, large = true, Large = true, LARGE = true, huge = true,
  Huge = true, centering = true,
}

--- `arg` with its words replaced by `new`, keeping styling that wraps all of
--- it: `\textbf{X}`, `\begin{huge}X\end{huge}`, `\bfseries X`. Nil when there
--- are no words, as in `\author{\documentauthor}`.
local function restyle(arg, new)
  local lead, core, trail = arg:match("^(%s*)(.-)(%s*)$")
  if core == "" or core:match("^\\%a+$") then return nil end
  local function inside(open_with, inner, close_with)
    local styled = restyle(inner, new)
    return styled and (lead .. open_with .. styled .. close_with .. trail)
  end
  local env = core:match("^\\begin%s*{([^{}]+)}")
  if env then
    local a, inner, b = core:match("^(\\begin%s*%b{})(.*)(\\end%s*%b{})$")
    if a and b:match("{([^{}]+)}") == env then return inside(a, inner, b) end
  end
  local command, group = core:match("^(\\?%a*%s*)(%b{})$")
  if command and (command == "" or command:sub(1, 1) == "\\") then
    return inside(command .. "{", group:sub(2, -2), "}")
  end
  local declaration, rest = core:match("^\\(%a+)%s+(.+)$")
  if declaration and DECLARATIONS[declaration] then return inside("\\" .. declaration .. " ", rest, "") end
  return lead .. new .. trail
end

--- `text` with everything that only looks like code blanked out, position by
--- position: comments, escaped braces, and the bodies of macro definitions.
local function mask(text)
  local lines = vim.split(text, "\n", { plain = true })
  for i, line in ipairs(lines) do
    local code = preamble._strip_comment(line)
    lines[i] = code .. (" "):rep(#line - #code)
  end
  local blank = function(m) return (m:gsub("[^\n]", " ")) end
  local out = table.concat(lines, "\n"):gsub("\\[{}]", "  ")
  for _, definer in ipairs({ "newcommand", "renewcommand", "providecommand", "DeclareRobustCommand" }) do
    for _, args in ipairs({ "", "%s*%b[]", "%s*%b[]%s*%b[]" }) do
      out = out:gsub("\\" .. definer .. "%*?%s*%b{}" .. args .. "%s*%b{}", blank)
      out = out:gsub("\\" .. definer .. "%*?%s*\\%a+" .. args .. "%s*%b{}", blank)
    end
  end
  return out
end

--- Rewrite the argument of every `command` (`\title{X}`, `\title[S]{X}`,
--- `\def\title{X}`) with `change`, which gets the argument and returns the
--- new one, or nil to leave it. A short form in brackets goes: it is the
--- old document's.
local function each_argument(text, command, change)
  local from = 1
  while true do
    local masked = mask(text)
    local s, name_end = masked:find("\\" .. command .. "%f[%A]", from)
    if not s then return text end
    local short, open_at, close_at = masked:match("^%s*()%b[]%s*()%b{}()", name_end + 1)
    if not short then open_at, close_at = masked:match("^%s*()%b{}()", name_end + 1) end
    from = name_end + 1
    if open_at then
      -- A comment inside the argument would swallow its closing brace.
      local arg = vim.trim(masked:sub(open_at + 1, close_at - 2)) ~= ""
        and (text:sub(open_at + 1, close_at - 2):gsub("[^\n]+", preamble._strip_comment))
      local new = arg and not arg:find("<<", 1, true) and change(arg)
      if new then
        local head = text:sub(1, name_end) .. "{" .. new .. "}"
        text = head .. text:sub(close_at)
        from = #head + 1
      end
    end
  end
end

--- Values of `preamble.vars` found in `text`, back to their placeholders:
--- whole words only, and the longest first, since one may hold another.
local function restore_vars(text)
  local values = {}
  for key, value in pairs(preamble.config().vars) do
    if type(value) == "string" and #value > 3 then values[#values + 1] = { key = key, value = value } end
  end
  table.sort(values, function(a, b)
    if #a.value ~= #b.value then return #a.value > #b.value end
    return a.key < b.key
  end)
  for _, v in ipairs(values) do
    local pattern = vim.pesc(v.value)
    if v.value:match("^%w") then pattern = "%f[%w]" .. pattern end
    if v.value:match("%w$") then pattern = pattern .. "%f[%W]" end
    text = text:gsub(pattern, function() return "<<" .. v.key .. ">>" end)
  end
  return text
end

local function same_text(a, b)
  local one, two = preamble._read_body(a), preamble._read_body(b)
  return one ~= nil and two ~= nil and table.concat(one, "\n") == table.concat(two, "\n")
end

--- The template a document would make. The title, author and any value in
--- `preamble.vars` become placeholders, a typed date becomes `\today`, a fragment copied or pasted from the
--- library becomes `\input{name}` again, and the writing is taken out.
---@return string[]? lines nil when the buffer is not a whole document
---@return string[] notes what the reader should look at
function M.from_document(bufnr)
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local class = preamble.document_class(lines)
  if not class or class == "subfiles" then return nil, {} end

  -- What shares a line with \begin{document} or \end{document} gets its own.
  local before, body, state = {}, {}, "before"
  for _, line in ipairs(lines) do
    local code = preamble._strip_comment(line)
    if state == "before" then
      local s, e = code:find("\\begin%s*{document}")
      if s then
        if code:sub(1, s - 1):match("%S") then before[#before + 1] = line:sub(1, s - 1) end
        state, line = "body", line:sub(e + 1)
        code = preamble._strip_comment(line)
      else
        before[#before + 1] = line
      end
    end
    if state == "body" then
      local s = code:find("\\end%s*{document}")
      body[#body + 1] = s and line:sub(1, s - 1) or line
      if s then break end
    end
  end
  if state == "before" then return nil, {} end

  local library = {}
  for _, folder in ipairs(preamble.folders(bufnr)) do
    if folder.origin == "library" then
      for _, path in ipairs(vim.fn.globpath(folder.path, "*.tex", true, true)) do
        local fragment = (vim.fs.basename(path):gsub("%.tex$", ""))
        library[fragment] = library[fragment] or path
      end
    end
  end
  local root = preamble.root(bufnr)

  local out, notes = { DESCRIBE }, {}
  local magic, head = {}, {}
  local in_header, skipping = true, nil
  for _, line in ipairs(before) do
    local began = line:match("^%s*%%+%s*preamble:begin%s+(%S+)")
    if skipping then
      if line:match("^%s*%%+%s*preamble:end%s+(%S+)") == skipping then skipping = nil end
    elseif began and library[began] then
      in_header, skipping = false, began
      head[#head + 1] = ("\\input{%s}"):format(began)
    elseif in_header and (line:match("^%s*%%") or not line:match("%S")) then
      if line:match("^%s*%%%s*!") and not line:lower():match("tex%s+root") then
        magic[#magic + 1] = line
      end
    else
      in_header = false
      local lead, path, tail = line:match("^(%s*)\\input%s*{%s*([^}]-)%s*}(.*)$")
      if path then
        local base = (vim.fs.basename(path):gsub("%.tex$", ""))
        local file = preamble._is_absolute(path) and path or (root .. "/" .. path)
        if not file:match("%.tex$") then file = file .. ".tex" end
        if library[base] then
          line = ("%s\\input{%s}%s"):format(lead, base, tail)
          if vim.uv.fs_stat(file) and not same_text(file, library[base]) then
            notes[#notes + 1] = ("this project's %s differs from your library's, which is the one the template uses")
              :format(base)
          end
        elseif not preamble._is_absolute(path) then
          notes[#notes + 1] = ("\\input{%s} is this project's own file, so a new document will not have it")
            :format(path)
        end
      end
      head[#head + 1] = line
    end
  end
  if skipping then
    return nil, { ("the `%% preamble:begin %s` line has no matching end"):format(skipping) }
  end

  local text = restore_vars(table.concat(head, "\n"))
  text = each_argument(text, "title", function(arg) return restyle(arg, "<<title>>") end)
  text = each_argument(text, "author", function(arg) return restyle(arg, "<<author>>") end)
  -- A date typed by hand is that document's; the next one wants its own.
  text = each_argument(text, "date", function(arg) return not arg:find("\\", 1, true) and "\\today" or nil end)

  vim.list_extend(out, magic)
  vim.list_extend(out, vim.split(text, "\n", { plain = true }))
  out[#out + 1] = "\\begin{document}"
  vim.list_extend(out, empty_body(body))
  out[#out + 1] = "\\end{document}"
  return out, notes
end

-- ── Commands ───────────────────────────────────────────────────────────

local function ask_name(prompt, default, on_name)
  vim.ui.input({ prompt = prompt, default = default }, function(answer)
    if not answer then return end
    local name = M.clean_name(answer)
    if name then on_name(name) end
  end)
end

local function no_library()
  warn("no library folder to keep templates in: add an absolute path to `preamble.folders`.")
end

--- A template's text for a copy of it. A built-in one gets the comments that
--- explain the fields, below its description.
local function copy_of(template)
  local lines = vim.fn.readfile(template.path)
  if template.origin ~= "built-in" then return lines end
  local out = { lines[1] }
  vim.list_extend(out, HELP)
  return vim.list_extend(out, lines, 2)
end

--- Open one template of the list. A built-in one opens as your copy of it.
---@param template noethervim_tex.Template
function M.open(template)
  if template.origin ~= "built-in" then return open(template.path) end
  local dir = M.dir()
  if not dir then return no_library() end
  if open(dir .. "/" .. template.name .. ".tex", copy_of(template)) then
    vim.notify(("noethervim-tex: your own copy of %s. :w keeps it, and it then replaces the built-in one.")
      :format(template.name))
  end
end

local function find(templates, name)
  for _, template in ipairs(templates) do
    if template.name == name then return template end
  end
end

---@param from? noethervim_tex.Template what to copy; a short example when nil
local function create(name, from)
  local dir = M.dir()
  if not dir then return no_library() end
  -- A name that is taken opens what has it.
  local taken = find(preamble.templates(vim.api.nvim_get_current_buf()), name)
  if taken then
    M.open(taken)
    return vim.notify(("noethervim-tex: there is a template named %s already; this is it."):format(name))
  end
  local filled = open(dir .. "/" .. name .. ".tex", from and copy_of(from) or M.skeleton())
  if filled then
    vim.notify(("noethervim-tex: new template %s%s. :w keeps it, and :NoetherTexNew then lists it.")
      :format(name, from and (", a copy of " .. from.name) or ""))
  elseif filled == false then
    vim.notify(("noethervim-tex: there is a template named %s already; this is it."):format(name))
  end
end

local function ask_new() ask_name("Name of the new template: ", nil, create) end

--- Start a template from another, under a name of its own.
---@param template noethervim_tex.Template
function M.copy(template)
  ask_name(("Copy %s to a template named: "):format(template.name), nil,
    function(name) create(name, template) end)
end

--- What the template pickers' keys do. `false` is the "new template" row.
---@return noethervim_tex.PickKey[]
function M.keys()
  return {
    { lhs = "<c-e>", desc = "edit", run = function(template)
      if template then M.open(template) else ask_new() end
    end },
    { lhs = "<c-y>", desc = "copy", run = function(template)
      if template then M.copy(template) else ask_new() end
    end },
  }
end

--- Edit the template called `name`, starting it when there is none. Without
--- a name, pick one.
---@param name? string
function M.edit(name)
  local templates = preamble.templates(vim.api.nvim_get_current_buf())
  if name and name ~= "" then
    local clean = M.clean_name(name)
    if not clean then return warn(("%s cannot be a template's name"):format(name)) end
    local template = find(templates, name) or find(templates, clean)
    if template then return M.open(template) end
    return create(clean)
  end

  local items = { {
    name = "new template",
    detail = "start one from a short example",
    value = false,
    preview = { text = table.concat(M.skeleton(), "\n"), ft = "tex" },
  } }
  vim.list_extend(items, preamble.template_items(templates, function(template)
    return vim.fn.readfile(template.path)
  end))
  preamble.pick("Edit a template", items, function(template)
    if template then return M.open(template) end
    ask_new()
  end, { confirm = "edit", keys = M.keys() })
end

--- Open a template made from the current document.
---@param name? string asked for when nil or empty
function M.save(name)
  local bufnr = vim.api.nvim_get_current_buf()
  local dir = M.dir()
  if not dir then return no_library() end
  local probe, problems = M.from_document(bufnr)
  if not probe then
    return warn(problems[1] or "this is not a whole document. A template is made from the main file, "
      .. "the one with \\documentclass and \\begin{document}.")
  end

  local function save(clean)
    local mine = find(preamble.templates(bufnr), clean)
    local path = mine and mine.origin == "library" and mine.path or (dir .. "/" .. clean .. ".tex")
    local here = vim.uv.fs_realpath(vim.api.nvim_buf_get_name(bufnr))
    if here and here == vim.uv.fs_realpath(path) then
      return warn("this file is already that template; :w saves it.")
    end
    local lines, notes = M.from_document(bufnr)
    local exists = has_text(path)
    if not lines then return end
    local filled = open(path, lines, true)
    if filled == nil then return end
    if not filled then
      return warn(("template %s is open with unsaved changes, so it was left alone. Save or drop them, then try again.")
        :format(clean))
    end
    table.insert(notes, 1, exists
      and ("template %s exists already: this is the new version, unsaved. :w replaces the old one, u brings it back.")
        :format(clean)
      or ("template %s, made from your document. Describe it in the first line; :w keeps it."):format(clean))
    vim.notify("noethervim-tex: " .. table.concat(notes, "\n"))
  end

  if name and name ~= "" then
    local clean = M.clean_name(name)
    if not clean then return warn(("%s cannot be a template's name"):format(name)) end
    return save(clean)
  end
  local file = vim.api.nvim_buf_get_name(bufnr)
  ask_name("Save as a template named: ", M.clean_name(vim.fn.fnamemodify(file, ":t:r")), save)
end

return M
