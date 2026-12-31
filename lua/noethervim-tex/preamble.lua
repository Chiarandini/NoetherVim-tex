-- Preamble fragments and document templates.
--
-- A fragment is a `.tex` file in a preamble folder. A template is a `.tex`
-- file in a library folder's `templates/` subfolder: the start of a whole
-- document, whose `\input{name}` lines name the fragments it is built from.
-- Content lives in fragments only, so a change to `packages.tex` reaches
-- every template that uses it. A few templates ship with the plugin; those
-- are whole documents with no fragments, and one of yours with the same name
-- replaces the shipped one.
--
-- `preamble.folders` holds two kinds of folder:
--
--   project  a relative entry, found by walking up from the document. Its
--            files travel with the document, so they are referenced with
--            `\input`.
--
--   library  an absolute entry. It is never referenced, because its path
--            exists on one machine only and a document that names it stops
--            compiling anywhere else. A library fragment is copied into the
--            project and referenced there ("vendor"), or pasted between two
--            marker lines ("inline").

local M = {}

--- How far up from the document to look for a project folder. A book keeps
--- its preamble at the root and its prose a level or two down; beyond that we
--- would start finding unrelated directories in the reader's home.
local WALK_LIMIT = 5

M.DEFAULT_FOLDERS = { "preamble", vim.fn.stdpath("config") .. "/preamble/" }
M.MODES = { vendor = true, inline = true }

local MARK_BEGIN = "%% preamble:begin %s"
local MARK_END = "%% preamble:end %s"
local META = { requires = true, class = true, engine = true }
local BOM = "^\239\187\191"

--- `<<title>>`, `<<due date>>`: a name starts with a letter or digit.
local PLACEHOLDER = "<<(%w[%w _%-]*)>>"

local BUILTIN_DIR = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h:h") .. "/templates"

--- Placeholders with a value on every machine; `preamble.vars` adds to them
--- and wins.
local STANDARD_VARS = {
  date = function() return os.date("%Y-%m-%d") end,
  year = function() return os.date("%Y") end,
}

function M.config()
  local ok, ntex = pcall(require, "noethervim-tex")
  local cfg = (ok and ntex.config and ntex.config.preamble) or {}
  return {
    folders = cfg.folders or M.DEFAULT_FOLDERS,
    mode = M.MODES[cfg.mode] and cfg.mode or "vendor",
    hint = cfg.hint ~= false,
    vars = cfg.vars or {},
    builtin_templates = cfg.builtin_templates ~= false,
  }
end

local function all_vars()
  return vim.tbl_extend("force", STANDARD_VARS, M.config().vars)
end

--- The mode a bang selects: the other one.
function M.flip(mode)
  return mode == "inline" and "vendor" or "inline"
end

local function is_absolute(path)
  return path:sub(1, 1) == "/" or path:match("^%a:[\\/]") ~= nil
end
M._is_absolute = is_absolute

--- Collapse symlinks so two paths that name the same file compare equal.
--- Without this, a project reached through a symlinked directory (`/tmp` on
--- macOS, an iCloud `Documents`, a symlinked checkout) has a root and a
--- fragment path that share no prefix.
local function canonical(path)
  return vim.uv.fs_realpath(path) or vim.fs.normalize(path)
end

local function is_under(path, dir)
  return vim.startswith(canonical(path), (canonical(dir):gsub("/+$", "")) .. "/")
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
M._relpath = relpath

--- `line` up to its first unescaped `%`.
local function strip_comment(line)
  local from = 1
  while true do
    local at = line:find("%", from, true)
    if not at then return line end
    if at == 1 or line:sub(at - 1, at - 1) ~= "\\" then return line:sub(1, at - 1) end
    from = at + 1
  end
end
M._strip_comment = strip_comment

local function class_of(line)
  line = strip_comment(line)
  return line:match("\\documentclass%s*%b[]%s*{%s*([^}]-)%s*}")
    or line:match("\\documentclass%s*{%s*([^}]-)%s*}")
end

---@return string?
function M.document_class(lines)
  for _, line in ipairs(lines) do
    local class = class_of(line)
    if class then return class end
  end
end

