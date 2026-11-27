#define _GNU_SOURCE
#include <errno.h>
#include <inttypes.h>
#include <sched.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <time.h>
#include <unistd.h>

#ifdef CACHELAB_SMALL
#include <cpuid.h>
#define LAB_CLOCK CLOCK_MONOTONIC
#define LAB_USAGE "usage: cachelab [--quick] [--linear] [--lock] [--cpu NUM]\n"
#else
#define LAB_CLOCK CLOCK_MONOTONIC_RAW
#define LAB_USAGE "usage: cachelab [--quick] [--linear] [--huge] [--lock] [--cpu NUM]\n"
#endif

enum { LINE_BYTES = 64, HUGE_BYTES = 2 * 1024 * 1024, SAMPLES = 5 };

struct options {
    int cpu;
    bool quick;
    bool linear;
    bool huge;
    bool lock;
};

struct line {
    uint32_t next;
    unsigned char padding[LINE_BYTES - sizeof(uint32_t)];
};

static void die(const char *operation)
{
    perror(operation);
    exit(EXIT_FAILURE);
}

static int bind_cpu(int requested)
{
    cpu_set_t allowed, single;
    if (sched_getaffinity(0, sizeof(allowed), &allowed) < 0)
        die("sched_getaffinity");
    if (requested < 0) {
        for (requested = 0; requested < CPU_SETSIZE; ++requested)
            if (CPU_ISSET(requested, &allowed))
                break;
    }
    if (requested >= CPU_SETSIZE || !CPU_ISSET(requested, &allowed)) {
        fprintf(stderr, "CPU %d is outside the allowed affinity mask\n", requested);
        exit(EXIT_FAILURE);
    }
    CPU_ZERO(&single);
    CPU_SET(requested, &single);
    if (sched_setaffinity(0, sizeof(single), &single) < 0)
        die("sched_setaffinity");
    return requested;
}

#ifdef CACHELAB_SMALL
static void print_cache_topology(int cpu)
{
    (void)cpu;
    unsigned max_basic = __get_cpuid_max(0, NULL);
    unsigned max_extended = __get_cpuid_max(0x80000000, NULL);
    unsigned leaf = max_extended >= 0x8000001d ? 0x8000001d : 4;
    bool printed = false;
    if (leaf != 4 || max_basic >= 4) {
        for (unsigned index = 0; index < 16; ++index) {
            unsigned eax, ebx, ecx, edx;
            __cpuid_count(leaf, index, eax, ebx, ecx, edx);
            unsigned type = eax & 31;
            if (!type || type > 3)
                break;
            unsigned line_bytes = (ebx & 4095) + 1;
            unsigned partitions = ((ebx >> 12) & 1023) + 1;
            unsigned ways = (ebx >> 22) + 1;
            uint64_t bytes = (uint64_t)line_bytes * partitions * ways * ((uint64_t)ecx + 1);
            const char *kind[] = { "", "Data", "Instruction", "Unified" };
            printf("CACHELAB topology L%u %s %" PRIu64 "K source=CPUID\n",
                   (eax >> 5) & 7, kind[type], bytes / 1024);
            printed = true;
        }
    }
    if (!printed)
        puts("CACHELAB topology unavailable");
}
#else
static bool cache_field(int cpu, int index, const char *field, char value[32])
{
    char path[160];
    snprintf(path, sizeof(path), "/sys/devices/system/cpu/cpu%d/cache/index%d/%s",
             cpu, index, field);
    FILE *file = fopen(path, "r");
    if (!file)
        return false;
    bool found = fgets(value, 32, file) != NULL;
    fclose(file);
    if (found)
        value[strcspn(value, "\n")] = '\0';
    return found;
}

static void print_cache_topology(int cpu)
{
    char level[32], kind[32], size[32], sharing[32];
    bool printed = false;
    for (int i = 0; i < 16; ++i) {
        if (!cache_field(cpu, i, "level", level))
            break;
        if (!cache_field(cpu, i, "type", kind) || !cache_field(cpu, i, "size", size))
            continue;
        if (!cache_field(cpu, i, "shared_cpu_list", sharing))
            strcpy(sharing, "?");
        printf("CACHELAB topology L%s %s %s shared_cpus=%s\n", level, kind, size, sharing);
        printed = true;
    }
    if (!printed)
        puts("CACHELAB topology unavailable");
}
#endif

