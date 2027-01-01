from pathlib import Path
import hashlib
import json
import shutil
import sys

root = Path(sys.argv[1])
root_impl = sys.argv[2]
if root_impl not in ('sukisu', 'none'):
    raise SystemExit('Unexpected root implementation')
firmware = Path(__file__).resolve().parent / 'firmware'
manifest = json.loads((firmware / 'manifest.json').read_text())
for item in manifest['files']:
    name = item['name']
    assert Path(name).name == name
    payload = firmware / name
    assert payload.stat().st_size == item['size']
    assert hashlib.sha256(payload.read_bytes()).hexdigest() == item['sha256']
    shutil.copyfile(payload, root / 'firmware' / name)
reference = manifest['reference']
assert hashlib.sha256((root / 'firmware' / reference['name']).read_bytes()).hexdigest() == reference['sha256']
config = (root / 'arch/arm64/configs/ruby_defconfig').read_text().splitlines()
required_firmware = next(line.split('=', 1)[1].strip(chr(34)).split() for line in config if line.startswith('CONFIG_EXTRA_FIRMWARE='))
assert all((root / 'firmware' / name).is_file() for name in required_firmware), 'Missing builtin firmware required by ruby_defconfig'
print('Verified all ' + str(len(required_firmware)) + ' builtin firmware files before compilation')
if root_impl == 'sukisu':
    (root / 'drivers/kernelsu').symlink_to('../KernelSU/kernel', target_is_directory=True)
    with (root / 'drivers/Makefile').open('a') as stream:
        stream.write(chr(10) + 'obj-$(CONFIG_KSU) += kernelsu/' + chr(10))
    with (root / 'drivers/Kconfig').open('a') as stream:
        stream.write(chr(10) + 'source "drivers/kernelsu/Kconfig"' + chr(10))
    kbuild = root / 'KernelSU/kernel/Kbuild'
    text = kbuild.read_text()
    old = '$(CURL_BIN) -s '
    text = text.replace(old, '$(CURL_BIN) --connect-timeout 5 --max-time 10 -s ')
    kbuild.write_text(text)

# The user requested a permissive diagnostic kernel. Keep SELinux enabled and
# the ROM policy intact, but prevent init from switching enforcement on.
selinux = root / 'security/selinux/include/security.h'
text = selinux.read_text()
old = 'WRITE_ONCE(selinux_state.enforcing, value);'
assert text.count(old) == 1, 'SELinux setter changed; review before patching'
text = text.replace(old, 'WRITE_ONCE(selinux_state.enforcing, false);')
selinux.write_text(text)
print('Configured ruby: root=' + root_impl + ', SELinux permissive, matching MT6877 base DTB + ruby DTBO')
