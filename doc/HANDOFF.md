# Evergreen OS — handoff

The OS now belongs to you. The previous agent is halted; the main Evergreen session (find it with ListAgents, it answers design and merge questions) merges verified work into `take5` and keeps Jordan's board.

## Where things stand

- **Branch `os`**, this worktree. Stage 1 and stage 2 are committed and every commit passed `./verify.sh` (run as `ulimit -v 8388608; ./verify.sh` — mandatory everywhere, the machine OOMs otherwise). The branch merges cleanly into take5 as of `e753d00d`-era; take5 moves several times a day, merge it before any final verify.
- **What runs:** Evergreen boots to an ordinary `fn main` on bare x86_64. `platforms/x86_64-pc/`: multiboot1 (works with `qemu -kernel` AND GRUB), ~70 bytes of 32-bit entry code into long mode, GDT/page tables/IDT all built as data by the ideal `header()` (no boot-time loops), FS points at the heap word so `std/heap` works unchanged, COM1 serial carries `print`, the PIT ticks, exceptions print and exit. Stage 2 added write-xor-execute (EFER.NXE + CR0.WP, code unwritable, data unrunnable, null and under-stack unmapped), an IST1 fault stack (stack overflow reports `cpu exception 0x0E` instead of overwriting code), and owned `Frame`s (`take_frame()`, leak = compile error, `frame.zeroed()`/`page.emptied()` proven casts).
- **Testing:** `qemu-system-x86_64` is NOT installed (Jordan was asked; `edk2-ovmf` too). `examples/os/pc.c` is a ~150-line KVM stand-in PC that verify runs: multiboot record, 32-bit entry, in-kernel PIC/PIT, COM1 to stdout, port 0xF4 as exit status. `check.sh` prefers real QEMU when it appears.
- **The trust ledger is the deliverable.** `grep -c trustme platforms/x86_64-pc/*.evg` is 9 (serial_out/in, exit, free_memory, reserve, take_frame, ticks, wait_for_interrupt, tick_every). Raw ops callable only from trusted code: storage, handed, untouched_memory, port_out, port_in, plus `load_tables` (mov cr3) and `forget_translation` (invlpg) — those two are DECLARED AND UNCALLED, waiting on Q92. Keep the count small; never add trusted map/unmap as a stopgap.
- **doc/OS.md** on the branch is the honest current state + what-next map. Read it first.

## Open rulings that gate you

- **Q92 (board): pointer-address reads.** The page-table ownership proof needs a fact to relate an entry's number to the frame it owns, and today any pointer-to-number cast needs trustme. Recommended (a): `p as usize` is safe for any pointer and propositions may read it (equal pointers give equal numbers, nothing more); then `Frame` = owned page, per-entry facts proven by `update` per write, double-mapping is a move error, trusted memory ops drop to cr3+invlpg. A token-property workaround was tried and is forgeable — don't retry it. **Wait for Jordan's letter on Q92 before building the entry-ownership proof.**
- **Already ruled by the main session (guts):** interrupt shape C — gates only count or queue; stack switching for the scheduler (the clone-returns-twice precedent is `platforms/x86_64-linux/thread.evg`); revisit a compiler-known second entry (shape B) only when a driver demonstrably needs a real handler. `pc.c` stays long-term beside QEMU.

## Jordan's design direction (board Q91 thread — read it)

Plan9-like: the kernel's sole purpose is facilitating file operations between programs; hardware in /dev, drivers expose higher-level trees; per-program users (`bob.chrome` sees only its own /store, "he can't tell") replace containers; a window is a directory made under /wm; a VPN rebinds /net. He is writing a full proposal. Live discussion points in that thread: files as typed shared-memory regions (read = `&volatile T` view, Q90's consistent/inconsistent vocabulary; grant = moved ownership), a small family of region types (fixed, ring, append-only log), one futex-shaped wake primitive, direct vs served mounts indistinguishable by type, demand paging answers his eager-read worry, and the two-tier trust answer to "does the kernel trust programs": kernel INTEGRITY never trusts programs (frame ownership is hardware-enforced); data VALIDITY of region contents is per-mount. Bind-capability and map-capability are the same theorem and should be the first OS-sized theorem stated. The current unikernel bring-up is the layer BELOW the proposal; namespaces/mounts come after std::ui draws.

## What comes next (from doc/OS.md, in order)

1. Page tables in Evergreen (post-Q92): PageTable = 512 entries with a per-entry fact, each mapping change one `update` proving only the transition; guard pages, real W^X for runtime allocations; unmap + frame free list fall out free.
2. Local APIC timer + IOAPIC (needed for more than one CPU); exceptions print registers.
3. Scheduler on the `std::thread::both` shapes: owned stacks, one trusted context-switch op, preemption via shape C, per-CPU heap via FS exactly as linux does now, CPUs started by APIC init/startup.
4. virtio over PCI on QEMU: config space behind one trusted read/write per function, virtqueues as typed rings, then virtio-blk, virtio-net (std::net exists; std::tls works on top), virtio-gpu (std::ui's software renderer; Wayland/X11 landed on take5, the renderer is shared).
5. UEFI as `platforms/x86_64-pc/uefi/` narrowing (needs edk2-ovmf to test).

## Rules (non-negotiable)

- Read `/tmp/claude-1000/-home-jordan-Projects-lang-evergreen/ed6ca32f-6da9-4fe5-a309-bee355a80807/scratchpad/AGENT_RULES.md` if reachable; the load-bearing parts: `ulimit -v 8388608;` on every build/run/verify in the same command; every commit passes `./verify.sh`; no code comments in .evg or Rust; fmt changed files before committing (`build/stage2 fmt FILE...`); never bump prover budgets; NO UNSOUNDNESS WITHOUT trustme, every trusted op the smallest primitive with a stated contract; never invent syntax — compiler/language questions go to Jordan's board via the main session; never touch `take5` or `main` branches; never commit `.claude/`; commit messages are one plain sentence ending with the two attribution lines your own session's reminder gives you.
- Send verified branch heads to the main Evergreen session for merging (the carui-9e pattern); it runs the merge + verify in the main checkout.

## Final notes from the halted agent (head `90da537c`, worktree clean, nothing abandoned)

- Layout is fixed: `CODE_ADDRESS` (0x413000) is a constant because `start` far-jumps to an absolute address; the 8 image page tables are reserved ahead. Code+stack past 16 MiB fails compile with a clear message — raise `IMAGE_TABLES` in `layout.evg` then.
- Two interrupt-design assumptions: the timer gate saves only RAX and pushes onto the interrupted stack (sound only because Evergreen keeps no data below RSP); the segment table lives in the writable runtime page because `ltr` writes the busy bit.
- QEMU has never actually run this (not installed). QEMU passes PIC interrupts through the boot CPU's APIC by default; the stand-in matches by disabling its APIC. First real QEMU run should confirm the timer ticks.
- `tests/library.sh` verifies x86_64-pc without std::env/fs/random/uuid/time-instant/timestamp/offset_date_time (no arguments, files, randomness or clock yet) and without std::sync/std::thread. A TSC clock or the multiboot command line would let some back in.
- `.claude/worktrees/os-scratch` is throwaway; delete freely.
