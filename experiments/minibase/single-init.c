#include <nolibc.h>
#include <linux/utsname.h>
#include "nolibc-halt.h"

/* Link one replacement task into PID 1 by defining this symbol in a C file. */
#ifdef SINGLE_EXTERNAL_PAYLOAD
int single_payload(void);
#else
static int single_payload(void)
{
	struct new_utsname identity;
	if (my_syscall1(__NR_uname, &identity) < 0)
		return 1;
	printf("%s %s %s\n", identity.sysname, identity.release, identity.machine);
	return 0;
}
#endif

int main(void)
{
	int result = single_payload();
	puts(result == 0 ? "single-init: done" : "single-init: payload failed");
	halt_guest();
}
