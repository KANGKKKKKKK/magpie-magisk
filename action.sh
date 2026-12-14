#!/system/bin/sh
# Magpie for Android —— 模块的 [执行] 按钮
#
# 点一下就是一个音量键菜单，不进终端也能切网关、启停服务：
#   音量下 = 换一项，音量上 = 执行，60 秒不动自动退出。
#   音量键会顺带改媒体音量，退出时自动还原成进来时的值。
#
# 界面分两种，脚本自己判断：
#   · 终端里（Termux / adb shell，stdout 是 tty）：原地重画，整个菜单不动，
#     只有 ▸ 箭头换位置。
#   · Magisk 的 [执行] 窗口里（纯文本框，不认光标控制符）：只画一次菜单，
#     之后每按一次音量键追加一行「→ 4  停止」，执行动作后再整屏画一次。
#   想强制某种方式，可以设 MAGPIE_ACTION_TTY=1 或 MAGPIE_ACTION_NOTTY=1。
#   选 8 退出时，会顺手把 [执行] 那个文本框关掉，回到模块列表。
#
# 也能带参数直接调用（终端 / Tasker / 快捷方式）：
#   action.sh                     同 menu
#   action.sh status              接入信息（本机 + 局域网 + 进程号）
#   action.sh gateway             当前网关，以及配置文件里的两行监听地址
#   action.sh lan                 切到局域网：其他设备（平板）也能连
#   action.sh local               切回仅本机：外部连不上，最安全
#   action.sh start | stop | restart
#   action.sh panel               浏览器打开面板
#   action.sh storage <arg>     存储统计或设置卸载策略
#
# 局域网模式只开放 MAGPIE_ADDR（API）；面板 MAGPIE_WEB_ADDR 始终留在回环地址。
# 服务在跑时要求控制器成功并等待进程恢复；失败不会报告切换成功。

