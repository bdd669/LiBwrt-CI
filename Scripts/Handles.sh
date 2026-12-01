#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (C) 2026

PKG_PATH="$GITHUB_WORKSPACE/wrt/package/"

#预置HomeProxy数据
if [ -d *"homeproxy"* ]; then
	echo " "

	HP_RULE="surge"
	HP_PATH="homeproxy/root/etc/homeproxy"

	rm -rf ./$HP_PATH/resources/*

	git clone -q --depth=1 --single-branch --branch "release" "https://github.com/Loyalsoldier/surge-rules.git" ./$HP_RULE/
	cd ./$HP_RULE/ && RES_VER=$(git log -1 --pretty=format:'%s' | grep -o "[0-9]*")

	echo $RES_VER | tee china_ip4.ver china_ip6.ver china_list.ver gfw_list.ver
	awk -F, '/^IP-CIDR,/{print $2 > "china_ip4.txt"} /^IP-CIDR6,/{print $2 > "china_ip6.txt"}' cncidr.txt
	sed 's/^\.//g' direct.txt > china_list.txt ; sed 's/^\.//g' gfw.txt > gfw_list.txt
	mv -f ./{china_*,gfw_list}.{ver,txt} ../$HP_PATH/resources/

	cd .. && rm -rf ./$HP_RULE/

	cd $PKG_PATH && echo "homeproxy date has been updated!"
fi

#启用内核 IKCONFIG (Config-kernel.in 未声明 KERNEL_IKCONFIG, 写 GENERAL.txt 会被 defconfig 丢弃)
KCFG="$GITHUB_WORKSPACE/wrt/target/linux/generic/config-6.12"
if [ -f "$KCFG" ]; then
	sed -i 's|^# CONFIG_IKCONFIG is not set|CONFIG_IKCONFIG=y|; s|^# CONFIG_IKCONFIG_PROC is not set|CONFIG_IKCONFIG_PROC=y|' "$KCFG"
	grep -q '^CONFIG_IKCONFIG=y' "$KCFG" && echo "ikconfig enabled (/proc/config.gz)"
fi

#引入 luci-app-oxidns —— v6 已移除（DNS 分流由 dnsmasq 承担）

#删除 argon 登录页大背景图 (bg.webp 532KB)
ARGON_BG=$(find "$PKG_PATH" ../feeds -path '*luci-theme-argon*' -name 'bg.webp' 2>/dev/null | head -1)
if [ -n "$ARGON_BG" ]; then
	rm -f "$ARGON_BG" && echo "argon bg.webp removed: $ARGON_BG"
fi

#v7: 内嵌 AX6 最小开箱配置（uci-defaults，首次启动自动执行一次）
# 只固化「不设就出真问题」的两项；其余全部刷机后手动配
UD="$GITHUB_WORKSPACE/wrt/package/base-files/files/etc/uci-defaults"
mkdir -p "$UD"

cat > "$UD/90-ax6-base" <<'UDEOF'
#!/bin/sh
# 光猫 PPPoE 拨号，上游 MTU 1492；不设则 IPv6 大包黑洞（支付宝/HTTPS 大响应卡死）
uci -q set network.wan.mtu='1492'
uci -q set network.wan6.mtu='1492'
# pbuf(START=95) 会把 cpufreq(START=15) 覆盖成 performance，两处都写才生效
uci -q set pbuf.opt.scaling_governor='schedutil'
uci -q set cpufreq.cpufreq.governor0='schedutil'
uci commit network
uci commit pbuf
uci commit cpufreq
exit 0
UDEOF

echo "AX6 uci-defaults added (90-ax6-base: mtu + schedutil)"

# 27k dnsmasq 分流清单已移除：DNS 分流由 mihomo 的 nameserver-policy（订阅自带 rule-set）承担，
# dnsmasq 只做 DHCP + 转发到 127.0.0.1#1053，不再维护域名表
