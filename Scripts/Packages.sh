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

# 实验分支：只保留实际编入固件的第三方包（argon/nikki-rs + 仓库内自维护 easytier），其余不 clone。
# 默认查询上游最新稳定 Release（TRACK_LATEST=0 可切回下方固定版本）；查询失败自动回退固定版本。
# argon/nikki-rs 仍用 tag 克隆并用 git ls-remote 校验 tag commit；easytier 使用 Release asset 的 sha256 digest。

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

# Nikki RS 实验分支：使用 CHKayanami/OpenWrt-nikki-rs（clash-rs Rust 内核）
# 其 clash-rs/Makefile 下载带 SHA256 的 minimal 预编译内核，仍需 yq
NIKKI_RS_TAG=$(latest_tag "CHKayanami/OpenWrt-nikki-rs" "v1.0.9")
NIKKI_RS_SHA=$(tag_commit_sha "CHKayanami/OpenWrt-nikki-rs" "$NIKKI_RS_TAG")
UPDATE_PACKAGE "nikki-rs" "CHKayanami/OpenWrt-nikki-rs" "$NIKKI_RS_TAG" "" "$NIKKI_RS_SHA"

# easytier 使用仓库内自维护极简包（去 LuCI）；默认跟随最新 Release 并更新版本与 asset SHA256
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
sed -i -e "s|^PKG_VERSION:=.*|PKG_VERSION:=$ET_VER|" -e "s|^PKG_HASH:=.*|PKG_HASH:=$ET_HASH|" ./package/easytier/Makefile
grep -q "^PKG_VERSION:=$ET_VER$" ./package/easytier/Makefile || { echo "ERROR: EasyTier 版本写入失败" >&2; exit 1; }
grep -q "^PKG_HASH:=$ET_HASH$" ./package/easytier/Makefile || { echo "ERROR: EasyTier SHA256 写入失败" >&2; exit 1; }
echo "已选择上游版本: argon=$ARGON_TAG nikki-rs=$NIKKI_RS_TAG easytier=$ET_VER"
