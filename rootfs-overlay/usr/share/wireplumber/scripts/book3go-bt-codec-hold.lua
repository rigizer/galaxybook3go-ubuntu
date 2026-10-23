-- book3go (codec-switch 2026-10-24): hold linking while a Bluetooth sink is
-- being recreated by a profile/codec switch.
--
-- Stock linking/rescan.lua already blocks rescans for 2 s after a bluez item
-- is removed, but (a) any session-item-added re-enables it, (b) the SSC codec
-- switch can take longer than 2 s, and (c) mpris-pause pushes its own
-- rescan-for-linking event that bypasses the 2 s gate. Result: stream goes to
-- the speaker, player pauses, then the new codec node appears.
--
-- This hook stops every rescan-for-linking while a removed bluez_output node
-- has not come back (same node.name) and its device still exists, up to
-- HOLD_MSEC. Streams stay unlinked (silent) instead of moving to the speaker.
-- A real disconnect (bluez device removed) pauses the MPRIS players first (see below).
log = Log.open_topic ("s-book3go-bt-hold")

HOLD_MSEC = 5000
pending = {}     -- node.name -> device.id
timer = nil

local function release (source, why)
  if timer then timer:destroy (); timer = nil end
  if next (pending) == nil then return end
  pending = {}
  log:info ("release hold: " .. why)
  source:call ("schedule-rescan", "linking")
end

SimpleEventHook {
  name = "book3go/bt-hold-on-remove",
  before = "linking/linkable-removed",
  interests = {
    EventInterest {
      Constraint { "event.type", "=", "session-item-removed" },
      Constraint { "device.api", "=", "bluez5" },
      Constraint { "item.node.type", "=", "device" },
      Constraint { "item.node.direction", "=", "input" },
    },
  },
  execute = function (event)
    local si = event:get_subject ()
    local source = event:get_source ()
    local name = si.properties ["node.name"]
    if not name then return end
    pending [name] = si.properties ["device.id"] or true
    log:info ("hold linking: " .. name .. " removed")
    if timer then timer:destroy () end
    timer = Core.timeout_add (HOLD_MSEC, function ()
      timer = nil
      release (source, "timeout")
      return false
    end)
  end
}:register ()

SimpleEventHook {
  name = "book3go/bt-hold-on-add",
  interests = {
    EventInterest {
      Constraint { "event.type", "=", "session-item-added" },
      Constraint { "item.node.type", "=", "device" },
    },
  },
  execute = function (event)
    local name = event:get_subject ().properties ["node.name"]
    if name and pending [name] then
      release (event:get_source (), name .. " is back")
    end
  end
}:register ()

-- Real disconnect: the Bluetooth device itself is gone. linking.pause-playback is off (it would
-- also pause on every codec switch), so pause the MPRIS players here, then release the hold a
-- moment later: the streams move to the speaker already paused instead of playing out loud.
mpris = Plugin.find ("mpris")
PAUSE_SETTLE_MSEC = 800

SimpleEventHook {
  name = "book3go/bt-hold-on-device-removed",
  interests = {
    EventInterest {
      Constraint { "event.type", "=", "device-removed" },
      Constraint { "device.api", "=", "bluez5" },
    },
  },
  execute = function (event)
    local source = event:get_source ()
    local n = 0
    if mpris then
      local players = mpris:call ("get-players") or {}
      for _, player in ipairs (players) do
        mpris:call ("pause", player ["name"])
        n = n + 1
      end
    end
    log:info ("bluetooth device removed: paused " .. n .. " media player(s)")
    if next (pending) == nil then return end
    if timer then timer:destroy () end
    timer = Core.timeout_add (PAUSE_SETTLE_MSEC, function ()
      timer = nil
      release (source, "device removed")
      return false
    end)
  end
}:register ()

SimpleEventHook {
  name = "book3go/bt-hold-rescan",
  before = "linking/rescan",
  interests = {
    EventInterest {
      Constraint { "event.type", "=", "rescan-for-linking" },
    },
  },
  execute = function (event)
    if next (pending) ~= nil then
      log:info ("rescan held (bluez sink switching)")
      event:stop_processing ()
    end
  end
}:register ()
