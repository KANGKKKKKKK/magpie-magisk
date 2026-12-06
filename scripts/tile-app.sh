#!/system/bin/sh
# 磁贴 App 的安装/卸载辅助，被 customize.sh 与 service.sh 共用。
#
# 为什么不在 customize.sh 里直接装：Magisk 刷机脚本跑在独立的 mount namespace
# 里，那时 pm 与 system_server 的通信不一定通。所以刷机时先试一次，
# 失败就落一个标记，等开机后由 service.sh 再装（那时系统完全起来了）。

TILE_PKG=com.ruin.magpie.tile
TILE_APK_NAME=magpie-tile.apk

# 判断装好只查 User 0，安装和读回也必须使用同一用户，不能从全局存在推断。
# 包名参数是子串过滤，只认成功查询里的完整包名与 versionCode 字段。
tile_installed_code() {
  _tile_list=$(pm list packages --show-versioncode --user 0 "$TILE_PKG" 2>/dev/null) || return 1
  printf '%s\n' "$_tile_list" | awk -v pkg="package:$TILE_PKG" '
    { sub(/\r$/, "") }
    $1 == pkg {
      for (i = 2; i <= NF; i++) if ($i ~ /^versionCode:[0-9]+$/) {
        sub(/^versionCode:/, "", $i); print $i; exit
      }
    }'
}

