# Evergreen on bare metal

`--platform x86_64-pc` is a PC with no operating system under it. `examples/os`
boots it: `check.sh` runs it under `qemu-system-x86_64 -kernel` when QEMU is
installed, otherwise under `examples/os/pc.c`, a stand-in PC written in C
on Linux's KVM, so `verify.sh` boots it on every run.

## What exists

- **Boot.** The image is a multiboot file (QEMU's `-kernel`, or GRUB). The boot
  loader leaves the processor in 32-bit mode; `start` enters 64-bit mode itself,
  then sets up the serial port and the interrupt controllers and calls `main`.
  Everything the processor reads is data the compiler built when it wrote the
  image: the segment table, the interrupt table, the page tables. Nothing is
  filled in by a loop at boot.
- **UEFI.** `--platform x86_64-pc/uefi` wraps the same bytes in a PE file that
  firmware loads wherever it likes: a position-independent stub takes the
  firmware's memory map, refuses a machine whose map keeps something lasting
  under our fixed addresses, leaves boot services, copies the image to its
  place and jumps in; `start` then swaps the firmware's tables for ours
  without leaving 64-bit mode. `check.sh` boots it under OVMF when the
  firmware file is found.
- **Memory protection.** The page tables map the first 4 GiB one to one. Our
  image is mapped page by page: code can run but not be written, everything
  that can be written cannot run, address 0 is not mapped, and the page under
  the stack is not mapped, so a stack overflow stops with
  `cpu exception 0x0E` instead of overwriting the program.
- **Output and exit.** `print` writes to COM1. `exit` writes QEMU's debug-exit
  port and then halts for good.
- **Memory.** The heap (`std::heap`, unchanged) and the frames come from one
  place: the largest free range in the boot loader's memory map, above the
  image and under 4 GiB. `take_frame()` gives a `Frame`, which owns 4 KiB.
  A frame cannot be copied or dropped without being given somewhere:
  forgetting one is a compile error.
- **Interrupts.** A CPU exception prints its number and exits with 2, on its
  own stack. The timer is the processor's own (the local APIC's), measured
  against the PIT with bounded patience or taken from CPUID's crystal, set
  in hertz, and it only counts: `tick_every`, `ticks`, `wait_for_interrupt`.
  No Evergreen code runs inside an interrupt. The two old interrupt
  controllers stay remapped and fully masked; devices come in by the IOAPIC.
- **The keyboard.** Its interrupt only queues: the gate reads the scancode
  into a ring of 256 and counts it, and `read_key()` in proven code drains
  the ring and gives ASCII. `check.sh` types h e l l o through QEMU's
  monitor and reads the word back over serial.
- **The screen.** Under UEFI the boot stub asks the firmware for its
  graphics output and records the framebuffer in the image; `screen()` gives
  it back as an `Option<Screen>` whose fact bounds every pixel, `paint`
  (proven) draws a `std::image` onto it through one trusted `pixel`, and
  without firmware there is honestly no screen. `check.sh` paints under
  OVMF and compares the serial transcript.
- **The console.** Every byte of `print` also lands on the screen: a console
  in proven code draws it with a public-domain 8 by 8 font carried in the
  image as data, two screen pixels per font dot, wrapping to the top when
  the bottom is reached. Without a screen it costs one flag.
- **The GPU.** `std::gpu` is the six-command interface — copy, fill,
  dispatch, barrier, signal, wait, over owned regions and open kernels —
  whose software executor pins the semantics every hardware tier must match
  (`tests/gpu`). On a Tiger Lake machine the display engine flips two
  GPU-mapped back buffers tear-free, and the blitter engine runs submitted
  commands: the OS wakes the GT, programs its cache tables, writes the GPU's
  own page tables as proven code — the system's first — builds the ring
  context the hardware expects, and submits through the execlists queue with
  a polled fence. Any other machine honestly reports no GPU and keeps the
  software executor.
- **Threads.** `std::thread::both` runs a pair. The task gets a new stack
  with its own heap at the top, begun by copying the caller's frame as
  Linux's clone does; switching is one operation that saves six registers,
  moves the stack and the heap base, and returns where the other left off.
  The one processor runs the pair in turn: the caller's own work first, then
  the task until it finishes. `std::sync::Mutex` works unchanged.

## The kernel

