// SPDX-License-Identifier: GPL-2.0-only
/*
 * book3go-a96t396: ABOV A96T396 capacitive grip / SAR proximity sensors of the
 * Samsung Galaxy Book3 Go 5G (SC7280), exposed as IIO proximity devices.
 *
 * Hardware (DSDT \_SB.SAR1..3, HID SAMM0210; notes/samsung-ec-drivers.md §3):
 *   SAR1  IC10 = QUP 0xa84000 (DT &i2c9, /dev/i2c-9)  addr 0x20  IRQ TLMM gpio34
 *   SAR2  I2C3 = QUP 0x98c000 (DT &i2c3, /dev/i2c-2)  addr 0x20  IRQ TLMM gpio7
 *   SAR3  I2C3 = QUP 0x98c000 (DT &i2c3, /dev/i2c-2)  addr 0x21  IRQ TLMM gpio68
 *   all 400 kHz, GpioInt level / active-low / wake. No _PS0/_PR0: always powered.
 *
 * Register use is taken from the Windows driver A96T396_GRIP.dll (static
 * disassembly, notes/samsung-ec-linux-plan.md §4):
 *   reads  0x06, 0x07 (1 byte; model / FW version?), 0xF0, 0xAC (5 bytes)
 *   write  0x09 = 0x20 (enable) / 0x10 (disable) -- the ONLY write Windows does
 * Cross-reference: Samsung's GPL-2.0 Android driver drivers/sensors/a96t3x6.c
 * ("Linux driver for A96T3X6 chip as grip sensor", Copyright (C) 2017 Samsung
 * Electronics Co.Ltd, Author: YunJae Hwang <yjz.hwang@samsung.com>), as found in
 * LineageOS/android_kernel_samsung_sm8250. That firmware uses a different map
 * (status 0x07 with ch1 state in bits 5:4 / ch2 in bits 1:0, value 2 = grip,
 * 1 = release; enable at 0x24 with CMD_ON 0x20 / CMD_OFF 0x10). The ON/OFF
 * values agree with the Windows driver, the register does not, so the Windows
 * map is the default and every register here is a module parameter. No code
 * was copied from the Android driver; only register meanings were consulted.
 *
 * SAFE BY DEFAULT: the driver only reads. It writes the enable register only
 * when enable_write=1. It never touches thresholds, calibration or firmware.
 * A level IRQ that the status read does not clear is caught by a storm guard
 * (the IRQ is disabled, polling via in_proximity_raw still works).
 *
 * Without a DT node, autocreate=1 instantiates the three clients itself (like
 * book3go-ec2) and takes the IRQs from the TLMM gpiochip.
 */
#include <linux/delay.h>
#include <linux/gpio/consumer.h>
#include <linux/gpio/driver.h>
#include <linux/i2c.h>
#include <linux/iio/events.h>
#include <linux/iio/iio.h>
#include <linux/iio/sysfs.h>
#include <linux/interrupt.h>
#include <linux/irq.h>
#include <linux/jiffies.h>
#include <linux/module.h>
#include <linux/mutex.h>
#include <linux/of.h>

#define DRV_NAME	"book3go-a96t396"
#define TLMM_GPIOCHIP	"f100000.pinctrl"
#define BLOCK_MAX	8
#define STORM_MAX	50	/* IRQs per second before the IRQ is disabled */

static unsigned int reg_state = 0xac;
module_param(reg_state, uint, 0444);
MODULE_PARM_DESC(reg_state, "state/data block register (default 0xac, Windows)");
static unsigned int state_len = 5;
module_param(state_len, uint, 0444);
MODULE_PARM_DESC(state_len, "bytes read from reg_state (1..8, default 5)");
static unsigned int state_mask = 0xff;
module_param(state_mask, uint, 0444);
MODULE_PARM_DESC(state_mask, "mask on byte 0 of the block; in_proximity_raw = byte0 & mask");
static unsigned int reg_enable = 0x09;
module_param(reg_enable, uint, 0444);
MODULE_PARM_DESC(reg_enable, "enable register (default 0x09, Windows; Android firmware uses 0x24)");
static bool enable_write;
module_param(enable_write, bool, 0444);
MODULE_PARM_DESC(enable_write, "write 0x20 to reg_enable at probe and 0x10 at remove (default 0 = read only)");
static bool autocreate;
module_param(autocreate, bool, 0444);
MODULE_PARM_DESC(autocreate, "create SAR1..3 i2c clients without a DT node (default 0)");

