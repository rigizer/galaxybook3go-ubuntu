// SPDX-License-Identifier: GPL-2.0-only
/*
 * book3go-ec2: Samsung Galaxy Book3 Go "EC2" hotkey/OSD micro (ACPI SAM060B
 * \_SB.ECTC) at i2c14 (QUP a98000) address 0x62, interrupt TLMM gpio43
 * (level-low, DSDT:18206-18218).
 *
 * READ-ONLY. Like Windows EC2.sys (VA 0x140002c80..0x140002d08) every IRQ does
 * one plain 12-byte read; the frame is [type=1, len, code, state, ...] and only
 * type 1 is handled. The driver never writes to the micro (EC2.sys writes only
 * [06 hi lo] battery trip and [0C id val] log level; neither is needed).
 *
 * No DT node yet: the module creates the i2c client itself on the adapter
 * whose OF node is /soc@0/geniqup@ac0000/i2c@a98000, and takes the IRQ from
 * gpio 43 of the f100000.pinctrl gpiochip.
 *
 * Key codes come from static analysis of EC2.sys (notes/samsung-ec-drivers.md
 * §4) and are UNVERIFIED by real presses; they go through sparse-keymap, so
 * hwdb/udev can remap (scancode = EC2 code byte). Every frame is also sent as
 * MSC_SCAN and logged, and the last frame is in sysfs last_frame.
 */
#include <linux/delay.h>
#include <linux/gpio/consumer.h>
#include <linux/gpio/driver.h>
#include <linux/i2c.h>
#include <linux/input.h>
#include <linux/input/sparse-keymap.h>
#include <linux/interrupt.h>
#include <linux/jiffies.h>
#include <linux/module.h>
#include <linux/of.h>

#define EC2_FRAME	12
#define EC2_ADDR	0x62
#define EC2_ADAPTER_OF	"/soc@0/geniqup@ac0000/i2c@a98000"
#define EC2_GPIOCHIP	"f100000.pinctrl"
#define STORM_MAX	50	/* IRQs per second before we give up */

static unsigned int gpio = 43;
module_param(gpio, uint, 0444);
MODULE_PARM_DESC(gpio, "TLMM line of the EC2 interrupt (default 43)");

static bool create_client = true;
module_param(create_client, bool, 0444);
MODULE_PARM_DESC(create_client, "create the i2c client at load (no DT node yet)");

/* EC2.sys dispatcher codes (unverified mapping) */
static const struct key_entry ec2_keymap[] = {
	{ KE_KEY, 0x01, { KEY_PROG1 } },	/* "FS01" Samsung Settings (Fn+F1) */
	{ KE_KEY, 0x05, { KEY_PROG2 } },	/* toggle state, unknown */
	{ KE_KEY, 0x09, { KEY_PROG3 } },	/* "toggleFS09" (screen off?) */
	{ KE_KEY, 0x0b, { KEY_PROG4 } },	/* NTCA(0x40) */
	{ KE_IGNORE, 0x20, { KEY_RESERVED } },	/* FnLock state: HID path handles it */
	{ KE_IGNORE, 0x21, { KEY_RESERVED } },	/* CapsLock state: keyboard handles it */
	{ KE_KEY, 0x22, { KEY_VENDOR } },	/* NTCA(0x74) */
	{ KE_END, 0 }
};

struct ec2 {
	struct i2c_client *client;
	struct input_dev *input;
	int irq;
	u8 last[EC2_FRAME];
	int last_ret;
	unsigned long nirq, nread_err;
	unsigned long storm_start;
	unsigned int storm_count;
	bool stormed;
};

static struct i2c_client *ec2_client;

static int ec2_read(struct ec2 *e)
{
	int ret = i2c_master_recv(e->client, e->last, EC2_FRAME);

	e->last_ret = ret;
	if (ret != EC2_FRAME) {
		e->nread_err++;
		return ret < 0 ? ret : -EIO;
	}
	return 0;
}

static irqreturn_t ec2_irq(int irq, void *data)
{
	struct ec2 *e = data;
	u8 type, code, state;

	e->nirq++;
	if (time_after(jiffies, e->storm_start + HZ)) {
		e->storm_start = jiffies;
		e->storm_count = 0;
	}
	if (++e->storm_count > STORM_MAX) {
		dev_err(&e->client->dev, "IRQ storm (> %d/s): disabling the interrupt\n", STORM_MAX);
		e->stormed = true;
		disable_irq_nosync(irq);
		return IRQ_HANDLED;
	}

	if (ec2_read(e)) {
		dev_warn_ratelimited(&e->client->dev, "frame read failed: %d\n", e->last_ret);
		return IRQ_HANDLED;
	}
	type = e->last[0];
	code = e->last[2];
	state = e->last[3];
	dev_info(&e->client->dev, "frame %*ph\n", EC2_FRAME, e->last);
	if (type != 1)
		return IRQ_HANDLED;
	input_event(e->input, EV_MSC, MSC_SCAN, code);
	if (!sparse_keymap_report_event(e->input, code, 1, true))
		dev_info(&e->client->dev, "unknown code %#x state %#x\n", code, state);
	return IRQ_HANDLED;
}

