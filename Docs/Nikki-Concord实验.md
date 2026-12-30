# Nikki Concord 路线记录（现已演进为 `v1.0`）

> **版本号说明**：当前开发版本已统一改名为 **`v1.0`**（开发分支沿用 `exp/v13`，后续版本号从 `v1.0` 往上递增，Release tag `v1.0`、标题 `Redmi AX6 v1.0`），不再沿用早期小模型阶段的 `v11`/`v12`/`v13` 与 `r` 编号。下文保留 `exp/nikki-concord` 实验期及旧编号（如旧编号 `v11`/`r38`、`v12.0`/`r46`）的原始测试记录以便溯源。  
> 目标：复用 Nikki RS 的 UCI/LuCI/nftables/TPROXY 外壳，把代理核心从 `clash-rs` 换成官方 Concord，做一个**默认关闭、不预置订阅/密钥、不切 TUN auto-redirect**的极简固件。

## 1. 上游 Concord 核对（实测 + 来源）

- 官方仓库：`concord-net/concord`；最新 Release：**`v0.1.1+3`**（2026-12-20，资产版本 `0.1.1.3`）。
- OpenWrt-Chord（`alexzhong233/openwrt-chord`）当前 `chord/Makefile` 也用同一 Concord `0.1.1.3` 与同一资产 hash；其 `chord-helper`/LuCI 可作参考，但我们不引入 Chord 的整套 UCI/helper。
- Concord `aarch64-unknown-linux-musl`：
  - asset：`concord-v0.1.1.3-aarch64-unknown-linux-musl.tar.gz`（22,816,729 bytes）
  - SHA256：**`b719544edbfd738bdb9582b32f2dc68800036606dc4ff15b57f9fc19280966a7`**（与 GitHub Release digest 一致）
  - 解压后根目录：`concord`（约 33.8MB）、`libconcord_tsnet.so`、`dist.json`、`LICENSE`、`THIRD_PARTY_NOTICES.md`；本实验**只安装 `concord` 二进制，不装 `libconcord_tsnet.so`**（不支持 tsnet/Tailscale mesh；如需 tsnet 另装该 .so 并验证）。
- 动态依赖（用本地 x86_64 musl 包 `readelf -d` 实测；aarch64 同构建）：
  - `NEEDED libstdc++.so.6`、`libgcc_s.so.1`、`libc.so`（musl）
  - 因此 OpenWrt 包需要 **`+libstdcpp` + `+libgcc`**（`libgcc` 为 OpenWrt 包符号；rootfs 实际包名 `libgcc1`）；`libstdcpp` 当前不在 r38 中，实验版会新增，镜像会变大。
  - 不是静态单文件；`RSTRIP:=:` 避免 strip 改写。

### CLI / 配置兼容（本地 x86_64 Concord + Alpine musl 运行库实测）

| 项目 | 实测结果 |
|---|---|
| 版本输出 | `concord --version` → `0.1.1`（无产品名/无空格；Nikki RS LuCI 原来 `cut -d " " -f 2` 会得到空，必须改） |
| 校验 | **`concord -t -c <file>`**（不能带 `-d`；Nikki RS 原 `$PROG -d $RUN_DIR -t` 直接报 `an argument -t does not take`） |
| 运行 | **`concord run -d <home> -c <config>`**（`-f` 也接受；`-d` 是工作 home，config 会复制到 `<home>/config.yaml`；相同路径运行实测不破坏文件） |
| `--help` | 顶层 `concord --help` 不支持（会进入 embedded token 模式报错）；只有 `concord run --help` 和 `-t` 的 usage |
| `rcode://success` | **支持**：`nameserver-policy` 使用 `rcode://success` 的 profile `-t` 返回 `{"warnings":[]}` rc=0（与 clash-rs 不同） |
| `smart` 策略组 | **支持**：`type: smart` profile `-t` 返回 `{"warnings":[]}` rc=0 |
| `relay` 策略组 | **不支持**：`type: relay` 返回 `proxy group[0]: unsupported type ... please using dialer-proxy instead`，rc=1 |
| TUN / TPROXY / DNS | 复用 Nikki RS 的 nftables/TPROXY 配置生成；本实验不启用 TUN auto-redirect；需实机验证 TPROXY/DNS/API（未在 AX6 上刷机测）。 |
| API/日志/订阅 | LuCI 依赖 external-controller API、`/proxies` 等；Concord 支持 external-controller（`concord run` 独立模式读取 profile），具体字段兼容需用真实订阅在路由实测。 |

> 实测方式：x86_64 Concord 二进制在 host 缺少 musl loader；把 Alpine `musl 1.2.6`/`libstdc++ 15.2`/`libgcc 15.2` 解到 `/tmp/concord-musl`，用 `/tmp/concord-musl/root/lib/ld-musl-x86_64.so.1 --library-path ... concord` 运行；aarch64 二进制未在 AX6 上运行（需固件或 qemu）。

