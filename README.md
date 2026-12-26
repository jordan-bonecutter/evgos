# evgos

An operating system written in [Evergreen](https://github.com/jordan-bonecutter/evergreen),
where everything above a short list of trusted primitives is proven.

Evergreen boots to an ordinary `fn main` on a PC with nothing under it. The
image is built entirely by the compiler: the segment table, the interrupt
table and the page tables are data in the file, filled in by no loop at boot.
Code cannot be written, nothing writable can run, address 0 and the page under
the stack are unmapped, and 4 KiB frames are owned values a program cannot
leak. The timer is the local APIC's, measured once against the PIT, and
`std::thread::both` runs a pair of tasks on their own stacks and heaps.

It boots three ways: as a multiboot image (QEMU's `-kernel`, or GRUB), under
UEFI firmware as a relocatable PE whose stub takes the firmware's memory map
and leaves boot services, and on a 150-line stand-in PC written on Linux's KVM
for machines with neither.

The trust ledger is the deliverable: `grep trustme platforms/x86_64-pc` is the
whole list of what is taken on faith, each one the smallest primitive with a
stated contract. Everything else is proven.

## Layout

- `platforms/x86_64-pc/` — the platform: boot, memory, interrupts, threads,
  and the UEFI narrowing in `uefi/`
- `examples/os/` — the program that boots, and `check.sh`, which runs it
  under QEMU, OVMF and the KVM stand-in
- `doc/OS.md` — the honest current state and what comes next

## Building

This tree is developed inside the Evergreen repository, where these paths
live beside the compiler and `std`. There,

```
./verify.sh
./examples/os/check.sh build/stage2
```

builds the compiler and boots the OS every way the machine allows.


## Building

evgos is its own repository; the Evergreen language is a pinned dependency.

```
export EVERGREEN_ROOT=/path/to/evergreen   # a checkout at EVERGREEN.pin's commit, with build/stage2
./verify.sh                                # links the language's modules in, builds and boots every example
```

`sync-links.sh` overlays the language's module directories with symlinks
(gitignored); when the compiler's repeated `--root` flag lands, the links go
away and two flags replace them. The OS's own modules — `std/kernel`,
`platforms/x86_64-pc`, the examples — always shadow the checkout.
