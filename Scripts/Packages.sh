#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (C) 2026 VIKINGYFY

set -euo pipefail

# 在 wrt 源码目录执行（由 WRT-CORE.yml 保证 cwd = $GITHUB_WORKSPACE/wrt）。
# 作用：先删除 feeds 中可能冲突的同名包目录，再克隆指定仓库版本到 ./package/。
# 用法：UPDATE_PACKAGE <包名> <owner/repo> <分支或tag> [pkg]
#   第 4 参数为 "pkg" 时，仓库为大杂烩目录：提取其中匹配包名的子目录到 ./package/ 后删除仓库目录。
# 注意：克隆失败立即 exit 1，绝不让编译带着缺失/旧版包继续跑并在最后静默返回 0。
UPDATE_PACKAGE() {
	local PKG_NAME="$1"
	local PKG_REPO="$2"
	local PKG_BRANCH="$3"
	local PKG_SPECIAL="${4:-}"
	local REPO_NAME="${PKG_REPO#*/}"
	local REPO_PATH="./package/$REPO_NAME"

	echo "==> 更新软件包: $PKG_NAME ($PKG_REPO@$PKG_BRANCH)"

	# 清理 feeds/luci、feeds/packages 及本地 package 中的同名/冲突包目录（仅搜索存在的目录）
	local SEARCH_DIRS=()
	local D
	for D in ./feeds/luci ./feeds/packages ./package; do
		[ -d "$D" ] && SEARCH_DIRS+=("$D")
	done

	if [ "${#SEARCH_DIRS[@]}" -gt 0 ]; then
		local FOUND=()
		mapfile -t FOUND < <(find "${SEARCH_DIRS[@]}" -maxdepth 3 -type d -iname "*${PKG_NAME}*" -prune 2>/dev/null || true)
		if [ "${#FOUND[@]}" -gt 0 ]; then
			rm -rf -- "${FOUND[@]}"
			printf '    删除冲突目录: %s\n' "${FOUND[@]}"
		fi
	fi

	# 清理上次可能残留的克隆目录，避免 git clone 到非空目录失败
	rm -rf "$REPO_PATH"
	mkdir -p ./package

	if ! git clone --depth=1 --single-branch --branch "$PKG_BRANCH" "https://github.com/$PKG_REPO.git" "$REPO_PATH"; then
		echo "ERROR: 克隆失败 $PKG_REPO ($PKG_BRANCH)" >&2
		exit 1
	fi

	# 大杂烩仓库模式：单独提取所需插件目录
	if [ "$PKG_SPECIAL" = "pkg" ]; then
		local SUBDIRS=()
		mapfile -t SUBDIRS < <(find "$REPO_PATH" -mindepth 1 -maxdepth 3 -type d -iname "*${PKG_NAME}*" -prune 2>/dev/null || true)
		if [ "${#SUBDIRS[@]}" -eq 0 ]; then
			echo "ERROR: $REPO_PATH 中未找到匹配 $PKG_NAME 的包目录" >&2
			exit 1
		fi
		cp -rf "${SUBDIRS[@]}" ./package/
		rm -rf "$REPO_PATH"
	fi
}

# 只保留实际编入固件的 3 个第三方包（argon/nikki/easytier），其余不 clone 以保证构建速度与可复现性。
# 已移除原 UPDATE_VERSION 在线改版本函数和 PRIVATE.sh 私有扩展钩子：本项目无私有脚本，版本固定由仓库提交保证可复现。

# argon 使用 jerrykuku 官方最新稳定版（3.x 已集成主题配置，compat 目录提供 luci-app-argon-config 兼容包）
UPDATE_PACKAGE "argon" "jerrykuku/luci-theme-argon" "v3.2.3"
[ -d ./package/luci-theme-argon/compat/luci-app-argon-config ] && cp -rf ./package/luci-theme-argon/compat/luci-app-argon-config ./package/
UPDATE_PACKAGE "nikki" "nikkinikki-org/OpenWrt-nikki" "main"
# easytier 使用官方 main（版本号在 Handles.sh 中自动追最新稳定 Release）
UPDATE_PACKAGE "easytier" "EasyTier/luci-app-easytier" "main"
