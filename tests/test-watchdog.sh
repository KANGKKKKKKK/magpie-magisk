#!/bin/sh
# 执行 service.sh 的完整生产看门狗（含初始化、sleep 和循环），只替换外部边界。
# 虚拟时钟严格按 sleep 的实参前进；不复制退避算法，不启动真实 Magpie。
# WATCHDOG_SOURCE 可指向旧版 service.sh，用同一套回归验证缺陷确实能被检出。
# 生成夹具脚本和检查源码时，变量必须留给子脚本展开。
# shellcheck disable=SC2016
set -u

HERE=$(cd "$(dirname "$0")" && pwd)
SRC=${WATCHDOG_SOURCE:-$HERE/../service.sh}
if [ -d /tmp ] && [ -w /tmp ]; then _TMPBASE=/tmp; else _TMPBASE=/data/local/tmp; fi
TEST_ROOT=$(mktemp -d "${TEST_BASE:-${TMPDIR:-$_TMPBASE}/magpie-watchdog-test}.XXXXXX") || exit 1
WD=$TEST_ROOT/case
trap 'rm -rf "$TEST_ROOT"' EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM
PASS=0; FAIL=0

ok()  { PASS=$((PASS+1)); echo "  PASS  $1"; }
bad() { FAIL=$((FAIL+1)); echo "  FAIL  $1"; }
eq() {
  if [ "$1" = "$2" ]; then ok "$3"; else bad "$3：期望 [$2]，实际 [$1]"; fi
}
count() { if [ -f "$2" ]; then grep -c "$1" "$2" || :; else echo 0; fi; }
logtext() { cat "$WD/run/watchdog.log" 2>/dev/null; }
col() { awk -v c="$1" '{print $c}' "$WD/trace" | tr '\n' ' ' | sed 's/ $//'; }
at() { awk -v n="$1" -v c="$2" '$1 == n {print $c}' "$WD/trace"; }
put_elf() { mkdir -p "$WD/bin"; printf '\177ELF\002\001\001' > "$WD/bin/magpie"; chmod 755 "$WD/bin/magpie"; }

