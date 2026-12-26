#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (C) 2026

set -euo pipefail

# 在 wrt 源码目录执行；feeds 已安装，尚未追加 .config 和 make defconfig。
WRT_DIR="${GITHUB_WORKSPACE}/wrt"
SQM_FORK_SRC="${GITHUB_WORKSPACE}/Config/nss-zk.qos"

[ -d "$WRT_DIR" ] || { echo "ERROR: 未找到源码目录 $WRT_DIR" >&2; exit 1; }
[ -f "$SQM_FORK_SRC" ] || { echo "ERROR: 未找到 $SQM_FORK_SRC" >&2; exit 1; }

# 1. 启用内核 IKCONFIG（GENERAL.txt 写 CONFIG_KERNEL_* 会被 defconfig 丢弃，直接改内核 config 文件）
for KCFG in "$WRT_DIR"/target/linux/generic/config-6.*; do
	[ -f "$KCFG" ] || continue
	sed -i \
		-e 's|^# CONFIG_IKCONFIG is not set|CONFIG_IKCONFIG=y|' \
		-e 's|^# CONFIG_IKCONFIG_PROC is not set|CONFIG_IKCONFIG_PROC=y|' \
		"$KCFG"
	# 若原文件缺少该项则补上，并做最终校验
	grep -q '^CONFIG_IKCONFIG=y' "$KCFG" || echo 'CONFIG_IKCONFIG=y' >> "$KCFG"
	grep -q '^CONFIG_IKCONFIG_PROC=y' "$KCFG" || echo 'CONFIG_IKCONFIG_PROC=y' >> "$KCFG"
	echo "已启用 IKCONFIG: $KCFG"
done

# 2. 删除 argon 登录页大背景图（bg.webp 约 532KB，节省固件空间）
FEED_DIRS=()
[ -d "$WRT_DIR/package" ] && FEED_DIRS+=("$WRT_DIR/package")
[ -d "$WRT_DIR/feeds" ] && FEED_DIRS+=("$WRT_DIR/feeds")
if [ "${#FEED_DIRS[@]}" -gt 0 ]; then
	while IFS= read -r BG; do
		[ -n "$BG" ] || continue
		rm -f "$BG" && echo "已删除 argon 背景图: $BG"
	done < <(find "${FEED_DIRS[@]}" -path '*luci-theme-argon*' -name 'bg.webp' 2>/dev/null || true)
fi

# 3. 包源码补丁：mihomo-meta 版本更新、EasyTier rpc_portal 仅监听本机、内嵌健康检查脚本
# 3a. mihomo-meta 升级到 1.19.36（Git 源码包用 PKG_MIRROR_HASH=skip 跳过固定哈希校验）
MIHOMO_MK=$(find "$WRT_DIR/package" -path '*/mihomo-meta/Makefile' -type f -print -quit 2>/dev/null || true)
[ -n "$MIHOMO_MK" ] && [ -f "$MIHOMO_MK" ] || { echo "ERROR: 未找到 mihomo-meta/Makefile" >&2; exit 1; }
sed -i \
	-e 's|^PKG_VERSION:=.*|PKG_VERSION:=1.19.36|' \
	-e 's|^PKG_SOURCE_VERSION:=.*|PKG_SOURCE_VERSION:=v1.19.36|' \
	-e 's|^PKG_BUILD_VERSION:=.*|PKG_BUILD_VERSION:=v1.19.36|' \
	-e 's|^PKG_MIRROR_HASH:=.*|PKG_MIRROR_HASH:=skip|' "$MIHOMO_MK"
grep -q '^PKG_VERSION:=1.19.36' "$MIHOMO_MK" || { echo "ERROR: mihomo 版本替换失败" >&2; exit 1; }
echo "已升级 mihomo-meta 至 1.19.36: $MIHOMO_MK"

# 3b. EasyTier 启动命令注入 ET_RPC_PORTAL（2.6.4 的 config.toml 不支持 rpc_portal 字段，只能走环境变量）
# 路径已对照 EasyTier/luci-app-easytier v2.6.4 仓库与 Makefile：init.d 由 luci-app-easytier 子目录的 root/ 提供
mapfile -t ET_INITS < <(find "$WRT_DIR/package" -path '*/luci-app-easytier/root/etc/init.d/easytier' -type f 2>/dev/null || true)
[ "${#ET_INITS[@]}" -gt 0 ] || { echo "ERROR: 未找到 EasyTier init.d 源文件（期望 */luci-app-easytier/root/etc/init.d/easytier）" >&2; exit 1; }
for ET_INIT in "${ET_INITS[@]}"; do
	if ! grep -q 'ET_RPC_PORTAL=' "$ET_INIT"; then
		sed -i 's|cd /tmp ; \${easytierbin} -c \${config_file}|cd /tmp ; ET_RPC_PORTAL=127.0.0.1:15888 \${easytierbin} -c \${config_file}|' "$ET_INIT"
	fi
	grep -q 'ET_RPC_PORTAL=127.0.0.1:15888' "$ET_INIT" || { echo "ERROR: EasyTier ET_RPC_PORTAL 注入失败: $ET_INIT" >&2; exit 1; }
	sh -n "$ET_INIT" || { echo "ERROR: EasyTier init.d 语法错误: $ET_INIT" >&2; exit 1; }
	echo "已在包源码固化 EasyTier ET_RPC_PORTAL: $ET_INIT"
