-- Who loads the snippet collections (snipdex design §16): snipdex, when it
-- claims this plugin, with extra paths handed over as roots of yours; else
-- this plugin, as it always has.

local root = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":h:h")

local function fresh(snipdex)
  package.loaded["noethervim-tex"] = nil
  package.loaded["snipdex"] = snipdex
  local tex = require("noethervim-tex")
  tex.config = { extra_snippet_paths = { "~/my/snippets" }, snippets = { conventions = true, acronyms = false } }
  return tex
end

describe("load_snippets", function()
  after_each(function() package.loaded["snipdex"] = nil end)

  it("leaves them to snipdex when it claims the plugin, extra paths as your roots", function()
    local claimed, roots = nil, {}
    local tex = fresh({
      claims = function(dir) claimed = dir return true end,
      add_user_root = function(spec) roots[#roots + 1] = spec.path return "@user/snippets" end,
    })
    local lazy_loads = 0
    package.loaded["luasnip.loaders.from_lua"] = { lazy_load = function() lazy_loads = lazy_loads + 1 end }
    assert.are.equal("snipdex", tex.load_snippets())
    assert.are.equal(vim.fs.normalize(root), vim.fs.normalize(claimed))
    assert.are.same({ vim.fn.expand("~/my/snippets") }, roots)
    assert.are.equal(0, lazy_loads)
  end)

  it("loads them itself when snipdex claims nothing", function()
    local tex = fresh({ claims = function() return false end, add_user_root = function() error("not called") end })
    local paths = {}
    package.loaded["luasnip.loaders.from_lua"] = { lazy_load = function(o)
      paths[#paths + 1] = o.paths and type(o.paths) == "string" and o.paths:sub(#root + 2) or ("lazy:" .. o.lazy_paths[1])
    end }
    assert.are.equal("self", tex.load_snippets())
    assert.are.same({ "LuaSnip/", "snippets/conventions/", "lazy:" .. vim.fn.expand("~/my/snippets") }, paths)
  end)

  it("loads them itself without snipdex", function()
    local tex = fresh(nil)
    package.preload["snipdex"] = function() error("not installed") end
    package.loaded["luasnip.loaders.from_lua"] = { lazy_load = function() end }
    assert.are.equal("self", tex.load_snippets())
    package.preload["snipdex"] = nil
  end)
end)
