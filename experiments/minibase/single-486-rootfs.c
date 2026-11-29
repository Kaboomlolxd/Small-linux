// SPDX-License-Identifier: GPL-2.0-only
#include <linux/file.h>
#include <linux/fs.h>
#include <linux/init.h>
#include <linux/panic.h>
#include <linux/task_work.h>
#include <linux/umh.h>

static const unsigned char init_elf[] __initconst = {
#include "tiny-single-init-elf.h"
};

/* Install the one built-in executable before the normal ELF load of PID 1. */
static int __init populate_single_init(void)
{
	struct file *file;
	loff_t pos = 0;
	ssize_t written;

	usermodehelper_enable();
	file = filp_open("/init", O_WRONLY | O_CREAT | O_EXCL, 0755);
	if (IS_ERR(file))
		panic("Cannot create built-in /init: %ld", PTR_ERR(file));

	written = kernel_write(file, init_elf, sizeof(init_elf), &pos);
	/* Complete PID 1's deferred close before it execs the file. */
	fput(file);
	task_work_run();
	if (written != sizeof(init_elf))
		panic("Cannot install built-in /init: %zd", written);
	return 0;
}
rootfs_initcall(populate_single_init);
