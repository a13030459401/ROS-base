#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OPENWRT_DIR="${1:-$PWD/openwrt}"
TARGET_SUB="${2:-mediatek_filogic}"
if [[ ! -d "$OPENWRT_DIR" ]]; then
    echo "错误：OpenWrt 源码目录不存在：$OPENWRT_DIR" >&2
    exit 1
fi
if [[ ! -d "$REPO_ROOT/devices/$TARGET_SUB" ]]; then
    echo "错误：不支持的目标子平台：$TARGET_SUB（未找到 devices/$TARGET_SUB）" >&2
    exit 1
fi
OPENWRT_DIR="$(cd "$OPENWRT_DIR" && pwd)"

git_clone_path() {
    local branch="$1"
    local rurl="$2"
    local mv_flag="$3"
    if [[ "$mv_flag" != "mv" ]]; then
        shift 2
    else
        shift 3
    fi

    local rootdir="$PWD"
    local tmpdir
    tmpdir="$(mktemp -d)"

    if [[ "${#branch}" -lt 10 ]]; then
        git clone -b "$branch" --depth 1 --filter=blob:none --sparse "$rurl" "$tmpdir"
    else
        git clone --filter=blob:none --sparse "$rurl" "$tmpdir"
        git -C "$tmpdir" checkout "$branch"
    fi

    git -C "$tmpdir" sparse-checkout init --cone
    git -C "$tmpdir" sparse-checkout set "$@"

    if [[ "$mv_flag" != "mv" ]]; then
        cp -rn "$tmpdir"/* "$rootdir"/
    else
        local target_sub
        for target_sub in "$@"; do
            mkdir -p "$rootdir/$target_sub"
            mv -n "$tmpdir/$target_sub"/* "$rootdir/$target_sub"/
        done
    fi

    rm -rf "$tmpdir"
}
export -f git_clone_path

echo "=== [1/5] 注入 ROS common 与 ${TARGET_SUB} 文件 ==="
cp -rf "$REPO_ROOT/devices/common/." "$OPENWRT_DIR/"
cp -rf "$REPO_ROOT/devices/${TARGET_SUB}/." "$OPENWRT_DIR/"
cp -rf "$REPO_ROOT/devices" "$OPENWRT_DIR/"

cd "$OPENWRT_DIR"

echo "=== [2/5] 执行 devices/common/diy.sh ==="
chmod +x devices/common/diy.sh
/bin/bash "devices/common/diy.sh"

echo "=== [3/5] 合并 .config 并执行 devices/${TARGET_SUB}/diy.sh ==="
cp -f devices/common/.config .config
if [[ -f "devices/${TARGET_SUB}/.config" ]]; then
    echo >> .config
    cat "devices/${TARGET_SUB}/.config" >> .config
fi
if [[ -f "devices/${TARGET_SUB}/diy.sh" ]]; then
    chmod +x "devices/${TARGET_SUB}/diy.sh"
    /bin/bash "devices/${TARGET_SUB}/diy.sh"
fi

echo "=== [4/5] 覆盖 diy/ 并应用 common + ${TARGET_SUB} 补丁 ==="
cp -Rf ./diy/* ./ || true
mkdir -p "devices/${TARGET_SUB}/patches"
cp -rn devices/common/patches/. "devices/${TARGET_SUB}/patches/"

if compgen -G "devices/${TARGET_SUB}/patches/*.bin.patch" >/dev/null; then
    for p in "devices/${TARGET_SUB}/patches/"*.bin.patch; do
        git apply "$p"
    done
fi

while IFS= read -r -d '' p; do
    echo "Revert patch: $p"
    patch -d './' -R --batch --no-backup-if-mismatch -p1 -F 1 -i "$p"
done < <(find "devices/${TARGET_SUB}/patches" -maxdepth 1 -type f -name '*.revert.patch' -print0 | sort -z)

while IFS= read -r -d '' p; do
    echo "Apply patch: $p"
    patch -d './' --batch --no-backup-if-mismatch -p1 -F 1 -i "$p"
done < <(find "devices/${TARGET_SUB}/patches" -maxdepth 1 -type f -name '*.patch' ! -name '*.revert.patch' ! -name '*.bin.patch' -print0 | sort -z)

echo "=== [5/5] 执行 make defconfig 并校验 ${TARGET_SUB} 机型与核心依赖 ==="
make defconfig
sed -n '/# Wireless Drivers/,/# end of Wireless Drivers/p' .config | sed -e 's/=m/=n/' >> .config
if [[ "$TARGET_SUB" == "mediatek_filogic" ]]; then
    sed -i 's/\(kmod-qca.*\)=m/\1=n/' .config
fi
make defconfig

missing=()
while IFS= read -r sym; do
    if ! grep -Fq "${sym}=y" .config; then
        missing+=("$sym")
    fi
done < <(grep -oE "^CONFIG_TARGET_DEVICE_${TARGET_SUB}_DEVICE_[^=]+" "devices/${TARGET_SUB}/.config" || true)

req_syms=(
    CONFIG_IB=y
    CONFIG_IB_STANDALONE=y
    CONFIG_PACKAGE_sing-box=y
    CONFIG_PACKAGE_mihomo=y
    CONFIG_PACKAGE_luci-app-oui=y
    CONFIG_PACKAGE_luci-theme-vantage=y
    CONFIG_PACKAGE_luci-app-vantage=y
    CONFIG_PACKAGE_kmod-nft-fullcone=y
    CONFIG_PACKAGE_kmod-nft-tproxy=y
    CONFIG_PACKAGE_kmod-nft-socket=y
    CONFIG_PACKAGE_kmod-l2tp=y
    CONFIG_PACKAGE_kmod-pppol2tp=y
    CONFIG_PACKAGE_ip-full=y
    CONFIG_PACKAGE_iw=y
    CONFIG_PACKAGE_iwinfo=y
    CONFIG_PACKAGE_rpcd-mod-file=y
    CONFIG_PACKAGE_uhttpd=y
    CONFIG_PACKAGE_firewall4=y
)

if [[ "$TARGET_SUB" == "mediatek_filogic" ]]; then
    req_syms+=(CONFIG_PACKAGE_kmod-mt7915e=y)
elif [[ "$TARGET_SUB" == "qualcommax_ipq60xx" ]]; then
    req_syms+=(
        CONFIG_PACKAGE_kmod-ath11k=y
        CONFIG_PACKAGE_kmod-ath11k-ahb=y
        CONFIG_PACKAGE_ath11k-firmware-ipq6018=y
        CONFIG_PACKAGE_ipq-wifi-jdcloud_re-ss-01=y
        CONFIG_PACKAGE_kmod-qca-nss-dp=y
        CONFIG_PACKAGE_kmod-qca-nss-drv=y
        CONFIG_PACKAGE_kmod-qca-nss-ecm=y
        CONFIG_PACKAGE_nss-firmware-ipq60xx=y
        CONFIG_IPQ_MEM_PROFILE_512=y
    )
    if grep -Fq "CONFIG_PACKAGE_kmod-qca-nss-drv-l2tpv2=y" .config; then
        missing+=("kmod-qca-nss-drv-l2tpv2_must_be_off")
    fi
    RE_SS_01_DTS="target/linux/qualcommax/files/arch/arm64/boot/dts/qcom/ipq6000-re-ss-01.dts"
    if ! grep -Fq '#include "ipq6018.dtsi"' "$RE_SS_01_DTS" || ! grep -Fq 'qcom,ath11k-fw-memory-mode = <0>;' "$RE_SS_01_DTS"; then
        missing+=("ipq6000-re-ss-01.dts_ath11k_multi_ssid_patch")
    fi
fi

for req_sym in "${req_syms[@]}"; do
    if ! grep -Fq "$req_sym" .config; then
        missing+=("$req_sym")
    fi
done

if grep -Fq "CONFIG_ALL_NONSHARED=y" .config; then
    missing+=("CONFIG_ALL_NONSHARED_must_be_off")
fi
if grep -Fq "CONFIG_SING_BOX_BUILD_TAILSCALE=y" .config || grep -Fq "CONFIG_SING_BOX_BUILD_ACME=y" .config; then
    missing+=("sing-box_bloat_must_be_off")
fi
if grep -Fq "CONFIG_PACKAGE_luci-app-fan=y" .config || grep -Fq "CONFIG_PACKAGE_luci-app-fancontrol=y" .config; then
    missing+=("luci-app-fan_must_be_off")
fi

if [[ "${#missing[@]}" -gt 0 ]]; then
    echo "错误：make defconfig 后以下关键配置异常：${missing[*]}" >&2
    exit 1
fi

echo "校验通过：${TARGET_SUB} 机型及 ROS/OpenWrt/Vantage/ImageBuilder 核心配置全部已启用。"
