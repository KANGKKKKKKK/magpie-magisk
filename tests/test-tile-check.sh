#!/bin/sh
# tile-check.sh 的纯宿主替身回归：固定系统路径重写到临时夹具，绝不调用真 su / 启停。
# 用法: sh tests/test-tile-check.sh；无需手机、root 方案、sqlite 或其他外部脚本。
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
SRCDIR=${TEST_SRC_DIR:-$HERE/..}
B=$(mktemp -d "${TMPDIR:-/tmp}/magpie-tile-check.XXXXXX") || exit 1
trap 'rm -rf "$B"' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
PASS=0; FAIL=0
ok() { PASS=$((PASS + 1)); echo "  PASS  $1"; }
bad() { FAIL=$((FAIL + 1)); echo "  FAIL  $1"; }
HOST_SH=$(command -v sh); HOST_CAT=$(command -v cat); HOST_LS=$(command -v ls)
export HOST_SH HOST_CAT HOST_LS
FIX="$B/fixture"; export FIX
mkdir -p "$B/bin" "$FIX"
sed -e "s#/data/adb/modules#$FIX/modules#g" \
    -e "s#/sys/fs/cgroup#$FIX/cgroup#g" \
    -e "s#/proc#$FIX/proc#g" \
    -e "s#/data/system#$FIX/system#g" \
    "$SRCDIR/scripts/tile-check.sh" > "$B/check.sh"
cp "$SRCDIR/scripts/tile-app.sh" "$B/tile-app.sh" || exit 1

cat > "$B/bin/pm" <<'MOCK'
#!/bin/sh
[ "$*" = 'list packages -U --show-versioncode --user 0 com.ruin.magpie.tile' ] || exit 1
"$HOST_CAT" "$FIX/packages"
exit "$PM_RC"
MOCK
cat > "$B/bin/settings" <<'MOCK'
#!/bin/sh
case "$*" in
  '--user 0 get secure oplus_sysui_qs_tiles')
    "$HOST_CAT" "$FIX/qs.oplus"
    if [ -r "$FIX/qs.oplus.err" ]; then "$HOST_CAT" "$FIX/qs.oplus.err" >&2; fi
    exit "$OPLUS_QS_RC" ;;
  '--user 0 get secure sysui_qs_tiles')
    : > "$FIX/standard-read"
    "$HOST_CAT" "$FIX/qs"
    if [ -r "$FIX/qs.err" ]; then "$HOST_CAT" "$FIX/qs.err" >&2; fi
    exit "$QS_RC" ;;
  'get global cached_apps_freezer') echo disabled; exit 0 ;;
  *) exit 1 ;;
esac
MOCK
cat > "$B/bin/dumpsys" <<'MOCK'
#!/bin/sh
"$HOST_CAT" "$FIX/dump" || exit $?
# 若解析器提前退出导致 SIGPIPE，就到不了这里；大输出用例据此确认消费到尾。
: > "$FIX/dump-consumed"
exit "$DUMP_RC"
MOCK
cat > "$B/magisk.mock" <<'MOCK'
#!/bin/sh
"$HOST_CAT" "$FIX/sql"
exit "$SQL_RC"
MOCK
cat > "$B/bin/service" <<'MOCK'
#!/bin/sh
exit 1
MOCK
cat > "$B/bin/ls" <<'MOCK'
#!/bin/sh
[ "$LS_RC" = 0 ] || exit "$LS_RC"
exec "$HOST_LS" "$@"
MOCK
cat > "$B/bin/sh" <<'MOCK'
#!/bin/sh
[ "$#" = 2 ] && [ "$1" = "$FIX/modules/magpie/scripts/magpie.service" ] && [ "$2" = status ] || {
  : > "$FIX/unexpected-control"; exit 97;
}
exec "$HOST_SH" "$@"
MOCK
for _cmd in su kill; do
  cat > "$B/bin/$_cmd" <<'MOCK'
