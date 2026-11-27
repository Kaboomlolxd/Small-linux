/* A tiny direct-VGA demoscene plasma and serial-controlled pixel Pong. */
#include <errno.h>
#include <fcntl.h>
#include <linux/kd.h>
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#ifndef TINY_EFI_FB
#include <sys/io.h>
#endif
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <sys/select.h>
#include <termios.h>
#include <unistd.h>

#define VW 320
#define VH 200
#define VBYTES (VW * VH)
#define TAU 6.28318530718

#ifdef TINY_EFI_FB
#include "fb-retro.h"
#else
static volatile uint8_t *vga;
static int memfd = -1;

static const uint8_t seq_regs[] = { 0x03, 0x01, 0x0f, 0x00, 0x0e };
static const uint8_t crtc_regs[] = {
    0x5f, 0x4f, 0x50, 0x82, 0x54, 0x80, 0xbf, 0x1f,
    0x00, 0x41, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    0x9c, 0x0e, 0x8f, 0x28, 0x40, 0x96, 0xb9, 0xa3, 0xff
};
static const uint8_t gc_regs[] = {
    0x00, 0x00, 0x00, 0x00, 0x00, 0x40, 0x05, 0x0f, 0xff
};
static const uint8_t ac_regs[] = {
    0x00, 0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07,
    0x08, 0x09, 0x0a, 0x0b, 0x0c, 0x0d, 0x0e, 0x0f,
    0x41, 0x00, 0x0f, 0x00, 0x00
};

static int video_open(void)
{
    if (ioperm(0x3c0, 0x21, 1) < 0) return -1;
    memfd = open("/dev/mem", O_RDWR | O_SYNC);
    if (memfd < 0) return -1;
    vga = mmap(NULL, 65536, PROT_READ | PROT_WRITE, MAP_SHARED, memfd, 0xa0000);
    if (vga == MAP_FAILED) { vga = NULL; close(memfd); memfd = -1; return -1; }

    outb(0x63, 0x3c2);
    outb(0x00, 0x3c4); outb(0x01, 0x3c5);
    for (unsigned i = 0; i < sizeof(seq_regs); ++i) {
        outb((uint8_t)i, 0x3c4); outb(seq_regs[i], 0x3c5);
    }
    outb(0x03, 0x3c4); outb(0x03, 0x3c5);
    outb(0x11, 0x3d4); outb(inb(0x3d5) & 0x7f, 0x3d5);
    for (unsigned i = 0; i < sizeof(crtc_regs); ++i) {
        outb((uint8_t)i, 0x3d4); outb(crtc_regs[i], 0x3d5);
    }
    for (unsigned i = 0; i < sizeof(gc_regs); ++i) {
        outb((uint8_t)i, 0x3ce); outb(gc_regs[i], 0x3cf);
    }
    for (unsigned i = 0; i < sizeof(ac_regs); ++i) {
        (void)inb(0x3da); outb((uint8_t)i, 0x3c0); outb(ac_regs[i], 0x3c0);
    }
    (void)inb(0x3da); outb(0x20, 0x3c0);
    return 0;
}

static void palette_plasma(void)
{
    outb(0, 0x3c8);
    for (int i = 0; i < 256; ++i) {
        double t = i * TAU / 256.0;
        outb((uint8_t)(31 + 31 * sin(t)), 0x3c9);
        outb((uint8_t)(31 + 31 * sin(t + 2.0943951)), 0x3c9);
        outb((uint8_t)(31 + 31 * sin(t + 4.1887902)), 0x3c9);
    }
}

static void palette_pong(void)
{
    /* VGA DAC values are six bits per channel. Set every entry so the game
       never depends on the BIOS' often bright-green startup palette. */
    outb(0, 0x3c8);
    for (int i = 0; i < 256; ++i) {
        outb((uint8_t)(i >> 2), 0x3c9);
        outb((uint8_t)(i >> 2), 0x3c9);
        outb((uint8_t)(i >> 2), 0x3c9);
    }
    static const uint8_t colors[][4] = {
        {31, 0, 50, 63}, {51, 0, 42, 63}, {80, 20, 24, 34},
        {201, 63, 25, 2}, {255, 63, 63, 63}
    };
    for (unsigned i = 0; i < sizeof(colors) / sizeof(colors[0]); ++i) {
        outb(colors[i][0], 0x3c8);
        outb(colors[i][1], 0x3c9);
        outb(colors[i][2], 0x3c9);
        outb(colors[i][3], 0x3c9);
    }
}

