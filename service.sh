#!/system/bin/sh
# Magpie for Android - 开机自启 + 看门狗

MODDIR=$(CDPATH='' cd -P "$(dirname "$0")" && pwd -P) || exit 1
# MAGPIE_WATCHDOG_HANDOFF=directory-v1
# 持有此安装目录的引用；卸载后同路径重装，旧任务不能接管新的模块。
cd -P "$MODDIR" || exit 1
BOOT_DIR_ID=$(stat -c '%d:%i' .) || exit 1
boot_module_active() {
  [ ! -e "$MODDIR/disable" ] && [ ! -e "$MODDIR/.uninstalling" ] &&
    [ "$(stat -c '%d:%i' "$MODDIR" 2>/dev/null)" = "$BOOT_DIR_ID" ]
}
# Magisk 拉起 service.sh 时 umask 可能是 0000：不收紧的话日志、锁、run/ 都会是 666/777。
umask 077
boot_module_active || exit 0

LOG_MAX_BYTES=5242880
# 配置查找顺序与 magpie.service / status.sh / action.sh / doctor.sh 保持一致
CONF="${MAGPIE_CONF:-/data/adb/magpie/scripts/magpie.config}"
[ -f "$CONF" ] || CONF="$MODDIR/scripts/magpie.config"
# 语法错误的配置不 source：BusyBox ash 会因此整个退出（见 lib.sh magpie_conf_syntax_ok）
if [ -f "$CONF" ] && ! sh -n "$CONF" >/dev/null 2>&1; then
  echo "! 配置文件有语法错误，已改用默认值：$CONF" >&2
else
  [ -f "$CONF" ] && . "$CONF" 2>/dev/null
fi
MP=${magpie_path:-/data/adb/magpie}

# 先校验，再创建 run 或打开日志。库不全时不做无人值守的写操作，也不改配置。
_NETLIB="$MODDIR/scripts/lib.sh"
[ -f "$_NETLIB" ] || { echo '! 缺少 scripts/lib.sh，已跳过开机自动操作' >&2; exit 1; }
. "$_NETLIB"
case "$(magpie_norm_path "$MP")" in
  ''|/|/data|/data/adb|/data/adb/modules|/data/adb/modules_update)
    echo "! magpie_path 不是独立的数据目录，已跳过开机自动操作：$MP" >&2; exit 1 ;;
esac

# ksud 可连续换代。目录 inode 自身就是本代的锁，旧代即使在退避也不挡新代。
# 只有巡检任务持有 FD 7，首次启动任务和派生的网关都不能继承它。
if [ "${KSU:-}" = true ]; then
  exec 7<.
  if ! magpie_pick_flock || ! magpie_flock -n 7; then
    echo '! 本代守护已运行或目录锁不可用，请检查状态和日志，异常时修复后重启设备' >&2
    exit 1
  fi
fi
# 旧布局仍按原路径运行。开机等待或两轮巡检之间 run 可能被替换，使用前再查。
magpie_harden_perms "$MP"
magpie_boot_paths_safe "$MP" || { echo "! run 或日志不是无链接的普通路径，请修复路径后重启设备：$MP/run" >&2; exit 1; }

# 首次开机时必须先建 run，否则重定向失败、命令根本不会执行。
mkdir -p "$MP/run" 2>/dev/null
if [ -d "$MP/run" ]; then
  WATCH_LOG="$MP/run/watchdog.log"
else
  WATCH_LOG=/dev/null
fi

# 超过 5MB 归档为 .1，必须在进程打开日志 fd 之前调用。
# 轮转本身在 lib.sh（magpie.service 共用同一份），这里只补一行说明。
rotate_log() {
  _f="$1"
  if command -v magpie_rotate_log >/dev/null 2>&1; then
    _sz=$(stat -c %s "$_f" 2>/dev/null)
    [ -n "$_sz" ] && [ "$_sz" -gt "$LOG_MAX_BYTES" ] 2>/dev/null || return 0
    if ! magpie_rotate_log "$_f" "$LOG_MAX_BYTES"; then
      _rotate_warning="$(date +'%Y-%m-%d %H:%M:%S') 日志轮转失败（${_f##*/}）"
      echo "$_rotate_warning" >> "$WATCH_LOG" 2>/dev/null || echo "$_rotate_warning" >&2
      return 1
    fi
    echo "$(date +'%Y-%m-%d %H:%M:%S') 日志超 5MB, 已归档为 ${_f##*/}.1" >> "$_f" 2>/dev/null
    return 0
  fi
  return 0
}

