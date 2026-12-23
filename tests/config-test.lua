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
    apply_to_config = function()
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