static ssize_t last_frame_show(struct device *dev, struct device_attribute *a, char *buf)
{
	struct ec2 *e = dev_get_drvdata(dev);

	return sysfs_emit(buf, "%*ph ret=%d irqs=%lu read_errors=%lu storm=%d\n", EC2_FRAME,
			  e->last, e->last_ret, e->nirq, e->nread_err, e->stormed);
}
static DEVICE_ATTR_RO(last_frame);

static struct attribute *ec2_attrs[] = { &dev_attr_last_frame.attr, NULL };
ATTRIBUTE_GROUPS(ec2);

static int ec2_get_irq(struct device *dev)
{
	struct gpio_device *gdev;
	struct gpio_desc *desc;
	int irq;

	gdev = gpio_device_find_by_label(EC2_GPIOCHIP);
	if (!gdev)
		return dev_err_probe(dev, -EPROBE_DEFER, "gpiochip %s not found\n", EC2_GPIOCHIP);
	desc = gpio_device_get_desc(gdev, gpio);
	if (IS_ERR(desc)) {
		gpio_device_put(gdev);
		return dev_err_probe(dev, PTR_ERR(desc), "gpio %u\n", gpio);
	}
	irq = gpiod_to_irq(desc);
	gpio_device_put(gdev);
	return irq;
}

static int ec2_probe(struct i2c_client *client)
{
	struct device *dev = &client->dev;
	struct ec2 *e;
	int ret;

	e = devm_kzalloc(dev, sizeof(*e), GFP_KERNEL);
	if (!e)
		return -ENOMEM;
	e->client = client;
	i2c_set_clientdata(client, e);

	/* one read: checks the micro answers; the frame is stale, not reported */
	ret = ec2_read(e);
	if (ret)
		return dev_err_probe(dev, ret, "12-byte read at probe failed\n");
	dev_info(dev, "EC2 present, probe frame %*ph (not reported)\n", EC2_FRAME, e->last);

	e->input = devm_input_allocate_device(dev);
	if (!e->input)
		return -ENOMEM;
	e->input->name = "Samsung Book3 Go EC2 hotkeys";
	e->input->phys = "i2c-ec2/input0";
	e->input->id.bustype = BUS_I2C;
	e->input->id.vendor = 0x144d;	/* Samsung */
	e->input->id.product = 0x060b;
	ret = sparse_keymap_setup(e->input, ec2_keymap, NULL);
	if (ret)
		return ret;
	input_set_capability(e->input, EV_MSC, MSC_SCAN);
	ret = input_register_device(e->input);
	if (ret)
		return ret;

	e->irq = client->irq > 0 ? client->irq : ec2_get_irq(dev);
	if (e->irq < 0)
		return dev_err_probe(dev, e->irq, "no IRQ\n");
	e->storm_start = jiffies;
	ret = devm_request_threaded_irq(dev, e->irq, NULL, ec2_irq,
					IRQF_TRIGGER_LOW | IRQF_ONESHOT, "book3go-ec2", e);
	if (ret)
		return dev_err_probe(dev, ret, "request IRQ %d\n", e->irq);
	dev_info(dev, "IRQ %d (gpio %u, level-low), read-only\n", e->irq, gpio);
	return 0;
}

static const struct i2c_device_id ec2_id[] = {
	{ "book3go-ec2" },
	{ }
};
MODULE_DEVICE_TABLE(i2c, ec2_id);

static const struct of_device_id ec2_of[] = {
	{ .compatible = "samsung,book3go-ec2" },
	{ }
};
MODULE_DEVICE_TABLE(of, ec2_of);

static struct i2c_driver ec2_driver = {
	.driver = {
		.name = "book3go-ec2",
		.of_match_table = ec2_of,
		.dev_groups = ec2_groups,
	},
	.probe = ec2_probe,
	.id_table = ec2_id,
};

static int __init ec2_init(void)
{
	struct i2c_board_info info = { I2C_BOARD_INFO("book3go-ec2", EC2_ADDR) };
	struct i2c_adapter *adap;
	struct device_node *np;
	int ret;

	ret = i2c_add_driver(&ec2_driver);
	if (ret || !create_client)
		return ret;
	np = of_find_node_by_path(EC2_ADAPTER_OF);
	if (!np)
		goto none;
	if (of_get_child_by_name(np, "ec2") || of_get_compatible_child(np, "samsung,book3go-ec2")) {
		of_node_put(np);	/* a DT node exists: let it create the client */
		return 0;
	}
	adap = of_find_i2c_adapter_by_node(np);
	of_node_put(np);
	if (!adap)
		goto none;
	ec2_client = i2c_new_client_device(adap, &info);
	i2c_put_adapter(adap);
	if (IS_ERR(ec2_client)) {
		pr_err("book3go-ec2: client: %ld\n", PTR_ERR(ec2_client));
		ec2_client = NULL;
	}
	return 0;
none:
	pr_err("book3go-ec2: adapter %s not found\n", EC2_ADAPTER_OF);
	return 0;
}

static void __exit ec2_exit(void)
{
	i2c_unregister_device(ec2_client);
	i2c_del_driver(&ec2_driver);
}

module_init(ec2_init);
module_exit(ec2_exit);
MODULE_DESCRIPTION("Samsung Galaxy Book3 Go EC2 hotkey micro (read-only)");
MODULE_LICENSE("GPL");
MODULE_VERSION("0.1");
