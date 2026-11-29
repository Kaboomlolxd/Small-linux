#include <main.h>
#include <sys/file.h>
#include <util.h>

ERRTAG("cat");

static int copy_to_stdout(int fd, const char *path)
{
	char buffer[512];
	for (;;) {
		long n = sys_read(fd, buffer, sizeof(buffer));
		if (n == -EINTR)
			continue;
		if (n < 0) {
			warn("read", path, n);
			return 1;
		}
		if (n == 0)
			return 0;
		long result = writeall(STDOUT, buffer, n);
		if (result < 0) {
			warn("write", NULL, result);
			return 1;
		}
	}
}

int main(int argc, char **argv)
{
	if (argc == 1)
		return copy_to_stdout(STDIN, NULL);

	int status = 0;
	for (int i = 1; i < argc; i++) {
		int fd = sys_open(argv[i], O_RDONLY);
		if (fd < 0) {
			warn(NULL, argv[i], fd);
			status = 1;
			continue;
		}
		status |= copy_to_stdout(fd, argv[i]);
		sys_close(fd);
	}
	return status;
}
