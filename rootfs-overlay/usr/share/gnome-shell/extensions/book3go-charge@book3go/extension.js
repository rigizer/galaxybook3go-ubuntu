// book3go-charge@book3go: "충전 한도" Quick Settings item (battery charge limit), 2026-10-27.
// State = /sys/module/s2mm006/parameters/{charge_end,charge_parked,charge_soc} (s2mm006 v3.0, world-readable).
//   charge_end 100 = off (default). Otherwise charging stops at charge_end % and resumes at charge_end-1 %.
// Toggle on  -> StartUnit book3go-charge-limit@<pct>.service (pct = slider value, 85 the first time)
// Toggle off -> StartUnit book3go-charge-limit@off.service
// The slider (50..100 %, 5 % steps) applies its value 0.8 s after the last change while the limit is on.
// The unit runs /usr/local/sbin/book3go-charge-limit (writes the params, keeps/removes
// /etc/modprobe.d/book3go-charge-limit.conf). Permission: /etc/polkit-1/rules.d/50-book3go-charge-limit.rules.
// Hidden when charge_end does not exist (s2mm006 not loaded or older than v3.0).
import Gio from 'gi://Gio';
import GLib from 'gi://GLib';
import GObject from 'gi://GObject';
import St from 'gi://St';
import * as Main from 'resource:///org/gnome/shell/ui/main.js';
import * as PopupMenu from 'resource:///org/gnome/shell/ui/popupMenu.js';
import * as QuickSettings from 'resource:///org/gnome/shell/ui/quickSettings.js';
import {Slider} from 'resource:///org/gnome/shell/ui/slider.js';
import {Extension} from 'resource:///org/gnome/shell/extensions/extension.js';

const P = '/sys/module/s2mm006/parameters';
const MIN = 50, MAX = 100, STEP = 5, DEFAULT = 85;
const ICON = 'battery-level-80-charging-symbolic';

function readParam(name) {
    try {
        const [ok, bytes] = GLib.file_get_contents(`${P}/${name}`);
        return ok ? new TextDecoder().decode(bytes).trim() : null;
    } catch (e) {
        return null;
    }
}