# 等开机完成。下面两条启动路径（首次拉起 + 看门狗）都要先过这里：
# 以前只有首次拉起那个子 shell 等 sys.boot_completed，看门狗没等，
# 于是它可能在开机过程中就开跑、抢先 start 一次，和首次启动撞在一起
# （后到的那个因为端口被占而失败，白记一条「拉起失败」）。
# 上限可调、且等不到也继续：getprop 不可用、或某些机器 boot_completed 一直为空时，
# 让服务永远起不来比早启动几秒糟得多。测试里把 MAGPIE_BOOT_WAIT_SECS 调小；
# 设 0 表示完全不等。
BOOT_WAIT_MAX=${MAGPIE_BOOT_WAIT_SECS:-600}
wait_boot_completed() {
  _deadline=$(($(date +%s) + BOOT_WAIT_MAX))
  until [ "$(getprop sys.boot_completed 2>/dev/null)" = "1" ]; do
    boot_module_active || return 1
    [ "$(date +%s)" -lt "$_deadline" ] || return 1
    sleep 3
  done
  return 0
}

# 只消费刷机时用户选装留下的标记。不在看门狗里轮询：一个独立任务负责整批
# 尝试（立即、再等 30 秒、再等 120 秒），无须网关本体，不阻塞服务启动或巡检。
install_pending_tile_app() (
  _tile_run="$MP/run"
  _tile_mod=$(CDPATH='' cd -P "$MODDIR" && pwd -P) || exit 0
  # fd 锁与清标记都相对于固定的 run；等待期间目录被换掉也不会操作新目标。
  magpie_path_unlinked "$_tile_run" && cd -P "$_tile_run" 2>/dev/null || exit 0
  _tile_dir_id=$(stat -c '%d:%i' .) || exit 0
  magpie_path_unlinked "$_tile_run" || exit 0
  _pending=./.tile_pending
  _lock=./.tile-install.flock
  _helper="$_tile_mod/scripts/tile-app.sh"
  tile_log() { echo "$(date +'%Y-%m-%d %H:%M:%S') $1"; }
  boot_module_active || exit 0
  if [ ! -f "$_helper" ]; then
    if magpie_single_regular_file "$_pending"; then tile_log '缺少 scripts/tile-app.sh，保留补装标记'; fi
    exit 0
  fi
  . "$_helper"
  if ! magpie_single_regular_file "$_pending"; then
    # 未选装也可能已有 App 且选择过隐藏；只对账桌面图标，绝不安装。
    tile_reconcile_launcher
    exit 0
  fi

  # 整批重试共用一个持久锁 inode；重复启动的 service.sh 不另开一批，不删锁文件。
  if ! magpie_pick_flock || [ -L "$_lock" ] || { [ -e "$_lock" ] && ! magpie_single_regular_file "$_lock"; }; then
    tile_log '磁贴补装锁不可用，保留标记，下次开机再试'; exit 1
  fi
  exec 8<>"$_lock" || exit 1
  magpie_flock -n 8 || exit 0
  # 已用完预算的 boot ID 记在锁内（固定 36 字节 + 换行），不改选装标记。
  # 无法取得 ID 时仍限本任务三次，不会永久抑制下次开机。
  _tile_boot=$(magpie_boot_id) || _tile_boot=''
  if [ -n "$_tile_boot" ] && [ "$(head -c 37 "$_lock")" = "$_tile_boot" ]; then exit 0; fi
  for _delay in 0 30 120; do
    if [ "$_delay" != 0 ]; then sleep "$_delay" 8>&- || exit 1; fi
    # 在锁内、每次实际安装前重查：安装意图可撤销，模块也可能在等待中被禁用或卸载。
    boot_module_active && magpie_path_unlinked "$_tile_run" &&
      [ "$(stat -c '%d:%i' "$_tile_run" 2>/dev/null)" = "$_tile_dir_id" ] &&
      magpie_single_regular_file "$_pending" || exit 0
    if tile_install "$_tile_mod" 8>&-; then
      if rm -f "$_pending"; then tile_log '磁贴 App 已补装'; else tile_log '磁贴 App 已补装，但未能清除补装标记'; fi
      # 覆盖安装可能把隐藏状态复位；延迟成功后也要重新落实一次。
      tile_reconcile_launcher 8>&-
      exit 0
    fi
    if [ "$_delay" = 0 ]; then
      tile_log '磁贴 App 补装失败，将在本次开机再试至多两次'
      tile_reconcile_launcher 8>&-
    fi
  done
  [ -z "$_tile_boot" ] || printf '%s\n' "$_tile_boot" >&8
  tile_log '磁贴 App 本次补装仍未成功，保留标记，下次开机再试'
)

