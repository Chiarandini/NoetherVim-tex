--- noethervim-tex — LaTeX companion plugin for NoetherVim.
---
--- Provides:
---   • LuaSnip snippet collection   (LuaSnip/tex/)
---   • Treesitter queries            (queries/latex/)
---   • Preamble fragments and templates (preamble.lua: `@` completion in
---     sources/preambles.lua, :NoetherTexNew, :NoetherTexFragment), and
---     making templates (templates.lua: :NoetherTexTemplate,
---     :NoetherTexSaveTemplate)
---   • Treesitter navigation motions (]g [g ]p [p ]P [P ]x [x ]X [X)
---   • Writing-paragraph text object (ig/ag — a paragraph that stops at
---     display math, environments, \item and sectioning)
---
--- Setup:
---   require("noethervim-tex").setup({
---     preamble = {                           -- fragments and templates
---       folders = { "preamble",              -- relative: the project, \input
---                   "~/my/preambles/" },     -- absolute: your library
---       mode    = "vendor",                  -- library fragments: copy into
---                                            --   the project, or "inline"
---     },
---     extra_snippet_paths = { "~/my/snippets/" },  -- additional LuaSnip load paths
---     textobjects = true,                    -- default: true
---     paragraph = {                          -- default: enabled on ig/ag
---       key = "g",                           -- bound as ig / ag
---       override_paragraph = false,          -- true swaps: ip = writing,
---                                            --   ig = plain blank-line
---       environments = "all",                -- or { "align", "itemize", ... }
---     },
---     accent_spell = {                       -- default: enabled, INFO severity
---       enabled = true,
---       severity = vim.diagnostic.severity.INFO,
---       debounce_ms = 250,
---       decoder_extras = {},                 -- e.g. { ['"y'] = 'ÿ' }
---     },
---   })
---
--- Writing custom snippets:
---   Create .lua files in ~/.config/<appname>/LuaSnip/tex/.
---   LuaSnip auto-loads them alongside the plugin's built-in snippets.
---   Access helper functions via:
---     local helper = require("noethervim-tex").luasnip_helper
---     local tex_utils = helper.tex_utils
---     local get_visual = helper.get_visual_node

local M = {}

-- Resolve the noethervim-tex root dir (two levels up from this file:
-- init.lua → noethervim-tex/ → lua/ → root).
local _root = vim.fn.fnamemodify(
  debug.getinfo(1, "S").source:sub(2),
  ":h:h:h"
)

--- Stored configuration, readable by other modules (e.g. sources/preambles.lua).
M.config = {}

