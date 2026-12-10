#!/usr/bin/env node

const assert = require("node:assert/strict")
const fs = require("node:fs")
const path = require("node:path")
const vm = require("node:vm")

const widget = fs.readFileSync(path.join(__dirname, "..", "Workspaces.qml"), "utf8")
const root = {}
const context = vm.createContext({ root })
for (const name of ["hyprBlock", "loadsWorkspaceHelper", "installOwnershipBeforeOmarchy", "hyprFileConfigured"]) {
  const fn = widget.match(new RegExp(`^  function ${name}\\([\\s\\S]*?^  }`, "m"))
  assert(fn, `missing setup function ${name}`)
  vm.runInContext(fn[0], context)
  root[name] = context[name]
}
root.hyprMarker = "-- >>> omarchy-workspace-manager"

const bootstrap = 'dofile("/usr/share/omarchy/default/hypr/bootstrap.lua")'
const defaults = "require ('default.hypr.omarchy')"
const config = `${bootstrap}\n-- ${defaults}\n${defaults}\nrequire("hypr.monitors")\n`
const configured = root.installOwnershipBeforeOmarchy(config)

assert(configured.indexOf("workspace-ownership.lua") > configured.indexOf("-- " + defaults))
assert(configured.indexOf("workspace-ownership.lua") < configured.indexOf("\n" + defaults))
assert(root.loadsWorkspaceHelper(configured, "workspace-ownership.lua"))
assert.equal(root.installOwnershipBeforeOmarchy(configured), configured)
assert(!root.loadsWorkspaceHelper('-- dofile("workspace-ownership.lua")', "workspace-ownership.lua"))
const custom = root.installOwnershipBeforeOmarchy('require("custom.bootstrap")')
assert(custom.indexOf("workspace-ownership.lua") < custom.indexOf('require("custom.bootstrap")'))
assert(root.hyprFileConfigured({ text: () => 'dofile("hypr/workspace-rules.lua")' }, "workspace-rules.lua"))
assert(root.hyprFileConfigured({ text: () => root.hyprBlock("workspace-binds.lua") }, "workspace-binds.lua"))

console.log("workspace ownership setup order: ok")