# 模块目录。Magisk 用绝对路径调用；被相对路径调用时也能自己找对位置
case "$0" in
  */*) MODDIR=${0%/*} ;;
  *)   MODDIR=$(cd "$(dirname "$0")" 2>/dev/null && pwd) ;;
esac
[ -n "$MODDIR" ] || MODDIR=/data/adb/modules/magpie
SERVICE="$MODDIR/scripts/magpie.service"

# 与 magpie.service 一致：补上 toybox/busybox 的路径，
# 否则在精简环境里 ip / pidof 可能找不到，局域网地址就探测不出来
export PATH="/data/adb/magisk:/data/adb/ksu/bin:/data/adb/ap/bin:$PATH"

# 局域网地址、进程识别、地址解析，和 magpie.service / status.sh / doctor.sh 共用。
# 必须在读配置算端口之前 source：下面要用 addr_port / addr_host。
# lib.sh 万一缺失，这里补上最小实现，免得后面调用时报 not found。
_NETLIB="$MODDIR/scripts/lib.sh"
if [ -f "$_NETLIB" ]; then
  . "$_NETLIB"
else
  lan_ip() { return 1; }
  # 没有精确身份校验就只能报未知，不用模糊命令行匹配决定启停。
  magpie_main_pid() { return 2; }
  magpie_running() { magpie_main_pid >/dev/null 2>&1; }
  addr_host() { case "$1" in \[*\]:*) _h=${1#\[}; echo "${_h%%\]*}" ;; *:*) echo "${1%:*}" ;; *) echo "$1" ;; esac; }
  addr_port() { case "$1" in \[*\]:*) _p=${1##*\]:} ;; *:*) _p=${1##*:} ;; *) return 1 ;; esac; case "$_p" in ''|*[!0-9]*) return 1 ;; esac; echo "$_p"; }
  is_loopback_host() { _h=$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]'); case "$_h" in 127.*|localhost|::1|\[::1\]|::ffff:127.*) return 0 ;; esac; return 1; }
fi

CONF="${MAGPIE_CONF:-/data/adb/magpie/scripts/magpie.config}"
[ -f "$CONF" ] || CONF="$MODDIR/scripts/magpie.config"
# 语法错误的配置不 source：BusyBox ash 会因此整个退出（见 lib.sh magpie_conf_syntax_ok）
if [ -f "$CONF" ] && ! sh -n "$CONF" >/dev/null 2>&1; then
  echo "! 配置文件有语法错误，已改用默认值：$CONF" >&2
else
  [ -f "$CONF" ] && . "$CONF" 2>/dev/null
fi

# 与 magpie.service 保持一致
magpie_path=${magpie_path:-/data/adb/magpie}
MAGPIE_ADDR=${MAGPIE_ADDR:-127.0.0.1:3425}

# 端口必须是 1..65535 的纯数字。配置写成 127.0.0.1（漏端口）时不能静默退回默认值：
# 那会让「点启动」看起来成功，实际连的是另一个端口，还拼出
# "http://127.0.0.1:127.0.0.1/v1" 这种链接。这里只记下错误，
# 由启动入口拒绝、由状态输出如实说明，不替用户猜。
API_PORT=$(addr_port "$MAGPIE_ADDR" 2>/dev/null)
WEB_ADDR=${MAGPIE_WEB_ADDR:-"${MAGPIE_ADDR%:*}:3430"}
WEB_PORT=$(addr_port "$WEB_ADDR" 2>/dev/null)
ADDR_ERROR=""
if [ -z "$API_PORT" ]; then
  ADDR_ERROR="MAGPIE_ADDR=$MAGPIE_ADDR 的端口不可用（应为 主机:端口，1-65535；IPv6 用 [::1]:3425）"
elif [ -z "$WEB_PORT" ]; then
  ADDR_ERROR="MAGPIE_WEB_ADDR=$WEB_ADDR 的端口不可用（应为 主机:端口，1-65535）"
elif [ "$API_PORT" = "$WEB_PORT" ]; then
  ADDR_ERROR="网关与面板不能使用同一个端口 $API_PORT"
fi

# 只认 serve 主进程；三态必须看退出码，不能把空输出或探测失败当作停服。
probe_action_state() {
  _action_pid=$(magpie_main_pid 2>/dev/null)
  case "$?:$_action_pid" in
    0:*)
      case "$_action_pid" in ''|0|0*|*[!0-9]*) ;; *) ACTION_STATE=running; return 0 ;; esac ;;
    1:) ACTION_STATE=stopped; return 0 ;;
  esac
  ACTION_STATE=unknown
  return 4
}
sync_status() {
  [ -f "$MODDIR/scripts/status.sh" ] && sh "$MODDIR/scripts/status.sh" >/dev/null 2>&1
}

# 本体是否可用。点按是低频操作，跑一次 --version 的开销可以承担。
install_ready() {
  [ -f "$MODDIR/scripts/install.sh" ] || return 0   # 老版本没这个脚本，不拦
  magpie_install_ready "$MODDIR" "$CONF"
}

# 局域网地址实时算，不读 run/lan.url —— 那是启动时的快照，
# WiFi 换过、热点开关过之后就可能指向一个已经不存在的地址。

read_runtime_listeners() {
  _runtime_listeners=''
  if command -v magpie_listener_report >/dev/null 2>&1; then
    _runtime_listeners=$(magpie_listener_report "$API_PORT" "$WEB_PORT")
  fi
  RUNTIME_API=$(printf '%s\n' "$_runtime_listeners" | sed -n 's/^api=//p')
  RUNTIME_WEB=$(printf '%s\n' "$_runtime_listeners" | sed -n 's/^web=//p')
  RUNTIME_API=${RUNTIME_API:-unknown}
  RUNTIME_WEB=${RUNTIME_WEB:-unknown}
}

runtime_scope() {
  case "$1" in
    'local '*) printf '回环 %s\n' "${1#local }" ;;
    nonlocal) echo '包含非回环监听（不等于远端可达）' ;;
    closed) echo '端口未监听' ;;
    *) echo '未知（无法核验监听归属）' ;;
  esac
}

runtime_matches_gateway() {
  case "$1:$RUNTIME_API:$RUNTIME_WEB" in
    local:local\ *:local\ *|lan:nonlocal:local\ *) return 0 ;;
    *) return 1 ;;
  esac
}

# 接入信息。标签占 8 列（中文按两列算），值从第 10 列起；
# 「本机 / 平板」这层二级标签也停在同一列。
print_endpoints() {
  # 端口非法时不要打印任何地址：那些地址都是拼出来的假地址
  if [ -n "$ADDR_ERROR" ]; then
    echo " 配置    $ADDR_ERROR"
    echo " 文件    $CONF"
    echo " 进程    $(magpie_main_pid 2>/dev/null)"
    return 0
  fi
  _api_lan=0; _web_lan=0
  is_loopback_host "$(addr_host "$MAGPIE_ADDR")" || _api_lan=1
  is_loopback_host "$(addr_host "$WEB_ADDR")" || _web_lan=1
  _lan_now=$(lan_ip)

  _api_candidate=$(magpie_config_url "$MAGPIE_ADDR" 2>/dev/null) || _api_candidate=''
  _web_candidate=$(magpie_config_url "$WEB_ADDR" 2>/dev/null) || _web_candidate=''
  echo " 网关配置  $MAGPIE_ADDR"
  [ -z "$_api_candidate" ] || echo "         配置候选 $_api_candidate/v1"
  if [ "$_api_lan" = 1 ]; then
    case "$(addr_host "$MAGPIE_ADDR")" in
      ''|0.0.0.0|"$_lan_now")
        [ -z "$_lan_now" ] || echo "         平板配置候选 http://$_lan_now:$API_PORT/v1" ;;
    esac
  else
    echo "         局域网未开放（配置目标）"
  fi
  echo " 面板配置  $WEB_ADDR"
  [ -z "$_web_candidate" ] || echo "         配置候选 $_web_candidate/"
  if [ "$_web_lan" = 1 ]; then
    case "$(addr_host "$WEB_ADDR")" in
      ''|0.0.0.0|"$_lan_now")
        [ -z "$_lan_now" ] || echo "         局域网配置候选 http://$_lan_now:$WEB_PORT" ;;
    esac
  else
    echo "         局域网未开放（配置目标）"
  fi
  echo " 进程    $(magpie_main_pid 2>/dev/null)"

  read_runtime_listeners
  echo " 运行态    API $(runtime_scope "$RUNTIME_API")；面板 $(runtime_scope "$RUNTIME_WEB")"
  if [ "$_api_lan" = 1 ] || [ "$_web_lan" = 1 ]; then
    echo " 提示    有非回环配置；「仅本机」会把两个监听目标均设为回环"
  else
    echo " 提示    网关和面板都配置为仅本机；是否生效见运行态"
  fi
}

# ---------- 网关监听地址 ----------
# addr_host / is_loopback_host 来自 lib.sh：IPv6 的 [::1]:3425 也能认出是本机
gateway_mode() {
  if ! is_loopback_host "$(addr_host "$MAGPIE_ADDR")" || ! is_loopback_host "$(addr_host "$WEB_ADDR")"; then echo lan; else echo local; fi
}
gateway_host() { case "$1" in lan) echo 0.0.0.0 ;; *) echo 127.0.0.1 ;; esac; }
gateway_other() { case "$(gateway_mode)" in lan) echo local ;; *) echo lan ;; esac; }
gateway_target_matches() {
  case "$1" in
    lan) ! is_loopback_host "$(addr_host "$MAGPIE_ADDR")" && is_loopback_host "$(addr_host "$WEB_ADDR")" ;;
    *)   is_loopback_host "$(addr_host "$MAGPIE_ADDR")" && is_loopback_host "$(addr_host "$WEB_ADDR")" ;;
  esac
}

# 短名，菜单里用
gateway_short() { case "$1" in lan) echo "局域网 API" ;; *) echo "仅本机" ;; esac; }
# 表示配置目标，不冒充内核实际监听状态
gateway_actual() { echo "API $MAGPIE_ADDR；面板 $WEB_ADDR"; }

# 把配置里的两个监听地址改成 $1 开头，其余行原样保留
write_conf_host() {
  _h="$1"
  _f="$CONF"
  [ -f "$_f" ] || { echo "找不到配置文件：$_f"; return 1; }
  _tmp=$(mktemp "$_f.tmp.XXXXXX") || { echo "无法创建私有配置临时文件"; return 1; }
  # sed 在读写中途也可能失败并留下非空输出；非空和 sh -n 都不能代替退出码。
  if ! sed -e "s|^MAGPIE_ADDR=.*|MAGPIE_ADDR=\"$_h:$API_PORT\"|" \
           -e "s|^MAGPIE_WEB_ADDR=.*|MAGPIE_WEB_ADDR=\"127.0.0.1:$WEB_PORT\"|" "$_f" > "$_tmp" ||
     [ ! -s "$_tmp" ]; then
    rm -f "$_tmp"; echo "生成配置失败，原文件未改"; return 1
  fi
  if ! { grep -q '^MAGPIE_ADDR=' "$_tmp" || printf '\nMAGPIE_ADDR="%s:%s"\n' "$_h" "$API_PORT" >> "$_tmp"; } ||
     ! { grep -q '^MAGPIE_WEB_ADDR=' "$_tmp" || printf '\nMAGPIE_WEB_ADDR="127.0.0.1:%s"\n' "$WEB_PORT" >> "$_tmp"; } ||
     ! chmod 600 "$_tmp"; then
    rm -f "$_tmp"; echo "保存配置或权限失败，原文件未改"; return 1
  fi
  sh -n "$_tmp" 2>/dev/null || { rm -f "$_tmp"; echo "写配置失败：生成的配置语法不对，原文件未改"; return 1; }
  mv -f "$_tmp" "$_f" || { rm -f "$_tmp"; echo "写配置失败：无法写入 $_f"; return 1; }
  MAGPIE_ADDR="$_h:$API_PORT"
  WEB_ADDR="127.0.0.1:$WEB_PORT"
  return 0
}

# 其他设备（平板上的 Eta 之类）该填什么
device_hint() {
  _lan=$(lan_ip)
  [ -n "$_lan" ] && [ -n "$API_PORT" ] || return 0
  case "$(addr_host "$MAGPIE_ADDR")" in ''|0.0.0.0|"$_lan") ;; *) return 0 ;; esac
  echo
  echo "其他设备（运行态核验成功后再使用）："
  echo "  接口  http://$_lan:$API_PORT/v1"
  echo "  密钥  面板 › 网关 › 调用密钥，使用任意已启用的完整网关密钥（名称不限）"
}

set_gateway() {
  _to="$1"
  [ "$_to" = lan ] && echo "警告：仅在自己可信的局域网开启；公共或陌生 Wi-Fi 请保持仅本机。"
  # 端口读不出来时不能改配置：会写出 "0.0.0.0:" 这种半截地址
  if [ -n "$ADDR_ERROR" ]; then
    echo "配置有问题，先改好再切网关："
    echo "  $ADDR_ERROR"
    echo "  配置文件 $CONF"
    return 1
  fi
  # PID 探测失败不能由「端口已关闭」或配置匹配推导为已停止。
  if ! probe_action_state; then
    echo "无法确认服务进程状态，未修改监听配置或重启；不能确认目标已生效。"
    return 4
  fi
  read_runtime_listeners
  _gateway_write=0
  if gateway_target_matches "$_to"; then
    echo "监听配置已经匹配「$(gateway_actual)」。"
    if runtime_matches_gateway "$_to"; then
      echo "已核验 API 和面板的当前监听范围符合目标，无需重启。"
      return 0
    fi
    # 无法辨认归属时，不因已匹配的配置而报成功，也不盲目反复重启。
    if [ "$RUNTIME_API" = unknown ] || [ "$RUNTIME_WEB" = unknown ]; then
      echo "配置已匹配，但无法核验运行态；请查看自检，不要当作已生效。"
      return 1
    fi
    echo "运行态尚未生效。"
  else
    _gateway_write=1
  fi

  # 本体损坏时仍可停止旧服务，但无法重启时不能先改配置、让菜单显示新模式。
  # 已确认停止时不需要重启，仍可为下次启动保存配置。
  if [ "$ACTION_STATE" = running ] && ! require_installation; then
    echo "未修改监听配置，也未重启；若需立即关闭旧监听，请先停止旧服务。"
    return 1
  fi
  if [ "$_gateway_write" = 1 ]; then
    write_conf_host "$(gateway_host "$_to")" || return 1
    echo "已写入监听配置目标「$(gateway_actual)」。"
  fi

  if [ "$ACTION_STATE" = stopped ]; then
    if [ "$RUNTIME_API:$RUNTIME_WEB" = closed:closed ]; then
      echo "未检测到服务进程，两个端口均未监听；配置待下次启动生效。"
      sync_status
      return 0
    fi
    echo "未能确认服务进程与端口归属；配置不代表已经生效。"
    return 1
  fi

  echo "正在重启，让新地址生效 ..."
  sh "$SERVICE" restart
  _restart_rc=$?
  if [ "$_restart_rc" -ne 0 ]; then
    echo "控制器重启失败（退出码 $_restart_rc）；配置已保存，但运行态未确认。"
    return "$_restart_rc"
  fi
  _listener_try=0
  while [ "$_listener_try" -lt 10 ]; do
    read_runtime_listeners
    if runtime_matches_gateway "$_to"; then
      echo "已核验 API 和面板的当前监听范围符合目标。"
      print_endpoints
      return 0
    fi
    _listener_try=$((_listener_try + 1))
    sleep 0.3
  done
  echo "配置已保存，但未核验新监听已生效。请查看自检。"
  return 1
}

require_installation() {
  install_ready && return 0
  echo "本体还没装好：先修复或安装本体；停止旧服务不受此检查限制。"
  return 1
}

do_start() {
  require_installation || return 1
  # 端口非法时不启动：让服务用默认端口跑起来，用户只会看到「已启动」然后连不上，
  # 比直接报错更难查。
  if [ -n "$ADDR_ERROR" ]; then
    echo "配置有问题，先改好再启动："
    echo "  $ADDR_ERROR"
    echo "  配置文件 $CONF"
    return 1
  fi
  run_control start
}

do_stop() { run_control stop; }
do_restart() { require_installation && run_control restart; }

run_control() {
  case "$1" in
    start) echo "启动中 ..." ;;
    stop) echo "停止中 ..." ;;
    restart) echo "重启中 ..." ;;
  esac
  sh "$SERVICE" "$1"
  _control_rc=$?
  if [ "$_control_rc" -eq 5 ]; then
    echo "请求已提交，仍在确认启动；尚未确认服务运行（退出码 5）。"
    return 5
  fi
  if [ "$_control_rc" -ne 0 ]; then
    echo "控制器未确认 $1 成功（退出码 $_control_rc）。"
    return "$_control_rc"
  fi
  if [ "$1" = stop ]; then
    echo "服务已停止。"
  else
    echo "控制器返回成功；端口运行态如下。"
    print_endpoints
  fi
  return 0
}

# 把 URL 交给外部浏览器。am 会把自己的 stdin/stdout/stderr 经 binder 交给
# system_server；KernelSU 的 [执行] 里这些是管理器 App 持有的管道，SELinux
# 可能拒绝（Failed transaction），而且 am 失败时退出码仍是 0。所以：stdin 用
# /dev/null，输出用本 shell 自己的命令替换管道，再按输出文本判断成败。
launch_url() {
  _lu_out=$(am start -a android.intent.action.VIEW -c android.intent.category.BROWSABLE \
    -d "$1" --user 0 </dev/null 2>&1) && launch_ok "$_lu_out" && return 0
  _lu_out=$(am start -a android.intent.action.VIEW -c android.intent.category.BROWSABLE \
    -d "$1" </dev/null 2>&1) && launch_ok "$_lu_out" && return 0
  LAUNCH_ERR=$(printf '%s\n' "$_lu_out" | grep -m1 -iE 'error|exception|failure|denied|not found' || printf '%s\n' "$_lu_out" | tail -n 1)
  return 1
}

launch_ok() {
  case "$1" in
    *Error*|*Exception*|*Failure*|*'Failed transaction'*|*'unable to resolve'*|*'not found'*) return 1 ;;
  esac
  return 0
}

open_panel() {
  if ! _url=$(sh "$SERVICE" panel-url 2>/dev/null) || [ -z "$_url" ]; then
    echo "未能核验本机面板的回环监听，未打开浏览器。请查看自检。"
    return 1
  fi
  # 只使用控制器验证过的无密码地址，不从配置或旧缓存猜测。
  LAUNCH_ERR=""
  if launch_url "$_url"; then
    echo "已请求浏览器打开面板：$_url"
    return 0
  fi
  echo "无法打开浏览器${LAUNCH_ERR:+（$LAUNCH_ERR）}"
  echo "已核验的本机地址：$_url"
  return 1
}

# ---------- 音量键 ----------
KEYLOG=""
KEYPID=""
KEYN=0
VOL_SAVED=""

keys_available() { command -v getevent >/dev/null 2>&1; }

start_keys() {
  # 用 magpie 自己的 run 目录：不依赖 TMPDIR（Magisk 与应用里各不相同）
  mkdir -p "$magpie_path/run" 2>/dev/null
  # 上一次被强杀留下的按键日志：对应 PID 已经不在了就清掉
  for _f in "$magpie_path"/run/magpie-keys.*; do
    [ -f "$_f" ] || continue
    _p=${_f##*.}
    case "$_p" in ''|*[!0-9]*) rm -f "$_f" 2>/dev/null; continue ;; esac
    kill -0 "$_p" 2>/dev/null || rm -f "$_f" 2>/dev/null
  done
  KEYLOG="$magpie_path/run/magpie-keys.$$"
  : > "$KEYLOG" 2>/dev/null || return 1
  # >> 以 O_APPEND 打开：read_key 截断日志后写入位置回到开头，不会留空洞。
  getevent -lq >> "$KEYLOG" 2>/dev/null &
  KEYPID=$!
  KEYN=0
  # getevent 立刻退出（没有权限、设备不支持）时不要傻等 60 秒
  sleep 0.3
  if ! kill -0 "$KEYPID" 2>/dev/null; then
    KEYPID=""
    rm -f "$KEYLOG" 2>/dev/null
    KEYLOG=""
    return 1
  fi
  return 0
}

stop_keys() {
  [ -n "$KEYPID" ] && kill "$KEYPID" 2>/dev/null
  KEYPID=""
  [ -n "$KEYLOG" ] && rm -f "$KEYLOG" 2>/dev/null
  KEYLOG=""
}

# read_key <秒>：结果写进 KEYLAST（up | down | timeout）
# 不能 echo + $( ) 取值：命令替换是子 shell，KEYN 的推进不会带回来，
# 结果同一次按键会被反复读到。
# 只认 DOWN 事件，避免同一次按压的 UP 被算成第二次。
# 超时按真实时间算（每秒校一次表）：只数 sleep 次数的话，
# wc/grep 的耗时会让「60 秒」拖到一分半。
read_key() {
  KEYLAST=""
  _end=$(( $(date +%s) + $1 ))
  _tick=0
  while :; do
    _tot=$(wc -l < "$KEYLOG" 2>/dev/null | tr -d ' ')
    [ -n "$_tot" ] || _tot=0
    # getevent 记录所有输入设备，触摸滑动一次就是几 KB；已处理的部分定期清掉，
    # 否则每 0.1 秒一次的 wc 会随菜单停留时间越跑越慢。
    if [ "$_tot" -le "$KEYN" ] && [ "$KEYN" -gt 2000 ]; then
      : > "$KEYLOG" 2>/dev/null && KEYN=0
    fi
    if [ "$_tot" -gt "$KEYN" ]; then
      _new=$(tail -n +"$((KEYN + 1))" "$KEYLOG" 2>/dev/null)
      KEYN="$_tot"
      # 值那一列必须真的是 DOWN：KEY_VOLUMEDOWN 这串本身就含 DOWN，
      # 只按子串匹配会把松开（UP）也当成一次按下。
      _k=""
      if echo "$_new" | grep -qE 'KEY_VOLUMEUP[[:space:]]+DOWN|[[:space:]]0073[[:space:]]+00000001'; then
        _k=up
      elif echo "$_new" | grep -qE 'KEY_VOLUMEDOWN[[:space:]]+DOWN|[[:space:]]0072[[:space:]]+00000001'; then
        _k=down
      fi
      if [ -n "$_k" ]; then
        sleep 0.1
        KEYN=$(wc -l < "$KEYLOG" 2>/dev/null | tr -d ' ')
        KEYLAST="$_k"
        return 0
      fi
    fi
    _tick=$((_tick + 1))
    if [ "$_tick" -ge 10 ]; then
      _tick=0
      [ "$(date +%s)" -lt "$_end" ] || break
    fi
    sleep 0.1
  done
  KEYLAST=timeout
  return 0
}

save_vol() {
  VOL_SAVED=$(cmd media_session volume --stream 3 --get 2>/dev/null | sed -n 's/.*volume is \([0-9]*\).*/\1/p')
}
restore_vol() {
  [ -n "$VOL_SAVED" ] && cmd media_session volume --stream 3 --set "$VOL_SAVED" >/dev/null 2>&1
}

