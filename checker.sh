#!/usr/bin/env bash
#
# Sanity checker for an STM32F401RCT6 firmware ELF built with build.sh.
#
# Usage:  ./verify.sh [path/to/firmware.elf]     (default: build/firmware.elf)
#
# Checks:
#   1. .isr_vector is at 0x08000000 and is 101 words (16 core + 85 IRQ slots)
#   2. Initial stack pointer = 0x20010000 (end of 64 KB RAM)
#   3. Reset vector = Reset_Handler address with the Thumb bit set
#   4. Required symbols exist
#   5. Flash use <= 256 KB and RAM use <= 64 KB

set -uo pipefail

ELF="${1:-build/firmware.elf}"
PREFIX="arm-none-eabi-"
OBJDUMP="${PREFIX}objdump"
OBJCOPY="${PREFIX}objcopy"
NM="${PREFIX}nm"
SIZE="${PREFIX}size"

FLASH_BASE=$((0x08000000))
FLASH_SIZE=$((256 * 1024))
RAM_BASE=$((0x20000000))
RAM_SIZE=$((64 * 1024))
VECTOR_BYTES=$((101 * 4))   # 16 core + 85 IRQ entries (0..84)

PASS=0
FAIL=0

pass() { echo "  [PASS] $1"; PASS=$((PASS + 1)); }
fail() { echo "  [FAIL] $1"; FAIL=$((FAIL + 1)); }

# Read a little-endian 32-bit word from a binary file at a byte offset
read_word() {
    local file="$1" offset="$2" b
    b=($(od -An -v -tx1 -j "$offset" -N 4 "$file"))
    echo $((16#${b[3]}${b[2]}${b[1]}${b[0]}))
}

# ------------------------------------------------------------- preflight ---
for tool in "$OBJDUMP" "$OBJCOPY" "$NM" "$SIZE"; do
    command -v "$tool" >/dev/null 2>&1 || { echo "Error: $tool not found in PATH" >&2; exit 1; }
done
[[ -f "$ELF" ]] || { echo "Error: $ELF not found (run ./build.sh first)" >&2; exit 1; }

echo "Verifying $ELF"
echo

# ------------------------------------------------- 1. vector table section ---
echo "Vector table section"
read -r vma vsize < <("$OBJDUMP" -h "$ELF" | awk '$2==".isr_vector" {print $4, $3}')
if [[ -z "${vma:-}" ]]; then
    fail ".isr_vector section not found (missing KEEP in the linker script?)"
else
    if (( 16#$vma == FLASH_BASE )); then
        pass ".isr_vector starts at 0x$vma"
    else
        fail ".isr_vector at 0x$vma, expected 0x08000000"
    fi
    if (( 16#$vsize == VECTOR_BYTES )); then
        pass ".isr_vector size is 0x$vsize (101 entries, ends with SPI4)"
    else
        fail ".isr_vector size is 0x$vsize, expected 0x$(printf '%x' $VECTOR_BYTES)"
    fi
fi

# ------------------------------------------------- 2/3. initial SP and reset ---
echo
echo "Vector table contents"
TMP="$(mktemp)"
trap 'rm -f "$TMP"' EXIT
"$OBJCOPY" -O binary -j .isr_vector "$ELF" "$TMP" 2>/dev/null

if [[ ! -s "$TMP" ]]; then
    fail "could not extract .isr_vector"
else
    sp=$(read_word "$TMP" 0)
    rv=$(read_word "$TMP" 4)
    expected_sp=$((RAM_BASE + RAM_SIZE))

    if (( sp == expected_sp )); then
        pass "initial SP = $(printf '0x%08X' $sp)"
    else
        fail "initial SP = $(printf '0x%08X' $sp), expected $(printf '0x%08X' $expected_sp)"
    fi

    reset_addr=$("$NM" "$ELF" | awk '$3=="Reset_Handler" {print $1}')
    if [[ -z "$reset_addr" ]]; then
        fail "Reset_Handler symbol not found"
    else
        reset_addr=$((16#$reset_addr))
        if (( rv == (reset_addr | 1) )); then
            pass "reset vector = $(printf '0x%08X' $rv) (Reset_Handler with Thumb bit)"
        elif (( rv == reset_addr )); then
            fail "reset vector has no Thumb bit set ($(printf '0x%08X' $rv)); CPU would fault"
        else
            fail "reset vector = $(printf '0x%08X' $rv), Reset_Handler = $(printf '0x%08X' $reset_addr)"
        fi
        if (( reset_addr >= FLASH_BASE && reset_addr < FLASH_BASE + FLASH_SIZE )); then
            pass "Reset_Handler is inside flash"
        else
            fail "Reset_Handler is outside flash"
        fi
    fi
fi

# --------------------------------------------------------- 4. symbols ---
echo
echo "Required symbols"
symbols="$("$NM" "$ELF")"
for sym in _estack _sidata _sdata _edata _sbss _ebss SystemInit main Reset_Handler; do
    if echo "$symbols" | awk -v s="$sym" '$3==s {found=1} END {exit !found}'; then
        pass "$sym"
    else
        fail "$sym is missing"
    fi
done

# --------------------------------------------------------- 5. memory use ---
echo
echo "Memory use"
read -r text data bss < <("$SIZE" "$ELF" | awk 'NR==2 {print $1, $2, $3}')
flash_used=$((text + data))
ram_used=$((data + bss))

if (( flash_used <= FLASH_SIZE )); then
    pass "flash: $flash_used of $FLASH_SIZE bytes ($((flash_used * 100 / FLASH_SIZE))%)"
else
    fail "flash: $flash_used bytes exceeds $FLASH_SIZE"
fi
if (( ram_used <= RAM_SIZE )); then
    pass "RAM:   $ram_used of $RAM_SIZE bytes ($((ram_used * 100 / RAM_SIZE))%) incl. heap/stack reserve"
else
    fail "RAM:   $ram_used bytes exceeds $RAM_SIZE"
fi

# ------------------------------------------------------------- summary ---
echo
echo "Result: $PASS passed, $FAIL failed"
(( FAIL == 0 ))