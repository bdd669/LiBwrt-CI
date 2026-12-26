#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (C) 2026

set -euo pipefail

# 在 wrt 源码目录执行，且位于 Config/*.txt 追加到 .config 之后、make defconfig 之前。
WRT_IP="${WRT_IP:-192.168.2.1}"
WRT_NAME="${WRT_NAME:-LibWrt}"
WRT_SSID="${WRT_SSID:-LibWrt}"
WRT_WORD="${WRT_WORD:-12345678}"
WRT_THEME="${WRT_THEME:-argon}"
WRT_PACKAGE="${WRT_PACKAGE:-}"
WRT_CONFIG="${WRT_CONFIG:-}"
WRT_TARGET="${WRT_TARGET:-}"

# 1. 从 LuCI collections 的 Makefile 中去掉 attendedsysupgrade 依赖（与 GENERAL.txt 的 =n 一致）
if [ -d ./feeds/luci/collections ]; then
	find ./feeds/luci/collections -type f -name 'Makefile' -exec sed -i '/attendedsysupgrade/d' {} +
fi

# 2. LuCI 页面中显示的默认地址同步为 WRT_IP（源码内文件，非 .github/scripts 路径）
if [ -d ./feeds/luci/modules/luci-mod-system ]; then
	find ./feeds/luci/modules/luci-mod-system -type f -name 'flash.js' -exec sed -i "s/192\.168\.[0-9]*\.[0-9]*/$WRT_IP/g" {} +
fi

# 3. 默认 WiFi SSID / 密码：优先设备 set-wireless.sh，其次 mac80211.uc / mac80211.sh
WIFI_DIRS=()
for D in ./target/linux/mediatek/filogic/base-files/etc/uci-defaults \
         ./target/linux/qualcommax/base-files/etc/uci-defaults; do
	[ -d "$D" ] && WIFI_DIRS+=("$D")
done
WIFI_SH=""
if [ "${#WIFI_DIRS[@]}" -gt 0 ]; then
	WIFI_SH=$(find "${WIFI_DIRS[@]}" -type f -name '*set-wireless.sh' -print -quit 2>/dev/null || true)
fi

if [ -n "$WIFI_SH" ] && [ -f "$WIFI_SH" ]; then
	sed -i -e "s/BASE_SSID='.*'/BASE_SSID='$WRT_SSID'/g" -e "s/BASE_WORD='.*'/BASE_WORD='$WRT_WORD'/g" "$WIFI_SH"
elif [ -f ./package/network/config/wifi-scripts/files/lib/wifi/mac80211.uc ]; then
	sed -i \
		-e "s/ssid='.*'/ssid='$WRT_SSID'/g" \
		-e "s/key='.*'/key='$WRT_WORD'/g" \
		-e "s/country='.*'/country='CN'/g" \
		-e "s/encryption='.*'/encryption='psk2+ccmp'/g" \
		./package/network/config/wifi-scripts/files/lib/wifi/mac80211.uc
elif [ -f ./package/network/config/wifi-scripts/files/lib/wifi/mac80211.sh ]; then
	sed -i \
		-e "s/ssid='.*'/ssid='$WRT_SSID'/g" \
		-e "s/key='.*'/key='$WRT_WORD'/g" \
		./package/network/config/wifi-scripts/files/lib/wifi/mac80211.sh
fi

# 4. config_generate 默认 LAN IP 与主机名（与 90-ax6-base 首启 IP 保持一致）
CFG_FILE="./package/base-files/files/bin/config_generate"
if [ -f "$CFG_FILE" ]; then
	sed -i -e "s/192\.168\.[0-9]*\.[0-9]*/$WRT_IP/g" -e "s/hostname='.*'/hostname='$WRT_NAME'/g" "$CFG_FILE"
fi

# 5. 基础 LuCI 与主题配置
{
	echo "CONFIG_PACKAGE_luci=y"
	echo "CONFIG_LUCI_LANG_zh_Hans=y"
		echo "CONFIG_PACKAGE_luci-theme-$WRT_THEME=y"
	echo "CONFIG_PACKAGE_luci-app-$WRT_THEME-config=y"
} >> ./.config

# 可选：调用方传入包名参数时统一设为 =n（兼容传纯包名或完整 CONFIG_PACKAGE_xxx）
if [ "$#" -gt 0 ]; then
	for PKG in "$@"; do
		case "$PKG" in
			CONFIG_*) echo "${PKG}=n" >> ./.config ;;
			*) echo "CONFIG_PACKAGE_${PKG}=n" >> ./.config ;;
		esac
	done
fi

# 手动附加包：WRT-CORE.yml 通过 job 级 env 传入 WRT_PACKAGE（如 "CONFIG_PACKAGE_xxx=y" 多行文本），在此追加到 .config
if [ -n "$WRT_PACKAGE" ]; then
	printf '%s\n' "$WRT_PACKAGE" >> ./.config
fi

# 兼容个别源码树存在的 uci-defaults/01-packages.sh（不存在直接跳过，不中断构建）
PKG_INIT="./package/base-files/files/etc/uci-defaults/01-packages.sh"
if [ -f "$PKG_INIT" ]; then
	sed -i "s/192\.168\.[0-9]*\.[0-9]*/$WRT_IP/g" "$PKG_INIT" || true
fi

# 无 WiFi 固件标志（GITHUB_ENV 仅在 GitHub Actions 中存在，本地测试自动跳过）
if [[ "${WRT_CONFIG,,}" == *wifi*no* ]] && [ -n "${GITHUB_ENV:-}" ] && [ -w "$GITHUB_ENV" ]; then
	echo "WRT_WIFI=wifi-no" >> "$GITHUB_ENV"
fi

# 说明：已删除上游遗留的 qualcommax 通用块（其写入 CONFIG_FEED_sqm_scripts_nss=n / CONFIG_FEED_nss_packages=n
# 会禁掉本固件依赖的 NSS SQM feed，且 WRT_TARGET 对 AX6 即为 qualcommax）。已删除 PRIVATE.txt 私有配置钩子。