# ---------- 菜单 ----------
ITEMS=8
SEL=2
# 终端（Termux / adb shell）里可以原地重画，Magisk 的文本框里不行：
# 它只逐行追加文本，不认光标控制符，硬写 ANSI 只会看到一串乱码。
UI_TTY=""
if [ -n "${MAGPIE_ACTION_TTY:-}" ]; then
  UI_TTY=1                       # 测试用：强制当作终端
elif [ -z "${MAGPIE_ACTION_NOTTY:-}" ] && [ -t 1 ]; then
  UI_TTY=1
fi
UI_DRAWN=""

# 菜单每一项叫什么，画菜单和「只报选中项」共用一份
item_name() {
  case "$1" in
    1) echo "切到「$(gateway_short "$(gateway_other)")」" ;;
    2) echo "查看接入信息" ;;
    3) echo "重启" ;;
    4) echo "停止" ;;
    5) echo "启动" ;;
    6) echo "打开面板" ;;
    7) echo "存储管理" ;;
    8) echo "退出" ;;
  esac
}

# 一行菜单项：选中的前面带 ▸，其余补同样宽的空格
row() {
  if [ "$1" = "$SEL" ]; then
    printf ' ▸ %s  %s\n' "$1" "$2"
  else
    printf '   %s  %s\n' "$1" "$2"
  fi
}

