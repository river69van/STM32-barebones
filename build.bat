@echo off
REM ==========================================================================
REM Build script for STM32F401RCT6 (arm-none-eabi-gcc), Windows version
REM
REM Expected project layout (run this script from the project root):
REM
REM   project\
REM     build.bat
REM     src\        your .c files (main.c, system_stm32f4xx.c, ...)
REM     inc\        your own headers
REM     startup\    startup_stm32f401xc.s
REM     linker\     STM32F401RCTx_FLASH.ld
REM     cmsis\      CMSIS headers (Include\ and Device\ST\STM32F4xx\Include\)
REM     build\      created by this script (objects, .elf, .bin, .hex, .map)
REM
REM Usage:
REM   build.bat                     build everything
REM   build.bat clean               remove the build directory
REM   build.bat flash               build, then flash over USB-to-TTL
REM   build.bat flash -p COM5       flash using serial port COM5
REM   build.bat flash -p COM5 -b 57600
REM
REM   Options:
REM     -p, --port <name>   serial port, default COM3 (or the PORT variable)
REM     -b, --baud <rate>   baud rate, default 115200 (or the BAUD variable)
REM ==========================================================================
setlocal EnableExtensions EnableDelayedExpansion

REM ---------------------------------------------------- argument parsing ---
set "ACTION=build"

:parse
if "%~1"=="" goto :parsed
if /i "%~1"=="clean" (
    set "ACTION=clean"
    shift
    goto :parse
)
if /i "%~1"=="flash" (
    set "ACTION=flash"
    shift
    goto :parse
)
if /i "%~1"=="-p" goto :opt_port
if /i "%~1"=="--port" goto :opt_port
if /i "%~1"=="-b" goto :opt_baud
if /i "%~1"=="--baud" goto :opt_baud
echo Error: unknown argument: %~1
echo Usage: build.bat [clean] [flash] [-p PORT] [-b BAUD]
exit /b 1

:opt_port
if "%~2"=="" (
    echo Error: %~1 needs a value, for example: %~1 COM5
    exit /b 1
)
set "PORT=%~2"
shift
shift
goto :parse

:opt_baud
if "%~2"=="" (
    echo Error: %~1 needs a value, for example: %~1 57600
    exit /b 1
)
set "BAUD=%~2"
shift
shift
goto :parse

:parsed

REM ------------------------------------------------------------- settings ---
set "TARGET=firmware"
set "CHIP_DEFINE=STM32F401xx"

set "SRC_DIR=src"
set "INC_DIR=inc"
set "STARTUP_DIR=startup"
set "LINKER_DIR=linker"
set "CMSIS_DIR=cmsis"
set "BUILD_DIR=build"
set "OBJ_DIR=%BUILD_DIR%\obj"

set "STARTUP_FILE=%STARTUP_DIR%\startup_stm32f401xc.s"
set "LINKER_SCRIPT=%LINKER_DIR%\STM32F401RCTx_FLASH.ld"

REM Toolchain
set "PREFIX=arm-none-eabi-"
set "CC=%PREFIX%gcc"
set "OBJCOPY=%PREFIX%objcopy"
set "SIZE=%PREFIX%size"

REM Set USE_FPU=0 to build without the hardware FPU (software float)
set "USE_FPU=1"
set "OPT=-Og"
set "DEBUG=-g3"

REM --------------------------------------------------------------- flags ---
set "CPU=-mcpu=cortex-m4 -mthumb"
if "%USE_FPU%"=="1" (
    set "FPU=-mfpu=fpv4-sp-d16 -mfloat-abi=hard"
) else (
    set "FPU=-mfloat-abi=soft"
)

set "INCLUDES=-I%INC_DIR% -I%CMSIS_DIR%\Include -I%CMSIS_DIR%\Device\ST\STM32F4xx\Include"