done

# 3c. 内嵌 nikki 运行配置守护脚本（HTTPS 健康检查 + 排除假节点 + .lan 解析修正）
install -Dm755 "$GITHUB_WORKSPACE/Config/nikki-health-url.sh" "$WRT_DIR/package/base-files/files/usr/bin/nikki-health-url.sh"
mkdir -p "$WRT_DIR/package/base-files/files/etc/sysctl.d"
cat > "$WRT_DIR/package/base-files/files/etc/sysctl.d/99-ax6.conf" <<'SYSCONF'
kernel.core_pattern=/dev/null
fs.suid_dumpable=0
net.core.rmem_max=4194304
net.core.wmem_max=4194304
net.ipv4.tcp_rmem=4096 131072 4194304
net.ipv4.tcp_wmem=4096 16384 4194304
net.core.netdev_max_backlog=4096
net.ipv4.tcp_max_syn_backlog=1024
net.ipv4.tcp_mtu_probing=1
net.ipv4.tcp_slow_start_after_idle=0
net.ipv4.ip_local_port_range=16384 65535
SYSCONF
echo "已内置 nikki-health-url.sh 至 /usr/bin/"

# 3. 首启初始化脚本 90-ax6-base（uci-defaults，首次启动执行成功后由系统自动删除）
#    内嵌 NSS SQM fork 到 base-files 的 /usr/share/sqm-ax6/（不放 /usr/lib/sqm/，避免与 sqm-scripts-nss 包文件所有权冲突导致 apk 报错）
mkdir -p "$WRT_DIR/package/base-files/files/usr/share/sqm-ax6"
cp "$SQM_FORK_SRC" "$WRT_DIR/package/base-files/files/usr/share/sqm-ax6/nss-zk.qos"
chmod 755 "$WRT_DIR/package/base-files/files/usr/share/sqm-ax6/nss-zk.qos"

UD_DIR="$WRT_DIR/package/base-files/files/etc/uci-defaults"
mkdir -p "$UD_DIR"
# 未加引号的 heredoc 让构建期的 ${WRT_IP:-192.168.2.1} 展开固化为默认 LAN IP；脚本内其余内容无 shell 变量
cat > "$UD_DIR/90-ax6-base" <<UDEOF
#!/bin/sh
# AX6 开箱基础配置：由固件首次启动执行一次。
# 幂等保护：保留配置升级（sysupgrade 不带 -n）时跳过，避免覆盖用户已修改的配置；
# 恢复出厂或全新刷机（overlay 全新或标记未备份）时正常执行。
[ -f /etc/.ax6-base.done ] && exit 0

# --- 网络：PPPoE MTU 与 LAN 默认网段 ---
# 光猫 PPPoE 上游 MTU 1492；不设则 IPv6 大包黑洞
uci -q set network.wan.mtu='1492'
uci -q set network.wan6.mtu='1492'
# LAN 默认 ${WRT_IP:-192.168.2.1}/24：避开国内光猫常见的 192.168.1.1 网段冲突
uci -q delete network.lan.ipaddr
uci -q add_list network.lan.ipaddr='${WRT_IP:-192.168.2.1}/24'
uci -q delete network.lan.netmask
uci commit network

# --- 调频与 NSS 收包队列：schedutil 调频 + 增大 core0 n2h 队列防丢包 ---
# pbuf(START=95) 会覆盖 cpufreq(START=15)，两处都写才生效
uci -q set pbuf.opt.scaling_governor='schedutil'
uci -q set pbuf.opt.n2h_queue_limit_core0='1024'
uci -q set cpufreq.cpufreq.governor0='schedutil'
uci commit pbuf
uci commit cpufreq

# --- uhttpd：启用自带证书 HTTPS 并跳转，防明文 Cookie 嗅探 ---
uci -q delete uhttpd.main.listen_https
uci -q add_list uhttpd.main.listen_https='0.0.0.0:443'
uci -q add_list uhttpd.main.listen_https='[::]:443'
uci -q set uhttpd.main.redirect_https='1'
uci commit uhttpd

# --- sysctl：99-ax6.conf 已随固件静态提供（见 Handles.sh 写入 base-files/etc/sysctl.d） ---