static void restore_text_mode(void)
{
    static const uint8_t seq[] = { 0x03, 0x00, 0x03, 0x00, 0x02 };
    static const uint8_t crtc[] = {
        0x5f, 0x4f, 0x50, 0x82, 0x55, 0x81, 0xbf, 0x1f,
        0x00, 0x4f, 0x0d, 0x0e, 0x00, 0x00, 0x00, 0x50,
        0x9c, 0x0e, 0x8f, 0x28, 0x1f, 0x96, 0xb9, 0xa3, 0xff
    };
    static const uint8_t gc[] = { 0x00, 0x00, 0x00, 0x00, 0x00, 0x10, 0x0e, 0x00, 0xff };
    static const uint8_t ac[] = {
        0x00,0x01,0x02,0x03,0x04,0x05,0x06,0x07,
        0x08,0x09,0x0a,0x0b,0x0c,0x0d,0x0e,0x0f,
        0x0c,0x00,0x0f,0x08,0x00
    };
    static const uint8_t rgb[16][3] = {
        {0,0,0},{0,0,42},{0,42,0},{0,42,42},{42,0,0},{42,0,42},{42,21,0},{42,42,42},
        {21,21,21},{21,21,63},{21,63,21},{21,63,63},{63,21,21},{63,21,63},{63,63,21},{63,63,63}
    };
    outb(0x67, 0x3c2);
    for (unsigned i = 0; i < sizeof(seq); ++i) { outb((uint8_t)i,0x3c4); outb(seq[i],0x3c5); }
    outb(0x11,0x3d4); outb(inb(0x3d5) & 0x7f,0x3d5);
    for (unsigned i = 0; i < sizeof(crtc); ++i) { outb((uint8_t)i,0x3d4); outb(crtc[i],0x3d5); }
    for (unsigned i = 0; i < sizeof(gc); ++i) { outb((uint8_t)i,0x3ce); outb(gc[i],0x3cf); }
    for (unsigned i = 0; i < sizeof(ac); ++i) { (void)inb(0x3da); outb((uint8_t)i,0x3c0); outb(ac[i],0x3c0); }
    (void)inb(0x3da); outb(0x20,0x3c0);
    outb(0,0x3c8);
    for (unsigned i = 0; i < 16; ++i) for (unsigned c = 0; c < 3; ++c) outb(rgb[i][c],0x3c9);
    volatile uint16_t *text = mmap(NULL, 4096, PROT_READ | PROT_WRITE, MAP_SHARED, memfd, 0xb8000);
    if (text != MAP_FAILED) {
        for (int i = 0; i < 80 * 25; ++i) text[i] = 0x0720;
        (void)munmap((void *)text, 4096);
    }
    int tty = open("/dev/tty0", O_RDWR | O_NOCTTY);
    if (tty >= 0) { (void)ioctl(tty, KDSETMODE, KD_TEXT); close(tty); }
}
#endif

static void plasma(void)
{
    uint8_t wave[256];
    for (int i = 0; i < 256; ++i)
        wave[i] = (uint8_t)(127.5 + 127.5 * sin(i * TAU / 256.0));
    palette_plasma();
    puts("VGA_PLASMA_READY  /  320x200 direct-pixel plasma");
    for (int frame = 0; frame < 144; ++frame) {
#ifdef TINY_EFI_FB
        if (stop_requested) break;
#endif
        for (int y = 0; y < VH; ++y) {
            int wy = (y * 2 + frame * 2) & 255;
            for (int x = 0; x < VW; ++x) {
                unsigned a = wave[(x + frame) & 255];
                unsigned b = wave[wy];
                unsigned c = wave[(x + y + frame * 3) & 255];
                unsigned d = wave[(x - y + frame * 2) & 255];
                vga[y * VW + x] = (uint8_t)((a + b + c + d) >> 2);
            }
        }
#ifdef TINY_EFI_FB
        video_present();
#endif
        usleep(45000);
    }
    puts("VGA_PLASMA_COMPLETE");
}

