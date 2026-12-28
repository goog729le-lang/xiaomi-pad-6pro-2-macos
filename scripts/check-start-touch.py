#!/usr/bin/env python3
# SPDX-License-Identifier: BSD-2-Clause-Patent
"""Host check of the start menu's touch screen (StartTouch.h) with a model of the controller behind the four pins: the real firmware file
arrives in it bit by bit, fingers are found where they are, and a key ends the loading at once. It needs cc."""
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
MENU = ROOT / 'firmware/StartStage'
sys.path.insert(0, str(ROOT / 'scripts'))
import liuqin_variant  # noqa: E402
FIRMWARE = (ROOT / 'firmware/novatek' /
            ('novatek_nt36532_m81_fw_tm.bin' if liuqin_variant.ram() == '8' else 'novatek_nt36532_m81_fw_csot.bin'))

TEST = r"""
#include <assert.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "StartTouch.h"
#include "StartMenu.h"

#include "Test/TouchModel.h"
static int busy_after = -1;
static unsigned ms, looks, busy;
static int tp_busy(unsigned wait) {ms += wait; ++looks; return busy = busy_after >= 0 && (int)looks > busy_after;}

static void power_on(void) {
	model_power_on();
	busy_after = -1; half_cycles = ms = looks = 0;
}
static void finger(const char *title, int count) {
	unsigned x = 0, y = 0;
	const int got = touch_finger(&x, &y);
	assert(got == (count > 0));
	const struct sm_state all = {.have = 7};
	if (got) printf("%s: %u %u on %d\n", title, x, y, sm_card(&all, x, y)); else printf("%s: nothing\n", title);
}
int main(int argc, char **argv) {
	assert(argc == 2);
	FILE *f = fopen(argv[1], "rb");
	static uint8_t file[1 << 20];
	const size_t size = fread(file, 1, sizeof file, f);
	fclose(f);

	power_on();
	assert(touch_begin(file, size) == 0 && !bus.bad && core[EVENTS + 0x60] == 0xa0);
	for (unsigned i = 0; i < touch.firmware.count; ++i) {
		const struct nvt_fw_partition *part = &touch.firmware.part[i];
		assert(!memcmp(core + part->sram_addr, file + part->bin_addr, part->size));
	}
	printf("loaded: %u kB on the bus, %u ms of waiting\n", half_cycles / 16 / 1000, ms);
	finger("no finger", 0);
	report(0, 1, 1, 1799 - 900, 720); finger("macOS", 1);          // the picture's x is the panel's row, its y counts from the panel's right edge
	report(0, 1, 2, 1799 - 1300, 1440); finger("Android", 1);
	report(0, 1, 2, 1799 - 600, 2160); finger("setup", 1);
	report(0, 1, 2, 0, 0); finger("a corner", 1);
	report(0, 1, 2, 1799, 2879); finger("the other", 1);
	report(0, 1, 3, 1799 - 900, 720); finger("lifted", 0);
	report(0, 0, 0, 0, 0); report(3, 4, 1, 1799 - 900, 1440); finger("another slot", 1);
	memset(core + EVENTS, 0x77, 60); finger("reset", 0);
	memset(core + EVENTS, 0xfd, 60); finger("watchdog", 0);

	power_on(); there = 0; assert(touch_begin(file, size) == 1); printf("no controller: given up after %u ms\n", ms);
	power_on(); assert(touch_begin(file, 100) == 2); puts("no firmware: given up");
	power_on(); silent = 1; assert(touch_begin(file, size) == 3); printf("firmware that never starts: given up after %u kB and %u ms\n", half_cycles / 16 / 1000, ms);
	power_on(); busy_after = 150; assert(touch_begin(file, size) != 0 && busy && !bus.bad); printf("a key while it loads: %u kB later\n", half_cycles / 16 / 1000);
	return 0;
}
"""

EXPECTED = """no finger: nothing
macOS: 720 900 on 0
Android: 1440 1300 on 1
setup: 2160 600 on 2
a corner: 0 1799 on 3
the other: 2879 0 on 3
lifted: nothing
another slot: 1440 900 on 1
reset: nothing
watchdog: nothing
"""


def main():
    with tempfile.TemporaryDirectory() as name:
        folder = Path(name)
        (folder / 'test.c').write_text(TEST)
        subprocess.run(['cc', '-std=gnu11', '-O1', '-g', '-Wall', '-Wextra', '-Werror', '-Wno-unused-const-variable', '-fsanitize=address,undefined',
                        '-I', str(MENU), 'test.c', '-o', 'test'], cwd=folder, check=True)
        done = subprocess.run(['./test', str(FIRMWARE)], cwd=folder, capture_output=True, text=True, timeout=60)
    print(done.stdout + done.stderr[-2000:], end='')
    if done.returncode or EXPECTED not in done.stdout:
        raise SystemExit(f'expected among it:\n{EXPECTED}')
    print("the start menu's touch screen gets its firmware and reports fingers")


if __name__ == '__main__':
    main()
