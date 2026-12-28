// SPDX-License-Identifier: BSD-2-Clause-Patent
// The first code the bootloader runs: an arm64 Image whose header covers everything behind it (scripts/start_image.py). It saves what the
// bootloader handed over, asks start.c what to start, and goes there with the caches off, as the bootloader would have.
// Any fault on the way starts macOS, the way it would start without this stage.
	.section .head, "ax"
	.globl _head
_head:
	b	begin
	.long	0
	.quad	0xa7100000              // text offset, as BootShim's header has it: this bootloader does not use it
	.globl image_bytes
image_bytes:
	.quad	0                       // filled in: this stage and everything behind it
	.quad	0, 0, 0, 0
	.ascii	"ARM\x64"
	.long	0
	.globl start_table
start_table:                            // 0x40, struct start_table
	.fill	0x1000 - 0x40, 1, 0

	.section .text, "ax"
begin:
	mov	x19, x0
	msr	daifset, #15
	mrs	x9, CurrentEL
	cmp	x9, #4
	b.ne	plain
	mrs	x9, sctlr_el1
	tbnz	x9, #0, plain
	adrp	x9, stack_end
	add	x9, x9, :lo12:stack_end
	mov	sp, x9
	// Lines the bootloader left in the caches when it put the stage here would hide what is written below with the caches off.
	bl	drop_stage
	adrp	x9, saved_fdt
	str	x19, [x9, :lo12:saved_fdt]
	// The stage runs where it was put: add that to every address in it.
	adrp	x20, _head
	adrp	x10, rela_start
	add	x10, x10, :lo12:rela_start
	adrp	x11, rela_end
	add	x11, x11, :lo12:rela_end
1:	cmp	x10, x11
	b.hs	2f
	ldp	x12, x13, [x10], #16    // offset, kind
	ldr	x14, [x10], #8          // addend
	cmp	x13, #1027              // R_AARCH64_RELATIVE
	b.ne	1b
	add	x14, x14, x20
	str	x14, [x20, x12]
	b	1b
2:	bl	drop_stage
	ic	iallu
	dsb	sy
	adrp	x9, vectors
	add	x9, x9, :lo12:vectors
	msr	vbar_el1, x9
	isb
	mov	x0, x19
	mov	x1, x20
	bl	start_main              // where to go in x0, the device tree for it in x1
	mov	x21, x0
	mov	x19, x1
	bl	mmu_off
	mov	x9, x21
	b	go
plain:	// not the state the arm64 boot protocol promises: nothing is touched
	adrp	x20, _head
macos:	add	x9, x20, #0x40
	ldr	x9, [x9, #16]           // start_table.macos[0]
	add	x9, x20, x9
go:	mov	x0, x19
	mov	x1, xzr
	mov	x2, xzr
	mov	x3, xzr
	dsb	sy
	ic	iallu
	dsb	sy
	isb
	br	x9

	// Writes back and drops what the caches hold of the stage itself, then turns them and the translation off. The stage's own code,
	// stack and tables are the only things it still has in the caches: start.c cleans whatever else it wrote.
	.globl mmu_off
mmu_off:
	mrs	x9, sctlr_el1
	tbz	x9, #0, 3f
	mov	x15, x30
	mov	x14, #0x1005            // M, C and I
	bic	x9, x9, x14
	dsb	sy
	msr	sctlr_el1, x9
	isb
	bl	drop_stage
	tlbi	vmalle1
	ic	iallu
	dsb	sy
	isb
	mov	x30, x15
3:	ret

	// Only x10 to x13 change: it runs before there is anything else to lose.
drop_stage:
	adrp	x10, _head
	adrp	x11, stage_end
	add	x11, x11, :lo12:stage_end
	mrs	x12, ctr_el0
	ubfx	x12, x12, #16, #4
	mov	x13, #4
	lsl	x12, x13, x12
1:	dc	civac, x10
	add	x10, x10, x12
	cmp	x10, x11
	b.lo	1b
	dsb	sy
	ret

fault:	bl	mmu_off
	adrp	x20, _head
	adrp	x9, saved_fdt
	ldr	x19, [x9, :lo12:saved_fdt]
	b	macos

	.balign	2048
vectors:
	.rept	16
	b	fault
	.balign	128
	.endr

	.section .rodata, "a"
	.balign	16
	.globl	touch_firmware, touch_firmware_end
touch_firmware:
#ifdef LIUQIN_TOUCH_FW_TM
	.incbin	"novatek_nt36532_m81_fw_tm.bin"
#else
	.incbin	"novatek_nt36532_m81_fw_csot.bin"
#endif
touch_firmware_end:

	.section .data, "aw"
	.balign	16
saved_fdt:
	.quad	0
	.balign	16
	.fill	32768, 1, 0
stack_end:
