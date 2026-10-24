// book3go-bl-fade: fade backlight changes at the source (GNOME Shell 50 BrightnessManager).
//
// Shell 50 path (misc/brightnessManager.js): every key, slider tick, gsd idle-dim (SetDimming) and
// ambient (SetAutoBrightnessTarget) ends in BrightnessManager._sync() ->
// MonitorBrightnessScale.setBacklight(rel) -> MetaBacklight.brightness = int  (mutter -> logind -> sysfs).
// Mutter's notify::brightness comes back as 'backlights-changed' -> _sync() -> syncWithBacklight(),
// which treats any value != _currentBacklightBrightness as a *system* change (scale jumps, dimming off).
//
// We patch the (unexported) MonitorBrightnessScale prototype:
//  * setBacklight(rel): record the target and walk the integer level toward it on an 8 ms timer
//    (ease-out, FADE_MS). The target is never written before the walk, so nothing ever jumps.
//    A new target mid-fade (slider drag, key repeat, dim) retargets from the current level.
//  * syncWithBacklight(): values we wrote ourselves (including late echoes of intermediate steps)
//    are swallowed, so mutter's read-back can never feed back into the scale (no loop).
//    A genuinely foreign value cancels the fade and is handled like stock Shell.
import GLib from 'gi://GLib';
import * as Main from 'resource:///org/gnome/shell/ui/main.js';
import {Extension} from 'resource:///org/gnome/shell/extensions/extension.js';

const FADE_MS = 350;   // r130 v2.1: longer, finer (user: "스르륵")
const TICK_MS = 8;
const ECHO_MS = 1500;   // how long a value we wrote counts as "ours"

// Levels are already perceptual (CIE1931 brightness-levels, linearly interpolated by pwm-backlight with
// num-interpolated-steps), so the ramp is near-linear in level space with soft ends (smoothstep).
function easeOut(t) {
    return t * t * (3 - 2 * t);
}

export default class BlFade extends Extension {
    enable() {
        const mgr = Main.brightnessManager;
        const scale = mgr?.scales?.[0];
        if (!scale) {
            console.warn('book3go-bl-fade: no backlight scale, not patching');
            return;
        }
        const proto = Object.getPrototypeOf(scale);
        this._proto = proto;
        this._origSet = proto.setBacklight;
        this._origSync = proto.syncWithBacklight;
        const origSet = this._origSet;
        const origSync = this._origSync;

        const stop = s => {
            if (s._blfTimer) {
                GLib.source_remove(s._blfTimer);
                s._blfTimer = 0;
            }
        };
        const mine = (s, v) => {
            const now = GLib.get_monotonic_time() / 1000;
            s._blfWritten = (s._blfWritten ?? []).filter(e => now - e.t < ECHO_MS);
            return s._blfWritten.some(e => e.v === v);
        };
        const write = (s, bl, level) => {
            s._blfWritten = s._blfWritten ?? [];
            s._blfWritten.push({v: level, t: GLib.get_monotonic_time() / 1000});
            s._currentBacklightBrightness = level;   // before the set: a synchronous notify sees it as ours
            bl.brightness = level;
        };

        proto.setBacklight = function (rel) {
            const bls = this._getBacklights();
            if (bls.length !== 1)                    // multi-panel: keep stock behaviour
                return origSet.call(this, rel);
            const bl = bls[0];
            const {brightnessMin: min, brightnessMax: max} = bl;
            const target = Math.trunc(min + (max - min) * rel);   // same int as stock assignment
            if (target === this._blfTarget && this._blfTimer)
                return;                              // _sync() re-asserting the running target
            const cur = this._blfTimer ? this._blfLevel : bl.brightness;
            this._blfTarget = target;
            if (cur === target) {
                stop(this);
                this._blfLevel = target;
                this._currentBacklightBrightness = target;
                return;
            }
            stop(this);
            this._blfFrom = cur;
            this._blfLevel = cur;
            this._blfT0 = GLib.get_monotonic_time() / 1000;
            this._blfTimer = GLib.timeout_add(GLib.PRIORITY_HIGH, TICK_MS, () => {
                const t = Math.min(1, (GLib.get_monotonic_time() / 1000 - this._blfT0) / FADE_MS);
                let lv = this._blfFrom + Math.round((this._blfTarget - this._blfFrom) * easeOut(t));
                if (t >= 1)
                    lv = this._blfTarget;
                if (lv !== this._blfLevel) {
                    this._blfLevel = lv;
                    write(this, bl, lv);
                }
                if (lv === this._blfTarget) {
                    this._blfTimer = 0;
                    return GLib.SOURCE_REMOVE;
                }
                return GLib.SOURCE_CONTINUE;
            });
        };

        proto.syncWithBacklight = function () {
            const [bl] = this._getBacklights();
            if (bl && bl.brightness !== this._currentBacklightBrightness && mine(this, bl.brightness))
                return false;                        // echo of our own step: not a system change
            if (bl && bl.brightness !== this._currentBacklightBrightness)
                stop(this);                          // foreign writer wins; stock handling below
            return origSync.call(this);
        };
    }

    disable() {
        if (!this._proto)
            return;
        for (const s of Main.brightnessManager?.scales ?? []) {
            if (s._blfTimer) {
                GLib.source_remove(s._blfTimer);
                s._blfTimer = 0;
                if (s._blfTarget !== undefined)
                    this._origSet.call(s, (s._blfTarget - s._getBacklights()[0].brightnessMin) /
                        (s._getBacklights()[0].brightnessMax - s._getBacklights()[0].brightnessMin));
            }
        }
        this._proto.setBacklight = this._origSet;
        this._proto.syncWithBacklight = this._origSync;
        this._proto = null;
    }
}