static void rect(int x, int y, int w, int h, uint8_t color)
{
    if (x < 0) { w += x; x = 0; }
    if (y < 0) { h += y; y = 0; }
    if (x + w > VW) w = VW - x;
    if (y + h > VH) h = VH - y;
    if (w <= 0 || h <= 0) return;
    for (int row = y; row < y + h; ++row)
        memset((void *)(vga + row * VW + x), color, (size_t)w);
}

static void digit(int x, int y, int n, uint8_t color)
{
    static const uint8_t glyph[10][5] = {
        {7,5,5,5,7}, {2,6,2,2,7}, {7,1,7,4,7}, {7,1,7,1,7},
        {5,5,7,1,1}, {7,4,7,1,7}, {7,4,7,5,7}, {7,1,1,1,1},
        {7,5,7,5,7}, {7,5,7,1,7}
    };
    if (n < 0 || n > 9) return;
    for (int row = 0; row < 5; ++row)
        for (int col = 0; col < 3; ++col)
            if (glyph[n][row] & (1 << (2 - col)))
                rect(x + col * 2, y + row * 2, 2, 2, color);
}

static int poll_key(void)
{
    fd_set set;
    struct timeval tv = { 0, 0 };
    FD_ZERO(&set); FD_SET(STDIN_FILENO, &set);
    if (select(STDIN_FILENO + 1, &set, NULL, NULL, &tv) > 0) {
        char key;
        if (read(STDIN_FILENO, &key, 1) == 1) return key;
    }
    return 0;
}

static int clamp_paddle(int y)
{
    if (y < 8) return 8;
    if (y > 152) return 152;
    return y;
}

static int predict_intercept(int x, int y, int vx, int vy, int paddle_x)
{
    /* Fold the projected position through the top/bottom wall reflections. */
    int frames = (paddle_x - x) / vx;
    int span = 189 - 5;
    int period = span * 2;
    int projected = (y + 3 - 5 + vy * frames) % period;
    if (projected < 0) projected += period;
    if (projected > span) projected = period - projected;
    return 5 + projected;
}

static int chase(int paddle_y, int target_y, int speed)
{
    int delta = target_y - (paddle_y + 20);
    if (delta > speed) delta = speed;
    if (delta < -speed) delta = -speed;
    return clamp_paddle(paddle_y + delta);
}