`std::kernel` is the core the operating system runs on: pure Evergreen, no
trusted lines, tested with real threads on Linux before it ever touches
metal. Files are shared memory with a length; eleven calls cover them —
open, close, seek, size, grow, read, write, make, spawn, shell, layer,
end. `End` is the kill switch: a parent ends a child and the whole subtree
dies by badge revocation — every warrant under it refuses on its next call,
its lanes stop taking posts, grants onto dead lanes refuse, and answers
nobody can collect are recycled when they arrive. Budgets are one rule
too: a user spends what its parent allots. A spawn carries an allowance —
bytes, children, lanes, each at most the parent's own — and every use
charges the whole ancestor chain, so a subtree can never outgrow what its
root was given and a fork bomb dies at whichever ancestor runs out. Bytes
charge the file's creator — and only the creator may change a file's
footprint, so nobody can spend another's allowance — shrinking refunds
them, and ending a subtree refunds its heads and answers its stranded
callers with a refusal. Offsets and paths are bounded, call work is
bounded, answer slots carry generations like descriptors, and a seized
latch comes back as a `Grip` that only `release` can consume — abandoning
a lock is a compile error. Known debts, filed as asks: kernel allocation
panics instead of failing the one call (std wants a non-panicking reserve),
and `adopt` must become kernel-internal at the ring-3 boundary.
Identity is a `Warrant`: a move-only token holding an owned mark whose
address the kernel recorded when it was minted. Calls take the warrant, not
a user number, so identity cannot be copied, forged, or passed as an
argument; a spawn mints the child's warrant and the parent hands it to the
thread it starts. A descriptor carries a generation beside its slot, so a
descriptor used after its close refuses instead of touching whatever reused
the slot — the POSIX footgun, closed because no ABI demands it stay open.

Security is one rule: **a user sees what its parent configures it to see.**
A parent grants pieces of its own view into a child at any path: `Bound` (a
real directory, writable), `Shown` (the same, read-only — enforced at every
write and make, and a read-only view cannot be re-granted writable),
`Served` (a handler thread answers every call under that path: a VPN under
`net`, a window manager under `wm`), or `Hidden` (the path looks missing).
Nearest ancestor wins, then longest path, then latest grant, so a parent
can hide a tree and grant back one corner of it. A `Layer` is the same idea
at full depth: every call the child makes is served, so another operating
system's view of the world is a handler away. Handlers answer through
lanes, and lanes are owned: only the lane's maker may take its calls or
answer them, only the asker may collect an answer, every channel is
validated when it is installed — a grant may name a lane owned by the
installer or any of its descendants, which is how an init program wires one
child's service into another child's view — queues are bounded, and answer
slots are recycled. `examples/guards` is the adversarial suite: stealing calls,
forging answers, hiding, binding, read-only writes, and the escalation
attempts, each refused. One dispatch, single-threaded, runs in about 110
nanoseconds with the warrant and generation checks paid; what remains for
speed is a wake word instead of the client's polling wait.

## What is trusted

`grep trustme platforms/x86_64-pc` is the list. What matters is the amount of
trusted code, not the count of entries: nearly every entry is one to three
lines, a single instruction or register touch with a stated contract, and the
logic above every one of them is proven. By area:

- **The machine**: `serial_out`, `serial_in`, `exit`, `free_memory` (the
  boot loader's or the firmware's map is true), `reserve` and `take_frame`
  (memory nobody else holds), `pci_in`, `clock_register` (one CMOS register),
  `cpu_features`, `crystal`, `hardware_random`, `monotonic` (one instruction
  each).
