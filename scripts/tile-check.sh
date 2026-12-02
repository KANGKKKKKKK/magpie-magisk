#!/system/bin/sh
# 磁贴体检：输出 key=value 行，正常取数完成后最后输出 done=1。
# 给磁贴 App（MainActivity → SelfCheck）与 doctor.sh [9/10] 共用。
# 只读；unknown 表示取数失败/不可用，绝不能冒充 0（未安装/未冻结）。
# done 仅表示协议完整，不表示每项检测成功；可选的 Magisk/sqlite 无需安装。

PKG=com.ruin.magpie.tile

# ---- 模块 ----
if [ -d /data/adb/modules/magpie ]; then
  echo "mod=1"
elif [ -r /data/adb/modules ] && [ -x /data/adb/modules ]; then
  echo "mod=0"
else
  echo "mod=unknown"
fi

# ---- 服务 ----
# 失败退出即使留下了类似 stopped 的文本也不能当作有效状态。
_svc_state=unknown
if _svc=$(sh /data/adb/modules/magpie/scripts/magpie.service status 2>/dev/null); then
  case "$_svc" in
    'running (PID '[0-9]*')') _svc_state=running ;;
    stopped) _svc_state=stopped ;;
  esac
fi
echo "svc=$_svc_state"

# ---- 装没装 / UID / 版本 ----
# UID 与布局都限定 User 0；不匹配别的用户或包名相似的 App。
if ! _packages=$(pm list packages -U --show-versioncode --user 0 "$PKG" 2>/dev/null); then
  echo "installed=unknown"
  echo "done=1"
  exit 0
fi
_line=$(printf '%s\n' "$_packages" | while IFS= read -r _entry; do
  if [ "${_entry%% *}" = "package:$PKG" ]; then
    printf '%s\n' "$_entry"
    break
  fi
done)
if [ -z "$_line" ]; then
  # 空结果或仅有其他包名才是确定未安装；pm 的错误文本不是成功结果。
  case "$_packages" in
    ''|package:*) echo "installed=0" ;;
    *) echo "installed=unknown" ;;
  esac
  echo "done=1"
  exit 0
fi
# Android UID 的用户号按 100000 分组。只接收一个明确的 User 0 UID 字段。
_uid=$(
  set -f
  _tile_uid=
  # shellcheck disable=SC2086 # 按空白拆 pm 的字段，不展开通配符。
  for _field in $_line; do
    case "$_field" in
      uid:*)
        [ -z "$_tile_uid" ] || exit 1
        _tile_uid=${_field#uid:}
        case "$_tile_uid" in ''|0*|*[!0-9]*) exit 1 ;; esac
        [ "${#_tile_uid}" -le 5 ] || exit 1 ;;
    esac
  done
  printf '%s\n' "$_tile_uid"
) || _uid=
if [ -z "$_uid" ]; then
  echo "installed=unknown"
  echo "done=1"
  exit 0
fi
_vcode=$(printf '%s' "$_line" | sed -n 's/.*versionCode:\([0-9][0-9]*\).*/\1/p')
echo "installed=1"
echo "uid=$_uid"
echo "vcode=${_vcode:-unknown}"

# ---- root 授权 ----
# 只有 Magisk 支持 --sqlite；KernelSU / APatch 或查询失败时保留 unknown。
_pol=unknown
if command -v magisk >/dev/null 2>&1 &&
   _sql=$(magisk --sqlite "SELECT policy FROM policies WHERE uid=$_uid;" 2>/dev/null); then
  _policy=$(printf '%s\n' "$_sql" | sed -n 's/.*policy=\([0-9][0-9]*\).*/\1/p' | head -1)
  case "$_policy" in 0|1|2) _pol=$_policy ;; esac
fi
echo "magisk=$_pol"

