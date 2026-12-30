#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (C) 2026

set -euo pipefail

# 在 wrt 源码目录执行；feeds 已安装，尚未追加 .config 和 make defconfig。
WRT_DIR="${GITHUB_WORKSPACE}/wrt"
SQM_FORK_SRC="${GITHUB_WORKSPACE}/Config/nss-zk.qos"
SQM_PATCH_SRC="${GITHUB_WORKSPACE}/Config/patches/sqm-scripts-11-sqm.patch"
SQM_DEFAULTS_PATCH_SRC="${GITHUB_WORKSPACE}/Config/patches/sqm-scripts-defaults.patch"
NIKKI_RS_CONCORD_PATCH="${GITHUB_WORKSPACE}/Config/patches/nikki-rs-concord.patch"

[ -d "$WRT_DIR" ] || { echo "ERROR: 未找到源码目录 $WRT_DIR" >&2; exit 1; }
[ -f "$SQM_FORK_SRC" ] || { echo "ERROR: 未找到 $SQM_FORK_SRC" >&2; exit 1; }
[ -f "$SQM_PATCH_SRC" ] || { echo "ERROR: 未找到 $SQM_PATCH_SRC" >&2; exit 1; }
[ -f "$SQM_DEFAULTS_PATCH_SRC" ] || { echo "ERROR: 未找到 $SQM_DEFAULTS_PATCH_SRC" >&2; exit 1; }
[ -f "$NIKKI_RS_CONCORD_PATCH" ] || { echo "ERROR: 未找到 $NIKKI_RS_CONCORD_PATCH" >&2; exit 1; }

# 1. 启用内核 IKCONFIG（GENERAL.txt 写 CONFIG_KERNEL_* 会被 defconfig 丢弃，直接改内核 config 文件）
for KCFG in "$WRT_DIR"/target/linux/generic/config-6.*; do
	[ -f "$KCFG" ] || continue
	sed -i \
		-e 's|^# CONFIG_IKCONFIG is not set|CONFIG_IKCONFIG=y|' \
		-e 's|^# CONFIG_IKCONFIG_PROC is not set|CONFIG_IKCONFIG_PROC=y|' \
		"$KCFG"
	grep -q '^CONFIG_IKCONFIG=y' "$KCFG" || echo 'CONFIG_IKCONFIG=y' >> "$KCFG"
	grep -q '^CONFIG_IKCONFIG_PROC=y' "$KCFG" || echo 'CONFIG_IKCONFIG_PROC=y' >> "$KCFG"
	echo "已启用 IKCONFIG: $KCFG"
done

# 1b. Nikki RS 外壳适配 Concord（强校验：先 dry-run 再 apply，失败立即 exit 1）
NIKKI_RS_DIR=$(find "$WRT_DIR/package" -maxdepth 2 -type d -name 'OpenWrt-nikki-rs' -print -quit 2>/dev/null || true)
[ -n "$NIKKI_RS_DIR" ] && [ -d "$NIKKI_RS_DIR" ] || { echo "ERROR: 未找到 OpenWrt-nikki-rs 包目录" >&2; exit 1; }
if ! grep -q '^PROG="/usr/bin/concord"' "$NIKKI_RS_DIR/nikki-rs/files/nikki-rs.init"; then
	if ! patch -d "$NIKKI_RS_DIR" -p1 --forward --batch --fuzz=0 --dry-run < "$NIKKI_RS_CONCORD_PATCH"; then
		echo "ERROR: Nikki RS Concord 适配补丁 dry-run 失败，中断构建" >&2
		exit 1
	fi
	if ! patch -d "$NIKKI_RS_DIR" -p1 --forward --batch --fuzz=0 < "$NIKKI_RS_CONCORD_PATCH"; then
		echo "ERROR: Nikki RS Concord 适配补丁应用失败，中断构建" >&2
		exit 1
	fi