# 把模块自带的那份配置复制到数据目录，供用户改。
#
# README 与 FAQ 都让用户改 /data/adb/magpie/scripts/magpie.config，
# 但以前没有任何地方创建它 —— 照文档做的用户第一步就撞上「文件不存在」。
#
# 只在不存在时复制，已存在绝不动：用户改过的配置不能被模块更新覆盖。
# 同目录写完 0600 临时文件，再以硬链接原子发布；目标已被占用时绝不替换。
seed_user_config() {
  _dst="$MP/scripts/magpie.config"
  [ ! -e "$_dst" ] && [ ! -L "$_dst" ] && magpie_path_unlinked "$MP/scripts" || return 0
  _src="$MODDIR/scripts/magpie.config"
  [ -f "$_src" ] || return 0
  if ! mkdir -p "$MP/scripts" 2>/dev/null; then
    echo "$(date +'%Y-%m-%d %H:%M:%S') 生成用户配置失败（无法创建目录） $_dst" >>"$WATCH_LOG" 2>/dev/null
    return 1
  fi
  _tmp=$(mktemp "$_dst.tmp.XXXXXX" 2>/dev/null) || {
    echo "$(date +'%Y-%m-%d %H:%M:%S') 生成用户配置失败（无法创建临时文件） $_dst" >>"$WATCH_LOG" 2>/dev/null
    return 1
  }
  _seed_rc=0
  if ! cat "$_src" > "$_tmp"; then
    _seed_result="生成用户配置失败（复制默认配置失败） $_dst"
    _seed_rc=1
  # -T 把目标目录也视作已占用的路径；不用 -f，也不退回可覆盖的 mv/ln。
  elif ln -T "$_tmp" "$_dst" 2>/dev/null; then
    _seed_result="已生成用户配置 $_dst"
  elif [ -e "$_dst" ] || [ -L "$_dst" ]; then
    _seed_result="用户配置已存在，跳过 $_dst"
  else
    _seed_result="生成用户配置失败（无法发布默认配置） $_dst"
    _seed_rc=1
  fi
  if ! rm -f "$_tmp" 2>/dev/null; then
    echo "$(date +'%Y-%m-%d %H:%M:%S') $_seed_result；临时文件清理失败 $_tmp" >>"$WATCH_LOG" 2>/dev/null
    return 1
  fi
  echo "$(date +'%Y-%m-%d %H:%M:%S') $_seed_result" >>"$WATCH_LOG" 2>/dev/null
  return "$_seed_rc"
}

# 开机后拉起服务，不阻塞启动流程
# KernelSU 热更新也从这里接管。后台任务不能持有安装器的输出管道。
exec </dev/null >/dev/null 2>&1
(
  wait_boot_completed
  # 等待期间模块可能被禁用（开机那几分钟足够点一下）
  boot_module_active || exit 0
  magpie_boot_paths_safe "$MP" || { echo "! run 或日志已变更，取消开机自动操作：$MP/run" >&2; exit 1; }
  seed_user_config
  install_pending_tile_app >>"$WATCH_LOG" 2>&1 &
  # 仅控制器在锁内确认确需新启动后才可移动 magpie.log。存活实例由巡检原地截断。
  boot_module_active || exit 0
  sh "$MODDIR/scripts/magpie.service" auto-start >>"$WATCH_LOG" 2>&1
  # 手动停止或并发停止会跳过控制器的状态同步。换代后的空目录立即补一次实测快照。
  if boot_module_active && [ ! -s "$MODDIR/webroot/status.json" ]; then
    sh "$MODDIR/scripts/status.sh" --webonly >>"$WATCH_LOG" 2>&1 ||
      echo '! 状态快照写入失败，请检查 webroot 和用户配置' >>"$WATCH_LOG"
  fi
) 7>&- &

# 巡检间隔。改这里就够，下面的退避也从它起算。
# 30 秒是权衡：更短能更快把挂掉的服务拉回来，但每轮都要读 /proc、比对局域网地址；
# 模块自己也常在待机，别为了秒级响应去叫醒 CPU。
WATCH_INTERVAL=${MAGPIE_WATCH_INTERVAL:-30}

