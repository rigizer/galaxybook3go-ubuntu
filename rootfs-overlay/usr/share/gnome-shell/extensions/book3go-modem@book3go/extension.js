// book3go-modem@book3go: "5G 모뎀" Quick Settings toggle.
// State = ActiveState of book3go-modem.service (systemd D-Bus, PropertiesChanged).
// On  -> StartUnit book3go-modem.service, then book3go-modem-guard.service.
// Off -> StopUnit book3go-modem.service (the guard stops with it: Requires=).
// Permission: /etc/polkit-1/rules.d/50-book3go-modem.rules (start/stop of these 2 units only).
// Not shown at all when /proc/cmdline lacks book3go.modem=on (the units would be skipped).
// v3 (r130): QuickMenuToggle with a ">" menu: status (modem, ModemManager, data interface) + "설정"
// which opens the 모바일 네트워크 app (io.book3go.MobileNetwork.desktop, /usr/local/bin/book3go-mobile-network).
// v4 (2026-10-27): airplane mode also turns the modem off. AirplaneWatcher follows
// org.gnome.SettingsDaemon.Rfkill AirplaneMode (session bus):
//   true  -> StartUnit book3go-modem-airplane-on.service  (root: if the modem is active, write
//            /var/lib/book3go/modem-airplane and stop it; modem-off is then written as for any stop)
//   false -> StartUnit book3go-modem-airplane-off.service (root: only if modem-airplane exists,
//            remove it and start the modem + guard again)
// The state lives in /var/lib/book3go, so it survives a shell restart and a reboot; on enable the
// watcher sends airplane-off once when airplane mode is off (restores a pending modem-airplane).
// gsd-rfkill counts only Wi-Fi + Bluetooth, so "Wi-Fi off, then Bluetooth off" (or the reverse)
// also reads as AirplaneMode=true. That is NOT treated as airplane mode here: the modem is stopped
// only if (a) the Quick Settings airplane toggle was clicked in the last 3 s, or (b) Bluetooth and
// Wi-Fi (NetworkManager WirelessEnabled) both went off within 3 s of each other, around the
// AirplaneMode change (what one rfkill "block all" does: GNOME Settings' switch or a D-Bus set).
// gsd itself cannot be told about the modem, so the airplane icon may still show in that case.
// Test hook: BOOK3GO_RFKILL_BUS=<address> watches gsd-rfkill on that bus instead of the session bus.
import Gio from 'gi://Gio';
import GLib from 'gi://GLib';
import GObject from 'gi://GObject';
import Shell from 'gi://Shell';
import * as Main from 'resource:///org/gnome/shell/ui/main.js';
import * as PopupMenu from 'resource:///org/gnome/shell/ui/popupMenu.js';
import * as QuickSettings from 'resource:///org/gnome/shell/ui/quickSettings.js';
import {Extension} from 'resource:///org/gnome/shell/extensions/extension.js';

const BUS = 'org.freedesktop.systemd1';
const MGR = '/org/freedesktop/systemd1';
const MGR_IF = 'org.freedesktop.systemd1.Manager';
const UNIT_IF = 'org.freedesktop.systemd1.Unit';
const MODEM = 'book3go-modem.service';
const GUARD = 'book3go-modem-guard.service';
const SETTINGS_APP = 'io.book3go.MobileNetwork.desktop';
const AIR_ON = 'book3go-modem-airplane-on.service';
const AIR_OFF = 'book3go-modem-airplane-off.service';
const RFKILL_BUS = 'org.gnome.SettingsDaemon.Rfkill';
const RFKILL_PATH = '/org/gnome/SettingsDaemon/Rfkill';
const NM_BUS = 'org.freedesktop.NetworkManager';
const NM_PATH = '/org/freedesktop/NetworkManager';
const WINDOW_US = 3 * GLib.USEC_PER_SEC;

