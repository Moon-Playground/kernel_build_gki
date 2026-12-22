#!/bin/bash

function parse_parameters() {
    while (($#)); do
        case $1 in
            help | init | sync | lrng | bbrv3 | ssg | ntsync | ksu | defconfig | clean_dirty | kernel | prepare_artifacts | anykernel | dtbo | dlkm | vboot | misc_modules | release ) action=$1 ;;
            *) exit 33 ;;
        esac
        shift
    done
}

function do_init(){
    mkdir -p "$GITHUB_WORKSPACE/kernel"
	cd "$GITHUB_WORKSPACE/kernel"
    repo init -u "$MANIFEST_REPO" -b "$MANIFEST_BRANCH" --depth=1
}

function do_sync(){
    cd "$GITHUB_WORKSPACE/kernel"
    repo sync -c --no-clone-bundle --no-tags -j4
}

function do_lrng(){
	git -C kernel/kernel-6.6 apply "$GITHUB_WORKSPACE"/patches/lrng/*.patch || return 1
}

function do_bbrv3(){
	git -C kernel/kernel-6.6 apply "$GITHUB_WORKSPACE"/patches/bbrv3/*.patch || return 1
}

function do_ssg(){
	git -C kernel/kernel-6.6 apply "$GITHUB_WORKSPACE"/patches/ssg/*.patch || return 1
}

function do_ntsync(){
	git -C kernel/kernel-6.6 apply "$GITHUB_WORKSPACE"/patches/ntsync/*.patch || return 1
}

function do_ksu(){
	cd "$GITHUB_WORKSPACE/kernel/kernel-6.6"
    git apply "$GITHUB_WORKSPACE"/patches/bakasu/*.patch || return 1
    curl -LSs "https://raw.githubusercontent.com/Baka-SU/BakaSU/main/kernel/setup.sh" | bash
    KSU_REAL="$GITHUB_WORKSPACE/kernel/kernel-6.6/KernelSU/kernel"
    sed -i 's|^LOCAL_GIT_EXISTS := .*|LOCAL_GIT_EXISTS := 1|' "$KSU_REAL/Kbuild"
    sed -i 's|cd $(KSU_SRC);|cd '"$KSU_REAL"';|g' "$KSU_REAL/Kbuild"

    # fail fast if the edit didn't land
    grep -n 'LOCAL_GIT_EXISTS :=\|cd /home' "$KSU_REAL/Kbuild"
    test -e "$KSU_REAL/../.git"
}

function do_defconfig(){
	P=kernel/kernel_device_modules-6.6
    F=$P/mayuri.fragment
    echo "CONFIG_KSU=y" > $F
    echo "# CONFIG_KSU_TRACEPOINT_HOOK is not set" >> $F
    echo "CONFIG_KSU_MANUAL_HOOK=y" >> $F
    echo "CONFIG_TCP_CONG_BBR3=y" >> $F
    echo "CONFIG_DEFAULT_BBR3=y" >> $F
    echo 'CONFIG_DEFAULT_TCP_CONG="bbr3"' >> $F
    echo "CONFIG_MQ_IOSCHED_SSG=y" >> $F
    echo "CONFIG_MQ_IOSCHED_SSG_CGROUP=y" >> $F
    echo "CONFIG_NTSYNC=y" >> $F
    echo 'exports_files(["mayuri.fragment"], visibility = ["//visibility:public"])' >> $P/BUILD.bazel
    sed -i 's|--noenable_bzlmod \\|--noenable_bzlmod --defconfig_fragment=//kernel_device_modules-6.6:mayuri.fragment \\|' $P/build.sh
    grep -n "defconfig_fragment" $P/build.sh

    sed -i 's|strip_modules = False,|strip_modules = True,|g' "$GITHUB_WORKSPACE"/kernel/build/bazel_mgk_rules/mgk.bzl
}

function do_clean_dirty(){
	sed -i 's/echo -n -dirty/true/' "$GITHUB_WORKSPACE/kernel/build/kernel/kleaf/workspace_status_stamp.py"
    sed -i 's/-maybe-dirty//' "$GITHUB_WORKSPACE/kernel/build/kernel/kleaf/impl/stamp.bzl"
    sed -i "s/printf '%s' -dirty/true/" "$GITHUB_WORKSPACE/kernel/kernel-6.6/scripts/setlocalversion"
    sed -i 's/-dirty//' "$GITHUB_WORKSPACE/kernel/kernel-6.6/KernelSU/kernel/Kbuild"
}

function do_kernel(){
	cd "$GITHUB_WORKSPACE/kernel"
    ./build_"$DEVICE".sh
}

function do_anykernel(){
	cp "$GITHUB_WORKSPACE"/kernel/out/"$DEVICE"/dist/Image.gz "$GITHUB_WORKSPACE"/anykernel/Image.gz
	cd "$GITHUB_WORKSPACE"/anykernel
	zip -r "$GITHUB_WORKSPACE"/dist/"$GITHUB_RUN_ID"-Mayuri-kernel-gale-6.6.zip .
}

function do_dtbo(){
	./repacker/unpack_dtbo.sh "$GITHUB_WORKSPACE"/kernel/out/"$DEVICE"/dist/dtbo.img "$GITHUB_WORKSPACE"/work/dtbo
	cp "$GITHUB_WORKSPACE"/configs/dtbo/* "$GITHUB_WORKSPACE"/work/dtbo/
	./repacker/repack_dtbo.sh "$GITHUB_WORKSPACE"/dist/dtbo.img "$GITHUB_WORKSPACE"/work/dtbo
}

function do_dlkm(){
	cp -r "$GITHUB_WORKSPACE"/configs/system_dlkm "$GITHUB_WORKSPACE"/work/system_dlkm
	cp "$GITHUB_WORKSPACE"/tmp/system_dlkm/*.ko "$GITHUB_WORKSPACE"/work/system_dlkm/root/lib/modules/
	./repacker/repack_dlkm.sh "$GITHUB_WORKSPACE"/dist/system_dlkm.img "$GITHUB_WORKSPACE"/work/system_dlkm
	cp -r "$GITHUB_WORKSPACE"/configs/vendor_dlkm "$GITHUB_WORKSPACE"/work/vendor_dlkm
	cp "$GITHUB_WORKSPACE"/tmp/vendor_dlkm/*.ko "$GITHUB_WORKSPACE"/work/vendor_dlkm/root/lib/modules/
	./repacker/repack_dlkm.sh "$GITHUB_WORKSPACE"/dist/vendor_dlkm.img "$GITHUB_WORKSPACE"/work/vendor_dlkm
}

function do_vboot(){
	wget -Otwrp.img "$TWRP_LINK"
	./repacker/unpack_vendor_ramdisk.sh twrp.img "$GITHUB_WORKSPACE"/work/vendor_ramdisk
	rm "$GITHUB_WORKSPACE"/work/vendor_ramdisk/ramdisk_root/lib/modules/*
	cp "$GITHUB_WORKSPACE"/tmp/vendor_ramdisk/*.ko "$GITHUB_WORKSPACE"/work/vendor_ramdisk/ramdisk_root/lib/modules/
	cp "$GITHUB_WORKSPACE"/kernel/out/"$DEVICE"/dist/gale.dtb "$GITHUB_WORKSPACE"/work/vendor_ramdisk/extracted_img/dtb
	cp -r configs/vendor_boot/* "$GITHUB_WORKSPACE"/work/vendor_ramdisk/
	./repacker/repack_vendor_ramdisk.sh "$GITHUB_WORKSPACE"/dist/vendor_boot.img "$GITHUB_WORKSPACE"/work/vendor_ramdisk
}

function do_misc_modules(){
	cd "$GITHUB_WORKSPACE"/tmp
	rm -rf vendor_dlkm vendor_ramdisk
	zip -r "$GITHUB_WORKSPACE"/dist/misc_modules.zip .
}

function do_release() {
	local RELEASE_DEVICE="${RELEASE_DEVICE:-gale}"
	local TAG="$RELEASE_DEVICE-$GITHUB_RUN_ID"
	local REPO="$GITHUB_REPOSITORY"
	local DEVICE_TITLE="${RELEASE_DEVICE^}"
	local BUILD_DATE
	BUILD_DATE=$(TZ=UTC date +%Y%m%d)
	local TITLE="$DEVICE_TITLE ($BUILD_DATE) ($GITHUB_RUN_ID)"
	local NOTES="Automated kernel build for $DEVICE_TITLE (Run #$GITHUB_RUN_ID)."

	PRERELEASE_FLAG=""
	if echo "${GITHUB_REF_NAME:-}" | grep -qiE '(dev|experimental)'; then
		echo "Branch '${GITHUB_REF_NAME}' matched dev/experimental — marking as pre-release."
		PRERELEASE_FLAG="--prerelease"
	fi

	FIRST_ASSET=true
	for file in "$(pwd)"/dist/* ; do
		if [[ "$file" == *.zip ]] || [[ "$file" == *.img ]]; then
			ASSET="$file"
			BASENAME="$(basename "$file")"
			if gh release view "$TAG" --repo "$REPO" &>/dev/null; then
				echo "Release $TAG exists, uploading $BASENAME..."
				gh release upload "$TAG" "$ASSET" --repo "$REPO" --clobber
			else
				if [[ "$FIRST_ASSET" == true ]]; then
					echo "Creating release $TAG and uploading $BASENAME..."
					gh release create "$TAG" "$ASSET" \
						--title "$TITLE" \
						--notes "$NOTES" \
						--target "$GITHUB_REF_NAME" \
						--repo "$REPO" \
						$PRERELEASE_FLAG || gh release upload "$TAG" "$ASSET" --repo "$REPO" --clobber || { echo "Release creation/upload failed!"; exit 1; }
					FIRST_ASSET=false
				else
					echo "Uploading $BASENAME to existing release..."
					gh release upload "$TAG" "$ASSET" --repo "$REPO" --clobber || { echo "Upload failed!"; exit 1; }
				fi
			fi
		fi
	done
	echo "Released successfully."
	echo "https://github.com/$REPO/releases/tag/$TAG"
}

function do_prepare_artifacts(){
	python "$GITHUB_WORKSPACE/sort.py" "$GITHUB_WORKSPACE/kernel/out/$DEVICE/dist"
}

function do_help() {
    echo "Usage: $0 <command>"
    echo
    echo "Available commands:"
    echo "  kernel     - Compile  kernel sources"
    echo "  anykernel  - Package kernel with AnyKernel installer"
    echo "  release    - Release all kernel artifacts to github"
    echo
    echo "Example:"
    echo "  $0 kernel   # Compile the kernel"
}

parse_parameters "$@"
do_"${action:=help}"
