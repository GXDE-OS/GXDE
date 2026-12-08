#!/bin/bash
# 在 debootstrap 完成的 chroot 内执行：固化 GXDE 源、gxde-desktop-base 与通用编译依赖。
# 具体源码包所需的编译依赖仍由 configure-building-enviroment.sh 在每次构建时安装。
set -e
export DEBIAN_FRONTEND=noninteractive

gxde_codename=${1:-zhuangzhuang}
arch=${2:-$(dpkg --print-architecture)}

apt_update() {
    for i in {1..8}; do
        if apt-get update -o Acquire::Check-Valid-Until=false; then
            return 0
        fi
        sleep 2
    done
    return 1
}

# 此时只有 Debian 官方源，先修复 debootstrap 可能遗留的断依赖
apt_update
for i in {1..5}; do
    if apt-get -f install -y; then
        break
    fi
    # trixie 各小版本 GIR 开发包名有变化，逐个尝试，避免一个不存在导致整批失败
    apt-get install -y gir1.2-glib-2.0 || true
    apt-get install -y gir1.2-gobject-2.0 || true
    apt-get install -y gir1.2-gobject-2.0-dev || true
    sleep 2
done
if ! apt-get check >/dev/null 2>&1; then
    echo "Failed to repair debootstrap dependencies" >&2
    exit 1
fi

# 先用纯 Debian 源安装通用编译依赖，避免加入 GXDE 源后出现库版本冲突
apt-get install -y \
    wget curl git dpkg-dev sudo debian-ports-archive-keyring debian-archive-keyring devscripts \
    gcc make g++ qtbase5-dev ca-certificates qt6-base-private-dev qt6-base-dev

mkdir -p /etc/apt/sources.list.d

# 与 configure-building-enviroment.sh 的源地址保持一致，这里用覆盖写保证可重复执行
case "$gxde_codename" in
    ""|tianlu)
        cat > /etc/apt/sources.list.d/gxde-os.list <<'EOF'
deb [trusted=true] https://repo1.gxde.top/gxde-os/tianlu ./
deb [trusted=true] https://repo1.gxde.top/gxde-os/bixie ./
EOF
        ;;
    zhuangzhuang)
        cat > /etc/apt/sources.list.d/gxde-os.list <<'EOF'
deb [trusted=true] https://repo1.gxde.top/gxde-os/zhuangzhuang ./
deb [trusted=true] https://repo1.gxde.top/gxde-os/lizhi ./
EOF
        ;;
    *)
        echo "deb [trusted=true] https://repo1.gxde.top/gxde-os/$gxde_codename ./" > /etc/apt/sources.list.d/gxde-os.list
        ;;
esac

if [[ -f /sources-list/sources-$gxde_codename.list ]]; then
    if [[ "$arch" == "riscv64" ]]; then
        cp /sources-list/sources-$gxde_codename-without-backport.list /etc/apt/sources.list.d/ -v
    elif [[ "$arch" == "loong64" ]]; then
        cp /sources-list/sources-$gxde_codename-loong64.list /etc/apt/sources.list.d/ -v
        wget -O /etc/apt/trusted.gpg.d/debian-trixie-loong64.gpg https://loong13.debian.net/keyrings/debian-trixie-loong64.gpg
    else
        cp /sources-list/sources-$gxde_codename.list /etc/apt/sources.list.d/ -v
    fi
fi

apt_update

cd /
for i in {1..5}; do
    if apt download gxde-desktop-base; then
        break
    fi
    sleep 2
done
if ! compgen -G 'gxde-desktop-base_*.deb' > /dev/null; then
    echo "Failed to download gxde-desktop-base" >&2
    exit 1
fi
for deb in gxde-desktop-base_*.deb; do
    [[ -e "$deb" ]] || continue
    dpkg -x "$deb" /
    rm -f "$deb"
done

apt-get clean
rm -rf /var/cache/apt/archives/*.deb