#!/bin/sh
: > "$FIX/unexpected-control"
exit 98
MOCK
done
chmod 755 "$B/bin/"* "$B/magisk.mock"
# 子进程只看白名单宿主工具与替身，不允许 fallback 到手机上的真实命令。
for _cmd in cat sed grep head tr awk; do
  ln -s "$(command -v "$_cmd")" "$B/bin/$_cmd"
done
MOCK_PATH="$B/bin"

# Linux sh 的内置 printf 没有 Android 外部 /system/bin/printf 的 argv 上限。
# 用 shell 函数先拦截单参数 >=128 KiB，不能依赖 PATH 外部桩覆盖内置命令。
cat > "$B/printf-limit.sh" <<'MOCK'
printf() {
  for _printf_arg do
    if [ "${#_printf_arg}" -ge 131072 ]; then
      : > "$FIX/printf-arg-too-long"
      echo 'printf: Argument list too long' >&2
      return 126
    fi
  done
  command printf "$@"
}
MOCK
cat > "$B/run-check.sh" <<'MOCK'
. "$1"
. "$2"
MOCK

build() {
  rm -rf "$FIX"; mkdir -p "$FIX/modules/magpie/scripts" "$FIX/proc/11" \
    "$FIX/cgroup/uid_10330/pid_11" "$FIX/system"
  PM_RC=0; QS_RC=0; OPLUS_QS_RC=0; DUMP_RC=0; SQL_RC=0; LS_RC=0; SVC_RC=0
  export PM_RC QS_RC OPLUS_QS_RC DUMP_RC SQL_RC LS_RC SVC_RC
  cp "$B/magisk.mock" "$B/bin/magisk"
  printf 'package:com.ruin.magpie.tile versionCode:88 uid:10330\n' > "$FIX/packages"
  printf 'wifi,custom(com.ruin.magpie.tile/.MagpieTileService),bt\n' > "$FIX/qs"
  printf 'null\n' > "$FIX/qs.oplus"
  printf 'spec=custom(com.ruin.magpie.tile/.MagpieTileService),secondaryLabel=运行中,more=value]\n' > "$FIX/dump"
  printf 'policy=2\n' > "$FIX/sql"
  printf 'running (PID 41)\n' > "$FIX/svc"
  printf '0::/uid_10330/pid_11\n' > "$FIX/proc/11/cgroup"
  printf '0\n' > "$FIX/cgroup/uid_10330/pid_11/cgroup.freeze"
  printf 'populated 1\nfrozen 0\n' > "$FIX/cgroup/uid_10330/pid_11/cgroup.events"
  cat > "$FIX/modules/magpie/scripts/magpie.service" <<'MOCK'
#!/bin/sh
"$HOST_CAT" "$FIX/svc"
exit "$SVC_RC"
MOCK
}
get() { printf '%s\n' "$OUT" | sed -n "s/^$1=//p"; }
expect() {
  if [ "$(get "$1")" = "$2" ]; then ok "$3"; else bad "$3（$1 应为 $2）"; fi
}
run_check() {
  OUT=$(PATH="$MOCK_PATH" "$HOST_SH" "$B/run-check.sh" "$B/printf-limit.sh" "$B/check.sh" 2>"$B/check.err"); RC=$?
  if [ "$RC" = 0 ] && [ "$(printf '%s\n' "$OUT" | tail -1)" = done=1 ] && [ "$(get 'done')" = 1 ] && [ ! -e "$FIX/printf-arg-too-long" ]; then
    ok "协议正常结束且最后只有一条 done=1"
  else
    bad "协议未完整结束（rc=$RC）"
  fi
}

echo "== tile-check 正常取数与 doctor 既有字段兼容"
build; run_check
expect mod 1 "模块已安装"
expect svc running "服务正常运行"
expect installed 1 "精确包名已安装"
expect uid 10330 "UID 字段兼容"
expect vcode 88 "版本字段兼容"
expect magisk 2 "Magisk 策略字段兼容"
expect inqs 1 "磁贴位于控制中心"
expect qs_source standard "确认厂商键未设置后报告标准列表为来源"
expect qs_state added "布局摘要与实际放置判断一致"
expect painted 运行中 "绘制标签字段兼容"
expect alive 1 "仅统计存活且 UID 相符的进程"
expect frozen 0 "确定可运行时才报告 frozen=0"
expect freezer '' "无冻结器线索仍保留原空值"
[ ! -e "$FIX/unexpected-control" ] && ok "只调用了沙箱 status，未调用 su / kill / 启停" || bad "触碰真实控制路径"

