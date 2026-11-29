#include <format.h>
#include <main.h>
#include <string.h>
#include <sys/file.h>
#include <sys/proc.h>
#include <util.h>

ERRTAG("cat");

typedef long ssize_t;
typedef int pid_t;

#define read sys_read
#define write sys_write
#define open(path, flags, mode) syscall3(NR_open, (long)(path), (flags), (mode))
#define open_read(path) open(path, O_RDONLY, 0)
#define close sys_close
#define dup2(from, to) syscall2(NR_dup2, (from), (to))
#define pipe(fds) syscall1(NR_pipe, (long)(fds))
#define waitpid sys_waitpid
/* Reuse the original tiny kernel's fork entry instead of adding clone. */
#define fork() syscall0(NR_fork)

static char **envp;

static void execv(const char *path, char **argv)
{
	sys_execve(path, argv, envp);
}

static int write_text(int fd, const char *text)
{
	return writeall(fd, text, strlen(text)) < 0;
}

static int write_count(unsigned long count)
{
	char buf[16];
	char *end = fmtulong(buf, buf + sizeof(buf) - 1, count);
	*end++ = '\n';
	return writeall(1, buf, end - buf) < 0;
}

static void command_path(char *path, unsigned size, const char *name)
{
	memcpy(path, "/bin/", 5);
	unsigned i = 5;
	while (i < size - 1 && *name)
		path[i++] = *name++;
	path[i] = '\0';
}
