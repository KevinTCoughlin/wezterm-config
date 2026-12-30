local events = {}

local action = setmetatable({}, {
  __index = function(_, name)
    return function(value)
      return { name = name, value = value }
    end
  end,
})

package.preload.wezterm = function()
  return {
    action = action,
    config_builder = function()
      return {}
    end,
    font_with_fallback = function(fonts)
      return fonts
    end,
    format = function(elements)
      return elements
    end,
    on = function(name, callback)
      events[name] = callback
    end,
  }
end

package.preload["plugins.material-you.init"] = function()
  return {
    apply_to_config = function()
      return { separator = "#565f89" }
    end,
  }
end

package.preload["plugins.wezterm-ollama/plugin/init"] = function()
  return {
    apply_to_config = function(cfg)
      cfg.keys = cfg.keys or {}
      table.insert(cfg.keys, { key = "i", mods = "LEADER", action = "ollama-select-model" })
      table.insert(cfg.keys, { key = "o", mods = "LEADER", action = "ollama-quick-chat" })
      return {}
    end,
    get_status_elements = function()
      return {}
    end,
  }
end

package.preload["plugins.wezterm-battery/plugin/init"] = function()
  return {
    apply_to_config = function()
      return {}
    end,
    get_status_with_separator = function()
      return {}
    end,
  }
end

local config = dofile("wezterm.lua")
assert(type(config) == "table")

-- Plugin keybindings registered via apply_to_config must survive user key definitions.
local has_ollama_select, has_ollama_chat, has_reload = false, false, false
for _, binding in ipairs(config.keys or {}) do
  if binding.mods == "LEADER" and binding.key == "i" and binding.action == "ollama-select-model" then
    has_ollama_select = true
  elseif binding.mods == "LEADER" and binding.key == "o" and binding.action == "ollama-quick-chat" then
    has_ollama_chat = true
  elseif binding.mods == "LEADER" and binding.key == "r" then
    has_reload = true
  end
end
assert(has_ollama_select, "ollama LEADER+i keybinding was overwritten")
assert(has_ollama_chat, "ollama LEADER+o keybinding was overwritten")
assert(has_reload, "user LEADER+r keybinding missing")

local format_tab_title = assert(events["format-tab-title"])
assert(format_tab_title({
  tab_index = 0,
  active_pane = {
    current_working_dir = { file_path = "C:\\Users\\Kevin\\Development" },
    foreground_process_name = "C:\\Windows\\System32\\pwsh.exe",
  },
}) == " 1:Development ")

assert(format_tab_title({
  tab_index = 1,
  active_pane = {},
}) == " 2:term ")

-- The 18th character must survive truncation even when it spans multiple bytes.
assert(format_tab_title({
  tab_index = 0,
  active_pane = {
    current_working_dir = { file_path = "/12345678901234567éx" },
  },
}) == " 1:12345678901234567é ")

assert(format_tab_title({
  tab_index = 0,
  active_pane = {
    current_working_dir = { file_path = "/work/project//" },
    foreground_process_name = "/bin/bash",
  },
}) == " 1:project ")

-- A leading invalid UTF-8 continuation byte must not raise inside utf8.offset().
assert(format_tab_title({
  tab_index = 0,
  active_pane = {
    current_working_dir = { file_path = "/\128" .. string.rep("a", 25) },
  },
}) == " 1:\128aaaaaaaaaaaaaaaaa ")

-- The fallback truncation must also keep trailing multi-byte UTF-8 intact.
assert(format_tab_title({
  tab_index = 0,
  active_pane = {
    current_working_dir = { file_path = "/\128" .. string.rep("a", 16) .. "éx" },
  },
}) == " 1:\128aaaaaaaaaaaaaaaa ")

-- WezTerm's embedded Lua omits the `debug` library and provides `wezterm.config_dir`.
local saved_debug = _G.debug
local saved_path = package.path
local real_wezterm_preload = package.preload.wezterm
local observed_path
local ok_no_debug, no_debug_config = pcall(function()
  _G.debug = nil
  package.loaded.wezterm = nil
  package.preload.wezterm = function()
    local wt = real_wezterm_preload()
    wt.config_dir = "/tmp/wezterm-config-test"
    return wt
  end
  local cfg = dofile("wezterm.lua")
  observed_path = package.path
  return cfg
end)
_G.debug = saved_debug
package.path = saved_path
package.preload.wezterm = real_wezterm_preload
package.loaded.wezterm = nil
assert(ok_no_debug, "wezterm.lua failed without debug library: " .. tostring(no_debug_config))
assert(type(no_debug_config) == "table")
assert(observed_path:find("/tmp/wezterm-config-test/?.lua;", 1, true), "config_dir was not added to package.path")

-- Quick-select file path pattern must match literal hyphens rather than parsing
-- ".-/" as the ASCII range '.'..'/'.
local file_path_pattern
for _, pattern in ipairs(config.quick_select_patterns or {}) do
  if pattern:sub(1, 1) == "/" then
    file_path_pattern = pattern
  end
end
assert(file_path_pattern ~= nil, "missing file path quick_select_patterns entry")
assert(
  not file_path_pattern:find("%.%-/", 1),
  "quick_select file path pattern parses '.-/' as a range excluding '-', got: " .. file_path_pattern
)
assert(
  file_path_pattern:find("%-]", 1) ~= nil or file_path_pattern:find("\\%-", 1, true) ~= nil,
  "quick_select file path pattern must include a literal '-', got: " .. file_path_pattern
)
