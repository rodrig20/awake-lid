--!nonstrict

local status = noctalia.state.get("awake_lid_status") or {
  active = false,
  busy = false,
  available = true,
}
local requestId = 0

local function render()
  local active = status.active == true
  shortcut.setLabel(if active then noctalia.tr("shortcut.active") else noctalia.tr("shortcut.inactive"))
  shortcut.setIcon("moon", "moon-off")
  shortcut.setActive(active)
  shortcut.setEnabled(status.available ~= false and status.busy ~= true)
end

noctalia.state.watch("awake_lid_status", function(value)
  if type(value) == "table" then
    status = value
    render()
  end
end)

render()

function onClick()
  if status.available == false or status.busy == true then return end
  requestId += 1
  noctalia.state.set("awake_lid_command", {
    action = "toggle",
    requestId = `shortcut-{requestId}`,
  })
end
