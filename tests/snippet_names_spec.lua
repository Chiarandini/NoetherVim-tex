-- Every snippet's name is unique within its file, counted over both
-- returned tables (snippets and autosnippets). snipdex names a snippet by
-- its collection, file and name; a name that repeats in a file names no
-- snippet, and the snippet can then be switched only with its file.

local root = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":h:h")
local has_luasnip = pcall(require, "luasnip")

--- The snippet files, relative to the plugin.
local function files()
  local out = {}
  for _, pattern in ipairs({ "LuaSnip/tex/*.lua", "snippets/*/tex/*.lua" }) do
    for _, f in ipairs(vim.fn.globpath(root, pattern, false, true)) do
      out[#out + 1] = f
    end
  end
  table.sort(out)
  return out
end

--- Both tables a snippet file returns, loaded in LuaSnip's snippet
--- environment as its loader does.
local function load(path)
  local env = setmetatable({}, { __index = function(_, k)
    local snip_env = require("luasnip.session").config.snip_env
    if snip_env[k] ~= nil then return snip_env[k] end
    return _G[k]
  end })
  local chunk = assert(loadfile(path))
  setfenv(chunk, env)
  local snippets, autosnippets = chunk()
  return snippets or {}, autosnippets or {}
end

describe("snippet names", function()
  if not has_luasnip then
    pending("LuaSnip is not installed in a lazy root this suite knows")
    return
  end
  require("luasnip").setup({})
  package.path = root .. "/lua/?.lua;" .. root .. "/lua/?/init.lua;" .. package.path

  it("finds the snippet files", function()
    assert.is_true(#files() >= 7)
  end)

  for _, path in ipairs(files()) do
    local rel = path:sub(#root + 2)
    it("are unique within " .. rel, function()
      local snippets, autosnippets = load(path)
      local seen, repeated = {}, {}
      for _, list in ipairs({ snippets, autosnippets }) do
        for _, s in ipairs(list) do
          local name = s.name
          if name and name ~= "" then
            if seen[name] then repeated[#repeated + 1] = ("%q (%s and %s)"):format(name, seen[name], s.trigger) end
            seen[name] = seen[name] or s.trigger
          end
        end
      end
      assert.are.same({}, repeated)
    end)
  end
end)