function cmdlineHasModem() {
    try {
        const [ok, bytes] = GLib.file_get_contents('/proc/cmdline');
        return ok && new TextDecoder().decode(bytes).split(/\s+/).includes('book3go.modem=on');
    } catch (e) {
        return false;
    }
}

const ModemToggle = GObject.registerClass(
class ModemToggle extends QuickSettings.QuickMenuToggle {
    _init() {
        super._init({title: '5G 모뎀', iconName: 'network-cellular-symbolic', toggleMode: false});
        this._bus = Gio.DBus.system;
        this._busy = false;
        this._sub = 0;
        this._jobSub = 0;
        this._busyTimer = 0;
        this._jobs = new Set();
        this._removed = new Set();  // JobRemoved can arrive before StartUnit returns
        this.connect('clicked', () => this._onClicked());
        this.menu.setHeader('network-cellular-symbolic', '5G 모뎀', '');
        this._stModem = new PopupMenu.PopupMenuItem('', {reactive: false});
        this._stMM = new PopupMenu.PopupMenuItem('', {reactive: false});
        this._stNet = new PopupMenu.PopupMenuItem('', {reactive: false});
        [this._stModem, this._stMM, this._stNet].forEach(i => this.menu.addMenuItem(i));
        this.menu.addMenuItem(new PopupMenu.PopupSeparatorMenuItem());
        this.menu.addAction('설정', () => this._openSettings());
        this.menu.connect('open-state-changed', (m, open) => {
            if (open)
                this._refreshMenu();
        });
        this._refreshMenu();
        this._call(MGR, MGR_IF, 'Subscribe', null, null).catch(() => {});
        this._jobSub = this._bus.signal_subscribe(BUS, MGR_IF, 'JobRemoved', MGR, null,
            Gio.DBusSignalFlags.NONE, (c, s, p, i, n, params) => this._onJobRemoved(params));
        this._call(MGR, MGR_IF, 'LoadUnit', new GLib.Variant('(s)', [MODEM]), '(o)').then(r => {
            this._path = r.deepUnpack()[0];
            this._sub = this._bus.signal_subscribe(BUS, 'org.freedesktop.DBus.Properties',
                'PropertiesChanged', this._path, null, Gio.DBusSignalFlags.NONE, () => this._refresh());
            this._refresh();
        }).catch(e => console.warn(`book3go-modem: LoadUnit: ${e.message}`));
    }

    _call(path, iface, method, params, type) {
        return new Promise((resolve, reject) => {
            this._bus.call(BUS, path, iface, method, params,
                type ? new GLib.VariantType(type) : null,
                Gio.DBusCallFlags.ALLOW_INTERACTIVE_AUTHORIZATION, -1, null, (c, res) => {
                    try { resolve(c.call_finish(res)); } catch (e) { reject(e); }
                });
        });
    }

    _refresh() {
        if (!this._path)
            return;
        this._call(this._path, 'org.freedesktop.DBus.Properties', 'Get',
            new GLib.Variant('(ss)', [UNIT_IF, 'ActiveState']), '(v)').then(r => {
            const st = r.deepUnpack()[0].deepUnpack();
            this._state = st;
            this.checked = st === 'active' || st === 'activating';
            this.subtitle = st === 'active' ? '켜짐' : st === 'activating' ? '켜는 중' :
                st === 'deactivating' ? '끄는 중' : st === 'failed' ? '실패' : '꺼짐';
            this._stModem.label.text = `모뎀: ${this.subtitle}`;
            if (this._busy && this._jobs.size === 0 && st !== 'activating' && st !== 'deactivating')
                this._setBusy(false);
            else if (!this._busy)
                this.reactive = st !== 'activating' && st !== 'deactivating';
        }).catch(e => console.warn(`book3go-modem: ActiveState: ${e.message}`));
    }

    // v2 (2026-10-24): while a start/stop job is queued or running, and while systemd
    // still reports activating/deactivating (the unit's 3 s ExecStartPre wait), the
    // toggle is not reactive, so a second click cannot send StopUnit and cancel the job.
    _refreshMenu() {
        const net = GLib.file_test('/sys/class/net/rmnet_ipa0', GLib.FileTest.EXISTS);
        this._stNet.label.text = `데이터 장치: ${net ? '있음' : '없음 (IPA 대기)'}`;
        this.menu.setHeader('network-cellular-symbolic', '5G 모뎀',
            net ? '' : '모바일 데이터는 아직 쓸 수 없음');
        this._call(MGR, MGR_IF, 'LoadUnit', new GLib.Variant('(s)', ['ModemManager.service']), '(o)')
            .then(r => this._call(r.deepUnpack()[0], 'org.freedesktop.DBus.Properties', 'Get',
                new GLib.Variant('(ss)', [UNIT_IF, 'ActiveState']), '(v)'))
            .then(r => {
                const on = r.deepUnpack()[0].deepUnpack() === 'active';
                this._stMM.label.text = `ModemManager: ${on ? '켜짐' : '꺼짐'}`;
            })
            .catch(() => {
                this._stMM.label.text = 'ModemManager: 알 수 없음';
            });
    }

    _openSettings() {
        Main.panel.closeQuickSettings();
        const app = Shell.AppSystem.get_default().lookup_app(SETTINGS_APP);
        if (!app) {
            Main.notify('5G 모뎀', `${SETTINGS_APP} 없음`);
            return;
        }
        app.activate();
    }

    _setBusy(b) {
        this._busy = b;
        this.reactive = !b;
        if (this._busyTimer) {
            GLib.source_remove(this._busyTimer);
            this._busyTimer = 0;
        }
        if (b) {
            // fallback longer than TimeoutStartSec=180: never stay stuck
            this._busyTimer = GLib.timeout_add_seconds(GLib.PRIORITY_DEFAULT, 240, () => {
                this._busyTimer = 0;
                this._jobs.clear();
                this._setBusy(false);
                this._refresh();
                return GLib.SOURCE_REMOVE;
            });
        } else {
            this._jobs.clear();
        }
    }

    _track(job) {
        if (!this._removed.has(job))
            this._jobs.add(job);
    }

    _onJobRemoved(params) {
        const [, job] = params.deepUnpack();
        this._removed.add(job);
        if (this._jobs.delete(job) && this._jobs.size === 0)
            this._refresh();
    }

    async _onClicked() {
        if (this._busy || this._state === 'activating' || this._state === 'deactivating')
            return;
        this._removed.clear();
        this._setBusy(true);
        const on = !this.checked;
        this.subtitle = on ? '켜는 중' : '끄는 중';
        try {
            if (on) {
                this._track((await this._call(MGR, MGR_IF, 'StartUnit', new GLib.Variant('(ss)', [MODEM, 'replace']), '(o)')).deepUnpack()[0]);
                this._track((await this._call(MGR, MGR_IF, 'StartUnit', new GLib.Variant('(ss)', [GUARD, 'replace']), '(o)')).deepUnpack()[0]);
            } else {
                this._track((await this._call(MGR, MGR_IF, 'StopUnit', new GLib.Variant('(ss)', [MODEM, 'replace']), '(o)')).deepUnpack()[0]);
            }
        } catch (e) {
            console.warn(`book3go-modem: ${on ? 'start' : 'stop'}: ${e.message}`);
            Main.notify('5G 모뎀', `${on ? '켜기' : '끄기'} 실패: ${e.message}`);
            this._setBusy(false);
        }
        this._refresh();
    }

    destroy() {
        if (this._sub)
            this._bus.signal_unsubscribe(this._sub);
        if (this._jobSub)
            this._bus.signal_unsubscribe(this._jobSub);
        if (this._busyTimer)
            GLib.source_remove(this._busyTimer);
        this._sub = this._jobSub = this._busyTimer = 0;
        super.destroy();
    }
});

