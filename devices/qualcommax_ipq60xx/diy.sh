#!/bin/bash
set -euo pipefail

shopt -s extglob

# Replace stock OpenWrt qualcommax/generic kernel & Wi-Fi bits with LiBwrt 25.12-nss
# so jdcloud_re-ss-01 (IPQ6000 + ath11k + NSS DP) is supported with Linux 6.12.
rm -rf package/boot package/firmware/ipq-wifi target/linux/qualcommax \
  target/linux/generic package/kernel package/firmware/ath11k-firmware

git_clone_path 25.12-nss https://github.com/LiBwrt/openwrt-6.x \
  target/linux/qualcommax target/linux/generic package/kernel \
  package/boot package/firmware/ipq-wifi package/firmware/ath11k-firmware

curl -fsSL https://raw.githubusercontent.com/LiBwrt/LibWrt/25.12-nss/include/image-commands.mk -o include/image-commands.mk
curl -fsSL https://raw.githubusercontent.com/LiBwrt/LibWrt/25.12-nss/scripts/tplink-mkimage-2022.py -o scripts/tplink-mkimage-2022.py
curl -fsSL https://raw.githubusercontent.com/LiBwrt/LibWrt/25.12-nss/config/Config-ipq.in -o config/Config-ipq.in
curl -fsSL https://raw.githubusercontent.com/LiBwrt/LibWrt/25.12-nss/Config.in -o Config.in
chmod +x scripts/tplink-mkimage-2022.py

rm -rf package/nss-packages package/sqm-scripts-nss
git clone --depth 1 -b NSS-LibWrt https://github.com/laipeng668/nss-packages.git package/nss-packages
git clone --depth 1 https://github.com/qosmio/sqm-scripts-nss.git package/sqm-scripts-nss

rm -rf package/nss-packages/nss-userspace-oss
sed -i '/ECM_INTERFACE_RAWIP_ENABLE/d' package/nss-packages/qca-nss-ecm/Makefile

rm -rf feeds/kiddin9/xtables-wgobfs feeds/kiddin9/shortcut-fe \
  package/devel/perf \
  package/feeds/packages/ovpn-dco package/feeds/packages/xr_usb_serial_common \
  package/feeds/packages/openvswitch package/feeds/packages/xtables-addons
if [[ -d feeds/kiddin9/r8152 || -d package/feeds/kiddin9/r8152 ]]; then
  rm -rf package/kernel/r8152
fi

# Adjust qualcommax DEFAULT_PACKAGES for ROS: keep base slim and remove
# kmod-qca-nss-drv-l2tpv2 (its l2tpv2 teardown leaks refcounts with OpenWrt L2TP).
QUALCOMMAX_MK="target/linux/qualcommax/Makefile"
sed -i 's/\bwpad-openssl\b/wpad-basic-mbedtls/g' "$QUALCOMMAX_MK"
sed -i 's/[[:space:]]luci[[:space:]]/ luci-light /g' "$QUALCOMMAX_MK"
sed -i -E 's/(^|[[:space:]])(luci-app-cpufreq|cpufreq|automount|kmod-qca-nss-drv-l2tpv2)([[:space:]]|$)/ /g; s/(^|[[:space:]])(luci-app-cpufreq|cpufreq|automount|kmod-qca-nss-drv-l2tpv2)([[:space:]]|$)/ /g' "$QUALCOMMAX_MK"
if grep -qE '(^|[[:space:]])(wpad-openssl|kmod-qca-nss-drv-l2tpv2|luci-app-)([[:space:]]|$)' "$QUALCOMMAX_MK"; then
  echo "ERROR: Unexpected DEFAULT_PACKAGES left in $QUALCOMMAX_MK" >&2
  exit 1
fi

# Unlock ath11k multi-SSID capacity (num_vdevs=17 per radio instead of 8) for 30 OpenWrt SSIDs.
# ipq6018.dtsi sets q6_region @ 0x4ab00000 len 0x5500000, which fits within 512 MB RAM (0x40000000..0x60000000).
RE_SS_01_DTS="target/linux/qualcommax/files/arch/arm64/boot/dts/qcom/ipq6000-re-ss-01.dts"
sed -i 's|#include "ipq6018-512m.dtsi"|#include "ipq6018.dtsi"|' "$RE_SS_01_DTS"
sed -i 's|qcom,ath11k-fw-memory-mode = <1>;|qcom,ath11k-fw-memory-mode = <0>;|' "$RE_SS_01_DTS"
grep -q '#include "ipq6018.dtsi"' "$RE_SS_01_DTS"
grep -q 'qcom,ath11k-fw-memory-mode = <0>;' "$RE_SS_01_DTS"

if [[ -f target/linux/qualcommax/base-files/etc/inittab ]]; then
  sed -i 's/::askconsole:/::respawn:/g' target/linux/qualcommax/base-files/etc/inittab
fi