# 独立的防降级预查：不带 --user 才使用 AOSP 的 USER_ALL，遍历各用户；
# --user 0 -u 是否跨用户还依赖 profile 等条件，不能当作全局查询。
# 只采信本次成功查询可见的最高有效版本，查询失败/不支持或无有效行均未知；
# 此结果绝不能证明 User 0 装好，也不保证提前发现所有全局状态或并发变化。
tile_global_code() {
  _tile_list=$(pm list packages --show-versioncode -u "$TILE_PKG" 2>/dev/null) || return 1
  printf '%s\n' "$_tile_list" | LC_ALL=C awk -v pkg="package:$TILE_PKG" '
    { sub(/\r$/, "") }
    $1 == pkg {
      for (i = 2; i <= NF; i++) if ($i ~ /^versionCode:[0-9]+$/) {
        code = $i; sub(/^versionCode:/, "", code); sub(/^0+/, "", code)
        if (code == "") code = "0"
        # pm reports a signed longVersionCode. Compare decimal strings exactly,
        # avoiding awk floating-point rounding of large versionCodeMajor values.
        if (length(code) > 19 || (length(code) == 19 && "x" code > "x9223372036854775807")) continue
        if (!seen || length(code) > length(max) ||
            (length(code) == length(max) && "x" code > "x" max)) max = code
        seen = 1
      }
    }
    END { if (seen) print max }'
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

# 安装/更新。$1 = 模块目录。仅由明确选装/补装路径调用；返回 0 必须确认
# User 0 有不低于捆绑版本的安装，而不是其它用户有这个包或 pm 只打印 Success。
tile_install() {
  _mod="$1"
  _apk="$_mod/$TILE_APK_NAME"
  [ -f "$_apk" ] || { echo "找不到 $_apk"; return 1; }

  _want=$(tile_bundled_code "$_mod") || { echo 'tile-version 无效，无法验证 User 0 安装结果'; return 1; }
  _have=$(tile_installed_code) || _have=
  if [ -n "$_have" ] && [ "$_have" -ge "$_want" ] 2>/dev/null; then
    echo "已是最新（versionCode $_have）"
    return 0
  fi

  # User 0 可能单独卸载了共享包。独立预查若发现更高版本，就不尝试旧 APK；
  # 不凭同名就 install-existing 一个未验证来源的包，也不把全局存在当安装成功。
  # 返回未完成，由调用者保留 pending；同版则仍走捆绑 APK 的签名校验安装。
  _known=$(tile_global_code) || _known=
  if [ -n "$_known" ] && [ "$_known" -gt "$_want" ] 2>/dev/null; then
    echo "全局查询发现 versionCode $_known 高于捆绑版本 $_want，未为 User 0 补装（不降级）"
    return 1
  fi

  # 查询失败是未知，不当成「不存在」。兼容刷机期 pm 查询暂不可用的情况：
  # 每次调用只尝试一次 -r --user 0，不带 -d/-g，不授予权限；pm 自身仍禁止降级。
  # 即使命令退出 0 且末行 Success，也必须重新查询 User 0 才能宣告成功。
  if tile_pm_success install -r --user 0 "$_apk"; then
    _have=$(tile_installed_code) || _have=
    if [ -n "$_have" ] && [ "$_have" -ge "$_want" ] 2>/dev/null; then
      echo "已安装 versionCode $_have"
      return 0
    fi
    echo '安装结果未确认（User 0 未读到达标版本）'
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

# 读 User 0 的已保存布局，只输出固定结论，不输出原始列表或命令诊断。
# AOSP 会对每项去首尾空白；default 或缺值可能从系统资源加载默认布局。
tile_launcher_key_state() (
  # 在内存里分开两路：标准错误不能冒充列表；有诊断的部分输出也不能采信。
  _tile_qs=$(
    {
      _tile_err=$(settings --user 0 get secure "$1" 2>&1 1>&3) || exit 2
      [ -z "$_tile_err" ]
    } 3>&1
  ) || { printf '%s\n' read_error; exit 0; }
  # Android 外部 printf 的单参数也有上限。
  [ "${#_tile_qs}" -le 16384 ] || { printf '%s\n' invalid; exit 0; }
  if [ "$_tile_qs" = null ]; then printf '%s\n' unset; exit 0; fi
  printf '%s\n' "$_tile_qs" | LC_ALL=C awk -v pkg="$TILE_PKG" '
    NR == 1 {
      n = split($0, tiles, ",")
      for (i = 1; i <= n; i++) {
        t = tiles[i]
        gsub(/^[[:space:]]+|[[:space:]]+$/, "", t)
        if (t == "") continue
        seen = 1
        if (t == "custom(" pkg "/.MagpieTileService)" ||
            t == "custom(" pkg "/" pkg ".MagpieTileService)") added = 1
        else if (t == "default") uses_default = 1
        else if (tolower(t) ~ /^(null|undefined|error|exception|securityexception|permissiondenial|denied)$/ ||
                 (t !~ /^[A-Za-z0-9_][A-Za-z0-9_.+-]*$/ &&
                  t !~ /^custom\([A-Za-z0-9_.]+\/[A-Za-z0-9_.$]+\)$/)) bad = 1
      }
    }
    END {
      if (NR != 1 || bad) print "invalid"
      else if (!seen) print "empty"
      else if (added) print "added"
      else if (uses_default) print "default"
      else print "absent"
    }
  ' 2>/dev/null
)

# ColorOS 的独立控制中心使用另一份布局：不能把普通面板的旧记录当成当前布局。
# 优先读取厂商键；仅在明确没有保存这个键时回退标准键。读取失败或格式未知保留入口。
# 隐藏、开机对账和自查共用结果。返回 0=已添加，1=未添加，2=未知。
tile_launcher_probe() {
  _tile_layout_source=oplus
  _tile_layout_state=$(tile_launcher_key_state oplus_sysui_qs_tiles) || _tile_layout_state=unknown
  if [ "$_tile_layout_state" = unset ]; then
    _tile_layout_source=standard
    _tile_layout_state=$(tile_launcher_key_state sysui_qs_tiles) || _tile_layout_state=unknown
  fi
  case "$_tile_layout_state" in
    added) return 0 ;;
    absent) return 1 ;;
    unset|empty|default|read_error|invalid) return 2 ;;
    *) _tile_layout_state=unknown; return 2 ;;
  esac
}

tile_launcher_added() ( tile_launcher_probe )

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
    _tile_rc=0
    tile_launcher_added || _tile_rc=$?
    case "$_tile_rc" in 0) ;; 1) echo no_tile; exit 3 ;; *) echo tile_unknown; exit 4 ;; esac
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
      _tile_rc=0
      tile_launcher_added || _tile_rc=$?
      case "$_tile_rc" in 0) ;; 1) _tile_mode=visible ;; *) exit 0 ;; esac ;;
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
