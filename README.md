# Redmi AX6 LibWrt 固件（LiBwrt-CI）

面向 **Redmi AX6**（IPQ8071 / `qualcommax/ipq807x` / `redmi_ax6-stock`）的极简主路由固件构建仓库：基于 [LibWrt](https://github.com/LiBwrt/LibWrt) `25.12-nss`，启用 Qualcomm NSS 硬件加速，仅手动触发编译。

> **当前开发版本：`v1.0`**（位于开发分支 `exp/v13`）。自 `v1.0` 起重新统一版本号，后续按 `v1.0`、`v1.1`…递增，Release 使用 tag `v1.0`、标题 `Redmi AX6 v1.0`，不再沿用早期小模型阶段的 `v11`/`v12`/`v13` 与 `r` 编号；历史文档与旧 Release 保留原名并注明旧编号。

历次排障与硬件注意点见 [Docs/AX6-避坑记录.md](Docs/AX6-避坑记录.md) 与 [Docs/Nikki-Concord实验.md](Docs/Nikki-Concord实验.md)。

## 核心定位与原则

- **干净极简**：不预置任何个人密码、订阅、密钥、Wi-Fi、静态租约、SQM 速率或 EasyTier 配置；除基础联网与 LuCI 外，所有扩展功能出厂默认关闭。
- **低抖动主路由**：保留 Qualcomm NSS/ECM 硬件转发，严禁启用 fw4 `flow_offloading` / Turbo ACC；SQM 采用 `sqm-scripts-nss`（`nsstbl` + `nssfq_codel` + `nss-zk.qos`）。
- **透明代理**：复用 Nikki RS 外壳（UCI/LuCI/nftables/TPROXY）并替换为 **Concord** 内核（编译期补丁，非 fork）；不切 TUN、不开 eBPF；启动前自动校验配置，异常自动回滚并保持直连。

## 出厂默认状态

| 项目 | 出厂状态 | 说明 |
|---|---|---|
| 管理地址 / 主机名 | `http://192.168.2.1` / `LibWrt` | root 无密码，仅 HTTP，首次开机请立即设密码 |
| Wi-Fi | 沿用上游默认 | **默认开放无密码**，首次开机请立即设置 WPA2/WPA3 或关闭 |
| NSS 硬件加速 / cpufreq | 默认开启 | `schedutil` 调频，禁用冲突的 `set-irq-affinity`；WAN/wan6 MTU `1492` |
| Nikki RS + Concord | 默认关闭 | TPROXY `7892` / mixed `7890` / DNS `1053`；空 API 密钥强制仅听 `127.0.0.1:9999` |
| Zashboard 面板 | 默认关闭 | 内置固定版 `v3.30.0`（`dist-no-fonts`），支持兼容校验更新与一键/自动回滚 |
| 绕过大陆 IP | 默认关闭 | 同源 IPv4/IPv6 列表拆分 nft 集合，定时更新默认关；大陆直连走 NSS |
| EasyTier + LuCI | 默认关闭 | 不预置 `config.toml`，RPC 仅听 `127.0.0.1:15888`；代理自动绕过虚拟网段与 `11010` 端口 |
| 定时重启 / 定时清日志 | 默认关闭 | 系统 → 定时维护；未启用时不写 crontab、零常驻进程 |
| SQM / ttyd | 默认关闭 | SQM 启用时选 `wan` + `nss-zk.qos`；不编入 dropbear SSH |

## 快速上手（干净刷机后）

1. 使用 `sysupgrade -n` 刷机，登录后立即设置 root 密码并配置 Wi-Fi 加密。
2. **Nikki RS（Concord）**：在「服务 → Nikki RS」导入订阅后启用。默认开启前置校验与合法 DNS 组合保护；若需启用内置 Zashboard，请在 Mixin → 外部控制取消勾选「禁用外部面板」并设置非空 API 密钥与监听地址。
3. **大陆 IP 绕过**：在「服务 → Nikki RS → 代理配置 → 绕过」按需勾选 IPv4/IPv6 绕过，更新失败不会破坏现有 nft 规则。
4. **EasyTier**：在「服务 → EasyTier」点击「载入路由器模板」，替换 `REPLACE_ME_*` 占位值后保存（权限 `0600`），按需启动与开启开机自启。
5. **定时维护**：在「系统 → 定时维护」按需开启定时重启或定时清日志。
6. **SQM**：在「网络 → SQM QoS」选择 `wan` 接口、队列脚本 `nss-zk.qos`，填入实测带宽的 85%–90%。

## 手动构建与自检

```bash
# 本地静态自检（语法、JSON、默认全关、红线与 DNS 默认合法性）
bash Scripts/test-concord.sh

# 仅生成 .config 与执行 CI 静态自检（不编译固件）
gh workflow run QCA-ALL.yml --ref <branch> -f TEST=true

# 正式编译并发布 Release（默认版本号 1.0 → tag v1.0、标题 Redmi AX6 v1.0；请确认后再触发）
gh workflow run QCA-ALL.yml --ref <branch> -f VERSION=1.0
```

## 产物与校验

每次正式构建按 `v<VERSION>` 打 tag（如 `v1.0`、标题 `Redmi AX6 v1.0`），以 `upload/` 为单一数据源生成 `SHA256SUMS` 并上传 `upload/*`：
- `*redmi_ax6-stock-squashfs-sysupgrade*.bin`：日常升级镜像（SMEM 动态分区，兼容大分区 U-Boot）。
- `*redmi_ax6-stock-squashfs-factory*.ubi`：U-Boot 首刷 / 恢复镜像（刷 U-Boot 前请务必备份 ART 分区）。
- `*.manifest` / `*.buildinfo` / `Config-*.txt`：包清单、构建信息与完整 `.config`。
- `SHA256SUMS`：校验命令 `sha256sum -c --ignore-missing SHA256SUMS`。

> **软件源提示**：上游 LibWrt `default-settings-chinese`（`99-default-settings-chinese`）会在首启时将 `/etc/apk/repositories.d/distfeeds.list` 中的 `https://downloads.immortalwrt.org` 改写为第三方镜像 `https://mirrors.vsean.net/openwrt`。本仓库未静默修改软件源；如需切回官方源，可在首启后执行：
> `uci set system.@imm_init[0].apk_mirror='https://downloads.immortalwrt.org' && uci commit system` 并手动还原 `/etc/apk/repositories.d/distfeeds.list.bak`。

## 仓库结构

```text
.github/
  workflows/          # QCA-ALL.yml（入口）、WRT-CORE.yml（核心构建/自检/发布）、Cache-Clean.yml
  scripts/            # 宿主工具链、Rust 预编译复用、构建报告收集
Config/
  IPQ807X-WIFI-YES.txt  # AX6 目标定义（redmi_ax6-stock）
  GENERAL.txt           # 通用内核与软件包选择
  concord/              # Concord 核心包与脱敏测试配置
  zashboard/            # 固定版本 Zashboard 静态面板包
  easytier/             # EasyTier 核心与模板（默认不开机自启）
  luci-app-easytier/    # EasyTier 极简 LuCI 管理页
  luci-app-ax6-maint/   # 定时重启与定时清日志 LuCI 管理页
  patches/              # Nikki RS Concord 适配补丁、SQM hotplug/默认值补丁
  nss-zk.qos            # NSS SQM 队列脚本
Scripts/                # Packages.sh / Handles.sh / Settings.sh / test-concord.sh
Docs/                   # AX6 避坑记录与 Concord 实验记录
```
