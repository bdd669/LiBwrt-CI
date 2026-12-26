#!/bin/sh
# nikki 启动/reload 会重下订阅并重建运行配置，覆盖部分默认值。本脚本负责：
# 1) URLTest 组“自动选择”的测速地址改为 HTTPS（gstatic 204）并排除机场信息假节点；
# 2) dns.nameserver-policy 补 "+.lan": "127.0.0.1"，使内网 .lan 主机名交给 dnsmasq 解析（LAN DNS 被劫持到 mihomo 时）。
# 用 flock 防止并发（进程任何方式退出内核自动释放锁）。以 API 实际 testUrl 为准闭环判断。
exec 9>/tmp/nikki-health.lock
flock -n 9 || exit 0

CFG=/etc/nikki/run/config.yaml
[ -f "$CFG" ] || exit 0
SECRET=$(uci -q get nikki.mixin.api_secret)
[ -n "$SECRET" ] || exit 0

API_URL='http://127.0.0.1:9090/proxies/%E8%87%AA%E5%8A%A8%E9%80%89%E6%8B%A9'
GROUP_JSON=$(curl -s -m 5 -H "Authorization: Bearer $SECRET" "$API_URL" 2>/dev/null) || exit 0
# 防御非预期 API 响应（如组名被改/404）
echo "$GROUP_JSON" | grep -qi '"type":"urltest"' || exit 0

echo "$GROUP_JSON" | grep -qi '"type":"urltest"' || exit 0

# 若运行组已是目标状态且配置里无残留 HTTP、排除规则与 .lan 策略都在，则无需动作
NEED=0
echo "$GROUP_JSON" | grep -q '"testUrl":"https://www.gstatic.com/generate_204"' || NEED=1
if grep -qF 'http://cp.cloudflare.com/generate_204' "$CFG"; then NEED=1; fi
if ! grep -q 'exclude-filter:.*剩余流量' "$CFG"; then NEED=1; fi
if ! grep -qF '+.lan:' "$CFG"; then NEED=1; fi
[ "$NEED" = "0" ] && exit 0

# 先备份内存好回滚，用 yq 原子修改配置
cp "$CFG" "${CFG}.health.bak" 2>/dev/null || true
yq -i '
  (.proxy-groups[] | select(.name == "自动选择") | .url) = "https://www.gstatic.com/generate_204" |
  (.proxy-groups[] | select(.name == "自动选择") | .["exclude-filter"]) = "\\[Home\\]|剩余流量|距离下次重置|套餐到期|官网" |
  .dns["nameserver-policy"]["+.lan"] = "127.0.0.1"
' "$CFG" 2>/dev/null || exit 0

CODE=$(curl -s -o /dev/null -w '%{http_code}' -m 20 -X PUT \
	-H "Authorization: Bearer $SECRET" -H "Content-Type: application/json" \
	-d '{"path":"/etc/nikki/run/config.yaml"}' http://127.0.0.1:9090/configs 2>/dev/null)
if [ "$CODE" != "204" ]; then
	logger -t nikki-health "PUT /configs reload failed HTTP $CODE, restoring backup"
	[ -f "${CFG}.health.bak" ] && cp "${CFG}.health.bak" "$CFG"
	# 若核心异常则拉起服务兜底
	pidof mihomo >/dev/null || /etc/init.d/nikki restart >/dev/null 2>&1
fi
rm -f "${CFG}.health.bak"
exit 0
