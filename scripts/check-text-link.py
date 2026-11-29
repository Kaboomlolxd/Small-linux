#!/usr/bin/env python3
"""Check the decoder's removal and live exception table in the linked guest."""
import argparse
from pathlib import Path
import struct


def inspect(build, require_cut, require_no_ramfs_throttle, require_no_mitigations,
            require_no_crypto_selftests, without_uart):
    elf = (build / 'vmlinux').read_bytes()
    if elf[:6] != b'\x7fELF\x01\x01':
        raise ValueError('expected little-endian ELF32')
    off, = struct.unpack_from('<I', elf, 32)
    stride, n, names = struct.unpack_from('<HHH', elf, 46)
    rows = [struct.unpack_from('<10I', elf, off + i * stride) for i in range(n)]
    table, = [(pos, size) for name, _, _, _, pos, size, *_ in rows
              if elf.startswith(b'__ex_table\0', rows[names][4] + name)]
    pos, size = table
    # Linux 6.1 x86: relative insn/fixup addresses, then packed type and flags.
    types = [data & 255 for _, _, data in struct.iter_unpack('<iiI', elf[pos:pos+size])]
    symbols = {row.split()[-1] for row in (build / 'System.map').read_text().splitlines()}
    decoder = {'insn_decode', 'inat_primary_table', 'insn_get_addr_ref'} & symbols
    print(f'exception entries: {len(types)}; EX_TYPE_ZEROPAD: {types.count(20)}')
    print('linked decoder symbols checked:', ', '.join(sorted(decoder)) or 'none')
    if require_cut:
        config = set((build / '.config').read_text().splitlines())
        needed = {'CONFIG_X86_TINY_TEXT=y', 'CONFIG_STRICT_KERNEL_RWX=y', 'CONFIG_M486=y'}
        needed.add('# CONFIG_TTY is not set' if without_uart else 'CONFIG_SERIAL_8250_CONSOLE=y')
        if needed - config or 'CONFIG_DCACHE_WORD_ACCESS=y' in config:
            raise ValueError('unexpected resolved config for the text profile')
        if not types or 20 in types or decoder:
            raise ValueError('unexpected decoder dependency or empty exception table')
        if {'apply_alternatives', 'fixup_exception'} - symbols:
            raise ValueError('expected alternatives and fixups to remain')
        if ('serial8250_config_port' in symbols) == without_uart:
            raise ValueError('unexpected kernel UART linkage')
    if require_no_ramfs_throttle and 'balance_dirty_pages_ratelimited_flags' in symbols:
        raise ValueError('the RAM-only profile retained dirty-page throttling')
    if require_no_mitigations and 'cpu_select_mitigations' in symbols:
        raise ValueError('the fixed 486 profile retained modern mitigation selection')
    if require_no_crypto_selftests and any('blake2s_test' in symbol for symbol in symbols):
        raise ValueError('the tiny profile retained BLAKE2s self-test code')


if __name__ == '__main__':
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('build', type=Path)
    p.add_argument('--require-cut', action='store_true')
    p.add_argument('--require-no-ramfs-throttle', action='store_true')
    p.add_argument('--require-no-mitigations', action='store_true')
    p.add_argument('--require-no-crypto-selftests', action='store_true')
    p.add_argument('--without-uart', action='store_true')
    a = p.parse_args()
    inspect(a.build, a.require_cut, a.require_no_ramfs_throttle,
            a.require_no_mitigations, a.require_no_crypto_selftests, a.without_uart)