const ChargeToggle = GObject.registerClass(
class ChargeToggle extends QuickSettings.QuickMenuToggle {
    _init() {
        super._init({title: '충전 한도', iconName: ICON, toggleMode: false});
        this._bus = Gio.DBus.system;
        this._pct = DEFAULT;
        this._applyTimer = 0;
        this._pollTimer = 0;
        this._settingSlider = false;
        this.menu.setHeader(ICON, '충전 한도', '배터리를 정한 % 에서 멈춤');
        this._label = new PopupMenu.PopupMenuItem('', {reactive: false});
        this.menu.addMenuItem(this._label);
        const item = new PopupMenu.PopupBaseMenuItem({activate: false});
        this._slider = new Slider(0);
        this._slider.accessible_name = '충전 한도';
        this._slider.connect('notify::value', () => this._onSlider());
        item.add_child(new St.Label({text: `${MIN}%`, y_align: 2}));
        item.add_child(this._slider);
        this._slider.x_expand = true;
        item.add_child(new St.Label({text: `${MAX}%`, y_align: 2}));
        this.menu.addMenuItem(item);
        this._status = new PopupMenu.PopupMenuItem('', {reactive: false});
        this.menu.addMenuItem(this._status);
        this.connect('clicked', () => this._onClicked());
        this.menu.connect('open-state-changed', (m, open) => {
            if (open)
                this._refresh();
        });
        const end = parseInt(readParam('charge_end'), 10);
        if (end >= MIN && end < MAX)
            this._pct = end;
        this._setSlider(this._pct);
        this._refresh();
        // charge_parked changes on its own (driver watchdog every 30 s)
        this._pollTimer = GLib.timeout_add_seconds(GLib.PRIORITY_DEFAULT, 30, () => {
            this._refresh();
            return GLib.SOURCE_CONTINUE;
        });
    }

    _setSlider(pct) {
        this._settingSlider = true;
        this._slider.value = (pct - MIN) / (MAX - MIN);
        this._settingSlider = false;
        this._label.label.text = `한도: ${pct}%`;
    }

    _onSlider() {
        if (this._settingSlider)
            return;
        const pct = Math.round((MIN + this._slider.value * (MAX - MIN)) / STEP) * STEP;
        this._pct = Math.min(MAX, Math.max(MIN, pct));
        this._label.label.text = `한도: ${this._pct}%`;
        if (!this.checked)
            return;
        if (this._applyTimer)
            GLib.source_remove(this._applyTimer);
        this._applyTimer = GLib.timeout_add(GLib.PRIORITY_DEFAULT, 800, () => {
            this._applyTimer = 0;
            this._apply(this._pct >= MAX ? 'off' : String(this._pct));
            return GLib.SOURCE_REMOVE;
        });
    }

    _refresh() {
        const end = parseInt(readParam('charge_end'), 10);
        const parked = readParam('charge_parked') === 'Y';
        const soc = readParam('charge_soc');
        const on = end >= MIN && end < MAX;
        this.checked = on;
        if (on) {
            this.subtitle = parked ? `${end}% 에서 멈춤 · 대기 중` : `${end}% 에서 멈춤`;
            if (!this._applyTimer && end !== this._pct) {
                this._pct = end;
                this._setSlider(end);
            }
        } else {
            this.subtitle = '꺼짐';
        }
        const socTxt = soc && soc !== '-1' ? `배터리 ${soc}%` : '배터리 % 모름';
        this._status.label.text = parked ? `충전 멈춤 (${socTxt})` : `${socTxt}`;
    }

    _onClicked() {
        if (this.checked)
            this._apply('off');
        else
            this._apply(String(this._pct >= MAX ? DEFAULT : this._pct));
    }

    _apply(arg) {
        const unit = `book3go-charge-limit@${arg}.service`;
        this.subtitle = '적용 중';
        this._bus.call('org.freedesktop.systemd1', '/org/freedesktop/systemd1',
            'org.freedesktop.systemd1.Manager', 'StartUnit', new GLib.Variant('(ss)', [unit, 'replace']),
            new GLib.VariantType('(o)'), Gio.DBusCallFlags.ALLOW_INTERACTIVE_AUTHORIZATION, -1, null,
            (c, res) => {
                try {
                    c.call_finish(res);
                } catch (e) {
                    console.warn(`book3go-charge: StartUnit ${unit}: ${e.message}`);
                    Main.notify('충전 한도', `적용 실패: ${e.message}`);
                }
                // the oneshot unit finishes within a second
                GLib.timeout_add(GLib.PRIORITY_DEFAULT, 1200, () => {
                    this._refresh();
                    return GLib.SOURCE_REMOVE;
                });
            });
    }

    destroy() {
        if (this._applyTimer)
            GLib.source_remove(this._applyTimer);
        if (this._pollTimer)
            GLib.source_remove(this._pollTimer);
        this._applyTimer = this._pollTimer = 0;
        super.destroy();
    }
});

const ChargeIndicator = GObject.registerClass(
class ChargeIndicator extends QuickSettings.SystemIndicator {
    _init() {
        super._init();
        this.quickSettingsItems.push(new ChargeToggle());
    }

    destroy() {
        this.quickSettingsItems.forEach(i => i.destroy());
        super.destroy();
    }
});

export default class Book3goChargeExtension extends Extension {
    enable() {
        if (!GLib.file_test(`${P}/charge_end`, GLib.FileTest.EXISTS))
            return;
        this._indicator = new ChargeIndicator();
        Main.panel.statusArea.quickSettings.addExternalIndicator(this._indicator);
        console.log(`book3go-charge: enabled, charge_end=${readParam('charge_end')}`);
    }

    disable() {
        this._indicator?.destroy();
        this._indicator = null;
    }
}