static void pong(int demo)
{
    struct termios saved, raw;
    int raw_mode = 0;
    int ball_x = 160, ball_y = 100, vx = 4, vy = 2;
    int player_y = 82, cpu_y = 82, player_score = 0, cpu_score = 0;
    int serve = 0;
    palette_pong();
    if (!demo && tcgetattr(STDIN_FILENO, &saved) == 0) {
        raw = saved; raw.c_lflag &= (tcflag_t)~(ICANON | ECHO);
        raw.c_cc[VMIN] = 1; raw.c_cc[VTIME] = 0;
        raw_mode = tcsetattr(STDIN_FILENO, TCSANOW, &raw) == 0;
    }
    puts("VGA_PONG_READY  /  W and S move cyan; paddle hits return the ball; missed paddles concede a point");
    for (int frame = 0; frame < (demo ? 480 : 100000); ++frame) {
#ifdef TINY_EFI_FB
        if (stop_requested) break;
#endif
        int key = poll_key();
        if (key == 'q' || key == 'Q') break;
        if (key == 'w' || key == 'W') player_y -= 7;
        if (key == 's' || key == 'S') player_y += 7;
        player_y = clamp_paddle(player_y);
        /* Both computer paddles aim where the ball will reach them, including
           a reflected path. Their 2/3-pixel steps keep response human-like. */
        if (demo && vx < 0)
            player_y = chase(player_y, predict_intercept(ball_x, ball_y, vx, vy, 24), 2);
        if (vx > 0)
            cpu_y = chase(cpu_y, predict_intercept(ball_x, ball_y, vx, vy, 290), 3);
        if (serve > 0) {
            --serve;
            goto draw_frame;
        }
        ball_x += vx; ball_y += vy;
        if (ball_y <= 5) { ball_y = 5; vy = abs(vy); }
        if (ball_y >= 189) { ball_y = 189; vy = -abs(vy); }
        /* Ball occupies [x,x+6); paddles occupy [18,24) and [296,302).
           Award a point only when the ball passes the opposing baseline. */
        if (vx < 0 && ball_x <= 24) {
            if (ball_y + 6 >= player_y && ball_y <= player_y + 40) {
                ball_x = 24; vx = abs(vx);
                int offset = (ball_y + 3) - (player_y + 20);
                vy = offset < -12 ? -2 : offset > 12 ? 2 : offset < 0 ? -1 : offset > 0 ? 1 : (vy < 0 ? -1 : 1);
            } else {
                ++cpu_score; ball_x = 160; ball_y = 100; vx = 4; vy = (frame & 1) ? 2 : -2; serve = 24;
            }
        }
        if (vx > 0 && ball_x + 6 >= 296) {
            if (ball_y + 6 >= cpu_y && ball_y <= cpu_y + 40) {
                ball_x = 290; vx = -abs(vx);
                int offset = (ball_y + 3) - (cpu_y + 20);
                vy = offset < -12 ? -2 : offset > 12 ? 2 : offset < 0 ? -1 : offset > 0 ? 1 : (vy < 0 ? -1 : 1);
            } else {
                ++player_score; ball_x = 160; ball_y = 100; vx = -4; vy = (frame & 1) ? -2 : 2; serve = 24;
            }
        }
draw_frame:
        memset((void *)vga, 0, VBYTES);
        rect(0, 0, VW, 3, 31); rect(0, VH - 3, VW, 3, 31);
        for (int y = 8; y < VH - 8; y += 18) rect(158, y, 4, 9, 80);
        rect(18, player_y, 6, 40, 51);
        rect(296, cpu_y, 6, 40, 201);
        rect(ball_x, ball_y, 6, 6, 255);
        digit(140, 12, player_score % 10, 51);
        digit(174, 12, cpu_score % 10, 201);
#ifdef TINY_EFI_FB
        video_present();
#endif
        usleep(33333);
    }
    if (raw_mode) (void)tcsetattr(STDIN_FILENO, TCSANOW, &saved);
    if (demo) printf("VGA_PONG_SCORE player=%d cpu=%d\nVGA_PONG_COMPLETE\n", player_score, cpu_score);
    else printf("VGA_PONG_QUIT player=%d cpu=%d\n", player_score, cpu_score);
}

int main(int argc, char **argv)
{
#ifdef TINY_EFI_FB
    const char *game = argc > 1 ? argv[1] : FB_DEFAULT_GAME;
    if (strcmp(game, "plasma") != 0 && strcmp(game, "pong") != 0) {
        fputs("usage: plasma.elf | pong.elf [pong --demo]\n", stderr);
        return 2;
    }
    if (video_open() < 0) {
        perror("fb-retro: cannot open the UEFI framebuffer");
        return 1;
    }
    if (strcmp(game, "plasma") == 0) plasma();
    else pong(argc > 2 && strcmp(argv[2], "--demo") == 0);
    restore_text_mode();
#else
    if (video_open() < 0) {
        perror("vgaretro: VGA access failed (need /dev/mem and ioperm)");
        return 1;
    }
    setvbuf(stdout, NULL, _IONBF, 0);
    if (argc > 1 && strcmp(argv[1], "plasma") == 0) plasma();
    else if (argc > 1 && strcmp(argv[1], "pong") == 0)
        pong(argc > 2 && strcmp(argv[2], "--demo") == 0);
    else puts("usage: /bin/vgaretro plasma | pong [--demo]");
    restore_text_mode();
    (void)munmap((void *)vga, 65536);
    close(memfd);
#endif
    return 0;
}
