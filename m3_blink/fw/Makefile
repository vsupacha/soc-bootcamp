# Cortex-M3 firmware for Gowin EMPU (GW1NSR-4C)
PREFIX ?= arm-none-eabi-
CC      = $(PREFIX)gcc
OBJCOPY = $(PREFIX)objcopy
SIZE    = $(PREFIX)size

CFLAGS  = -mcpu=cortex-m3 -mthumb -Os -g -Wall -ffunction-sections -fdata-sections
LDFLAGS = -T gowin_m3.ld -nostartfiles -Wl,--gc-sections -Wl,-Map=blink.map --specs=nano.specs

SRCS = startup.c main.c

all: blink.bin

blink.elf: $(SRCS) gowin_m3.ld gowin_m3_min.h
	$(CC) $(CFLAGS) $(SRCS) $(LDFLAGS) -o $@
	$(SIZE) $@

blink.bin: blink.elf
	$(OBJCOPY) -O binary $< $@

clean:
	rm -f blink.elf blink.bin blink.map
