-- Workspace Super Manager owns global workspace IDs. Omarchy 4.5's stock
-- monitor-workspaces module owns blocks of ten IDs per physical monitor and
-- reconciles them on every config reload and monitor change. Loading both
-- managers makes each one "fix" the other, which renumbers workspaces and
-- moves windows when a monitor is unplugged.
--
-- Load this file before default.hypr.omarchy. It supplies the stock bindings
-- and Display identity API without loading the stock workspace engine.

local MODULE = "default.hypr.monitor-workspaces"
local M = { slots = 10 }

local function write_identities(path, content)
  -- The Display CLI may be reading the ledger while a monitor arrives.
  local command = io.popen("mktemp -- " .. o.shell_quote(path .. ".XXXXXX"))
  if not command then return end
  local temporary = command:read("*l")
  command:close()
  if not temporary then return end

  local file = io.open(temporary, "w")
  if file then
    local written = file:write(content)
    local closed = file:close()
    if written and closed and os.rename(temporary, path) then return end
  end
  os.remove(temporary)
end

local function refresh_identities(gone)
  local identities = {}
  local monitors = {}
  for _, monitor in ipairs(hl.get_monitors()) do
    if not monitor.is_mirror and monitor.name ~= gone then
      local description = monitor.description or ""
      monitors[#monitors + 1] = {
        name = monitor.name,
        description = description ~= "" and description:gsub("[\t\n]", " ") or monitor.name,
      }
    end
  end
  if #monitors == 0 then return identities end
  table.sort(monitors, function(left, right) return left.name < right.name end)

  -- The stock Display writer reads this ledger before falling back to the
  -- description or connector. Keep old block numbers as file metadata only.
  local paths = require("default.hypr.paths")
  local directory = paths.state_home .. "/omarchy/monitors"
  local path = directory .. "/workspaces"
  local file = io.open(path, "r")
  local previous = file and file:read("*a") or ""
  if file then file:close() end

  local rows, current, taken = {}, {}, {}
  local next_block = 0
  for line in previous:gmatch("[^\n]+") do
    local block, connector, identity = line:match("^(%d+)\t([^\t]*)\t([^\t]+)$")
    if block then
      block = tonumber(block)
      rows[identity] = block
      current[connector] = identity
      next_block = math.max(next_block, block + 1)
    end
  end

  -- Reserve valid existing identities first so a surviving duplicate keeps
  -- its suffix. Discard stale connector mappings when the hardware differs.
  for _, monitor in ipairs(monitors) do
    local identity = current[monitor.name]
    if identity and not taken[identity]
        and (identity == monitor.description or identity:gsub(" #%d+$", "") == monitor.description) then
      identities[monitor.name] = identity
      taken[identity] = monitor.name
    end
  end
  for _, monitor in ipairs(monitors) do
    if not identities[monitor.name] then
      local identity = monitor.description
      local suffix = 1
      while taken[identity] do
        suffix = suffix + 1
        identity = monitor.description .. " #" .. suffix
      end
      identities[monitor.name] = identity
      taken[identity] = monitor.name
      if rows[identity] == nil then
        rows[identity] = next_block
        next_block = next_block + 1
      end
    end
  end

  local ordered = {}
  for identity in pairs(rows) do
    ordered[#ordered + 1] = identity
  end
  table.sort(ordered, function(left, right)
    if rows[left] == rows[right] then return left < right end
    return rows[left] < rows[right]
  end)
  local lines = {}
  for _, identity in ipairs(ordered) do
    lines[#lines + 1] = rows[identity] .. "\t" .. (taken[identity] or "") .. "\t" .. identity .. "\n"
  end
  local content = table.concat(lines)
  if content ~= previous then
    if not file then os.execute("mkdir -p -- " .. o.shell_quote(directory)) end
    write_identities(path, content)
  end
  return identities
end

function M.identities()
  return refresh_identities()
end

local function literal(value)
  if value == nil then return "nil" end
  return string.format("%q", value)
end

local function action(fn, expression)
  if o and o.bind_expressions then o.bind_expressions[fn] = expression end
  return fn
end

function M.workspace_id(_, slot)
  return tonumber(slot) or slot
end

function M.focus(slot, monitor_name)
  return action(function()
    if monitor_name then
      local monitor = hl.get_monitor(monitor_name)
      if monitor and not monitor.focused then
        hl.dispatch(hl.dsp.focus({ monitor = monitor.name }))
      end
    end
    hl.dispatch(hl.dsp.focus({ workspace = tostring(slot) }))
  end, "o.workspaces.focus(" .. tostring(slot)
    .. (monitor_name and ", " .. literal(monitor_name) or "") .. ")")
end

function M.move_window(slot, follow)
  return action(function()
    local window = hl.get_active_window()
    if window then
      hl.dispatch(hl.dsp.window.move({
        workspace = tostring(slot),
        follow = follow ~= false,
        window = "address:" .. window.address,
      }))
    end
  end, "o.workspaces.move_window(" .. tostring(slot)
    .. (follow == false and ", false" or "") .. ")")
end

function M.move_to_monitor(direction)
  return action(function()
    local target = hl.get_monitor(direction)
    if target then
      hl.dispatch(hl.dsp.workspace.move({ monitor = target.name }))
    end
  end, "o.workspaces.move_to_monitor(" .. literal(direction) .. ")")
end

function M.move_window_to_monitor(direction)
  return action(function()
    local target = hl.get_monitor(direction)
    if target then
      hl.dispatch(hl.dsp.window.move({ monitor = target.name }))
    end
  end, "o.workspaces.move_window_to_monitor(" .. literal(direction) .. ")")
end

function M.reconcile()
  -- Workspace Super Manager's rules are authoritative. Intentionally empty.
end

package.loaded[MODULE] = nil
package.preload[MODULE] = function()
  o.workspaces = M
  -- Populate the CLI's lookup even before the first Display profile is saved.
  hl.on("hyprland.start", M.identities)
  hl.on("config.reloaded", M.identities)
  hl.on("monitor.added", M.identities)
  hl.on("monitor.removed", function(monitor)
    refresh_identities(monitor and monitor.name)
  end)
  return M
end
