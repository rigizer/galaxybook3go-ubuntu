// SPDX-License-Identifier: GPL-2.0
/*
 * HID driver for the Samsung Galaxy Book3 Go internal keyboard
 * (I2C HID 0018:0CF2:9028).
 *
 * Report 5 (vendor usage page 0xFF7F) carries hotkeys that hid-input drops:
 *   0xBF  Fn+F9    -> KEY_DISPLAYTOGGLE (+ optional panel backlight toggle)
 *   0xBC  Fn Lock on  -> KEY_FN_ESC, fn_lock=1
 *   0xBD  Fn Lock off -> KEY_FN_ESC, fn_lock=0
 * The keyboard never sends a release, so press+release is synthesized.
 * The firmware swaps the F-row itself; nothing is sent to the keyboard.
 * Everything else is handled exactly like hid-generic.
 */
#include <linux/backlight.h>
#include <linux/hid.h>
#include <linux/input.h>
#include <linux/module.h>
#include <linux/workqueue.h>

static bool bl_toggle = true;
module_param(bl_toggle, bool, 0644);
MODULE_PARM_DESC(bl_toggle, "Fn+F9 toggles the panel backlight bl_power (default: on)");

struct b3g_kbd {
	struct hid_device *hdev;
	struct input_dev *input;
	struct work_struct bl_work;
	bool fn_lock;
};

static void b3g_bl_work(struct work_struct *work)
{
	struct backlight_device *bd = backlight_device_get_by_type(BACKLIGHT_RAW);

	if (!bd)
		bd = backlight_device_get_by_type(BACKLIGHT_PLATFORM);
	if (!bd)
		return;

	mutex_lock(&bd->ops_lock);
	if (bd->ops) {
		bd->props.power = bd->props.power == BACKLIGHT_POWER_ON ?
				  BACKLIGHT_POWER_OFF : BACKLIGHT_POWER_ON;
		backlight_update_status(bd);
	}
	mutex_unlock(&bd->ops_lock);
}

static void b3g_tap(struct input_dev *in, unsigned int key)
{
	input_report_key(in, key, 1);
	input_sync(in);
	input_report_key(in, key, 0);
	input_sync(in);
}

static int b3g_raw_event(struct hid_device *hdev, struct hid_report *report,
			 u8 *data, int size)
{
	struct b3g_kbd *p = hid_get_drvdata(hdev);
	int i;

	if (!p || size < 2 || data[0] != 0x05)
		return 0;

	for (i = 1; i < size; i++) {
		switch (data[i]) {
		case 0xbf:
			b3g_tap(p->input, KEY_DISPLAYTOGGLE);
			if (bl_toggle)
				schedule_work(&p->bl_work);
			break;
		case 0xbc:
		case 0xbd:
			p->fn_lock = data[i] == 0xbc;
			b3g_tap(p->input, KEY_FN_ESC);
			sysfs_notify(&hdev->dev.kobj, NULL, "fn_lock");
			break;
		}
	}
	return 0;
}

static ssize_t fn_lock_show(struct device *dev, struct device_attribute *attr,
			    char *buf)
{
	struct b3g_kbd *p = hid_get_drvdata(to_hid_device(dev));

	return sysfs_emit(buf, "%d\n", p->fn_lock);
}
static DEVICE_ATTR_RO(fn_lock);

static int b3g_probe(struct hid_device *hdev, const struct hid_device_id *id)
{
	struct b3g_kbd *p;
	int ret;

	p = devm_kzalloc(&hdev->dev, sizeof(*p), GFP_KERNEL);
	if (!p)
		return -ENOMEM;
	p->hdev = hdev;
	INIT_WORK(&p->bl_work, b3g_bl_work);

	p->input = devm_input_allocate_device(&hdev->dev);
	if (!p->input)
		return -ENOMEM;
	p->input->name = "Galaxy Book3 Go Hotkeys";
	p->input->phys = hdev->phys;
	p->input->id.bustype = hdev->bus;
	p->input->id.vendor = hdev->vendor;
	p->input->id.product = hdev->product;
	p->input->id.version = hdev->version;
	input_set_capability(p->input, EV_KEY, KEY_DISPLAYTOGGLE);
	input_set_capability(p->input, EV_KEY, KEY_FN_ESC);
	ret = input_register_device(p->input);
	if (ret)
		return ret;

	hid_set_drvdata(hdev, p);

	/* same as hid-generic: one input device per application collection */
	hdev->quirks |= HID_QUIRK_INPUT_PER_APP;

	ret = hid_parse(hdev);
	if (ret)
		return ret;
	ret = hid_hw_start(hdev, HID_CONNECT_DEFAULT);
	if (ret)
		return ret;

	ret = device_create_file(&hdev->dev, &dev_attr_fn_lock);
	if (ret)
		hid_warn(hdev, "cannot create fn_lock attribute: %d\n", ret);
	return 0;
}

static void b3g_remove(struct hid_device *hdev)
{
	struct b3g_kbd *p = hid_get_drvdata(hdev);

	device_remove_file(&hdev->dev, &dev_attr_fn_lock);
	hid_hw_stop(hdev);
	cancel_work_sync(&p->bl_work);
}

static const struct hid_device_id b3g_devices[] = {
	{ HID_DEVICE(BUS_I2C, HID_GROUP_ANY, 0x0cf2, 0x9028) },
	{ }
};
MODULE_DEVICE_TABLE(hid, b3g_devices);

static struct hid_driver b3g_driver = {
	.name = "hid-book3go-kbd",
	.id_table = b3g_devices,
	.probe = b3g_probe,
	.remove = b3g_remove,
	.raw_event = b3g_raw_event,
};
module_hid_driver(b3g_driver);

MODULE_DESCRIPTION("Galaxy Book3 Go keyboard hotkeys (Fn+F9, Fn Lock)");
MODULE_LICENSE("GPL");
