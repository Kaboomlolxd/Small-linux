# Upstream components

- Linux 6.1.192: see Linux-COPYING, GPL-2.0 and Linux-syscall-note here. Individual file notices are in the pinned upstream tarball.
- BusyBox 1.38.0: see BusyBox-LICENSE. The binary is statically linked with musl 1.2.5; its notice is in musl-COPYRIGHT.
- The compiler is Bootlin's x86-i686 musl stable 2025.08-1 SDK. GCC 14.3.0 runtime library code carries the GCC Runtime Library Exception; see GCC-Runtime-Library-Exception and GPL-3.0.
- The project build script lists the exact Linux, BusyBox and SDK archive URLs and SHA-256 digests. It uses upstream source without patches. The SDK README identifies the underlying Buildroot revision and component sources.
