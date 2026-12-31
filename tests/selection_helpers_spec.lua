-- The helpers that turn a visual selection into a node. LuaSnip hands the
-- selection over as a list of lines.

local has_luasnip = pcall(require, "luasnip")

describe("selection helpers", function()
  if not has_luasnip then
    pending("LuaSnip is not installed in a lazy root this suite knows")
    return
  end
  local helper = require("noethervim-tex.luasnip_helper")

  local function text(name, selected)
    local parent = { snippet = { env = { LS_SELECT_RAW = selected } } }
    local node = helper[name]({}, parent).nodes[1]
    return table.concat(node:get_static_text(), "\n")
  end

  it("give the selection back", function()
    assert.equals("  a\n  b", text("get_visual_node", { "  a", "  b" }))
    assert.equals("  a\n  b", text("get_visual_insert_node", { "  a", "  b" }))
  end)

  it("replace the first line's indentation with one space", function()
    local selected = { "\t  a", "  b" }
    assert.equals(" a\n  b", text("get_visual_space_insert_node", selected))
    assert.same({ "\t  a", "  b" }, selected)
    assert.equals(" a", text("get_visual_space_insert_node", { "a" }))
  end)

  it("leave an empty tabstop without a selection", function()
    for _, name in ipairs({ "get_visual_node", "get_visual_insert_node", "get_visual_space_insert_node" }) do
      assert.equals("", text(name, {}))
    end
  end)
end)
