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

# EasyTier 默认不预置 config.toml、postinst 禁用开机自启、respawn 有限次、无 phone.toml.example
[ ! -e "$ROOT/Config/easytier/files/etc/easytier/config.toml" ]
[ ! -e "$ROOT/Config/easytier/files/etc/easytier/phone.toml.example" ]
grep -q 'rm -f "\$\${IPKG_INSTROOT}"/etc/rc.d/S\*easytier' "$ROOT/Config/easytier/Makefile"
grep -q 'procd_set_param respawn 3600 5 5' "$ROOT/Config/easytier/files/etc/init.d/easytier"
! grep -q 'procd_set_param respawn 3600 5 0' "$ROOT/Config/easytier/files/etc/init.d/easytier"

# ax6-maint 默认全关、声明 conffiles、保留 S98ax6-maint 以注册 procd reload trigger（严禁 postinst 删符号）
awk '
  /^config reboot/ { sec="reboot"; next }
  /^config logclear/ { sec="logclear"; next }
  /^[ \t]*option enabled/ { val[sec]=$3 }
  END {
    if (val["reboot"] != "\0470\047" || val["logclear"] != "\0470\047") exit 1
  }
' "$ROOT/Config/luci-app-ax6-maint/root/etc/config/ax6-maint"
grep -q '^/etc/config/ax6-maint$' "$ROOT/Config/luci-app-ax6-maint/Makefile"
! grep -q 'S\*ax6-maint' "$ROOT/Config/luci-app-ax6-maint/Makefile"

# SQM 出厂默认补丁检查：script=nss-zk.qos、interface=wan、速率=0、enabled=0
SQM_DEF_PATCH="$ROOT/Config/patches/sqm-scripts-defaults.patch"
test -f "$SQM_DEF_PATCH"
grep -q "^[ +]        option enabled '0'$" "$SQM_DEF_PATCH"
grep -q "^+        option interface 'wan'$" "$SQM_DEF_PATCH"
grep -q "^+        option download '0'$" "$SQM_DEF_PATCH"
grep -q "^+        option upload '0'$" "$SQM_DEF_PATCH"
grep -q "^+        option script 'nss-zk.qos'$" "$SQM_DEF_PATCH"
grep -q "uci -q set network.wan.mtu='1492'" "$ROOT/Scripts/Handles.sh"
grep -q "uci -q set network.wan6.mtu='1492'" "$ROOT/Scripts/Handles.sh"
! grep -q 'network.wan.proto.*pppoe' "$ROOT/Scripts/Handles.sh"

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
! grep -q '^CONFIG_PACKAGE_libstdcpp=y$' "$ROOT/Config/GENERAL.txt"
for DROP_NFT in arp bridge connlimit dup-inet netdev queue xfrm; do
	! grep -q "^CONFIG_PACKAGE_kmod-nft-${DROP_NFT}=y$" "$ROOT/Config/GENERAL.txt"
done
! grep -q '^CONFIG_PACKAGE_clash-rs=y$' "$ROOT/Config/GENERAL.txt"
! grep -qi 'turboacc\|flow_offload' "$ROOT/Config/GENERAL.txt"

# 补丁核心标记检查
PATCH="$ROOT/Config/patches/nikki-rs-concord.patch"
grep -q 'PROG="/usr/bin/concord"' "$PATCH"
grep -q 'concord --version' "$PATCH"
grep -q 'procd_set_param respawn 3600 5 5' "$PATCH"
grep -q 'failopen_cleanup' "$PATCH"
grep -q 'reloading.flag' "$PATCH"
grep -q 'dns_respect_rules' "$PATCH"
grep -q 'https://dns.alidns.com/dns-query' "$PATCH"
grep -q 'update-cn-ip.sh' "$PATCH"
grep -q 'update-zashboard.sh' "$PATCH"
grep -q 'easytier_ip' "$PATCH"
grep -q '11010' "$PATCH"
grep -q "option api_secret ''" "$PATCH"
grep -q "option api_listen '127.0.0.1:9999'" "$PATCH"
# 防回归：除 easytier 外，仓库与补丁不得删 S*ax6-maint / S*nikki-rs，也不得在 nikki-rs.init 自动 disable/enable 删改符号
if grep -rnE 'S\*ax6-maint|S\*nikki-rs' --exclude='test-concord.sh' "$ROOT/Config" "$ROOT/Scripts"; then
	echo "ERROR: 严禁在 postinst/脚本中删除 S*ax6-maint 或 S*nikki-rs（会破坏 procd reload trigger）" >&2
	exit 1
fi
if grep -qE '/etc/init\.d/nikki-rs (disable|enable)' "$PATCH"; then
	echo "ERROR: 补丁中严禁在 nikki-rs.init 自动执行 enable/disable 删改 S99nikki-rs" >&2
	exit 1
