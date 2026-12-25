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

-- Non-finite or missing battery telemetry must not crash status rendering.
local real_time = os.time
local fake_now = real_time() + 100
os.time = function(t)
  if t then
    return real_time(t)
  end
  return fake_now
end

local display_opts = battery.apply_to_config({}, {
  show_percentage = true,
  show_time = true,
  cache_ttl = 5,
})

battery_info = {
  {
    state = "Discharging",
    state_of_charge = 0.5,
    time_to_empty = math.huge,
  },
}
local ok_inf, inf_elements = pcall(battery.get_status_elements, display_opts)
assert(ok_inf, "infinite time_to_empty must not crash: " .. tostring(inf_elements))
assert(battery.get_battery_info(display_opts).time_remaining == nil,
  "infinite time_to_empty must yield nil time_remaining")

fake_now = fake_now + 10
battery_info = {
  {
    state = "Unknown",
    state_of_charge = nil,
  },
}
local ok_nil, nil_elements = pcall(battery.get_status_elements, display_opts)
assert(ok_nil, "nil state_of_charge must not crash: " .. tostring(nil_elements))
assert(battery.get_battery_info(display_opts).percentage == nil)

fake_now = fake_now + 10
battery_info = {
  {
    state = "Discharging",
    state_of_charge = 0 / 0,
    time_to_empty = 0 / 0,
  },
}
local ok_nan, nan_elements = pcall(battery.get_status_elements, display_opts)
assert(ok_nan, "NaN state_of_charge must not crash: " .. tostring(nan_elements))
assert(battery.get_battery_info(display_opts).percentage == nil,
  "NaN state_of_charge must yield nil percentage")

-- A clock stepping backward must expire the cache instead of freezing updates.
fake_now = fake_now - 3600
battery_info = {
  {
    state = "Full",
    state_of_charge = 1.0,
  },
}
local after_step = battery.get_battery_info(display_opts)
assert(after_step.percentage == 100 and after_step.status == "full",
  "backward clock step must refresh cached battery info")

os.time = real_time
