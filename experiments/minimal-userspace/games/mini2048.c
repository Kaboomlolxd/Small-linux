/* A tiny serial-friendly 2048. Direction keys are followed by Enter. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#ifdef VGA_CONSOLE
enum { TERMINAL_WIDTH = 80, CELL_WIDTH = 8, CELL_HEIGHT = 3 };
#else
enum { TERMINAL_WIDTH = 112, CELL_WIDTH = 12, CELL_HEIGHT = 5 };
#endif
enum { BOARD_WIDTH = 4 * (CELL_WIDTH + 1) + 1 };

static unsigned int grid[4][4];
static unsigned int rng = 0x4862048u;
static unsigned long score;

static void border(int indent)
{
	printf("%*s+", indent, "");
	for (int c = 0; c < 4; ++c) printf("%.*s+", CELL_WIDTH, "------------");
	putchar('\n');
}

static void blank_row(int indent)
{
	printf("%*s", indent, "");
	for (int c = 0; c < 4; ++c) printf("|%*s", CELL_WIDTH, "");
	puts("|");
}

static unsigned int random_u32(void)
{
    rng ^= rng << 13; rng ^= rng >> 17; rng ^= rng << 5;
    return rng;
}

static void add_tile(void)
{
    int empty[16], n = 0, i;
    for (i = 0; i < 16; ++i)
        if (!grid[i / 4][i % 4]) empty[n++] = i;
    if (n) {
        i = empty[random_u32() % (unsigned)n];
        grid[i / 4][i % 4] = random_u32() % 10 ? 2 : 4;
    }
}

static void draw(int demo)
{
    int r, c, indent = (TERMINAL_WIDTH - BOARD_WIDTH) / 2;
    printf("\033[H%*s\033[1;36m%s\033[0m  score %lu\n", indent, "",
           demo ? "TINY2048 DEMO" : "TINY2048", score);
    border(indent);
    for (r = 0; r < 4; ++r) {
        for (int row = 0; row < CELL_HEIGHT; ++row) {
            printf("%*s|", indent, "");
            for (c = 0; c < 4; ++c) {
                if (row == CELL_HEIGHT / 2 && grid[r][c]) printf("\033[1;33m%*u\033[0m|", CELL_WIDTH, grid[r][c]);
                else printf("%*s|", CELL_WIDTH, "");
            }
            puts("");
        }
        border(indent);
    }
    printf("%*s%s\n", indent, "",
           demo ? "\033[32mAutoplaying a tiny puzzle...\033[0m" : "Move: W A S D + Enter   Q quits");
    fflush(stdout);
}

static void draw_blank_board(void)
{
    int r, indent = (TERMINAL_WIDTH - BOARD_WIDTH) / 2;
    printf("\033[H%*s\033[1;36mTINY2048 DEMO\033[0m  score %lu\n", indent, "", score);
    for (r = 0; r < 4; ++r) {
        for (int row = 0; row < CELL_HEIGHT; ++row) blank_row(indent);
        border(indent);
    }
    printf("\033[20;1H%*s\033[32mSliding tiles...\033[0m", indent, "");
}

static int digits(unsigned int value)
{
    int n = 1;
    while (value >= 10) { value /= 10; ++n; }
    return n;
}

static void animate_tiles(char d, unsigned int before[4][4])
{
    int target_r[4][4], target_c[4][4];
    int line, step, frames = 4, frame;
    unsigned int slot_value[4];
    int merged[4], indent = (TERMINAL_WIDTH - BOARD_WIDTH) / 2;
    for (line = 0; line < 4; ++line) {
        int count = 0;
        memset(merged, 0, sizeof(merged));
        for (step = 0; step < 4; ++step) {
            int sr, sc, slot;
            unsigned int value;
            if (d == 'a') { sr = line; sc = step; }
            else if (d == 'd') { sr = line; sc = 3 - step; }
            else if (d == 'w') { sr = step; sc = line; }
            else { sr = 3 - step; sc = line; }
            value = before[sr][sc];
            if (!value) continue;
            if (count && slot_value[count - 1] == value && !merged[count - 1]) {
                slot = count - 1;
                merged[slot] = 1;
            } else {
                slot = count++;
                slot_value[slot] = value;
            }
            if (d == 'a') { target_r[sr][sc] = line; target_c[sr][sc] = slot; }
            else if (d == 'd') { target_r[sr][sc] = line; target_c[sr][sc] = 3 - slot; }
            else if (d == 'w') { target_r[sr][sc] = slot; target_c[sr][sc] = line; }
            else { target_r[sr][sc] = 3 - slot; target_c[sr][sc] = line; }
        }
    }
    for (frame = 0; frame < frames; ++frame) {
        int r, c;
        draw_blank_board();
        printf("\033[20;1H\033[2K\033[1;36mSLIDE %c\033[0m", d - 'a' + 'A');
        for (r = 0; r < 4; ++r) for (c = 0; c < 4; ++c) {
            unsigned int value = before[r][c];
            int dr, dc, y, x;
            if (!value) continue;
            dr = target_r[r][c]; dc = target_c[r][c];
            y = 3 + r * (CELL_HEIGHT + 1) + ((dr - r) * (CELL_HEIGHT + 1) * frame) / (frames - 1);
            x = indent + 2 + c * (CELL_WIDTH + 1) + CELL_WIDTH - digits(value)
                + ((dc - c) * (CELL_WIDTH + 1) * frame) / (frames - 1);
            printf("\033[%d;%dH\033[30;43m%u\033[0m", y, x, value);
        }
        fflush(stdout);
        usleep(65000);
    }
}

static int merge_line(unsigned int v[4])
{
    unsigned int a[4] = {0,0,0,0};
    int i, n = 0, changed = 0;
    for (i = 0; i < 4; ++i) if (v[i]) a[n++] = v[i];
    for (i = 0; i < 3; ++i) {
        if (a[i] && a[i] == a[i+1]) {
            a[i] *= 2; score += a[i]; a[i+1] = 0;
            if (i + 2 < 4) a[i+1] = a[i+2];
            if (i + 3 < 4) a[i+2] = a[i+3];
            a[3] = 0;
        }
    }
    for (i = 0; i < 4; ++i) { if (v[i] != a[i]) changed = 1; v[i] = a[i]; }
    return changed;
}

static int move(char d)
{
    int i, j, changed = 0;
    unsigned int line[4];
    for (i = 0; i < 4; ++i) {
        for (j = 0; j < 4; ++j) {
            if (d == 'a') line[j] = grid[i][j];
            else if (d == 'd') line[j] = grid[i][3-j];
            else if (d == 'w') line[j] = grid[j][i];
            else line[j] = grid[3-j][i];
        }
        changed |= merge_line(line);
        for (j = 0; j < 4; ++j) {
            if (d == 'a') grid[i][j] = line[j];
            else if (d == 'd') grid[i][3-j] = line[j];
            else if (d == 'w') grid[j][i] = line[j];
            else grid[3-j][i] = line[j];
        }
    }
    return changed;
}

static int can_move(void)
{
    int r,c;
    for (r=0;r<4;r++) for(c=0;c<4;c++) {
        if (!grid[r][c]) return 1;
        if (c<3 && grid[r][c]==grid[r][c+1]) return 1;
        if (r<3 && grid[r][c]==grid[r+1][c]) return 1;
    }
    return 0;
}

int main(int argc, char **argv)
{
    char input[32], d;
    unsigned int before[4][4];
    int changed;
    int demo = argc > 1 && strcmp(argv[1], "--demo") == 0;
    static const char moves[] = "asdwddsaawdsdwa";
    int turn = 0;
    setvbuf(stdout, NULL, _IOFBF, 4096);
    printf("\033[2J\033[H");
    add_tile(); add_tile();
    draw(demo);
    while (can_move()) {
        if (demo) {
            if (turn >= (int)(sizeof(moves)-1)) break;
            d = moves[turn++];
        } else {
            if (!fgets(input, sizeof(input), stdin)) break;
            d = input[0];
            if (d == 'q' || d == 'Q') break;
            if (d >= 'A' && d <= 'Z') d = (char)(d - 'A' + 'a');
            if (d != 'w' && d != 'a' && d != 's' && d != 'd') continue;
        }
        if (demo) memcpy(before, grid, sizeof(grid));
        changed = move(d);
        if (changed) add_tile();
        if (demo && changed) animate_tiles(d, before);
        draw(demo);
        if (demo) usleep(550000);
    }
    if (demo) puts("\033[1;32mTINY2048 DEMO COMPLETE\033[0m");
    else printf("\nGame over / quit. Final score: %lu\n", score);
    return 0;
}