- **Time**: `ticks`, `wait_for_interrupt`, `measured_second` and `tick_every`
  (the timer only increments a counter; the measurement ports are the PIT's).
- **Threads**: six small primitives under a proven `both` — a fresh heap,
  the heap base, a frame copied to begin, a switch, a leave, a merge — and
  `compare_and_swap` with `atomic_store`, the same two words as on Linux.
  The preemptive rota adds the tick gate's check-and-redirect, the
  trampoline and unwind that save and restore every register, `sti` once,
  and three one-line slot writers; the queue, priorities, alarms and the
  bailiff's policy are proven code above them.
- **The screen and the GPU**: `screen` and `pixel` behind the `Screen` fact
  with the `fits` lemma (one nonlinear step the prover will not carry),
  `gpu_in`/`gpu_out` and the translation-table pair bounded to the device's
  register window, `flush_span`, and `owned_words`/`owned_wide` with `fence_stores` (a
  reserved page is this array) under the blitter. The display and blitter
  drivers themselves — discovery, validation, the GPU's own page tables, the
  ring context, submission — are proven code over these.

Below them are raw operations no other code may call: port and memory-mapped
in and out, the platform's own words, and, waiting for their first caller,
loading the CPU's page tables (`mov cr3`) and forgetting one translation
(`invlpg`). Plus the boot bytes, as on Linux. Two tables of plain data are
carried with their provenance: the 8 by 8 console font (Hepper and Sondaar,
public domain) and the GPU cache-control values (register facts extracted
from the i915 driver's data tables, cross-checked against the processor
reference manuals).

## What comes next

1. **Page tables in Evergreen — done.** `Table` is the hardware's page of
   512 entries beside the frames it holds, and its fact says each entry maps
   nothing or exactly the frame it holds, at the address `address()` reads.
   Mapping moves the frame in — a second mapping is a move error — and each
   change is one `update` proving only its entry. Unmapping hands the frame
   back: frames that come back fell out of the same type. `examples/os`
   clones the live tree from `cr3`, grafts a proven leaf at five gibibytes,
   adopts the new space, and reads one value through both translations.
   Still open, both waiting on prover reach: the second W^X flavor in one
   fact (entry flags beyond the data form need non-constant or disjunctive
   terms) and a proven birth (repeat literals do not yet carry their
   contents, so `fresh_table` is trusted).
2. **Guard pages and runtime W^X.** Thread stacks want unmapped pages under
   them in spaces the OS now builds itself.
3. **More processors.** The IOAPIC for device lines, the other processors
   started by their own startup messages, one heap per processor through FS
   as on Linux. `std::sync::Mutex` already works on plain memory; waiting
   becomes a pause instead of a futex.
4. **A scheduler — preemptive.** `Rota` runs any number of chores over the
   same six trusted leaves as `both`: fixed priorities with the highest
   ready chore chosen at every scheduling point, `wait`/`wake` on a word,
   `snooze` on the timer, and a `Receipt` that must be joined — forgetting
   a chore is a compile error. The tick preempts for real: the timer gate
   redirects the interrupted chore into a trampoline that saves every
   register on its own stack and resumes the bailiff, a dedicated chore
   that rings due alarms and picks the next chore in proven code, so a
   chore that never yields still loses the processor within one tick.
   Preempted and cooperative chores resume through one shape, and `Still`
   holds a counter the gate honors — an unpreemptible region that cannot
   be left closed, because dropping the guard is what reopens it and
   forgetting it is a compile error. `examples/os` proves it: a spinner
   that never yields is preempted by an alarm that wakes a higher chore.
   A `Latch` carries priority inheritance: seizing a held latch lends the
   waiter's priority to the owner, so a middle chore cannot wedge between
   them — the Mars Pathfinder failure, refused by construction, and
   `examples/os` proves it with a hog that butts in and loses. What remains
   for realtime: per-user tick budgets, and the kernel's lock swapping onto
   the latch when the kernel reaches the metal. One sizing note for small
   machines: a chore costs its stack plus the heap's first chunk — the
   chunk is sized for machines where reserving is free, and an ask is filed
   to make it fit machines where reserving is real.
5. **Devices.** virtio over PCI, as QEMU offers them: block (a file system),
   network (`std::net`), GPU (`std::ui`'s software renderer straight to a
   screen). One trusted rule per device: a buffer given to the device belongs
   to it until the device hands it back.
6. **The laptop.** Everything it needs is in: UEFI boot, the painted screen,
   the console, the crystal clock, the keyboard. What remains is carrying
   the image there and watching.

## What "proven" means at each layer

| Layer | Status |
|---|---|
| Boot bytes, port contracts, `mov cr3` | trusted, listed above |
| Page tables, frames, device queues | proven facts, each write proving only its change |
| Heap, scheduler, locks | proven, as on Linux |
| Drivers | proven against their device's one trusted rule |
| Programs | the same Evergreen as on Linux |

The measure of the whole project is that the trusted list stays about this
short as the system grows.
