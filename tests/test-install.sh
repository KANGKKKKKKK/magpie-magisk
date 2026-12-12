#!/bin/sh
# install.sh 的沙箱测试：不改真实 magpie，全部在临时目录里跑
#
# 用法:
#   python3 tests/make-fixtures.py /tmp/fx
#   (cd /tmp/fx && python3 -m http.server 8899 &)
#   TEST_SRV=http://127.0.0.1:8899 sh tests/test-install.sh
#
# 注意：变量名一律 ASCII —— busybox ash / mksh 不支持多字节变量名
set -u

HERE=$(cd "$(dirname "$0")" && pwd)
SRC="$HERE/../scripts/install.sh"
SRV=${TEST_SRV:-}
# 临时目录：Android 上没有 /tmp，退到 TMPDIR 或 /data/local/tmp
if [ -d /tmp ] && [ -w /tmp ]; then
  _TMPBASE=/tmp
else
  _TMPBASE=${TMPDIR:-/data/local/tmp}
fi
BASE=${TEST_BASE:-$_TMPBASE/magpie-install-test}
PASS=0; FAIL=0

[ -n "$SRV" ] || { echo "请设置 TEST_SRV，例如 TEST_SRV=http://127.0.0.1:8899"; exit 2; }
# 清单里的下载地址是生成时写死的：换了端口就必须用 --base 重新生成，
# 否则会出现一堆「下载失败」的假失败。
echo "提示：夹具要与地址对应：python3 tests/make-fixtures.py <dir> --base $SRV"

ok()   { PASS=$((PASS+1)); echo "  PASS  $1"; }
bad()  { FAIL=$((FAIL+1)); echo "  FAIL  $1"; }
step() { echo; echo "== $1"; }

# 每个用例一个干净沙箱
fresh() {
  rm -rf "$BASE"; mkdir -p "$BASE/scripts"
  # Only the test copy relaxes its scheme for localhost fixtures.
  sed -e "s#^CONF=.*#CONF=$BASE/cfg#" -e "s/^DL_SCHEME=https$/DL_SCHEME=${SRV%%:*}/" "$SRC" > "$BASE/scripts/install.sh"
  printf 'magpie_path="%s"\n' "$BASE" > "$BASE/cfg"
  chmod 755 "$BASE/scripts/install.sh"
  # install.sh 的 MODDIR 由脚本位置推导（scripts/ 的上一级），
  # 所以脚本必须放在 scripts/ 下，否则找不到 lib.sh。
  # 把真实的 lib.sh 也放进去：check_target 依赖它做路径校验。
  cp "$HERE/../scripts/lib.sh" "$BASE/scripts/lib.sh"
  # 只修改测试副本，且只允许本沙箱；正式 helper 另在 test-lib 中测真实路径表。
  # 不在生产安装器引入 MAGPIE_ALLOW_ANY_PATH 之类旁路。
  printf '\nmagpie_path_installable() { case "$1" in "%s"|"%s"/*) return 0 ;; esac; return 1; }\n' \
    "$BASE" "$BASE" >> "$BASE/scripts/lib.sh"
}
run() { sh "$BASE/scripts/install.sh" "$@" 2>&1; }
wait_file() {
  _wait_i=0
  while [ "$_wait_i" -lt 100 ]; do
    [ -f "$1" ] && return 0
    sleep 0.05; _wait_i=$((_wait_i + 1))
  done
  return 1
}
lock_available() (
  . "$HERE/../scripts/lib.sh"
  magpie_pick_flock || exit 1
  exec 7>>"$BASE/.install.flock"
  magpie_flock -n 7
)


export MAGPIE_MANIFEST_URL="$SRV/manifest.json"
export MAGPIE_CONFIRM_WINDOW=600
# CI 与桌面都是 x86_64，架构闸门会挡掉所有用例；这里只是放行闸门，
# 其余逻辑（含"落盘的不是真能跑的本体就拒绝"）照常验证。
export MAGPIE_ALLOW_ANY_ARCH=1

step "1 未安装时的状态"
fresh
out=$(run status)
case "$out" in state=missing*) ok "识别为 missing" ;; *) bad "状态不对：$out" ;; esac

step "2 plan 能解析清单字段"
out=$(run plan)
echo "$out" | sed 's/^/     /'
case "$out" in *"将安装 magpie 9.9.9"*) ok "版本解析正确" ;; *) bad "版本没解析出来" ;; esac
case "$out" in *"下载大小  未知"*) bad "大小没解析出来" ;; *"下载大小"*) ok "大小解析正确" ;; *) bad "没有大小这一行" ;; esac

step "3 不带 --yes 只打印方案，不下载"
out=$(run install)
case "$out" in *"确认后才会下载"*) ok "进入二次确认" ;; *) bad "没有进入确认流程" ;; esac
[ -f "$BASE/.install.pending" ] && ok "写了待确认标记" || bad "没有待确认标记"
[ -f "$BASE/bin/magpie" ] && bad "不该下载却已落盘" || ok "没有提前落盘"

