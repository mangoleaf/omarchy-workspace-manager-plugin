local stock = assert(os.getenv("WSM_STOCK_ROOT"))
local state = assert(os.getenv("XDG_STATE_HOME"))
local monitor_state = state .. "/omarchy/monitors"
package.path = stock .. "/?.lua;" .. package.path

local portrait = { name = "DP-2", description = "Example Portrait P001" }
local secondary = { name = "DP-3", description = "Example Twin" }
local primary = { name = "HDMI-A-1", description = "Example Twin" }
local wide = { name = "DP-7", description = "Example Wide W007" }
local no_description = { name = "DP-4" }
local empty_description = { name = "DP-5", description = "" }
local outputs = { primary, portrait, wide, secondary, no_description, empty_description }
local workspaces = { { id = 1, windows = 1 }, { id = 22, windows = 1 } }
local listeners, rules, applied, actions = {}, {}, {}, {}

local function set_outputs(monitors)
  outputs = monitors
  local entries = {}
  for _, monitor in ipairs(outputs) do
    local entry = string.format('{"name":%q', monitor.name)
    if monitor.description then
      entry = entry .. string.format(',"description":%q', monitor.description)
    end
    entries[#entries + 1] = entry .. "}"
  end
  local file = assert(io.open(state .. "/outputs.json", "w"))
  assert(file:write("[" .. table.concat(entries, ",") .. "]\n"))
  assert(file:close())
end

local function cli_identity(output)
  local process = assert(io.popen("omarchy-hyprland-monitor-identity " .. o.shell_quote(output)))
  local identity = assert(process:read("*l"))
  assert(process:close())
  return identity
end

local function event(name, monitor)
  for _, callback in ipairs(assert(listeners[name], name)) do
    callback(monitor)
  end
end

local function check_rule(output, expected)
  local rule = assert(applied[output], "missing Display rule for " .. output)
  for _, key in ipairs({ "mode", "position", "scale", "transform" }) do
    assert(rule[key] == expected[key], output .. " has the wrong " .. key)
  end
end

hl = {
  get_monitors = function() return outputs end,
  get_workspaces = function() return workspaces end,
  workspace_rule = function(rule)
    rules[rule.workspace] = rule
    return rule
  end,
  monitor = function(rule) applied[rule.output] = rule end,
  on = function(name, callback)
    listeners[name] = listeners[name] or {}
    table.insert(listeners[name], callback)
  end,
  env = function() end,
  dsp = { focus = function(args) return args end },
  dispatch = function(action) actions[#actions + 1] = action end,
}

require("default.hypr.helpers")
set_outputs(outputs)
dofile("hypr/workspace-ownership.lua")
local shim = require("default.hypr.monitor-workspaces")
dofile("hypr/workspace-rules.lua")
require("default.hypr.monitor-settings")

local portrait_rule = { mode = "2560x1440@120", position = "-1440x0", scale = 1.25, transform = 1 }
check_rule("DP-2", portrait_rule)
check_rule("DP-3", { mode = "1920x1080@60", position = "0x0", scale = 1.5, transform = 0 })
check_rule("HDMI-A-1", { mode = "1920x1080@60", position = "1920x0", scale = 1 })
check_rule("DP-4", { scale = 2 })
assert(not applied["DP-5"] and not applied["DP-7"])

local function check_identities(expected)
  local identities = shim.identities()
  for output, identity in pairs(expected) do
    assert(identities[output] == identity, "wrong Lua identity for " .. output)
    assert(cli_identity(output) == identity, "wrong CLI identity for " .. output)
  end
end

check_identities({
  ["DP-2"] = "Example Portrait P001", ["DP-3"] = "Example Twin #2",
  ["HDMI-A-1"] = "Example Twin", ["DP-4"] = "DP-4", ["DP-5"] = "DP-5",
  ["DP-7"] = "Example Wide W007",
})

-- During removal the compositor may still enumerate the disappearing output.
event("monitor.removed", portrait)
local returned = { name = "DP-7", description = portrait.description }
set_outputs({ primary, returned, secondary, no_description, empty_description })
assert(cli_identity("DP-7") == wide.description, "fixture must begin with a stale connector mapping")
applied = {}
event("monitor.added", returned)
check_rule("DP-7", portrait_rule)
assert(next(applied) == "DP-7" and next(applied, "DP-7") == nil, "only the returning display is configured")
check_identities({ ["DP-7"] = portrait.description })

-- Repeated notifications should leave an output alone once it matches.
returned.width, returned.height, returned.refresh_rate = 2560, 1440, 120
returned.x, returned.y, returned.scale, returned.transform = -1440, 0, 1.25, 1
applied = {}
event("monitor.added", returned)
assert(next(applied) == nil)

event("monitor.removed", primary)
set_outputs({ returned, secondary, no_description, empty_description })
check_identities({ ["DP-3"] = "Example Twin #2" })
local replacement = { name = "HDMI-A-2", description = primary.description }
set_outputs({ returned, secondary, no_description, empty_description, replacement })
event("monitor.added", replacement)
check_rule("HDMI-A-2", { mode = "1920x1080@60", position = "1920x0", scale = 1 })
check_identities({ ["HDMI-A-2"] = "Example Twin", ["DP-3"] = "Example Twin #2" })

local ledger = assert(io.open(monitor_state .. "/workspaces"))
local contents = ledger:read("*a")
ledger:close()
assert(contents:find("0\tDP-7\tExample Portrait P001\n", 1, true))
assert(contents:find("3\t\tExample Wide W007\n", 1, true))
assert(not listeners["workspace.created"], "stock workspace engine was loaded")
assert(#actions == 0 and workspaces[1].id == 1 and workspaces[2].id == 22)
assert(rules["22"].default_name == "Project" and rules["22"].persistent)
assert(shim.workspace_id(returned, 22) == 22)
shim.focus(22)()
assert(#actions == 1 and actions[1].workspace == "22", "focus must use the global workspace ID")

-- Stock Display saves on the new connector under the same key and retains
-- the other saved fields when changing only the scale.
assert(os.execute("omarchy-hyprland-monitor-persist DP-7 1.75"))
local profile = assert(io.open(monitor_state .. "/settings"))
local saved = profile:read("*a")
profile:close()
local _, portrait_rows = saved:gsub("\tExample Portrait P001\n", "")
assert(portrait_rows == 1)
assert(saved:find("2560x1440@120\t-1440x0\t1.75\t1\tExample Portrait P001\n", 1, true))

-- A clean start needs connector aliases before the user saves a first profile.
assert(os.remove(monitor_state .. "/settings"))
assert(os.remove(monitor_state .. "/workspaces"))
assert(os.remove(monitor_state))
set_outputs({ secondary, replacement })
event("config.reloaded")
assert(cli_identity("DP-3") == "Example Twin")
assert(cli_identity("HDMI-A-2") == "Example Twin #2")

local bindings, unbound = {}, {}
hl.define_submap = function() end
hl.unbind = function(key) unbound[key] = true end
hl.dsp.window = { move = function(args) return args end }
o.bind = function(key, _, action) bindings[key] = action end
dofile("hypr/workspace-binds.lua")
assert(unbound["SUPER + code:10"] and unbound["SUPER + SHIFT + code:10"])
assert(unbound["SUPER + code:19"] and unbound["SUPER + SHIFT + code:19"])
assert(not unbound["SUPER + Fcode:10"])
assert(bindings["SUPER + 0"].workspace == "22" and bindings["SUPER + F1"].workspace == "23")

print("stock Display profiles, reconnects and global workspace IDs: ok")