echo "== pm 缺失、失败、异常输出与确定未安装"
build; PM_RC=1; run_check
expect installed unknown "pm 失败不能当未安装"
build; : > "$FIX/packages"; run_check
expect installed 0 "成功空结果才是未安装"
build; printf 'package:com.ruin.magpie.tile.extra versionCode:1 uid:10330\n' > "$FIX/packages"; run_check
expect installed 0 "相似包名不能冒充磁贴 App"
build; printf 'Error: service unavailable\n' > "$FIX/packages"; run_check
expect installed unknown "零退出码的错误文本仍是未知"
build; printf 'package:com.ruin.magpie.tile versionCode:88\n' > "$FIX/packages"; run_check
expect installed unknown "缺失 UID 不能当未安装"
build; printf 'package:com.ruin.magpie.tile versionCode:88 uid:10330 uid:110330\n' > "$FIX/packages"; run_check
expect installed unknown "歧义 UID 不能误用其他用户的包记录"
build; printf 'package:com.ruin.magpie.tile versionCode:88 uid:110330\n' > "$FIX/packages"; run_check
expect installed unknown "不能用非主用户 UID 核对授权或冻结"
build; printf 'package:com.ruin.magpie.tile uid:10330\n' > "$FIX/packages"; run_check
expect vcode unknown "缺失版本号保留未知"

echo "== 关键命令失败不能借残留输出伪造正常结论"
build; SVC_RC=1; printf 'stopped\n' > "$FIX/svc"; run_check
expect svc unknown "status 非零退出不能报告 stopped"
build; QS_RC=1; run_check
expect inqs unknown "settings 失败不能报告未加入"
build; printf 'Error: denied\n' > "$FIX/qs"; run_check
expect inqs unknown "settings 错误文本不能报告未加入"
build; printf 'null\n' > "$FIX/qs"; run_check
expect inqs unknown "null 可能回落到默认布局，不能报告未加入"
expect qs_state unset "区分列表未设置和确实缺项"
build; DUMP_RC=1; run_check
expect painted unknown "dumpsys 失败保留未知"
build; SQL_RC=1; run_check
expect magisk unknown "可选 sqlite 失败保留未知"
build; rm "$B/bin/magisk"; run_check
expect magisk unknown "未安装 Magisk 也可完成体检，无重依赖"
expect inqs 1 "没有 Magisk 记录不影响磁贴列表核验"

echo "== User 0 磁贴列表统一判据"
build; printf ' wifi,\tcustom(com.ruin.magpie.tile/com.ruin.magpie.tile.MagpieTileService) ,bt\r\n' > "$FIX/qs"; run_check
expect inqs 1 "接受完整组件名及各项首尾空白"
build; printf 'default, custom(com.ruin.magpie.tile/.MagpieTileService) ,\n' > "$FIX/qs"; run_check
expect inqs 1 "默认布局和显式磁贴并存时可确认已添加"
build; printf 'wifi,custom(com.ruin.magpie.tile/.MagpieTileServiceOther)\n' > "$FIX/qs"; run_check
expect inqs 0 "合法列表中的近似组件不是目标"
build; printf 'wifi, default, bt\n' > "$FIX/qs"; run_check
expect inqs unknown "默认布局展开结果未知"
build; printf 'wifi\ncustom(com.ruin.magpie.tile/.MagpieTileService)\n' > "$FIX/qs"; run_check
expect inqs unknown "多行或部分输出不能证明已添加"
build; printf 'Permission denial\n' > "$FIX/qs.err"; run_check
expect inqs unknown "读到了匹配项目但命令混入诊断仍未知"
build; mv "$FIX/qs" "$FIX/qs.err"; : > "$FIX/qs"; run_check
expect inqs unknown "仅标准错误包含目标项不能证明已添加"
build; printf 'Error:\n' > "$FIX/qs"; run_check
expect inqs unknown "无正文的错误标签不能当成磁贴列表"