class AirplaneWatcher {
    constructor() {
        this._sys = Gio.DBus.system;
        this._air = null;       // last AirplaneMode seen
        this._bt = null;
        this._wifi = null;      // NM WirelessEnabled
        this._btOffAt = 0;
        this._wifiOffAt = 0;
        this._clickAt = 0;
        this._subs = [];
        this._timer = 0;
        this._sess = null;
        const addr = GLib.getenv('BOOK3GO_RFKILL_BUS');
        try {
            this._sess = addr
                ? Gio.DBusConnection.new_for_address_sync(addr,
                    Gio.DBusConnectionFlags.AUTHENTICATION_CLIENT |
                    Gio.DBusConnectionFlags.MESSAGE_BUS_CONNECTION, null, null)
                : Gio.DBus.session;
        } catch (e) {
            console.warn(`book3go-modem: rfkill bus ${addr}: ${e.message}`);
            return;
        }
        this._subs.push([this._sess, this._sess.signal_subscribe(RFKILL_BUS,
            'org.freedesktop.DBus.Properties', 'PropertiesChanged', RFKILL_PATH, null,
            Gio.DBusSignalFlags.NONE, (c, s, p, i, n, params) => this._onRfkill(params.deepUnpack()[1]))]);
        this._subs.push([this._sys, this._sys.signal_subscribe(NM_BUS,
            'org.freedesktop.DBus.Properties', 'PropertiesChanged', NM_PATH, null,
            Gio.DBusSignalFlags.NONE, (c, s, p, i, n, params) => this._onNm(params.deepUnpack()[1]))]);
        this._hookToggle();
        this._get(this._sys, NM_BUS, NM_PATH, NM_BUS, 'WirelessEnabled')
            .then(v => {
                if (this._wifi === null)
                    this._wifi = v;
            }).catch(() => {});
        this._get(this._sess, RFKILL_BUS, RFKILL_PATH, RFKILL_BUS, 'BluetoothAirplaneMode')
            .then(v => {
                if (this._bt === null)
                    this._bt = v;
            }).catch(() => {});
        // initial state; restore a pending modem-airplane if airplane mode is already off
        this._get(this._sess, RFKILL_BUS, RFKILL_PATH, RFKILL_BUS, 'AirplaneMode').then(v => {
            if (this._air === null)
                this._air = v;
            console.log(`book3go-modem: airplane watcher started, AirplaneMode=${v}`);
            if (!v)
                this._start(AIR_OFF, 'startup, airplane mode off');
        }).catch(e => console.warn(`book3go-modem: AirplaneMode: ${e.message}`));
    }