fi
grep -q '^PROG="/usr/bin/concord"' "$NIKKI_RS_DIR/nikki-rs/files/nikki-rs.init" || { echo "ERROR: Nikki RS init PROG 未切换为 concord" >&2; exit 1; }
grep -q 'procd_set_param respawn 3600 5 5' "$NIKKI_RS_DIR/nikki-rs/files/nikki-rs.init" || { echo "ERROR: nikki-rs 未使用原生 procd respawn 3600 5 5" >&2; exit 1; }
grep -q 'failopen_cleanup' "$NIKKI_RS_DIR/nikki-rs/files/nikki-rs.init" || { echo "ERROR: nikki-rs 缺少异常退出 failopen_cleanup" >&2; exit 1; }
[ ! -e "$NIKKI_RS_DIR/nikki-rs/files/scripts/supervise.sh" ] || { echo "ERROR: 不应保留外部 supervise.sh" >&2; exit 1; }
! grep -q 'core-log-offset' "$NIKKI_RS_DIR/nikki-rs/files/nikki-rs.init" || { echo "ERROR: 不应保留 core-log-offset" >&2; exit 1; }
! grep -q '/etc/crontabs/root' "$NIKKI_RS_DIR/nikki-rs/files/nikki-rs.init" || { echo "ERROR: nikki-rs.init 不应再读写 crontab" >&2; exit 1; }
grep -q 'del(.ebpf) | del(.external-ui-url)' "$NIKKI_RS_DIR/nikki-rs/files/nikki-rs.init" || { echo "ERROR: 缺少无条件清理 external-ui-url" >&2; exit 1; }
grep -q 'reloading.flag' "$NIKKI_RS_DIR/nikki-rs/files/nikki-rs.init" || { echo "ERROR: 缺少 reload 与 stop 区分标记 reloading.flag" >&2; exit 1; }
grep -q '+concord' "$NIKKI_RS_DIR/nikki-rs/Makefile" || { echo "ERROR: nikki-rs 依赖未切换为 concord" >&2; exit 1; }
grep -q 'cleanup_hijack_rules' "$NIKKI_RS_DIR/nikki-rs/files/nikki-rs.init" || { echo "ERROR: hijack 失败清理逻辑缺失" >&2; exit 1; }
grep -q 'proxy-server-nameserver' "$NIKKI_RS_DIR/nikki-rs/files/nikki-rs.init" || { echo "ERROR: DNS 兜底校验缺失" >&2; exit 1; }
grep -q 'config apply failed' "$NIKKI_RS_DIR/nikki-rs/files/nikki-rs.init" || { echo "ERROR: 缺少运行期 apply 拒载兜底检查" >&2; exit 1; }
grep -q 'with(select(.dns2 == null); del(.dns2))' "$NIKKI_RS_DIR/nikki-rs/files/nikki-rs.init" || { echo "ERROR: 缺少 yq dns2 null 键清理" >&2; exit 1; }
grep -q 'with(select(.ecmp == null); del(.ecmp))' "$NIKKI_RS_DIR/nikki-rs/files/nikki-rs.init" || { echo "ERROR: 缺少 yq ecmp null 键清理" >&2; exit 1; }
grep -q 'concord --version' "$NIKKI_RS_DIR/luci-app-nikki-rs/root/usr/share/rpcd/ucode/luci.nikki-rs" || { echo "ERROR: LuCI 版本查询未切换为 concord" >&2; exit 1; }
[ -f "$NIKKI_RS_DIR/nikki-rs/files/scripts/update-cn-ip.sh" ] || { echo "ERROR: 缺少 update-cn-ip.sh" >&2; exit 1; }
[ -f "$NIKKI_RS_DIR/nikki-rs/files/scripts/update-zashboard.sh" ] || { echo "ERROR: 缺少 update-zashboard.sh" >&2; exit 1; }
! grep -q 'clash-rs' "$NIKKI_RS_DIR/luci-app-nikki-rs/htdocs/luci-static/resources/view/nikki-rs/app.js" || { echo "ERROR: app.js 仍残留 clash-rs 文案" >&2; exit 1; }
grep -q 'const routing_mark = 7894' "$NIKKI_RS_DIR/nikki-rs/files/ucode/mixin.uc" || { echo "ERROR: routing-mark 非独立 7894" >&2; exit 1; }
! grep -E "config\['routing-mark'\][[:space:]]*=.*tproxy_fw_mark|routing_mark[[:space:]]*=.*tproxy_fw_mark" "$NIKKI_RS_DIR/nikki-rs/files/ucode/mixin.uc" | grep -v '^[[:space:]]*//' | grep -q . || { echo "ERROR: routing-mark 仍被 tproxy_fw_mark 覆写" >&2; exit 1; }
grep -q 'filter_active_rulesets' "$NIKKI_RS_DIR/nikki-rs/files/ucode/mixin.uc" || { echo "ERROR: rule-set 过滤缺失" >&2; exit 1; }
grep -q 'cn_fakeip_link' "$NIKKI_RS_DIR/nikki-rs/files/ucode/mixin.uc" || { echo "ERROR: 大陆 IP 绕过与 fake-ip 联动缺失" >&2; exit 1; }
grep -q './providers/rule/%s.%s' "$NIKKI_RS_DIR/nikki-rs/files/ucode/mixin.uc" || { echo "ERROR: rule-providers 未使用相对路径 ./providers/rule/" >&2; exit 1; }
grep -q "0x1ed6" "$NIKKI_RS_DIR/nikki-rs/files/ucode/hijack.ut" || { echo "ERROR: hijack.ut 缺少独立 routing-mark 0x1ed6 放行" >&2; exit 1; }
! grep -q "push(bypass_fwmark, { mark: tproxy_fw_mark" "$NIKKI_RS_DIR/nikki-rs/files/ucode/hijack.ut" || { echo "ERROR: hijack.ut 严禁把 tproxy_fw_mark 加入 bypass_fwmark" >&2; exit 1; }
! grep -q "value('concord')" "$NIKKI_RS_DIR/luci-app-nikki-rs/htdocs/luci-static/resources/view/nikki-rs/profile.js" || { echo "ERROR: profile.js UA 下拉含 concord" >&2; exit 1; }
! grep -q "value('concord')" "$NIKKI_RS_DIR/luci-app-nikki-rs/htdocs/luci-static/resources/view/nikki-rs/mixin.js" || { echo "ERROR: mixin.js UA 下拉含 concord" >&2; exit 1; }
! grep -q -- '--oauth2-bearer' "$NIKKI_RS_DIR/luci-app-nikki-rs/root/usr/share/rpcd/ucode/luci.nikki-rs" || { echo "ERROR: luci.nikki-rs api 仍把密钥暴露在命令行" >&2; exit 1; }
grep -q 'curl -K ' "$NIKKI_RS_DIR/luci-app-nikki-rs/root/usr/share/rpcd/ucode/luci.nikki-rs" || { echo "ERROR: luci.nikki-rs api 未使用 curl -K 配置文件" >&2; exit 1; }
grep -q 'acquire_lock' "$NIKKI_RS_DIR/nikki-rs/files/nikki-rs.init" || { echo "ERROR: nikki-rs.init 缺少并发锁" >&2; exit 1; }
grep -q '=== start ' "$NIKKI_RS_DIR/nikki-rs/files/nikki-rs.init" || { echo "ERROR: nikki-rs.init 缺少 core.log 启动分隔行" >&2; exit 1; }
grep -q 'isLoopback' "$NIKKI_RS_DIR/luci-app-nikki-rs/htdocs/luci-static/resources/tools/nikki-rs.js" || { echo "ERROR: openDashboard 缺少 127.0.0.1 回环提示保护" >&2; exit 1; }
echo "已强校验并应用 Nikki RS Concord 适配补丁: $NIKKI_RS_DIR"

