# STM32F401xx bare-metal template

A minimal bare-metal project for the **STM32F401RCT6** (and other F401xB/C/D/E parts). It builds with `arm-none-eabi-gcc` and no IDE, and it can be flashed through the chip's built-in UART bootloader with an ordinary USB-to-TTL adapter, so no ST-Link is needed.

The included `main.c` blinks the LED on **PC13**.


## Requirements

- GNU Arm Embedded toolchain (`arm-none-eabi-gcc`) on your `PATH`
- A USB-to-TTL adapter (CH340, CP210x, FTDI, etc.)
- [`stm32flash`](https://sourceforge.net/projects/stm32flash/) for uploading

bash file param:

    baud = 115200
    port = /dev/ttyUSB0

batch file param:

    change dynamically with flags:
    e.g.
    build.bat flash -p COM5       
    build.bat flash -p COM5 -b 57600

checker.sh to verivy the compiled files note that the build script a build folder will appear and the compiled fiels will reside inside.



ps: batch file not tested 