#!/usr/bin/env bash
#
# Build script for STM32F401RCT6 (arm-none-eabi-gcc)
#
# Expected project layout (run this script from the project root):
#
#   project/
#   ├── build.sh
#   ├── src/                 your .c files (main.c, system_stm32f4xx.c, ...)
#   ├── inc/                 your own headers (stm32f4xx_hal_conf.h, etc.)
#   ├── startup/             startup_stm32f401xc.s
#   ├── linker/              STM32F401RCTx_FLASH.ld
#   ├── cmsis/       CMSIS headers from STM32CubeF4:
#   │   ├── Include/                 (core_cm4.h, ...)
#   │   └── Device/ST/STM32F4xx/Include/   (stm32f4xx.h, stm32f401xc.h, ...)
#   └── build/               created by this script (objects, .elf, .bin, .hex, .map)
#
# Usage:
#   ./build.sh            build everything
#   ./build.sh clean      remove the build directory
#   ./build.sh flash      build, then flash with st-flash (if installed)

set -euo pipefail

# ---------------------------------------------------------------- settings --
TARGET="firmware"
CHIP_DEFINE="STM32F401xx"

SRC_DIR="src"
INC_DIR="inc"
STARTUP_DIR="startup"
LINKER_DIR="linker"
CMSIS_DIR="cmsis"
BUILD_DIR="build"
OBJ_DIR="${BUILD_DIR}/obj"

STARTUP_FILE="${STARTUP_DIR}/startup_stm32f401xc.s"
LINKER_SCRIPT="${LINKER_DIR}/STM32F401RCTx_FLASH.ld"

# Toolchain
PREFIX="arm-none-eabi-"
CC="${PREFIX}gcc"
OBJCOPY="${PREFIX}objcopy"
SIZE="${PREFIX}size"

# Set USE_FPU=0 to build without the hardware FPU (software float)
USE_FPU=1
OPT="-Og"          # use -O2 or -Os for release builds
DEBUG="-g3"

# ------------------------------------------------------------------ flags ---
CPU="-mcpu=cortex-m4 -mthumb"
if [[ "${USE_FPU}" == "1" ]]; then
    FPU="-mfpu=fpv4-sp-d16 -mfloat-abi=hard"
else
    FPU="-mfloat-abi=soft"
fi

INCLUDES=(
    "-I${INC_DIR}"
    "-I${CMSIS_DIR}/Include"
    "-I${CMSIS_DIR}/Device/ST/STM32F4xx/Include"
)

CFLAGS="${CPU} ${FPU} ${OPT} ${DEBUG} -std=gnu11 -D${CHIP_DEFINE} ${INCLUDES[*]} \
-Wall -Wextra -ffunction-sections -fdata-sections"

ASFLAGS="${CPU} ${FPU} ${DEBUG} -x assembler-with-cpp"

LDFLAGS="${CPU} ${FPU} -T${LINKER_SCRIPT} --specs=nano.specs --specs=nosys.specs \
-Wl,-Map=${BUILD_DIR}/${TARGET}.map -Wl,--gc-sections -Wl,--print-memory-usage"

# --------------------------------------------------------------- commands ---
if [[ "${1:-}" == "clean" ]]; then
    rm -rf "${BUILD_DIR}"
    echo "Cleaned ${BUILD_DIR}/"
    exit 0
fi

# Check the toolchain and required files exist
command -v "${CC}" >/dev/null 2>&1 || {
    echo "Error: ${CC} not found in PATH. Install the GNU Arm Embedded toolchain." >&2
    exit 1
}
for f in "${STARTUP_FILE}" "${LINKER_SCRIPT}"; do
    [[ -f "$f" ]] || { echo "Error: missing file: $f" >&2; exit 1; }
done
[[ -d "${SRC_DIR}" ]] || { echo "Error: missing directory: ${SRC_DIR}/" >&2; exit 1; }

mkdir -p "${OBJ_DIR}"
rm -f "${OBJ_DIR}"/*.o

OBJECTS=()

# Assemble the startup file
echo "[AS]  ${STARTUP_FILE}"
${CC} ${ASFLAGS} -c "${STARTUP_FILE}" -o "${OBJ_DIR}/startup.o"
OBJECTS+=("${OBJ_DIR}/startup.o")

# Compile every .c file under src/
shopt -s nullglob
C_FILES=("${SRC_DIR}"/*.c)
if [[ ${#C_FILES[@]} -eq 0 ]]; then
    echo "Error: no .c files found in ${SRC_DIR}/" >&2
    exit 1
fi

for src in "${C_FILES[@]}"; do
    obj="${OBJ_DIR}/$(basename "${src%.c}").o"
    echo "[CC]  ${src}"
    ${CC} ${CFLAGS} -c "${src}" -o "${obj}"
    OBJECTS+=("${obj}")
done

# Link
echo "[LD]  ${BUILD_DIR}/${TARGET}.elf"
${CC} "${OBJECTS[@]}" ${LDFLAGS} -o "${BUILD_DIR}/${TARGET}.elf"

# Create flashable images
${OBJCOPY} -O ihex   "${BUILD_DIR}/${TARGET}.elf" "${BUILD_DIR}/${TARGET}.hex"
${OBJCOPY} -O binary "${BUILD_DIR}/${TARGET}.elf" "${BUILD_DIR}/${TARGET}.bin"

echo
${SIZE} "${BUILD_DIR}/${TARGET}.elf"
echo
echo "Build complete: ${BUILD_DIR}/${TARGET}.{elf,hex,bin}"

# Optional flash step (USB-to-TTL, STM32 UART bootloader)
if [[ "${1:-}" == "flash" ]]; then
    PORT="${PORT:-/dev/ttyUSB0}"   # e.g. PORT=/dev/ttyUSB1 ./build.sh flash
    BAUD="${BAUD:-115200}"

    command -v stm32flash >/dev/null 2>&1 || {
        echo "Error: stm32flash not found (install it, e.g. 'sudo apt install stm32flash')." >&2
        exit 1
    }
    [[ -e "${PORT}" ]] || { echo "Error: ${PORT} not found." >&2; exit 1; }

    echo "Make sure BOOT0 is HIGH and the board was reset before flashing."
    stm32flash -b "${BAUD}" -w "${BUILD_DIR}/${TARGET}.bin" -v -g 0x08000000 "${PORT}"
    echo "Flashed. Set BOOT0 back to LOW and press reset to run from flash."
fi