SEP32='────────────────────────────────'
menu_body() {
  _cur=$(gateway_mode)
  echo
  echo "───────────  Magpie  ───────────"
  probe_action_state || :
  case "$ACTION_STATE" in
    running) echo " 状态  运行中" ;;
    stopped) echo " 状态  已停止" ;;
    *) echo " 状态  未知（无法核验服务进程）" ;;
  esac
  case "$_cur" in
    lan)
      echo " 警告  仅在可信局域网开启；公共/陌生 Wi-Fi 请用仅本机"
      _lan=$(lan_ip)
      echo " 网关配置  $MAGPIE_ADDR · 非回环仅用于可信网络"
      echo " 地址  ${_lan:-无（Wi-Fi 与热点都没开）}"
      is_loopback_host "$(addr_host "$WEB_ADDR")" && echo " 面板配置  仅本机" || echo " 面板配置  局域网开放"
      ;;
    *)
      echo " 网关配置  API 与面板均为仅本机"
      ;;
  esac
  echo "$SEP32"
  _n=1
  while [ "$_n" -le "$ITEMS" ]; do
    row "$_n" "$(item_name "$_n")"
    _n=$((_n + 1))
  done
  echo "$SEP32"
  echo " 音量下 换一项 · 音量上 执行"
  echo " 60 秒没按键就自动退出"
}

