#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (C) 2026 VIKINGYFY

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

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

	# 若指定了第 5 个参数（tag 对应的 commit SHA），克隆后校验 HEAD 防上游 tag 被移动
	local EXPECT_SHA="${5:-}"
	if ! git clone --depth=1 --single-branch --branch "$PKG_BRANCH" "https://github.com/$PKG_REPO.git" "$REPO_PATH"; then
		echo "ERROR: 克隆失败 $PKG_REPO ($PKG_BRANCH)" >&2
		exit 1
	fi
	if [ -n "$EXPECT_SHA" ]; then
		local GOT_SHA
		GOT_SHA=$(git -C "$REPO_PATH" rev-parse HEAD)
		[ "$GOT_SHA" = "$EXPECT_SHA" ] || { echo "ERROR: $PKG_REPO 的 $PKG_BRANCH 指向 $GOT_SHA，预期 $EXPECT_SHA（上游 tag 已变动，中止）" >&2; exit 1; }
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

# Concord 实验分支：只保留实际编入固件的第三方包（argon/nikki-rs 外壳 + 本地 Concord 包 + 自维护 easytier）。
# argon/未固定在 tag 的包可追最新稳定 Release（TRACK_LATEST=0 可回退固定版本）；
# Nikki RS 为匹配 Concord 适配补丁固定 v1.0.9；easytier 追最新 Release asset digest。

latest_tag() {
	local repo="$1" fallback="$2" tag=""
	if [ "${TRACK_LATEST:-1}" = "1" ] && command -v gh >/dev/null 2>&1; then
		tag=$(timeout 30 gh api "repos/$repo/releases/latest" --jq '.tag_name' 2>/dev/null || true)
	fi
	case "$tag" in
		v[0-9]* )
			case "$tag" in
				*[!A-Za-z0-9._-]*) tag="$fallback" ;;
			esac
			;;
		*) tag="$fallback" ;;
	esac
	printf '%s\n' "$tag"
}

tag_commit_sha() {
	local repo="$1" tag="$2" sha
	sha=$(timeout 30 git ls-remote "https://github.com/$repo.git" "refs/tags/$tag" "refs/tags/$tag^{}" 2>/dev/null \
		| awk '/\^\{\}$/{peel=$1} !/\^\{\}$/{base=$1} END{print (peel?peel:base)}' || true)
	case "$sha" in
		[0-9a-f][0-9a-f][0-9a-f][0-9a-f]*) printf '%s\n' "$sha" ;;
	esac
}

# argon 跟随最新稳定 Release（3.x 已集成主题配置，不再安装空壳 luci-app-argon-config）
ARGON_TAG=$(latest_tag "jerrykuku/luci-theme-argon" "v3.2.3")
ARGON_SHA=$(tag_commit_sha "jerrykuku/luci-theme-argon" "$ARGON_TAG")
UPDATE_PACKAGE "argon" "jerrykuku/luci-theme-argon" "$ARGON_TAG" "" "$ARGON_SHA"

# Nikki RS 外壳：固定 v1.0.9（与 Config/patches/nikki-rs-concord.patch 配套）
NIKKI_RS_TAG="v1.0.9"
NIKKI_RS_SHA="5436f9cab26808f9703f1ba5f53a1905aefa4cf7"
UPDATE_PACKAGE "nikki-rs" "CHKayanami/OpenWrt-nikki-rs" "$NIKKI_RS_TAG" "" "$NIKKI_RS_SHA"
# 移除上游 clash-rs 包，改用本仓库 Concord 核心包（Config/concord）与固定版 Zashboard（Config/zashboard）
rm -rf ./package/OpenWrt-nikki-rs/clash-rs ./package/concord ./package/zashboard
cp -rf "$REPO_ROOT/Config/concord" ./package/concord
[ -f ./package/concord/Makefile ] || { echo "ERROR: 缺少 Config/concord/Makefile" >&2; exit 1; }
cp -rf "$REPO_ROOT/Config/zashboard" ./package/zashboard
[ -f ./package/zashboard/Makefile ] || { echo "ERROR: 缺少 Config/zashboard/Makefile" >&2; exit 1; }

# 定时重启/定时清日志维护包（默认全关）
rm -rf ./package/luci-app-ax6-maint
cp -rf "$REPO_ROOT/Config/luci-app-ax6-maint" ./package/luci-app-ax6-maint
[ -f ./package/luci-app-ax6-maint/Makefile ] || { echo "ERROR: 缺少 Config/luci-app-ax6-maint/Makefile" >&2; exit 1; }

# easytier 使用仓库内自维护包 + 极简 LuCI；默认跟随最新 Release 并更新版本与 asset SHA256
ET_VER="2.7.2"
ET_HASH="61e122eb92a778f8128629ebf4e606ba9f16adf1ca734e0b8a120cef0cd22234"
if [ "${TRACK_LATEST:-1}" = "1" ] && command -v gh >/dev/null 2>&1; then
	ET_TAG=$(timeout 30 gh api repos/EasyTier/EasyTier/releases/latest --jq '.tag_name' 2>/dev/null || true)
	case "$ET_TAG" in
		v[0-9]* )
			ET_LATEST="${ET_TAG#v}"
			ET_ASSET="easytier-linux-aarch64-v${ET_LATEST}.zip"
			ET_DIGEST=$(timeout 30 gh api repos/EasyTier/EasyTier/releases/latest \
				--jq ".assets[] | select(.name == \"$ET_ASSET\") | .digest" 2>/dev/null | head -1 || true)
			ET_DIGEST="${ET_DIGEST#sha256:}"
			if [ "${#ET_DIGEST}" -eq 64 ] && ! printf '%s' "$ET_DIGEST" | grep -q '[^0-9a-f]'; then
				ET_VER="$ET_LATEST"
				ET_HASH="$ET_DIGEST"
			else
				echo "WARN: 未获取到 EasyTier $ET_TAG asset SHA256 digest，回退固定版本 $ET_VER" >&2
			fi
			;;
	esac
fi
rm -rf ./package/luci-app-easytier ./package/easytier
cp -rf "$REPO_ROOT/Config/easytier" ./package/easytier
[ -f ./package/easytier/Makefile ] || { echo "ERROR: 缺少 Config/easytier/Makefile" >&2; exit 1; }
cp -rf "$REPO_ROOT/Config/luci-app-easytier" ./package/luci-app-easytier
[ -f ./package/luci-app-easytier/Makefile ] || { echo "ERROR: 缺少 Config/luci-app-easytier/Makefile" >&2; exit 1; }
sed -i -e "s|^PKG_VERSION:=.*|PKG_VERSION:=$ET_VER|" -e "s|^PKG_HASH:=.*|PKG_HASH:=$ET_HASH|" ./package/easytier/Makefile
grep -q "^PKG_VERSION:=$ET_VER$" ./package/easytier/Makefile || { echo "ERROR: EasyTier 版本写入失败" >&2; exit 1; }
grep -q "^PKG_HASH:=$ET_HASH$" ./package/easytier/Makefile || { echo "ERROR: EasyTier SHA256 写入失败" >&2; exit 1; }
ZASH_VER=$(sed -n 's/^PKG_VERSION:=//p' ./package/zashboard/Makefile 2>/dev/null || echo unknown)
CONCORD_VER=$(sed -n 's/^PKG_VERSION:=//p' ./package/concord/Makefile 2>/dev/null || echo unknown)
echo "已选择上游版本: argon=$ARGON_TAG nikki-rs=$NIKKI_RS_TAG concord=$CONCORD_VER zashboard=$ZASH_VER easytier=$ET_VER"