# 2. 替换为 AX6 fork 优化版 nss-zk.qos（去除 tc 不支持的 ECN 传参报错噪音）
FEED_SQM="$WRT_DIR/feeds/sqm_scripts_nss/sqm-scripts-nss/files/nss-zk.qos"
if [ ! -f "$FEED_SQM" ]; then
	FEED_SQM=$(find "$WRT_DIR/feeds" \( -path "*sqm-scripts-nss*" -o -path "*sqm_scripts_nss*" \) -name 'nss-zk.qos' -print -quit 2>/dev/null || true)
fi
[ -n "$FEED_SQM" ] && [ -f "$FEED_SQM" ] || { echo "ERROR: 未找到 feeds 中 sqm-scripts-nss 的 nss-zk.qos" >&2; exit 1; }
cp "$SQM_FORK_SRC" "$FEED_SQM"
cmp -s "$SQM_FORK_SRC" "$FEED_SQM" || { echo "ERROR: SQM fork 替换后校验不一致" >&2; exit 1; }
echo "已内嵌 SQM fork 脚本: $FEED_SQM"

# 3. 修复上游 SQM hotplug 环境变量泄漏与 wan6 误停 wan，并修正默认 /etc/config/sqm（wan / nss-zk.qos / 速率 0 / 默认关）
grep -q '^--- ' "$SQM_PATCH_SRC" && grep -q '^+++ ' "$SQM_PATCH_SRC" || { echo "ERROR: SQM hotplug 补丁格式异常" >&2; exit 1; }
grep -q '^--- ' "$SQM_DEFAULTS_PATCH_SRC" && grep -q '^+++ ' "$SQM_DEFAULTS_PATCH_SRC" || { echo "ERROR: SQM 默认值补丁格式异常" >&2; exit 1; }
SQM_PKG_DIR="$WRT_DIR/feeds/packages/net/sqm-scripts"
if [ ! -d "$SQM_PKG_DIR" ]; then
	SQM_PKG_DIR=$(find "$WRT_DIR/feeds" -maxdepth 4 -type d -name 'sqm-scripts' -print -quit 2>/dev/null || true)