    _get(bus, name, path, iface, prop) {
        return new Promise((resolve, reject) => {
            bus.call(name, path, 'org.freedesktop.DBus.Properties', 'Get',
                new GLib.Variant('(ss)', [iface, prop]), new GLib.VariantType('(v)'),
                Gio.DBusCallFlags.NONE, 5000, null, (c, res) => {
                    try {
                        resolve(c.call_finish(res).deepUnpack()[0].deepUnpack());
                    } catch (e) {
                        reject(e);
                    }
                });
        });
    }

    // The shell's own airplane toggle (panel.js: quickSettings._rfkill.quickSettingsItems[0]).
    _hookToggle() {
        try {
            const t = Main.panel.statusArea.quickSettings?._rfkill?.quickSettingsItems?.[0];
            if (t) {
                this._toggle = t;
                this._toggleId = t.connect('clicked', () => (this._clickAt = GLib.get_monotonic_time()));
            }
        } catch (e) {
            console.warn(`book3go-modem: airplane toggle hook: ${e.message}`);
        }
    }

    _onNm(changed) {
        if (!('WirelessEnabled' in changed))
            return;
        const v = changed.WirelessEnabled.deepUnpack();
        if (v === false && this._wifi !== false)
            this._wifiOffAt = GLib.get_monotonic_time();
        this._wifi = v;
    }