echo "== ColorOS 独立控制中心布局"
build; printf 'wifi,bt\n' > "$FIX/qs"
printf 'wifi, custom(com.ruin.magpie.tile/.MagpieTileService), fixture_other_tile\n' > "$FIX/qs.oplus"; run_check
expect inqs 1 "只有 Oplus 布局含目标时也能识别已添加"
expect qs_source oplus "自查报告实际采用了 ColorOS 独立布局"
expect qs_state added "只给出目标是否命中"
if printf '%s\n' "$OUT" | grep -Fq fixture_other_tile; then bad "自查意外输出其他磁贴"; else ok "自查不回显其他磁贴"; fi
[ ! -e "$FIX/standard-read" ] && ok "有独立布局时不读取旧列表" || bad "读取了旧列表"
build; printf 'wifi,custom(com.ruin.magpie.tile/com.ruin.magpie.tile.MagpieTileService),bt\n' > "$FIX/qs.oplus"
QS_RC=1; rm "$B/bin/magisk"; run_check
expect inqs 1 "独立布局支持全类名，无需标准键或 Magisk 记录"
build; printf 'wifi,custom(com.ruin.magpie.tile/.MagpieTileServiceOther)\n' > "$FIX/qs.oplus"; run_check
expect inqs 0 "Oplus 近似项和旧列表里的目标都不能冒充已放置"
build; printf 'default,wifi\n' > "$FIX/qs.oplus"; run_check
expect inqs unknown "独立默认布局未知时不采信旧列表"
expect qs_state default "区分默认布局与格式错误"
build; printf '{"tiles":["custom(com.ruin.magpie.tile/.MagpieTileService)"]}\n' > "$FIX/qs.oplus"; run_check
expect inqs unknown "不能在未知格式里仅凭子串判定已添加"
expect qs_state invalid "区分无法解析与读取失败"
build; : > "$FIX/qs.oplus"; run_check
expect inqs unknown "空输出不同于成功读取的 null"
expect qs_state empty "区分空列表与无保存记录"
build; printf 'Error: fixture_sensitive_diagnostic\n' > "$FIX/qs.oplus.err"; run_check
expect inqs unknown "厂商键有 stderr 时不回退到旧列表"
expect qs_source oplus "读取失败也标记实际尝试的来源"
expect qs_state read_error "只报告读取失败，不把诊断当数据"
if printf '%s\n' "$OUT" | grep -Fq fixture_sensitive_diagnostic || grep -Fq fixture_sensitive_diagnostic "$B/check.err"; then
  bad "自查意外输出命令诊断"
else
  ok "自查不回显原始命令诊断"
fi
build; OPLUS_QS_RC=1; run_check
expect inqs unknown "厂商键查询失败时不回退到旧列表"
build; run_check
expect inqs 1 "厂商键明确未设置时沿用标准布局"
[ -f "$FIX/standard-read" ] && ok "null 确实走标准键" || bad "没有回退标准键"

build; mv "$B/tile-app.sh" "$B/saved-helper.sh"; run_check
expect inqs unknown "共享判据缺失时不编造结果"
expect svc running "共享判据缺失不影响独立的服务诊断"
mv "$B/saved-helper.sh" "$B/tile-app.sh"
build; : > "$FIX/sql"; run_check
expect magisk unknown "无策略记录不伪造允许或拒绝"