draw_menu() {
  # 终端里先把光标送回左上角再重画，视觉上就是「同一个菜单，只有箭头动」
  if [ -n "$UI_TTY" ] && [ -n "$UI_DRAWN" ]; then
    printf '\033[H\033[2J'
  fi
  menu_body
  UI_DRAWN=1
}

# 非终端只能追加：每次换项只报一行，不整屏重画
show_sel() {
  printf ' → %s  %s\n' "$SEL" "$(item_name "$SEL")"
}

# ---------- 存储管理 ----------
# storage CLI deliberately delegates all path accounting and deletion to lib.sh.
storage_arg_ok() {
  case "$1" in
    report|keep|config|purge|clean-bun|clean-backup|clean-rejected|clean-usage) return 0 ;;
    *) return 1 ;;
  esac
}
storage_cli() {
  storage_arg_ok "$2" || {
    echo "storage 参数无效：仅允许 report keep config purge clean-bun clean-backup clean-rejected clean-usage" >&2
    return 2
  }
  command -v magpie_storage >/dev/null 2>&1 || {
    echo "存储管理不可用：lib.sh 未提供 magpie_storage" >&2
    return 127
  }
  magpie_storage "$2"
}

storage_name() {
  case "$1" in
    1) echo "查看存储统计" ;;
    2) echo "全保留（默认）" ;;
    3) echo "保留配置、插件和记录" ;;
    4) echo "删除已知 Magpie 数据" ;;
    5) echo "返回" ;;
  esac
}
storage_row() {
  [ "$1" = "$STORAGE_SEL" ] && printf ' ▸ %s  %s\n' "$1" "$2" || printf '   %s  %s\n' "$1" "$2"
}
storage_draw() {
  echo
  echo "───────────  存储管理  ───────────"
  echo " 默认路径 · 本体含手动安装和备份，指定目录整体删除"
  echo "────────────────────────────────"
  _sn=1
  while [ "$_sn" -le 5 ]; do storage_row "$_sn" "$(storage_name "$_sn")"; _sn=$((_sn + 1)); done
  echo "────────────────────────────────"
  echo " 音量下 换一项 · 音量上 执行 · 60 秒没按键返回"
}
storage_report() {
  _summary=$(storage_cli storage report) || { echo '无法读取存储信息'; return 1; }
  printf '%s\n' "$_summary" | awk -F '[,:}]' '{
    label=($2=="\"purge\"" ? "删除已知数据" : $2=="\"config\"" ? "保留配置" : "全部保留")
    printf " 总占用 %.1f MiB · 卸载时%s\n 本体目录 %.1f MiB · 缓存 %.1f MiB · 配置与插件 %.1f MiB\n", $4/1024,label,$6/1024,$8/1024,$10/1024
  }'
}
storage_confirm() {
  _strategy="$1"; _label="$2"
  echo "将设置卸载策略为：$_label"
  echo "更换本体后请重新选择，删除前请先备份。"
  echo "再次按音量上确认；按音量下取消（10 秒超时取消）"
  read_key 10
  case "$KEYLAST" in
    up)
      if [ -z "$UI_TTY" ]; then
        _fg=$(fg_pkg)
        if [ -n "$_fg" ] && ! is_mgr_pkg "$_fg"; then echo '管理器已离开前台，已取消'; return 1; fi
      fi
      if storage_cli storage "$_strategy"; then echo "已保存 · $_label"; else echo '未能保存策略'; fi ;;
    *) echo "已取消。"; return 1 ;;
  esac
}
storage_menu() {
  STORAGE_SEL=1
  while :; do
    storage_draw
    read_key 60
    case "$KEYLAST" in
      down) STORAGE_SEL=$((STORAGE_SEL + 1)); [ "$STORAGE_SEL" -gt 5 ] && STORAGE_SEL=1 ;;
      up)
        case "$STORAGE_SEL" in
          1) storage_report ;;
          2) storage_confirm keep '全保留（默认）' ;;
          3) storage_confirm config '删除标准本体和缓存，保留配置、插件和记录' ;;
          4) storage_confirm purge '删除标准本体、缓存、配置、密钥、插件、记录及日志' ;;
          5) return 0 ;;
        esac
        ;;
      timeout) echo "60 秒没按键，返回。"; return 0 ;;
    esac
  done
}

