local keys = {}

local shifted = {
  ["$"] = "4",
  ["^"] = "6",
  ["("] = "9",
}

local function toKeystroke(key, enterHotKey)
  if key == "<Esc>" then return enterHotKey end

  local control = key:match("^<C%-(%l)>$")
  if control then return { { "ctrl" }, control } end

  if shifted[key] then return { { "shift" }, shifted[key] } end
  if key:match("^%u$") then return { { "shift" }, key:lower() } end
  if key:match("^[%l%d]$") then return { {}, key } end

  error("no keystroke for " .. key)
end

-- Turns keys in Vim notation into a list of { mods, key }.
function keys.parse(notation, enterHotKey)
  local keystrokes = {}
  local position = 1

  while position <= #notation do
    local key = notation:match("^<[^>]+>", position) or
      notation:sub(position, position)

    table.insert(keystrokes, toKeystroke(key, enterHotKey))
    position = position + #key
  end

  return keystrokes
end

return keys
