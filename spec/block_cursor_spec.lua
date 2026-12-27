describe("BlockCursor", function()
  local AccessibilityBuffer, BlockCursor
  local originalHs

  local charWidth = 7
  local charHeight = 13
  local lineWidth = 100

  setup(function()
    originalHs = _G.hs

    _G.hs = { processInfo = { version = "1.0.0" } }
    package.loaded["hs.fnutils"] = { split = function() return {} end }
    package.loaded["hs.axuielement"] = {}

    AccessibilityBuffer = dofile("lib/accessibility_buffer.lua")
    BlockCursor = dofile("lib/block_cursor.lua")
  end)

  teardown(function()
    _G.hs = originalHs
    package.loaded["hs.fnutils"] = nil
    package.loaded["hs.axuielement"] = nil
  end)

  -- Lays out ASCII text on a fixed-width grid that starts at (0, 0).
  local function createElement(text, visibleRange)
    local element = {}

    function element:attributeValue(name)
      if name == "AXVisibleCharacterRange" then
        return visibleRange or { location = 0, length = #text }
      end
    end

    function element:parameterizedAttributeValue(name, range)
      local position = range.location + 1
      if position > #text then return nil end

      local char = text:sub(position, position)
      if name == "AXStringForRange" then return char end

      local before = text:sub(1, position - 1)
      local _, line = before:gsub("\n", "")
      local column = #before:match("[^\n]*$")
      local x = column * charWidth

      return {
        x = x,
        y = line * charHeight,
        h = charHeight,
        w = char == "\n" and lineWidth - x or charWidth,
      }
    end

    return element
  end

  local function getBounds(text, location, visibleRange)
    local buffer = AccessibilityBuffer:new()

    buffer.currentElement = createElement(text, visibleRange)
    buffer.selection = { location = location, length = 0 }

    return BlockCursor:_getBounds(buffer)
  end

  describe("#_getBounds()", function()
    it("covers the character after the caret", function()
      assert.are.same({ x = 7, y = 0, h = 13, w = 7 }, getBounds("abc", 1))
    end)

    it("draws after the last character at the end of the text", function()
      assert.are.same({ x = 21, y = 0, h = 13, w = 7 }, getBounds("abc", 3))
    end)

    it("draws after the last character at the end of a line", function()
      assert.are.same({ x = 21, y = 0, h = 13, w = 7 }, getBounds("abc\nde", 3))
    end)

    it("draws a narrow cell on an empty line", function()
      assert.are.same({ x = 0, y = 13, h = 13, w = 6.5 }, getBounds("a\n\nb", 2))
      assert.are.same({ x = 0, y = 0, h = 13, w = 6.5 }, getBounds("\nb", 0))
    end)

    it("returns nil on an empty last line", function()
      assert.are.equals(nil, getBounds("abc\n", 4))
    end)

    it("returns nil in an empty field", function()
      assert.are.equals(nil, getBounds("", 0))
    end)

    it("returns nil when the caret is below the visible text", function()
      local visibleRange = { location = 0, length = 4 }

      assert.are.equals(nil, getBounds("abc\ndef\ngh", 4, visibleRange))
      assert.are.equals(nil, getBounds("abc\ndef\ngh", 7, visibleRange))
      assert.are.equals(nil, getBounds("abc\ndef\ngh", 10, visibleRange))
    end)

    it("returns nil when the caret is above the visible text", function()
      local visibleRange = { location = 4, length = 6 }

      assert.are.equals(nil, getBounds("abc\ndef\ngh", 0, visibleRange))
      assert.are.equals(nil, getBounds("abc\ndef\ngh", 3, visibleRange))
    end)
  end)

  describe("#_getTextColor()", function()
    local function getWhite(red, green, blue)
      local rgb = { red = red, green = green, blue = blue, alpha = 1 }

      return BlockCursor:_getTextColor(rgb).white
    end

    it("is dark on a light color", function()
      assert.are.equals(0.05, getWhite(1, 1, 1))
      assert.are.equals(0.05, getWhite(0.25, 0.97, 0.69))
      assert.are.equals(0.05, getWhite(0, 1, 0))
    end)

    it("is white on a dark color", function()
      assert.are.equals(1, getWhite(0, 0, 0))
      assert.are.equals(1, getWhite(1, 0, 0))
      assert.are.equals(1, getWhite(0, 0, 1))
    end)
  end)

  describe("#_getLeftEdge()", function()
    it("covers the caret to the left of the character", function()
      assert.are.equals(9, BlockCursor:_getLeftEdge(10))
    end)

    it("rounds down to a whole pixel on a Retina screen", function()
      assert.are.equals(9, BlockCursor:_getLeftEdge(10.4))
      assert.are.equals(9.5, BlockCursor:_getLeftEdge(10.5))
      assert.are.equals(9.5, BlockCursor:_getLeftEdge(10.9))
    end)
  end)
end)
