#ifdef TINYBOX_MINIBASE
#include "tinybox-minibase.h"
#elif defined(TINYBOX_NOLIBC)
#include <nolibc.h>
#include "../minibase/nolibc-halt.h"
#define open_read(path) open(path, O_RDONLY)
#define execv(path, argv) execve(path, argv, environ)
#else
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/types.h>
#include <sys/wait.h>
#include <unistd.h>
#define open_read(path) open(path, O_RDONLY)
#endif

static const char *base(char *s)
{
#ifdef TINYBOX_MINIBASE
	return basename(s);
#else
	const char *p = strrchr(s, '/');
	return p ? p + 1 : s;
#endif
}

static int applet(const char *name, int argc, char **argv)
{
	if (!strcmp(name, "cat")) {
		char buf[512];
		if (argc == 1) {
			ssize_t n;
			while ((n = read(0, buf, sizeof(buf))) > 0)
				if (write(1, buf, n) != n) return 1;
			return n < 0;
		}
		for (int i = 1; i < argc; i++) {
			int fd = open_read(argv[i]);
			if (fd < 0) {
#ifdef TINYBOX_MINIBASE
				warn(NULL, argv[i], fd);
#else
				dprintf(2, "cat: %s: %s\n", argv[i], strerror(errno));
#endif
				return 1;
			}
			ssize_t n;
			while ((n = read(fd, buf, sizeof(buf))) > 0)
				if (write(1, buf, n) != n) return 1;
			close(fd);
			if (n < 0) return 1;
		}
		return 0;
	}
	if (!strcmp(name, "wc")) {
		int bytes = argc == 2 && !strcmp(argv[1], "-c");
		if (!bytes) {
#ifdef TINYBOX_MINIBASE
			write_text(2, "wc: only -c is supported\n");
#else
			dprintf(2, "wc: only -c is supported\n");
#endif
			return 1;
		}
		char buf[512];
		unsigned long count = 0;
		ssize_t n;
		while ((n = read(0, buf, sizeof(buf))) > 0) count += n;
		if (n < 0) return 1;
#ifdef TINYBOX_MINIBASE
		return write_count(count);
#else
		return dprintf(1, "%lu\n", count) < 0;
#endif
	}
	if (!strcmp(name, "echo")) {
#ifdef TINYBOX_MINIBASE
		for (int i = 1; argv[i]; i++) {
			if ((i > 1 && write_text(1, " ")) || write_text(1, argv[i]))
				return 1;
		}
		return write_text(1, "\n");
#else
		for (int i = 1; argv[i]; i++)
			dprintf(1, "%s%s", i > 1 ? " " : "", argv[i]);
		return dprintf(1, "\n") < 0;
#endif
	}
	return -1;
}

static char *next(char **p)
{
	while (**p == ' ' || **p == '\t') ++*p;
	if (!**p) return NULL;
	if (**p == '>' || **p == '|') {
		static char op[2]; op[0] = *(*p)++; op[1] = 0; return op;
	}
	char *start = *p;
	while (**p && **p != ' ' && **p != '\t' && **p != '>' && **p != '|') ++*p;
	if (**p) *(*p)++ = 0;
	return start;
}

static int run_stage(char **argv, char *output, int input, int output_fd,
		     int unused_pipe_fd)
{
	pid_t pid = fork();
	if (pid < 0) return 1;
	if (!pid) {
		if (input >= 0) { dup2(input, 0); close(input); }
		if (output_fd >= 0) { dup2(output_fd, 1); close(output_fd); }
		if (unused_pipe_fd >= 0) close(unused_pipe_fd);
		if (output) {
			int fd = open(output, O_WRONLY | O_CREAT | O_TRUNC, 0666);
			if (fd < 0) _exit(1);
			dup2(fd, 1); close(fd);
		}
		if (!strcmp(argv[0], "echo")) _exit(applet("echo", 0, argv));
		char path[64];
#ifdef TINYBOX_MINIBASE
		command_path(path, sizeof(path), argv[0]);
#else
		snprintf(path, sizeof(path), "/bin/%s", argv[0]);
#endif
		execv(path, argv);
		_exit(127);
	}
	return pid;
}

static int shell(void)
{
	char line[512];
	for (;;) {
		write(1, "# ", 2);
		ssize_t n = read(0, line, sizeof(line) - 1);
		if (n <= 0) return 0;
		if (line[n - 1] == '\n') --n;
		line[n] = 0;
		char *p = line, *args[2][32], *out[2] = {0};
		char **av[2] = {args[0], args[1]}; int ac[2] = {0}, stage = 0, piped = 0;
		char *tok;
		while ((tok = next(&p))) {
			if (!strcmp(tok, ">")) { out[stage] = next(&p); if (!out[stage]) break; }
			else if (!strcmp(tok, "|")) { piped = 1; stage = 1; }
			else if (ac[stage] < 30) av[stage][ac[stage]++] = tok;
		}
		av[0][ac[0]] = av[1][ac[1]] = NULL;
		if (!ac[0]) continue;
		if (!strcmp(av[0][0], "exit")) return 0;
		int fds[2] = {-1, -1};
		if (piped && pipe(fds)) {
#ifdef TINYBOX_MINIBASE
			write_text(2, "pipe failed\n");
#else
			dprintf(2, "pipe failed\n");
#endif
			continue;
		}
		pid_t a = run_stage(av[0], out[0], -1, piped ? fds[1] : -1,
				    piped ? fds[0] : -1);
		pid_t b = 0;
		if (piped && ac[1]) b = run_stage(av[1], out[1], fds[0], -1, fds[1]);
		if (piped) { close(fds[0]); close(fds[1]); }
		if (a > 0) waitpid(a, NULL, 0);
		if (b > 0) waitpid(b, NULL, 0);
	}
}

int main(int argc, char **argv)
{
#ifdef TINYBOX_MINIBASE
	envp = argv + argc + 1;
#endif
	const char *name = base(argv[0]);
#ifdef TINYBOX_NOLIBC
	if (!strcmp(name, "init")) {
		shell();
		halt_guest();
	}
#endif
	if (!strcmp(name, "sh")) return shell();
	int r = applet(name, argc, argv);
	return r < 0 ? 127 : r;
}