--- Load the snippet collections.
---
--- With snipdex managing snippets (it claims this plugin: it reads its
--- snippet-collections.json), snipdex loads them, and which are on is its
--- business: `snippets = { conventions, acronyms }` is no longer read
--- there (NoetherVim's converter moves it into snippet-policy.json once).
--- Extra paths become roots of yours, which snipdex registers. Without
--- snipdex, or under a plugin manager it does not know (then it claims
--- nothing), this loads them itself, as it always has.
function M.load_snippets()
  local ok_sd, sd = pcall(require, "snipdex")
  if ok_sd and type(sd.claims) == "function" and sd.claims(_root) then
    for _, path in ipairs(M.config.extra_snippet_paths) do
      sd.add_user_root({ path = vim.fn.expand(path) })
    end
    return "snipdex"
  end

  local ok_ls, loaders = pcall(require, "luasnip.loaders.from_lua")
  if not ok_ls then return nil end
  loaders.lazy_load({ paths = _root .. "/LuaSnip/" })

  -- The optional sets live outside LuaSnip/ precisely so that the tree
  -- above can stay an unconditional load. Opting in adds a path rather
  -- than filtering a list, so a set that is off costs nothing to skip.
  for name, dir in pairs({ conventions = "conventions", acronyms = "acronyms" }) do
    if M.config.snippets[name] then
      loaders.lazy_load({ paths = _root .. "/snippets/" .. dir .. "/" })
    end
  end

  -- Load any extra user-specified snippet paths.
  --
  -- lazy_paths, not paths, and only here: the two loads above name
  -- directories that ship with the plugin, so they exist by construction,
  -- while an extra path is the reader's own and may well be set before the
  -- directory is made. A `paths` root that does not exist when this runs is
  -- dropped with nothing but a line in LuaSnip's log, and creating the
  -- directory afterwards changes nothing until the next restart.
  -- lazy_paths watches the parent for its creation instead.
  --
  -- Empty `paths` is load-bearing rather than decorative: omitting the key
  -- does not mean "no eager paths", it falls back to scanning runtimepath
  -- for `luasnippets/` directories.
  for _, path in ipairs(M.config.extra_snippet_paths) do
    loaders.lazy_load({ paths = {}, lazy_paths = { vim.fn.expand(path) } })
  end
  return "self"
end

function M.setup(opts)
  opts = opts or {}

  -- Where preamble fragments and templates live, searched in order. A
  -- relative entry is resolved against the document by walking up from it,
  -- so a project's own `preamble/` is found from a chapter file and is
  -- referenced with `\input`; an absolute entry is your library. A library
  -- fragment is never referenced by path: `mode` decides whether it is
  -- copied into the project ("vendor") or pasted inline. Same shape as
  -- `figure_folders`, deliberately.
  local preamble_mod = require("noethervim-tex.preamble")
  local preamble = vim.tbl_extend("force", {
    folders = preamble_mod.DEFAULT_FOLDERS,
    mode    = "vendor",
    hint    = true,
    vars    = {},
  }, opts.preamble or {})
  if not preamble_mod.MODES[preamble.mode] then
    vim.notify(("noethervim-tex: preamble.mode must be \"vendor\" or \"inline\", got %s; using \"vendor\"")
      :format(vim.inspect(preamble.mode)), vim.log.levels.WARN)
    preamble.mode = "vendor"
  end

  -- Store resolved configuration for other modules to read.
  M.config = {
    preamble            = preamble,
    extra_snippet_paths = opts.extra_snippet_paths or {},
    -- `false` disables the motions entirely; a table configures them (which
    -- environment names each one matches, and which keys it binds). See
    -- noethervim-tex.treesitter_textobjects.
    textobjects         = opts.textobjects,
    -- Colours the label in `\begin{thm}{Name}{label}`; `false`
    -- switches it off. See noethervim-tex.theorem_highlight.
    theorem_highlight   = opts.theorem_highlight,
    -- Where the figures source looks, relative to the document. First
    -- one that exists wins; a string, absolute path, or function is fine.
    figure_folders      = opts.figure_folders or { "figures", "images" },
    -- Ordered substitutions that shorten the label `makeRefTag` builds from
    -- a title, as `{ abbreviations = {{from, to}, ...}, acronyms = {...} }`.
    -- Empty by default: turning "Cohomology" into "Cohom" is a writing style,
    -- not a fact about LaTeX, so the vocabulary belongs to whoever writes it.
    ref_tag             = opts.ref_tag or {},
    -- `{ acronyms = { "DVR", ... } }`: words that title-casing would otherwise
    -- render "Dvr". Empty by default, for the same reason as ref_tag.
    titlecase           = opts.titlecase or {},
    -- Snippet sets beyond the ones that work in any LaTeX document.
    -- Both default off: a snippet that emits an environment the reader's
    -- preamble has never declared is worse than no snippet.
    --   conventions  theorem family in the two-argument
    --                `\begin{defn}{Name}{label}` form, with an \index entry.
    --                Needs the declarations `:thmset` writes.
    --   acronyms     prose shorthand (wlog, tfae, iff, ...). No dependency;
    --                off because it is one writer's voice, not a default.
    -- With snipdex managing snippets this is not read: the manifest
    -- (snippet-collections.json) declares both sets off by default, and
    -- snipdex's choices switch them (see M.load_snippets).
    snippets            = vim.tbl_extend("force",
      { conventions = false, acronyms = false }, opts.snippets or {}),
    -- `follow = false` skips the autocmd and the command entirely; a table
    -- is passed through to noethervim-tex.follow (event, debounce).
    follow              = opts.follow,
    -- Writing-paragraph text object. `false` skips it; a table is passed
    -- through to noethervim-tex.paragraph (key, override_paragraph,
    -- environments, items, sections).
    paragraph           = opts.paragraph,
  }

  -- "snipdex" or "self": who loads the snippets (checked by tests).
  M.snippets_loaded_by = M.load_snippets()

  -- Register LaTeX-specific treesitter navigation keybindings. The option is
  -- passed through untouched: the module owns the on/off decision, so that
  -- `textobjects = false` clears a previous registration rather than merely
  -- skipping a new one.
  require("noethervim-tex.treesitter_textobjects").setup(M.config.textobjects)

  -- Theorem-tag highlighting. Same contract: the module owns the on/off
  -- decision so that switching it off also clears what it drew.
  require("noethervim-tex.theorem_highlight").setup(M.config.theorem_highlight)

  -- Wire up the accent spell-check feature.  setup() patches defaults
  -- and applies any decoder_extras; autocmds and user commands are
  -- registered unconditionally in plugin/noethervim_tex.lua at plugin
  -- load, so they work even if the user never calls this setup().
  require("noethervim-tex.accent_spell").setup(opts.accent_spell)

  -- Writing-paragraph text object (ig/ag, optionally ip/ap). Registered
  -- unless switched off; the module owns its own FileType autocmd.
  if M.config.paragraph ~= false then
    require("noethervim-tex.paragraph").setup(
      type(M.config.paragraph) == "table" and M.config.paragraph or {})
  end

  -- One line of virtual text in an empty .tex buffer, naming the command
  -- that starts it from a template. Shown only when templates exist.
  preamble_mod.setup_hint(M.config.preamble.hint)

  -- PDF-follows-cursor. Registered always, enabled per buffer on request:
  -- the autocmd returns on its first line unless the buffer asked for it.
  if M.config.follow ~= false then
    require("noethervim-tex.follow").setup(
      type(M.config.follow) == "table" and M.config.follow or {})
  end
end

--- Helper functions for LuaSnip tex snippets.
--- Public API — use from custom snippet files:
---   local helper = require("noethervim-tex").luasnip_helper
---   local tex_utils = helper.tex_utils
M.luasnip_helper = require("noethervim-tex.luasnip_helper")

return M