/* where the sensors are, for IRQ fallback and autocreate */
static const struct {
	const char *adap_of;
	u16 addr;
	unsigned int gpio;
	const char *label;
} sar_map[] = {
	{ "/soc@0/geniqup@ac0000/i2c@a84000", 0x20, 34, "sar1" },
	{ "/soc@0/geniqup@9c0000/i2c@98c000", 0x20,  7, "sar2" },
	{ "/soc@0/geniqup@9c0000/i2c@98c000", 0x21, 68, "sar3" },
};

struct a96 {
	struct i2c_client *client;
	struct mutex lock;
	u8 block[BLOCK_MAX];
	u8 id06, id07, regf0;
	unsigned long storm_start;
	unsigned int storm_cnt;
	unsigned int irq_count;
	bool irq_dead;
	int irq;
};

/* Plain write-address then read, as both the Windows and Android drivers do. */
static int a96_read(struct a96 *a, u8 reg, u8 *buf, int len)
{
	struct i2c_msg m[2] = {
		{ .addr = a->client->addr, .flags = 0, .len = 1, .buf = &reg },
		{ .addr = a->client->addr, .flags = I2C_M_RD, .len = len, .buf = buf },
	};
	int ret;

	ret = i2c_transfer(a->client->adapter, &m[0], 1);
	if (ret == 1)
		ret = i2c_transfer(a->client->adapter, &m[1], 1);
	return ret == 1 ? 0 : (ret < 0 ? ret : -EIO);
}

static int a96_write(struct a96 *a, u8 reg, u8 val)
{
	u8 b[2] = { reg, val };
	int ret = i2c_master_send(a->client, b, 2);

	return ret == 2 ? 0 : (ret < 0 ? ret : -EIO);
}

static int a96_update(struct a96 *a)
{
	int ret;

	mutex_lock(&a->lock);
	ret = a96_read(a, reg_state, a->block, state_len);
	mutex_unlock(&a->lock);
	return ret;
}

static const struct iio_event_spec a96_event = {
	.type = IIO_EV_TYPE_THRESH,
	.dir = IIO_EV_DIR_EITHER,
	.mask_separate = BIT(IIO_EV_INFO_ENABLE),
};

static const struct iio_chan_spec a96_channels[] = {
	{
		.type = IIO_PROXIMITY,
		.info_mask_separate = BIT(IIO_CHAN_INFO_RAW),
		.event_spec = &a96_event,
		.num_event_specs = 1,
	},
};

static int a96_read_raw(struct iio_dev *indio, struct iio_chan_spec const *ch,
			int *val, int *val2, long mask)
{
	struct a96 *a = iio_priv(indio);
	int ret;

	if (mask != IIO_CHAN_INFO_RAW)
		return -EINVAL;
	ret = a96_update(a);
	if (ret)
		return ret;
	*val = a->block[0] & state_mask;
	return IIO_VAL_INT;
}

static int a96_read_event_config(struct iio_dev *indio, const struct iio_chan_spec *ch,
				 enum iio_event_type type, enum iio_event_direction dir)
{
	struct a96 *a = iio_priv(indio);

	return a->irq > 0 && !a->irq_dead;
}

static int a96_write_event_config(struct iio_dev *indio, const struct iio_chan_spec *ch,
				  enum iio_event_type type, enum iio_event_direction dir,
				  bool state)
{
	return 0;	/* events always on while the IRQ is alive */
}

static ssize_t block_show(struct device *dev, struct device_attribute *attr, char *buf)
{
	struct a96 *a = iio_priv(dev_to_iio_dev(dev));
	int ret = a96_update(a);

	if (ret)
		return ret;
	return sysfs_emit(buf, "%*phN\n", state_len, a->block);
}
static IIO_DEVICE_ATTR_RO(block, 0);

