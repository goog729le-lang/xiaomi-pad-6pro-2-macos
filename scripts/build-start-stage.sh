#!/bin/sh
# Builds the start stage (firmware/StartStage) as the one binary scripts/start_image.py puts in front of a boot image's kernel:
#   scripts/build-start-stage.sh OUTPUT [more compiler flags]
# It needs clang, ld.lld and llvm-objcopy.
set -eu
here=$(cd "$(dirname "$0")/../firmware/StartStage" && pwd)
out=$1; shift
work=$(mktemp -d)
trap 'rm -r "$work"' EXIT
flags="--target=aarch64-none-elf -Os -ffreestanding -fPIE -fvisibility=hidden -fno-stack-protector -fno-asynchronous-unwind-tables -mgeneral-regs-only -mstrict-align -mbranch-protection=none -Wall -Wextra -Werror"
case "${LIUQIN_RAM_GB:-12}" in
  12|12gb|12GB) ;;
  8|8gb|8GB) flags="$flags -DLIUQIN_TOUCH_FW_TM" ;;
  *) echo "error: LIUQIN_RAM_GB must be 12 or 8 (got '${LIUQIN_RAM_GB:-}')" >&2; exit 2 ;;
esac
"${CLANG:-clang}" $flags -I "$here/../novatek" -c "$here/head.S" -o "$work/head.o"
"${CLANG:-clang}" $flags -std=gnu11 -I "$here/freestanding" "$@" -c "$here/start.c" -o "$work/start.o"
"${LLD:-ld.lld}" -pie --no-dynamic-linker -z notext -z norelro -T "$here/stage.ld" "$work/head.o" "$work/start.o" -o "$work/stage.elf"
"${OBJCOPY:-llvm-objcopy}" -O binary "$work/stage.elf" "$out"