# 看门狗：进程被杀或系统回收后重新拉起
(
  wlog() { echo "$(date +'%Y-%m-%d %H:%M:%S') $1" >> "$WATCH_LOG" 2>/dev/null; }

  watchdog_uptime() (
    _wu_now=$(cat /proc/uptime 2>/dev/null) || exit 1
    _wu_now=${_wu_now%% *}; _wu_now=${_wu_now%%.*}
    case "$_wu_now" in ''|*[!0-9]*) exit 1 ;; esac
    printf '%s\n' "$_wu_now"
  )

  watchdog_backoff() {
    _fail=$((_fail + 1))
    _wait=$WATCH_INTERVAL; _i=1
    while [ "$_i" -lt "$_fail" ] && [ "$_wait" -lt 600 ]; do
      _wait=$((_wait * 2)); _i=$((_i + 1))
    done
    [ "$_wait" -le 600 ] || _wait=600
  }

  _last_lan=""
  _wait=$WATCH_INTERVAL   # 下一轮睡多久；失败时退避，确认稳定运行后复位
  _miss_logged=0    # 本体缺失只记一次，不刷日志
  _fail=0           # 连续拉起失败次数
  _recovering=0     # 已成功尝试启动，但还没有观察到持续健康运行
  _healthy_id=""; _healthy_since=0
  _tick=0           # 面板状态刷新计数

  # 与上面的首次拉起用同一段等待：不让看门狗在开机过程中抢先 start
  wait_boot_completed
  boot_module_active || exit 0

  while :; do
    sleep "$_wait"
    #<<< WATCHDOG-BODY（测试运行下方真实逻辑，并用虚拟 sleep 按 _wait 推进时钟。）
    _wait=$WATCH_INTERVAL

    boot_module_active || exit 0
    # 补回消失的目录，但不跟随被替换的目录/日志链接写入、轮转或启动。
    magpie_boot_paths_safe "$MP" || { echo "! run 或日志已变更，守护退出：$MP/run" >&2; exit 1; }
    [ -d "$MP/run" ] || mkdir -p "$MP/run" 2>/dev/null

    # 本体不在或不可执行：跳过这一轮，别每轮都撞墙刷日志
    if ! magpie_bin_usable "$MP/bin/magpie"; then
      _healthy_id=""
      if [ "$_miss_logged" = "0" ]; then
        wlog "本体未安装或不可用（$MP/bin/magpie），暂停重启尝试"
        wlog "  装好用 sh $MODDIR/scripts/install.sh install --yes，或在管理器点 [执行]"
        _miss_logged=1
      fi
      _wait=300
      rotate_log "$WATCH_LOG"
      continue
    fi
    if [ "$_miss_logged" = "1" ]; then
      wlog "本体已就位，恢复巡检"
      _miss_logged=0
      _fail=0; _recovering=0
    fi

    # 这是节流预判，不是启动授权；最终判断始终由控制器持锁重做。
    # 每轮只枚举一次进程：magpie_main_pid 对每个同名进程都要读 /proc，很贵。
    _pid=$(magpie_main_pid 2>/dev/null)
    _probe_rc=$?
    case "$_probe_rc:$_pid" in
      0:*) case "$_pid" in ''|0|0*|*[!0-9]*) _probe_rc=2; _pid="" ;; esac ;;
      1:) ;;
      *) _probe_rc=2; _pid="" ;;
    esac
    # unknown 既不证明停止，也不能接续健康观察窗口。
    [ "$_probe_rc" -eq 0 ] || _healthy_id=""
    if [ "$_probe_rc" -eq 1 ] && magpie_stop_intent_current "$MP/run/.user_stopped"; then
      # 与控制器 rc2 一致：明确的用户停止结束本轮恢复，不把旧故障带到手动恢复后。
      # 不 continue，下面的面板刷新和日志维护仍须执行。
      _fail=0; _recovering=0
      _healthy_id=""; _healthy_since=0
    elif [ "$_probe_rc" -eq 1 ]; then
      boot_module_active || exit 0
      sh "$MODDIR/scripts/magpie.service" auto-start 7>&- >>"$WATCH_LOG" 2>&1
      _watch_start_rc=$?
      if [ "$_watch_start_rc" -eq 0 ]; then
        _pid=$(magpie_main_pid 2>/dev/null) || _pid=""
        # 上一次成功尝试后仍未观察到稳定存活就又需要启动：继续退避。
        # 两次尝试的间隔包含自己的退避，绝不能用它来证明进程曾健康运行。
        if [ "$_recovering" -eq 1 ]; then
          watchdog_backoff
          wlog "magpie 拉起后很快退出（连续 $_fail 次），$_wait 秒后再试；详见 $MP/run/magpie.log"
        else
          wlog "magpie 未运行, 已尝试重新拉起"
        fi
        _recovering=1
      elif [ "$_watch_start_rc" -eq 2 ]; then
        # 用户停止，不是启动故障；不刷失败日志、不增加退避。
        _fail=0; _recovering=0
        _healthy_id=""; _healthy_since=0
      elif [ "$_watch_start_rc" -eq 5 ]; then
        # 只确认本次启动进程仍存活，未确认 serve：不算成功或失败，
        # 不改故障计数/恢复观察状态，按正常巡检间隔继续核验。
        wlog "magpie 启动请求已提交，仍在确认（pending）；$WATCH_INTERVAL 秒后再查"
      else
        watchdog_backoff
        wlog "拉起失败（连续 $_fail 次），$_wait 秒后再试"
      fi
    fi

    # 只有同一 PID + starttime 持续被确认为本模块主进程，且单调时间已达阈值，
    # 才能清退避。新实例、读取失败或 unknown 都重新计时；不累加 sleep 时长。
    _watch_instance=''
    if [ -n "$_pid" ]; then
      _watch_instance=$(magpie_serve_instance "$_pid" "$MP/bin/magpie") || _watch_instance=''
    fi
    if [ -n "$_watch_instance" ] && _healthy_now=$(watchdog_uptime); then
      if [ "$_watch_instance" != "$_healthy_id" ] || [ "$_healthy_now" -lt "$_healthy_since" ]; then
        _healthy_id=$_watch_instance; _healthy_since=$_healthy_now
      elif [ $((_healthy_now - _healthy_since)) -ge $((WATCH_INTERVAL * 3)) ]; then
        _fail=0; _recovering=0; _wait=$WATCH_INTERVAL
      fi
    else
      _healthy_id=""
    fi

    # 服务在跑时盯住局域网地址：WiFi 重连、热点开关、切飞行模式
    # 都会让地址变化，而 run/lan.url 和 module.prop 的描述都是那一刻写死的。
    # 变了就刷新，免得用户照着旧地址连不上。
    # 只和上一轮比：以前拿启动时写的 lan.url 当基准，地址 A→B→A 时第二次变化被漏掉，
    # 描述会一直停在 B。首轮（_last_lan 未初始化）只记录，不重复刷新启动时已写好的描述。
    if [ -n "$_watch_instance" ]; then
      _cur_lan=$(lan_ip) || _cur_lan=""
      boot_module_active || exit 0
      if [ "${_lan_seen:-0}" = 1 ] && [ "$_cur_lan" != "$_last_lan" ]; then
        wlog "局域网地址 ${_last_lan:-无} -> ${_cur_lan:-无}"
        sh "$MODDIR/scripts/status.sh" >/dev/null 2>&1
      fi
      _last_lan=$_cur_lan; _lan_seen=1
      # 某些省电模块会重设防杀值。只给这轮已核验的同一进程实例恢复。
      if _oom=$(magpie_restore_serve_oom "$_pid" "$MP/bin/magpie" "$_watch_instance") && [ -n "$_oom" ]; then
        wlog "oom_score_adj $_oom -> -1000"
      fi
    fi

    # 面板每 5 秒轮询 status.json，得有人定期重写它数字才会动。
    # 每 5 轮（默认约 2.5 分钟）刷一次：再密就是拿 magpie 子进程
    # （--version + gateway-key list 约 0.3 秒）去换用户看不出差别的数字。
    # 用 --webonly：不碰模块描述，也就不去调 ksud / 重写 module.prop。
    _tick=$((_tick + 1))
    if [ "$_tick" -ge 5 ]; then
      boot_module_active || exit 0
      _tick=0
      sh "$MODDIR/scripts/status.sh" --webonly >/dev/null 2>&1
    fi

    boot_module_active || exit 0
    rotate_log "$WATCH_LOG"
    # 服务日志在运行期间也会长：启动前那次轮转管不到长期不重启的情况。
    if command -v magpie_truncate_log >/dev/null 2>&1; then
      magpie_truncate_log "$MP/run/magpie.log" "$LOG_MAX_BYTES"
      _truncate_rc=$?
      case "$_truncate_rc" in
        0) wlog "magpie.log 超过 5MB，已归档为 magpie.log.1" ;;
        1) ;;  # 未到阈值，不是失败
        *) wlog "日志轮转失败（magpie.log）" ;;
      esac
    fi
    #>>> WATCHDOG-BODY
  done
) &
