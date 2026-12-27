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
	grep -q '^CONFIG_IKCONFIG=y' "$KCFG" || echo 'CONFIG_IKCONFIG=y' >> "$KCFG"
	grep -q '^CONFIG_IKCONFIG_PROC=y' "$KCFG" || echo 'CONFIG_IKCONFIG_PROC=y' >> "$KCFG"
	echo "已启用 IKCONFIG: $KCFG"
done

# 2. mihomo-meta 跟随官方最新稳定 Release（不含预置个人配置，仅更新软件包版本）
MIHOMO_TAG=$(python3 - <<'PY'
import json, urllib.request
tag = "v1.19.36"
try:
    req = urllib.request.Request("https://api.github.com/repos/MetaCubeX/mihomo/releases/latest",
        headers={"User-Agent": "ax6-ci", "Accept": "application/vnd.github+json"})
    t = json.load(urllib.request.urlopen(req, timeout=20)).get("tag_name", tag)
    if t.startswith("v") and all(x.isdigit() for x in t[1:].split(".")):
        tag = t
except Exception as e:
    pass
print(tag)
PY
)
[ -n "$MIHOMO_TAG" ] || MIHOMO_TAG="v1.19.36"
MIHOMO_VER="${MIHOMO_TAG#v}"
MIHOMO_MK=$(find "$WRT_DIR/package" -path '*/mihomo-meta/Makefile' -type f -print -quit 2>/dev/null || true)
[ -n "$MIHOMO_MK" ] && [ -f "$MIHOMO_MK" ] || { echo "ERROR: 未找到 mihomo-meta/Makefile" >&2; exit 1; }
sed -i \
	-e "s|^PKG_VERSION:=.*|PKG_VERSION:=$MIHOMO_VER|" \
	-e "s|^PKG_SOURCE_VERSION:=.*|PKG_SOURCE_VERSION:=$MIHOMO_TAG|" \
	-e "s|^PKG_BUILD_VERSION:=.*|PKG_BUILD_VERSION:=$MIHOMO_TAG|" \
	-e "s|^PKG_MIRROR_HASH:=.*|PKG_MIRROR_HASH:=skip|" "$MIHOMO_MK"
grep -q "^PKG_VERSION:=$MIHOMO_VER" "$MIHOMO_MK" || { echo "ERROR: mihomo 版本替换失败" >&2; exit 1; }
echo "已升级 mihomo-meta 至 $MIHOMO_TAG: $MIHOMO_MK"

# 3. EasyTier 版本自动追最新稳定 Release（改 version.mk，easytier 与 luci-app-easytier 两个包共用）
ET_TAG=$(python3 - <<'PY'
import json, urllib.request
tag = "v2.7.2"
try:
    req = urllib.request.Request("https://api.github.com/repos/EasyTier/EasyTier/releases/latest",
        headers={"User-Agent": "ax6-ci", "Accept": "application/vnd.github+json"})
    t = json.load(urllib.request.urlopen(req, timeout=20)).get("tag_name", tag)
    if t.startswith("v") and all(x.isdigit() for x in t[1:].split(".")):
        tag = t
except Exception:
    pass
print(tag)
PY
)
ET_VER="${ET_TAG#v}"
[ -n "$ET_VER" ] || ET_VER="2.7.2"
ET_VMK=$(find "$WRT_DIR/package" -path '*/luci-app-easytier/version.mk' -type f -print -quit 2>/dev/null || true)
if [ -n "$ET_VMK" ] && [ -f "$ET_VMK" ]; then
	sed -i "s/^EASYTIER_VERSION=.*/EASYTIER_VERSION=$ET_VER/" "$ET_VMK"
fi
# 上游 Makefile 的 version.mk 定位受 include rules.mk 影响实际失效，直接改两个包 Makefile 的 PKG_VERSION
for ET_MK in "$WRT_DIR"/package/luci-app-easytier/easytier/Makefile "$WRT_DIR"/package/luci-app-easytier/luci-app-easytier/Makefile; do
	[ -f "$ET_MK" ] || continue
	sed -i "s|^PKG_VERSION:=.*|PKG_VERSION:=$ET_VER|" "$ET_MK"
	grep -q "^PKG_VERSION:=$ET_VER" "$ET_MK" || { echo "ERROR: EasyTier 版本替换失败: $ET_MK" >&2; exit 1; }
done
echo "已设置 EasyTier 版本为 $ET_VER（version.mk + 包 Makefile）"

