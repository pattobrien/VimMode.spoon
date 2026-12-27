-- Runs every case in expected.lua against a real TextEdit document, and writes
-- one tab-separated line per case, then a line starting with "done":
--
--   status, name, keys, start, expected, actual
--
-- It has to be executed by Hammerspoon, in a session where TextEdit can keep the
-- focus until it's done. Use run.sh, or do the same from the `hs` CLI:
--
--   VimModeConformance = { spoon = "/path/to/VimMode.spoon", output = "/tmp/out.txt" }
--   dofile("/path/to/spec/conformance/run.lua")
--
-- `spoon` is the tree to test, and defaults to the one that this file is in. It's
-- loaded next to any VimMode that is already running, with its own enter hotkey.
local directory = debug.getinfo(1, "S").source:match("^@(.*/)")

local cases = dofile(directory .. "expected.lua")
local keys = dofile(directory .. "keys.lua")
local state = dofile(directory .. "state.lua")

local options = VimModeConformance or {}
VimModeConformance = nil

local spoon = options.spoon or directory .. "../.."
local output = options.output or "/tmp/vimmode/result.txt"

local enterHotKey = { { "ctrl", "alt" }, ";" }
local secondsBeforeKeys = 0.15
local secondsBetweenKeys = 0.2
local secondsAfterKeys = 0.4

local documentName = "vimmode-conformance-" .. os.time()
local results = assert(io.open(output, "w"))
local previousScriptPath = vimModeScriptPath
local previousClipboard = hs.pasteboard.getContents()
local counts = { PASS = 0, FAIL = 0, ERROR = 0 }
local vim = nil

-- Hammerspoon stops timers that get garbage collected
VimModeConformanceTimers = {}

local function record(...)
  results:write(table.concat({ ... }, "\t") .. "\n")
  results:flush()
end

local function getField()
  local application = hs.application.frontmostApplication()
  local window = hs.window.focusedWindow()

  if not application or application:name() ~= "TextEdit" then return nil end
  if not window or not window:title():find(documentName, 1, true) then return nil end

  local element = hs.axuielement
    .systemWideElement()
    :attributeValue("AXFocusedUIElement")

  if not element or element:attributeValue("AXRole") ~= "AXTextArea" then
    return nil
  end

  return element
end

local function finish(reason)
  if vim then
    if not vim:isMode("insert") then vim:exit() end

    vim:disable()
    vim.appWatcher:stop()
    vim.focusWatcher:stop()
    vim:disableHotPatcher()
  end

  vimModeScriptPath = previousScriptPath
  if previousClipboard then hs.pasteboard.setContents(previousClipboard) end

  record(string.format(
    "done passed=%d failed=%d errors=%d cases=%d %s",
    counts.PASS, counts.FAIL, counts.ERROR, #cases, reason
  ))
  results:close()
end

local function after(seconds, fn)
  table.insert(VimModeConformanceTimers, hs.timer.doAfter(seconds, function()
    local ok, message = xpcall(fn, debug.traceback)
    if not ok then finish("aborted: " .. message:gsub("\n", " ")) end
  end))
end

local function readState(field)
  return state.fromVimMode(
    vim.mode,
    field:attributeValue("AXValue"),
    field:attributeValue("AXSelectedTextRange")
  )
end

local function pressKeys(keystrokes, onPressed)
  local function press(index)
    local keystroke = keystrokes[index]
    if not keystroke then return after(secondsAfterKeys, onPressed) end
    if not getField() then return finish("aborted: lost the focus") end

    hs.eventtap.keyStroke(keystroke[1], keystroke[2], 10000)
    after(secondsBetweenKeys, function() press(index + 1) end)
  end

  press(1)
end

-- TextEdit adds a change to the previous undo step until the user moves the
-- caret, and then `u` brings back the text of an earlier case.
local function startUndoStep(field, onStarted)
  field:setAttributeValue("AXSelectedTextRange", { location = 0, length = 0 })
  hs.eventtap.keyStroke({}, "right", 10000)
  after(secondsBeforeKeys, onStarted)
end

local function runCase(index)
  local case = cases[index]
  if not case then return finish("ok") end

  local field = getField()
  if not field then return finish("aborted: lost the focus") end

  local start = {
    mode = "insert",
    text = case.text,
    location = case.start,
    length = 0
  }

  local function report(status, actual)
    counts[status] = counts[status] + 1

    record(
      status,
      case.name,
      case.keys,
      state.format(start),
      state.format(case.expected),
      state.format(actual)
    )

    runCase(index + 1)
  end

  if not vim:isMode("insert") then vim:exit() end

  field:setAttributeValue("AXValue", case.text)

  hs.pasteboard.clearContents()
  if case.clipboard then hs.pasteboard.setContents(case.clipboard) end

  local function pressCaseKeys()
    local before = readState(field)
    local isClipboardReady = not case.clipboard or
      hs.pasteboard.getContents() == case.clipboard

    if not state.isEqual(before, start) or not isClipboardReady then
      return report("ERROR", before)
    end

    pressKeys(keys.parse(case.keys, enterHotKey), function()
      if not getField() then return finish("aborted: lost the focus") end

      local actual = readState(field)
      report(state.isEqual(actual, case.expected) and "PASS" or "FAIL", actual)
    end)
  end

  startUndoStep(field, function()
    field:setAttributeValue("AXSelectedTextRange", {
      location = case.start,
      length = 0
    })

    after(secondsBeforeKeys, pressCaseKeys)
  end)
end

local function runCases()
  vim = dofile(spoon .. "/init.lua"):new()

  vim
    :shouldShowAlertInNormalMode(false)
    :shouldDimScreenInNormalMode(false)
    :bindHotKeys({ enter = enterHotKey })

  if not vim:canUseAdvancedMode() then
    return finish("aborted: no advanced mode")
  end

  runCase(1)
end

local function waitForField(attempts)
  if getField() then return after(1, runCases) end
  if attempts == 0 then return finish("aborted: TextEdit never got the focus") end

  after(0.5, function() waitForField(attempts - 1) end)
end

local path = "/tmp/" .. documentName .. ".txt"
assert(io.open(path, "w")):close()
hs.task.new("/usr/bin/open", nil, { "-a", "TextEdit", path }):start()

waitForField(30)
