#include <linux/reboot.h>

static __attribute__((noreturn)) void halt_guest(void)
{
	my_syscall4(__NR_reboot, LINUX_REBOOT_MAGIC1, LINUX_REBOOT_MAGIC2,
		    LINUX_REBOOT_CMD_HALT, 0);
	for (;;)
		my_syscall0(__NR_pause);
}
