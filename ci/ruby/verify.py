import gzip
import json
import re
from pathlib import Path
import struct
import sys

root = Path(sys.argv[1])
image = gzip.decompress((root / 'Image.gz').read_bytes())
assert image[56:60] == bytes.fromhex('41524d64')
for name in ('dtb', 'ruby.dtbo', 'overlay-check.dtb'):
    data = (root / name).read_bytes()
    magic, size, structoff, stringsoff, _, version, _, _, stringsize, structsize = struct.unpack_from('>10I', data)
    assert magic == 0xd00dfeed and size == len(data) and version == 17
    assert structoff + structsize <= size and stringsoff + stringsize <= size
table = (root / 'dtbo.img').read_bytes()
magic, total, hsize, esize, count, entryoff, pagesize, version = struct.unpack_from('>8I', table)
assert magic == 0xd7b7ab1e and total <= len(table) and count == 1 and pagesize == 2048
size, offset = struct.unpack_from('>II', table, entryoff)
assert table[offset:offset + size] == (root / 'ruby.dtbo').read_bytes()
config = (root / 'kernel.config').read_text().splitlines()
assert 'CONFIG_MACH_MT6877=y' in config
assert 'CONFIG_SECURITY_SELINUX_DEVELOP=y' in config
assert 'CONFIG_LOCALVERSION="-android16-gd40c72d8a311"' in config
assert '# CONFIG_LOCALVERSION_AUTO is not set' in config
release = re.search(rb'Linux version ([^ ]+) ', image)
assert release and release.group(1) == b'6.18.33-android16-gd40c72d8a311', 'unexpected kernel release string'
versions = ['Linux version ' + item.split(bytes(1))[0].decode(errors='replace') for item in image.split(b'Linux version ')[1:] if item[:1].isdigit()]
print(json.dumps({'arm64_image': 'PASS', 'device_trees': 'PASS', 'dtbo_table': 'PASS', 'ruby_config': 'PASS', 'kernel_versions': versions}, indent=2))
