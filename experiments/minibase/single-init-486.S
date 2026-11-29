#include <asm/unistd.h>
#include <linux/reboot.h>

/* This image is tied to QEMU's legacy PC COM1 at 0x3f8. */
.equ COM1, 0x3f8
.equ UTS_FIELD_BYTES, 65

.section .text
.globl _start
.type _start, @function
_start:
    movl $__NR_ioperm, %eax
    movl $COM1, %ebx
    movl $8, %ecx
    movl $1, %edx
    int $0x80
    testl %eax, %eax
    jnz shutdown

    /* Disable UART interrupts and program 115200 baud, 8N1. */
    movw $(COM1 + 1), %dx
    xorb %al, %al
    outb %al, %dx
    movw $(COM1 + 3), %dx
    movb $0x80, %al
    outb %al, %dx
    movw $COM1, %dx
    movb $1, %al
    outb %al, %dx
    incw %dx
    xorb %al, %al
    outb %al, %dx
    movw $(COM1 + 3), %dx
    movb $3, %al
    outb %al, %dx

    subl $(6 * UTS_FIELD_BYTES), %esp
    movl $__NR_uname, %eax
    movl %esp, %ebx
    int $0x80
    testl %eax, %eax
    jnz shutdown
    movl %esp, %esi
    call puts
    movb $' ', %al
    call putc
    leal (2 * UTS_FIELD_BYTES)(%esp), %esi
    call puts
    movb $' ', %al
    call putc
    leal (4 * UTS_FIELD_BYTES)(%esp), %esi
    call puts
    movl $done_message, %esi
    call puts

    /* Wait until the final byte has left the UART before resetting. */
    movw $(COM1 + 5), %dx
1:  inb %dx, %al
    testb $0x40, %al
    jz 1b

shutdown:
    movl $__NR_reboot, %eax
    movl $LINUX_REBOOT_MAGIC1, %ebx
    movl $LINUX_REBOOT_MAGIC2, %ecx
    movl $LINUX_REBOOT_CMD_RESTART, %edx
    int $0x80
1:  pause
    jmp 1b

puts:
    lodsb
    testb %al, %al
    jz 1f
    call putc
    jmp puts
1:  ret

putc:
    movb %al, %cl
    movw $(COM1 + 5), %dx
1:  inb %dx, %al
    testb $0x20, %al
    jz 1b
    movw $COM1, %dx
    movb %cl, %al
    outb %al, %dx
    ret
.size _start, . - _start

.section .rodata
done_message:
    .asciz "\r\nsingle-init: done\r\n"

.section .note.GNU-stack,"",@progbits
