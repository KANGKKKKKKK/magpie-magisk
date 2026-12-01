#!/system/bin/sh
# 磁贴 App 的安装/卸载辅助，被 customize.sh 与 service.sh 共用。
#
# 为什么不在 customize.sh 里直接装：Magisk 刷机脚本跑在独立的 mount namespace
# 里，那时 pm 与 system_server 的通信不一定通。所以刷机时先试一次，
# 失败就落一个标记，等开机后由 service.sh 再装（那时系统完全起来了）。

TILE_PKG=com.ruin.magpie.tile
TILE_APK_NAME=magpie-tile.apk

# pm list 的包名参数是子串过滤。只认成功查询里完整的 package: 与 versionCode:
# 字段，不把近似包名、数字前缀或命令失败前的部分输出当成「已是最新」。
tile_installed_code() {
  _tile_list=$(pm list packages --show-versioncode "$TILE_PKG" 2>/dev/null) || return 1
  printf '%s\n' "$_tile_list" | awk -v pkg="package:$TILE_PKG" '
    { sub(/\r$/, "") }
    $1 == pkg {
      for (i = 2; i <= NF; i++) if ($i ~ /^versionCode:[0-9]+$/) {
        sub(/^versionCode:/, "", $i); print $i; exit
      }
    }'
}

# Release 的 tile-version 应恰好一行正整数，不能从「1.2」拼出 12。
tile_bundled_code() {
  [ -f "$1/tile-version" ] || return 1
  awk 'NR == 1 { sub(/\r$/, ""); code = $0 }
       END { if (NR != 1 || code !~ /^[1-9][0-9]*$/ || length(code) > 10 || code + 0 > 2147483647) exit 1
             print code }' "$1/tile-version"
}

# AOSP pm 的结果是 stdout 最后一条非空行；诊断里也可能有 Success 字样。
# 必须先等 pm 完成拿到它的退出码，不能只看管道末端 grep 的返回值。
tile_pm_success() {
  _tile_reply=$(pm "$@" 2>/dev/null) || return 1
  printf '%s\n' "$_tile_reply" | awk '{ sub(/\r$/, "") } NF { ok = (NF == 1 && $1 == "Success") } END { exit !ok }'
}

# 安装/更新。$1 = 模块目录。返回 0 表示装好（或本来就够新）。
tile_install() {
  _mod="$1"
  _apk="$_mod/$TILE_APK_NAME"
  [ -f "$_apk" ] || { echo "找不到 $_apk"; return 1; }

  _want=$(tile_bundled_code "$_mod") || _want=
  _have=$(tile_installed_code) || _have=
  if [ -n "$_have" ] && [ -n "$_want" ] && [ "$_have" -ge "$_want" ] 2>/dev/null; then
    echo "已是最新（versionCode $_have）"
    return 0
  fi

  # 查询不通不等于未安装。用户既已选装，仍可尝试 -r，但不要用 -d
  # 放行未知降级；也不代用户授予任何权限。
  if tile_pm_success install -r "$_apk"; then
    echo "已安装 versionCode ${_want:-?}"
    return 0
  fi
  return 1
}

# 卸载
tile_uninstall() {
  tile_pm_success uninstall "$TILE_PKG"
}

# 桌面图标是 User 0 的偏好，不属于可变的网关运行目录。
TILE_LAUNCHER_DIR=/data/adb/magpie
TILE_LAUNCHER_STATE=.tile_launcher_state
TILE_LAUNCHER_LEGACY=run/.tile_launcher_hidden

# 只接受当前用户设置内完整的自定义磁贴名。查询不可用与确认未添加分开。
tile_launcher_added() {
  _tile_qs=$(settings --user 0 get secure sysui_qs_tiles 2>/dev/null) || return 2
  case "$_tile_qs" in
    null) return 1 ;;  # AOSP: no setting saved.
    ''|*[[:space:]]*) return 2 ;;  # Empty/error output isn't proof of absence.
  esac
  case ",$_tile_qs," in
    *",custom($TILE_PKG/.MagpieTileService),"*|*",custom($TILE_PKG/$TILE_PKG.MagpieTileService),"*) return 0 ;;
    *) return 1 ;;
  esac
}

# App 点击和开机对账用同一把锁；目录独立于 magpie_path。不改已有目录权限。
# 在子 shell 调用，fd 随它关闭，不能覆盖调用者的启停锁或补装锁。
tile_launcher_lock() {
  magpie_path_unlinked "$TILE_LAUNCHER_DIR" &&
    cd -P "$TILE_LAUNCHER_DIR" 2>/dev/null && [ "$(pwd -P)" = "$TILE_LAUNCHER_DIR" ] || return 1
  _tile_lk=./.tile-launcher.flock
  if ! magpie_pick_flock || [ -L "$_tile_lk" ] ||
      { [ -e "$_tile_lk" ] && ! magpie_single_regular_file "$_tile_lk"; }; then return 1; fi
  exec 7>>"$_tile_lk"
  # shellcheck disable=SC3013  # Android ash/mksh 和 Linux dash 都支持 inode 比较
  [ ! -L "$_tile_lk" ] && [ "$_tile_lk" -ef /proc/self/fd/7 ] || return 1
  _tile_wait=0
  until magpie_flock -n 7; do
    [ "$_tile_wait" -lt 40 ] || return 1
    sleep 0.1 || return 1
    _tile_wait=$((_tile_wait + 1))
  done
}