build() {
  rounds=$1
  rm -rf "$WD"; mkdir -p "$WD/run" "$WD/scripts" "$WD/proc"
  # 进程目录定向到夹具，令其中的相对写入也不可能落到真实 /proc。
  sed 's|"/proc/\$1|"$WD/proc/$1|g' "$HERE/../scripts/lib.sh" > "$WD/scripts/lib.sh"
  printf '1\n' > "$WD/probe"
  : > "$WD/before.sh"
  printf 'exit 1\n' > "$WD/start.sh"
  cat > "$WD/fixture.sh" <<'FIXTURE'
# 只模拟外部观测：进程枚举、/proc 样本、时钟和控制器结果。
clear_process() { printf '1\n' > "$WD/probe"; rm -f "$WD/pid"; }
show_process() {
  printf '0 %s\n' "$1" > "$WD/probe"
  printf '%s\n' "$1" > "$WD/pid"
  mkdir -p "$WD/proc/$1"
  # comm 故意包含空格与右括号，starttime 是 stat 的第 22 项。
  printf '%s (magpie ) worker) S 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 %s\n' "$1" "$2" > "$WD/proc/$1/stat"
  [ -e "$WD/proc/$1/oom_score_adj" ] || printf '%s\n' -1000 > "$WD/proc/$1/oom_score_adj"
}
put_elf() { mkdir -p "$WD/bin"; printf '\177ELF\002\001\001' > "$WD/bin/magpie"; chmod 755 "$WD/bin/magpie"; }
magpie_main_pid() {
  read -r _fake_rc _fake_pid < "$WD/probe"
  [ -z "$_fake_pid" ] || printf '%s\n' "$_fake_pid"
  return "$_fake_rc"
}
magpie_pid_command() {
  [ ! -e "$WD/identity-unknown" ] || return 2
  if [ -e "$WD/reuse-in-probe" ]; then
    rm "$WD/reuse-in-probe"
    show_process "$1" "$((_clock * 100))"
  fi
  if [ -e "$WD/replace-proc-dir" ] && [ . -ef "$WD/proc/$1" ]; then
    # 身份样本保持一致，目录已经不是同一个：写入前还必须校验目录身份。
    rm "$WD/replace-proc-dir"
    mv "$WD/proc/$1" "$WD/previous-proc"
    mkdir "$WD/proc/$1"
    cp "$WD/previous-proc/stat" "$WD/proc/$1/stat"
    printf '500\n' > "$WD/proc/$1/oom_score_adj"
  fi
  [ "$1" = "$(command cat "$WD/pid" 2>/dev/null)" ] && [ "$2" = serve ] && [ "$3" = "$WD/bin/magpie" ]
}
cat() {
  case "$*" in
    "$WD/proc/uptime")
      [ ! -e "$WD/uptime-unreadable" ] || return 1
      if [ -e "$WD/uptime-malformed" ]; then printf 'unknown\n'; else printf '%s.00 0.00\n' "$_clock"; fi ;;
    "$WD"/proc/*/stat)
      [ ! -e "$WD/stat-unreadable" ] || return 1
      [ "$1" = "$WD/proc/$(command cat "$WD/pid" 2>/dev/null)/stat" ] || return 1
      if [ -e "$WD/stat-malformed" ]; then printf 'truncated\n'; else command cat "$1"; fi ;;
    *) command cat "$@" ;;
  esac
}
date() {
  if [ "$*" = +%s ]; then
    _wall=$(command cat "$WD/wall-offset" 2>/dev/null) || _wall=0
    echo "$((_clock + _wall))"
  else printf 'T%s\n' "$_clock"; fi
}
lan_ip() {
  echo sampled >> "$WD/lan-probes"
  if [ -e "$WD/reuse-after-sample" ]; then
    _fake_pid=$(command cat "$WD/pid") || return 1
    show_process "$_fake_pid" "$((_clock * 100))"
  fi
  echo 192.168.1.2
}
wait_boot_completed() { return 0; }
rotate_log() { echo "$_round" >> "$WD/rotations"; magpie_rotate_log "$1" "$LOG_MAX_BYTES"; }
sleep() {
  # 记录刚结束的一轮；连 continue（缺本体）也会到达下一次 sleep。
  if [ "$_round" -gt 0 ]; then
    printf '%s %s %s %s %s %s %s\n' "$_round" "$_clock" "$_wait" "$_fail" \
      "${_recovering:-0}" "${_healthy_id:--}" "${_healthy_since:-0}" >> "$WD/trace"
  fi
  [ "$_round" -lt "$ROUNDS" ] || exit 0
  _round=$((_round + 1))
  _clock=$((_clock + $1))
  printf '%s\n' "$1" >> "$WD/sleeps"
  printf '%s\n' "$_clock" > "$WD/clock"
  . "$WD/before.sh"
}
FIXTURE
  cat > "$WD/scripts/magpie.service" <<'CONTROLLER'
#!/bin/sh
WD=$(cd "$(dirname "$0")/.." && pwd)
. "$WD/fixture.sh"
printf '%s\n' "$*" >> "$WD/verbs"
_start_n=$(wc -l < "$WD/verbs")
_clock=$(cat "$WD/clock")
. "$WD/start.sh"
CONTROLLER
  printf '#!/bin/sh\nexit 0\n' > "$WD/scripts/status.sh"
  {
    printf 'WD="%s"\nMODDIR="$WD"\nMP="$WD"\nWATCH_LOG="$WD/run/watchdog.log"\n' "$WD"
    printf 'ROUNDS=%s\nMAGPIE_WATCH_INTERVAL=30\nLOG_MAX_BYTES=5242880\n_round=0\n_clock=0\n' "$rounds"
    echo '. "$WD/scripts/lib.sh"'
    echo '. "$WD/fixture.sh"'
    echo 'BOOT_DIR_ID=$(stat -c "%d:%i" "$MODDIR")'
    sed -n '/^boot_module_active()/,/^}/p' "$SRC"
    sed -n '/^boot_log_paths_safe()/,/^}/p' "$SRC"
    # 从巡检配置起一直运行到文件尾：保留生产初始化、helper 和 while/sleep。
    # 只去掉外层后台符号，让测试同步结束；不会执行前面的开机首次启动任务。
    awk '/^WATCH_INTERVAL=/ { inside = 1 }
         inside { if ($0 == ") &") print ")"; else print }' "$SRC" | sed 's|/proc/|$WD/proc/|g'
  } > "$WD/loop.sh"
}

run_loop() {
  if sh "$WD/loop.sh" > "$WD/output" 2>&1; then
    eq "$(count '^[0-9]' "$WD/trace")" "$rounds" "完整执行 $rounds 轮生产循环"
  else
    bad "生产循环异常退出"
    cat "$WD/output"
  fi
}

# 固定的 30 秒配置回归预期；这些是断言，不是另一份退避实现。
CRASH_WAITS='30 30 60 120 240 480 600 600 600 600 600 600'
CRASH_FAILS='0 1 2 3 4 5 6 7 8 9 10 11'


echo '== 0 完整生产循环抽取自检'
build 12
for key in 'sleep "$_wait"' 'WATCHDOG-BODY' 'magpie_bin_usable' 'user_stopped' 'rotate_log' 'status.sh'; do
  if grep -Fq "$key" "$WD/loop.sh"; then ok "生产循环包含 $key"; else bad "未抽到 $key"; fi
done
if sh -n "$WD/loop.sh"; then ok '抽取脚本语法通过'; else bad '抽取脚本语法错误'; fi


echo '== 1 本体缺失：只记一次、不启动，300 秒暂停'
run_loop
eq "$(count '本体未安装或不可用' "$WD/run/watchdog.log")" 1 '缺失只记一次'
eq "$(count . "$WD/verbs")" 0 '缺本体从未调用控制器'
eq "$(col 3)" '300 300 300 300 300 300 300 300 300 300 300 300' '缺本体固定暂停'
eq "$(at 12 2)" 3330 '虚拟时钟按首次 30 秒和后续 300 秒推进'


echo '== 2 rc1 明确启动失败：12 轮指数退避到 600 秒'
build 12; put_elf
run_loop
eq "$(col 3)" '30 60 120 240 480 600 600 600 600 600 600 600' '明确失败退避及上限'
eq "$(col 4)" '1 2 3 4 5 6 7 8 9 10 11 12' '明确失败逐轮累加'
eq "$(count '拉起失败' "$WD/run/watchdog.log")" 12 '每次明确失败记录一次'
eq "$(count '^auto-start$' "$WD/verbs")" 12 '仅调用控制器自动入口'
echo "     rc1 下一轮等待：$(col 3)"


echo '== 2b rc5 pending：正常巡检间隔，不增失败计数或退避'
build 12; put_elf
printf 'exit 5\n' > "$WD/start.sh"
run_loop
eq "$(col 3)" '30 30 30 30 30 30 30 30 30 30 30 30' 'pending 保持正常巡检间隔'
eq "$(col 4)" '0 0 0 0 0 0 0 0 0 0 0 0' 'pending 不增加失败计数'
eq "$(count '启动请求已提交，仍在确认（pending）' "$WD/run/watchdog.log")" 12 '每次 pending 点明尚未确认'
eq "$(count '拉起失败\|很快退出' "$WD/run/watchdog.log")" 0 'pending 不写启动失败或快速退出'
eq "$(count '^auto-start$' "$WD/verbs")" 12 'pending 后按原巡检节奏继续自动核验'

echo '== 3 rc0 后进程立即消失：自己的退避不能算稳定运行'
build 12; put_elf
printf 'exit 0\n' > "$WD/start.sh"
run_loop
eq "$(col 3)" "$CRASH_WAITS" '立即崩溃持续退避到 600，不在第 5 轮复位'
eq "$(col 4)" "$CRASH_FAILS" '没有健康样本就不清崩溃计数'
eq "$(count '很快退出' "$WD/run/watchdog.log")" 11 '第一次尝试后每次再启动都记录不稳定退出'
eq "$(count '拉起失败' "$WD/run/watchdog.log")" 0 '不把控制器成功误报为 rc1 失败'
eq "$(at 12 2)" 3990 '虚拟时钟包含实际退避等待，不是所有轮次同一时刻'
echo "     立即崩溃下一轮等待：$(col 3)"


echo '== 4 启动后能看见进程，但在下一次巡检前崩溃'
build 12; put_elf
printf 'clear_process\n' > "$WD/before.sh"
printf 'show_process 900000001 "$((_clock * 100))"\nexit 0\n' > "$WD/start.sh"
run_loop
eq "$(col 3)" "$CRASH_WAITS" '跨巡检崩溃同样不能因等待时间长而复位'
eq "$(col 4)" "$CRASH_FAILS" '短暂出现的进程不算稳定恢复'
eq "$(count '^auto-start$' "$WD/verbs")" 12 '每轮确实发生过一次启动尝试'
echo "     跨巡检崩溃下一轮等待：$(col 3)"


echo '== 5 稳定恢复：同一实例满 90 秒才复位；墙钟跳变无效'
build 12; put_elf
cat > "$WD/start.sh" <<'START'
[ "$_start_n" -gt 4 ] || exit 1
show_process 900000001 "$((_clock * 100))"
exit 0
START
cat > "$WD/before.sh" <<'BEFORE'
case "$_round" in
  6) echo 86400 > "$WD/wall-offset" ;;
  7) echo -86400 > "$WD/wall-offset" ;;
  8) echo 172800 > "$WD/wall-offset" ;;
  9|10|11|12) clear_process ;;
esac
BEFORE
run_loop
eq "$(col 4)" '1 2 3 4 4 4 4 0 0 1 2 3' '成功返回不复位，30/60 秒不复位，90 秒稳定才复位'
eq "$(col 3)" '30 60 120 240 30 30 30 30 30 30 60 120' '稳定恢复后的新一轮崩溃从基础间隔开始'
eq "$(count '^auto-start$' "$WD/verbs")" 9 '稳定存活期间不重复调用启动'
echo "     稳定恢复失败计数：$(col 4)"


echo '== 6 unknown：不重启、不算健康，也不能接续先前健康时长'
build 12; put_elf
printf 'show_process 900000001 "$((_clock * 100))"\nexit 0\n' > "$WD/start.sh"
cat > "$WD/before.sh" <<'BEFORE'
case "$_round" in
  1|2|3|4|5|10|12) clear_process ;;
  6|7|11) printf '2 900000001\n' > "$WD/probe" ;;
  8) printf '0 900000001\n' > "$WD/probe" ;;
esac
BEFORE
run_loop
eq "$(col 4)" '0 1 2 3 4 4 4 4 4 5 5 6' 'unknown 不清退避，之后健康样本重新计时'
eq "$(count '^auto-start$' "$WD/verbs")" 7 'unknown 的部分 PID 输出不能授权启动'
eq "$(count . "$WD/lan-probes")" 9 'unknown 的部分 PID 输出不当成运行态'
eq "$(at 12 3)" 600 '跨 unknown 后再次崩溃仍达上限'


echo '== 7 控制器 rc0，但启动后探测 unknown'
build 12; put_elf
printf 'clear_process\n' > "$WD/before.sh"
cat > "$WD/start.sh" <<'START'
show_process 900000001 "$((_clock * 100))"
printf '2 900000001\n' > "$WD/probe"
exit 0
START
run_loop
eq "$(col 3)" "$CRASH_WAITS" '启动后的 unknown 不算健康成功'
eq "$(count . "$WD/lan-probes")" 0 '启动后的 unknown 不进入运行态分支'


echo '== 8 用户停止与控制器 rc2 取消'
build 12; put_elf
: > "$WD/run/.user_stopped"
run_loop
eq "$(count . "$WD/verbs")" 0 '停止标记阻止全部自动启动'
eq "$(count '拉起失败\|很快退出' "$WD/run/watchdog.log")" 0 '用户停止不报故障'
build 12; put_elf
cat > "$WD/start.sh" <<'START'
case "$_start_n" in 5|6|7|8) exit 2 ;; *) exit 0 ;; esac
START
run_loop
eq "$(col 4)" '0 1 2 3 0 0 0 0 0 1 2 3' 'rc2 清除旧重试状态，取消不计故障'
eq "$(col 3)" '30 30 60 120 30 30 30 30 30 30 60 120' '取消后不沿用之前的退避'
eq "$(count '很快退出' "$WD/run/watchdog.log")" 6 '只给真实不稳定重启记日志'
eq "$(count '重新拉起' "$WD/run/watchdog.log")" 2 'rc2 不记成功日志'
eq "$(count '^auto-start$' "$WD/verbs")" 12 '取消测试仍只走锁内自动入口'


echo '== 8b 已有失败后用户停止、手动恢复再崩溃：不跨停止意图累计故障'
build 12; put_elf
printf 'show_process 900000001 "$((_clock * 100))"\nexit 0\n' > "$WD/start.sh"
cat > "$WD/before.sh" <<'BEFORE'
clear_process
case "$_round" in
  5) : > "$WD/run/.user_stopped" ;;
  7)
    rm "$WD/run/.user_stopped"
    show_process 900000001 "$((_clock * 100))" ;;
esac
BEFORE
cat > "$WD/scripts/status.sh" <<'STATUS'
#!/bin/sh
WD=$(cd "$(dirname "$0")/.." && pwd)
printf '%s %s\n' "$(cat "$WD/clock")" "$*" >> "$WD/status-calls"
STATUS
run_loop
eq "$(col 4)" '0 1 2 3 0 0 0 0 1 2 3 4' '停止意图清旧失败计数，手动恢复后首次自动启动不继承故障'
eq "$(col 3)" '30 30 60 120 30 30 30 30 30 60 120 240' '停止及首次恢复使用基础间隔，之后的新崩溃正常退避'
eq "$(at 5 5) $(at 5 6) $(at 5 7)" '0 - 0' '确定停止时清 recovering、实例身份和健康观察起点'
eq "$(at 6 5) $(at 6 6) $(at 6 7)" '0 - 0' '持续用户停止不重建旧恢复状态'
eq "$(count '^auto-start$' "$WD/verbs")" 9 '用户停止和手动恢复已运行时都不自动启动'
eq "$(count '很快退出' "$WD/run/watchdog.log")" 7 '停止前后故障分开累计，恢复首次自动启动不误报快速退出'
eq "$(count '重新拉起' "$WD/run/watchdog.log")" 2 '停止前后各记录一次新的启动尝试'
eq "$(count '^270 --webonly$' "$WD/status-calls")" 1 '用户停止的第 5 轮仍刷新面板状态'
eq "$(count '^[56]$' "$WD/rotations")" 2 '用户停止的两轮仍执行日志维护'
echo "     stop→恢复下一轮等待：$(col 3)"


echo '== 9 本体消失后恢复：暂停只记一次，恢复清除旧退避'
build 12; put_elf
printf 'exit 0\n' > "$WD/start.sh"
cat > "$WD/before.sh" <<'BEFORE'
case "$_round" in 5) rm "$WD/bin/magpie" ;; 7) put_elf ;; esac
BEFORE
run_loop
eq "$(col 3)" '30 30 60 120 300 300 30 30 60 120 240 480' '缺失暂停和重新安装后的退避正确'
eq "$(col 4)" '0 1 2 3 3 3 0 1 2 3 4 5' '恢复本体不继承旧不稳定启动标记'
eq "$(count '本体未安装或不可用' "$WD/run/watchdog.log")" 1 '缺失只记一次'
eq "$(count '本体已就位' "$WD/run/watchdog.log")" 1 '就位恢复只记一次'
eq "$(count '^auto-start$' "$WD/verbs")" 10 '本体缺失的两轮不触发启动'


echo '== 10 进程替换与 PID 复用：不能拼接多个实例的健康时长'
for replacement in different-pid same-pid; do
  build 12; put_elf
  cat > "$WD/start.sh" <<'START'
[ "$_start_n" -gt 4 ] || exit 1
show_process 900000001 "$((_clock * 100))"
exit 0
START
  printf 'replacement=%s\n' "$replacement" > "$WD/before.sh"
  cat >> "$WD/before.sh" <<'BEFORE'
if [ "$_round" -ge 6 ]; then
  if [ "$replacement" = different-pid ]; then _new_pid=$((900000000 + _round)); else _new_pid=900000001; fi
  show_process "$_new_pid" "$((_clock * 100))"
fi
BEFORE
  run_loop
  eq "$(col 4)" '1 2 3 4 4 4 4 4 4 4 4 4' "$replacement 不能把不同实例误记成稳定存活"
  eq "$(count '^auto-start$' "$WD/verbs")" 5 "$replacement 的当前进程被识别为运行态，不重复启动"
done


echo '== 11 取样中的 PID 复用、不可读或损坏的 /proc 样本'
for fault in reuse-in-probe stat-unreadable stat-malformed uptime-unreadable uptime-malformed identity-unknown; do
  build 12; put_elf
  cat > "$WD/start.sh" <<'START'
[ "$_start_n" -gt 4 ] || exit 1
show_process 900000001 "$((_clock * 100))"
exit 0
START
  printf 'fault=%s\n' "$fault" > "$WD/before.sh"
  cat >> "$WD/before.sh" <<'BEFORE'
case "$_round" in 8) : > "$WD/$fault" ;; 9) rm -f "$WD/$fault" ;; esac
BEFORE
  run_loop
  eq "$(at 8 4)" 4 "$fault 在原健康窗口即将满 90 秒时阻止复位"
  eq "$(at 11 4)" 4 "$fault 后需要重新积累连续健康观察"
  eq "$(at 12 4)" 0 "$fault 消失且同一实例稳定 90 秒后恢复"
done


echo '== 12 巡检时 run / 日志链接不是可写的模块日志布局'
for entry in run watchdog.log magpie.log.1; do
  build 12; put_elf
  mkdir "$WD/other"
  printf 'fixture\n' > "$WD/other/watchdog.log"
  if [ "$entry" = run ]; then
    rmdir "$WD/run"; ln -s other "$WD/run"
  else
    ln -s ../other/watchdog.log "$WD/run/$entry"
  fi
  if sh "$WD/loop.sh" > "$WD/output" 2>&1 || ! grep -q '守护退出' "$WD/output"; then
    bad "$entry 链接未明确中止巡检"
  else ok "$entry 链接中止巡检并报告原因"; fi
  if [ "$(cat "$WD/other/watchdog.log")" = fixture ] && [ ! -e "$WD/verbs" ]; then
    ok "$entry 链接不写目标且不触发自动启动"
  else bad "$entry 链接下仍有副作用"; fi
done

echo '== 13 OOM 修正仅针对仍可核验的同一实例'
for oom_case in verified identity-unknown reuse-in-probe reuse-after-sample replace-proc-dir; do
  build 1; put_elf
  printf 'oom_case=%s\n' "$oom_case" > "$WD/before.sh"
  cat >> "$WD/before.sh" <<'BEFORE'
show_process 900000001 7
printf '400\n' > "$WD/proc/900000001/oom_score_adj"
[ "$oom_case" = verified ] || : > "$WD/$oom_case"
BEFORE
  run_loop
  case "$oom_case" in
    verified) expected=-1000 ;;
    replace-proc-dir) expected=500 ;;
    *) expected=400 ;;
  esac
  eq "$(cat "$WD/proc/900000001/oom_score_adj")" "$expected" "$oom_case：只为同一已核验主进程修正 OOM"
  if [ "$oom_case" = replace-proc-dir ]; then
    eq "$(cat "$WD/previous-proc/oom_score_adj" 2>/dev/null)" 400 '目录已变更时也不写旧目录'
  fi
done

echo
echo "结果： PASS $PASS ， FAIL $FAIL"
[ "$FAIL" = 0 ] || exit 1
