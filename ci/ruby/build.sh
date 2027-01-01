#!/usr/bin/env bash
set -Eeuo pipefail
mkdir -p dist
exec > >(tee -a dist/build.log) 2>&1
task_workspace="$PWD"
kernel_dir="$task_workspace/kernel-src"
out_dir="$task_workspace/kernel-out"

fetch_pinned() {
  local repo="$1" revision="$2" destination="$3"
  git init -q "$destination"
  git -C "$destination" remote add origin "$repo"
  git -C "$destination" -c protocol.version=2 fetch --depth 1 origin "$revision"
  git -C "$destination" checkout --detach FETCH_HEAD
  test "$(git -C "$destination" rev-parse HEAD)" = "$revision"
}

trap 'result=$?; test ! -f "$out_dir/.config" || cp "$out_dir/.config" "$task_workspace/dist/kernel.config"; df -h "$task_workspace"; exit "$result"' EXIT
fetch_pinned https://github.com/Sujalnangla/android_kernel_xiaomi_mt6877_6.18.git "$KERNEL_COMMIT" "$kernel_dir"
fetch_pinned https://gitlab.com/DR-KernelArchive/clang/r563880.git "$CLANG_COMMIT" "$task_workspace/clang"
fetch_pinned https://android.googlesource.com/platform/system/libufdt "$LIBUFDT_COMMIT" "$task_workspace/libufdt"
git -C "$kernel_dir" apply --check "$task_workspace/ci/ruby/log-store-dram.patch"
git -C "$kernel_dir" apply "$task_workspace/ci/ruby/log-store-dram.patch"
git -C "$kernel_dir" apply --check "$task_workspace/ci/ruby/task-turbo-pi.patch"
git -C "$kernel_dir" apply "$task_workspace/ci/ruby/task-turbo-pi.patch"
if [[ "$ROOT_IMPL" == sukisu ]]; then
  fetch_pinned https://github.com/SukiSU-Nova/SukiSU-Nova.git "$SUKISU_COMMIT" "$kernel_dir/KernelSU"
fi
python3 ci/ruby/prepare.py "$kernel_dir" "$ROOT_IMPL"
cp ci/ruby/firmware/manifest.json dist/firmware-manifest.json
export PATH="$task_workspace/clang/bin:$PATH"
export KBUILD_BUILD_USER=ruby-builder
export KBUILD_BUILD_HOST=github-actions
export KBUILD_BUILD_TIMESTAMP="$(git -C "$kernel_dir" show -s --format=%cD HEAD)"
clang --version
args=(O="$out_dir" ARCH=arm64 LLVM=1 LLVM_IAS=1 LOCALVERSION= CROSS_COMPILE=aarch64-linux-gnu- CROSS_COMPILE_COMPAT=arm-linux-gnueabi-)
local_version="-android16-g${KERNEL_COMMIT:0:12}"
expected_release="6.18.33${local_version}"
make -C "$kernel_dir" "${args[@]}" ruby_defconfig
"$kernel_dir/scripts/config" --file "$out_dir/.config" --disable LOCALVERSION_AUTO --set-str LOCALVERSION "$local_version" --disable DEBUG_INFO --disable DEBUG_INFO_DWARF5 --disable DEBUG_INFO_COMPRESSED_ZSTD --enable DEBUG_INFO_NONE --enable SECURITY_SELINUX --enable SECURITY_SELINUX_DEVELOP --enable PSTORE --enable PSTORE_RAM --enable PSTORE_CONSOLE --enable PSTORE_PMSG --enable IKCONFIG --enable IKCONFIG_PROC --enable HEADERS_INSTALL
if [[ "$ROOT_IMPL" == sukisu ]]; then
  "$kernel_dir/scripts/config" --file "$out_dir/.config" --enable KSU --enable KSU_MANUAL_SU --disable KSU_DEBUG --disable KPM
fi
make -C "$kernel_dir" "${args[@]}" olddefconfig
grep -qx CONFIG_SECURITY_SELINUX_DEVELOP=y "$out_dir/.config"
if [[ "$ROOT_IMPL" == sukisu ]]; then grep -qx CONFIG_KSU=y "$out_dir/.config"; fi
make -C "$kernel_dir" "${args[@]}" headers_install
make -C "$kernel_dir" "${args[@]}" -j"$(nproc)" Image.gz mediatek/mt6877.dtb mediatek/ruby.dtbo
release="$(cat "$out_dir/include/config/kernel.release")"
printf 'Built kernel release: %s\n' "$release"
test "$release" = "$expected_release"
cp "$out_dir/arch/arm64/boot/dts/mediatek/ruby.dtbo" dist/ruby.dtbo
python3 "$task_workspace/libufdt/utils/src/mkdtboimg.py" create "$task_workspace/dist/dtbo.img" --page_size=2048 "$task_workspace/dist/ruby.dtbo"
cp "$out_dir/arch/arm64/boot/Image.gz" dist/
cp "$out_dir/arch/arm64/boot/dts/mediatek/mt6877.dtb" dist/dtb
cp "$out_dir/.config" dist/kernel.config
cp "$out_dir/System.map" dist/
fdtoverlay -i dist/dtb -o dist/overlay-check.dtb dist/ruby.dtbo
dtc -I dtb -O dts -o dist/combined.dts dist/overlay-check.dtb 2>dist/dtc-validation.log
python3 ci/ruby/verify.py dist
git -C "$kernel_dir" diff --binary >dist/source-changes.patch
python3 - <<'PY'
import json, os, pathlib
pathlib.Path('dist/build-info.json').write_text(json.dumps({key: os.environ.get(key) for key in ('KERNEL_COMMIT', 'SUKISU_COMMIT', 'CLANG_COMMIT', 'LIBUFDT_COMMIT', 'ROOT_IMPL', 'GITHUB_RUN_ID', 'GITHUB_SHA')}, indent=2))
PY
(cd dist && sha256sum Image.gz dtb dtbo.img kernel.config >SHA256SUMS.txt)
echo 'Kernel compilation completed. Image.gz and dtb must be repacked with the HyperOS boot ramdisk. Use the supplied dtbo.img, compiled with this MT6877 base DTB. libfdt successfully applied the ruby overlay before artifact upload. No device boot test has been performed.' >dist/README.txt