# 3b. EasyTier 包源码补丁（编译期固化，刷机/升级后仍生效）：
#   a) rpc_portal 只监听本机（2.7.x config.toml 顶层 rpc_portal 字段不生效，只能命令行 -r）
#   b) EasyTier 防火墙区域收紧：input/forward 由 ACCEPT 改为 DROP（代理子网访问 LAN 走用户态代理，不受影响；保留 output）
#   c) 端口相同时不再重复添加 easytier_udp（tcp+udp 规则已包含 udp）
ET_INIT=$(find "$WRT_DIR/package" -path '*/luci-app-easytier/root/etc/init.d/easytier' -type f -print -quit 2>/dev/null || true)
[ -n "$ET_INIT" ] && [ -f "$ET_INIT" ] || { echo "ERROR: 未找到 EasyTier init.d 源文件（期望 */luci-app-easytier/root/etc/init.d/easytier）" >&2; exit 1; }
python3 - "$ET_INIT" <<'PYET'
import sys
p = sys.argv[1]
s = open(p, encoding="utf-8").read()

# a) 配置模式启动命令加入 -r 127.0.0.1:15888
old = "cd /tmp ; ${easytierbin} -c ${config_file} --console-log-level ${log}"
new = "cd /tmp ; ${easytierbin} -c ${config_file} -r 127.0.0.1:15888 --console-log-level ${log}"
if "127.0.0.1:15888" not in s:
    assert s.count(old) == 1, "EasyTier 启动命令行锚点数量异常"
    s = s.replace(old, new, 1)

# b) 新建区域使用 DROP，并对已存在区域也强制收紧（保留 output ACCEPT）
assert s.count("uci set firewall.easytierzone.input='ACCEPT'") == 1, "EasyTier input 锚点异常"
assert s.count("uci set firewall.easytierzone.forward='ACCEPT'") == 1, "EasyTier forward 锚点异常"
s = s.replace("uci set firewall.easytierzone.input='ACCEPT'", "uci set firewall.easytierzone.input='DROP'")
s = s.replace("uci set firewall.easytierzone.forward='ACCEPT'", "uci set firewall.easytierzone.forward='DROP'")
block = """\t\t\t\t\tuci set firewall.easytierzone.network='EasyTier'
\t\t\tfi
\t\telse"""
enforce = """\t\t\t\t\tuci set firewall.easytierzone.network='EasyTier'
\t\t\tfi
\t\t\t# AX6: 强制收紧 EasyTier 区域（input/forward DROP；代理子网访问 LAN 走用户态代理，无需 forward）
\t\t\tif [ -n "$(uci -q get firewall.easytierzone)" ]; then
\t\t\t\tuci set firewall.easytierzone.input='DROP'
\t\t\t\tuci set firewall.easytierzone.forward='DROP'
\t\t\tfi
\t\telse"""
if "强制收紧 EasyTier 区域" not in s:
    assert s.count(block) == 1, "EasyTier 区域块锚点异常"
    s = s.replace(block, enforce, 1)

# c) tcp_port 与 udp_port 相同时跳过重复的 easytier_udp 规则
old_udp = 'if [ ! -z "$udp_port" ] ; then'
new_udp = 'if [ ! -z "$udp_port" ] && [ "$udp_port" != "$tcp_port" ] ; then'
if new_udp not in s:
    assert s.count(old_udp) == 1, "EasyTier udp_port 锚点异常"
    s = s.replace(old_udp, new_udp, 1)

open(p, "w", encoding="utf-8").write(s)
PYET
sh -n "$ET_INIT" || { echo "ERROR: 补丁后 EasyTier init.d 语法错误" >&2; exit 1; }
grep -q '127.0.0.1:15888' "$ET_INIT" || { echo "ERROR: EasyTier rpc 补丁未生效" >&2; exit 1; }
grep -q "easytierzone.input='DROP'" "$ET_INIT" || { echo "ERROR: EasyTier zone 补丁未生效" >&2; exit 1; }
echo "已补丁 EasyTier init.d（rpc 本机监听 + zone input/forward DROP + 去重 UDP 规则）: $ET_INIT"

