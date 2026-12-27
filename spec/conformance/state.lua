-- Both ends report a state as { mode, text, location, length }, where
-- `location` and `length` are the AXSelectedTextRange of the field.
--
-- Neovim's cursor is *on* a character, given as a row and a byte column.
-- VimMode's caret is *between* characters, and stands for the character that
-- follows it. So a cursor on the character at offset N is a caret at location N:
--
--   * in insert mode both are between characters, and agree as they are
--   * in visual mode Neovim includes the characters under both ends, so the
--     selection is one longer than the distance between the ends
--
-- Neovim counts bytes and AXSelectedTextRange counts UTF-16 units, so the cases
-- have to be ASCII.
local state = {}

local neovimModes = { n = "normal", i = "insert", v = "visual" }

local function getOffset(lines, position)
  local offset = position.column

  for row = 1, position.row - 1 do
    offset = offset + #lines[row] + 1
  end

  return offset
end

function state.fromNeovim(mode, lines, cursor, anchor)
  local location = getOffset(lines, cursor)
  local length = 0

  if mode == "v" then
    local other = getOffset(lines, anchor)

    length = math.abs(location - other) + 1
    location = math.min(location, other)
  end

  return {
    mode = neovimModes[mode] or error("unexpected Neovim mode: " .. mode),
    text = table.concat(lines, "\n"),
    location = location,
    length = length,
  }
end

function state.fromVimMode(mode, text, range)
  return {
    mode = mode,
    text = text,
    location = range.location,
    length = range.length,
  }
end

function state.isEqual(a, b)
  return a.mode == b.mode and
    a.text == b.text and
    a.location == b.location and
    a.length == b.length
end

-- Marks the caret or both ends of the selection with a "|", as the feature
-- specs do.
function state.format(value)
  local finish = value.location + value.length
  local marked = value.text:sub(1, value.location) .. "|"

  if value.length > 0 then
    marked = marked .. value.text:sub(value.location + 1, finish) .. "|"
  end

  marked = marked .. value.text:sub(finish + 1)

  return value.mode .. ":" .. marked:gsub("\n", "\\n")
end

return state