static struct line *allocate(size_t size, bool huge)
{
#ifdef CACHELAB_SMALL
    (void)huge;
    size_t request = size;
#else
    size_t request = size + (huge ? HUGE_BYTES : 0);
#endif
    char *mapping = mmap(NULL, request, PROT_READ | PROT_WRITE,
                         MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (mapping == MAP_FAILED)
        die("mmap");
#ifndef CACHELAB_SMALL
    if (huge) {
        uintptr_t aligned = ((uintptr_t)mapping + HUGE_BYTES - 1) & ~(uintptr_t)(HUGE_BYTES - 1);
        size_t prefix = aligned - (uintptr_t)mapping;
        size_t suffix = request - prefix - size;
        if (prefix && munmap(mapping, prefix) < 0)
            die("munmap alignment prefix");
        mapping = (char *)aligned;
        if (suffix && munmap(mapping + size, suffix) < 0)
            die("munmap alignment suffix");
        if (madvise(mapping, size, MADV_HUGEPAGE) < 0)
            die("madvise MADV_HUGEPAGE");
    } else if (madvise(mapping, size, MADV_NOHUGEPAGE) < 0 && errno != EINVAL && errno != ENOSYS) {
        die("madvise MADV_NOHUGEPAGE");
    }
#endif
    return (struct line *)mapping;
}

static long huge_kib_for_mapping(const struct line *mapping)
{
#ifdef CACHELAB_SMALL
    (void)mapping;
    return 0; /* The compact kernel uses base pages and has no THP. */
#else
    FILE *file = fopen("/proc/self/smaps", "r");
    if (!file)
        return -1;
    bool found = false;
    char row[192];
    long kib = -1;
    while (fgets(row, sizeof(row), file)) {
        uintptr_t start, end;
        if (sscanf(row, "%" SCNxPTR "-%" SCNxPTR, &start, &end) == 2) {
            if (found)
                break;
            found = start <= (uintptr_t)mapping && (uintptr_t)mapping < end;
        } else if (found && sscanf(row, "AnonHugePages: %ld kB", &kib) == 1) {
            break;
        }
    }
    fclose(file);
    return kib;
#endif
}

static uint32_t random_next(uint32_t *state)
{
    uint32_t x = *state;
    x ^= x << 13;
    x ^= x >> 17;
    x ^= x << 5;
    return *state = x;
}

static void build_cycle(struct line *lines, uint32_t count, bool linear)
{
    if (linear) {
        for (uint32_t i = 1; i < count; ++i)
            lines[i - 1].next = i;
        lines[count - 1].next = 0;
        return;
    }
    uint32_t state = UINT32_C(0x8b20b44d);
    lines[0].next = 0;
    for (uint32_t i = 1; i < count; ++i) {
        /* Insert the new line into the existing ring. Every line is visited once per lap. */
        uint32_t previous = random_next(&state) % i;
        lines[i].next = lines[previous].next;
        lines[previous].next = i;
    }
}

static uint32_t chase(const struct line *lines, uint32_t position, unsigned steps)
{
    /* Dependent loads limit overlap. Volatile also keeps the warmup loads in the program. */
    const volatile struct line *current = lines;
    for (unsigned i = 0; i < steps; ++i)
        position = current[position].next;
    return position;
}

static uint64_t stamp(void)
{
    struct timespec ts;
    if (clock_gettime(LAB_CLOCK, &ts) < 0)
        die("clock_gettime");
    return (uint64_t)ts.tv_sec * 1000000000 + (uint64_t)ts.tv_nsec;
}

static int compare_samples(const void *left, const void *right)
{
    uint64_t a = *(const uint64_t *)left;
    uint64_t b = *(const uint64_t *)right;
    return (a > b) - (a < b);
}

static void measure(unsigned kib, const struct options *opts)
{
    size_t size = (size_t)kib * 1024;
    uint32_t count = (uint32_t)(size / sizeof(struct line));
    struct line *lines = allocate(size, opts->huge);
    build_cycle(lines, count, opts->linear);
    if (opts->lock && mlock(lines, size) < 0)
        die("mlock");
    long huge_kib = huge_kib_for_mapping(lines);
    unsigned steps = opts->quick ? 262144 : 2097152;
    if (steps < 4 * count)
        steps = 4 * count;
    uint32_t position = chase(lines, 0, 2 * count);
#ifdef CACHELAB_SMALL
    /* A 486 can have a tick based clock. Time enough loads to span several ticks. */
    while (steps < 33554432) {
        uint64_t start = stamp();
        position = chase(lines, position, steps);
        if (stamp() - start >= 20000000)
            break;
        steps *= 2;
    }
#endif
    uint64_t duration[SAMPLES];
    for (int i = 0; i < SAMPLES; ++i) {
        uint64_t start = stamp();
        position = chase(lines, position, steps);
        duration[i] = stamp() - start;
    }
    qsort(duration, SAMPLES, sizeof(*duration), compare_samples);
    printf("%u\t%.3f\t%.3f\t%ld\t%u\t%" PRIu32 "\n", kib,
           (double)duration[SAMPLES / 2] / steps, (double)duration[0] / steps,
           huge_kib, steps, position);
    if (munmap(lines, size) < 0)
        die("munmap");
}

int main(int argc, char **argv)
{
    struct options opts = { .cpu = -1 };
    for (int i = 1; i < argc; ++i) {
        if (strcmp(argv[i], "--quick") == 0)
            opts.quick = true;
        else if (strcmp(argv[i], "--linear") == 0)
            opts.linear = true;
#ifndef CACHELAB_SMALL
        else if (strcmp(argv[i], "--huge") == 0)
            opts.huge = true;
#endif
        else if (strcmp(argv[i], "--lock") == 0)
            opts.lock = true;
        else if (strcmp(argv[i], "--cpu") == 0 && i + 1 < argc) {
            char *end;
            long cpu = strtol(argv[++i], &end, 10);
            if (!argv[i][0] || *end || cpu < 0 || cpu >= CPU_SETSIZE) {
                fputs("--cpu requires a valid logical CPU number\n", stderr);
                return EXIT_FAILURE;
            }
            opts.cpu = (int)cpu;
        } else {
            bool help = strcmp(argv[i], "--help") == 0;
            fputs(LAB_USAGE, help ? stdout : stderr);
            return help ? EXIT_SUCCESS : EXIT_FAILURE;
        }
    }
    if (sysconf(_SC_PAGESIZE) != 4096) {
        fputs("cachelab expects 4 KiB base pages on x86-64\n", stderr);
        return EXIT_FAILURE;
    }
    int cpu = bind_cpu(opts.cpu);
    printf("CACHELAB cpu=%d order=%s pages=%s lock=%s line_bytes=%d repeats=%d\n", cpu,
           opts.linear ? "linear" : "random", opts.huge ? "thp-requested" : "base",
           opts.lock ? "on" : "off", LINE_BYTES, SAMPLES);
    print_cache_topology(cpu);
    puts("working_set_kib\tmedian_ns_per_load\tbest_ns_per_load\tanon_huge_kib\tloads_per_sample\tlast_index");
    static const unsigned short_kib[] = { 4, 64, 1024, 4096 };
    static const unsigned full_kib[] = {
        4, 16, 32, 48, 64, 128, 256, 512, 1024, 1536, 2048, 2560,
        3072, 4096, 6144, 8192, 12288, 16384, 24576, 32768,
    };
    if (opts.quick) {
        for (size_t i = 0; i < sizeof(short_kib) / sizeof(*short_kib); ++i)
            measure(short_kib[i], &opts);
    } else {
        for (size_t i = 0; i < sizeof(full_kib) / sizeof(*full_kib); ++i)
            measure(full_kib[i], &opts);
    }
    puts("CACHELAB DONE");
    return EXIT_SUCCESS;
}