step "4 窗口内再执行一次才真正安装"
out=$(run install)
echo "$out" | sed 's/^/     /'
case "$out" in *"已安装 magpie 9.9.9"*) ok "安装完成并报出版本" ;; *) bad "安装没完成" ;; esac
[ -x "$BASE/bin/magpie" ] && ok "二进制可执行" || bad "二进制不可执行"
v=$(sh "$BASE/bin/magpie" --version 2>/dev/null)
[ "$v" = "magpie 9.9.9" ] && ok "落盘内容正确" || bad "落盘内容不对：$v"
[ -f "$BASE/install-info.txt" ] && ok "记录了安装信息" || bad "没记录安装信息"
[ -f "$BASE/.install.pending" ] && bad "确认标记应已清除" || ok "确认标记已清除"
lock_available && [ -f "$BASE/.install.flock" ] && ok "锁已释放，持久文件保留" || bad "锁没释放或锁文件丢失"

step "5 已就绪时默认不覆盖"
before=$(sha256sum "$BASE/bin/magpie" | awk '{print $1}')
out=$(run install)
case "$out" in *"不覆盖"*) ok "拒绝覆盖" ;; *) bad "没有拒绝覆盖：$out" ;; esac
after=$(sha256sum "$BASE/bin/magpie" | awk '{print $1}')
[ "$before" = "$after" ] && ok "文件未被改动" || bad "文件被改了"

step "6 status 报 ready"
out=$(run status)
case "$out" in state=ready*"9.9.9"*) ok "ready 且版本正确" ;; *) bad "状态不对：$out" ;; esac

step "6a ready 的状态、版本与结论共享同一份探测结果"
printf '#!%s\n' "$(command -v sh)" > "$BASE/bin/magpie"
cat >> "$BASE/bin/magpie" <<'ONCE'
[ "$1" = --version ] || exit 8
printf 'probe\n' >> "$0.calls"
[ "$(wc -l < "$0.calls")" -eq 1 ] || exit 7
printf 'magpie 9.9.9\n'
ONCE
for _cmd in status check install; do
  rm -f "$BASE/bin/magpie.calls"
  _out=$(run "$_cmd"); _rc=$?
  case "$_cmd:$_out" in
    status:"state=ready version=9.9.9 path=$BASE/bin/magpie"|check:*"已装：  9.9.9"*"已是最新"*|install:*"可用本体（9.9.9），不覆盖"*)
      if [ "$_rc" -eq 0 ] && [ "$(wc -l < "$BASE/bin/magpie.calls")" -eq 1 ]; then
        ok "$_cmd 只运行一次 --version 并显示本次版本"
      else
        bad "$_cmd 重复探测或失败（rc=$_rc）：$_out"
      fi ;;
    *) bad "$_cmd 的就绪状态与版本不一致：$_out" ;;
  esac
done
rm -f "$BASE/bin/magpie.calls"
_out=$(MAGPIE_DL_TIMEOUT=0 run install --yes); _rc=$?
case "$_rc:$_out" in
  1:*MAGPIE_DL_TIMEOUT*整数秒*)
    [ ! -e "$BASE/bin/magpie.calls" ] && ok "显式重装拒绝禁用总时限；不为覆盖提示额外执行旧本体" || bad "显式重装仍多探测一次" ;;
  *) bad "未明确拒绝禁用总时限：$_out" ;;
esac
_out=$(MAGPIE_DL_STALL=2147484 run plan); _rc=$?
case "$_rc:$_out" in 1:*MAGPIE_DL_STALL*整数秒*) ok "停滞秒数超出毫秒可表示范围时提前报错" ;; *) bad "未拒绝溢出停滞时限：$_out" ;; esac

step "7 sha256 不匹配时拒绝部署"
fresh
out=$(MAGPIE_MANIFEST_URL="$SRV/manifest-bad.json" run install --yes)
case "$out" in *"sha256 不匹配"*) ok "检出摘要不符" ;; *) bad "没有检出摘要不符" ;; esac
case "$out" in *"本体未改动"*) ok "明确说明本体未改动" ;; *) bad "没有说明结果" ;; esac
[ -f "$BASE/bin/magpie" ] && bad "不该产生正式文件" || ok "没有留下正式文件"
ls "$BASE/bin/".magpie.new.* >/dev/null 2>&1 && bad "临时文件没清" || ok "临时文件已清"

step "8 大小不符时拒绝部署"
fresh
out=$(MAGPIE_MANIFEST_URL="$SRV/manifest-badsize.json" run install --yes)
case "$out" in *"大小不符"*) ok "检出大小不符" ;; *) bad "没有检出大小不符" ;; esac

step "9 能下载但跑不起来：不留正式文件"
fresh
out=$(MAGPIE_MANIFEST_URL="$SRV/manifest-wrongarch.json" run install --yes)
case "$out" in *"跑不起来"*) ok "启动自检拦住了" ;; *) bad "没有拦住坏二进制" ;; esac
case "$out" in *"首次安装"*) ok "说明是首次安装无备份" ;; *) bad "没说明回退方式" ;; esac
[ -f "$BASE/bin/magpie" ] && bad "坏二进制留在了正式位置" || ok "正式位置没有留下坏二进制"
[ -f "$BASE/bin/magpie.rejected" ] && ok "失败样本另存备查" || bad "没有留下失败样本"

