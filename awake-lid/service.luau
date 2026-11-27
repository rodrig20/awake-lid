--!nonstrict
-- Local Noctalia plugin. It owns the systemd inhibitor, then turns the
-- internal display off as soon as the lid closes. The saved brightness is
-- restored when the lid opens or the mode is disabled.

local UNIT = "noctalia-awake-lid.service"
local LEGACY_UNIT = "noctalia-lid-guard.service"
local CHECK_COMMAND = `systemctl --user is-active --quiet {UNIT}`
local START_COMMAND = `systemctl --user reset-failed {UNIT} >/dev/null 2>&1 || true; systemctl --user stop {LEGACY_UNIT} >/dev/null 2>&1 || true; ` .. table.concat({
  `systemd-run --user --quiet --collect --unit={UNIT}`,
  `--description='Noctalia Awake Lid'`,
  `systemd-inhibit --what=handle-lid-switch`,
  `--who='Noctalia Awake Lid'`,
  `--why='Keep background jobs running while the laptop lid is closed'`,
  `--mode=block sleep infinity`,
}, " ")
local STOP_COMMAND = `systemctl --user stop {UNIT} {LEGACY_UNIT}`

local LID_BUS = { "busctl", "get-property", "org.freedesktop.login1", "/org/freedesktop/login1", "org.freedesktop.login1.Manager", "LidClosed" }

local runtimeDir = noctalia.getenv("XDG_RUNTIME_DIR") or "/tmp"
local savedPath = `{runtimeDir}/noctalia-awake-lid-brightness`

local statusKey = "awake_lid_status"
local commandKey = "awake_lid_command"

local active = false
local busy = false
local available = noctalia.commandExists("systemctl")
  and noctalia.commandExists("systemd-run")
  and noctalia.commandExists("systemd-inhibit")
local dimAvailable = noctalia.commandExists("brightnessctl")
local lidAvailable = noctalia.commandExists("busctl")

local dimmed = noctalia.fileExists(savedPath)
local settingDim = false
local restoring = false
local revision = 0

local function publish(errorMessage)
  revision += 1
  noctalia.state.set(statusKey, {
    active = active,
    busy = busy,
    available = available,
    dimAvailable = dimAvailable,
    lidAvailable = lidAvailable,
    dimmed = dimmed,
    error = errorMessage or "",
    revision = revision,
  })
end

local function checkActive(callback)
  noctalia.runAsync(CHECK_COMMAND, function(result)
    active = result.exitCode == 0
    if callback then callback(active) end
  end)
end

local function refresh(callback)
  if not available then
    active = false
    publish(noctalia.tr("error.missing_systemd"))
    if callback then callback(false) end
    return
  end

  checkActive(function(currentActive)
    publish()
    if callback then callback(currentActive) end
  end)
end

local function applyOffBrightness()
  if dimmed or settingDim or not dimAvailable then return end
  settingDim = true

  local function setOff()
    noctalia.runAsync({ "brightnessctl", "set", "0%" }, function(result)
      settingDim = false
      if result.exitCode == 0 then
        dimmed = true
        publish()
      end
    end)
  end

  if noctalia.fileExists(savedPath) then
    setOff()
    return
  end

  noctalia.runAsync({ "brightnessctl", "get" }, function(result)
    local saved = result.exitCode == 0 and string.match(result.stdout or "", "%d+") or nil
    if saved == nil then
      settingDim = false
      return
    end
    noctalia.writeFile(savedPath, saved)
    setOff()
  end)
end

local function restoreSavedBrightness(callback)
  if restoring then
    if callback then callback() end
    return
  end
  restoring = true

  local saved = noctalia.readFile(savedPath)
  if saved then saved = string.match(saved, "%d+") end

  if saved == nil then
    noctalia.removeFile(savedPath)
    dimmed = false
    restoring = false
    publish()
    if callback then callback() end
    return
  end

  noctalia.runAsync({ "brightnessctl", "set", saved }, function(result)
    if result.exitCode == 0 then dimmed = false end
    noctalia.removeFile(savedPath)
    restoring = false
    publish()
    if callback then callback() end
  end)
end

local function readLidClosed(callback)
  if not lidAvailable then
    callback(false)
    return
  end

  noctalia.runAsync(LID_BUS, function(result)
    local stdout = result.stdout or ""
    local closed = result.exitCode == 0 and string.find(stdout, "true", 1, true) ~= nil
    callback(closed)
  end)
end

local function finishToggle(expectedActive, result)
  if result.exitCode ~= 0 then
    busy = false
    local detail = noctalia.string.trim(result.stderr or "")
    if detail == "" then detail = noctalia.tr("error.command_failed") end
    publish(detail)
    noctalia.notifyError(noctalia.tr("title"), detail)
    return
  end

  refresh(function(currentActive)
    busy = false
    active = currentActive
    publish()

    if currentActive ~= expectedActive then
      noctalia.notifyError(noctalia.tr("title"), noctalia.tr("error.state_mismatch"))
    elseif currentActive then
      noctalia.notify(noctalia.tr("notification.enabled.title"), noctalia.tr("notification.enabled.body"))
    else
      noctalia.notify(noctalia.tr("notification.disabled.title"), noctalia.tr("notification.disabled.body"))
    end
  end)
end

local function setActive(nextActive)
  if busy or not available then return end
  busy = true
  publish()

  if nextActive then
    noctalia.runAsync(START_COMMAND, function(result)
      finishToggle(true, result)
    end)
  else
    noctalia.runAsync(STOP_COMMAND, function(result)
      finishToggle(false, result)
      if dimmed then restoreSavedBrightness() end
    end)
  end
end

noctalia.state.watch(commandKey, function(command)
  if type(command) ~= "table" then return end

  if command.action == "toggle" then
    refresh(function(currentActive)
      setActive(not currentActive)
    end)
  elseif command.action == "enable" then
    setActive(true)
  elseif command.action == "disable" then
    setActive(false)
  elseif command.action == "refresh" then
    refresh()
  end
end)

noctalia.setUpdateInterval(1000)
refresh()

function update()
  if busy then return end

  checkActive(function(currentActive)
    readLidClosed(function(closed)
      if not currentActive then
        if dimmed then restoreSavedBrightness() end
        return
      end

      if closed then
        if not dimmed then applyOffBrightness() end
      elseif dimmed then
        restoreSavedBrightness()
      end
    end)
  end)
end

function onIpc(event, _payload)
  if event == "toggle" then
    refresh(function(currentActive)
      setActive(not currentActive)
    end)
  elseif event == "enable" then
    setActive(true)
  elseif event == "disable" then
    setActive(false)
  elseif event == "refresh" or event == "status" then
    refresh()
  end
end
