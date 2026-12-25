local wezterm_mock = {
  log_error = function() end,
  log_info = function() end,
  log_warn = function() end,
  target_triple = "x86_64-unknown-linux-gnu",
}

package.preload.wezterm = function()
  return wezterm_mock
end

local lib = require("plugins.lib")

-- Platform detection uses wezterm.target_triple rather than unexported OSTYPE.
wezterm_mock.target_triple = "aarch64-apple-darwin"
assert(lib.is_macos() == true, "expected is_macos() == true for aarch64-apple-darwin")
wezterm_mock.target_triple = "x86_64-apple-darwin"
assert(lib.is_macos() == true, "expected is_macos() == true for x86_64-apple-darwin")
wezterm_mock.target_triple = "x86_64-unknown-linux-gnu"
assert(lib.is_macos() == false, "expected is_macos() == false for linux")
wezterm_mock.target_triple = "x86_64-pc-windows-msvc"
assert(lib.is_macos() == false, "expected is_macos() == false for windows")
assert(lib.is_windows() == true, "expected is_windows() == true for windows")
wezterm_mock.target_triple = "x86_64-unknown-linux-gnu"

-- Normal truncation preserves suffix and stays within max_len.
assert(lib.truncate("hello", 10) == "hello")
assert(lib.truncate("hello world", 8) == "hello...")
assert(lib.truncate("hello world", 3) == "...")

-- When max_len < #suffix, negative string.sub end indices must not expand the string.
local short2 = lib.truncate("abcdef", 2)
assert(short2 == "..", "expected '..', got: " .. tostring(short2))
assert(#short2 <= 2, "result exceeded max_len=2: " .. tostring(short2))

local short1 = lib.truncate("abcdef", 1, "...")
assert(short1 == ".", "expected '.', got: " .. tostring(short1))
assert(#short1 <= 1, "result exceeded max_len=1: " .. tostring(short1))

local zero = lib.truncate("abcdef", 0, "...")
assert(zero == "", "expected '', got: " .. tostring(zero))

local neg = lib.truncate("abcdef", -3, "...")
assert(neg == "", "expected '', got: " .. tostring(neg))

-- reset_state must copy nested template tables and remove stale keys.
local template = { count = 0, items = { a = 1 } }
local factory = lib.create_state_factory(template)
local state = factory()
state.count = 5
state.items.a = 99
state.stale = "should-be-cleared"

lib.reset_state(state, template)
assert(state.count == 0, "expected count reset to 0")
assert(state.stale == nil, "expected stale key to be cleared")
assert(state.items ~= template.items, "reset_state must not alias template nested table")
assert(state.items.a == 1, "expected nested table reset to template value")

state.items.a = 42
assert(template.items.a == 1, "mutating reset state must not corrupt template")

-- A partial override must preserve sibling defaults at every depth.
local opts = lib.merge_opts(
  { style = { text = { bold = true, size = 12 } } },
  { style = { text = { bold = false } } }
)
assert(opts.style.text.size == 12, "nested override dropped the default size")
assert(opts.style.text.bold == false)