# ---- 在不在控制中心 ----
# 和隐藏图标共用同一判据。只额外报告实际采用的来源和结果，不输出列表内容。
_qs_report=$(
  case "$0" in */*) _tile_helper=${0%/*}/tile-app.sh ;; *) _tile_helper=./tile-app.sh ;; esac
  if [ -r "$_tile_helper" ]; then . "$_tile_helper"; fi
  _tile_layout_source=unknown; _tile_layout_state=unknown; _tile_rc=0
  if command -v tile_launcher_probe >/dev/null 2>&1; then
    tile_launcher_probe || _tile_rc=$?
  elif command -v tile_launcher_added >/dev/null 2>&1; then
    tile_launcher_added || _tile_rc=$?
  else
    _tile_rc=2
  fi
  case "$_tile_rc" in 0) _inqs=1 ;; 1) _inqs=0 ;; *) _inqs=unknown ;; esac
  printf 'inqs=%s\nqs_source=%s\nqs_state=%s\n' "$_inqs" "$_tile_layout_source" "$_tile_layout_state"
) || _qs_report=$(printf 'inqs=unknown\nqs_source=unknown\nqs_state=unknown\n')
printf '%s\n' "$_qs_report"

# ---- 画的是什么 ----
# 取 secondaryLabel 而不是 tile.state：后者会把多个故障压成同一个状态。
# dumpsys 可达数 MiB，绝不能先捕获正文再 printf：Android 的外部 printf
# 会碰到单个 argv 的 128 KiB 上限。只流式保留首个合法目标 label。
# 生产端最后附短小退出哨兵，awk 必须读到 EOF，不能用 head / exit 提前停读
# 或只看管道退出码，否则「先输出标签、后失败」也会被误报为检测成功。
_painted=$(
  {
    if dumpsys activity service com.android.systemui 2>/dev/null; then
      printf '\n__MAGPIE_DUMP_RC__=0\n'
    else
      printf '\n__MAGPIE_DUMP_RC__=1\n'
    fi
  } | awk '
    /^__MAGPIE_DUMP_RC__=[01]$/ {
      complete = ($0 == "__MAGPIE_DUMP_RC__=0")
      next
    }
    {
      complete = 0
      if (found) next
      rest = $0
      # 同一行也可能有多条 tile；只接受本包的精确组件，兼容类名全写。
      while (match(rest, /spec=custom\(com\.ruin\.magpie\.tile\/(\.MagpieTileService|com\.ruin\.magpie\.tile\.MagpieTileService)\),[^]]*\]/)) {
        tile = substr(rest, RSTART, RLENGTH)
        rest = substr(rest, RSTART + RLENGTH)
        if (!match(tile, /,secondaryLabel=[^,]*,/)) continue
        start = RSTART + length(",secondaryLabel=")
        size = RLENGTH - length(",secondaryLabel=") - 1
        # 自查是单行小字段协议；畸形超长/控制字符标签不是「尚未绘制」。
        if (size > 1024) continue
        value = substr(tile, start, size)
        if (value ~ /[[:cntrl:]]/) continue
        # UI gives a second-tap hint, but the diagnostic compares the service state.
        sub(/ · 请再点一次$/, "", value)
        if (value ~ /^正在核对/) value = "处理中"
        label = value
        found = 1
        break
      }
    }
    END {
      if (complete && found) print label
      else print "unknown"
    }
  '
) || _painted=unknown
echo "painted=$_painted"

# ---- 进程与冻结 ----
# cgroup 中可留有死 PID，甚至混入其他 UID 的沙箱进程；逐个核对 /proc。
# 无法枚举 / 读取 / 识别 cgroup v2 时必须 unknown，而不是「0 个未冻结」。
_alive=unknown
_frozen=unknown
_cgdir=/sys/fs/cgroup/uid_"$_uid"
if [ -r /proc ] && [ -x /proc ] && [ -d "$_cgdir" ] &&
   [ -r "$_cgdir" ] && [ -x "$_cgdir" ] && ls "$_cgdir" >/dev/null 2>&1; then
  _alive=0
  _frozen=0
  _proc_unknown=0
  _freeze_unknown=0
  for _cgpid in "$_cgdir"/pid_*; do
    [ -d "$_cgpid" ] || continue
    _pid=${_cgpid##*/pid_}
    case "$_pid" in ''|*[!0-9]*) _proc_unknown=1; continue ;; esac
    [ -d "/proc/$_pid" ] || continue
    if ! _pcg=$(cat "/proc/$_pid/cgroup" 2>/dev/null); then
      _proc_unknown=1
      continue
    fi
    _unified=$(printf '%s\n' "$_pcg" | sed -n 's/^0:://p')
    case "$_unified" in
      */uid_"$_uid"/pid_"$_pid") ;;
      '') _proc_unknown=1; continue ;;
      *) continue ;;
    esac
    _alive=$((_alive + 1))
    # cgroup.freeze 是本级请求值，不是实际状态。父组冻结、或冻结尚未完成时，
    # 只有 cgroup.events 的 frozen 项能回答进程此刻是否已被冻结。
    if _freeze=$(awk '$1 == "frozen" { n++; if (NF == 2 && $2 ~ /^[01]$/) v = $2 }
                      END { if (n != 1 || v == "") exit 1; print v }' \
                      "$_cgpid/cgroup.events" 2>/dev/null); then
      case "$_freeze" in
        1) _frozen=$((_frozen + 1)) ;;
        0) : ;;
        *) _freeze_unknown=1 ;;
      esac
    else
      _freeze_unknown=1
    fi
  done
  if [ "$_proc_unknown" = 1 ]; then
    _alive=unknown
    _frozen=unknown
  elif [ "$_freeze_unknown" = 1 ]; then
    _frozen=unknown
  fi
fi
echo "alive=$_alive"
echo "frozen=$_frozen"

# ---- 疑似谁在冻 ----
# 不写死任何一家，只按场上有什么提供线索。
_who=""
for _d in /data/system/NoActive_*; do
  [ -d "$_d" ] && { _who=NoActive; break; }
done
if [ -z "$_who" ] && [ -f /data/system/czero_freeze_list.txt ]; then
  _who=CZero
fi
if [ -z "$_who" ] && [ "$(settings get global cached_apps_freezer 2>/dev/null)" = "enabled" ]; then
  _who=system
fi
if [ -z "$_who" ] && service check greezer 2>/dev/null | grep -q ': found$'; then
  _who=greezer
fi
echo "freezer=$_who"
echo "done=1"
