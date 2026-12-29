#!/bin/bash
# SPDX-License-Identifier: MIT
# Concord/Nikki 实验静态与可选二进制校验；不触发构建/不修改路由器。
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BIN="${CONCORD_BIN:-}"
PROFILE="${1:-$ROOT/Config/concord/test-profile.yaml}"

echo '[1/4] shell 语法'
bash -n "$ROOT/Scripts/Packages.sh" "$ROOT/Scripts/Handles.sh" "$ROOT/Scripts/Settings.sh"
sh -n "$ROOT/Config/easytier/files/etc/init.d/easytier"
echo '  OK'

echo '[2/4] 实验包/补丁静态检查'
test -f "$ROOT/Config/concord/Makefile"
grep -q 'PKG_NAME:=concord' "$ROOT/Config/concord/Makefile"
grep -q 'b719544edbfd738bdb9582b32f2dc68800036606dc4ff15b57f9fc19280966a7' "$ROOT/Config/concord/Makefile"
grep -q 'CONFIG_PACKAGE_concord=y' "$ROOT/Config/GENERAL.txt"
grep -q 'CONFIG_PACKAGE_uboot-envtools=y' "$ROOT/Config/GENERAL.txt"
! grep -q '^CONFIG_PACKAGE_clash-rs=y' "$ROOT/Config/GENERAL.txt"
grep -q 'PROG="/usr/bin/concord"' "$ROOT/Config/patches/nikki-rs-concord.patch"
grep -q 'concord --version' "$ROOT/Config/patches/nikki-rs-concord.patch"
grep -q 'supervise.sh' "$ROOT/Config/patches/nikki-rs-concord.patch"
grep -q 'cleanup_hijack_rules' "$ROOT/Config/patches/nikki-rs-concord.patch"
grep -q 'failopen_cleanup' "$ROOT/Config/patches/nikki-rs-concord.patch"
grep -q 'circuit breaker tripped, proxy stopped (direct mode)' "$ROOT/Config/patches/nikki-rs-concord.patch"
grep -q 'listen-routing-mark' "$ROOT/Config/patches/nikki-rs-concord.patch"
grep -q 'api_secret' "$ROOT/Config/patches/nikki-rs-concord.patch"
grep -q "option api_secret ''" "$ROOT/Config/patches/nikki-rs-concord.patch"
grep -q "option api_listen '127.0.0.1:9999'" "$ROOT/Config/patches/nikki-rs-concord.patch"
! grep -q 'zashboard' "$ROOT/Config/patches/nikki-rs-concord.patch"
! grep -q 'update-cn-ip.sh' "$ROOT/Config/patches/nikki-rs-concord.patch"
! grep -q 'store-selected' "$ROOT/Config/patches/nikki-rs-concord.patch"
echo '  OK'

echo '[3/4] 补丁应用 dry-run（若提供上游源码目录）'
if [ -n "${NIKKI_RS_SRC:-}" ] && [ -d "${NIKKI_RS_SRC:-}" ]; then
  TMP="$(mktemp -d)"
  trap 'rm -rf "$TMP"' EXIT
  cp -a "$NIKKI_RS_SRC/." "$TMP/"
  patch -d "$TMP" -p1 --forward --dry-run < "$ROOT/Config/patches/nikki-rs-concord.patch"
  rm -rf "$TMP"
  TMP="$(mktemp -d)"
  cp -a "$NIKKI_RS_SRC/." "$TMP/"
  patch -d "$TMP" -p1 --forward < "$ROOT/Config/patches/nikki-rs-concord.patch" >/dev/null
  grep -q "^[[:space:]]*option enabled '0'" "$TMP/nikki-rs/files/nikki-rs.conf"
  grep -q "^[[:space:]]*option boot_start '0'" "$TMP/nikki-rs/files/nikki-rs.conf"
  grep -q "^[[:space:]]*option api_secret ''" "$TMP/nikki-rs/files/nikki-rs.conf"
  grep -q "^[[:space:]]*option api_listen '127.0.0.1:9999'" "$TMP/nikki-rs/files/nikki-rs.conf"
  sh -n "$TMP/nikki-rs/files/nikki-rs.init"
  sh -n "$TMP/nikki-rs/files/scripts/include.sh"
  sh -n "$TMP/nikki-rs/files/scripts/supervise.sh"
  ! grep -q 'procd_set_param respawn' "$TMP/nikki-rs/files/nikki-rs.init"
  grep -q 'trap stop_supervisor TERM INT' "$TMP/nikki-rs/files/scripts/supervise.sh"
  rm -rf "$TMP"
  echo '  OK'
else
  echo '  SKIP: 未设置 NIKKI_RS_SRC'
fi

echo '[4/4] Concord profile 校验（可选）'
if [ -n "$BIN" ] && [ -x "$BIN" ]; then
  "$BIN" -t -c "$PROFILE"
  echo '  OK'
else
  echo '  SKIP: 未设置可执行的 CONCORD_BIN（本机无 musl loader 时可跳过）'
fi