## 2. 本分支改动（`exp/nikki-concord`，基于 `exp/nikki-rs` HEAD `1ee391a`）

新增：
- `Config/concord/Makefile`：本地 Concord 核心包 `concord`：
  - `PKG_VERSION:=0.1.1.3`；asset URL `.../download/v0.1.1%2B3`（tag `v0.1.1+3`）
  - aarch64/x86_64 两套 SHA256；目标只支持这两架构
  - 自定义 `Build/Prepare`：tar 根目录无顶层目录，显式 `tar -xzf ... -C $(PKG_BUILD_DIR)`；安装 `/usr/bin/concord`
  - `DEPENDS:=+libstdcpp +libgcc +ca-bundle`；`RSTRIP:=:`
- `Config/patches/nikki-rs-concord.patch`：把上游 `OpenWrt-nikki-rs@v1.0.9` 外壳适配 Concord：
  - `nikki-rs/Makefile`：`DEPENDS` 中 `+clash-rs` → `+concord`
  - `nikki-rs/files/nikki-rs.init`：`PROG="/usr/bin/concord"`；测试命令 `$PROG -d "$RUN_DIR" -t` → `$PROG -t -c "$RUN_PROFILE_PATH"`；启动命令 → `$PROG run -d "$RUN_DIR" -c "$RUN_PROFILE_PATH"`
  - `luci-app-nikki-rs/.../luci.nikki-rs`：`clash-rs -v | cut ...` → `concord --version`
- `Config/concord/test-profile.yaml`：脱敏合成 profile（无真实节点/密钥），覆盖 `rcode://success`、`smart`、fake-ip、external-controller，供本地 `-t` 校验。
- `Scripts/test-concord.sh`：静态检查 + 可选补丁 dry-run + 可选 `CONCORD_BIN` profile 校验。
- 本文件 `Docs/Nikki-Concord实验.md`。

修改：
- `Config/GENERAL.txt`：`CONFIG_PACKAGE_clash-rs=y` → `CONFIG_PACKAGE_concord=y`，新增 `CONFIG_PACKAGE_libstdcpp=y`；仍保留 `nikki-rs`/`luci-app-nikki-rs`/`yq`/`easytier`，默认关闭（Nikki RS 默认 `enabled=0`/`boot_start=0`，无订阅/密钥）。
- `Scripts/Packages.sh`：
  - Nikki RS 固定 `v1.0.9`（`CHKayanami/OpenWrt-nikki-rs`，commit `5436f9c...`）以匹配补丁；
  - clone 后删除上游 `OpenWrt-nikki-rs/clash-rs` 目录，避免混入旧核心；
  - 复制 `Config/concord` 到 `./package/concord`；
  - 日志输出 `concord=0.1.1.3`。
- `Scripts/Handles.sh`：在 SQM 处理前应用 `Config/patches/nikki-rs-concord.patch`，校验 `PROG=/usr/bin/concord`、`run -d`、`+concord`、`concord --version` 均已生效，失败即退出。
- `README.md`、`.github/workflows/WRT-CORE.yml` Release 说明同步为 Concord 实验内核。

## 3. 本地校验（已执行）

```bash
# 静态检查 + 补丁 dry-run + 合成 profile（需要本机有 Concord 二进制时）
CONCORD_BIN=/tmp/concord-test/concord-run.sh \
NIKKI_RS_SRC=/tmp/concord-patch/src \
bash Scripts/test-concord.sh
# 实测输出：shell OK；实验包/补丁静态 OK；patch dry-run OK；{"warnings":[]} OK
```
- `bash -n Scripts/{Packages,Handles,Settings,test-concord}.sh`、`sh -n Config/easytier/...` 通过。
- 补丁对上游 `OpenWrt-nikki-rs@v1.0.9` 三个源文件 `patch --dry-run` 通过。
- Concord x86_64（Alpine musl 运行库）验证：rcode profile `-t` 通过、smart profile `-t` 通过、relay profile 明确失败、`-t -c` 与 `run -d -c` 参数行为符合补丁。
- **未做**：未编译 OpenWrt 固件（`wrt` 树不在本机）；`nikki-rs` 的 nftables/TPROXY 与正式固件路径需 TEST/正式固件实测。

### AX6 aarch64 实机裸跑（旧编号 v11/r38 上 /tmp 临时测试，未改 UCI/未刷机）

