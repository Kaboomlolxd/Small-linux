#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <termios.h>
#include <unistd.h>

#ifdef VGA_CONSOLE
enum { WIDTH = 60, HEIGHT = 15, MAX_SNAKE = 200, TERMINAL_WIDTH = 80 };
#else
enum { WIDTH = 72, HEIGHT = 32, MAX_SNAKE = 200, TERMINAL_WIDTH = 112 };
#endif
struct point { int x, y; };

static struct point snake[MAX_SNAKE];
static int length = 4;
static int dx = 1, dy = 0, score;
static int crashed;
static struct point crash;
static unsigned fruit_index;
static struct point fruit = { 12, 6 };

static void draw(void)
{
    char screen[24576];
    size_t used = 0;
    int indent = (TERMINAL_WIDTH - WIDTH) / 2;
    used += (size_t)snprintf(screen + used, sizeof(screen) - used,
        "\033[H%*s\033[1;36mMINI LINUX SNAKE\033[0m   \033[1;32mSCORE %02d\033[0m\r\n"
        "%*sUse W A S D to move, Q to quit.\r\n",
        indent, "", score, indent, "");
    for (int y = 0; y < HEIGHT; ++y) {
        for (int i = 0; i < indent; ++i) screen[used++] = ' ';
        for (int x = 0; x < WIDTH; ++x) {
            char cell = ' ';
            const char *color = "";
            if (crashed && x == crash.x && y == crash.y) {
                cell = 'X'; color = "\033[1;31m";
            } else if (x == 0 || x == WIDTH - 1 || y == 0 || y == HEIGHT - 1) {
                cell = '#'; color = "\033[90m";
            } else if (x == fruit.x && y == fruit.y) {
                cell = '*'; color = "\033[1;31m";
            } else {
                for (int i = 0; i < length; ++i) {
                    if (snake[i].x == x && snake[i].y == y) {
                        cell = i == 0 ? '@' : 'o';
                        color = "\033[1;32m";
                        break;
                    }
                }
            }
            int n = snprintf(screen + used, sizeof(screen) - used,
                             "%s%c\033[0m", color, cell);
            if (n > 0) used += (size_t)n;
        }
        screen[used++] = '\r'; screen[used++] = '\n';
    }
    (void)write(STDOUT_FILENO, screen, used);
}

static int occupies(int x, int y, int ignore_tail)
{
    int limit = length - (ignore_tail ? 1 : 0);
    for (int i = 0; i < limit; ++i)
        if (snake[i].x == x && snake[i].y == y) return 1;
    return 0;
}

static void next_fruit(void)
{
    static const struct point opening[] = { {18, 6}, {24, 6}, {24, 10} };
    if (fruit_index < sizeof(opening) / sizeof(opening[0]))
        fruit = opening[fruit_index++];
    else {
        do {
            fruit.x = 2 + (int)((fruit_index * 7u + 3u) % (WIDTH - 4));
            fruit.y = 2 + (int)((fruit_index * 5u + 1u) % (HEIGHT - 4));
            ++fruit_index;
        } while (occupies(fruit.x, fruit.y, 0));
    }
}

int main(void)
{
    struct termios saved, raw;
    if (tcgetattr(STDIN_FILENO, &saved) < 0) {
        (void)write(STDERR_FILENO, "snake: requires a POSIX terminal\n", 33);
        return 1;
    }
    raw = saved;
    raw.c_lflag &= (tcflag_t)~(ICANON | ECHO);
    raw.c_cc[VMIN] = 1;
    raw.c_cc[VTIME] = 0;
    if (tcsetattr(STDIN_FILENO, TCSANOW, &raw) < 0) return 1;

    for (int i = 0; i < length; ++i) {
        snake[i].x = 6 - i;
        snake[i].y = 6;
    }
    (void)write(STDOUT_FILENO, "\033[2J\033[?25l", 10);
    draw();
    static const char ready[] = "\033[1;33mSNAKE_READY\033[0m\r\n";
    (void)write(STDOUT_FILENO, ready, sizeof(ready) - 1);

    int status = 0;
    for (;;) {
        char key;
        ssize_t n = read(STDIN_FILENO, &key, 1);
        if (n < 0 && errno == EINTR) continue;
        if (n != 1 || key == 'q' || key == 'Q') break;
        if ((key == 'w' || key == 'W') && dy != 1) { dx = 0; dy = -1; }
        if ((key == 's' || key == 'S') && dy != -1) { dx = 0; dy = 1; }
        if ((key == 'a' || key == 'A') && dx != 1) { dx = -1; dy = 0; }
        if ((key == 'd' || key == 'D') && dx != -1) { dx = 1; dy = 0; }

        int x = snake[0].x + dx, y = snake[0].y + dy;
        int eating = x == fruit.x && y == fruit.y;
        if (x <= 0 || x >= WIDTH - 1 || y <= 0 || y >= HEIGHT - 1 ||
            occupies(x, y, !eating)) {
            status = 1;
            crash.x = x; crash.y = y; crashed = 1;
            draw();
            break;
        }
        if (eating && length < MAX_SNAKE) { ++length; ++score; }
        for (int i = length - 1; i > 0; --i) snake[i] = snake[i - 1];
        snake[0].x = x; snake[0].y = y;
        if (eating) next_fruit();
        draw();
    }

    if (status != 0) {
        static const char game_over[] = "\033[1;31mGAME OVER\033[0m  /  press Q to leave the game\r\n";
        (void)write(STDOUT_FILENO, game_over, sizeof(game_over) - 1);
        for (;;) {
            char key;
            ssize_t n = read(STDIN_FILENO, &key, 1);
            if (n < 0 && errno == EINTR) continue;
            if (n != 1 || key == 'q' || key == 'Q') break;
        }
    }
    (void)tcsetattr(STDIN_FILENO, TCSANOW, &saved);
    static const char restore[] = "\033[?25h\033[0m\r\n";
    (void)write(STDOUT_FILENO, restore, sizeof(restore) - 1);
    if (status == 0)
        (void)dprintf(STDOUT_FILENO, "SNAKE DONE score=%d\r\n", score);
    else
        (void)dprintf(STDOUT_FILENO, "SNAKE GAME OVER score=%d\r\n", score);
    return status;
}