step "10 已有损坏本体：识别 broken 并重装修好"
fresh
mkdir -p "$BASE/bin"
printf 'this is not a binary\n' > "$BASE/bin/magpie"
chmod 755 "$BASE/bin/magpie"
out=$(run status)
case "$out" in state=broken*) ok "识别为 broken" ;; *) bad "状态不对：$out" ;; esac
out=$(run install --yes)
case "$out" in *"已安装 magpie 9.9.9"*) ok "重装成功" ;; *) bad "重装失败" ;; esac
[ -f "$BASE/bin/magpie.bak" ] && bad "不能把损坏旧本体保存成备份" || ok "损坏旧本体未覆盖可用备份"

step "11 rollback 只允许切到验证过的可用备份"
# 手工建立已验证旧版本；当前新版本必须保持可用且回退后状态仍可用。
printf '#!/bin/sh\n[ "$1" = --version ] && { echo "magpie 8.8.8"; exit 0; }\nexit 0\n' > "$BASE/bin/magpie.bak"
chmod 755 "$BASE/bin/magpie.bak"
out=$(run rollback)
case "$out" in *"已回退（版本 8.8.8）"*) ok "回退命令只在自检通过后成功" ;; *) bad "回退失败：$out" ;; esac
out=$(run status)
case "$out" in state=ready*version=8.8.8*) ok "回退后版本和状态读回正确" ;; *) bad "回退没生效：$out" ;; esac

step "11a 输出合法版本但非零退出的坏备份不得覆盖当前可用本体"
cat > "$BASE/bin/magpie.bak" <<'BAD_BACKUP'
#!/bin/sh
printf 'magpie 1.0\n'
exit 7
BAD_BACKUP
out=$(run rollback 2>&1); _rollback_rc=$?
[ "$_rollback_rc" -ne 0 ] && [ "$(sh "$BASE/bin/magpie" --version)" = "magpie 8.8.8" ] && ok "合法版本输出不能掩盖非零退出" || bad "坏备份影响了当前本体：$out"

step "11b 正式路径自检失败必须恢复切换前本体和元数据"
# 暂存路径成功，仅正式路径自检返回非零；全程在测试沙箱，不启动服务。
cat > "$BASE/bin/magpie.bak" <<'STAGED_BACKUP'
#!/bin/sh
[ "$1" = --version ] || exit 1
printf 'magpie 7.7.7\n'
case "$0" in */bin/magpie) exit 7 ;; *) exit 0 ;; esac
STAGED_BACKUP
cp "$BASE/install-info.txt" "$BASE/info.before"
_rollback_inode=$(stat -c '%d:%i' "$BASE/bin/magpie")
out=$(run rollback 2>&1); _rollback_rc=$?
case "$_rollback_rc:$out" in
  0:*) bad "后置自检失败却报成功" ;;
  *已恢复切换前状态*) ok "正式路径失败返回非零并报告恢复" ;;
  *) bad "没有确认恢复：$out" ;;
esac
[ "$(stat -c '%d:%i' "$BASE/bin/magpie")" = "$_rollback_inode" ] && [ "$(sh "$BASE/bin/magpie" --version)" = "magpie 8.8.8" ] && ok "恢复原 inode 和可用版本" || bad "切换前本体未恢复"
cmp -s "$BASE/install-info.txt" "$BASE/info.before" && ok "失败回退不篡改安装信息" || bad "失败回退改动安装信息"
[ -z "$(find "$BASE/bin" -name '.magpie.swap.*' -print)" ] && lock_available && ok "恢复成功后回收暂存并释放锁" || bad "回退恢复后留有暂存或锁"

step "11c 显式重装 B：正式路径失败保留 A/O，成功后才把 A 轮转为备份"
fresh
mkdir -p "$BASE/bin"
_sh=$(command -v sh)
printf '#!%s\necho "magpie 2.0.0"\n' "$_sh" > "$BASE/A"
printf '#!%s\necho "magpie 1.0.0"\n' "$_sh" > "$BASE/O"
cp "$BASE/A" "$BASE/bin/magpie"; cp "$BASE/O" "$BASE/bin/magpie.bak"
chmod 755 "$BASE/bin/magpie" "$BASE/bin/magpie.bak"
printf 'version=2.0.0\n' > "$BASE/info.before"
cp "$BASE/info.before" "$BASE/install-info.txt"
# B 用本套件已有的 9.9.9 回环资产；只在它从正式路径完成 --version 后注入失败。
cat >> "$BASE/scripts/lib.sh" <<'SWAP_PROBES'
timeout() {
  command timeout "$@" || return $?
  if [ "$2" = "$BIN" ] && [ "${FAIL_STEP:-}" = probe ] && ! cmp -s "$BIN" "$magpie_path/A"; then
    return 7
  fi
}
mv() {
  case "${3:-}:${FAIL_STEP:-}" in "$INFO:info"|"$BAK:bak") return 1 ;; esac
  if [ "${3:-}" = "$BAK" ]; then cp "$INFO" "$magpie_path/info-at-backup"; fi
  command mv "$@"
}
SWAP_PROBES
for _fail in probe info bak; do
  case "$_fail" in
    probe) _why=正式路径自检失败 ;; info) _why=安装信息落盘失败 ;; bak) _why=更新可用备份失败 ;;
  esac
  _out=$(FAIL_STEP="$_fail" run install --yes); _rc=$?
  if [ "$_rc" -ne 0 ] && printf '%s\n' "$_out" | grep -Fq "$_why，已恢复切换前状态" &&
     cmp -s "$BASE/A" "$BASE/bin/magpie" && cmp -s "$BASE/O" "$BASE/bin/magpie.bak" &&
     cmp -s "$BASE/info.before" "$BASE/install-info.txt" && [ ! -e "$BASE/info-at-backup" ]; then
    ok "$_why：BIN=A、BAK=O，安装记录未变"
  else
    bad "$_why：未保留原本体、备份和记录，或未走到预期失败点：$_rc $_out"
  fi