fi
[ -n "$SQM_PKG_DIR" ] && [ -d "$SQM_PKG_DIR" ] || { echo "ERROR: 未找到 feeds 中 sqm-scripts 包目录" >&2; exit 1; }
mkdir -p "$SQM_PKG_DIR/patches"
install -m 644 "$SQM_PATCH_SRC" "$SQM_PKG_DIR/patches/001-ax6-hotplug-env.patch"
install -m 644 "$SQM_DEFAULTS_PATCH_SRC" "$SQM_PKG_DIR/patches/002-ax6-sqm-defaults.patch"
echo "已注入 SQM 补丁: 001-ax6-hotplug-env.patch, 002-ax6-sqm-defaults.patch"

# 4. Go 二进制剥离调试符号（默认 golang-package.mk 未传 -s -w，yq 体积可明显减小）
YQ_MK="$WRT_DIR/feeds/packages/utils/yq/Makefile"
if [ -f "$YQ_MK" ]; then
	if ! grep -q '^GO_PKG_LDFLAGS:=' "$YQ_MK"; then
		sed -i '0,/^include .*golang-package.mk/s//GO_PKG_LDFLAGS:=-s -w\n&/' "$YQ_MK"
	fi
	grep -q '^GO_PKG_LDFLAGS:=-s -w$' "$YQ_MK" || { echo "ERROR: 无法为 $YQ_MK 添加 -s -w" >&2; exit 1; }
	echo "已为 Go 包增加 -s -w 剥离符号: $YQ_MK"
fi

# 5. ttyd 默认关闭（保留包，可在 LuCI 启用）：在包默认配置写入 enable='0'
TTYD_CFG=$(find "$WRT_DIR/feeds" -path '*/ttyd/files/ttyd.config' -print -quit 2>/dev/null || true)
[ -n "$TTYD_CFG" ] && [ -f "$TTYD_CFG" ] || { echo "ERROR: 未找到 feeds 中 ttyd.config" >&2; exit 1; }
if grep -q "^[[:space:]]*option enable" "$TTYD_CFG"; then
	sed -i "s|^[[:space:]]*option enable.*|\toption enable '0'|" "$TTYD_CFG"
else
	printf "\toption enable '0'\n" >> "$TTYD_CFG"
fi
grep -q "option enable '0'" "$TTYD_CFG" || { echo "ERROR: ttyd 默认关闭写入失败" >&2; exit 1; }
echo "已设置 ttyd 默认关闭: $TTYD_CFG"

# 6. default-settings 的 DEPENDS:=+luci 会拉回 luci 元包（进而带入 package-manager）
#    改为依赖 luci-light，保留中文默认设置但避免整套 luci 元包装入镜像
DEFAULT_SETTINGS_MK="$WRT_DIR/package/emortal/default-settings/Makefile"
[ -f "$DEFAULT_SETTINGS_MK" ] || { echo "ERROR: 未找到 $DEFAULT_SETTINGS_MK" >&2; exit 1; }
if grep -q '^  DEPENDS:=+luci$' "$DEFAULT_SETTINGS_MK"; then
	sed -i 's/^  DEPENDS:=+luci$/  DEPENDS:=+luci-light/' "$DEFAULT_SETTINGS_MK"
fi
grep -q '^  DEPENDS:=+luci-light$' "$DEFAULT_SETTINGS_MK" || { echo "ERROR: default-settings 依赖改写失败" >&2; exit 1; }
echo "已将 default-settings 依赖从 luci 改为 luci-light"

# 7. 极简首启脚本：只保留 MTU 1492 与禁用 set-irq-affinity 两项，其余用上游默认
UD_DIR="$WRT_DIR/package/base-files/files/etc/uci-defaults"
mkdir -p "$UD_DIR"
cat > "$UD_DIR/90-ax6-base" <<'UDEOF'
#!/bin/sh
# 最小首启初始化：仅保留两项系统级修正，其余使用 LibWrt 上游默认。
# uci-defaults 执行后自动删除本脚本（面向 sysupgrade -n 干净刷机；保留配置升级会重新执行）。
uci -q set network.wan.mtu='1492'
uci -q set network.wan6.mtu='1492'
uci commit network

# 禁用 set-irq-affinity（它把 rps_cpus 写 f，与固件默认 NSS IRQ 绑核冲突）
/etc/init.d/set-irq-affinity disable 2>/dev/null || rm -f /etc/rc.d/S99set-irq-affinity
exit 0
UDEOF
chmod 755 "$UD_DIR/90-ax6-base"
sh -n "$UD_DIR/90-ax6-base" || { echo "ERROR: 90-ax6-base 语法错误" >&2; exit 1; }
echo "已生成极简首启脚本: $UD_DIR/90-ax6-base"
