#include <unistd.h>

int main(void)
{
    static const char message[] =
        "[ramapp] Hello from a separately compiled i386 Linux ELF.\n"
        "[ramapp] The kernel loaded and ran this program from the RAM filesystem.\n";

    return write(STDOUT_FILENO, message, sizeof(message) - 1) < 0;
}
