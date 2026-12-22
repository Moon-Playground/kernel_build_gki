#!/usr/bin/env python3
"""Sort built kernel modules into their partition directories."""

import json
import shutil
import sys
from pathlib import Path

tmp_DIR = Path(sys.argv[1])
MODULES_JSON = Path("modules.json")


def main() -> None:
    modules = json.loads(MODULES_JSON.read_text())

    # Modules that belong to the dlkm partitions are moved out of tmp.
    for partition in ("system_dlkm", "vendor_dlkm"):
        dest = Path("tmp") / partition
        dest.mkdir(parents=True, exist_ok=True)
        for name in modules.get(partition, []):
            src = tmp_DIR / name
            if src.is_file():
                shutil.move(src, dest)

    # Ramdisk list, no duplicates, order preserved.
    ramdisk_modules = list(dict.fromkeys(modules.get("vendor_ramdisk", [])))

    ramdisk_dir = Path("tmp/vendor_ramdisk")
    ramdisk_dir.mkdir(parents=True, exist_ok=True)
    for name in ramdisk_modules:
        if (src := tmp_DIR / name).is_file():
            shutil.move(src, ramdisk_dir)
        elif (src := Path("tmp/system_dlkm") / name).is_file():
            shutil.copy(src, ramdisk_dir)
        elif (src := Path("tmp/vendor_dlkm") / name).is_file():
            shutil.copy(src, ramdisk_dir)
        else:
            print(f"Missing: {name}")

    # Anything left over goes to misc.
    misc_dir = Path("tmp/misc")
    misc_dir.mkdir(exist_ok=True)
    for ko in list(tmp_DIR.glob("*.ko")):
        shutil.move(ko, misc_dir)


if __name__ == "__main__":
    main()
