-- noethervim-tex.templates spec: making and editing templates.

-- A stub stands in for init.lua, as in preamble_spec.
local ntex = { config = {} }
package.loaded["noethervim-tex"] = ntex
vim.cmd("runtime plugin/noethervim_tex.lua")
local templates = require("noethervim-tex.templates")

local tmp, lib, proj

local function write(path, lines)
  vim.fn.mkdir(vim.fs.dirname(path), "p")
  vim.fn.writefile(lines, path)
end

local function buffer(path, lines)
  vim.cmd.edit({ vim.fn.fnameescape(path), bang = true })
  vim.api.nvim_buf_set_lines(0, 0, -1, false, lines)
  return vim.api.nvim_get_current_buf()
end

local function text(bufnr)
  return table.concat(vim.api.nvim_buf_get_lines(bufnr or 0, 0, -1, false), "\n")
end

local function has(haystack, needle)
  assert.is_truthy(haystack:find(needle, 1, true), ("%q is not in:\n%s"):format(needle, haystack))
end

local function lacks(haystack, needle)
  assert.is_nil(haystack:find(needle, 1, true), ("%q is in:\n%s"):format(needle, haystack))
end

describe("noethervim-tex.templates", function()
  before_each(function()
    vim.o.hidden = true
    tmp = vim.uv.fs_realpath(vim.fn.fnamemodify(vim.fn.tempname(), ":h")) .. "/ntex-templates-"
      .. vim.uv.hrtime()
    lib, proj = tmp .. "/library", tmp .. "/project"
    write(lib .. "/packages.tex", { "% Packages", "\\usepackage{amsmath}" })
    write(lib .. "/templates/notes.tex", { "% Mine", "\\documentclass{book}" })
    vim.fn.mkdir(proj, "p")
    ntex.config = { preamble = { folders = { "preamble", lib }, mode = "vendor", vars = { author = "A. Name" } } }
  end)

  after_each(function()
    vim.cmd("silent! %bwipeout!")
    vim.fn.delete(tmp, "rf")
  end)

  local function from(lines)
    return templates.from_document(buffer(proj .. "/doc.tex", lines))
  end

  it("turns a document into a template", function()
    local lines = from({
      "%! TEX program = lualatex", "%! TEX root = main.tex", "% about this one document",
      "\\documentclass{article}", "\\input{preamble/packages}",
      "\\title{On $\\mathbb{Z}$ and primes}", "\\author{A. Name}", "\\date{3 May 2020}",
      "\\begin{document}", "\\maketitle", "", "Some prose.", "\\section{One}", "More.",
      "", "\\newpage", "\\printbibliography[heading=none]", "\\end{document}",
    })
    assert.same({
      "% Describe this template here", "%! TEX program = lualatex",
      "\\documentclass{article}", "\\input{packages}",
      "\\title{<<title>>}", "\\author{<<author>>}", "\\date{\\today}",
      "\\begin{document}", "\\maketitle", "", "<<cursor>>", "",
      "\\newpage", "\\printbibliography[heading=none]", "\\end{document}",
    }, lines)
  end)

  it("keeps the styling around a title, over several lines and with \\def", function()
    local out = table.concat(from({ "\\documentclass{book}", "\\title{", "\t\\begin{huge}",
      "\t\t\\bf{My Notes}", "\t\\end{huge}", "}", "\\begin{document}", "\\end{document}" }), "\n")
    has(out, "\\begin{huge}\n\t\t\\bf{<<title>>}\n\t\\end{huge}")
    has(table.concat(from({ "\\documentclass{book}", "\\def\\title{Galois}", "\\begin{document}",
      "\\end{document}" }), "\n"), "\\def\\title{<<title>>}")
  end)

  local function head(...)
    local lines = { "\\documentclass{article}", ... }
    vim.list_extend(lines, { "\\begin{document}", "\\end{document}" })
    return table.concat(from(lines), "\n")
  end

  it("replaces a title whole unless styling wraps all of it", function()
    for arg, want in pairs({
      ["\\LaTeX{} tips"] = "<<title>>",
      ["\\'Etale cohomology"] = "<<title>>",
      ["\\textbf{First} and \\emph{Second}"] = "<<title>>",
      ["\\textbf{\\emph{Both}}"] = "\\textbf{\\emph{<<title>>}}",
      ["\\bfseries Bold"] = "\\bfseries <<title>>",
      ["100\\% of \\{x\\}"] = "<<title>>",
    }) do
      has(head("\\title{" .. arg .. "}"), "\\title{" .. want .. "}\n")
    end
    has(head("\\title[Short]{Long}", "\\date[S]{3 May 2020}"), "\\title{<<title>>}\n\\date{\\today}\n")
    has(head("\\title{Foo % :-}", "bar}"), "\\title{<<title>>}\n\\begin")
  end)

  it("finds the real title past a comment and a macro, and every author", function()
    local out = head("% \\title{Old}", "\\newcommand{\\hw}[1]{\\title{Homework #1}}", "\\title{Real}",
      "\\author{Bob}", "\\author{Carol}")
    has(out, "{\\title{Homework #1}}\n\\title{<<title>>}\n\\author{<<author>>}\n\\author{<<author>>}\n")
  end)

  it("puts vars back by whole words, longest first", function()
    ntex.config.preamble.vars = { topic = "math", author = "A. Name", email = "A. Name <a@b>" }
    local out = head("\\usepackage{amsmath}", "\\newcommand{\\me}{A. Name <a@b>}")
    has(out, "\\usepackage{amsmath}\n\\newcommand{\\me}{<<email>>}")
  end)

  it("takes out writing that shares a line with the document's ends", function()
    local out = table.concat(from({ "\\documentclass{article}",
      "\\begin{document}\\maketitle Secret\\end{document}", "after" }), "\n")
    assert.equals("% Describe this template here\n\\documentclass{article}\n\\begin{document}\n\n"
      .. "<<cursor>>\n\n\\end{document}", out)
  end)

  it("says when a project file is not what the template will use", function()
    write(proj .. "/preamble/packages.tex", { "% Edited here" })
    local _, notes = from({ "\\documentclass{book}", "\\input{preamble/packages}", "\\input{macros}",
      "\\begin{document}", "\\end{document}" })
    has(notes[1], "differs from your library's")
    has(notes[2], "\\input{macros} is this project's own file")
  end)

  it("never puts a new template over one that exists", function()
    local input, select = vim.ui.input, vim.ui.select
    vim.ui.input = function(_, on) on("notes") end
    vim.ui.select = function(items, _, on) on(items[1]) end
    vim.cmd("NoetherTexTemplate")
    vim.ui.input, vim.ui.select = input, select
    assert.equals("% Mine\n\\documentclass{book}", text())
    assert.is_false(vim.bo.modified)
  end)

  it("keeps unsaved changes to a template", function()
    for _, name in ipairs({ "paper", "fresh", "notes" }) do
      vim.cmd("NoetherTexTemplate " .. name)
      vim.api.nvim_buf_set_lines(0, 0, -1, false, { "% my edit" })
      buffer(proj .. "/doc.tex", { "\\documentclass{article}", "\\begin{document}", "\\end{document}" })
      vim.cmd("NoetherTexTemplate " .. name)
      assert.equals("% my edit", text())
      vim.cmd("buffer " .. vim.fn.bufnr(proj .. "/doc.tex"))
      templates.save(name)
      assert.equals("% my edit", text())
    end
  end)

  it("knows its own file through a symlink", function()
    vim.uv.fs_symlink(lib, tmp .. "/link")
    ntex.config.preamble.folders = { "preamble", tmp .. "/link" }
    local b = buffer(lib .. "/templates/notes.tex",
      { "\\documentclass{book}", "\\begin{document}", "x", "\\end{document}" })
    vim.cmd("silent write")
    templates.save("notes")
    has(text(b), "x")
  end)

  it("leaves \\titleformat and an author given by a macro alone", function()
    local out = table.concat(from({ "\\documentclass{book}", "\\titleformat{\\chapter}{x}",
      "\\author{\\documentauthor}", "\\begin{document}", "\\end{document}" }), "\n")
    has(out, "\\titleformat{\\chapter}{x}")
    has(out, "\\author{\\documentauthor}")
  end)

  it("folds a pasted library fragment back, and reports a project file", function()
    write(proj .. "/preamble/local.tex", { "% Local" })
    local lines, notes = from({ "\\documentclass{book}", "% preamble:begin packages",
      "\\usepackage{amsmath}", "% preamble:end packages", "\\input{preamble/local}",
      "\\begin{document}", "\\end{document}" })
    has(table.concat(lines, "\n"), "\\documentclass{book}\n\\input{packages}\n\\input{preamble/local}")
    assert.equals(1, #notes)
  end)

  it("refuses a chapter and a subfiles child", function()
    assert.is_nil((from({ "\\chapter{One}" })))
    assert.is_nil((from({ "\\documentclass[main]{subfiles}", "\\begin{document}", "\\end{document}" })))
  end)

  it("saves nothing until :w, and round-trips through a new document", function()
    buffer(proj .. "/doc.tex", { "\\documentclass{article}", "\\title{T}", "\\begin{document}", "x",
      "\\end{document}" })
    templates.save("my letter")
    assert.equals(lib .. "/templates/my-letter.tex", vim.api.nvim_buf_get_name(0))
    assert.is_nil(vim.uv.fs_stat(lib .. "/templates/my-letter.tex"))
    vim.cmd("silent write")
    vim.cmd.edit(proj .. "/new.tex")
    vim.cmd("NoetherTexNew my-letter")
    has(text(), "\\title{title}")
    lacks(text(), "Describe this")
  end)

  it("saving over a template keeps the old version one undo away", function()
    buffer(proj .. "/doc.tex", { "\\documentclass{article}", "\\begin{document}", "\\end{document}" })
    templates.save("notes")
    has(text(), "{article}")
    vim.cmd("silent undo")
    assert.equals("% Mine\n\\documentclass{book}", text())
  end)

  it("starts a new template in a library that does not exist yet", function()
    ntex.config.preamble.folders = { "preamble", tmp .. "/fresh/preamble" }
    vim.cmd("NoetherTexTemplate letter")
    has(text(), "% Describe this template here")
    assert.is_nil(vim.uv.fs_stat(tmp .. "/fresh"))
    vim.cmd("silent write")
    assert.is_truthy(vim.uv.fs_stat(tmp .. "/fresh/preamble/templates/letter.tex"))
  end)

  it("opens yours for editing, and a built-in one as your copy", function()
    vim.cmd("NoetherTexTemplate notes")
    assert.equals(lib .. "/templates/notes.tex", vim.api.nvim_buf_get_name(0))
    assert.is_false(vim.bo.modified)
    vim.cmd("NoetherTexTemplate paper")
    assert.equals(lib .. "/templates/paper.tex", vim.api.nvim_buf_get_name(0))
    assert.is_true(vim.bo.modified)
    has(text(), "{amsart}")
  end)

  it("explains the fields in your copy of a built-in one, and not in a document", function()
    templates.edit("homework")
    has(text(), "<<cursor>>    where you start writing")
    vim.cmd("silent write")
    local mine = vim.tbl_filter(function(t) return t.name == "homework" end,
      require("noethervim-tex.preamble").templates(0))
    assert.equals(1, #mine)
    assert.is_true(mine[1].replaces)
    local rendered = require("noethervim-tex.preamble").render(0, mine[1].path, { mode = "inline", vars = {} })
    assert.equals("\\documentclass[11pt]{article}", rendered.lines[1])
  end)

  it("copies a template to a new name, and a taken name opens what has it", function()
    local input, answer = vim.ui.input, "my homework"
    vim.ui.input = function(_, on_done) on_done(answer) end
    local homework = vim.tbl_filter(function(t) return t.name == "homework" end,
      require("noethervim-tex.preamble").templates(0))[1]
    templates.copy(homework)
    local name, body = vim.api.nvim_buf_get_name(0), text()
    answer = "notes"
    templates.copy(homework)
    vim.ui.input = input
    assert.equals(lib .. "/templates/my-homework.tex", name)
    has(body, "\\newenvironment{problem}")
    assert.equals("% Mine\n\\documentclass{book}", text())
  end)

  it("makes a usable file name of what was typed", function()
    assert.equals("my-letter", templates.clean_name(" my letter.tex "))
    assert.equals("a-b", templates.clean_name("a/b"))
    assert.is_nil(templates.clean_name("  "))
    assert.is_nil(templates.clean_name(".."))
  end)
end)