run_item() {
  case "$1" in
    1) set_gateway "$(gateway_other)" ;;
    2) echo; print_endpoints; [ "$(gateway_mode)" = lan ] && device_hint ;;
    3) do_restart ;;
    4) do_stop ;;
    5) do_start ;;
    6) open_panel ;;
    7) storage_menu ;;
    8) CLOSE_AFTER=1; return 1 ;;
  esac
  return 0
}

# ---------- 收尾：从 Magisk 的 [执行] 窗口回到模块列表 ----------
# Magisk 跑完 action.sh 不会自己关掉那个文本框，页面就停在那儿。
# 主动按一次返回键把浮层关掉，就回到模块列表了。
# 只在「确实是在模块管理器里跑」时才按：终端、adb、别的 App 里跑绝不动手。
MGR_PKGS="com.topjohnwu.magisk me.weishu.kernelsu me.bmax.apatch com.dergoogler.mmrl com.fox2code.mmm com.rifsxd.ksunext com.sukisu.ultra com.sukisu.nova com.sukisu.nova.pr"

is_mgr_pkg() {
  for _m in $MGR_PKGS; do
    [ "$1" = "$_m" ] && return 0
  done
  return 1
}

# 前台是哪个包
fg_pkg() {
  dumpsys window 2>/dev/null | sed -n 's/.*mCurrentFocus=Window{[^ ]* [^ ]* \([^ /}]*\)\/.*/\1/p' | head -1
}

