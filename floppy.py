"""Restore the pre-BPB PC DOS 1.00 disk, including its original boot sector."""
import hashlib
import json
from pathlib import Path
import struct
import sys

source = json.loads(Path(sys.argv[1]).read_bytes())
disk = bytearray()
for cylinder in source['diskData']:
    for sector in cylinder[0]:
        words = sector['d']
        # PCjs elides runs of the final dword at the end of a sector.
        disk.extend(struct.pack('<128i', *(words + words[-1:] * (128 - len(words)))))

# PCjs adds a synthetic FAT parameter block. Undo it before booting.
offset, *original = json.loads(source['imageInfo']['bootSector'])
disk[offset:offset + len(original)] = bytes(original)
if hashlib.sha256(disk).hexdigest() != 'f93c8d8c659523b94c0ac31ebe1f65f6ca8902ac47a623eeb3842a90d5eea222':
    sys.exit('unexpected PC DOS 1.00 disk image')
Path(sys.argv[2]).write_bytes(disk)
