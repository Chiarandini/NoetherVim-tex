-- noethervim-tex.preamble spec.
--
-- Builds a library and a project in a temp directory and drives the module
-- directly. The blink source and the commands are thin layers over these
-- functions; the rules (where a fragment may go, what accepting writes, what
-- is copied, what is reported) are what can go quietly wrong.

local preamble = require("noethervim-tex.preamble")

-- The module reads its settings from the plugin's stored config; a stub
-- stands in for init.lua, which would pull in LuaSnip.
local ntex = { config = {} }
package.loaded["noethervim-tex"] = ntex

local function write(path, lines)
  vim.fn.mkdir(vim.fs.dirname(path), "p")
  vim.fn.writefile(lines, path)
end

local tmp, lib, proj

local function use_folders(folders)
  ntex.config = { preamble = { folders = folders, mode = "vendor" } }
end

--- A buffer named `path` holding `lines`, current, cursor on `row`.
local function buffer(path, lines, row)
  vim.cmd("enew!")
  local bufnr = vim.api.nvim_get_current_buf()
  if path then vim.api.nvim_buf_set_name(bufnr, path) end
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, lines or { "" })
  vim.api.nvim_win_set_cursor(0, { row or 1, 0 })
  return bufnr
end

local function by_name(bufnr, name)
  for _, fragment in ipairs(preamble.fragments(bufnr)) do
    if fragment.name == name then return fragment end
  end
end

