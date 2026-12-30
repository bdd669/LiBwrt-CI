#!/bin/bash
# SPDX-License-Identifier: MIT
# AX6 v1.0 静态自检脚本（本地与 CI 共用）：脚本语法、JSON、默认全关、DNS 合法组合、红线约束、面板校验。
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WRT_DIR="${WRT_DIR:-}"
NIKKI_RS_SRC="${NIKKI_RS_SRC:-}"
CHECK_ZASHBOARD_ASSET="${CHECK_ZASHBOARD_ASSET:-0}"
BIN="${CONCORD_BIN:-}"
PROFILE="${1:-$ROOT/Config/concord/test-profile.yaml}"

echo '[1/6] Shell 与 JS 语法检查'
bash -n "$ROOT/Scripts/Packages.sh" "$ROOT/Scripts/Handles.sh" "$ROOT/Scripts/Settings.sh" "$ROOT/Scripts/test-concord.sh"
for f in "$ROOT"/.github/scripts/*.sh; do
	[ -f "$f" ] && bash -n "$f"
done
sh -n "$ROOT/Config/easytier/files/etc/init.d/easytier"
sh -n "$ROOT/Config/luci-app-ax6-maint/root/etc/init.d/ax6-maint"
sh -n "$ROOT/Config/luci-app-ax6-maint/root/usr/libexec/ax6-maint/reboot.sh"
sh -n "$ROOT/Config/luci-app-ax6-maint/root/usr/libexec/ax6-maint/clear-logs.sh"
if command -v node >/dev/null 2>&1; then
	node --check "$ROOT/Config/luci-app-easytier/htdocs/luci-static/resources/view/easytier/index.js"
	node --check "$ROOT/Config/luci-app-ax6-maint/htdocs/luci-static/resources/view/ax6-maint/index.js"
fi
echo '  OK'

echo '[2/6] JSON 语法检查'
for jf in \
	"$ROOT/Config/luci-app-easytier/root/usr/share/luci/menu.d/luci-app-easytier.json" \
	"$ROOT/Config/luci-app-easytier/root/usr/share/rpcd/acl.d/luci-app-easytier.json" \
	"$ROOT/Config/luci-app-ax6-maint/root/usr/share/luci/menu.d/luci-app-ax6-maint.json" \
	"$ROOT/Config/luci-app-ax6-maint/root/usr/share/rpcd/acl.d/luci-app-ax6-maint.json"; do
	jq empty "$jf"
done
echo '  OK'

echo '[3/6] 包定义、红线与默认值全关静态检查'
# Concord 包：ARCH 校验在 include package.mk 之后，DEPENDS 限定 aarch64||x86_64
test -f "$ROOT/Config/concord/Makefile"
grep -q '^PKG_NAME:=concord$' "$ROOT/Config/concord/Makefile"
grep -q 'b719544edbfd738bdb9582b32f2dc68800036606dc4ff15b57f9fc19280966a7' "$ROOT/Config/concord/Makefile"
grep -q 'DEPENDS:=@(aarch64||x86_64)' "$ROOT/Config/concord/Makefile"
PKG_MK_LINE=$(grep -n '^include \$(INCLUDE_DIR)/package.mk' "$ROOT/Config/concord/Makefile" | head -n1 | cut -d: -f1)
ARCH_CHK_LINE=$(grep -n 'ifeq (\$(ARCH),' "$ROOT/Config/concord/Makefile" | head -n1 | cut -d: -f1)
[ -n "$PKG_MK_LINE" ] && [ -n "$ARCH_CHK_LINE" ] && [ "$ARCH_CHK_LINE" -gt "$PKG_MK_LINE" ] || {
	echo "ERROR: Concord ARCH 校验必须在 include package.mk 之后" >&2
	exit 1
}

# Zashboard 包固定版本与 SHA256
test -f "$ROOT/Config/zashboard/Makefile"
grep -q '^PKG_NAME:=zashboard$' "$ROOT/Config/zashboard/Makefile"
grep -q '^PKG_VERSION:=3.30.0$' "$ROOT/Config/zashboard/Makefile"
grep -q '^PKG_HASH:=ec794e7c4daf4c839ecbc0a1292fdaf7bc7a6e3e4a4ce284db2b32379145c278$' "$ROOT/Config/zashboard/Makefile"

# EasyTier 默认不预置 config.toml 且 postinst 禁用开机自启
[ ! -e "$ROOT/Config/easytier/files/etc/easytier/config.toml" ]
grep -q 'rm -f "\$\${IPKG_INSTROOT}"/etc/rc.d/S\*easytier' "$ROOT/Config/easytier/Makefile"

# ax6-maint 默认全关
awk '
  /^config reboot/ { sec="reboot"; next }
  /^config logclear/ { sec="logclear"; next }
  /^[ \t]*option enabled/ { val[sec]=$3 }
  END {
    if (val["reboot"] != "\0470\047" || val["logclear"] != "\0470\047") exit 1
  }
' "$ROOT/Config/luci-app-ax6-maint/root/etc/config/ax6-maint"

# GENERAL.txt & IPQ807X-WIFI-YES.txt 红线检查
grep -q '^CONFIG_TARGET_MULTI_PROFILE=y$' "$ROOT/Config/GENERAL.txt"
grep -q '^CONFIG_TARGET_DEVICE_qualcommax_ipq807x_DEVICE_redmi_ax6-stock=y$' "$ROOT/Config/IPQ807X-WIFI-YES.txt"
grep -q '^CONFIG_PACKAGE_concord=y$' "$ROOT/Config/GENERAL.txt"
grep -q '^CONFIG_PACKAGE_zashboard=y$' "$ROOT/Config/GENERAL.txt"
grep -q '^CONFIG_PACKAGE_unzip=y$' "$ROOT/Config/GENERAL.txt"
grep -q '^CONFIG_PACKAGE_yq=y$' "$ROOT/Config/GENERAL.txt"
grep -q '^CONFIG_PACKAGE_kmod-nss-ifb=y$' "$ROOT/Config/GENERAL.txt"
grep -q '^CONFIG_PACKAGE_sqm-scripts-nss=y$' "$ROOT/Config/GENERAL.txt"
grep -q '^CONFIG_PACKAGE_luci-app-cpufreq=y$' "$ROOT/Config/GENERAL.txt"
grep -q '^CONFIG_PACKAGE_uboot-envtools=y$' "$ROOT/Config/GENERAL.txt"
grep -q '^CONFIG_PACKAGE_easytier=y$' "$ROOT/Config/GENERAL.txt"
grep -q '^CONFIG_PACKAGE_luci-app-easytier=y$' "$ROOT/Config/GENERAL.txt"
grep -q '^CONFIG_PACKAGE_luci-app-ax6-maint=y$' "$ROOT/Config/GENERAL.txt"
! grep -q '^CONFIG_PACKAGE_clash-rs=y$' "$ROOT/Config/GENERAL.txt"
! grep -qi 'turboacc\|flow_offload' "$ROOT/Config/GENERAL.txt"

# 补丁核心标记检查
PATCH="$ROOT/Config/patches/nikki-rs-concord.patch"
grep -q 'PROG="/usr/bin/concord"' "$PATCH"
grep -q 'concord --version' "$PATCH"
grep -q '/proc/uptime' "$PATCH"
grep -q 'manual stop (TERM/INT)' "$PATCH"
grep -q 'circuit breaker tripped' "$PATCH"
grep -q 'dns_respect_rules' "$PATCH"
grep -q 'https://dns.alidns.com/dns-query' "$PATCH"
grep -q 'update-cn-ip.sh' "$PATCH"
grep -q 'update-zashboard.sh' "$PATCH"
grep -q 'easytier_ip' "$PATCH"
grep -q '11010' "$PATCH"
grep -q "option api_secret ''" "$PATCH"
grep -q "option api_listen '127.0.0.1:9999'" "$PATCH"
# ucode 使用 POSIX ERE (regcomp REG_EXTENDED)，严禁非捕获分组 (?:
if grep -qF '(?:' "$PATCH"; then
	echo "ERROR: 补丁中存在 ucode POSIX ERE 不支持的 (?: 非捕获分组" >&2
	grep -nF '(?:' "$PATCH" >&2
	exit 1
fi
for UF in "$ROOT"/Config/luci-app-*/root/usr/share/rpcd/ucode/*; do
	[ -f "$UF" ] || continue
	if grep -qF '(?:' "$UF"; then
		echo "ERROR: $UF 存在 ucode POSIX ERE 不支持的 (?: 非捕获分组" >&2
		grep -nF '(?:' "$UF" >&2
		exit 1
	fi
done
echo '  OK'

echo '[4/6] 补丁后 Nikki RS 语法、默认全关与 DNS 合法组合校验'
CHECK_NIKKI_DIR=""
TMP_NIKKI=""
if [ -n "$WRT_DIR" ] && [ -d "$WRT_DIR/package/OpenWrt-nikki-rs" ]; then
	CHECK_NIKKI_DIR="$WRT_DIR/package/OpenWrt-nikki-rs"
elif [ -n "$NIKKI_RS_SRC" ] && [ -d "$NIKKI_RS_SRC" ]; then
	TMP_NIKKI="$(mktemp -d)"
	trap 'rm -rf "$TMP_NIKKI"' EXIT
	cp -a "$NIKKI_RS_SRC/." "$TMP_NIKKI/"
	patch -d "$TMP_NIKKI" -p1 --forward --batch --fuzz=0 --dry-run < "$PATCH" >/dev/null
	patch -d "$TMP_NIKKI" -p1 --forward --batch --fuzz=0 < "$PATCH" >/dev/null
	CHECK_NIKKI_DIR="$TMP_NIKKI"
fi

if [ -n "$CHECK_NIKKI_DIR" ]; then
	CONF="$CHECK_NIKKI_DIR/nikki-rs/files/nikki-rs.conf"
	# 默认值全部关闭 / 安全默认值检查
	grep -q "^[[:space:]]*option enabled '0'" "$CONF"
	grep -q "^[[:space:]]*option boot_start '0'" "$CONF"
	grep -q "^[[:space:]]*option test_profile '1'" "$CONF"
	grep -q "^[[:space:]]*option ui_internal '1'" "$CONF"
	grep -q "^[[:space:]]*option api_secret ''" "$CONF"
	grep -q "^[[:space:]]*option api_listen '127.0.0.1:9999'" "$CONF"
	grep -q "^[[:space:]]*option dns_respect_rules '0'" "$CONF"
	grep -q "^[[:space:]]*option bypass_china_mainland_ip '0'" "$CONF"
	grep -q "^[[:space:]]*option bypass_china_mainland_ip6 '0'" "$CONF"
	grep -q "^[[:space:]]*option china_mainland_ip_scheduled_update '0'" "$CONF"
	grep -q "^[[:space:]]*option scheduled_restart '0'" "$CONF"
	grep -q "^[[:space:]]*option scheduled_clear '0'" "$CONF"
	grep -q "^[[:space:]]*option tcp_mode 'tproxy'" "$CONF"
	grep -q "^[[:space:]]*option udp_mode 'tproxy'" "$CONF"
	# 校验 eBPF 默认关闭
	awk '
		/^config ebpf/ { in_ebpf=1; next }
		/^config / { in_ebpf=0 }
		in_ebpf && /option enabled/ { if ($3 != "\0470\047") exit 1; ok=1 }
		END { if (!ok) exit 1 }
	' "$CONF"
	# 校验 DNS 默认组合合法：respect-rules 为 0，或为 1 时必须有非空 proxy-server-nameserver
	awk '
		/option dns_respect_rules/ { rr=$3 }
		/list dns_proxy_server_nameservers/ { psn++ }
		END {
			if (rr != "\0470\047" && psn < 1) exit 1
		}
	' "$CONF"
	# 校验脚本与 JSON 语法
	sh -n "$CHECK_NIKKI_DIR/nikki-rs/files/nikki-rs.init"
	sh -n "$CHECK_NIKKI_DIR/nikki-rs/files/scripts/include.sh"
	sh -n "$CHECK_NIKKI_DIR/nikki-rs/files/scripts/supervise.sh"
	sh -n "$CHECK_NIKKI_DIR/nikki-rs/files/scripts/update-cn-ip.sh"
	sh -n "$CHECK_NIKKI_DIR/nikki-rs/files/scripts/update-zashboard.sh"
	jq empty "$CHECK_NIKKI_DIR/luci-app-nikki-rs/root/usr/share/luci/menu.d/luci-app-nikki-rs.json"
	jq empty "$CHECK_NIKKI_DIR/luci-app-nikki-rs/root/usr/share/rpcd/acl.d/luci-app-nikki-rs.json"
	if command -v node >/dev/null 2>&1; then
		for jf in "$CHECK_NIKKI_DIR/luci-app-nikki-rs/htdocs/luci-static/resources/tools/nikki-rs.js" \
			"$CHECK_NIKKI_DIR/luci-app-nikki-rs/htdocs/luci-static/resources/view/nikki-rs/"*.js; do
			node --check "$jf"
		done
	fi
	# 校验无 procd respawn、无 dnsmasq 触碰、无 clash-rs 页面文案残留、ucode 无 (?: 非捕获分组
	! grep -q 'procd_set_param respawn' "$CHECK_NIKKI_DIR/nikki-rs/files/nikki-rs.init"
	! grep -q 'dnsmasq' "$CHECK_NIKKI_DIR/nikki-rs/files/scripts/supervise.sh"
	! grep -q 'clash-rs' "$CHECK_NIKKI_DIR/luci-app-nikki-rs/htdocs/luci-static/resources/view/nikki-rs/app.js"
	! grep -q 'clash-rs' "$CHECK_NIKKI_DIR/luci-app-nikki-rs/po/zh_Hans/nikki-rs.po"
	if grep -rnF '(?:' "$CHECK_NIKKI_DIR/nikki-rs/files/ucode" "$CHECK_NIKKI_DIR/luci-app-nikki-rs/root/usr/share/rpcd/ucode"; then
		echo "ERROR: ucode 文件中存在 POSIX ERE 不支持的 (?: 非捕获分组" >&2
		exit 1
	fi
	echo '  OK'
else
	echo '  SKIP: 未设置 WRT_DIR 或 NIKKI_RS_SRC'
fi

echo '[5/6] Zashboard 面板资源校验'
if [ "$CHECK_ZASHBOARD_ASSET" = "1" ]; then
	ZASH_VER=$(sed -n 's/^PKG_VERSION:=//p' "$ROOT/Config/zashboard/Makefile")
	ZASH_HASH=$(sed -n 's/^PKG_HASH:=//p' "$ROOT/Config/zashboard/Makefile")
	ZASH_URL="https://github.com/Zephyruso/zashboard/releases/download/v${ZASH_VER}/dist-no-fonts.zip"
	ZTMP="$(mktemp -d)"
	curl -sSfL -m 60 -o "$ZTMP/dist.zip" "$ZASH_URL"
	GOT_HASH=$(sha256sum "$ZTMP/dist.zip" | awk '{print $1}')
	[ "$GOT_HASH" = "$ZASH_HASH" ] || { echo "ERROR: Zashboard SHA256 不匹配 ($GOT_HASH != $ZASH_HASH)" >&2; rm -rf "$ZTMP"; exit 1; }
	unzip -q "$ZTMP/dist.zip" -d "$ZTMP/ui"
	UI_ROOT="$ZTMP/ui"
	[ -f "$UI_ROOT/index.html" ] || UI_ROOT="$ZTMP/ui/dist"
	test -s "$UI_ROOT/index.html"
	test -d "$UI_ROOT/assets"
	[ -n "$(find "$UI_ROOT/assets" -name '*.js' | head -n1)" ]
	rm -rf "$ZTMP"
	echo "  OK (v${ZASH_VER} index.html + assets/ 校验通过)"
else
	echo '  SKIP: 设置 CHECK_ZASHBOARD_ASSET=1 可在线核验面板归档'
fi

echo '[6/6] Concord profile 校验（可选）'
if [ -n "$BIN" ] && [ -x "$BIN" ]; then
	"$BIN" -t -c "$PROFILE"
	echo '  OK'
else
	echo '  SKIP: 未设置可执行的 CONCORD_BIN（本机无 musl loader 时可跳过）'
fi