tile_launcher_publish() (
  umask 077
  if [ -e "$TILE_LAUNCHER_STATE" ] || [ -L "$TILE_LAUNCHER_STATE" ]; then
    magpie_single_regular_file "$TILE_LAUNCHER_STATE" || exit 1
  fi
  _tile_tmp=$(mktemp ./.tile_launcher_state.XXXXXX) || exit 1
  trap 'rm -f "$_tile_tmp"' EXIT
  trap 'exit 143' TERM
  trap 'exit 130' INT
  printf '%s\n' "$1" > "$_tile_tmp" && mv -f "$_tile_tmp" "$TILE_LAUNCHER_STATE"
)

# 成功持久化后由 App 用 DONT_KILL_APP 切换 alias；不能用 pm 杀掉前台 App。
# 旧隐藏标记不必删除：只要新记录存在，重启也绝不会回退到旧标记。
tile_set_launcher() (
  umask 077
  case "$1" in hidden|visible) ;; *) exit 1 ;; esac
  magpie_path_unlinked "$TILE_LAUNCHER_DIR" && mkdir -p "$TILE_LAUNCHER_DIR" && tile_launcher_lock || exit 1
  if [ "$1" = hidden ]; then
    tile_launcher_added
    case "$?" in 0) ;; 1) echo no_tile; exit 3 ;; *) exit 1 ;; esac
  fi
  tile_launcher_publish "$1" || exit 1
  printf '%s\n' "$1"
)

tile_reconcile_launcher() (
  umask 077
  [ -d "$TILE_LAUNCHER_DIR" ] || exit 0
  [ -e "$TILE_LAUNCHER_DIR/$TILE_LAUNCHER_STATE" ] || [ -L "$TILE_LAUNCHER_DIR/$TILE_LAUNCHER_STATE" ] ||
    [ -e "$TILE_LAUNCHER_DIR/$TILE_LAUNCHER_LEGACY" ] || exit 0
  tile_launcher_lock || exit 1
  if [ -e "$TILE_LAUNCHER_STATE" ] || [ -L "$TILE_LAUNCHER_STATE" ]; then
    magpie_single_regular_file "$TILE_LAUNCHER_STATE" || exit 1
    _tile_mode=$(head -c 16 "$TILE_LAUNCHER_STATE") || exit 1
  else
    [ ! -L run ] && magpie_single_regular_file "$TILE_LAUNCHER_LEGACY" || exit 0
    _tile_mode=hidden
  fi
  case "$_tile_mode" in
    hidden)
      tile_launcher_added
      case "$?" in 0) ;; 1) _tile_mode=visible ;; *) exit 0 ;; esac ;;
    visible) ;;
    *) exit 1 ;;
  esac
  tile_launcher_apply "$_tile_mode"
)

tile_launcher_apply() {
  _comp="$TILE_PKG/.Launcher"
  if [ "$1" = visible ]; then
    pm enable --user 0 "$_comp" >/dev/null 2>&1
    return "$?"
  fi

  # AOSP 只有非空列表才打印 disabledComponents，段尾不保证有空行。
  # 仅认目标 Package / User 0 / disabledComponents 内更深缩进的完整类名；
  # 下一个包、用户或同级小节必须先关闭状态，不能把 enabled 或其它用户算进来。
  # 先保存 pm 的退出码：失败或未知格式时宁可幂等补一次 disable，也不误报已隐藏。
  if _tile_dump=$(pm dump "$TILE_PKG" 2>/dev/null) &&
     printf '%s\n' "$_tile_dump" | awk -v pkg="$TILE_PKG" -v want="${TILE_PKG}.Launcher" '
      {
        indent = match($0, /[^[:space:]]/) - 1
        if ($0 ~ /^[[:space:]]*Package \[/) {
          name = $0
          sub(/^[[:space:]]*Package \[/, "", name)
          sub(/\].*$/, "", name)
          in_pkg = (name == pkg)
          pkg_indent = indent
          in0 = 0; disabled = 0
          next
        }
        if (!in_pkg) next
        if (indent < 0) { disabled = 0; next }
        if (indent <= pkg_indent) { in_pkg = 0; in0 = 0; disabled = 0; next }
        if ($0 ~ /^[[:space:]]*User [0-9]+:/) {
          in0 = ($2 == "0:")
          user_indent = indent
          disabled = 0
          next
        }
        if (!in0) next
        if (indent <= user_indent) { in0 = 0; disabled = 0; next }
        if ($0 ~ /^[[:space:]]*disabledComponents:[[:space:]]*$/) {
          disabled = 1; list_indent = indent; next
        }
        if (disabled && indent <= list_indent) disabled = 0
        if (disabled) {
          line = $0
          gsub(/^[[:space:]]+|[[:space:]]+$/, "", line)
          if (line == want) found = 1
        }
      }
      END { exit(found ? 0 : 1) }
    '; then
    return 0
  fi

  pm disable --user 0 "$_comp" >/dev/null 2>&1
}
