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

-- Non-finite time_to_full/time_to_empty (e.g. math.huge when draw is 0) must
-- yield nil instead of crashing Lua 5.4 string.format("%d") or printing garbage.
local refresh_opts = battery.apply_to_config({}, {
  cache_ttl = 0,
  show_time = true,
  show_percentage = true,
})

battery_info[1] = {
  state = "Charging",
  state_of_charge = 0.75,
  time_to_full = math.huge,
}
local inf_charge = battery.get_battery_info(refresh_opts)
assert(inf_charge.percentage == 75, "expected percentage 75, got " .. tostring(inf_charge.percentage))
assert(
  inf_charge.time_remaining == nil,
  "expected nil time_remaining for math.huge, got " .. tostring(inf_charge.time_remaining)
)

battery_info[1] = {
  state = "Discharging",
  state_of_charge = 0.5,
  time_to_empty = math.huge,
}
local inf_discharge = battery.get_battery_info(refresh_opts)
assert(inf_discharge.time_remaining == nil, "expected nil time_remaining for infinite discharge time")

-- Missing or NaN state_of_charge must fall back to nil percentage / unknown icon.
battery_info[1] = {
  state = "Unknown",
  state_of_charge = nil,
}
local nil_soc = battery.get_battery_info(refresh_opts)
assert(nil_soc.percentage == nil, "expected nil percentage when state_of_charge is nil")
local nil_soc_elems = battery.get_status_elements(refresh_opts)
assert(nil_soc_elems[2].Text == refresh_opts.icons.unknown, "expected unknown icon for nil state_of_charge")

battery_info[1] = {
  state = "Charging",
  state_of_charge = 0 / 0,
  time_to_full = 0 / 0,
}
local nan_soc = battery.get_battery_info(refresh_opts)
assert(nan_soc.percentage == nil, "expected nil percentage when state_of_charge is NaN")
assert(nan_soc.time_remaining == nil, "expected nil time_remaining when time_to_full is NaN")
local nan_soc_elems = battery.get_status_elements(refresh_opts)
assert(nan_soc_elems[2].Text == refresh_opts.icons.unknown, "expected unknown icon for NaN state_of_charge")

-- Backward clock jumps (e.g. NTP correction) must not freeze cached battery info.
local saved_time = os.time
local base_now = saved_time()
local fake_now = base_now + 100
os.time = function()
  return fake_now
end
local rollback_ok, rollback_err = pcall(function()
  local cache_opts = battery.apply_to_config({}, { cache_ttl = 5 })
  battery_info[1] = {
    state = "Discharging",
    state_of_charge = 0.8,
    time_to_empty = 3600,
  }
  local initial = battery.get_battery_info(cache_opts)
  assert(initial.percentage == 80, "expected initial percentage 80, got " .. tostring(initial.percentage))

  fake_now = base_now
  battery_info[1] = {
    state = "Discharging",
    state_of_charge = 0.4,
    time_to_empty = 1800,
  }
  local after_rollback = battery.get_battery_info(cache_opts)
  assert(after_rollback.percentage == 40,
    "expected cache refresh after clock rollback (40), got " .. tostring(after_rollback.percentage))
end)
os.time = saved_time
assert(rollback_ok, rollback_err)