--- The engine a `%! TEX program = ...` magic comment names, if any.
---@return string?
function M.document_engine(lines)
  for i = 1, math.min(#lines, 10) do
    local engine = lines[i]:match("^%s*%%%s*!%s*[Tt][Ee][Xx]%s+[Pp][Rr][Oo][Gg][Rr][Aa][Mm]%s*=%s*(%w+)")
    if engine then return engine:lower() end
  end
end

--- The directory `\input` resolves against: the main file's, which is where
--- latexmk runs. VimTeX knows it for a multi-file project; without VimTeX a
--- `%! TEX root = main.tex` magic comment names it; failing both, the
--- document's own directory.
function M.root(bufnr)
  local ok, vimtex = pcall(vim.api.nvim_buf_get_var, bufnr, "vimtex")
  if ok and type(vimtex) == "table" and type(vimtex.root) == "string" and vimtex.root ~= "" then
    return vimtex.root
  end
  local doc = vim.api.nvim_buf_get_name(bufnr)
  local dir = doc ~= "" and vim.fn.fnamemodify(doc, ":p:h") or (vim.uv.cwd() or ".")
  for _, line in ipairs(vim.api.nvim_buf_get_lines(bufnr, 0, 10, false)) do
    local target = line:match("^%s*%%%s*!%s*[Tt][Ee][Xx]%s+[Rr][Oo][Oo][Tt]%s*=%s*(.-)%s*$")
    if target and target ~= "" then
      local path = is_absolute(target) and target or (dir .. "/" .. target)
      return vim.fn.fnamemodify(vim.fs.normalize(path), ":p:h")
    end
  end
  return dir
end

--- Folders to search, nearest first.
---@return { path: string, origin: "project"|"library" }[]
function M.folders(bufnr)
  local cfg = M.config()
  local doc = vim.api.nvim_buf_get_name(bufnr)
  local dir = doc ~= "" and vim.fn.fnamemodify(doc, ":p:h") or (vim.uv.cwd() or ".")

  local libraries = {}
  for _, entry in ipairs(cfg.folders) do
    local path = vim.fs.normalize(vim.fn.expand(entry))
    if is_absolute(path) and vim.fn.isdirectory(path) == 1 then
      libraries[canonical(path)] = true
    end
  end

  local out = {}
  for _, entry in ipairs(cfg.folders) do
    local path = vim.fs.normalize(vim.fn.expand(entry))
    if is_absolute(path) then
      if vim.fn.isdirectory(path) == 1 then
        out[#out + 1] = { path = path, origin = "library" }
      end
    else
      local at = dir
      for _ = 1, WALK_LIMIT do
        local candidate = at .. "/" .. path
        -- A document inside the config directory would otherwise find the
        -- library itself by walking up, and reference it.
        if vim.fn.isdirectory(candidate) == 1 and not libraries[canonical(candidate)] then
          out[#out + 1] = { path = vim.fs.normalize(candidate), origin = "project" }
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

--- Whether the buffer's file lives in a library folder. Editing a template
--- or a fragment of the library composes it, so `\input{name}` is the right
--- thing to write there.
function M.in_library(bufnr)
  local name = vim.api.nvim_buf_get_name(bufnr)
  if name == "" then return false end
  for _, folder in ipairs(M.folders(bufnr)) do
    if folder.origin == "library" and is_under(name, folder.path) then return true end
  end
  return false
end

local function tex_files(dir)
  local names = {}
  for entry, kind in vim.fs.dir(dir) do
    if entry:match("%.tex$") then
      local stat = kind == "link" and vim.uv.fs_stat(dir .. "/" .. entry)
      if kind == "file" or (stat and stat.type == "file") then
        names[#names + 1] = entry
      end
    end
  end
  table.sort(names)
  return names
end

--- A file's own header: its first comment line with words in it becomes the
--- description, and `requires:`, `class:` and `engine:` lines declare what
--- it needs. Decoration (box-drawing borders, rules) is skipped. Reading
--- stops at the first line of code.
---@return { desc: string?, requires: string[], class: string[], engine: string[] }
function M.header(path)
  local header = { requires = {}, class = {}, engine = {} }
  local file = io.open(path, "r")
  if not file then return header end
  for n = 1, 15 do
    local line = file:read("l")
    if not line then break end
    if n == 1 then line = line:gsub(BOM, "") end
    local text = line:match("^%s*%%+%s*(.-)%s*$")
    if not text then
      if line:match("%S") then break end
    elseif text ~= "" then
      local key, value = text:match("^(%a+):%s*(.+)$")
      if key and META[key:lower()] then
        for word in value:gmatch("[^,%s]+") do
          table.insert(header[key:lower()], word)
        end
      elseif not header.desc and text:match("%a") then
        header.desc = (text:gsub("^[^%w\\]+", ""):gsub("[^%w%.%)%]}]+$", ""))
      end
    end
  end
  file:close()
  return header
end

---@class noethervim_tex.Fragment
---@field name string
---@field path string
---@field origin "project"|"library"
---@field shadows? string origin of a same-named fragment this one hides

--- Every fragment across every folder, nearest first. A name found in an
--- earlier folder wins, so a project's `packages.tex` hides the library's
--- rather than the menu offering the same word twice with different meanings.
---@return noethervim_tex.Fragment[]
function M.fragments(bufnr)
  local seen, out = {}, {}
  for _, folder in ipairs(M.folders(bufnr)) do
    for _, entry in ipairs(tex_files(folder.path)) do
      local name = (entry:gsub("%.tex$", ""))
      if seen[name] then
        seen[name].shadows = seen[name].shadows or folder.origin
      else
        seen[name] = { name = name, path = folder.path .. "/" .. entry, origin = folder.origin }
        out[#out + 1] = seen[name]
      end
    end
  end
  return out
end

---@class noethervim_tex.Template
---@field name string
---@field path string
---@field origin "library"|"built-in"
---@field replaces? boolean a library template that hides a built-in one

--- Templates from every library folder's `templates/` subfolder, then the
--- ones that ship with the plugin.
---@return noethervim_tex.Template[]
function M.templates(bufnr)
  local seen, out = {}, {}
  local function add(dir, origin)
    if vim.fn.isdirectory(dir) == 0 then return end
    for _, entry in ipairs(tex_files(dir)) do
      local name = (entry:gsub("%.tex$", ""))
      if not seen[name] then
        seen[name] = { name = name, path = dir .. "/" .. entry, origin = origin }
        out[#out + 1] = seen[name]
      elseif origin == "built-in" then
        seen[name].replaces = true
      end
    end
  end
  for _, folder in ipairs(M.folders(bufnr)) do
    if folder.origin == "library" then add(folder.path .. "/templates", "library") end
  end
  if M.config().builtin_templates then add(BUILTIN_DIR, "built-in") end
  return out
end

--- Names already in the document: from marker lines, and from the basename of
--- every `\input` (so `\input{../shared/packages}` counts as `packages`).
---@return table<string, true>
function M.included(lines)
  local set = {}
  for _, raw in ipairs(lines) do
    local marked = raw:match("^%s*%%+%s*preamble:begin%s+(%S+)")
    if marked then set[marked] = true end
    for arg in strip_comment(raw):gmatch("\\input%s*{([^}]+)}") do
      set[(vim.fs.basename(vim.trim(arg)):gsub("%.tex$", ""))] = true
    end
  end
  return set
end

--- Every `\usepackage` / `\RequirePackage` load in `lines`, in order.
---@return { name: string, opts: table<string, true>, raw: string }[]
function M.packages(lines)
  local out = {}
  for _, raw in ipairs(lines) do
    local line = strip_comment(raw)
    for _, cmd in ipairs({ "\\usepackage", "\\RequirePackage" }) do
      local from = 1
      while true do
        local _, e = line:find(cmd, from, true)
        if not e then break end
        local rest = line:sub(e + 1)
        local opts = rest:match("^%s*(%b[])")
        if opts then rest = rest:sub(#rest:match("^%s*%b[]") + 1) end
        local names = rest:match("^%s*(%b{})")
        if names then
          local set = {}
          for opt in (opts or "[]"):sub(2, -2):gmatch("[^,]+") do
            opt = vim.trim(opt)
            if opt ~= "" then set[opt] = true end
          end
          for name in names:sub(2, -2):gmatch("[^,]+") do
            name = vim.trim(name)
            if name ~= "" then out[#out + 1] = { name = name, opts = set, raw = opts or "" } end
          end
        end
        from = e + 1
      end
    end
  end
  return out
end

--- Loads that LaTeX rejects with "Option clash": a package loaded again with
--- an option its first load did not have. A repeat load with no options, or
--- with a subset, is harmless and not reported.
---@return { name: string, first: string, again: string }[]
function M.clashes(lines)
  local first, out = {}, {}
  for _, load in ipairs(M.packages(lines)) do
    local prior = first[load.name]
    if not prior then
      first[load.name] = load
    else
      for opt in pairs(load.opts) do
        if not prior.opts[opt] then
          out[#out + 1] = { name = load.name, first = prior.raw, again = load.raw }
          break
        end
      end
    end
  end
  return out
end

--- The buffer above `\begin{document}`, plus one level of the project files
--- it `\input`s, so a clash against `\input{preamble/packages}` is seen.
function M.preamble_lines(bufnr)
  local out = {}
  for _, line in ipairs(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)) do
    if strip_comment(line):find("\\begin%s*{document}") then break end
    out[#out + 1] = line
  end
  local root = M.root(bufnr)
  local extra = {}
  for _, line in ipairs(out) do
    for arg in strip_comment(line):gmatch("\\input%s*{([^}]+)}") do
      arg = vim.trim(arg)
      local path = is_absolute(arg) and arg or (root .. "/" .. arg)
      if not path:match("%.tex$") then path = path .. ".tex" end
      local ok, read = pcall(vim.fn.readfile, path)
      if ok then vim.list_extend(extra, read) end
    end
  end
  return vim.list_extend(out, extra)
end

--- Whether a fragment belongs at `row0`. Three cases accept:
--- above `\begin{document}` in a file with `\documentclass` (a subfiles child
--- excepted, since its preamble is ignored), a preamble file of its own (named
--- like one, or living in a preamble folder), and a file with nothing else in
--- it yet. A chapter that is `\input` by a main file is none of these.
function M.accepts_fragment(bufnr, row0)
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local class, other_text = nil, false
  for i, raw in ipairs(lines) do
    local line = strip_comment(raw)
    if i - 1 <= row0 and line:find("\\begin%s*{document}") then return false end
    class = class or class_of(raw)
    if i - 1 ~= row0 and raw:match("%S") then other_text = true end
  end
  if class then return class ~= "subfiles" end
  if not other_text then return true end
  local name = vim.api.nvim_buf_get_name(bufnr)
  if name == "" then return false end
  if vim.fs.basename(name):lower():find("preamble", 1, true) then return true end
  for _, folder in ipairs(M.folders(bufnr)) do
    if is_under(name, folder.path) then return true end
  end
  return false
end

local function read_body(path)
  local ok, lines = pcall(vim.fn.readfile, path)
  if not ok then return nil end
  if lines[1] then lines[1] = lines[1]:gsub(BOM, "") end
  while lines[1] and not lines[1]:match("%S") do table.remove(lines, 1) end
  while #lines > 0 and not lines[#lines]:match("%S") do table.remove(lines) end
  return lines
end
M._read_body = read_body

local function input_line(rel)
  return ("\\input{%s}"):format((rel:gsub("%.tex$", "")))
end

---@class noethervim_tex.Plan
---@field lines string[] what goes into the document
---@field how "compose"|"input"|"vendor"|"inline"
---@field copy? { from: string, to: string } a library file to copy into the project
---@field note? string

local function inline_plan(fragment, note)
  local lines = { MARK_BEGIN:format(fragment.name) }
  vim.list_extend(lines, read_body(fragment.path) or {})
  lines[#lines + 1] = MARK_END:format(fragment.name)
  return { lines = lines, how = "inline", note = note }
end

--- Where vendored fragments go: the project folder the document already has,
--- else a new one named after the first relative entry, beside the main file.
local function vendor_dir(bufnr, root)
  for _, folder in ipairs(M.folders(bufnr)) do
    if folder.origin == "project" then return folder.path end
  end
  for _, entry in ipairs(M.config().folders) do
    if not is_absolute(vim.fn.expand(entry)) then return root .. "/" .. entry end
  end
  return root .. "/preamble"
end

--- What inserting `fragment` into the buffer writes.
---@param mode "vendor"|"inline"
---@return noethervim_tex.Plan
function M.plan(bufnr, fragment, mode)
  if M.in_library(bufnr) then
    return { lines = { input_line(fragment.name) }, how = "compose" }
  end
  local root = M.root(bufnr)
  if fragment.origin == "project" then
    local rel = relpath(root, fragment.path)
    if rel then return { lines = { input_line(rel) }, how = "input" } end
    return inline_plan(fragment, "The project file is out of reach of the main file, so it is inserted inline.")
  end
  if mode == "inline" then return inline_plan(fragment) end
  if vim.api.nvim_buf_get_name(bufnr) == "" then
    return inline_plan(fragment, "The buffer has no file yet, so there is no project to copy into; inserted inline.")
  end
  local target = vendor_dir(bufnr, root) .. "/" .. fragment.name .. ".tex"
  local rel = relpath(root, target)
  if not rel then return inline_plan(fragment) end
  return { lines = { input_line(rel) }, how = "vendor", copy = { from = fragment.path, to = target } }
end

--- One line saying what a plan will do, for menus and previews.
function M.describe(plan)
  if plan.how == "vendor" then
    return ("Copies the fragment to `%s` and writes `%s`."):format(
      vim.fn.fnamemodify(plan.copy.to, ":~:."), plan.lines[1])
  elseif plan.how == "inline" then
    return plan.note or "Inserts the contents between two `% preamble:` marker lines."
  elseif plan.how == "compose" then
    return ("Writes `%s`: this file is part of the library."):format(plan.lines[1])
  end
  return ("Writes `%s`, resolved from the main file."):format(plan.lines[1])
end

--- Copy a vendored file into the project, never overwriting one that is
--- there already: the project's copy may have been edited on purpose.
---@return string? message
---@return boolean? copied
local function apply_copy(copy)
  local rel = vim.fn.fnamemodify(copy.to, ":~:.")
  if vim.uv.fs_stat(copy.to) then
    local mine = table.concat(vim.fn.readfile(copy.to), "\n")
    local theirs = table.concat(vim.fn.readfile(copy.from), "\n")
    if mine ~= theirs then
      return ("kept the project's %s, which differs from the library"):format(rel)
    end
    return nil
  end
  vim.fn.mkdir(vim.fs.dirname(copy.to), "p")
  local ok, err = vim.uv.fs_copyfile(copy.from, copy.to)
  if not ok then return ("could not copy to %s: %s"):format(rel, err) end
  return ("copied %s"):format(rel), true
end

--- Problems inserting `fragment` would cause, against `lines` (the preamble as
--- it stands, without the fragment).
---@return string[]
function M.problems(fragment, lines)
  local out = {}
  local header = M.header(fragment.path)
  local have = M.included(lines)
  for _, need in ipairs(header.requires) do
    if not have[need] then
      out[#out + 1] = ("%s needs %s, which is not in this preamble"):format(fragment.name, need)
    end
  end
  local class = M.document_class(lines)
  if class and #header.class > 0 and not vim.tbl_contains(header.class, class) then
    out[#out + 1] = ("%s is written for %s; this document is %s"):format(
      fragment.name, table.concat(header.class, "/"), class)
  end
  local engine = M.document_engine(lines)
  if engine and #header.engine > 0 and not vim.tbl_contains(header.engine, engine) then
    out[#out + 1] = ("%s needs %s; this document compiles with %s"):format(
      fragment.name, table.concat(header.engine, " or "), engine)
  end
  local combined = vim.list_extend(vim.list_slice(lines), read_body(fragment.path) or {})
  local before = #M.clashes(lines)
  for _, clash in ipairs(vim.list_slice(M.clashes(combined), before + 1)) do
    out[#out + 1] = ("option clash: %s is loaded as %s{%s} and again as %s{%s}"):format(
      clash.name, clash.first, clash.name, clash.again, clash.name)
  end
  return out
end

local function report(messages, level)
  if #messages > 0 then
    vim.notify("noethervim-tex: " .. table.concat(messages, "\n"), level or vim.log.levels.INFO)
  end
end

--- Side effects of a plan once its lines are in: the copy, and a report.
---@param before string[] the preamble before the insertion, for the checks
function M.finish(fragment, plan, before)
  local info = {}
  if plan.copy then
    local msg = apply_copy(plan.copy)
    if msg then info[#info + 1] = msg end
  end
  if plan.note then info[#info + 1] = plan.note end
  report(info)
  report(M.problems(fragment, before), vim.log.levels.WARN)
end

--- Build a document from a template. Each `\input{name}` line that names a
--- fragment becomes what inserting that fragment would write; every other
--- line is kept, except the template's own header: its leading comments
--- describe it in the menu and say nothing to the document, so they are
--- dropped (a `%!` magic comment among them is kept). `vars` fills `<<name>>`
--- placeholders, with a string or a function returning one.
---@param opts? { mode?: "vendor"|"inline", vars?: table<string, string|fun(): string> }
---@return { lines: string[], used: { fragment: noethervim_tex.Fragment, plan: noethervim_tex.Plan }[] }
function M.render(bufnr, template_path, opts)
  opts = opts or {}
  local mode = opts.mode or M.config().mode
  local by_name = {}
  for _, fragment in ipairs(M.fragments(bufnr)) do
    by_name[fragment.name] = fragment
  end
  local lines, used, in_header = {}, {}, true
  for _, line in ipairs(read_body(template_path) or {}) do
    local comment = line:match("^%s*%%")
    if in_header and not comment and line:match("%S") then in_header = false end
    if in_header then
      if line:match("^%s*%%%s*!") then lines[#lines + 1] = line end
    else
      local arg = strip_comment(line):match("^%s*\\input%s*{%s*([^}/]-)%s*}%s*$")
      local fragment = arg and by_name[(arg:gsub("%.tex$", ""))]
      if fragment then
        local plan = M.plan(bufnr, fragment, mode)
        vim.list_extend(lines, plan.lines)
        used[#used + 1] = { fragment = fragment, plan = plan }
      else
        lines[#lines + 1] = line
      end
    end
  end
  local vars = opts.vars or {}
  if next(vars) then
    for i, line in ipairs(lines) do
      lines[i] = line:gsub(PLACEHOLDER, function(name)
        local value = vars[name]
        if type(value) == "function" then value = value() end
        if type(value) == "number" then value = tostring(value) end
        if type(value) == "string" then return value end
      end)
    end
  end
  return { lines = lines, used = used }
end

--- Template text as an LSP snippet: every `<<name>>` placeholder becomes a
--- tabstop (repeats mirror the first), and `<<cursor>>` is where the cursor
--- ends, the end of the text when there is none.
function M._snippet(lines)
  local body = table.concat(lines, "\n"):gsub("[\\$}]", "\\%0")
  local index, count, has_cursor = {}, 0, false
  body = body:gsub(PLACEHOLDER, function(name)
    if name == "cursor" then
      if has_cursor then return "" end
      has_cursor = true
      return "$0"
    end
    if index[name] then return "$" .. index[name] end
    count = count + 1
    index[name] = count
    return ("${%d:%s}"):format(count, name)
  end)
  return has_cursor and body or (body .. "$0")
end

local function expand(lines)
  local ok, ls = pcall(require, "luasnip")
  if ok then
    ls.lsp_expand(M._snippet(lines))
  elseif vim.snippet then
    vim.snippet.expand(M._snippet(lines))
  else
    local plain = vim.tbl_map(function(line)
      return (line:gsub("<<cursor>>", ""):gsub(PLACEHOLDER, "%1"))
    end, lines)
    vim.api.nvim_buf_set_lines(0, 0, -1, false, plain)
  end
end

local function buffer_is_empty(bufnr)
  for _, line in ipairs(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)) do
    if line:match("%S") then return false end
  end
  return true
end

---@class noethervim_tex.PickItem
---@field name string
---@field detail? string
---@field tag? string shown after the name
---@field value any handed to `on_choice`
---@field preview? { text: string, ft: string }

---@class noethervim_tex.PickKey
---@field lhs string
---@field desc string shown in the footer
---@field run fun(value: any) called with the item's value once the picker is closed

--- The picker's keys, for the bottom edge of its input. As many as fit,
--- dropped from the front: `<CR>` is the one that can be guessed.
---@param hints string[][] { key, what it does }
local function key_footer(hints)
  local budget = math.max(20, math.floor(vim.o.columns * 0.45))
  local width, first = 2, #hints + 1
  for i = #hints, 1, -1 do
    width = width + #hints[i][1] + #hints[i][2] + 4
    if width > budget then break end
    first = i
  end
  local footer = { { " ", "SnacksPickerInputBorder" } }
  for i = first, #hints do
    if i > first then footer[#footer + 1] = { " ─ ", "SnacksPickerInputBorder" } end
    footer[#footer + 1] = { hints[i][1], "SnacksFooterKey" }
    footer[#footer + 1] = { " " .. hints[i][2], "SnacksFooterDesc" }
  end
  footer[#footer + 1] = { " ", "SnacksPickerInputBorder" }
  return footer
end

--- Choose from a list, with a preview where snacks.nvim is installed.
---@param items noethervim_tex.PickItem[]
---@param opts { confirm: string, keys?: noethervim_tex.PickKey[] } `confirm` is what the footer says `<CR>` does
function M.pick(title, items, on_choice, opts)
  local width, tag_width = 0, 0
  for _, item in ipairs(items) do
    width = math.max(width, vim.fn.strdisplaywidth(item.name))
    tag_width = math.max(tag_width, vim.fn.strdisplaywidth(item.tag or ""))
    item.text = vim.trim(("%s %s %s"):format(item.name, item.tag or "", item.detail or ""))
  end
  local function pad(text, to) return text .. (" "):rep(to - vim.fn.strdisplaywidth(text)) end

  local ok, Snacks = pcall(require, "snacks")
  if ok and Snacks.picker then
    local keys, actions, hints = {}, {}, { { "<cr>", opts.confirm } }
    for i, key in ipairs(opts.keys or {}) do
      local action = "ntex_" .. i
      keys[key.lhs] = { action, mode = { "n", "i" }, desc = key.desc }
      if key.desc == opts.confirm then
        hints[1][1] = hints[1][1] .. "/" .. key.lhs
      else
        hints[#hints + 1] = { key.lhs, key.desc }
      end
      actions[action] = function(picker, item)
        picker:close()
        if item then vim.schedule(function() key.run(item.value) end) end
      end
    end
    Snacks.picker.pick({
      title = title,
      items = items,
      format = function(item)
        local row = { { pad(item.name, width), "Function" } }
        if tag_width > 0 then row[#row + 1] = { "  " .. pad(item.tag or "", tag_width), "Special" } end
        if item.detail then row[#row + 1] = { "  " .. item.detail, "Comment" } end
        return row
      end,
      preview = "preview",
      confirm = function(picker, item)
        picker:close()
        -- Once the picker's windows are gone, so what follows (a prompt, a
        -- snippet's first field) gets the keyboard.
        if item then vim.schedule(function() on_choice(item.value) end) end
      end,
      actions = actions,
      win = {
        input = { keys = keys, footer = key_footer(hints), footer_pos = "center" },
        list = { keys = keys },
      },
    })
    return
  end
  vim.ui.select(items, {
    prompt = title,
    format_item = function(item)
      return vim.trim(("%s  %s  %s"):format(pad(item.name, width), pad(item.tag or "", tag_width),
        item.detail or ""))
    end,
  }, function(item)
    if item then on_choice(item.value) end
  end)
end

--- Templates as picker rows. `preview` returns the lines to show for one.
---@param templates noethervim_tex.Template[]
---@param preview fun(template: noethervim_tex.Template): string[]
---@return noethervim_tex.PickItem[]
function M.template_items(templates, preview)
  return vim.tbl_map(function(template)
    return {
      name = template.name,
      tag = template.origin == "built-in" and "built-in" or template.replaces and "your version" or "yours",
      detail = M.header(template.path).desc,
      value = template,
      preview = { text = table.concat(preview(template), "\n"), ft = "tex" },
    }
  end, templates)
end

--- Fill the current buffer, which is empty, from `template`.
---@param vars? table<string, string|fun(): string> values on top of `preamble.vars`
local function fill(template, mode, vars)
  local bufnr = vim.api.nvim_get_current_buf()
  local rendered = M.render(bufnr, template.path, {
    mode = mode,
    vars = vim.tbl_extend("force", all_vars(), vars or {}),
  })
  local info, problems = {}, {}
  local copied = {} -- one line for them all: a template may have a dozen
  for _, use in ipairs(rendered.used) do
    if use.plan.copy then
      local msg, was_copied = apply_copy(use.plan.copy)
      if was_copied then
        copied[#copied + 1] = use.plan.copy.to
      elseif msg then
        info[#info + 1] = msg
      end
    end
    if use.plan.note and not vim.tbl_contains(info, use.plan.note) then
      info[#info + 1] = use.plan.note
    end
  end
  if #copied > 0 then
    table.insert(info, 1, ("copied %d fragment%s to %s/"):format(#copied, #copied == 1 and "" or "s",
      vim.fn.fnamemodify(vim.fs.dirname(copied[1]), ":~:.")))
  end
  -- Checked against the whole result, vendored files included, so a
  -- requirement met by a later fragment of the same template is not
  -- reported.
  local whole = vim.list_slice(rendered.lines)
  for _, use in ipairs(rendered.used) do
    if use.plan.copy then vim.list_extend(whole, read_body(use.plan.copy.to) or {}) end
  end
  local have = M.included(whole)
  for _, use in ipairs(rendered.used) do
    for _, need in ipairs(M.header(use.fragment.path).requires) do
      if not have[need] then
        problems[#problems + 1] = ("%s needs %s, which the template does not include"):format(
          use.fragment.name, need)
      end
    end
  end
  for _, clash in ipairs(M.clashes(whole)) do
    problems[#problems + 1] = ("option clash: %s is loaded as %s{%s} and again as %s{%s}"):format(
      clash.name, clash.first, clash.name, clash.again, clash.name)
  end
  M.clear_hint(bufnr)
  if vim.bo[bufnr].filetype == "" then vim.bo[bufnr].filetype = "tex" end
  -- Blank lines an "empty" buffer may hold would otherwise end up below.
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, {})
  vim.api.nvim_win_set_cursor(0, { 1, 0 })
  expand(rendered.lines)
  report(info)
  report(problems, vim.log.levels.WARN)
end

local function find_template(templates, name)
  for _, template in ipairs(templates) do
    if template.name == name then return template end
  end
end

--- Open `path`, a file that is new or empty, making its directory.
---@return boolean ok, string? err
local function open_new(path)
  local stat = vim.uv.fs_stat(path)
  if stat and (stat.type == "directory" or stat.size > 0) then
    return false, ("%s exists already; nothing was changed"):format(vim.fn.fnamemodify(path, ":~:."))
  end
  local ok, err = pcall(vim.fn.mkdir, vim.fs.dirname(path), "p")
  if ok then ok, err = pcall(vim.cmd.edit, vim.fn.fnameescape(path)) end
  if not ok then return false, (tostring(err):gsub("^.-(E%d+)", "%1")) end
  if not buffer_is_empty(0) then
    return false, ("%s is open with unsaved text in it"):format(vim.fn.fnamemodify(path, ":~:."))
  end
  return true
end

--- Start the document `path` from a template, for other plugins and your own
--- commands. Opens the file unsaved, with the first field left to fill in
--- selected, and never touches a file that has text in it.
---@param opts { path: string, template: string, vars?: table<string, string|fun(): string>, mode?: "vendor"|"inline" }
---@return boolean ok, string? err
function M.create(opts)
  local path = vim.fn.fnamemodify(vim.fs.normalize(opts.path), ":p")
  local template = find_template(M.templates(vim.api.nvim_get_current_buf()), opts.template)
  if not template then return false, ("no template named %s"):format(opts.template) end
  local ok, err = open_new(path)
  if not ok then return false, err end
  fill(template, opts.mode or M.config().mode, opts.vars)
  return true
end

--- Ask for a file and open it, for a new document started from a buffer that
--- already has one.
local function ask_file(on_open)
  local name = vim.api.nvim_buf_get_name(0)
  local here = vim.bo.buftype == "" and name ~= "" and vim.fn.fnamemodify(name, ":p:h") or vim.uv.cwd()
  vim.ui.input({
    prompt = "New document, saved as: ",
    default = vim.fn.fnamemodify(here, ":~"):gsub("/*$", "/"),
    completion = "file",
  }, function(answer)
    answer = vim.trim(answer or "")
    if answer == "" then return end
    if answer:match("/$") then
      return report({ "no file name was given, so nothing was made" }, vim.log.levels.WARN)
    end
    -- Not expand(): a file name may hold `[1]` or `*`.
    local path = vim.fs.normalize(answer)
    if not is_absolute(path) then path = here .. "/" .. path end
    if not path:match("%.tex$") and not path:match("%.latex$") then path = path .. ".tex" end
    local ok, err = open_new(path)
    if not ok then return report({ err }, vim.log.levels.WARN) end
    on_open()
  end)
end

--- Start a document from a template: in the current buffer when it is empty,
--- otherwise in a new file whose name is asked for.
---@param name? string template name; a picker when nil or empty
---@param mode? "vendor"|"inline"
function M.new_document(name, mode)
  local bufnr = vim.api.nvim_get_current_buf()
  mode = mode or M.config().mode
  local templates = M.templates(bufnr)
  if #templates == 0 then
    return vim.notify("noethervim-tex: no templates. :NoetherTexTemplate starts one.", vim.log.levels.WARN)
  end

  -- An empty buffer of another language is that language's.
  local ft = vim.bo[bufnr].filetype
  local latex = ft == "" or ft == "tex" or ft == "plaintex" or ft == "latex"
  local in_place = latex and vim.bo[bufnr].buftype == "" and vim.bo[bufnr].modifiable and buffer_is_empty(bufnr)
  local function start(template)
    if in_place then
      -- The picker may have been open for a while.
      if vim.api.nvim_get_current_buf() == bufnr and buffer_is_empty(bufnr) then return fill(template, mode) end
      return report({ "the empty buffer is no longer there to fill; try again" }, vim.log.levels.WARN)
    end
    ask_file(function() fill(template, mode) end)
  end

  if name and name ~= "" then
    local template = find_template(templates, name)
    if template then return start(template) end
    return vim.notify(("noethervim-tex: no template named %s"):format(name), vim.log.levels.WARN)
  end

  M.pick("New document", M.template_items(templates, function(template)
    return M.render(bufnr, template.path, { mode = mode, vars = all_vars() }).lines
  end), start, { confirm = "new document", keys = require("noethervim-tex.templates").keys() })
end

--- Insert a fragment at the cursor: on the cursor line when it is blank,
--- below it otherwise.
---@param name? string fragment name; a picker when nil or empty
---@param mode? "vendor"|"inline"
function M.insert_fragment(name, mode)
  local bufnr = vim.api.nvim_get_current_buf()
  local row0 = vim.api.nvim_win_get_cursor(0)[1] - 1
  mode = mode or M.config().mode
  if not M.accepts_fragment(bufnr, row0) then
    return vim.notify("noethervim-tex: not in a preamble. Fragments go above \\begin{document} "
      .. "in a file with \\documentclass, or in a preamble file of their own.", vim.log.levels.WARN)
  end
  local fragments = M.fragments(bufnr)
  if #fragments == 0 then
    return vim.notify("noethervim-tex: no preamble fragments. Any .tex file in a preamble folder "
      .. "is one (see :checkhealth noethervim-tex).", vim.log.levels.WARN)
  end

  local function insert(fragment)
    local before = M.preamble_lines(bufnr)
    local plan = M.plan(bufnr, fragment, mode)
    local current = vim.api.nvim_buf_get_lines(bufnr, row0, row0 + 1, false)[1] or ""
    if current:match("%S") then
      vim.api.nvim_buf_set_lines(bufnr, row0 + 1, row0 + 1, false, plan.lines)
    else
      vim.api.nvim_buf_set_lines(bufnr, row0, row0 + 1, false, plan.lines)
    end
    M.finish(fragment, plan, before)
  end

  if name and name ~= "" then
    for _, fragment in ipairs(fragments) do
      if fragment.name == name then return insert(fragment) end
    end
    return vim.notify(("noethervim-tex: no fragment named %s"):format(name), vim.log.levels.WARN)
  end

  local have = M.included(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false))
  local items = {}
  for _, fragment in ipairs(fragments) do
    local header = M.header(fragment.path)
    local plan = M.plan(bufnr, fragment, mode)
    items[#items + 1] = {
      name = fragment.name,
      tag = have[fragment.name] and "included" or fragment.origin,
      detail = header.desc,
      value = fragment,
      preview = {
        text = "% " .. M.describe(plan) .. "\n\n"
          .. table.concat(read_body(fragment.path) or {}, "\n"),
        ft = "tex",
      },
    }
  end
  M.pick(("Preamble fragment (%s)"):format(mode), items, insert, { confirm = "insert" })
end

--- Command-line completion for the two commands.
function M.complete_templates()
  return vim.tbl_map(function(t) return t.name end, M.templates(vim.api.nvim_get_current_buf()))
end

function M.complete_fragments()
  return vim.tbl_map(function(f) return f.name end, M.fragments(vim.api.nvim_get_current_buf()))
end

-- ── Empty-buffer hint ──────────────────────────────────────────────────

local hint_ns = vim.api.nvim_create_namespace("noethervim_tex_preamble_hint")

--- The key a user has bound to `:NoetherTexNew`, if any, so the hint shows
--- their key rather than the command.
local function key_for_new(bufnr)
  for _, map in ipairs(vim.api.nvim_buf_get_keymap(bufnr, "n")) do
    if (map.rhs or ""):find("NoetherTexNew", 1, true) then return map.lhs end
  end
  for _, map in ipairs(vim.api.nvim_get_keymap("n")) do
    if (map.rhs or ""):find("NoetherTexNew", 1, true) then return map.lhs end
  end
end

function M.clear_hint(bufnr)
  pcall(vim.api.nvim_buf_clear_namespace, bufnr, hint_ns, 0, -1)
end

local function show_hint(bufnr)
  if not vim.api.nvim_buf_is_valid(bufnr) or vim.bo[bufnr].buftype ~= ""
    or not vim.bo[bufnr].modifiable or not buffer_is_empty(bufnr)
    or vim.b[bufnr].noethervim_tex_hinted or #M.templates(bufnr) == 0
  then
    return
  end
  vim.b[bufnr].noethervim_tex_hinted = true
  local key = key_for_new(bufnr)
  local how = key and (key:gsub(" ", "<Space>")) or ":NoetherTexNew"
  vim.api.nvim_buf_set_extmark(bufnr, hint_ns, 0, 0, {
    virt_text = { { ("Empty document: %s starts it from a template"):format(how), "Comment" } },
    virt_text_pos = "overlay",
  })
  vim.api.nvim_create_autocmd({ "TextChanged", "TextChangedI", "InsertEnter", "BufLeave" }, {
    buffer = bufnr,
    once = true,
    callback = function() M.clear_hint(bufnr) end,
  })
end

function M.setup_hint(enabled)
  local group = vim.api.nvim_create_augroup("noethervim_tex_preamble_hint", { clear = true })
  if not enabled then return end
  -- A tick later: a config maps its LaTeX keys on FileType, which may come
  -- after this, and the hint names the key.
  local function soon(bufnr) vim.schedule(function() show_hint(bufnr) end) end
  vim.api.nvim_create_autocmd({ "BufNewFile", "BufEnter" }, {
    group = group,
    pattern = { "*.tex", "*.latex" },
    callback = function(args) soon(args.buf) end,
  })
  -- A lazy-loaded plugin arrives after the first buffer's events.
  local current = vim.api.nvim_get_current_buf()
  if vim.api.nvim_buf_get_name(current):match("%.tex$") then soon(current) end
end

return M