done
_a_inode=$(stat -c '%d:%i' "$BASE/bin/magpie")
_out=$(run install --yes); _rc=$?
[ "$_rc" -eq 0 ] && [ "$(run status)" = "state=ready version=9.9.9 path=$BASE/bin/magpie" ] && ok "成功重装后 B 已就绪" || bad "没有成功切换到 B：$_out"
grep -qx 'version=9.9.9' "$BASE/info-at-backup" && ok "轮转 .bak 时 B 的安装信息已经发布" || bad "备份未轮转或早于 B 的安装信息"
cmp -s "$BASE/A" "$BASE/bin/magpie.bak" && [ "$(stat -c '%d:%i' "$BASE/bin/magpie.bak")" != "$_a_inode" ] && ok "新备份是 A 的独立副本，不是旧 inode 的硬链接" || bad "备份不是独立的 A"

step "12 拒绝装到共享存储"
fresh
printf 'magpie_path="/sdcard/magpie-test"\n' > "$BASE/cfg"
out=$(run install --yes)
case "$out" in *"拒绝"*) ok "拒绝了 /sdcard" ;; *) bad "没有拒绝：$out" ;; esac

step "13 清单取不到时错误可理解"
fresh
out=$(MAGPIE_MANIFEST_URL="$SRV/nope.json" run install --yes)
case "$out" in *"取不到更新清单"*) ok "install 提示清晰" ;; *) bad "提示不清：$out" ;; esac
out=$(MAGPIE_MANIFEST_URL="$SRV/nope.json" run plan)
case "$out" in *"取不到更新清单"*) ok "plan 同样清晰" ;; *) bad "plan 提示不清：$out" ;; esac
case "$out" in *"HTTP 响应或重定向失败（curl 退出码 22）"*) ok "保留可诊断的 HTTP 错误分类与退出码" ;; *) bad "HTTP 失败信息丢失：$out" ;; esac

_out=$(MAGPIE_TLS_CA_BUNDLE="$BASE/missing-ca.pem" run plan); _rc=$?
case "$_rc:$_out" in 1:*无法读取*MAGPIE_TLS_CA_BUNDLE*) ok "curl 的 CA 路径不存在时报配置错误" ;; *) bad "CA 配置错误被当成网络失败：$_out" ;; esac

step "14 并发安装被真实内核锁拦住"
fresh
. "$HERE/../scripts/lib.sh"
magpie_pick_flock || exit 1
exec 7>>"$BASE/.install.flock"
magpie_flock -n 7 || exit 1
out=$(run install --yes 7>&-)
case "$out" in *"另一个安装正在进行"*) ok "并发安装立即拒绝，不等待下载" ;; *) bad "没有拦住并发：$out" ;; esac
magpie_flock -u 7; exec 7>&-

step "15 遗留过期目录不参与新锁的所有权判断"
mkdir -p "$BASE/.install.lock"
echo 999999 > "$BASE/.install.lock/pid"
out=$(run install --yes)
[ "$(cat "$BASE/.install.lock/pid")" = 999999 ] && ok "旧目录保持原样，不做 ABA 回收" || bad "旧目录被改动"
case "$out" in *"已安装 magpie 9.9.9"*) ok "遗留目录不阻止新内核锁下的安装" ;; *) bad "安装失败：$out" ;; esac

step "16 没有能限制协议的 curl 时失败，不改用 wget"
fresh
mkdir -p "$BASE/nodl"
for t in sh awk sed grep mkdir rm stat df cut tr head sleep date sha256sum od cmp dirname basename uname cat ls wc mktemp rmdir; do
  p=$(command -v "$t" 2>/dev/null) || continue
  ln -sf "$p" "$BASE/nodl/$t" 2>/dev/null
done
printf '#!/bin/sh\nprintf touched > "%s/unexpected-wget"\n' "$BASE" > "$BASE/nodl/wget"
chmod 755 "$BASE/nodl/wget"
out=$(env PATH="$BASE/nodl" sh "$BASE/scripts/install.sh" plan 2>&1); _rc=$?
case "$_rc:$out" in
  0:*) bad "没有 curl 时仍报成功" ;;
  *校验证书的\ HTTPS\ 下载器*MAGPIE_DL*) [ ! -e "$BASE/unexpected-wget" ] && ok "没有 curl 给出 HTTPS 说明且不降级" || bad "降级到了 wget" ;;
  *) bad "失败信息不可读：$out" ;;
esac

step "16b 没有 curl 但有 app_process：改用 Java TLS 下载器，参数与限制原样传入"
fresh
mkdir -p "$BASE/nodl"
for t in sh awk sed grep mkdir rm stat df cut tr head sleep date sha256sum od cmp dirname basename uname cat ls wc mktemp rmdir kill; do
  p=$(command -v "$t" 2>/dev/null) || continue
  ln -sf "$p" "$BASE/nodl/$t" 2>/dev/null
