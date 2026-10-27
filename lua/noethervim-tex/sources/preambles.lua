-- blink.cmp source for preamble fragments.
--
-- Type `@` at the start of a line in a preamble to list the fragments in your
-- preamble folders. What accepting writes follows the folder (see
-- noethervim-tex.preamble): a project fragment is referenced with `\input`; a
-- library fragment is copied into the project and referenced, or pasted
-- inline, per `preamble.mode`.

local preamble = require("noethervim-tex.preamble")

--- Documentation windows are for reading, not for scrolling 700 lines.
local PREVIEW_LINES = 40

local function preview(body, extra)
  local shown, trailer = body, ""
  if #body > PREVIEW_LINES then
    shown = vim.list_slice(body, 1, PREVIEW_LINES)
    trailer = ("\n\n_%d more lines_"):format(#body - PREVIEW_LINES)
  end
  return extra .. "\n\n```tex\n" .. table.concat(shown, "\n") .. "\n```" .. trailer
end

local Source = {}

function Source.new(_, _config)
  return setmetatable({}, { __index = Source })
end

function Source:get_trigger_characters()
  return { "@" }
end

function Source:get_completions(context, callback)
  local bufnr = vim.api.nvim_get_current_buf()
  local col = context.cursor[2]
  local row0 = context.cursor[1] - 1

  local function done(items)
    callback({ is_incomplete_forward = true, is_incomplete_backward = true, items = items })
  end

  local before = string.sub(context.line, 1, col)
  if not before:match("^@[%w%-_%.%+]*$") or not preamble.accepts_fragment(bufnr, row0) then
    return done({})
  end

  local function edit(newText)
    return {
      newText = newText,
      range = {
        start = { line = row0, character = 0 },
        ["end"] = { line = row0, character = col },
      },
    }
  end

  -- Rescanned per request, so a fragment added mid-session shows up without
  -- restarting Neovim.
  local fragments = preamble.fragments(bufnr)
  local kinds = require("blink.cmp.types").CompletionItemKind

  if #fragments == 0 then
    -- Name the remedy rather than showing an empty menu. Accepting puts
    -- back the `@` that was typed, so this cannot cost anything.
    local lines = { "No preamble fragments found.", "", "Create a `.tex` file in one of:", "" }
    for _, entry in ipairs(preamble.config().folders) do
      lines[#lines + 1] = ("- `%s`%s"):format(entry,
        preamble._is_absolute(vim.fn.expand(entry)) and " (your library)"
          or " (the project's, beside or above the document)")
    end
    lines[#lines + 1] = ""
    lines[#lines + 1] = "Its first `%` comment line becomes its description here."
    return done({ {
      label = "no preamble fragments",
      filterText = "",
      kind = kinds.Text,
      labelDetails = { description = "noethervim-tex" },
      documentation = { kind = "markdown", value = table.concat(lines, "\n") },
      textEdit = edit("@"),
    } })
  end

  local mode = preamble.config().mode
  local current = preamble.preamble_lines(bufnr)
  local have = preamble.included(current)
  local items = {}
  for _, fragment in ipairs(fragments) do
    local body = preamble._read_body(fragment.path)
    if body then
      local plan = preamble.plan(bufnr, fragment, mode)
      local header = preamble.header(fragment.path)
      local problems = preamble.problems(fragment, current)

      local notes = { preamble.describe(plan) }
      if have[fragment.name] then notes[#notes + 1] = "Already in this preamble." end
      if fragment.shadows then
        notes[#notes + 1] = ("Hides a %s fragment of the same name."):format(fragment.shadows)
      end
      for _, problem in ipairs(problems) do notes[#notes + 1] = "**" .. problem .. "**" end
      if header.desc then table.insert(notes, 1, header.desc) end

      local detail = "  " .. plan.how
      if have[fragment.name] then detail = detail .. ", included" end
      if #problems > 0 then detail = detail .. " !" end

      items[#items + 1] = {
        label = fragment.name,
        filterText = fragment.name,
        kind = kinds.Snippet,
        score_offset = have[fragment.name] and -5 or 0,
        labelDetails = { detail = detail, description = fragment.origin },
        documentation = { kind = "markdown", value = preview(body, table.concat(notes, "\n\n")) },
        textEdit = edit(table.concat(plan.lines, "\n")),
        data = { bufnr = bufnr, fragment = fragment, plan = plan },
      }
    end
  end

  done(items)
end

--- Accepting writes the text; a vendored fragment also needs its file copied
--- into the project, and the checks reported.
function Source:execute(_context, item, callback, default_implementation)
  local data = item.data
  local before = data and preamble.preamble_lines(data.bufnr)
  default_implementation()
  if data then preamble.finish(data.fragment, data.plan, before) end
  callback()
end

return Source