fi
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
	# 默认值全部关闭 / 安全默认值检查（精确限定 config config 'config' 区块的主开关）
	awk '
		/^config config \047config\047/ { in_cfg=1; next }
		/^config / { in_cfg=0 }
		in_cfg && $1 == "option" && $2 == "enabled" { en=$3; has_en=1 }
		in_cfg && $1 == "option" && $2 == "boot_start" { bs=$3; has_bs=1 }
		END {
			if (!has_en || en != "\0470\047" || !has_bs || bs != "\0470\047") exit 1
		}
	' "$CONF"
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
	# 无占位订阅 example.com、无历史时间戳、预置 rule_provider 全部默认关
	! grep -q 'example\.com' "$CONF"
	! grep -q '2026-08-10' "$CONF"
	awk '
		/^config rule_provider/ { in_rp=1; n++; next }
		/^config / { in_rp=0 }
		in_rp && /option enabled/ { if ($3 != "\0470\047") exit 1 }
		in_rp && /option scheduled_update/ { if ($3 != "\0470\047") exit 1 }
		in_rp && /option success/ { if ($3 != "\0470\047") exit 1 }
		in_rp && /option update / { exit 1 }
		END { if (n != 9) exit 1 }
	' "$CONF"
	# migrate.sh 已删除；保留 S99nikki-rs 与 boot_func() 注册 reload trigger，严禁 postinst/init 删符号
	[ ! -e "$CHECK_NIKKI_DIR/nikki-rs/files/uci-defaults/migrate.sh" ]
	! grep -q 'migrate\.sh' "$CHECK_NIKKI_DIR/nikki-rs/Makefile"
	! grep -q 'S\*nikki-rs' "$CHECK_NIKKI_DIR/nikki-rs/Makefile"
	! grep -qE '/etc/init\.d/nikki-rs (disable|enable)' "$CHECK_NIKKI_DIR/nikki-rs/files/nikki-rs.init"
	grep -q 'rc_procd :' "$CHECK_NIKKI_DIR/nikki-rs/files/nikki-rs.init"
	# 若在 CI 构建目录运行，校验 SQM 默认值补丁已注入
	if [ -n "$WRT_DIR" ]; then
		SQM_INJ="$WRT_DIR/feeds/packages/net/sqm-scripts/patches/002-ax6-sqm-defaults.patch"
		if [ ! -f "$SQM_INJ" ]; then
			SQM_INJ=$(find "$WRT_DIR/feeds" -maxdepth 6 -path '*/sqm-scripts/patches/002-ax6-sqm-defaults.patch' -print -quit 2>/dev/null || true)
		fi
		[ -n "$SQM_INJ" ] && [ -f "$SQM_INJ" ] || { echo "ERROR: 缺少 SQM 默认值补丁 002-ax6-sqm-defaults.patch" >&2; exit 1; }
		cmp -s "$SQM_DEF_PATCH" "$SQM_INJ"
	fi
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
	# 校验原生 procd 托管、无外部 supervise.sh、无 core-log-offset、无 cron 逻辑、无 clash-rs 文案残留
	[ ! -e "$CHECK_NIKKI_DIR/nikki-rs/files/scripts/supervise.sh" ]
	! grep -q 'supervise\.sh' "$CHECK_NIKKI_DIR/nikki-rs/Makefile"
	grep -q 'procd_set_param respawn 3600 5 5' "$CHECK_NIKKI_DIR/nikki-rs/files/nikki-rs.init"
	! grep -q 'trap "kill -HUP' "$CHECK_NIKKI_DIR/nikki-rs/files/nikki-rs.init"
	grep -q "option rlimit_nofile_soft '1048576'" "$CONF"
	grep -q "option rlimit_nofile_hard '1048576'" "$CONF"
	grep -q '^define Package/nikki-rs/prerm$' "$CHECK_NIKKI_DIR/nikki-rs/Makefile"
	! grep -q 'core-log-offset' "$CHECK_NIKKI_DIR/nikki-rs/files/nikki-rs.init"
	! grep -q '/etc/crontabs/root' "$CHECK_NIKKI_DIR/nikki-rs/files/nikki-rs.init"
	grep -q 'del(.ebpf) | del(.external-ui-url)' "$CHECK_NIKKI_DIR/nikki-rs/files/nikki-rs.init"
	! grep -q "config\['external-ui-url'\]" "$CHECK_NIKKI_DIR/nikki-rs/files/ucode/mixin.uc"
	! grep -q 'clash-rs' "$CHECK_NIKKI_DIR/luci-app-nikki-rs/htdocs/luci-static/resources/view/nikki-rs/app.js"
	! grep -q 'clash-rs' "$CHECK_NIKKI_DIR/luci-app-nikki-rs/po/zh_Hans/nikki-rs.po"
	# P0/P1/P2 防回归：独立 routing-mark 7894 (0x1ed6)、未启用 rule_provider 过滤、大陆绕过联动、清 unknown key、tmpfs 状态与日志留证
	grep -q '^routing-mark: 7894$' "$CHECK_NIKKI_DIR/nikki-rs/files/default.yaml"
	! grep -qE '^(quic|cors-allow-origins):' "$CHECK_NIKKI_DIR/nikki-rs/files/default.yaml"
	grep -q "^[[:space:]]*option user_agent 'clash\.meta'" "$CONF"
	grep -q "^[[:space:]]*option clear_at_stop '0'" "$CONF"
	grep -q 'const routing_mark = 7894;' "$CHECK_NIKKI_DIR/nikki-rs/files/ucode/mixin.uc"
	! grep -E "config\['routing-mark'\][[:space:]]*=.*tproxy_fw_mark|routing_mark[[:space:]]*=.*tproxy_fw_mark" "$CHECK_NIKKI_DIR/nikki-rs/files/ucode/mixin.uc" | grep -v '^[[:space:]]*//' | grep -q .
	grep -q 'filter_active_rulesets' "$CHECK_NIKKI_DIR/nikki-rs/files/ucode/mixin.uc"
	grep -q 'cn_fakeip_link' "$CHECK_NIKKI_DIR/nikki-rs/files/ucode/mixin.uc"
	grep -q './providers/rule/%s.%s' "$CHECK_NIKKI_DIR/nikki-rs/files/ucode/mixin.uc"
	! grep -q "config\['quic'\]" "$CHECK_NIKKI_DIR/nikki-rs/files/ucode/mixin.uc"
	! grep -q "config\['tun'\]\['enable-tcp'\]" "$CHECK_NIKKI_DIR/nikki-rs/files/ucode/mixin.uc"
	! grep -q "config\['dns'\]\['black-filter'\]" "$CHECK_NIKKI_DIR/nikki-rs/files/ucode/mixin.uc"
	grep -q 'CORE_HOME_DIR="/tmp/nikki-rs-core"' "$CHECK_NIKKI_DIR/nikki-rs/files/scripts/include.sh"
	grep -q 'LIFECYCLE_LOG_PATH' "$CHECK_NIKKI_DIR/nikki-rs/files/scripts/include.sh"
	grep -q 'config apply failed' "$CHECK_NIKKI_DIR/nikki-rs/files/nikki-rs.init"
	grep -q 'with(select(.dns2 == null); del(.dns2))' "$CHECK_NIKKI_DIR/nikki-rs/files/nikki-rs.init"
	grep -q 'with(select(.ecmp == null); del(.ecmp))' "$CHECK_NIKKI_DIR/nikki-rs/files/nikki-rs.init"
	grep -q "mark: '0x1ed6'" "$CHECK_NIKKI_DIR/nikki-rs/files/ucode/hijack.ut"
	! grep -q "push(bypass_fwmark, { mark: tproxy_fw_mark" "$CHECK_NIKKI_DIR/nikki-rs/files/ucode/hijack.ut"
	! grep -q "value('concord')" "$CHECK_NIKKI_DIR/luci-app-nikki-rs/htdocs/luci-static/resources/view/nikki-rs/profile.js"
	! grep -q "value('concord')" "$CHECK_NIKKI_DIR/luci-app-nikki-rs/htdocs/luci-static/resources/view/nikki-rs/mixin.js"
	grep -q "o.default = 'clash.meta';" "$CHECK_NIKKI_DIR/luci-app-nikki-rs/htdocs/luci-static/resources/view/nikki-rs/profile.js"
	! grep -q -- '--oauth2-bearer' "$CHECK_NIKKI_DIR/luci-app-nikki-rs/root/usr/share/rpcd/ucode/luci.nikki-rs"
	grep -q 'curl -K ' "$CHECK_NIKKI_DIR/luci-app-nikki-rs/root/usr/share/rpcd/ucode/luci.nikki-rs"
	! grep -q '"luci.nikki-rs": \[ "\*" \]' "$CHECK_NIKKI_DIR/luci-app-nikki-rs/root/usr/share/rpcd/acl.d/luci-app-nikki-rs.json"
	grep -q 'acquire_lock' "$CHECK_NIKKI_DIR/nikki-rs/files/nikki-rs.init"
	grep -q 'cleanup 1' "$CHECK_NIKKI_DIR/nikki-rs/files/nikki-rs.init"
	grep -q 'reloading.flag' "$CHECK_NIKKI_DIR/nikki-rs/files/nikki-rs.init"
	grep -q 'log "App" "Stopped."' "$CHECK_NIKKI_DIR/nikki-rs/files/nikki-rs.init"
	grep -q '=== start ' "$CHECK_NIKKI_DIR/nikki-rs/files/nikki-rs.init"
	grep -q 'isLoopback' "$CHECK_NIKKI_DIR/luci-app-nikki-rs/htdocs/luci-static/resources/tools/nikki-rs.js"
	if grep -rnF '(?:' "$CHECK_NIKKI_DIR/nikki-rs/files/ucode" "$CHECK_NIKKI_DIR/luci-app-nikki-rs/root/usr/share/rpcd/ucode"; then
		echo "ERROR: ucode 文件中存在 POSIX ERE 不支持的 (?: 非捕获分组" >&2
		exit 1
	fi
	# P0/P2 Mock 行为校验：验证 rule_provider 过滤、大陆绕过 fake-ip 联动、以及 routing-mark 独立于 0x82
	if command -v node >/dev/null 2>&1; then
		node - "$CHECK_NIKKI_DIR/nikki-rs/files/ucode/mixin.uc" <<'NODE_EOF'
