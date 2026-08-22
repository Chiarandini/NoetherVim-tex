-- noethervim-tex.paragraph spec.
--
-- Exercises the boundary rules through `_block`, which returns the first and
-- last line of the writing paragraph containing a given line. The mini.ai and
-- fallback wiring on top of it is a few lines of plumbing; the rules are what
-- can go quietly wrong.

local paragraph = require("noethervim-tex.paragraph")

--- Load `lines` into a scratch buffer and return the text of the writing
--- paragraph containing `lnum`, lines joined with " / ".
local function block(lines, lnum, ai_type, plain)
  vim.cmd("enew!")
  vim.api.nvim_buf_set_lines(0, 0, -1, false, lines)
  vim.api.nvim_win_set_cursor(0, { lnum, 0 })
  local first, last = paragraph._block(lnum, ai_type or "i", plain)
  return table.concat(vim.list_slice(lines, first, last), " / ")
end

describe("paragraph._block", function()
  before_each(function() paragraph.setup({}) end)

  describe("display math", function()
    local doc = {
      "Let $X$ be a space. Then",   -- 1
      "\\begin{align*}",            -- 2
      "  a &= b",                   -- 3
      "\\end{align*}",              -- 4
      "and therefore it is nice.",  -- 5
    }

    it("stops before an environment that opens mid-paragraph", function()
      assert.are.equal("Let $X$ be a space. Then", block(doc, 1))
    end)
    it("starts again after the environment closes", function()
      assert.are.equal("and therefore it is nice.", block(doc, 5))
    end)
    it("gives the math body when the cursor is inside it", function()
      assert.are.equal("  a &= b", block(doc, 3))
    end)
    it("treats a delimiter line as a paragraph of its own", function()
      assert.are.equal("\\begin{align*}", block(doc, 2))
    end)

    it("bounds on \\[ and \\]", function()
      local d = { "Before.", "\\[", "  x = y", "\\]", "After." }
      assert.are.equal("Before.", block(d, 1))
      assert.are.equal("  x = y", block(d, 3))
      assert.are.equal("After.",  block(d, 5))
    end)

    it("bounds on $$", function()
      local d = { "Before.", "$$", "  z = 1", "$$", "After." }
      assert.are.equal("Before.", block(d, 1))
      assert.are.equal("  z = 1", block(d, 3))
    end)
  end)

  describe("lists", function()
    local list = {
      "Consider the following.",   -- 1
      "\\begin{itemize}",          -- 2
      "  \\item first item",       -- 3
      "        continued here",    -- 4
      "  \\item second item",      -- 5
      "\\end{itemize}",            -- 6
      "After the list.",           -- 7
    }

    it("takes an item together with its continuation lines", function()
      assert.are.equal("  \\item first item /         continued here", block(list, 3))
    end)
    it("reaches back up to the \\item from a continuation line", function()
      assert.are.equal("  \\item first item /         continued here", block(list, 4))
    end)
    it("ends an item at the next \\item", function()
      assert.are.equal("  \\item second item", block(list, 5))
    end)
    it("keeps the writing either side of the list separate", function()
      assert.are.equal("Consider the following.", block(list, 1))
      assert.are.equal("After the list.",         block(list, 7))
    end)
  end)

  describe("sectioning", function()
    it("stops at a plain \\section", function()
      local d = { "\\section{Next}", "Opening words." }
      assert.are.equal("\\section{Next}", block(d, 1))
      assert.are.equal("Opening words.",  block(d, 2))
    end)
    it("stops at a starred and bracketed section", function()
      local d = { "\\section*[Short]{Long}", "Body text." }
      assert.are.equal("Body text.", block(d, 2))
    end)
    it("stops at every level from \\part to \\subparagraph", function()
      for _, name in ipairs({ "part", "chapter", "subsection", "subsubsection",
                              "paragraph", "subparagraph" }) do
        local d = { "Above.", "\\" .. name .. "{X}", "Below." }
        assert.are.equal("Above.", block(d, 1))
        assert.are.equal("Below.", block(d, 3))
      end
    end)
    it("does not stop at a macro that merely starts like one", function()
      local d = { "\\sectionsomething is text", "more text" }
      assert.are.equal("\\sectionsomething is text / more text", block(d, 1))
    end)
  end)

  describe("plain runs and blank lines", function()
    local prose = { "One line.", "Two line.", "Three line.", "", "Other." }

    it("joins consecutive lines of writing", function()
      assert.are.equal("One line. / Two line. / Three line.", block(prose, 2))
    end)
    it("treats a run of blank lines as its own block", function()
      assert.are.equal("", block(prose, 4))
    end)
    it("takes the trailing blank line for `a`", function()
      assert.are.equal("One line. / Two line. / Three line. / ", block(prose, 2, "a"))
    end)
    it("falls back to the leading blank line when there is no trailing one", function()
      assert.are.equal(" / Other.", block(prose, 5, "a"))
    end)
  end)

  describe("plain mode (the displaced blank-line paragraph)", function()
    local doc = {
      "Let $X$ be a space. Then",   -- 1
      "\\begin{align*}",            -- 2
      "  a &= b",                   -- 3
      "\\end{align*}",              -- 4
      "and therefore it is nice.",  -- 5
      "",                           -- 6
      "Next one.",                  -- 7
    }

    it("ignores every structural boundary", function()
      local all = table.concat(vim.list_slice(doc, 1, 5), " / ")
      assert.are.equal(all, block(doc, 1, "i", true))
      assert.are.equal(all, block(doc, 3, "i", true))
      assert.are.equal(all, block(doc, 5, "i", true))
    end)
    it("still stops at a blank line", function()
      assert.are.equal("Next one.", block(doc, 7, "i", true))
    end)
    it("differs from the structural object at the same line", function()
      assert.are_not.equal(block(doc, 1, "i", true), block(doc, 1, "i", false))
    end)
    it("takes the trailing blank line for `a`", function()
      assert.are.equal(table.concat(vim.list_slice(doc, 1, 6), " / "),
        block(doc, 1, "a", true))
    end)
  end)

  describe("options", function()
    it("restricts boundaries to the named environments", function()
      paragraph.setup({ environments = { "align" } })
      local d = { "Text here.", "\\begin{itemize}", "\\item a", "\\end{itemize}" }
      assert.are.equal("Text here. / \\begin{itemize}", block(d, 1))
    end)
    it("can leave \\item alone", function()
      paragraph.setup({ items = false })
      local d = { "\\item one", "\\item two" }
      assert.are.equal("\\item one / \\item two", block(d, 1))
    end)
    it("can leave sectioning alone", function()
      paragraph.setup({ sections = false })
      local d = { "Above.", "\\section{X}", "Below." }
      assert.are.equal("Above. / \\section{X} / Below.", block(d, 1))
    end)
  end)
end)