set "CFLAGS=%CPU% %FPU% %OPT% %DEBUG% -std=gnu11 -D%CHIP_DEFINE% %INCLUDES% -Wall -Wextra -ffunction-sections -fdata-sections"
set "ASFLAGS=%CPU% %FPU% %DEBUG% -x assembler-with-cpp"
set "LDFLAGS=%CPU% %FPU% -T%LINKER_SCRIPT% --specs=nano.specs --specs=nosys.specs -Wl,-Map=%BUILD_DIR%\%TARGET%.map -Wl,--gc-sections -Wl,--print-memory-usage"

REM ------------------------------------------------------------ commands ---
if "%ACTION%"=="clean" (
    if exist "%BUILD_DIR%" rmdir /s /q "%BUILD_DIR%"
    echo Cleaned %BUILD_DIR%\
    exit /b 0
)

REM Check the toolchain and required files exist
where %CC% >nul 2>&1
if errorlevel 1 (
    echo Error: %CC% not found in PATH. Install the GNU Arm Embedded toolchain.
    exit /b 1
)
for %%F in ("%STARTUP_FILE%" "%LINKER_SCRIPT%") do (
    if not exist "%%~F" (
        echo Error: missing file: %%~F
        exit /b 1
    )
)
if not exist "%SRC_DIR%\" (
    echo Error: missing directory: %SRC_DIR%\
    exit /b 1
)

if not exist "%OBJ_DIR%" mkdir "%OBJ_DIR%"
del /q "%OBJ_DIR%\*.o" >nul 2>&1

REM Assemble the startup file
echo [AS]  %STARTUP_FILE%
%CC% %ASFLAGS% -c "%STARTUP_FILE%" -o "%OBJ_DIR%\startup.o"
if errorlevel 1 goto :fail
set OBJECTS="%OBJ_DIR%\startup.o"

REM Compile every .c file in src\
set "FOUND=0"
for %%F in ("%SRC_DIR%\*.c") do (
    set "FOUND=1"
    echo [CC]  %%F
    %CC% %CFLAGS% -c "%%F" -o "%OBJ_DIR%\%%~nF.o"
    if errorlevel 1 goto :fail
    set OBJECTS=!OBJECTS! "%OBJ_DIR%\%%~nF.o"
)
if "%FOUND%"=="0" (
    echo Error: no .c files found in %SRC_DIR%\
    exit /b 1
)

REM Link
echo [LD]  %BUILD_DIR%\%TARGET%.elf
%CC% !OBJECTS! %LDFLAGS% -o "%BUILD_DIR%\%TARGET%.elf"
if errorlevel 1 goto :fail

REM Create flashable images
%OBJCOPY% -O ihex   "%BUILD_DIR%\%TARGET%.elf" "%BUILD_DIR%\%TARGET%.hex"
if errorlevel 1 goto :fail
%OBJCOPY% -O binary "%BUILD_DIR%\%TARGET%.elf" "%BUILD_DIR%\%TARGET%.bin"
if errorlevel 1 goto :fail

echo.
%SIZE% "%BUILD_DIR%\%TARGET%.elf"
echo.
echo Build complete: %BUILD_DIR%\%TARGET%.elf, .hex and .bin

if "%ACTION%"=="flash" goto :flash
exit /b 0

REM ---------------------------------------------- optional flash step -----
REM USB-to-TTL upload through the STM32 UART bootloader
:flash
if not defined PORT set "PORT=COM3"
if not defined BAUD set "BAUD=115200"

where stm32flash >nul 2>&1
if errorlevel 1 (
    echo Error: stm32flash not found in PATH. Download it and add it to PATH.
    exit /b 1
)
mode %PORT% >nul 2>&1
if errorlevel 1 (
    echo Error: %PORT% not found. Check Device Manager for the COM port number.
    exit /b 1
)

echo Make sure BOOT0 is HIGH and the board was reset before flashing.
stm32flash -b %BAUD% -w "%BUILD_DIR%\%TARGET%.bin" -v -g 0x08000000 %PORT%
if errorlevel 1 goto :fail
echo Flashed. Set BOOT0 back to LOW and press reset to run from flash.
exit /b 0

:fail
echo.
echo Failed.
exit /b 1