const fs = require('fs');
const src = fs.readFileSync(process.argv[2], 'utf8');
const start = src.indexOf('const cn_bypass_on');
const end = src.indexOf('print(trim_all(config));');
if (start < 0 || end < 0 || end <= start) {
  console.error('ERROR: 未在 mixin.uc 找到 P0/P2 尾段逻辑');
  process.exit(1);
}
const snippet = src.slice(start, end)
  .replace(/for\s*\(\s*let\s+(\w+)\s+in\s+(\[[^\]]+\])\s*\)/g, 'for (let $1 of $2)');
function runCase(rpEnabled, cnBypass) {
  const uciData = {
    mixin: { rule_provider: '1' },
    proxy: { bypass_china_mainland_ip: cnBypass ? '1' : '0', bypass_china_mainland_ip6: '0' },
    routing: { tproxy_fw_mark: '0x82' },
    rule_providers: [
      { name: 'geosite-cn', enabled: rpEnabled ? '1' : '0' },
      { name: 'apple-cn', enabled: '0' },
      { name: 'ads', enabled: '0' },
    ],
  };
  const uci = {
    get: (_pkg, sec, opt) => (uciData[sec] && uciData[sec][opt]) ?? null,
    foreach: (_pkg, type, cb) => {
      if (type === 'rule_provider') uciData.rule_providers.forEach(cb);
    },
  };
  const uci_bool = (v) => v === '1' || v === 1 || v === true;
  const type = (x) => (Array.isArray(x) ? 'array' : typeof x);
  const filter = (arr, fn) => arr.filter(fn);
  const match = (s, re) => s.match(re);
  const length = (x) => x.length;
  const index = (arr, val) => arr.indexOf(val);
  const push = (arr, ...vals) => arr.push(...vals);
  const config = {
    dns: {
      enable: true,
      'enhanced-mode': 'fake-ip',
      'fake-ip-filter': ['+.lan', 'rule-set:geosite-cn', 'rule-set:custom-sub'],
    },
  };
  new Function('uci', 'uci_bool', 'type', 'filter', 'match', 'length', 'index', 'push', 'config', snippet)(
    uci, uci_bool, type, filter, match, length, index, push, config
  );
  return config;
}
const c0 = runCase(false, false);
if (!c0.dns['fake-ip-filter'].includes('+.lan') ||
    c0.dns['fake-ip-filter'].includes('rule-set:geosite-cn') ||
    !c0.dns['fake-ip-filter'].includes('rule-set:custom-sub') ||
    c0['rule-providers'] != null ||
    c0['routing-mark'] !== 7894 ||
    c0.dns['listen-routing-mark'] !== 7894) {
  console.error('ERROR: Mock 用例 1（全关 / 0x82）失败:', JSON.stringify(c0));
  process.exit(1);
}
const c1 = runCase(true, false);
if (!c1.dns['fake-ip-filter'].includes('rule-set:geosite-cn') || c1['routing-mark'] !== 7894) {
  console.error('ERROR: Mock 用例 2（rule_provider=1）失败:', JSON.stringify(c1));
  process.exit(1);
}
const c2 = runCase(false, true);
if (!c2.dns['fake-ip-filter'].includes('rule-set:geosite-cn') ||
    !c2['rule-providers']?.['geosite-cn'] ||
    c2['rule-providers']['geosite-cn'].path !== './providers/rule/geosite-cn.mrs' ||
    !c2.dns['nameserver-policy']?.['rule-set:geosite-cn']) {
  console.error('ERROR: Mock 用例 3（CN 绕过+fake-ip 联动）失败:', JSON.stringify(c2));
  process.exit(1);
}
NODE_EOF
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
