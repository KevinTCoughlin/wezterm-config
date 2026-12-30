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

-- Huge finite time_to_full/time_to_empty (e.g. f32::MAX from a driver) whose
-- hours exceed 64-bit signed integer range must yield nil instead of crashing
-- Lua 5.4 string.format("%d").
battery_info[1] = {
  state = "Charging",
  state_of_charge = 0.5,
  time_to_full = 1e25,
}
local huge_charge = battery.get_battery_info(refresh_opts)
assert(
  huge_charge.time_remaining == nil,
  "expected nil time_remaining for 1e25s charge time, got " .. tostring(huge_charge.time_remaining)
)

battery_info[1] = {
  state = "Discharging",
  state_of_charge = 0.5,
  time_to_empty = 3.4e38,
}
local huge_discharge = battery.get_battery_info(refresh_opts)
assert(
  huge_discharge.time_remaining == nil,
  "expected nil time_remaining for 3.4e38s discharge time, got " .. tostring(huge_discharge.time_remaining)
)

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

-- Huge finite state_of_charge whose *100 overflows to math.huge must fall back
-- to nil percentage / unknown icon instead of displaying "inf%".
battery_info[1] = {
  state = "Charging",
  state_of_charge = 1e308,
}
local huge_soc = battery.get_battery_info(refresh_opts)
assert(huge_soc.percentage == nil, "expected nil percentage when state_of_charge overflows, got " .. tostring(huge_soc.percentage))
local huge_soc_elems = battery.get_status_elements(refresh_opts)
assert(huge_soc_elems[2].Text == refresh_opts.icons.unknown, "expected unknown icon for overflowing state_of_charge")

-- Cached battery state must expire when the system clock steps backward.
do
  local real_time = os.time
  local fake_now = 1000
  os.time = function()
    return fake_now
  end
  local ttl_opts = battery.apply_to_config({}, { cache_ttl = 60 })
  battery_info[1] = { state = "Charging", state_of_charge = 0.8 }
  local first = battery.get_battery_info(ttl_opts)
  local first_pct = first.percentage

  battery_info[1] = { state = "Charging", state_of_charge = 0.25 }
  fake_now = 1030
  local within_ttl_pct = battery.get_battery_info(ttl_opts).percentage

  fake_now = 999
  local after_rollback_pct = battery.get_battery_info(ttl_opts).percentage
  os.time = real_time

  assert(first_pct == 80, "expected initial percentage 80, got " .. tostring(first_pct))
  assert(within_ttl_pct == 80, "expected cached percentage 80 within TTL, got " .. tostring(within_ttl_pct))
  assert(after_rollback_pct == 25, "expected refresh after clock rollback, got " .. tostring(after_rollback_pct))
end

-- Uninitialized battery state (last_check == 0) must still fetch on the first
-- call even when cache_ttl is math.huge or os.time() is 0.
do
  package.loaded["plugins.wezterm-battery/plugin/init"] = nil
  local fresh_battery = require("plugins.wezterm-battery/plugin/init")
  local huge_ttl_opts = fresh_battery.apply_to_config({}, { cache_ttl = math.huge })
  battery_info[1] = { state = "Charging", state_of_charge = 0.6 }
  local first = fresh_battery.get_battery_info(huge_ttl_opts)
  assert(first.is_present == true, "expected initial fetch with cache_ttl=math.huge")
  assert(first.percentage == 60, "expected percentage 60 on initial fetch, got " .. tostring(first.percentage))

  battery_info[1] = { state = "Charging", state_of_charge = 0.3 }
  local cached = fresh_battery.get_battery_info(huge_ttl_opts)
  assert(cached.percentage == 60, "expected cached percentage 60 with cache_ttl=math.huge, got " .. tostring(cached.percentage))

  local real_time = os.time
  os.time = function()
    return 0
  end
  package.loaded["plugins.wezterm-battery/plugin/init"] = nil
  local epoch_zero_battery = require("plugins.wezterm-battery/plugin/init")
  local default_opts = epoch_zero_battery.apply_to_config({}, { cache_ttl = 5 })
  battery_info[1] = { state = "Discharging", state_of_charge = 0.45 }
  local epoch_zero_info = epoch_zero_battery.get_battery_info(default_opts)
  os.time = real_time
  assert(epoch_zero_info.is_present == true, "expected initial fetch when os.time() == 0")
  assert(epoch_zero_info.percentage == 45, "expected percentage 45 when os.time() == 0, got " .. tostring(epoch_zero_info.percentage))
end