# 自己是不是被模块管理器拉起来的：沿父进程往上找 5 层。
# 只看每个进程的第一个参数（进程名 / 可执行文件路径），
# 不看整条命令行——命令行里的文字（比如 pkill com.topjohnwu.magisk）会误判。
inside_manager() {
  _p=$$
  _i=0
  while [ "$_i" -lt 5 ]; do
    _nm=$(tr '\0' '\n' < "/proc/$_p/cmdline" 2>/dev/null | head -1)
    case "$_nm" in
      */*) _nm=${_nm##*/} ;;
    esac
    is_mgr_pkg "$_nm" && return 0
    _p=$(awk '{print $4}' "/proc/$_p/stat" 2>/dev/null)
    case "$_p" in ''|*[!0-9]*) return 1 ;; esac
    [ "$_p" -le 1 ] && return 1
    _i=$((_i + 1))
  done
  return 1
}

close_console() {
  [ -n "$UI_TTY" ] && return 0        # 终端里不按，免得关掉别人的界面
  if ! inside_manager && ! is_mgr_pkg "$(fg_pkg)"; then
    return 0                          # 不在管理器里跑，也不在它前台上：不动
  fi
  command -v input >/dev/null 2>&1 || return 0
  input keyevent 4 >/dev/null 2>&1    # KEYCODE_BACK：关掉浮层，露出模块列表
  sleep 0.4
  return 0
}

