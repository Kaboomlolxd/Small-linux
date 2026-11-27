/* A small ANSI Matrix-rain animation designed for an 80-column serial terminal. */
#include <stdio.h>
#include <unistd.h>

#ifdef VGA_CONSOLE
#define W 72
#define H 17
#define INDENT 4
#else
#define W 96
#define H 29
#define INDENT 8
#endif
#define FRAMES 48
static unsigned int seed = 0x486123u;
static unsigned int rnd(void) { seed ^= seed<<13; seed ^= seed>>17; seed ^= seed<<5; return seed; }

int main(void)
{
    int x,y,f;
    int head[W], speed[W], length[W];
    static const char glyphs[] = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ@#$%&";
    setvbuf(stdout, NULL, _IOFBF, 4096);
    for (x=0;x<W;x++) { head[x]=(int)(rnd()%H); speed[x]=1+(int)(rnd()%3); length[x]=3+(int)(rnd()%8); }
    puts("\033[2J\033[?25l\033[32m");
    for (f=0;f<FRAMES;f++) {
        printf("\033[H%*s\033[1mTINY DESKTOP  /  MATRIX RAIN\033[0m\033[32m\n", INDENT, "");
        for (y=0;y<H;y++) {
            printf("%*s", INDENT, "");
            for (x=0;x<W;x++) {
                int dist=(head[x]-y+H)%H;
                if (dist==0) putchar(glyphs[rnd()%(sizeof(glyphs)-1)]);
                else if (dist<length[x]) putchar(glyphs[rnd()%(sizeof(glyphs)-1)]);
                else putchar(' ');
            }
            putchar('\n');
        }
        printf("%30s\033[2mStatic i386 ELF  |  XMODEM in, RAM only\033[0m", "");
        for (x=0;x<W;x++) if (f%speed[x]==0) head[x]=(head[x]+1)%H;
        fflush(stdout);
        usleep(200000);
    }
    puts("\033[?25h\033[0m\nMATRIX RAIN COMPLETE\n");
    return 0;
}
