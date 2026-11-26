#include <unistd.h>

int main(void)
{
    static const char message[] = "[serial-upload] received static ELF executed successfully\n";
    (void)write(STDOUT_FILENO, message, sizeof(message) - 1);
    return 0;
}
