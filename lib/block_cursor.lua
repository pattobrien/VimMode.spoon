local AccessibilityBuffer = dofile(vimModeScriptPath .. "lib/accessibility_buffer.lua")

local BlockCursor = {}

local rectangleElementIndex = 1

function BlockCursor:new(vim)
  local canvas = hs.canvas.new({ x = 0, y = 0, h = 1, w = 1 })

  canvas:level('overlay')
  canvas:insertElement(
    {
      type = 'rectangle',
      action = 'fill',
      frame = { x = "0%", y = "0%", h = "100%", w = "100%", },
      withShadow = false
    },
    rectangleElementIndex
  )

  local cursor = {
    canvas = canvas,
    vim = vim,
  }

  setmetatable(cursor, self)
  self.__index = self

  cursor.redrawTimer = hs.timer.new(1 / 60, function()
    local result = cursor:_renderFrame()

    if not result then
      cursor:hide()
    end
  end)

  return cursor
end

function BlockCursor:updateColor()
  self.canvas:elementAttribute(
    rectangleElementIndex,
    'fillColor',
    self.vim.config.blockCursor.color
  )
end

function BlockCursor:show()
  if self.canvas:isShowing() then return nil end

  self:updateColor()
  self.redrawTimer:start()
  self.canvas:show()
end

function BlockCursor:hide()
  if not self.canvas:isShowing() then return nil end

  self.canvas:hide()
  self.redrawTimer:stop()
end

-- Get the { h, w, x, y } box that the cursor should cover, or `nil` if there is
-- nowhere to draw it.
function BlockCursor:_getBounds(buffer)
  local location = buffer:getSelectionRange().location
  local char = buffer:getStringAt(location)
  local prevChar = buffer:getStringAt(location - 1)

  local isEndOfLine = char == nil or char == "\n"

  -- There is no character to cover at the end of a line, so draw a cell the
  -- size of the previous character to the right of it.
  if isEndOfLine and prevChar and prevChar ~= "\n" then
    if not buffer:isVisibleAt(location - 1) then return nil end

    local bounds = buffer:getBoundsAt(location - 1)
    if not bounds then return nil end

    return {
      x = bounds.x + bounds.w,
      y = bounds.y,
      h = bounds.h,
      w = bounds.w,
    }
  end

  -- We don't want to draw the cursor if it's scrolled out of view, or on an
  -- empty last line
  if not buffer:isVisibleAt(location) then return nil end

  local bounds = buffer:getBoundsAt(location)
  if not bounds then return nil end

  -- A newline is as wide as the rest of its line.
  if char == "\n" then
    bounds.w = math.min(bounds.w, bounds.h / 2)
  end

  return bounds
end

-- Renders a single frame. Returns `true` if successful.
function BlockCursor:_renderFrame()
  local buffer = AccessibilityBuffer:new(self.vim)
  if not buffer:isValid() then return false end

  local bounds = self:_getBounds(buffer)
  if not bounds then return false end

  -- chrome doesn't have good support for AXBoundsForRange and returns a 0-sized
  -- bounds:
  --
  -- https://groups.google.com/a/chromium.org/g/chromium-accessibility/c/eB34iqVFAu8
  if bounds.h == 0 or bounds.w == 0 then return false end

  -- move the position and resize
  self.canvas:topLeft({ x = bounds.x, y = bounds.y })
  self.canvas:size({ h = bounds.h, w = bounds.w })

  return true
end

return BlockCursor