done
printf '#!/bin/sh\nprintf touched > "%s/unexpected-wget"\n' "$BASE" > "$BASE/nodl/wget"
chmod 755 "$BASE/nodl/wget"
printf 'apk' > "$BASE/magpie-tile.apk"
cat > "$BASE/nodl/app_process" <<APP
#!/bin/sh
printf '%s\n' "\$CLASSPATH" "\$@" > "$BASE/app-args"
exit 1
APP
chmod 755 "$BASE/nodl/app_process"
# Java 使用系统 CA；curl 专用的 CA 路径即使不存在也不应阻止它启动。
out=$(env PATH="$BASE/nodl" MAGPIE_TLS_CA_BUNDLE="$BASE/missing-ca.pem" sh "$BASE/scripts/install.sh" plan 2>&1); _rc=$?
_args=$(tr '\n' ' ' < "$BASE/app-args" 2>/dev/null)
case "$_args" in
  "$BASE/magpie-tile.apk / com.ruin.magpie.tile.Fetch $SRV/"*" 1048576 60 1800 ")
    ok "走 Java 下载器：APK、类名、大小上限与时限都传对了" ;;
  *) bad "Java 下载器参数不对：$_args（输出：$out）" ;;
esac
[ "$_rc" -ne 0 ] && ok "Java 下载失败时如实失败" || bad "下载失败却报成功"
[ ! -e "$BASE/unexpected-wget" ] && ok "Java 路径也不降级到 wget" || bad "降级到了 wget"
rm -f "$BASE/nodl/app_process"

step "17 TERM 退出 143：杀掉 curl 下载进程并释放锁，不继续部署"
fresh
printf '#!%s\necho $$ > "%s/download.pid"\n: > "%s/download-entered"\nexec sleep 120\n' \
  "$(command -v sh)" "$BASE" "$BASE" > "$BASE/slow-download"
chmod 755 "$BASE/slow-download"
MAGPIE_DL="$BASE/slow-download" sh "$BASE/scripts/install.sh" install --yes >"$BASE/signal.log" 2>&1 & INS=$!
wait_file "$BASE/download-entered" || bad "安装器未进入下载"
_download=$(cat "$BASE/download.pid" 2>/dev/null)
if [ -n "$_download" ] && [ ! -e "/proc/$_download/fd/8" ]; then ok "下载进程未继承安装锁 FD"; else bad "下载进程继承了锁 FD"; fi
if lock_available; then bad "下载时未持有安装锁"; else ok "下载中确实持锁"; fi
kill -TERM "$INS" 2>/dev/null
wait "$INS" 2>/dev/null; _rc=$?
[ "$_rc" -eq 143 ] && ok "TERM 返回 143" || bad "TERM 返回 $_rc"
lock_available && ok "信号退出后锁可立即重取" || bad "信号退出后仍持锁"
if [ -n "$_download" ] && ! kill -0 "$_download" 2>/dev/null; then ok "curl 下载进程被终止并回收"; else bad "下载进程仍存活"; fi
[ -f "$BASE/bin/magpie" ] && bad "终止后仍部署本体" || ok "终止后没有部署"
[ -z "$_download" ] || kill -KILL "$_download" 2>/dev/null || :

step "17a 大文件下载中断：进度与计时器不占锁，不等下一次进度才退出"
fresh
mkdir -p "$BASE/timer-bin"
_shell=$(command -v sh); _sleep=$(command -v sleep)
printf '#!%s\n' "$_shell" > "$BASE/timer-bin/sleep"
cat >> "$BASE/timer-bin/sleep" <<'TIMER'
if [ "$1" = 10 ]; then
  printf '%s %s\n' "$PPID" "$$" > "$TEST_TRANSFER/timer.pids"
  : > "$TEST_TRANSFER/timer.ready"
fi
exec "$TEST_SLEEP" "$@"
TIMER
printf '#!%s\n' "$_shell" > "$BASE/partial-fetch"
cat >> "$BASE/partial-fetch" <<'PARTIAL'
# 只解释 curl 的 -o FILE -- URL；模拟正常下载到一半，不访问远端。
while [ "$#" -gt 0 ] && [ "$1" != -o ]; do shift; done
[ "$#" -eq 4 ] || exit 2
case "$4" in
  */manifest.json) cat "$TEST_TRANSFER/large.json" > "$2" ;;
  */large-body)
    printf 'part' > "$2" || exit 1
    printf '%s\n' "$$" > "$TEST_TRANSFER/body.pid"
    : > "$TEST_TRANSFER/body.ready"
    exec "$TEST_SLEEP" 15 ;;
  *) exit 3 ;;
esac
PARTIAL
chmod 755 "$BASE/timer-bin/sleep" "$BASE/partial-fetch"
printf '{"version":"9.9.9","assets":{"magpie-cli-android-arm64":{"size":5000000,"url":"%s/large-body","sha256":"%064d"}}}\n' \
  "$SRV" 0 > "$BASE/large.json"
TEST_TRANSFER="$BASE" TEST_SLEEP="$_sleep" PATH="$BASE/timer-bin:$PATH" MAGPIE_DL="$BASE/partial-fetch" \
  sh "$BASE/scripts/install.sh" install --yes >"$BASE/partial.log" 2>&1 & INS=$!
