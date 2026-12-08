#!/bin/bash
# $1=arm64
# $2=buster

function getd23debootstrap() {
    git clone https://github.com/deepin-community/debootstrap --depth=1
    cd debootstrap
    sudo apt build-dep . -y
    dpkg-buildpackage -b
    sudo apt install ../*.deb -y --allow-downgrades
    cd ..
    sudo cp deepin-archive-camel-keyring.gpg /etc/apt/trusted.gpg.d/deepin-archive-camel-keyring.gpg -rv
}
function useDebianPort() {
    sudo apt install debian-ports-archive-keyring -y
    sudo cp /usr/share/keyrings/debian-archive-keyring.gpg /usr/share/keyrings/debian-ports-archive-keyring.gpg -v
}
function useLoongnix() {
    sudo cp .github/workflows/loongnix-stable /usr/share/debootstrap/scripts/ -v
}
function useDeepin25() {
    sudo cp .github/workflows/crimson /usr/share/debootstrap/scripts/ -v
}

sudo apt update
sudo apt install debootstrap rename binfmt-support qemu-user qemu-user-static git zstd -y
ls /usr/bin/qemu-*
bottlePath=./system-bottle

# ROOTFS_BUILD=1：只做 debootstrap + 通用环境配置，然后打包 rootfs
# USE_PREBUILT_ROOTFS=1：跳过 debootstrap，直接从 ROOTFS_URL 下载解压预构建 rootfs
if [[ ${ROOTFS_BUILD:-0} == "1" ]]; then
    sudo rm -rf "$bottlePath"
    # 通用依赖由 configure-debian-rootfs.sh 用 apt 安装，避免 debootstrap --include 在 trixie 上留下断依赖
    baseInclude=git,ca-certificates,debian-archive-keyring,debian-ports-archive-keyring
else
    baseInclude=git,gcc,make,debian-ports-archive-keyring,debian-archive-keyring,g++,dpkg-dev,qtbase5-dev,ca-certificates,qt6-base-private-dev,qt6-base-dev
fi
if [[ ${USE_PREBUILT_ROOTFS:-0} == "1" || ${USE_PREBUILT_ROOTFS:-0} == "true" ]]; then
    if [[ -z ${ROOTFS_URL:-} ]]; then
        echo "ROOTFS_URL is required when USE_PREBUILT_ROOTFS is enabled"
        exit 1
    fi
    sudo rm -rf "$bottlePath"
    mkdir -p "$bottlePath"
    wget -q -O debian-rootfs.tar.zst "$ROOTFS_URL" || exit 1
    sudo tar --zstd -xpf debian-rootfs.tar.zst -C "$bottlePath" --numeric-owner || exit 1
else
if [[ $2 == "beige" ]]; then
    getd23debootstrap
else
    if [[ $1 == "loong64" ]] && [[ $2 != "loongnix-stable" ]]; then
        useDebianPort
    else
        useLoongnix
    fi
fi
if [[ $2 == "crimson" ]]; then
    useDeepin25
    sudo debootstrap --no-check-gpg --include=git,deepin-keyring,gcc,make,g++,dpkg-dev,qtbase5-dev,ca-certificates --arch=$1 $2 $bottlePath $5
else
    for i in {1..8};
    do
        sudo debootstrap --no-check-gpg --include=$baseInclude --arch=$1 $2 $bottlePath $5
        if [[ $? == 0 ]]; then
            break
        fi
        sleep 1
    done
fi

if [[ $2 == "crimson" ]]; then
    sudo sed -i "s/main/main commercial community/g" $bottlePath/etc/apt/sources.list
fi
#if [[ $? != 0 ]]; then
#    sudo debootstrap --foreign --include=git,gcc,make,debian-ports-archive-keyring,debian-archive-keyring,g++,dpkg-dev,qtbase5-dev,ca-certificates --arch=$1 $2 $bottlePath $5 
#fi
if [[ $? != 0 ]] && [[ $1 == loong64 ]] && [[ $2 != "loongnix" ]]; then
    sudo apt install squashfs-tools git -y
    wget https://github.com/GXDE-OS/GXDE/releases/download/resources/debian-base-loong64.squashfs
    sudo unsquashfs debian-base-loong64.squashfs
    sudo rm -rf $bottlePath/
    sudo mv squashfs-root $bottlePath -v
fi
fi

sudo bash .github/workflows/pardus-chroot $bottlePath
if [[ $8 == "backport" ]]; then
    sudo cp -rv .github/workflows/debian-backports.list $bottlePath/etc/apt/sources.list.d
    sudo mkdir -p $bottlePath/etc/apt/preferences.d/
    sudo cp -rv .github/workflows/90bookworm-backports $bottlePath/etc/apt/preferences.d/
    echo "deb [trusted=true] https://repo1.gxde.top/gxde-os/tianlu-bpo ./" >> $bottlePath/etc/apt/sources.list.d/gxde-os-bpo.list
fi
sudo mkdir -p $bottlePath/sources-list
sudo cp -v .github/workflows/sources-*.list $bottlePath/sources-list
# 配置 git
#echo "deb [trusted=true] https://deb.debian.org/debian-ports/ unreleased main" | sudo tee $bottlePath/etc/apt/sources.list.d/debian-unreleased.list
sudo chroot $bottlePath apt update
# 预构建 rootfs 由 configure-debian-rootfs.sh 自己处理依赖，这里不做升级/安装
if [[ ${USE_PREBUILT_ROOTFS:-0} != "1" && ${USE_PREBUILT_ROOTFS:-0} != "true" && ${ROOTFS_BUILD:-0} != "1" ]]; then
    sudo chroot $bottlePath apt full-upgrade -y
    sudo chroot $bottlePath apt install git -y
fi

if [[ ${ROOTFS_BUILD:-0} == "1" ]]; then
    sudo cp .github/workflows/configure-debian-rootfs.sh "$bottlePath/" || exit 1
    sudo chroot "$bottlePath" bash /configure-debian-rootfs.sh "${ROOTFS_GXDE_CODENAME:-zhuangzhuang}" "$1" || exit 1
    sudo rm -f "$bottlePath/configure-debian-rootfs.sh"
    # 打包前卸载 pardus-chroot 挂载的目录，避免把宿主机 /dev、/proc 等打进压缩包
    for mp in dev/shm dev/pts dev run media sys proc tmp; do
        sudo umount -lf "$bottlePath/$mp" 2>/dev/null || true
    done
    rootfsName=${ROOTFS_OUTPUT:-debian-rootfs-${1}-${2}.tar.zst}
    sudo rm -f "$rootfsName"
    sudo tar --zstd --numeric-owner -cf "$rootfsName" -C "$bottlePath" .
    sudo chown $(id -u):$(id -g) "$rootfsName"
    if [[ -n ${GITHUB_OUTPUT:-} ]]; then
        echo "rootfs=$rootfsName" >> "$GITHUB_OUTPUT"
    fi
    exit 0
fi

sudo chroot $bottlePath git clone $3 #--depth=1
sudo chroot $bottlePath git clone $4 -b $6 #--depth=1
sudo mv $bottlePath/$(basename $3)/.github/workflows/* $bottlePath/$(basename $4)/.github/workflows -v
# 修改版本号
#sudo sed -i "s/) UNRELEASED; urgency=medium/~$2) UNRELEASED; urgency=medium/g" $bottlePath/deep-wine-runner-qemu-system/debian/changelog
env gitPath=$(basename $4) bash .github/workflows/run-command-in-chroot.sh .github/workflows/configure-building-enviroment.sh $7 $GXDE_CROSS_ARCH

exit 0