static ssize_t ids_show(struct device *dev, struct device_attribute *attr, char *buf)
{
	struct a96 *a = iio_priv(dev_to_iio_dev(dev));

	return sysfs_emit(buf, "r06=%02x r07=%02x rf0=%02x\n", a->id06, a->id07, a->regf0);
}
static IIO_DEVICE_ATTR_RO(ids, 0);

static ssize_t irq_count_show(struct device *dev, struct device_attribute *attr, char *buf)
{
	struct a96 *a = iio_priv(dev_to_iio_dev(dev));

	return sysfs_emit(buf, "%u%s\n", a->irq_count, a->irq_dead ? " (disabled: storm)" :
			  a->irq > 0 ? "" : " (no irq)");
}
static IIO_DEVICE_ATTR_RO(irq_count, 0);

static struct attribute *a96_attrs[] = {
	&iio_dev_attr_block.dev_attr.attr,
	&iio_dev_attr_ids.dev_attr.attr,
	&iio_dev_attr_irq_count.dev_attr.attr,
	NULL
};
static const struct attribute_group a96_group = { .attrs = a96_attrs };

static const struct iio_info a96_info = {
	.read_raw = a96_read_raw,
	.read_event_config = a96_read_event_config,
	.write_event_config = a96_write_event_config,
	.attrs = &a96_group,
};

static irqreturn_t a96_irq(int irq, void *p)
{
	struct iio_dev *indio = p;
	struct a96 *a = iio_priv(indio);
	unsigned long now = jiffies;

	a->irq_count++;
	if (time_after(now, a->storm_start + HZ)) {
		a->storm_start = now;
		a->storm_cnt = 0;
	}
	if (++a->storm_cnt > STORM_MAX) {
		dev_warn(&a->client->dev, "IRQ storm (level stays low after reading 0x%02x), IRQ disabled\n",
			 reg_state);
		a->irq_dead = true;
		disable_irq_nosync(irq);
		return IRQ_HANDLED;
	}
	if (a96_update(a))
		return IRQ_HANDLED;
	dev_dbg(&a->client->dev, "irq block %*phN\n", state_len, a->block);
	iio_push_event(indio, IIO_UNMOD_EVENT_CODE(IIO_PROXIMITY, 0, IIO_EV_TYPE_THRESH,
						   IIO_EV_DIR_EITHER),
		       iio_get_time_ns(indio));
	return IRQ_HANDLED;
}

/* client->irq is 0 when created without DT (autocreate / new_device). */
static int a96_fallback_irq(struct i2c_client *c)
{
	struct device_node *np;
	struct gpio_device *gdev;
	struct gpio_desc *desc;
	int i, irq = 0;

	for (i = 0; i < ARRAY_SIZE(sar_map); i++) {
		if (sar_map[i].addr != c->addr)
			continue;
		np = of_find_node_by_path(sar_map[i].adap_of);
		if (np && c->adapter->dev.of_node == np) {
			of_node_put(np);
			break;
		}
		of_node_put(np);
	}
	if (i == ARRAY_SIZE(sar_map))
		return 0;
	gdev = gpio_device_find_by_label(TLMM_GPIOCHIP);
	if (!gdev)
		return -EPROBE_DEFER;
	desc = gpio_device_get_desc(gdev, sar_map[i].gpio);
	if (!IS_ERR(desc))
		irq = gpiod_to_irq(desc);
	gpio_device_put(gdev);
	if (irq > 0)
		irq_set_irq_type(irq, IRQ_TYPE_LEVEL_LOW);
	return irq;
}

static void a96_disable(void *p)
{
	struct a96 *a = p;

	a96_write(a, reg_enable, 0x10);
}

