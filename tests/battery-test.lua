local battery_info = {
  {
    state = "Charging",
    state_of_charge = 0.5,
    time_to_full = 1800,
  },
}

package.preload.wezterm = function()
  return {
    battery_info = function()
      return battery_info
    end,
    log_error = function() end,
    log_info = function() end,
    log_warn = function() end,
    target_triple = "x86_64-unknown-linux-gnu",
  }
end

local battery = require("plugins.wezterm-battery/plugin/init")
local lib = require("plugins.lib")

-- Explicit false overrides must not fall back to true defaults.
local opts = battery.apply_to_config({}, {
  show_charging_indicator = false,
  use_granular_icons = false,
})
assert(opts.show_charging_indicator == false, "show_charging_indicator=false was overridden")
assert(opts.use_granular_icons == false, "use_granular_icons=false was overridden")

local elements = battery.get_status_elements(opts)
assert(#elements == 2)
assert(elements[2].Text == opts.icons.charging)

local merged = lib.merge_opts({ enabled = true, nested = { flag = true } }, { enabled = false })
assert(merged.enabled == false, "lib.merge_opts dropped explicit false override")
assert(merged.nested.flag == true)
