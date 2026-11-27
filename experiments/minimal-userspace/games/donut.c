/* Small, self-contained ASCII torus animation for the serial terminal. */
#include <math.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

#ifdef VGA_CONSOLE
#define W 72
#define H 18
#else
#define W 108
#define H 32
#endif
#define TAU 6.2831853f

static const int row_color[24] = {
    196, 202, 208, 214, 220, 226, 46, 40, 34,
    39, 33, 27, 21, 57, 93, 129, 165, 201,
    199, 163, 127, 91, 55, 19
};

int main(void)
{
    static const char shade[] = ".,-~:;=!*#$@";
    float A = 0.0f, B = 0.0f;
    char screen[W * H];
    float zbuf[W * H];
    int frame, x, y;
    /* Buffer each complete frame into one write instead of issuing a syscall
       for every character. This is a large part of the serial frame-rate gain. */
    setvbuf(stdout, NULL, _IOFBF, 4096);
    puts("\033[2J\033[?25l");
    for (frame = 0; frame < 144; ++frame) {
        float ca = cosf(A), sa = sinf(A), cb = cosf(B), sb = sinf(B);
        memset(screen, ' ', sizeof(screen));
        memset(zbuf, 0, sizeof(zbuf));
        for (float j = 0; j < TAU; j += 0.07f) {
            float cj = cosf(j), sj = sinf(j), h = cj + 2.0f;
            for (float i = 0; i < TAU; i += 0.02f) {
                float ci = cosf(i), si = sinf(i);
                float d = 1.0f / (ci * h * sa + sj * ca + 5.0f);
                int px = (int)(W / 2 + 40.5f * d * (ci * h * ca - sj * sa) * cb
                               - 40.5f * d * si * sb * h);
                int py = (int)(H / 2 + 22.0f * d * (ci * h * ca - sj * sa) * sb
                               + 22.0f * d * si * cb * h);
                float light = (sj * sa - ci * cj * ca) * cb - ci * cj * sa - sj * ca - si * cj * sb;
                int idx = px + W * py;
                if (px >= 0 && px < W && py >= 0 && py < H && d > zbuf[idx] && light > 0.0f) {
                    int level = (int)(light * 11.0f);
                    if (level > 11) level = 11;
                    zbuf[idx] = d;
                    screen[idx] = shade[level];
                }
            }
        }
        printf("\033[H%35s\033[1;36mTINY SERIAL DEMO  /  SPINNING ASCII DONUT\033[0m\n", "");
        for (y = 0; y < H; ++y) {
            int last = W - 1;
            while (last >= 0 && screen[last + W * y] == ' ') --last;
            printf("\033[%d;3H", y + 2);
            if (last < 0) {
                printf("\033[K");
                continue;
            }
            printf("\033[38;5;%dm", row_color[y]);
            for (x = 0; x <= last; ++x) {
                char ch = screen[x + W * y];
                if (ch != ' ') putchar(ch);
                else putchar(' ');
            }
            printf("\033[K");
        }
        printf("\033[0m\033[%d;21H\033[2m144 frames / 1.68 rotations  |  static i386 ELF  |  RAM only\033[K", H + 2);
        fflush(stdout);
        A += 0.0733333f;
        B += 0.05f;
        usleep(80000);
    }
    puts("\033[?25h\033[0m\nDONUT COMPLETE\n");
    return 0;
}