# 读不到音量键时的退路：沿用老版的一键启停，别让人卡在这里
legacy_toggle() {
  if ! probe_action_state; then
    echo "无法确认服务状态，未执行一键启停。可显式调用 stop，由控制器核验后停止。"
    return 4
  fi
  if [ "$ACTION_STATE" = running ]; then
    print_endpoints
    echo
    do_stop || return $?
    echo
    echo "下次点 [执行] 会重新启动。"
  else
    do_start || return $?
    echo
    open_panel
  fi
}

menu() {
  # 磁盘本体损坏/丢失不代表旧 serve 已退出，仍要保留停止入口。
  if ! install_ready; then
    if ! probe_action_state; then
      echo "本体未就绪且服务状态未知，未执行安装或一键启停。"
      echo "可显式调用 stop，由控制器核验旧进程的身份与路径。"
      return 4
    fi
    if [ "$ACTION_STATE" = running ]; then
      echo "本体未就绪，但已核验旧服务仍在运行；仍可停止，启动/重启需先修复本体。"
    else
      _st=$(sh "$MODDIR/scripts/install.sh" status 2>/dev/null | sed -n 's/^state=\([a-z]*\).*/\1/p')
      case "$_st" in
        broken) echo "Magpie 本体在，但跑不起来。" ;;
        *)      echo "还没装 Magpie 本体。" ;;
      esac
      echo
      # 无 --yes：第一次点按只打印方案，窗口内再点一次才真正下载
      sh "$MODDIR/scripts/install.sh" install
      _rc=$?
      echo
      sync_status
      exit "$_rc"
    fi
  fi

  save_vol
  if ! keys_available || ! start_keys; then
    echo "读不到音量键（getevent 用不了），这次按老办法一键启停。"
    echo "想用菜单，也可以在终端里跑：sh <本文件> status | lan | local"
    restore_vol
    legacy_toggle
    exit $?
  fi
  # 信号处理必须退出：只清理不退出时脚本会接着空转到 60 秒超时。
  trap 'stop_keys; restore_vol' EXIT
  trap 'stop_keys; restore_vol; exit 130' INT
  trap 'stop_keys; restore_vol; exit 143' TERM HUP

  while :; do
    # 终端里每次原地重画（箭头移动）；Magisk 文本框里只在开头和动作之后整屏画
    if [ -n "$UI_TTY" ] || [ -z "$UI_DRAWN" ]; then
      draw_menu
    fi
    read_key 60
    case "$KEYLAST" in
      down)
        SEL=$((SEL + 1))
        [ "$SEL" -gt "$ITEMS" ] && SEL=1
        [ -z "$UI_TTY" ] && show_sel
        ;;
      up)
        # 用户按返回离开了管理器、去别的 App 调音量时，不能把那一下当成「执行」。
        # 终端模式和读不出前台包名（Magisk 被随机包名隐藏等）时不拦。
        if [ -z "$UI_TTY" ]; then
          _fg=$(fg_pkg)
          if [ -n "$_fg" ] && ! is_mgr_pkg "$_fg"; then
            echo; echo "管理器已不在前台，菜单已退出（没有执行任何动作）。"
            break
          fi
        fi
        UI_DRAWN=""        # 动作的输出要看得见，之后整屏重画一次
        if ! run_item "$SEL"; then break; fi
        ;;
      timeout)
        echo
        echo "60 秒没按键，退出。"
        break
        ;;
    esac
  done

  stop_keys
  restore_vol
  trap - EXIT INT TERM HUP
  [ -n "$CLOSE_AFTER" ] && close_console
  exit 0
}

# 自测用：MAGPIE_ACTION_LIB=1 时只加载函数，不执行主流程
if [ "${MAGPIE_ACTION_LIB:-}" = "1" ]; then
  # 被 source 时 return 生效、脚本到此为止；被直接执行时 return 会失败，
  # 由 || exit 0 兜住。两种调用方式都要能正常结束，所以两句都得写。
  # shellcheck disable=SC2317
  return 0 2>/dev/null || exit 0
fi

case "$1" in
  ""|menu)
    menu
    ;;
  status)
    print_endpoints
    [ "$(gateway_mode)" = lan ] && device_hint
    exit 0
    ;;
  gateway)
    echo "当前网关  $(gateway_actual)"
    echo "配置文件  $CONF"
    grep -nE '^MAGPIE_ADDR=|^MAGPIE_WEB_ADDR=' "$CONF" 2>/dev/null | sed 's/^/  /'
    exit 0
    ;;
  lan|local)
    set_gateway "$1"
    exit $?
    ;;
  start|stop|restart)
    "do_$1"
    exit $?
    ;;
  panel)
    open_panel
    exit $?
    ;;
  storage)
    [ "$#" -eq 2 ] || exit 2
    storage_cli "$1" "$2"
    exit $?
    ;;
  *)
    echo "点模块的 [执行] 就是音量键菜单；也可以带参数调用："
    echo "  status      接入信息"
    echo "  gateway     当前网关与配置里的两行"
    echo "  lan         切到局域网（其他设备可连接）"
    echo "  local       切回仅本机"
    echo "  start       启动"
    echo "  stop        停止"
    echo "  restart     重启"
    echo "  panel       打开面板"
    echo "用法：sh <本文件> <命令>"
    exit 1
    ;;
esac
