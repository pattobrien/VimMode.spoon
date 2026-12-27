-- Asks Neovim for the outcome of every case, and writes it to expected.lua:
--
--   nvim -l spec/conformance/generate.lua
local directory = debug.getinfo(1, "S").source:match("^@(.*/)")

local cases = dofile(directory .. "cases.lua")
local keys = dofile(directory .. "keys.lua")
local state = dofile(directory .. "state.lua")

local command = {
  vim.v.progpath, "--embed", "--headless", "-u", "NONE", "-i", "NONE", "-n"
}

local function getPosition(request, expression)
  local position = request("nvim_call_function", "getpos", { expression })

  return { row = position[2], column = position[3] - 1 }
end

local function getOutcome(case)
  local channel = vim.fn.jobstart(command, { rpc = true })
  local request = function(...) return vim.rpcrequest(channel, ...) end

  local before = vim.split(case.text:sub(1, case.start), "\n")

  request("nvim_buf_set_lines", 0, 0, -1, true, vim.split(case.text, "\n"))
  request("nvim_call_function", "setreg", { '"', case.clipboard or "", "v" })
  request("nvim_input", "i")
  request("nvim_win_set_cursor", 0, { #before, #before[#before] })
  request("nvim_input", case.keys)

  local mode = request("nvim_get_mode")
  assert(not mode.blocking, case.name .. ": Neovim is waiting for more keys")

  local outcome = state.fromNeovim(
    mode.mode,
    request("nvim_buf_get_lines", 0, 0, -1, true),
    getPosition(request, "."),
    getPosition(request, "v")
  )

  vim.fn.jobstop(channel)

  return outcome
end

local function quote(value)
  return (string.format("%q", value):gsub("\\\n", "\\n"))
end

local lines = { "return {" }

for _, case in ipairs(cases) do
  assert(not case.text:find("[\128-\255]"), case.name .. ": not ASCII")
  keys.parse(case.keys, {})

  local expected = getOutcome(case)

  local clipboard = ""

  if case.clipboard then
    clipboard = "clipboard = " .. quote(case.clipboard) .. ", "
  end

  table.insert(lines, string.format(
    "  { name = %s, text = %s, start = %d, keys = %s, %s" ..
      "expected = { mode = %s, text = %s, location = %d, length = %d } },",
    quote(case.name),
    quote(case.text),
    case.start,
    quote(case.keys),
    clipboard,
    quote(expected.mode),
    quote(expected.text),
    expected.location,
    expected.length
  ))
end

table.insert(lines, "}")
vim.fn.writefile(lines, directory .. "expected.lua")

print(#cases .. " cases written to " .. directory .. "expected.lua")