# --- dnsmasq：不拉长缓存 TTL，转发并发上限 150 -> 1000 ---
uci -q set dhcp.@dnsmasq[0].min_cache_ttl='0'
uci -q set dhcp.@dnsmasq[0].dnsforwardmax='1000'
uci commit dhcp

# --- ttyd：默认不自启省内存（保留链接，用户在 LuCI 或 init.d 手动启用后重启有效） ---
uci -q set ttyd.@ttyd[0].enable='0'
uci commit ttyd

# --- 禁用 set-irq-affinity：避免它把 rps_cpus 写成 f 与 NSS 绑核冲突 ---
/etc/init.d/set-irq-affinity disable 2>/dev/null || rm -f /etc/rc.d/S99set-irq-affinity

# --- SQM：内嵌 fork 兜底拷贝；默认关闭，仅预置 NSS fq_codel 参数供用户按需开启 ---
[ -f /usr/share/sqm-ax6/nss-zk.qos ] && cp -f /usr/share/sqm-ax6/nss-zk.qos /usr/lib/sqm/nss-zk.qos
if uci -q get sqm.@queue[0] >/dev/null 2>&1; then
	uci -q set sqm.@queue[0].enabled='0'
	uci -q set sqm.@queue[0].interface='wan'
	uci -q set sqm.@queue[0].qdisc='fq_codel'
	uci -q set sqm.@queue[0].script='nss-zk.qos'
	uci -q set sqm.@queue[0].download='500000'
	uci -q set sqm.@queue[0].upload='4400'
	uci -q set sqm.@queue[0].etarget='4ms'
	uci -q set sqm.@queue[0].eqdisc_opts='interval 50ms'
	uci -q set sqm.@queue[0].elimit='48'
	uci -q set sqm.@queue[0].itarget='4ms'
	uci -q set sqm.@queue[0].iqdisc_opts='interval 50ms'
	uci commit sqm
fi

# --- Nikki：预设游戏友好参数（出厂 config.enabled 保持默认关闭；不修改任何 access_control 列表） ---
if uci -q get nikki.config >/dev/null 2>&1; then
	uci -q set nikki.proxy.tcp_mode='tproxy'
	uci -q set nikki.proxy.udp_mode='tproxy'
	uci -q set nikki.mixin.tun_enabled='0'
	uci -q set nikki.mixin.dns_mode='redir-host'
	uci -q set nikki.proxy.bypass_china_mainland_ip='1'
	uci -q set nikki.proxy.bypass_china_mainland_ip6='1'
	uci commit nikki
fi

# --- 健康检查守护脚本 cron 注册（HTTPS 健康检查 + 排除信息节点 + .lan 本地解析） ---
mkdir -p /etc/crontabs
touch /etc/crontabs/root
grep -q 'nikki-health-url.sh' /etc/crontabs/root 2>/dev/null || echo '*/5 * * * * /usr/bin/nikki-health-url.sh' >> /etc/crontabs/root
/etc/init.d/cron reload 2>/dev/null || true

touch /etc/.ax6-base.done
# 让标记文件随保留配置升级一起备份（恢复出厂 -n 不备份，标记随之消失）
for KEEP in /etc/.ax6-base.done /etc/crontabs/root; do
	grep -qxF "\$KEEP" /etc/sysupgrade.conf 2>/dev/null || echo "\$KEEP" >> /etc/sysupgrade.conf
done
exit 0
UDEOF
chmod 755 "$UD_DIR/90-ax6-base"
echo "已生成首启脚本: $UD_DIR/90-ax6-base (LAN=${WRT_IP:-192.168.2.1})"

# 4. 将 fork 版 nss-zk.qos 直接替换进 feeds 源文件，包内即 fork 版（升级/保留配置不回退）
FEED_SQM="$WRT_DIR/feeds/sqm_scripts_nss/sqm-scripts-nss/files/nss-zk.qos"
if [ ! -f "$FEED_SQM" ]; then
	FEED_SQM=$(find "$WRT_DIR/feeds" \( -path "*sqm-scripts-nss*" -o -path "*sqm_scripts_nss*" \) -name 'nss-zk.qos' -print -quit 2>/dev/null || true)
fi
if [ -z "$FEED_SQM" ] || [ ! -f "$FEED_SQM" ]; then
	echo "ERROR: 未找到 feeds 中 sqm-scripts-nss 的 nss-zk.qos，拒绝静默跳过" >&2
	exit 1
fi

cp "$SQM_FORK_SRC" "$FEED_SQM"
if ! cmp -s "$SQM_FORK_SRC" "$FEED_SQM"; then
	echo "ERROR: 替换后 $FEED_SQM 与 $SQM_FORK_SRC 不一致" >&2
	exit 1
fi
echo "已替换并校验 feeds SQM 脚本: $FEED_SQM"
