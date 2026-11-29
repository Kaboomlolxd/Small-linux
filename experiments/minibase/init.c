#include <bits/ioctl/tty.h>
#include <sys/creds.h>
#include <sys/file.h>
#include <sys/ioctl.h>
#include <sys/mount.h>
#include <sys/proc.h>
#include <sys/reboot.h>

#include <main.h>
#include <string.h>
#include <util.h>

ERRTAG("init");

static void start_shell(void)
{
	char *argv[] = { "cmd", NULL };
	char *envp[] = { "HOME=/", "PATH=/bin", "TERM=vt100", NULL };
	int ret = sys_setsid();
	if (ret < 0)
		fail("setsid", NULL, ret);

	int fd = sys_open("/dev/ttyS0", O_RDWR);
	if (fd < 0)
		fail("open", "/dev/ttyS0", fd);
	ret = sys_ioctli(fd, TIOCSCTTY, 0);
	if (ret < 0)
		fail("TIOCSCTTY", "/dev/ttyS0", ret);

	for (int std = STDIN; std <= STDERR; std++) {
		ret = sys_dup2(fd, std);
		if (ret < 0)
			fail("dup2", "/dev/ttyS0", ret);
	}
	if (fd > STDERR)
		sys_close(fd);

	ret = sys_execve("/bin/cmd", argv, envp);
	fail("exec", "/bin/cmd", ret);
}

#ifdef MINIBASE_CORE
static char *core_env[] = { "HOME=/", "PATH=/bin", "TERM=vt100", NULL };

static noreturn void exec_core(const char *path, char **args)
{
	int ret = sys_execve(path, args, core_env);
	fail("exec", path, ret);
}

static void mount_core(const char *path, const char *type)
{
	int ret = sys_mount(type, path, type, MS_NOSUID | MS_NODEV | MS_NOEXEC, NULL);
	if (ret < 0)
		fail("mount", path, ret);
}

int main(int argc, char **argv)
{
	const char *name = basename(argv[0]);
	if (!strcmp(name, "shell"))
		start_shell();
	if (!strcmp(name, "startup")) {
		char *args[] = { "svcctl", "start", "wifi", NULL };
		exec_core("/bin/svcctl", args);
	}
	if (!strcmp(name, "shutdown") || !strcmp(name, "failure")) {
		int command = argc > 1 && !strcmp(argv[1], "reboot") ? RB_AUTOBOOT : RB_HALT_SYSTEM;
		fail("reboot", NULL, sys_reboot(command));
	}

	mount_core("/proc", "proc");
	mount_core("/sys", "sysfs");
	char *args[] = { "svchub", NULL };
	exec_core("/bin/svchub", args);
}
#else
int main(int argc, char **argv)
{
	(void)argc;
	(void)argv;

	int ret;
#ifndef MINIBASE_NO_PROC
	ret = sys_mount("proc", "/proc", "proc", MS_NOSUID | MS_NODEV | MS_NOEXEC, NULL);
	if (ret < 0)
		fail("mount", "/proc", ret);
#endif

	int shell = sys_fork();
	if (shell < 0)
		fail("fork", NULL, shell);
	if (!shell)
		start_shell();

	/* Reap adopted children while the interactive shell runs. */
	for (;;) {
		ret = sys_waitpid(-1, NULL, 0);
		if (ret == shell)
			break;
		if (ret < 0 && ret != -EINTR)
			fail("waitpid", NULL, ret);
	}

	ret = sys_reboot(RB_AUTOBOOT);
	fail("reboot", NULL, ret);
}
#endif
