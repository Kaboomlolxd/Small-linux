// SPDX-License-Identifier: GPL-2.0-only
#include <linux/init.h>
#include <linux/mm.h>
#include <linux/mman.h>
#include <linux/panic.h>
#include <linux/ptrace.h>
#include <linux/sched/mm.h>
#include <linux/sched/signal.h>
#include <linux/sched/task_stack.h>
#include <linux/string.h>
#include <linux/tiny-single-init.h>
#include <asm/processor.h>

static const unsigned char init_elf[] __initconst = {
#include "tiny-single-init-elf.h"
};

void __init tiny_load_init(void)
{
	const unsigned long stack = STACK_TOP - PAGE_SIZE;
	const unsigned char *image = init_elf;
	struct mm_struct *mm = mm_alloc();
	struct vm_area_struct *vma;
	struct page *text;

	if (!mm || tiny_init_install_mm(mm))
		panic("Cannot create built-in init address space");

	arch_pick_mmap_layout(mm, &current->signal->rlim[RLIMIT_STACK]);
	arch_setup_new_exec();
	mm->task_size = TASK_SIZE;
	if (vm_mmap(NULL, TINY_INIT_LOAD, PAGE_SIZE, PROT_READ | PROT_EXEC,
		    MAP_PRIVATE | MAP_ANONYMOUS | MAP_FIXED_NOREPLACE, 0) !=
	    TINY_INIT_LOAD)
		panic("Cannot map built-in init text");

	text = alloc_page(GFP_USER | __GFP_ZERO);
	if (!text)
		panic("Cannot allocate built-in init text");
	/* Keep the only copy of the ELF in reclaimable init data. */
	OPTIMIZER_HIDE_VAR(image);
	memcpy(page_address(text), image, sizeof(init_elf));
	mmap_write_lock(mm);
	vma = vma_lookup(mm, TINY_INIT_LOAD);
	if (!vma || vm_insert_page(vma, TINY_INIT_LOAD, text))
		panic("Cannot install built-in init text");
	mmap_write_unlock(mm);
	put_page(text);

	if (vm_mmap(NULL, stack - PAGE_SIZE, PAGE_SIZE, PROT_READ | PROT_WRITE,
		    MAP_PRIVATE | MAP_ANONYMOUS | MAP_FIXED_NOREPLACE, 0) !=
	    stack - PAGE_SIZE)
		panic("Cannot map built-in init stack");

	mm->start_code = TINY_INIT_LOAD;
	mm->end_code = TINY_INIT_LOAD + sizeof(init_elf);
	/* The zero-filled initial stack holds argc, argv, envp, and AT_NULL. */
	mm->start_stack = stack - 32;
	current->flags &= ~PF_FORKNOEXEC;
	set_task_comm(current, "init");
	start_thread(current_pt_regs(), TINY_INIT_ENTRY, mm->start_stack);
}