# 4. 内嵌 SQM NSS fork 脚本（仅替换脚本文件，不预写个人速率）
# 路径 1：base-files /usr/share/sqm-ax6/（供首启兜底）；路径 2：直接替换 feeds 包源文件（包内即 fork 版）
install -Dm755 "$SQM_FORK_SRC" "$WRT_DIR/package/base-files/files/usr/share/sqm-ax6/nss-zk.qos"
FEED_SQM="$WRT_DIR/feeds/sqm_scripts_nss/sqm-scripts-nss/files/nss-zk.qos"
if [ ! -f "$FEED_SQM" ]; then
	FEED_SQM=$(find "$WRT_DIR/feeds" \( -path "*sqm-scripts-nss*" -o -path "*sqm_scripts_nss*" \) -name 'nss-zk.qos' -print -quit 2>/dev/null || true)
fi
[ -n "$FEED_SQM" ] && [ -f "$FEED_SQM" ] || { echo "ERROR: 未找到 feeds 中 sqm-scripts-nss 的 nss-zk.qos" >&2; exit 1; }
cp "$SQM_FORK_SRC" "$FEED_SQM"
cmp -s "$SQM_FORK_SRC" "$FEED_SQM" || { echo "ERROR: SQM fork 替换后校验不一致" >&2; exit 1; }
echo "已内嵌 SQM fork 脚本: $FEED_SQM"

# 5. 最小安全 sysctl 随固件静态提供（仅防 core dump 写满内存，不写其他调优参数）
mkdir -p "$WRT_DIR/package/base-files/files/etc/sysctl.d"
cat > "$WRT_DIR/package/base-files/files/etc/sysctl.d/99-ax6.conf" <<'SYSCONF'
kernel.core_pattern=/dev/null
fs.suid_dumpable=0
SYSCONF

# 6. 极简首启脚本 90-ax6-base（只放系统级必要项，不预置任何代理/隧道/SQM 个人参数）
UD_DIR="$WRT_DIR/package/base-files/files/etc/uci-defaults"
mkdir -p "$UD_DIR"
cat > "$UD_DIR/90-ax6-base" <<UDEOF
#!/bin/sh
# 最小首启初始化：仅做 LAN 网段、MTU、LuCI HTTPS 与脚本指向。
# 幂等保护：保留配置升级（sysupgrade 不带 -n）时跳过；恢复出厂或全新刷机时正常执行。
[ -f /etc/.ax6-base.done ] && exit 0

# 网络：LAN 避开光猫 192.168.1.1 网段冲突；WAN MTU 1492 防 PPPoE 大包黑洞
uci -q set network.wan.mtu='1492'
uci -q set network.wan6.mtu='1492'
uci -q delete network.lan.ipaddr
uci -q add_list network.lan.ipaddr='${WRT_IP:-192.168.2.1}/24'
uci -q delete network.lan.netmask
uci commit network

# LuCI HTTPS（自签证书 px5g，首启自动生成）
uci -q delete uhttpd.main.listen_https
uci -q add_list uhttpd.main.listen_https='0.0.0.0:443'
uci -q add_list uhttpd.main.listen_https='[::]:443'
uci -q set uhttpd.main.redirect_https='1'
uci commit uhttpd

# SQM 仅指定 NSS 硬件队列脚本与接口（保持出厂 enabled=0 关闭，不预写个人速率）
[ -f /usr/share/sqm-ax6/nss-zk.qos ] && cp -f /usr/share/sqm-ax6/nss-zk.qos /usr/lib/sqm/nss-zk.qos
if uci -q get sqm.@queue[0] >/dev/null 2>&1; then
	uci -q set sqm.@queue[0].interface='wan'
	uci -q set sqm.@queue[0].script='nss-zk.qos'
	uci commit sqm
fi

# ttyd 默认不自启（需要网页终端时在 LuCI 手动启用）
uci -q set ttyd.@ttyd[0].enable='0'
uci commit ttyd

# 禁用 set-irq-affinity（它把 rps_cpus 写 f，与固件默认 NSS IRQ 绑核冲突）
/etc/init.d/set-irq-affinity disable 2>/dev/null || rm -f /etc/rc.d/S99set-irq-affinity

touch /etc/.ax6-base.done
# 标记文件随保留配置升级备份（恢复出厂 -n 不备份，首启正常执行）
grep -qxF '/etc/.ax6-base.done' /etc/sysupgrade.conf 2>/dev/null || echo '/etc/.ax6-base.done' >> /etc/sysupgrade.conf
exit 0
UDEOF
chmod 755 "$UD_DIR/90-ax6-base"
sh -n "$UD_DIR/90-ax6-base" || { echo "ERROR: 90-ax6-base 语法错误" >&2; exit 1; }
echo "已生成极简首启脚本: $UD_DIR/90-ax6-base"
