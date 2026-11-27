/* Software display backend for the same 320x200 indexed game surfaces. */
#include <linux/fb.h>
#include <signal.h>

#define MAX_SCALE 3
static uint8_t vga[VBYTES];
static uint32_t palette[256];
static struct fb_var_screeninfo mode;
static struct fb_fix_screeninfo layout;
static uint8_t *screen;
static size_t origin;
static unsigned scale;
static volatile sig_atomic_t stop_requested;

static void request_stop(int sig)
{
    (void)sig;
    stop_requested = 1;
}

static int color_channel_ok(struct fb_bitfield channel)
{
    return channel.length == 8 && channel.offset <= 24 && !channel.msb_right;
}

static int video_open(void)
{
    int fd = open("/dev/fb0", O_RDWR | O_CLOEXEC);
    if (fd < 0) return -1;
    if (ioctl(fd, FBIOGET_FSCREENINFO, &layout) < 0 ||
        ioctl(fd, FBIOGET_VSCREENINFO, &mode) < 0) {
        close(fd);
        return -1;
    }
    if (mode.bits_per_pixel != 32 || layout.visual != FB_VISUAL_TRUECOLOR ||
        !color_channel_ok(mode.red) || !color_channel_ok(mode.green) ||
        !color_channel_ok(mode.blue) || mode.xres < VW || mode.yres < VH ||
        ((size_t)mode.xoffset + mode.xres) * 4 > layout.line_length ||
        ((size_t)mode.yoffset + mode.yres) * layout.line_length > layout.smem_len) {
        close(fd);
        errno = ENOTSUP;
        return -1;
    }
    for (scale = MAX_SCALE; scale > 1; --scale)
        if (scale * VW <= mode.xres && scale * VH <= mode.yres) break;
    origin = ((size_t)mode.yoffset + (mode.yres - scale * VH) / 2) * layout.line_length;
    origin += ((size_t)mode.xoffset + (mode.xres - scale * VW) / 2) * 4;
    screen = mmap(NULL, layout.smem_len, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
    close(fd);
    if (screen == MAP_FAILED) return -1;
    if (ioctl(STDIN_FILENO, KDSETMODE, KD_GRAPHICS) < 0) {
        munmap(screen, layout.smem_len);
        return -1;
    }
    const struct sigaction stop = { .sa_handler = request_stop };
    sigaction(SIGINT, &stop, NULL);
    sigaction(SIGTERM, &stop, NULL);
    sigaction(SIGHUP, &stop, NULL);
    for (unsigned y = 0; y < mode.yres; ++y)
        memset(screen + (size_t)(mode.yoffset + y) * layout.line_length + mode.xoffset * 4,
               0, (size_t)mode.xres * 4);
    return 0;
}

static uint32_t rgb(unsigned r, unsigned g, unsigned b)
{
    return (r << mode.red.offset) | (g << mode.green.offset) | (b << mode.blue.offset);
}

static void palette_plasma(void)
{
    for (unsigned i = 0; i < 256; ++i) {
        double t = i * TAU / 256.0;
        palette[i] = rgb(127 + 127 * sin(t), 127 + 127 * sin(t + 2.0943951),
                         127 + 127 * sin(t + 4.1887902));
    }
}

static void palette_pong(void)
{
    for (unsigned i = 0; i < 256; ++i) palette[i] = rgb(i, i, i);
    palette[31] = rgb(0, 200, 252);
    palette[51] = rgb(0, 168, 252);
    palette[80] = rgb(80, 96, 136);
    palette[201] = rgb(252, 100, 8);
}

static void video_present(void)
{
    uint32_t row[VW * MAX_SCALE];
    for (unsigned y = 0; y < VH; ++y) {
        for (unsigned x = 0; x < VW; ++x) {
            uint32_t color = palette[vga[y * VW + x]];
            for (unsigned i = 0; i < scale; ++i) row[x * scale + i] = color;
        }
        for (unsigned i = 0; i < scale; ++i)
            memcpy(screen + origin + (size_t)(y * scale + i) * layout.line_length,
                   row, VW * scale * sizeof(*row));
    }
}

static void restore_text_mode(void)
{
    munmap(screen, layout.smem_len);
    (void)ioctl(STDIN_FILENO, KDSETMODE, KD_TEXT);
}
