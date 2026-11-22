/* Test fixture for QEMU -cpu 486. Uses the shipped kernel's syscall subset. */
.section .bss
.lcomm ready,8
.lcomm resume,8
.lcomm value,4
.lcomm status,4
.section .rodata
initial: .long 37
parent:  .long 99
child:   .long 73
msg: .ascii "x87 fork and context switch OK\n"
.set msglen, . - msg
.text
.globl _start
.macro onebyte nr,fd
 mov $\nr,%eax
 mov \fd,%ebx
 mov $status,%ecx
 mov $1,%edx
 int $0x80
 cmp $1,%eax
 jne fail
.endm
.macro expect n
 fistpl value
 cmpl $\n,value
 jne fail
.endm
_start:
 mov $42,%eax
 mov $ready,%ebx
 int $0x80
 test %eax,%eax
 js fail
 mov $42,%eax
 mov $resume,%ebx
 int $0x80
 test %eax,%eax
 js fail
 fninit
 fildl initial
 mov $2,%eax
 int $0x80
 test %eax,%eax
 js fail
 jz in_child
 mov %eax,%esi
 expect 37
 fildl parent
 onebyte 3,ready
 expect 99
 onebyte 4,resume+4
 mov $114,%eax
 mov %esi,%ebx
 mov $status,%ecx
 xor %edx,%edx
 xor %esi,%esi
 int $0x80
 test %eax,%eax
 js fail
 cmpl $0,status
 jne fail
 mov $4,%eax
 mov $1,%ebx
 mov $msg,%ecx
 mov $msglen,%edx
 int $0x80
 jmp success
in_child:
 expect 37
 fildl child
 onebyte 4,ready+4
 onebyte 3,resume
 expect 73
success:
 xor %ebx,%ebx
 jmp leave
fail:
 mov $1,%ebx
leave:
 mov $252,%eax
 int $0x80