static int a96_probe(struct i2c_client *c)
{
	struct device *dev = &c->dev;
	struct iio_dev *indio;
	struct a96 *a;
	int ret, irq;

	if (state_len < 1 || state_len > BLOCK_MAX)
		return dev_err_probe(dev, -EINVAL, "state_len %u\n", state_len);
	indio = devm_iio_device_alloc(dev, sizeof(*a));
	if (!indio)
		return -ENOMEM;
	a = iio_priv(indio);
	a->client = c;
	mutex_init(&a->lock);
	i2c_set_clientdata(c, indio);

	ret = a96_read(a, 0x06, &a->id06, 1);
	if (ret)
		return dev_err_probe(dev, ret, "no answer at 0x%02x\n", c->addr);
	a96_read(a, 0x07, &a->id07, 1);
	a96_read(a, 0xf0, &a->regf0, 1);
	a96_update(a);
	dev_info(dev, "A96T396 r06=%02x r07=%02x rf0=%02x block %*phN\n",
		 a->id06, a->id07, a->regf0, state_len, a->block);

	if (enable_write) {
		ret = a96_write(a, reg_enable, 0x20);
		if (ret)
			return dev_err_probe(dev, ret, "enable write\n");
		ret = devm_add_action_or_reset(dev, a96_disable, a);
		if (ret)
			return ret;
	}

	indio->name = "a96t396";
	indio->info = &a96_info;
	indio->channels = a96_channels;
	indio->num_channels = ARRAY_SIZE(a96_channels);
	indio->modes = INDIO_DIRECT_MODE;

	irq = c->irq > 0 ? c->irq : a96_fallback_irq(c);
	if (irq == -EPROBE_DEFER)
		return irq;
	if (irq > 0) {
		ret = devm_request_threaded_irq(dev, irq, NULL, a96_irq,
						IRQF_ONESHOT | (c->irq > 0 ? 0 : IRQF_TRIGGER_LOW),
						dev_name(dev), indio);
		if (ret)
			dev_warn(dev, "irq %d: %d, polling only\n", irq, ret);
		else
			a->irq = irq;
	} else {
		dev_warn(dev, "no IRQ, polling only\n");
	}
	return devm_iio_device_register(dev, indio);
}

static const struct of_device_id a96_of[] = {
	{ .compatible = "abov,a96t396" },
	{ }
};
MODULE_DEVICE_TABLE(of, a96_of);

static const struct i2c_device_id a96_id[] = {
	{ "a96t396" },
	{ }
};
MODULE_DEVICE_TABLE(i2c, a96_id);

static struct i2c_driver a96_driver = {
	.driver = {
		.name = DRV_NAME,
		.of_match_table = a96_of,
	},
	.probe = a96_probe,
	.id_table = a96_id,
};

static struct i2c_client *auto_clients[ARRAY_SIZE(sar_map)];

static void a96_autocreate(void)
{
	struct i2c_board_info info = { .type = "a96t396" };
	struct i2c_adapter *adap;
	struct device_node *np;
	int i;

	for (i = 0; i < ARRAY_SIZE(sar_map); i++) {
		np = of_find_node_by_path(sar_map[i].adap_of);
		adap = np ? of_find_i2c_adapter_by_node(np) : NULL;
		of_node_put(np);
		if (!adap) {
			pr_warn(DRV_NAME ": %s: adapter %s missing\n", sar_map[i].label, sar_map[i].adap_of);
			continue;
		}
		info.addr = sar_map[i].addr;
		auto_clients[i] = i2c_new_client_device(adap, &info);
		i2c_put_adapter(adap);
		if (IS_ERR(auto_clients[i])) {
			pr_warn(DRV_NAME ": %s: %ld\n", sar_map[i].label, PTR_ERR(auto_clients[i]));
			auto_clients[i] = NULL;
		}
	}
}

static int __init a96_init(void)
{
	int ret = i2c_add_driver(&a96_driver);

	if (!ret && autocreate)
		a96_autocreate();
	return ret;
}

static void __exit a96_exit(void)
{
	int i;

	for (i = 0; i < ARRAY_SIZE(auto_clients); i++)
		i2c_unregister_device(auto_clients[i]);
	i2c_del_driver(&a96_driver);
}

module_init(a96_init);
module_exit(a96_exit);

MODULE_DESCRIPTION("ABOV A96T396 grip/SAR proximity sensor (Galaxy Book3 Go), IIO");
MODULE_AUTHOR("book3go-port");
MODULE_LICENSE("GPL");
MODULE_VERSION("0.1");
