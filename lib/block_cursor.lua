local AccessibilityBuffer = dofile(vimModeScriptPath .. "lib/accessibility_buffer.lua")

local BlockCursor = {}

local rectangleElementIndex = 1
local textElementIndex = 2

-- The native caret starts this far to the left of the character after it.
local caretOverhang = 1

-- Leaves room around the character for the overhang and for wide glyphs.
local canvasPadding = 4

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
  canvas:insertElement(
    { type = 'text', text = '', textLineBreak = 'clip' },
    textElementIndex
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
  local color = self.vim.config.blockCursor.color
  local rgb = hs.drawing.color.asRGB(color)

  self.isOpaque = rgb.alpha == 1
  self.textColor = self:_getTextColor(rgb)

  self.canvas:elementAttribute(rectangleElementIndex, 'fillColor', color)
end

function BlockCursor:show()
  if not self.canvas:isShowing() then
    self:updateColor()
    self.redrawTimer:start()
    self.canvas:show()
  end

  -- Waiting for the timer would leave the native caret uncovered for a moment.
  self:_renderFrame()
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

-- Get a color that's readable on top of the given RGB color.
function BlockCursor:_getTextColor(rgb)
  local luminance = 0.299 * rgb.red + 0.587 * rgb.green + 0.114 * rgb.blue

  return { white = luminance > 0.5 and 0.05 or 1, alpha = 1 }
end

-- Get the left edge of a block that also covers the native caret. It has to land
-- on a whole pixel, or the caret shows through the soft edge.
function BlockCursor:_getLeftEdge(x)
  return math.floor((x - caretOverhang) * 2) / 2
end

-- Get the character under the cursor and its font, or `nil` if we can't redraw
-- it.
function BlockCursor:_getGlyph(buffer)
  local location = buffer:getSelectionRange().location
  local char = buffer:getStringAt(location)
  if char == nil or char == "\n" then return { text = '' } end

  local font = buffer:getFontAt(location)
  if not font then return nil end

  -- System fonts have private names that only load by their family name.
  for _, name in ipairs({ font.AXFontName, font.AXFontFamily }) do
    if hs.styledtext.validFont(name) then
      return { text = char, font = name, size = font.AXFontSize }
    end
  end

  return nil
end

function BlockCursor:_drawTranslucent(bounds)
  self.canvas:topLeft({ x = bounds.x, y = bounds.y })
  self.canvas:size({ h = bounds.h, w = bounds.w })

  self.canvas[rectangleElementIndex].frame = {
    x = "0%", y = "0%", h = "100%", w = "100%"
  }
  self.canvas[textElementIndex].text = ''
end

function BlockCursor:_drawOpaque(bounds, glyph)
  local x = math.floor(bounds.x) - canvasPadding
  local y = math.floor(bounds.y)
  local offsetX = bounds.x - x
  local offsetY = bounds.y - y
  local left = self:_getLeftEdge(offsetX)

  self.canvas:frame({
    x = x,
    y = y,
    h = math.ceil(offsetY + bounds.h),
    w = math.ceil(offsetX + bounds.w),
  })

  self.canvas[rectangleElementIndex].frame = {
    x = left,
    y = offsetY,
    h = bounds.h,
    w = offsetX + bounds.w - left,
  }

  local text = self.canvas[textElementIndex]
  text.text = glyph.text

  if glyph.font then
    text.textFont = glyph.font
    text.textSize = glyph.size
    text.textColor = self.textColor
    text.frame = {
      x = offsetX,
      y = offsetY,
      h = bounds.h + canvasPadding,
      w = bounds.w + canvasPadding,
    }
  end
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

  local glyph = self.isOpaque and self:_getGlyph(buffer)

  if glyph then
    self:_drawOpaque(bounds, glyph)
  else
    self:_drawTranslucent(bounds)
  end

  -- An opaque block would hide a character that we can't redraw.
  self.canvas:alpha((self.isOpaque and not glyph) and 0.5 or 1)

  return true
end

return BlockCursor
