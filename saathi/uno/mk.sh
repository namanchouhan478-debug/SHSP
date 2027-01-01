set -e
A=/usr/share/arduino/hardware/arduino/avr;cd /home/claude/sapp/uno5;rm -f b/*.o;mkdir -p b
F="-mmcu=atmega328p -DF_CPU=16000000L -DARDUINO=10819 -DARDUINO_AVR_UNO -DARDUINO_ARCH_AVR -Os -w -ffunction-sections -fdata-sections -I$A/cores/arduino -I$A/variants/standard -I$A/libraries/Wire/src -I$A/libraries/Wire/src/utility"
(echo '#include <Arduino.h>';cat Saathi_Uno/Saathi_Uno.ino)>b/s.cpp
for f in b/s.cpp $A/cores/arduino/*.cpp $A/libraries/Wire/src/*.cpp;do avr-g++ $F -std=gnu++11 -fno-exceptions -fno-threadsafe-statics -c $f -o b/$(basename $f).o;done
for f in $A/cores/arduino/*.c $A/libraries/Wire/src/utility/*.c;do avr-gcc $F -std=gnu11 -c $f -o b/$(basename $f).o;done
avr-gcc -mmcu=atmega328p -x assembler-with-cpp $F -c $A/cores/arduino/wiring_pulse.S -o b/wp.o
avr-gcc -mmcu=atmega328p -Os -Wl,--gc-sections b/*.o -lm -o b/s.elf;avr-objcopy -O binary -R .eeprom b/s.elf b/uno.bin;avr-size b/s.elf
