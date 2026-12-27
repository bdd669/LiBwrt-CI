# Redmi AX6 LibWrt 固件构建（LiBwrt-CI）

本仓库仅用于 **Redmi AX6**（IPQ8071，target `qualcommax/ipq807x`）的固件编译：基于 [LibWrt](https://github.com/LiBwrt/LibWrt) `25.12-nss` 分支，启用 Qualcomm NSS 硬件加速。固件**仅手动触发编译**，没有每天自动编译任务。

## 固件特性与默认配置

- **默认 LAN**：`192.168.2.1`（避开国内光猫常见的 `192.168.1.1` 网段冲突），WAN 侧 MTU 设为 1492 以适配 PPPoE。
- **LuCI 与密码**：argon 主题、简体中文；root 默认无密码，首次登录后请立即设置密码。默认开启自签 HTTPS（HTTP 自动跳转 HTTPS，`px5g-openssl` 开机生成证书），浏览器提示自签证书不受信任属正常现象。
- **WiFi 默认值**：SSID `LibWrt`，密码 `12345678`（PSK2/CCMP，国家码 CN）。**连接后请尽快在 LuCI「网络 → 无线」中修改默认密码并妥善保管。**
- **默认开启**：LuCI、NSS 硬件加速、cpufreq `schedutil` 调频（pbuf 收包队列已调优）。
- **默认关闭 / 未启用**：
  - **SQM**：内嵌 NSS fork 版 `nss-zk.qos`，SQM 默认关闭；开启前请按自家实际上下行带宽调整速率（预置参考值为 500000/4400 kbps）。
  - **nikki**、**easytier**：已编入固件，默认不启用，按需配置后开启。
  - **ttyd**（网页终端）：默认不自启以省内存，需要时在 LuCI 或执行 `/etc/init.d/ttyd start` 手动启动。

## 手动触发编译

### 命令行（GitHub CLI）

在仓库目录下执行：

```bash
# 正常编译 AX6 固件（main 分支）
gh workflow run QCA-ALL.yml --ref main

# 可选：追加 CONFIG 配置，或只生成配置文件不编译固件
gh workflow run QCA-ALL.yml --ref main -f PACKAGE="CONFIG_PACKAGE_xxx=y"
gh workflow run QCA-ALL.yml --ref main -f TEST=true
```

### GitHub 网页

进入仓库 **Actions → QCA-ALL → Run workflow**，选择 `main` 分支运行。`PACKAGE` 用于临时追加软件包 `.config` 项，`TEST` 为 `true` 时只输出配置文件、不编译固件。

## 目录结构

```text
.github/
  workflows/
    QCA-ALL.yml       # 唯一编译入口：AX6 参数矩阵、并发锁与最小权限，调用 WRT-CORE
    WRT-CORE.yml      # 可复用编译核心：环境准备、拉源码、定制、编译、打包与 Release、缓存轮换
    Auto-Clean.yml    # 每天清理 14 天前的 workflow 运行记录（绝不删除 Release 和 tag）
    Cache-Clean.yml   # 手动清空全部 Actions 缓存（无定时，谨慎使用）
  scripts/            # 编译宿主工具链、Rust 预编译复用、i2c-tools 修正与构建报告脚本
Config/               # IPQ807X-WIFI-YES.txt（仅选 redmi_ax6-stock）、GENERAL.txt（通用包配置）、nss-zk.qos
Scripts/              # Packages.sh（拉取 argon/nikki/easytier）、Handles.sh（AX6 定制）、Settings.sh（默认 IP/WiFi/主题）
README.md             # 本说明
```

## Release 产物选择说明

每次发布会自动打上 `IPQ807X-WIFI-YES-LiBwrt-25.12-nss-<日期时间>` 标签。由于 `Config/IPQ807X-WIFI-YES.txt` 只勾选 `redmi_ax6-stock`，Release 只上传该设备的 sysupgrade / factory 固件、`Config-*.txt`（配置备份）和 `SHA256SUMS` 校验文件。

- **已刷机日常升级**：选 **`redmi_ax6-stock-squashfs-sysupgrade`**（完整文件名形如 `qualcommax-ipq807x-redmi_ax6-stock-squashfs-sysupgrade-LiBwrt-...bin`），在 LuCI 或命令行 `sysupgrade` 升级。
- **大分区 U-Boot 说明**：`redmi_ax6-stock` 采用 SMEM 动态分区表，不写死旧分区偏移，**兼容已扩容大分区的 U-Boot**（大分区 U-Boot 下 rootfs 可用空间更大，UBI 动态划分）。刷入大分区 U-Boot 后的首次刷机或 U-Boot 恢复用 `redmi_ax6-stock-squashfs-factory.ubi`。
- **刷机安全提醒**：刷 U-Boot / 切换分区布局属底层高风险操作，务必先备份 ART（无线校准/授权信息）等关键分区；从非 SMEM 动态分区布局的旧固件迁移时，请按对应刷机教程核对分区表，不要直接盲刷。

### 校验和验证

将固件与 `SHA256SUMS` 下载到同一目录后执行：

```bash
sha256sum -c --ignore-missing SHA256SUMS
```

## 常用运维命令

```bash
# 查看最近编译状态 / 跟踪当前运行
gh run list --workflow=QCA-ALL.yml --limit 5
gh run watch

# 查看失败日志
gh run view --log-failed

# 查看历史 Release
gh release list

# 手动清空编译缓存（清空后下次全量重编约需 100 分钟，慎用）
gh workflow run Cache-Clean.yml --ref main
```

## 版本号与内置默认值（维护说明）

- **日期版本号命名**：Release tag \`vYYYY.MM.DD-r<运行编号>\`，Release 标题 \`Redmi AX6 vYYYY.MM.DD\`，固件文件名后缀含 \`vYYYY.MM.DD\`。
- **首启只固化最小系统项**（不预置任何 Nikki / EasyTier / SQM 个人配置，均保持出厂默认关闭）：
  - LAN \`192.168.2.1\`（环境变量 \`WRT_IP\`）、WAN/wan6 MTU 1492；
  - LuCI 自签 HTTPS（px5g 首启生成证书）并自动跳转；
  - 静态 sysctl \`99-ax6.conf\` 仅含禁止 core dump 写内存两项；
  - 禁用冲突的 \`set-irq-affinity\`；首启脚本带幂等标记（写入 \`sysupgrade.conf\`），保留配置升级不重跑。
- **内嵌软件与版本**：
  - mihomo-meta 编译时自动跟随官方最新稳定 Release（\`Handles.sh\` 自动查询 GitHub 最新 tag，失败回退 1.19.36）；
  - 内嵌 SQM NSS fork（\`nss-zk.qos\`，已去除 tc 不支持的 ecn 传参消除启动报错噪音，包内与兜底均为 fork 版），出厂仅指定脚本名、不预写速率。
- **刷后代理说明**：固件不预置代理参数； Nikki 导入订阅后如需修正机场 HTTP 测速/假节点，将订阅“优先”设为 local 并修改本地订阅 YAML（属一次性刷后配置，不在固件内加任何定时后处理脚本）。

## v9 待编译改动（未触发编译）

- **EasyTier 安全收紧（编译期补丁进 `luci-app-easytier` init.d 源码）**：`firewall.easytierzone` 的 `input`/`forward` 由 `ACCEPT` 改为 `DROP`（`output` 保留 ACCEPT；LAN/子网代理经 `proxy_network` 用户态代理转发不受影响）；对已存在的 zone 每次启动也强制写回 DROP；WAN `11010` 规则中 tcp/udp 同端口时不再重复添加 `easytier_udp`。
- **EasyTier RPC 只监听本机**：2.7.x 的 `config.toml` 顶层 `rpc_portal` 字段实际不生效（常被误以为生效），在 init.d 配置模式启动命令中固化 `-r 127.0.0.1:15888`。
- **ttyd 默认不自启**：首启脚本恢复 `ttyd.@ttyd[0].enable='0'`（恢复出厂后 ttyd 默认会自启）。
- **SQM 上行速率不改**：仍保持 `upload=4400`、`elimit=48`（运营商上行故障未修复，等修复后再调大）。