echo "== dumpsys 流式读取与 Android printf 单参数边界"
# 先证明边界替身确实生效；超长值只进 shell 函数，绝不传给外部 printf。
build
awk 'BEGIN { for (i = 0; i < 131072; i++) printf "x" }' > "$FIX/oversize-arg"
PATH="$MOCK_PATH" "$HOST_SH" -c '. "$1"; _arg=$(cat "$FIX/oversize-arg"); printf "%s" "$_arg"' sh "$B/printf-limit.sh" > /dev/null 2> "$B/limit.err"
_LIMIT_RC=$?
[ "$_LIMIT_RC" = 126 ] && [ -f "$FIX/printf-arg-too-long" ] && grep -q 'Argument list too long' "$B/limit.err" && ok "printf 函数可靠模拟 Android 的 128 KiB 单参数失败" || bad "printf 边界替身未生效"

large_dump() {
  # 超过 512 KiB，目标在头部；解析器找到 label 也必须继续消费到尾。
  {
    printf 'spec=custom(com.ruin.magpie.tile/.MagpieTileService),secondaryLabel=运行中,more=value]\n'
    awk 'BEGIN { for (i = 0; i < 8192; i++) print "unrelated-systemui-data-0123456789-abcdefghijklmnopqrstuvwxyz-0123456789" }'
    printf 'spec=custom(com.ruin.magpie.tile/.MagpieTileService),secondaryLabel=已停止,more=value]\n'
  } > "$FIX/dump"
}
build; large_dump
[ "$(wc -c < "$FIX/dump")" -gt 262144 ] && ok "大 dumpsys 夹具确实超过 256 KiB" || bad "大输出夹具不足 256 KiB"
run_check
expect painted 运行中 "大输出成功仍返回首个目标 label，不触发外部 printf argv 上限"
[ -f "$FIX/dump-consumed" ] && [ ! -s "$B/check.err" ] && ok "找到首个目标后仍完整消费大输出且没有 printf 报错" || bad "提前停读或出现参数过长错误"
build; large_dump; DUMP_RC=7; run_check
expect painted unknown "大输出带合法 label 但最终非零退出必须 unknown"
[ -f "$FIX/dump-consumed" ] && ok "失败 dump 的大正文也完整消费到尾再检查退出状态" || bad "失败大输出未完整消费"
build
awk 'BEGIN { for (i = 0; i < 8192; i++) print "unrelated-systemui-data-0123456789-abcdefghijklmnopqrstuvwxyz-0123456789" }' > "$FIX/dump"
printf 'spec=custom(com.ruin.magpie.tile/.MagpieTileService),secondaryLabel=已停止,more=value]\n' >> "$FIX/dump"
run_check
expect painted 已停止 "目标位于超过 256 KiB 的尾部时仍能找到"
build
awk 'BEGIN { for (i = 0; i < 300000; i++) printf "x" }' > "$FIX/dump"
printf ' spec=custom(com.ruin.magpie.tile/.MagpieTileService),secondaryLabel=运行中,more=value]\n' >> "$FIX/dump"
run_check
expect painted 运行中 "单行超过 256 KiB 也不把整行送进 shell argv"

# 无结尾换行时也不能把退出哨兵粘在最后一条记录上。
build; printf 'spec=custom(com.ruin.magpie.tile/.MagpieTileService),secondaryLabel=运行中,more=value]' > "$FIX/dump"; run_check
expect painted 运行中 "成功 dump 不带结尾换行仍能解析"
build; printf 'spec=custom(com.ruin.magpie.tile/.MagpieTileService),secondaryLabel=运行中,more=value]' > "$FIX/dump"; DUMP_RC=1; run_check
expect painted unknown "失败 dump 不带结尾换行仍可靠报告 unknown"
build; large_dump
printf '__MAGPIE_DUMP_RC__=0\n' >> "$FIX/dump"
DUMP_RC=3; run_check
expect painted unknown "正文中的伪成功哨兵不能覆盖真实退出失败"

echo "== painted 多目标、空标签、无目标与畸形内容"
build
printf '%s\n' \
  'spec=custom(com.ruin.magpie.tile/.MagpieTileService),secondaryLabel=运行中,more=value]' \
  'spec=custom(com.ruin.magpie.tile/.MagpieTileService),secondaryLabel=已停止,more=value]' > "$FIX/dump"