- 二进制：官方 `concord-v0.1.1.3-aarch64-unknown-linux-musl`，sha256 `05bb3193f2be25218bdc68857bb457c1333444fcf826c213e30964d8f2698a12`；`--version`→`0.1.1`。
- 运行库：路由器缺少 libstdc++/libgcc，需将 Alpine aarch64 的 `libstdc++.so.6`、`libgcc_s.so.1` 放到 `/tmp/lib` 并设 `LD_LIBRARY_PATH`（固件中由 `+libstdcpp +libgcc` 提供）。
- 真实订阅校验：原始订阅（未 mixin）`-t -c` rc=0、0 警告，支持 `rcode://success`；现网 `run/config.yaml`（clash-rs 生成的 mixin 兼容配置）校验失败，类型 `dns/nameserver`，换 Concord 时应去掉 clash-rs 的 mixin 覆盖。
- 裸跑结果（端口 17890/19090/11053，ruleset 拷入临时 home）：进程存活、日志 0 error；API `/version`→`{"meta":true,"version":"v0.1.1"}`；显式代理 curl google HTTP 200；DNS fake-ip 返回 `198.18.0.4`；**VmRSS 35,664 KB（≈34.8MB）**，5 秒空闲 CPU ticks=0；同机 clash-rs 当前无进程，RSS 无法对比。
- 限制：`libconcord_tsnet.so` 未安装；TPROXY 防回环与 nftables 联调尚未测（编译刷机后验证）。

## 4. 下一步编译与 A/B 测试

1. 先把本实验分支发到远端（需用户确认；本轮未 push）。
2. **TEST=true 预检**（需用户确认触发）：
   ```bash
   gh workflow run QCA-ALL.yml --ref exp/nikki-concord -f TEST=true
   ```
   下载 artifact 检查 `.config`：`CONFIG_PACKAGE_concord=y`、`CONFIG_PACKAGE_libstdcpp=y`、`CONFIG_PACKAGE_libgcc=y`、`CONFIG_PACKAGE_nikki-rs=y`、`CONFIG_PACKAGE_luci-app-nikki-rs=y`、`CONFIG_PACKAGE_yq=y`；无 `CONFIG_PACKAGE_clash-rs=y`；无旧 `nikki`/`mihomo`。
3. 正式编译（需用户确认）：`gh workflow run QCA-ALL.yml --ref exp/nikki-concord`；检查 rootfs：`/usr/bin/concord` 存在、`/usr/bin/clash-rs` 不存在、`/usr/lib/libstdc++.so.6`/`libgcc_s.so.1` 存在；镜像大小预计会增加（Concord aarch64 约 33.8MB，比 r38 clash-rs 21.0MB 大 ~12.8MB；未压缩；具体 squashfs 压缩后大小需编译测）。
4. 刷机（干净 `sysupgrade -n`，需用户确认）后 A/B 对比（建议同一订阅、同 TPROXY/DNS 模式、同测试流量）：
   - 启动/日志：`logread -e nikki-rs`、Nikki RS 页面状态、core.log；`concord -t -c /etc/nikki-rs/run/config.yaml`（先停止写入或复制配置校验）；
   - 内存：`ps | grep concord` RSS（不要用 LuCI 的 VSZ %MEM）；`free -m`；与 r38/ Nikki RS 的 `clash-rs` RSS 和 mihomo 对比；
   - CPU/吞吐：iperf3/curl 大文件、负载、温度；记录 DNS 延迟/失败、TPROXY TCP/UDP、QUIC/游戏、EasyTier/SQM 共存；
   - 兼容性：Kitty 订阅中 `rcode://success` 应正常；检查是否有 relay 策略组/不支持字段；真实节点连通性。
5. 回滚：保留 r38（Nikki RS/clash-rs）或稳定 Nikki 固件；重新 `sysupgrade -n` 即可；本实验不改 `exp/nikki-rs`/`main`。

## 5. 风险与未决

- Concord 预编译二进制**依赖 libstdcpp/libgcc**，本实验新增 libstdcpp，镜像体积预计比 r38 增加；需要编译后核对 `/rom`/sysupgrade 大小余量。
- `libconcord_tsnet.so` 未安装；若 profile 使用 tsnet/Tailscale mesh 会失败（本实验不支持）。
- Concord 不支持 `relay` 策略组（需改用 `dialer-proxy`）；`smart` group 支持；Kitty 订阅含 rcode://success 已实测语法支持，但完整订阅/规则/协议需实机验证。
- Nikki RS 外壳未改 UCI 字段/API 逻辑，只适配 init CLI 与 LuCI 版本查询；LuCI 的 API 状态/日志、重载（SIGHUP）、`test_profile` 行为仍需实测；Nikki RS `nikki-rs.init` 的 `procd_set_param file` 与 Concord `run` 的配置热重载语义可能不同。
- `Packages.sh` 固定 Nikki RS v1.0.9 是为了补丁匹配；升级上游需同步更新补丁/测试；有版本漂移风险。
- 当前只是实验分支本地改动，**未编译、未 push、未刷机、未改路由器**；`test-concord.sh` 的 `CONCORD_BIN` 测试用的是 x86_64 二进制 + Alpine musl 库，不等于 aarch64 路由器实机验证。