if wait_file "$BASE/timer.ready" && wait_file "$BASE/body.ready"; then
  read -r _progress _timer < "$BASE/timer.pids"; _body=$(cat "$BASE/body.pid")
  if [ ! -e "/proc/$_progress/fd/8" ] && [ ! -e "/proc/$_timer/fd/8" ] && ! lock_available; then
    ok "只有安装器持锁，进度进程和 sleep 都不持 FD 8"
  else
    bad "进度进程/计时器继承锁，或安装器未持锁"
  fi
else
  _progress=''; _timer=''; _body=''
  bad "进度或正文夹具未就绪：$(cat "$BASE/partial.log")"
fi
_t0=$(date +%s); kill -TERM "$INS" 2>/dev/null; wait "$INS" 2>/dev/null; _rc=$?
_elapsed=$(($(date +%s) - _t0))
if [ "$_rc" -eq 143 ] && [ "$_elapsed" -lt 8 ] && [ -n "$_timer" ] &&
   ! kill -0 "$_timer" 2>/dev/null && ! kill -0 "$_progress" 2>/dev/null && ! kill -0 "$_body" 2>/dev/null; then
  ok "取消立即回收下载、进度进程和 sleep，不等完十秒"
else
  bad "取消缓慢或留下子进程（rc=$_rc，${_elapsed}s）"
fi
if [ -z "$(find "$BASE/bin" -name '.magpie.new.*' -print)" ] && [ ! -e "$BASE/bin/magpie" ] && lock_available; then
  ok "已丢弃本次半截下载，不部署；内核锁可重取"
else
  bad "中断后有临时或正式文件残留，或仍占锁"
fi

rm -rf "$BASE"
echo
echo "== 18 所有真实入口都先校验路径，再写文件或执行本体"
# 用真正的白名单，但目标只放在临时目录，回归时也不会写进真实系统目录。
for _cmd in status check plan install rollback; do
  fresh
  cp "$HERE/../scripts/lib.sh" "$BASE/scripts/lib.sh"
  _outside="$BASE-outside"
  rm -rf "$_outside"
  printf 'magpie_path="%s"\n' "$_outside" > "$BASE/cfg"
  _out=$(run "$_cmd" --yes); _rc=$?
  if [ "$_rc" -ne 0 ] && [ ! -e "$_outside" ] &&
     printf '%s' "$_out" | grep -q '拒绝把本体安装'; then
    ok "$_cmd 在创建目标或联网前拒绝非自有目录"
  else
    bad "$_cmd 未在入口拒绝目标（rc=$_rc）：$_out"
  fi
  rm -rf "$_outside"
done

# status 也不能执行被拒绝路径下的 --version。
fresh
cp "$HERE/../scripts/lib.sh" "$BASE/scripts/lib.sh"
_outside="$BASE-outside"; mkdir -p "$_outside/bin"
printf '#!/bin/sh\nprintf touched > "%s/probed"\necho "magpie 9.9.9"\n' "$_outside" > "$_outside/bin/magpie"
chmod 755 "$_outside/bin/magpie"
printf 'magpie_path="%s"\n' "$_outside" > "$BASE/cfg"
_out=$(run status); _rc=$?
if [ "$_rc" -ne 0 ] && [ ! -e "$_outside/probed" ]; then
  ok "status 不执行被拒绝路径里的本体"
else
  bad "status 执行了被拒绝路径里的本体"
fi
rm -rf "$_outside"

step "19 符号链接与缺少公共校验均失败关闭"
for _link in bin bin/magpie bin/magpie.bak bin/magpie.rejected install-info.txt .install.lock .install.flock .install.pending .manifest.tmp; do
  fresh
  _outside="$BASE-outside"; rm -rf "$_outside"; mkdir -p "$_outside" "$BASE/bin"
  [ "$_link" != bin ] || rmdir "$BASE/bin"
  ln -s "$_outside" "$BASE/$_link"
  _out=$(run install --yes); _rc=$?
  if [ "$_rc" -ne 0 ] && printf '%s' "$_out" | grep -q '是符号链接' &&
     [ -z "$(ls -A "$_outside")" ]; then
    ok "拒绝链接 $_link，外部目录未被写入"
  else
    bad "没有拒绝链接 $_link（rc=$_rc）：$_out"
  fi
  rm -rf "$_outside"
done
fresh
rm "$BASE/scripts/lib.sh"
_out=$(run plan); _rc=$?
if [ "$_rc" -ne 0 ] && printf '%s' "$_out" | grep -q '缺少 scripts/lib.sh'; then
  ok "缺少公共校验时 plan 失败关闭"
else
  bad "缺少公共校验时仍执行：$_out"
fi
rm -rf "$BASE"


