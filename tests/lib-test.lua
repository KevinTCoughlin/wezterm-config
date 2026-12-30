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

-- Truncating multi-byte UTF-8 text must not split a codepoint mid-sequence.
local utf8_mid = lib.truncate("café world", 7, "...")
assert(utf8_mid == "caf...", "expected 'caf...' without splitting 'é', got: " .. tostring(utf8_mid))
assert(#utf8_mid <= 7, "result exceeded max_len=7: " .. tostring(utf8_mid))
local utf8_exact = lib.truncate("café world", 8, "...")
assert(utf8_exact == "café...", "expected 'café...', got: " .. tostring(utf8_exact))
assert(lib.truncate("café", 4, "") == "caf", "expected 'caf' with empty suffix")

-- When max_len <= #suffix, multi-byte UTF-8 suffix characters must not be split either.
local utf8_suf2 = lib.truncate("abcdef", 2, "…")
assert(utf8_suf2 == "", "expected '' without splitting '…', got: " .. tostring(utf8_suf2))
local utf8_suf1 = lib.truncate("abcdef", 1, "…")
assert(utf8_suf1 == "", "expected '' without splitting '…', got: " .. tostring(utf8_suf1))
local utf8_suf3 = lib.truncate("abcdef", 3, "…")
assert(utf8_suf3 == "…", "expected intact '…', got: " .. tostring(utf8_suf3))
local utf8_suf_mix = lib.truncate("abcdef", 3, "a…")
assert(utf8_suf_mix == "a", "expected 'a' without splitting '…', got: " .. tostring(utf8_suf_mix))

-- reset_state must copy nested template tables and remove stale keys.
local template = { count = 0, items = { a = 1, nested = { count = 1 } } }
local factory = lib.create_state_factory(template)
local state = factory()
state.count = 5
state.items.a = 99
state.items.nested.count = 2
state.stale = "should-be-cleared"

lib.reset_state(state, template)
assert(state.count == 0, "expected count reset to 0")
assert(state.stale == nil, "expected stale key to be cleared")
assert(state.items ~= template.items, "reset_state must not alias template nested table")
assert(state.items.a == 1, "expected nested table reset to template value")
assert(state.items.nested.count == 1, "factory mutation corrupted nested template value")

state.items.a = 42
state.items.nested.count = 3
assert(template.items.nested.count == 1, "reset state shares deeply nested template data")
assert(template.items.a == 1, "mutating reset state must not corrupt template")

-- A partial override must preserve sibling defaults at every depth.
local opts = lib.merge_opts(
  { style = { text = { bold = true, size = 12 } } },
  { style = { text = { bold = false } } }
)
assert(opts.style.text.size == 12, "nested override dropped the default size")
assert(opts.style.text.bold == false)

-- User options without defaults must survive at the top level.
local extra = lib.merge_opts({}, { enabled = false })
assert(extra.enabled == false, "merge_opts dropped a user-only top-level option")

-- Explicit false or scalar overrides must replace table defaults at top level too.
local disabled_top = lib.merge_opts(
  { style = { text = { bold = true } }, theme = { name = "dark" } },
  { style = false, theme = "minimal" }
)
assert(disabled_top.style == false, "top-level false override over table default was dropped")
assert(disabled_top.theme == "minimal", "top-level scalar override over table default was dropped")

-- safe_run must validate non-empty command arrays and catch errors raised by
-- wezterm.run_child_process (e.g., missing or non-executable programs).
for _, bad_cmd in ipairs({ "ls", {}, 123 }) do
  local ok_bad = pcall(lib.safe_run, bad_cmd)
  assert(not ok_bad, "safe_run must reject invalid command: " .. tostring(bad_cmd))
end
do
  local ok_nil = pcall(lib.safe_run, nil)
  assert(not ok_nil, "safe_run must reject nil command")

  wezterm_mock.run_child_process = function()
    error("No such file or directory (os error 2)\nstack traceback:\n\t[C]: in ?", 0)
  end
  local call_ok, success, stdout, stderr = pcall(lib.safe_run, { "/nonexistent/tool" })
  assert(call_ok, "safe_run must catch errors raised by run_child_process: " .. tostring(success))
  assert(success == false and stdout == nil, "safe_run must return false, nil on spawn error")
  assert(type(stderr) == "string" and stderr:find("No such file or directory", 1, true),
    "safe_run must return error reason in stderr, got: " .. tostring(stderr))

  -- mkdir_p must return false cleanly when run_child_process raises.
  local mk_call_ok, mk_res = pcall(lib.mkdir_p, "/tmp/should-not-crash")
  assert(mk_call_ok and mk_res == false, "mkdir_p must return false instead of raising on spawn error")

  -- mkdir_p must pass "--" before the path so leading hyphens are not parsed as flags.
  local captured_cmd = nil
  wezterm_mock.run_child_process = function(cmd)
    captured_cmd = cmd
    return true, "", ""
  end
  assert(lib.mkdir_p("-weird-dir") == true, "mkdir_p must succeed for dash-prefixed directory")
  assert(captured_cmd and captured_cmd[1] == "mkdir" and captured_cmd[2] == "-p"
    and captured_cmd[3] == "--" and captured_cmd[4] == "-weird-dir",
    "mkdir_p must separate flags from path with '--', got: " .. table.concat(captured_cmd or {}, " "))
  wezterm_mock.run_child_process = nil
end

-- trim must return a single string, not string.gsub's extra replacement count.
assert(select("#", lib.trim("  hello  ")) == 1, "trim must return exactly one value")
assert(lib.trim("  hello  ") == "hello")
local trimmed_list = {}
local insert_ok, insert_err = pcall(table.insert, trimmed_list, lib.trim("  world  "))
assert(insert_ok, "table.insert(t, lib.trim(...)) failed: " .. tostring(insert_err))
assert(trimmed_list[1] == "world")

-- get_temp_file must not leak the empty file created by os.tmpname() when appending a suffix.
do
  local suffixed = lib.get_temp_file("test", ".json")
  local base = suffixed:match("^(.*)%.json$")
  assert(base ~= nil, "expected .json suffix on temp path: " .. tostring(suffixed))
  local leaked = io.open(base, "r")
  if leaked then
    leaked:close()
    os.remove(base)
    error("get_temp_file leaked unsuffixed temp file: " .. base)
  end
  os.remove(suffixed)
end

-- safe_write_file must return false and log an error when close() fails (e.g. ENOSPC on flush).
do
  local real_open = io.open
  local logged = {}
  local real_log_error = wezterm_mock.log_error
  wezterm_mock.log_error = function(msg)
    table.insert(logged, msg)
  end
  io.open = function()
    return {
      write = function()
        return true
      end,
      close = function()
        return nil, "No space left on device"
      end,
    }
  end
  local call_ok, write_res = pcall(lib.safe_write_file, "/tmp/should-fail-close", "payload")
  io.open = real_open
  wezterm_mock.log_error = real_log_error
  assert(call_ok, "safe_write_file raised on close failure: " .. tostring(write_res))
  assert(write_res == false, "safe_write_file must return false when close() fails")
  assert(#logged > 0 and logged[1]:find("No space left on device", 1, true),
    "safe_write_file must log close() error, got: " .. tostring(logged[1]))
end

-- add_hyperlink must emit WezTerm's Hyperlink table shape (uri, params, implicit)
-- rather than a bare string rejected by wezterm.format().
do
  local elems = {}
  lib.add_hyperlink(elems, "#7aa2f7", "docs", "https://example.com")
  local attr = elems[2] and elems[2].Attribute
  local link = attr and attr.Hyperlink
  assert(type(link) == "table", "add_hyperlink must emit a Hyperlink table, got: " .. type(link))
  assert(link.uri == "https://example.com", "expected Hyperlink.uri, got: " .. tostring(link.uri))
  assert(type(link.params) == "table", "expected Hyperlink.params table, got: " .. type(link.params))
  assert(link.implicit == false, "expected Hyperlink.implicit == false, got: " .. tostring(link.implicit))
  assert(elems[3] and elems[3].Text == "docs", "expected hyperlink text element")
  assert(elems[4] == "ResetAttributes", "expected trailing ResetAttributes")
end

-- create_cache must expire cached values when the system clock steps backward.
do
  local real_time = os.time
  local fake_now = 1000
  os.time = function()
    return fake_now
  end
  local cache = lib.create_cache(60)
  cache:set("fresh")
  fake_now = 1030
  local hit = cache:get()
  fake_now = 999
  local after_rollback = cache:get()
  fake_now = 1000
  local after_recovery = cache:get()
  os.time = real_time
  assert(hit == "fresh", "expected cache hit within TTL, got: " .. tostring(hit))
  assert(after_rollback == nil, "cache must expire when clock steps backward, got: " .. tostring(after_rollback))
  assert(after_recovery == nil, "expired cache entry returned when the clock caught up")
end

-- create_cache must expire cached values when ttl is NaN instead of serving stale data forever.
do
  local real_time = os.time
  os.time = function()
    return 1000
  end
  local cache = lib.create_cache(0 / 0)
  cache:set("stale")
  local got = cache:get()
  os.time = real_time
  assert(got == nil, "cache with NaN ttl must expire immediately, got: " .. tostring(got))
end
