#!/usr/bin/env bash
# 检查本机读取 GitHub Packages 的令牌配置（docs/toolchain.md §4）。
# 只检查文件和条目是否齐全；不打印令牌内容，不联网。
# mk-core 是公开仓库，SwiftPM 不需要令牌，所以不检查 ~/.netrc。
set -u

fail=0
ok()   { echo "OK      $1"; }
bad()  { echo "MISSING $1"; fail=1; }

f="$HOME/.gradle/gradle.properties"
if [ -f "$f" ]; then
  ok "$f 存在"
  for k in gpr.user gpr.key; do
    if grep -Eq "^[[:space:]]*${k//./\\.}[[:space:]]*=[[:space:]]*[^[:space:]]" "$f"; then ok "$f 有 $k"; else bad "$f 缺少 $k 或值为空"; fi
  done
else
  bad "$f 不存在（Gradle 需要 gpr.user 和 gpr.key）"
fi

if [ "$fail" -eq 0 ]; then echo "令牌配置检查通过"; else echo "令牌配置检查未通过" >&2; fi
exit "$fail"