describe("noethervim-tex.preamble", function()
  before_each(function()
    tmp = vim.uv.fs_realpath(vim.fn.fnamemodify(vim.fn.tempname(), ":h")) .. "/ntex-preamble-"
      .. tostring(vim.uv.hrtime())
    lib = tmp .. "/library"
    proj = tmp .. "/proj"
    write(lib .. "/packages.tex", { "%  ╔════════╗", "%  ║  packages  ║", "%  ╚════════╝", "",
      "\\usepackage[hidelinks]{hyperref}", "\\usepackage{amsmath}" })
    write(lib .. "/settings.tex", { "% Settings", "% requires: packages", "\\stackMath" })
    write(lib .. "/bookfmt.tex", { "% Book formatting", "% class: book", "\\chapter*{x}" })
    write(lib .. "/fonts.tex", { "% Fonts", "% engine: xelatex, lualatex", "\\usepackage{fontspec}" })
    write(lib .. "/templates/notes.tex", { "% Lecture notes", "\\documentclass{book}",
      "\\input{packages}", "\\input{settings}", "\\input{chapters/intro}",
      "\\title{<<title>>}", "\\author{<<author>>}", "\\begin{document}", "<<cursor>>",
      "\\end{document}" })
    vim.fn.mkdir(proj .. "/chapters", "p")
    use_folders({ "preamble", lib })
  end)

  after_each(function()
    vim.cmd("enew!")
    vim.fn.delete(tmp, "rf")
  end)

  describe("header", function()
    it("skips box decoration and reads metadata", function()
      assert.equals("packages", preamble.header(lib .. "/packages.tex").desc)
      local h = preamble.header(lib .. "/settings.tex")
      assert.equals("Settings", h.desc)
      assert.same({ "packages" }, h.requires)
      assert.same({ "xelatex", "lualatex" }, preamble.header(lib .. "/fonts.tex").engine)
    end)

    it("ignores a byte-order mark", function()
      write(tmp .. "/bom.tex", { "\239\187\191% Has a BOM", "\\relax" })
      assert.equals("Has a BOM", preamble.header(tmp .. "/bom.tex").desc)
    end)
  end)

  describe("document facts", function()
    it("finds the class past options and ignores comments", function()
      assert.equals("amsart", preamble.document_class({ "% \\documentclass{book}",
        "\\documentclass[11pt,a4paper]{amsart}" }))
    end)

    it("reads the engine magic comment", function()
      assert.equals("xelatex", preamble.document_engine({ "%! TEX program = XeLaTeX" }))
    end)

    it("knows what is included, by marker and by \\input basename", function()
      local have = preamble.included({ "% preamble:begin packages", "\\input{../shared/settings}",
        "% \\input{commented}" })
      assert.is_true(have.packages)
      assert.is_true(have.settings)
      assert.is_nil(have.commented)
    end)

    it("reports an option clash, not a harmless reload", function()
      assert.equals(1, #preamble.clashes({ "\\usepackage{hyperref}", "\\usepackage[hidelinks]{hyperref}" }))
      assert.equals(0, #preamble.clashes({ "\\usepackage[hidelinks]{hyperref}", "\\usepackage{hyperref}" }))
      assert.equals(0, #preamble.clashes({ "\\usepackage[a,b]{x}", "\\usepackage[b]{x}" }))
      assert.equals(1, #preamble.clashes({ "\\usepackage{amsmath, mathtools}", "\\usepackage[fleqn]{amsmath}" }))
    end)
  end)

  describe("accepts_fragment", function()
    it("accepts above \\begin{document} and refuses below or after it", function()
      local b = buffer(proj .. "/main.tex", { "\\documentclass{article}", "@", "\\begin{document}",
        "@", "\\end{document}", "@" })
      assert.is_true(preamble.accepts_fragment(b, 1))
      assert.is_false(preamble.accepts_fragment(b, 3))
      assert.is_false(preamble.accepts_fragment(b, 5))
    end)

    it("is not blocked by a commented \\begin{document}", function()
      local b = buffer(proj .. "/main.tex", { "\\documentclass{article}", "% \\begin{document}", "@" })
      assert.is_true(preamble.accepts_fragment(b, 2))
    end)

    it("refuses a chapter and a subfiles child", function()
      assert.is_false(preamble.accepts_fragment(
        buffer(proj .. "/chapters/one.tex", { "\\section{One}", "Some prose.", "@" }), 2))
      assert.is_false(preamble.accepts_fragment(
        buffer(proj .. "/chapters/two.tex", { "\\documentclass[../main]{subfiles}", "@" }), 1))
    end)

    it("accepts a fresh file and a preamble file", function()
      assert.is_true(preamble.accepts_fragment(buffer(proj .. "/new.tex", { "@" }), 0))
      assert.is_true(preamble.accepts_fragment(
        buffer(proj .. "/shared_preamble.tex", { "\\usepackage{x}", "@" }), 1))
    end)
  end)

  describe("folders and fragments", function()
    it("lets a project fragment hide the library's, and follows symlinks", function()
      write(proj .. "/preamble/packages.tex", { "% Project packages" })
      vim.uv.fs_symlink(lib .. "/settings.tex", proj .. "/preamble/linked.tex")
      local b = buffer(proj .. "/chapters/one.tex", { "" })
      local packages = by_name(b, "packages")
      assert.equals("project", packages.origin)
      assert.equals("library", packages.shadows)
      assert.is_truthy(by_name(b, "linked"))
    end)

    it("does not mistake the library for a project folder", function()
      use_folders({ "library", lib })
      local b = buffer(lib .. "/templates/notes.tex", { "" })
      for _, folder in ipairs(preamble.folders(b)) do
        assert.equals("library", folder.origin)
      end
    end)

    it("lists templates from library folders only", function()
      ntex.config.preamble.builtin_templates = false
      local names = vim.tbl_map(function(t) return t.name end, preamble.templates(buffer(proj .. "/x.tex")))
      assert.same({ "notes" }, names)
    end)
  end)

  describe("plan", function()
    it("vendors a library fragment into the project, relative to the main file", function()
      local b = buffer(proj .. "/main.tex", { "\\documentclass{article}" })
      local plan = preamble.plan(b, by_name(b, "packages"), "vendor")
      assert.equals("vendor", plan.how)
      assert.same({ "\\input{preamble/packages}" }, plan.lines)
      assert.equals(proj .. "/preamble/packages.tex", plan.copy.to)
    end)

    it("resolves from the magic-comment root, not the chapter", function()
      write(proj .. "/preamble/local.tex", { "% Local" })
      local b = buffer(proj .. "/chapters/one.tex", { "%! TEX root = ../main.tex", "" })
      local plan = preamble.plan(b, by_name(b, "local"), "vendor")
      assert.same({ "\\input{preamble/local}" }, plan.lines)
    end)

    it("inlines between markers, without leading blank lines", function()
      local b = buffer(proj .. "/main.tex", { "\\documentclass{article}" })
      local plan = preamble.plan(b, by_name(b, "packages"), "inline")
      assert.equals("% preamble:begin packages", plan.lines[1])
      assert.equals("%  ╔════════╗", plan.lines[2])
      assert.equals("% preamble:end packages", plan.lines[#plan.lines])
    end)

    it("inlines when the buffer has no file to vendor beside", function()
      local b = buffer(nil, { "" })
      local plan = preamble.plan(b, by_name(b, "packages"), "vendor")
      assert.equals("inline", plan.how)
      assert.is_truthy(plan.note)
    end)

    it("composes inside the library", function()
      local b = buffer(lib .. "/templates/new.tex", { "\\documentclass{article}" })
      assert.same({ "\\input{packages}" }, preamble.plan(b, by_name(b, "packages"), "vendor").lines)
    end)
  end)

  describe("finish", function()
    it("copies once and never overwrites an edited project copy", function()
      local b = buffer(proj .. "/main.tex", { "\\documentclass{article}" })
      local fragment = by_name(b, "packages")
      local plan = preamble.plan(b, fragment, "vendor")
      preamble.finish(fragment, plan, {})
      assert.same(vim.fn.readfile(lib .. "/packages.tex"), vim.fn.readfile(plan.copy.to))
      vim.fn.writefile({ "% edited" }, plan.copy.to)
      preamble.finish(fragment, plan, {})
      assert.same({ "% edited" }, vim.fn.readfile(plan.copy.to))
    end)
  end)

  describe("problems", function()
    it("reports a missing requirement, a wrong class and engine, and a clash", function()
      local b = buffer(proj .. "/main.tex", { "%! TEX program = pdflatex", "\\documentclass{article}",
        "\\usepackage{hyperref}" })
      local lines = vim.api.nvim_buf_get_lines(b, 0, -1, false)
      assert.equals(1, #preamble.problems(by_name(b, "settings"), lines))
      assert.equals(1, #preamble.problems(by_name(b, "bookfmt"), lines))
      assert.equals(1, #preamble.problems(by_name(b, "fonts"), lines))
      local clash = preamble.problems(by_name(b, "packages"), lines)
      assert.equals(1, #clash)
      assert.is_truthy(clash[1]:find("hyperref", 1, true))
    end)
  end)

  describe("render", function()
    it("expands fragment inputs, keeps other inputs, fills vars", function()
      local b = buffer(proj .. "/main.tex", { "" })
      local out = preamble.render(b, lib .. "/templates/notes.tex", {
        mode = "vendor", vars = { title = "Galois" } })
      assert.is_true(vim.tbl_contains(out.lines, "\\input{preamble/packages}"))
      assert.is_true(vim.tbl_contains(out.lines, "\\input{chapters/intro}"))
      assert.is_true(vim.tbl_contains(out.lines, "\\title{Galois}"))
      assert.is_true(vim.tbl_contains(out.lines, "\\author{<<author>>}"))
      assert.equals(2, #out.used)
    end)

    it("drops the template's header but keeps a magic comment", function()
      write(lib .. "/templates/x.tex", { "% Described in the menu", "%! TEX program = xelatex",
        "% requires: nothing", "\\documentclass{article}", "% a body comment stays" })
      local b = buffer(proj .. "/main.tex", { "" })
      assert.same({ "%! TEX program = xelatex", "\\documentclass{article}", "% a body comment stays" },
        preamble.render(b, lib .. "/templates/x.tex").lines)
    end)

    it("fills vars from strings and functions, leaving the rest", function()
      local b = buffer(proj .. "/main.tex", { "" })
      local lines = preamble.render(b, lib .. "/templates/notes.tex", {
        vars = { author = function() return "N. S." end } }).lines
      assert.is_true(vim.tbl_contains(lines, "\\author{N. S.}"))
      assert.is_true(vim.tbl_contains(lines, "\\title{<<title>>}"))
    end)

    it("inlines every fragment in inline mode", function()
      local b = buffer(proj .. "/main.tex", { "" })
      local out = preamble.render(b, lib .. "/templates/notes.tex", { mode = "inline" })
      assert.is_true(vim.tbl_contains(out.lines, "% preamble:begin settings"))
      assert.is_false(vim.tbl_contains(out.lines, "\\input{packages}"))
    end)
  end)

  describe("snippet", function()
    it("escapes LaTeX and turns placeholders into tabstops", function()
      assert.equals("\\\\title{${1:title}\\} \\$\\$x\\$ \\} $1$0",
        preamble._snippet({ "\\title{<<title>>} $$x$ } <<title>>" }))
      assert.equals("a$0b", preamble._snippet({ "a<<cursor>>b" }))
      assert.equals("${1:due date} ${2:x_y-z} $0", preamble._snippet({ "<<due date>> <<x_y-z>> <<cursor>><<cursor>>" }))
    end)
  end)

  describe("new_document", function()
    it("fills an empty buffer and copies the vendored fragments", function()
      buffer(proj .. "/notes.tex", { "" })
      preamble.new_document("notes", "vendor")
      local text = table.concat(vim.api.nvim_buf_get_lines(0, 0, -1, false), "\n")
      assert.is_truthy(text:find("\\input{preamble/settings}", 1, true))
      assert.is_truthy(text:find("\\title{title}", 1, true))
      assert.is_truthy(vim.uv.fs_stat(proj .. "/preamble/settings.tex"))
      if vim.snippet and vim.snippet.active() then vim.snippet.stop() end
    end)

    it("asks for a file when the buffer has text, and leaves that text alone", function()
      local from = buffer(proj .. "/notes.tex", { "\\documentclass{article}" })
      local input = vim.ui.input
      vim.ui.input = function(opts, on) on(opts.default .. "sub/other") end
      preamble.new_document("notes", "vendor")
      vim.ui.input = input
      assert.same({ "\\documentclass{article}" }, vim.api.nvim_buf_get_lines(from, 0, -1, false))
      assert.equals(proj .. "/sub/other.tex", vim.uv.fs_realpath(proj .. "/sub") .. "/"
        .. vim.fs.basename(vim.api.nvim_buf_get_name(0)))
      assert.is_true(vim.api.nvim_buf_line_count(0) > 5)
      if vim.snippet and vim.snippet.active() then vim.snippet.stop() end
    end)

    it("creates a named file with values, and keeps out of one with text", function()
      local path = proj .. "/blog/post.tex"
      assert.is_true((preamble.create({ path = path, template = "notes", vars = { title = "Primes" } })))
      local text = table.concat(vim.api.nvim_buf_get_lines(0, 0, -1, false), "\n")
      assert.is_truthy(text:find("\\title{Primes}", 1, true))
      write(proj .. "/taken.tex", { "mine" })
      local ok, err = preamble.create({ path = proj .. "/taken.tex", template = "notes" })
      assert.is_false(ok)
      assert.is_truthy(err:find("exists already", 1, true))
      assert.is_false((preamble.create({ path = proj .. "/x.tex", template = "nope" })))
      assert.is_false((preamble.create({ path = proj .. "/taken.tex/x.tex", template = "notes" })))
    end)
  end)

  describe("built-in templates", function()
    it("come after yours, hidden by one of the same name, and can be turned off", function()
      local b = buffer(proj .. "/x.tex", { "" })
      local origin = {}
      for _, t in ipairs(preamble.templates(b)) do origin[t.name] = t.origin end
      assert.equals("library", origin.notes)
      assert.equals("built-in", origin.paper)
      ntex.config.preamble.builtin_templates = false
      for _, t in ipairs(preamble.templates(b)) do assert.equals("library", t.origin) end
    end)
  end)
end)
