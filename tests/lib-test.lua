package.preload.wezterm = function()
  return {
    log_error = function() end,
    log_info = function() end,
    log_warn = function() end,
    target_triple = "x86_64-unknown-linux-gnu",
  }
end

local lib = require("plugins.lib")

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