run_check
expect painted 运行中 "多行多个目标保留首个合法标签"
build
printf '%s\n' 'spec=custom(com.ruin.magpie.tile/.MagpieTileService),secondaryLabel=已停止,more=x] spec=custom(com.ruin.magpie.tile/.MagpieTileService),secondaryLabel=运行中,more=y]' > "$FIX/dump"
run_check
expect painted 已停止 "同一行多个目标不贪婪地取到后一个标签"
build
printf '%s\n' \
  'spec=custom(com.ruin.magpie.tile/.MagpieTileService),secondaryLabel=,more=value]' \
  'spec=custom(com.ruin.magpie.tile/.MagpieTileService),secondaryLabel=运行中,more=value]' > "$FIX/dump"
run_check
expect painted '' "合法空 label 保留为空，不能被后一个标签覆盖"
build; printf 'spec=custom(com.ruin.magpie.tile/.MagpieTileService),secondaryLabel=null,more=value]\n' > "$FIX/dump"; run_check
expect painted null "null label 保留原值供界面判断尚未绘制"
build; printf 'spec=custom(com.ruin.magpie.tile/com.ruin.magpie.tile.MagpieTileService),secondaryLabel=运行中,more=value]\n' > "$FIX/dump"; run_check
expect painted 运行中 "同一目标的完整类名写法仍可解析"
build
printf '%s\n' \
  'spec=custom(com.ruin.magpie.tile.extra/.MagpieTileService),secondaryLabel=错误包,more=value]' \
  'spec=custom(com.ruin.magpie.tile/.OtherService),secondaryLabel=错误类,more=value]' \
  'spec=custom(com.ruin.magpie.tile/.MagpieTileService),secondaryLabel=运行中,more=value]' > "$FIX/dump"
run_check
expect painted 运行中 "相似包名与其他组件不能抢占目标标签"
build
printf '%s\n' \
  'spec=custom(com.ruin.magpie.tile/.MagpieTileService),label=没有副标签,more=value]' \
  'spec=custom(com.ruin.magpie.tile/.MagpieTileService),secondaryLabel=已停止,more=value]' > "$FIX/dump"
run_check
expect painted 已停止 "缺少 secondaryLabel 的记录跳过并继续找合法目标"
build; : > "$FIX/dump"; run_check
expect painted unknown "成功空 dump 不是确定的空标签"
build; printf 'spec=custom(com.example/.Tile),secondaryLabel=运行中,more=value]\n' > "$FIX/dump"; run_check
expect painted unknown "成功但没有目标时保持 unknown"
build; printf 'Error: permission denied\n' > "$FIX/dump"; run_check
expect painted unknown "零退出的错误文本仍不能冒充空标签"
build; printf 'spec=custom(com.ruin.magpie.tile/.MagpieTileService),label=运行中,more=value]\n' > "$FIX/dump"; run_check
expect painted unknown "目标缺少 secondaryLabel 时保持 unknown"
build; printf 'spec=custom(com.ruin.magpie.tile/.MagpieTileService),secondaryLabel=运行中,more=value\n' > "$FIX/dump"; run_check
expect painted unknown "目标记录缺少闭合括号时拒绝残缺内容"
build; printf 'spec=custom(com.ruin.magpie.tile/.MagpieTileService),secondaryLabel=运行中]\n' > "$FIX/dump"; run_check
expect painted unknown "缺少字段结束分隔符时拒绝畸形标签"
build; printf 'spec=custom(com.ruin.magpie.tile/.MagpieTileService),secondaryLabel=运行\t中,more=value]\n' > "$FIX/dump"; run_check
expect painted unknown "控制字符标签不能污染单行自查协议"
build
{
  printf 'spec=custom(com.ruin.magpie.tile/.MagpieTileService),secondaryLabel='
  awk 'BEGIN { for (i = 0; i < 150000; i++) printf "x" }'
  printf ',more=value]\n'
} > "$FIX/dump"
run_check
expect painted unknown "畸形超长 label 不捕获到 shell，也不会触发 argv 上限"
# 解析器本身失败也必须 unknown，不能借空输出伪造空 label。
build; rm "$B/bin/awk"; printf '#!/bin/sh\nexit 4\n' > "$B/bin/awk"; chmod 755 "$B/bin/awk"; run_check
expect painted unknown "awk 解析失败时可靠回退 unknown"
rm "$B/bin/awk"; ln -s "$(command -v awk)" "$B/bin/awk"

