#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (C) 2026

set -euo pipefail

# 在 wrt 源码目录执行，且位于 Config/*.txt 追加到 .config 之后、make defconfig 之前。
WRT_IP="${WRT_IP:-192.168.2.1}"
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

# 3. WiFi 保持上游固件默认（不覆写 SSID / 密码 / 加密 / 开关）

# 4. config_generate 默认 LAN IP（主机名保持 LibWrt 上游默认）
CFG_FILE="./package/base-files/files/bin/config_generate"
if [ -f "$CFG_FILE" ]; then
	sed -i "s/192\.168\.[0-9]*\.[0-9]*/$WRT_IP/g" "$CFG_FILE"
fi

# 5. 基础 LuCI 与主题配置
{
	echo "CONFIG_PACKAGE_luci-light=y"
	echo "CONFIG_PACKAGE_luci=n"
	echo "CONFIG_LUCI_LANG_zh_Hans=y"
	echo "CONFIG_PACKAGE_luci-theme-$WRT_THEME=y"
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

# 手动附加包：WRT-CORE.yml 通过 job 级 env 传入 WRT_PACKAGE，多行用字面 \n 分隔（在 Settings.sh 中转为真换行）
if [ -n "$WRT_PACKAGE" ]; then
	printf '%s\n' "$WRT_PACKAGE" | sed 's/\\n/\n/g' >> ./.config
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