step "20 两个 stale/空 owner 安装者不得并行或抢走当前锁"
for _legacy in stale empty; do
  fresh
  mkdir -p "$BASE/.install.lock"
  [ "$_legacy" != stale ] || echo 999999 > "$BASE/.install.lock/pid"
  : > "$BASE/.install.flock"
  _inode=$(stat -c '%d:%i' "$BASE/.install.flock")
  {
    printf '. "%s/scripts/lib.sh"\n' "$BASE"
    # 直接从生产脚本提取当前函数；不存在测试专用的锁实现。
    sed -n '/^acquire_lock() {/,/^}/p; /^release_lock() {/,/^}/p' "$SRC"
    cat <<'WORKER'
magpie_path=$1; LOCK="$1/.install.flock"
die() { echo "$*" >&2; exit 1; }
trap ': > "$magpie_path/attempt.$2"; release_lock' EXIT
trap 'exit 143' TERM
: > "$magpie_path/ready.$2"
while [ ! -f "$magpie_path/go" ]; do sleep 0.01; done
acquire_lock
mkdir "$magpie_path/critical" 2>/dev/null || : > "$magpie_path/overlap"
echo "$2" >> "$magpie_path/entries"
: > "$magpie_path/attempt.$2"
# 胜者持锁到另一个竞争者确实尝试完毕，避免时序碰巧串行的假通过。
_i=0
while [ "$_i" -lt 100 ]; do
  [ -f "$magpie_path/attempt.a" ] && [ -f "$magpie_path/attempt.b" ] && break
  sleep 0.02; _i=$((_i + 1))
done
[ "$_i" -lt 100 ] || exit 2
rmdir "$magpie_path/critical" 2>/dev/null || :
WORKER
  } > "$BASE/lock-worker.sh"
  sh "$BASE/lock-worker.sh" "$BASE" a >"$BASE/a.log" 2>&1 & _a=$!
  sh "$BASE/lock-worker.sh" "$BASE" b >"$BASE/b.log" 2>&1 & _b=$!
  wait_file "$BASE/ready.a" && wait_file "$BASE/ready.b" || bad "安装锁竞争者未就绪"
  : > "$BASE/go"
  wait "$_a"; _ar=$?; wait "$_b"; _br=$?
  case "$_ar:$_br" in 0:1|1:0) ok "$_legacy owner：恰好一个安装者获锁" ;; *) bad "$_legacy owner：返回码 $_ar:$_br" ;; esac
  [ ! -e "$BASE/overlap" ] && [ "$(wc -l < "$BASE/entries")" -eq 1 ] && ok "$_legacy owner：无并行临界区" || bad "$_legacy owner：锁被同时持有"
  [ "$(stat -c '%d:%i' "$BASE/.install.flock")" = "$_inode" ] && lock_available && ok "$_legacy owner：同一持久 inode，结束后可重取" || bad "$_legacy owner：锁文件被换或未释放"
done

step "21 回退通过私有暂存原子替换并读回安装记录"
fresh
mkdir -p "$BASE/bin"
printf '#!/bin/sh\nprintf "magpie 3.1.0\\n"\n' > "$BASE/bin/magpie"
printf '#!/bin/sh\nprintf "magpie 3.0.0\\n"\n' > "$BASE/bin/magpie.bak"
chmod 755 "$BASE/bin/magpie" "$BASE/bin/magpie.bak"
_out=$(run rollback); _rc=$?
[ "$_rc" -eq 0 ] && cmp -s "$BASE/bin/magpie" "$BASE/bin/magpie.bak" && ok "rollback 成功切换成备份的确切字节" || bad "rollback 未恢复备份：$_out"
[ -z "$(find "$BASE/bin" -name '.magpie.swap.*' -print)" ] && ok "rollback 不留临时文件" || bad "rollback 留下临时文件"
_expected_sum=$(sha256sum "$BASE/bin/magpie" | awk '{print $1}')
if grep -qx 'version=3.0.0' "$BASE/install-info.txt" && grep -qx "sha256=$_expected_sum" "$BASE/install-info.txt"; then
  ok "更新安装记录为回退的版本与摘要"
else
  bad "回退记录缺失或仍指向旧本体"
fi

step "22 安装锁 open/flock 半初始化窗口收到 TERM 不会残留锁"
for _phase in before after; do
  fresh
  sed -n '/^magpie_flock() {/,/^}/p' "$HERE/../scripts/lib.sh" | sed '1s/magpie_flock/kernel_flock/' >> "$BASE/scripts/lib.sh"
  cat >> "$BASE/scripts/lib.sh" <<EOF
magpie_flock() {
  if [ "\$1" = -n ] && [ "$_phase" = before ]; then kill -TERM \$\$; fi
  kernel_flock "\$@"; _kernel_rc=\$?
  if [ "\$1" = -n ] && [ "$_phase" = after ]; then kill -TERM \$\$; fi
  return "\$_kernel_rc"
}
EOF
  run install --yes > "$BASE/half.log"; _rc=$?
  [ "$_rc" -eq 143 ] && ok "$_phase flock 窗口 TERM 返回 143" || bad "$_phase TERM 返回 $_rc"
  lock_available && [ ! -e "$BASE/bin/magpie" ] && ok "$_phase 半初始化可重取锁且未部署" || bad "$_phase 半初始化死锁或继续部署"
done

step "23 缺少 flock 时失败关闭"
fresh
printf '\nmagpie_pick_flock() { return 1; }\n' >> "$BASE/scripts/lib.sh"
_out=$(run install --yes); _rc=$?
case "$_rc:$_out" in 1:*缺少可用的*flock*) ok "没有 flock 时不回退不安全目录锁" ;; *) bad "无 flock 未明确失败：$_rc $_out" ;; esac

step "24 二次确认只接受 0 到 CONFIRM_WINDOW 的时间差（含边界）"
# 只在沙箱 lib 中替换 date，固定 epoch 秒数，避免边界用例随墙钟跳秒。
# 仍执行完整安装入口和既有 HTTP 夹具；其他 date 格式照常调用真实命令。
for _confirm_age in 0 300 600 601 -1; do
  fresh
  cat >> "$BASE/scripts/lib.sh" <<'CONFIRM_CLOCK'
