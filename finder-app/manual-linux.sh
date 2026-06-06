#!/bin/bash
# Script outline to install and build kernel.
# Author: Siddhant Jajoo.

set -e
set -u

OUTDIR=${1:-/tmp/aeld}
OUTDIR=$(realpath "$OUTDIR")
KERNEL_REPO=git://git.kernel.org/pub/scm/linux/kernel/git/stable/linux-stable.git
KERNEL_VERSION=v5.1.10
BUSYBOX_VERSION=1_33_1
FINDER_APP_DIR=$(realpath $(dirname $0))
ARCH=arm64
CROSS_COMPILE=aarch64-none-linux-gnu-

if [ $# -lt 1 ]
then
    echo "Using default directory ${OUTDIR} for output"
else
    echo "Using passed directory ${OUTDIR} for output"
fi

mkdir -p "${OUTDIR}"
if [ $? -ne 0 ]; then
    echo "Failed to create output directory ${OUTDIR}"
    exit 1
fi

missing_tools=0
check_tool() {
    if ! command -v "$1" >/dev/null 2>&1; then
        echo "Missing required tool: $1"
        missing_tools=1
    fi
}

check_tool git
check_tool make
check_tool flex
check_tool bison
check_tool cpio
check_tool gzip

if ! command -v "${CROSS_COMPILE}gcc" >/dev/null 2>&1; then
    if command -v aarch64-linux-gnu-gcc >/dev/null 2>&1; then
        CROSS_COMPILE=aarch64-linux-gnu-
    else
        echo "Missing required cross compiler: ${CROSS_COMPILE}gcc"
        missing_tools=1
    fi
fi

if [ ${missing_tools} -ne 0 ]; then
    echo "Please install the required host build tools before running this script."
    echo "Required packages typically include: git, make, flex, bison, cpio, gzip, and an aarch64 cross toolchain."
    exit 1
fi

cd "$OUTDIR"
if [ ! -d "${OUTDIR}/linux-stable" ]; then
    echo "CLONING GIT LINUX STABLE VERSION ${KERNEL_VERSION} IN ${OUTDIR}"
    git clone ${KERNEL_REPO} --depth 1 --single-branch --branch ${KERNEL_VERSION} linux-stable
fi

if [ ! -e "${OUTDIR}/linux-stable/arch/${ARCH}/boot/Image" ]; then
    cd linux-stable
    echo "Checking out version ${KERNEL_VERSION}"
    git checkout ${KERNEL_VERSION}

    echo "Patching dtc lexer for current bison/flex compatibility"
    if grep -qE '^[[:space:]]*YYLTYPE yylloc;' scripts/dtc/dtc-lexer.l; then
        sed -i 's/^[[:space:]]*YYLTYPE yylloc;/extern YYLTYPE yylloc;/' scripts/dtc/dtc-lexer.l
    fi

    echo "Building the kernel"
    make ARCH=${ARCH} CROSS_COMPILE=${CROSS_COMPILE} mrproper
    make ARCH=${ARCH} CROSS_COMPILE=${CROSS_COMPILE} defconfig
    make -j$(nproc) ARCH=${ARCH} CROSS_COMPILE=${CROSS_COMPILE} Image
    cp arch/${ARCH}/boot/Image "${OUTDIR}/Image"
else
    echo "Kernel Image already exists, skipping build"
fi

echo "Adding the Image in outdir"

if [ ! -e "${OUTDIR}/Image" ]; then
    cp "${OUTDIR}/linux-stable/arch/${ARCH}/boot/Image" "${OUTDIR}/Image"
fi

echo "Creating the staging directory for the root filesystem"
cd "$OUTDIR"
if [ -d "${OUTDIR}/rootfs" ]; then
    echo "Deleting rootfs directory at ${OUTDIR}/rootfs and starting over"
    sudo rm -rf "${OUTDIR}/rootfs"
fi

mkdir -p "${OUTDIR}/rootfs"
mkdir -p "${OUTDIR}/rootfs/bin" \
         "${OUTDIR}/rootfs/dev" \
         "${OUTDIR}/rootfs/home" \
         "${OUTDIR}/rootfs/proc" \
         "${OUTDIR}/rootfs/sys" \
         "${OUTDIR}/rootfs/tmp" \
         "${OUTDIR}/rootfs/etc" \
         "${OUTDIR}/rootfs/lib" \
         "${OUTDIR}/rootfs/lib64" \
         "${OUTDIR}/rootfs/usr/bin" \
         "${OUTDIR}/rootfs/usr/sbin" \
         "${OUTDIR}/rootfs/home/conf"

cd "$OUTDIR"
if [ -d "${OUTDIR}/busybox" ] && [ ! -d "${OUTDIR}/busybox/.git" ]; then
    echo "Removing invalid BusyBox directory from prior failed clone"
    rm -rf "${OUTDIR}/busybox"
fi

clone_busybox() {
    local url="$1"
    echo "Cloning BusyBox from ${url}"
    rm -rf "${OUTDIR}/busybox"
    git clone --depth 1 --branch ${BUSYBOX_VERSION} "${url}" "${OUTDIR}/busybox"
}

if [ ! -d "${OUTDIR}/busybox" ]; then
    if ! clone_busybox git://busybox.net/busybox.git; then
        echo "git://busybox.net failed, retrying with https"
        if ! clone_busybox https://git.busybox.net/busybox.git; then
            echo "Failed to clone BusyBox from both git:// and https:// remotes"
            exit 1
        fi
    fi
    cd busybox
else
    cd busybox
    git fetch --depth 1 origin "${BUSYBOX_VERSION}" || true
    git checkout ${BUSYBOX_VERSION}
fi

make distclean || true
make ARCH=${ARCH} CROSS_COMPILE=${CROSS_COMPILE} defconfig
# Disable tc app to avoid build issues with the current host network headers.
if grep -q '^CONFIG_TC=y' .config; then
    sed -i 's/^CONFIG_TC=y$/# CONFIG_TC is not set/' .config
fi
make -j$(nproc) ARCH=${ARCH} CROSS_COMPILE=${CROSS_COMPILE}
make CONFIG_PREFIX="${OUTDIR}/rootfs" ARCH=${ARCH} CROSS_COMPILE=${CROSS_COMPILE} install

cd "${OUTDIR}/busybox"

echo "Library dependencies"
BUSYBOX_ROOTFS_BIN="${OUTDIR}/rootfs/bin/busybox"
if [ ! -e "${BUSYBOX_ROOTFS_BIN}" ]; then
    echo "Error: BusyBox binary not found at ${BUSYBOX_ROOTFS_BIN}"
    exit 1
fi
${CROSS_COMPILE}readelf -a "${BUSYBOX_ROOTFS_BIN}" | grep "program interpreter"
${CROSS_COMPILE}readelf -a "${BUSYBOX_ROOTFS_BIN}" | grep "Shared library"

mkdir -p "${OUTDIR}/rootfs/lib" "${OUTDIR}/rootfs/lib64"

LD_PATH=$(${CROSS_COMPILE}gcc -print-file-name=ld-linux-aarch64.so.1)
LIBC_PATH=$(${CROSS_COMPILE}gcc -print-file-name=libc.so.6)
LIBM_PATH=$(${CROSS_COMPILE}gcc -print-file-name=libm.so.6)
LIBRESOLV_PATH=$(${CROSS_COMPILE}gcc -print-file-name=libresolv.so.2)
LIBPTHREAD_PATH=$(${CROSS_COMPILE}gcc -print-file-name=libpthread.so.0)

for libpath in "${LD_PATH}" "${LIBC_PATH}" "${LIBM_PATH}" "${LIBRESOLV_PATH}" "${LIBPTHREAD_PATH}"; do
    if [ -z "${libpath}" ] || [ "$(basename "${libpath}")" = "${libpath}" ]; then
        echo "Unable to locate library: ${libpath}"
        exit 1
    fi
    if echo "${libpath}" | grep -q '/ld-linux-aarch64.so.1$'; then
        cp "${libpath}" "${OUTDIR}/rootfs/lib/"
    else
        cp "${libpath}" "${OUTDIR}/rootfs/lib64/"
        cp "${libpath}" "${OUTDIR}/rootfs/lib/"
    fi
    if [ $? -ne 0 ]; then
        echo "Failed to copy library ${libpath}"
        exit 1
    fi
 done

chmod 4755 "${BUSYBOX_ROOTFS_BIN}"

echo "Creating device nodes"
sudo mknod -m 666 "${OUTDIR}/rootfs/dev/null" c 1 3
sudo mknod -m 622 "${OUTDIR}/rootfs/dev/console" c 5 1

cd "${FINDER_APP_DIR}"
echo "Building writer utility for target"
${CROSS_COMPILE}gcc -static -o "${OUTDIR}/rootfs/home/writer.sh" writer.c

chmod +x "${OUTDIR}/rootfs/home/writer.sh"
ln -sf writer.sh "${OUTDIR}/rootfs/home/writer"

cp "${FINDER_APP_DIR}/finder.sh" "${OUTDIR}/rootfs/home/"
cp "${FINDER_APP_DIR}/finder-test.sh" "${OUTDIR}/rootfs/home/"
cp "${FINDER_APP_DIR}/autorun-qemu.sh" "${OUTDIR}/rootfs/home/"
cp "${FINDER_APP_DIR}/../conf/username.txt" "${OUTDIR}/rootfs/home/conf/"
cp "${FINDER_APP_DIR}/../conf/assignment.txt" "${OUTDIR}/rootfs/home/conf/"

for f in finder.sh finder-test.sh autorun-qemu.sh; do
    sed -i 's/\r$//' "${OUTDIR}/rootfs/home/$f"
    chmod +x "${OUTDIR}/rootfs/home/$f"
done

sed -i 's|\.\./conf/assignment.txt|conf/assignment.txt|g' "${OUTDIR}/rootfs/home/finder-test.sh"

echo "Setting ownership"
cd "${OUTDIR}/rootfs"
sudo chown -R root:root .

echo "Creating initramfs.cpio.gz"
cd "${OUTDIR}/rootfs"
find . | cpio -o -H newc | gzip > "${OUTDIR}/initramfs.cpio.gz"

echo "manual-linux.sh completed successfully"
