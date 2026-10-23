-- book3go (CHANGES 87): a newly connected Bluetooth audio sink becomes the
-- default output. It is written as the user's configured default, so the
-- previous choice goes to the history and returns when the earphones leave.
log = Log.open_topic ("s-book3go-bt")

SimpleEventHook {
  name = "book3go/bt-sink-becomes-default",
  interests = {
    EventInterest {
      Constraint { "event.type", "=", "node-added" },
      Constraint { "media.class", "=", "Audio/Sink" },
      Constraint { "node.name", "#", "bluez_output.*" },
    },
  },
  execute = function (event)
    local node = event:get_subject ()
    local name = node.properties ["node.name"]
    local om = event:get_source ():call ("get-object-manager", "metadata")
    local md = om:lookup { Constraint { "metadata.name", "=", "default" } }
    if not md or not name then return end
    log:info ("new bluetooth sink " .. name .. " -> default")
    md:set (0, "default.configured.audio.sink", "Spa:String:JSON",
        Json.Object { ["name"] = name }:to_string ())
  end
}:register ()