date() {
  if [ "$1" = +%s ]; then
    printf '2000000000\n'
  else
    command date "$@"
  fi
}
CONFIRM_CLOCK
  printf '%s\n' "$((2000000000 - _confirm_age))" > "$BASE/.install.pending"
  _out=$(run install); _rc=$?
  case "$_confirm_age" in
    0|300|600)
      case "$_rc:$_out" in
        0:*"已确认，开始安装。"*"已安装 magpie 9.9.9"*) ok "age=$_confirm_age 接受确认并安装成功" ;;
        *) bad "age=$_confirm_age 未接受有效确认：$_rc $_out" ;;
      esac
      [ -x "$BASE/bin/magpie" ] && [ "$(sh "$BASE/bin/magpie" --version 2>/dev/null)" = "magpie 9.9.9" ] && ok "age=$_confirm_age 落盘内容正确" || bad "age=$_confirm_age 没有可用本体"
      [ ! -e "$BASE/.install.pending" ] && ok "age=$_confirm_age 消费确认标记" || bad "age=$_confirm_age 留下确认标记"
      ;;
    *)
      case "$_rc:$_out" in
        0:*"已确认，开始安装。"*) bad "age=$_confirm_age 错误接受确认" ;;
        0:*"确认后才会下载"*) ok "age=$_confirm_age 拒绝旧确认并重新展示方案" ;;
        *) bad "age=$_confirm_age 未重新请求确认：$_rc $_out" ;;
      esac
      [ ! -e "$BASE/bin/magpie" ] && ok "age=$_confirm_age 不部署本体" || bad "age=$_confirm_age 未确认却已部署"
      [ "$(cat "$BASE/.install.pending" 2>/dev/null)" = 2000000000 ] && ok "age=$_confirm_age 刷新确认时间" || bad "age=$_confirm_age 未刷新确认标记"
      ;;
  esac
done

step "25 继承 umask 000 时，新建安装目录和普通文件仍保持私有"
fresh
# 模块夹具与数据根分开：fresh 已创建的 BASE 不能证明安装器的 mkdir 权限。
_perm_root="$BASE/private/new-data"
printf 'magpie_path="%s"\n' "$_perm_root" > "$BASE/cfg"
_out=$(umask 000; run install); _rc=$?
case "$_rc:$_out" in
  0:*"确认后才会下载"*)
    [ ! -e "$_perm_root/bin/magpie" ] && ok "首次确认只展示方案，不提前部署" || bad "未确认就部署本体" ;;
  *) bad "新的数据根未进入确认：$_rc $_out" ;;
esac
for _perm_dir in "$BASE/private" "$_perm_root"; do
  [ "$(stat -c %a "$_perm_dir" 2>/dev/null)" = 700 ] &&
    ok "安装器新建目录 ${_perm_dir##*/} 为 700" || bad "新建目录权限不对：$_perm_dir"
done
[ "$(stat -c %a "$_perm_root/.install.pending" 2>/dev/null)" = 600 ] &&
  ok "确认标记为 600" || bad "确认标记权限不对"
_out=$(umask 000; run install --yes); _rc=$?
case "$_rc:$_out" in
  0:*"已安装 magpie 9.9.9"*) ok "私有数据根内完成首次安装" ;;
  *) bad "私有数据根安装失败：$_rc $_out" ;;
esac
for _perm_file in .install.flock install-info.txt; do
  [ "$(stat -c %a "$_perm_root/$_perm_file" 2>/dev/null)" = 600 ] &&
    ok "$_perm_file 为 600" || bad "普通文件权限不对：$_perm_file"
done
for _perm_exec in bin bin/magpie; do
  [ "$(stat -c %a "$_perm_root/$_perm_exec" 2>/dev/null)" = 755 ] &&
    ok "$_perm_exec 保留显式 755" || bad "可执行路径权限不对：$_perm_exec"
done
[ ! -e "$_perm_root/data" ] && [ ! -e "$_perm_root/web.key" ] &&
  ok "安装器不创建数据目录或面板密钥" || bad "安装器意外创建数据或密钥"
if [ ! -e "$_perm_root/.install.pending" ] &&
   [ -z "$(find "$_perm_root" -name '.magpie.new.*' -o -name '.magpie.swap.*' -o -name '.manifest.*')" ]; then
  ok "首次安装清理确认标记和暂存文件"
else
  bad "首次安装留下标记或暂存文件"
fi

step "25a umask 不宣称修复已有数据根的权限"
fresh
_perm_root="$BASE/existing-data"
mkdir -p "$_perm_root"; chmod 751 "$_perm_root"
printf 'magpie_path="%s"\n' "$_perm_root" > "$BASE/cfg"
_out=$(umask 000; run plan); _rc=$?
[ "$_rc" -eq 0 ] && [ "$(stat -c %a "$_perm_root")" = 751 ] &&
  ok "收紧新建权限不改写已有数据根的 mode" || bad "已有数据根被改权或 plan 失败：$_out"

echo
echo "结果： PASS $PASS ， FAIL $FAIL"
[ "$FAIL" = "0" ] || exit 1