    _onRfkill(changed) {
        const now = GLib.get_monotonic_time();
        if ('BluetoothAirplaneMode' in changed) {
            const v = changed.BluetoothAirplaneMode.deepUnpack();
            if (v === true && this._bt !== true)
                this._btOffAt = now;
            this._bt = v;
        }
        if (!('AirplaneMode' in changed))
            return;
        const air = changed.AirplaneMode.deepUnpack();
        if (air === this._air)
            return;
        this._air = air;
        if (!air) {
            this._start(AIR_OFF, 'airplane mode off');
            return;
        }
        if (this._clickAt && now - this._clickAt < WINDOW_US) {
            this._start(AIR_ON, 'airplane toggle clicked');
            return;
        }
        // NetworkManager reports WirelessEnabled a moment after gsd: decide 1.5 s later
        if (this._timer)
            GLib.source_remove(this._timer);
        this._timer = GLib.timeout_add(GLib.PRIORITY_DEFAULT, 1500, () => {
            this._timer = 0;
            const t = GLib.get_monotonic_time();
            const lim = WINDOW_US + 1500000;
            const btRecent = this._btOffAt > 0 && t - this._btOffAt < lim;
            const wifiRecent = this._wifiOffAt > 0 && t - this._wifiOffAt < lim;
            if (!this._air)
                return GLib.SOURCE_REMOVE;
            if (btRecent && wifiRecent && Math.abs(this._btOffAt - this._wifiOffAt) < WINDOW_US) {
                this._start(AIR_ON, 'Wi-Fi and Bluetooth blocked together');
            } else {
                console.log('book3go-modem: AirplaneMode=true from separate Wi-Fi/Bluetooth switches ' +
                    `(bluetooth ${btRecent ? 'just now' : 'earlier'}, wifi ${wifiRecent ? 'just now' : 'earlier'}); ` +
                    'modem left as is');
            }
            return GLib.SOURCE_REMOVE;
        });
    }

    _start(unit, why) {
        console.log(`book3go-modem: ${why}: StartUnit ${unit}`);
        this._sys.call(BUS, MGR, MGR_IF, 'StartUnit', new GLib.Variant('(ss)', [unit, 'replace']),
            new GLib.VariantType('(o)'), Gio.DBusCallFlags.ALLOW_INTERACTIVE_AUTHORIZATION, -1, null,
            (c, res) => {
                try {
                    c.call_finish(res);
                } catch (e) {
                    console.warn(`book3go-modem: StartUnit ${unit}: ${e.message}`);
                }
            });
    }

    destroy() {
        if (this._timer)
            GLib.source_remove(this._timer);
        this._timer = 0;
        this._subs.forEach(([bus, id]) => bus.signal_unsubscribe(id));
        this._subs = [];
        if (this._toggle && this._toggleId)
            this._toggle.disconnect(this._toggleId);
        this._toggle = null;
        if (this._sess && this._sess !== Gio.DBus.session)
            this._sess.close(null, null);
        this._sess = null;
    }
}

const ModemIndicator = GObject.registerClass(
class ModemIndicator extends QuickSettings.SystemIndicator {
    _init() {
        super._init();
        this.quickSettingsItems.push(new ModemToggle());
    }

    destroy() {
        this.quickSettingsItems.forEach(i => i.destroy());
        super.destroy();
    }
});

export default class Book3goModemExtension extends Extension {
    enable() {
        if (!cmdlineHasModem())
            return;
        this._indicator = new ModemIndicator();
        Main.panel.statusArea.quickSettings.addExternalIndicator(this._indicator);
        this._airplane = new AirplaneWatcher();
    }

    disable() {
        this._airplane?.destroy();
        this._airplane = null;
        this._indicator?.destroy();
        this._indicator = null;
    }
}