build; sed 's/运行中/运行中 · 请再点一次/' "$FIX/dump" > "$FIX/next"; mv "$FIX/next" "$FIX/dump"; run_check
expect painted 运行中 "二次点按提示不该被当成状态不一致"
build; sed 's/运行中/正在核对…/' "$FIX/dump" > "$FIX/next"; mv "$FIX/next" "$FIX/dump"; run_check
expect painted 处理中 "正在核对保留为暂态，不作为服务判断"

echo "== proc / cgroup 未知不会变成零"
build; rm "$FIX/proc/11/cgroup"; run_check
expect alive unknown "proc cgroup 读取失败时 alive 未知"
expect frozen unknown "proc cgroup 读取失败时 frozen 未知"
build; printf '2:cpu:/uid_10330/pid_11\n' > "$FIX/proc/11/cgroup"; run_check
expect alive unknown "无法识别的 cgroup 层级不当成死进程"
expect frozen unknown "无法识别的层级不当成未冻结"
build; rm "$FIX/cgroup/uid_10330/pid_11/cgroup.events"; run_check
expect alive 1 "冻结状态未知不丢失已确认的存活进程"
expect frozen unknown "cgroup.events 缺失不能报告未冻结"
build; printf 'populated 1\nfrozen bad\n' > "$FIX/cgroup/uid_10330/pid_11/cgroup.events"; run_check
expect frozen unknown "无效冻结值不能报告未冻结"
build; rm -rf "$FIX/cgroup/uid_10330"; run_check
expect alive unknown "无法访问 UID cgroup 时存活数未知"
expect frozen unknown "无法访问 UID cgroup 时冻结数未知"
build; LS_RC=1; run_check
expect alive unknown "cgroup 枚举失败保留未知"
expect frozen unknown "cgroup 枚举失败不报告零冻结"
build; rm -rf "$FIX/proc/11"; run_check
expect alive 0 "已死 PID 的 cgroup 残留可确定跳过"
expect frozen 0 "仅有已死残留时冻结数为零"
build; printf '0::/uid_90000/pid_11\n' > "$FIX/proc/11/cgroup"; run_check
expect alive 0 "其他 UID 的沙箱进程不能计入磁贴"
build; printf 'populated 1\nfrozen 1\n' > "$FIX/cgroup/uid_10330/pid_11/cgroup.events"; run_check
expect frozen 1 "父级冻结时，就算本级请求为 0，仍报告已冻结"
build; printf '1\n' > "$FIX/cgroup/uid_10330/pid_11/cgroup.freeze"; run_check
expect frozen 0 "本级请求冻结但尚未生效不能报已冻结"
build; printf 'frozen 1\nfrozen 0\n' > "$FIX/cgroup/uid_10330/pid_11/cgroup.events"; run_check
expect frozen unknown "重复 frozen 字段不是可靠证据"
build; mkdir -p "$FIX/cgroup/uid_10330/pid_12" "$FIX/proc/12"; run_check
expect alive unknown "部分 proc 不可读时不能把可读子集当完整数量"
expect frozen unknown "部分 proc 不可读时不能推断全部未冻结"

echo "== 模块缺失与访问失败分开"
build; rm -rf "$FIX/modules/magpie"; run_check
expect mod 0 "可读模块目录内不存在本模块才报告未安装"
build; rm -rf "$FIX/modules"; run_check
expect mod unknown "模块父目录不可访问时报告未知"

echo
echo "结果： PASS $PASS ， FAIL $FAIL"
[ "$FAIL" = 0 ] || exit 1
