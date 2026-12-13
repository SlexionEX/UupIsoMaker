#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# 把 build_linux.sh 的产物组装成 Debian 包。
#
#   ./build_linux.sh && ./make_deb.sh
#   QT_ROOT_DIR=/opt/qt6 ./make_deb.sh
#   PACKAGE_VERSION=1.0.1 OUT_DIR=dist ./make_deb.sh
#
# 安装布局：
#   /usr/lib/uupisomaker/uupisomaker   主程序
#   /usr/lib/uupisomaker/lib/          随包附带的 Qt 6 运行库
#   /usr/lib/uupisomaker/plugins/       随包附带的 Qt 插件
#   /usr/bin/uupisomaker                启动器（设置 LD_LIBRARY_PATH / QT_PLUGIN_PATH）
#   /usr/share/applications/uupisomaker.desktop
#   /usr/share/icons/hicolor/256x256/apps/uupisomaker.png
#   /usr/share/metainfo/com.slexion.uupisomaker.metainfo.xml
#   /usr/share/doc/uupisomaker/        README / copyright / changelog
#
# 优先用 dpkg-deb 组包；系统里没有 dpkg（CentOS / Alibaba Cloud Linux / RHEL）
# 时自动退回 ar + tar 手工组包，产物格式完全一致。
#
# 依赖见 packaging/check-deps.sh。
# ---------------------------------------------------------------------------
set -euo pipefail

SRC_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BUILD_DIR="${BUILD_DIR:-$SRC_DIR/build-linux}"
OUT_DIR="${OUT_DIR:-$SRC_DIR/dist}"
INSTALL_DIR="${INSTALL_DIR:-/usr/lib/uupisomaker}"
PACKAGE_NAME="uupisomaker"
ARCH_RAW="$(uname -m)"
case "$ARCH_RAW" in
    x86_64|amd64)  ARCH="amd64" ;;
    aarch64|arm64) ARCH="arm64" ;;
    i386|i686)     ARCH="i386" ;;
    *) echo "[ERROR] 不认识的架构：$ARCH_RAW" >&2; exit 1 ;;
esac

die() { echo "[ERROR] $*" >&2; exit 1; }
info() { echo "[INFO] $*"; }
ok() { echo "[OK] $*"; }

# --- 版本号：从 CMakeLists.txt 里读，保持与工程版本一致 ---------------------
PACKAGE_VERSION="${PACKAGE_VERSION:-}"
if [ -z "$PACKAGE_VERSION" ]; then
    PACKAGE_VERSION="$(sed -n 's/^[[:space:]]*VERSION[[:space:]]\+\([0-9][0-9.]*\).*/\1/p' \
                        "$SRC_DIR/CMakeLists.txt" | sed -n '1p')"
fi
[ -n "$PACKAGE_VERSION" ] || die "无法确定版本号（CMakeLists.txt 里没找到 VERSION）"
info "版本：$PACKAGE_VERSION  架构：$ARCH"

# --- 收集主程序 -------------------------------------------------------------
BIN="$BUILD_DIR/SlexionUUPBuilder"
[ -x "$BIN" ] || die "找不到可执行文件 $BIN，请先运行 ./build_linux.sh"
info "主程序：$BIN ($(stat -c %s "$BIN") 字节)"

# --- 定位 Qt 6 --------------------------------------------------------------
qt_prefix=""
qt_usable() { [ -n "$1" ] && [ -d "$1/lib/cmake/Qt6" ]; }

if [ -n "${QT_ROOT_DIR:-}" ] && qt_usable "$QT_ROOT_DIR"; then
    qt_prefix="$QT_ROOT_DIR"
fi
if [ -z "$qt_prefix" ]; then
    for q in qmake6 qmake; do
        command -v "$q" >/dev/null 2>&1 || continue
        p="$("$q" -query QT_INSTALL_PREFIX 2>/dev/null || true)"
        if qt_usable "$p"; then qt_prefix="$p"; break; fi
    done
fi
if [ -z "$qt_prefix" ]; then
    for p in /usr/lib64/qt6 /usr/lib/qt6 /usr/lib/x86_64-linux-gnu/qt6 \
             /usr/lib/aarch64-linux-gnu/qt6 /usr/local/lib64/qt6; do
        if qt_usable "$p"; then qt_prefix="$p"; break; fi
    done
fi
if [ -z "$qt_prefix" ] && [ -d /opt/Qt ]; then
    for p in $(ls -d /opt/Qt/*/gcc_64 2>/dev/null | sort -rV); do
        if qt_usable "$p"; then qt_prefix="$p"; break; fi
    done
fi
[ -n "$qt_prefix" ] || die "找不到 Qt 6（设置 QT_ROOT_DIR）"
ok "Qt 6：$qt_prefix"

# --- 暂存目录 ---------------------------------------------------------------
STAGE="$(mktemp -d "${TMPDIR:-/tmp}/uupisomaker-deb.XXXXXX")"
# The ar members are written OUTSIDE $STAGE: tar would otherwise pick up the
# data.tar.xz it is currently writing ("tar: .: file changed as we read it").
AR_DIR="$(mktemp -d "${TMPDIR:-/tmp}/uupisomaker-ar.XXXXXX")"
cleanup() { rm -rf "$STAGE" "$AR_DIR"; }
trap cleanup EXIT

mkdir -p "$STAGE/DEBIAN"
mkdir -p "$STAGE$INSTALL_DIR/lib"
mkdir -p "$STAGE$INSTALL_DIR/plugins"
mkdir -p "$STAGE/usr/bin"
mkdir -p "$STAGE/usr/share/applications"
mkdir -p "$STAGE/usr/share/icons/hicolor/256x256/apps"
mkdir -p "$STAGE/usr/share/metainfo"
mkdir -p "$STAGE/usr/share/doc/$PACKAGE_NAME"

# --- 主程序 -----------------------------------------------------------------
cp -f "$BIN" "$STAGE$INSTALL_DIR/$PACKAGE_NAME"
chmod 755 "$STAGE$INSTALL_DIR/$PACKAGE_NAME"
if command -v strip >/dev/null 2>&1; then
    strip --strip-unneeded "$STAGE$INSTALL_DIR/$PACKAGE_NAME" 2>/dev/null || true
fi
ok "主程序已放入 $INSTALL_DIR/$PACKAGE_NAME"

# --- Qt 插件 ----------------------------------------------------------------
PLUGDIR="$qt_prefix/plugins"
for sub in platforms platforminputcontexts platformthemes tls imageformats styles xcbglintegrations; do
    [ -d "$PLUGDIR/$sub" ] || continue
    mkdir -p "$STAGE$INSTALL_DIR/plugins/$sub"
    find "$PLUGDIR/$sub" -maxdepth 1 -type f \( -name '*.so' -o -name '*.so.*' \) \
        -exec cp -f {} "$STAGE$INSTALL_DIR/plugins/$sub/" \; 2>/dev/null || true
done
info "插件已复制"

# --- Qt 运行库：递归解析 ldd，只收 Qt 套件自带的那些 -------------------------
collect_libs() {
    local out="$1"
    : > "$out"
    : > "$STAGE/.libqueue"
    echo "$STAGE$INSTALL_DIR/$PACKAGE_NAME" >> "$STAGE/.libqueue"
    # The platform plugins must go in as well: libqxcb.so pulls in
    # libQt6XcbQpa.so.6, which the main executable never links against
    # directly, so a main-binary-only sweep would leave it out of the package.
    find "$STAGE$INSTALL_DIR/plugins" -type f \( -name '*.so' -o -name '*.so.*' \) \
        >> "$STAGE/.libqueue" 2>/dev/null || true

    local guard=0
    while [ -s "$STAGE/.libqueue" ] && [ "$guard" -lt 40 ]; do
        guard=$((guard + 1))
        local batch
        batch="$(cat "$STAGE/.libqueue")"
        : > "$STAGE/.libqueue"
        for f in $batch; do
            [ -f "$f" ] || continue
            ldd "$f" 2>/dev/null | awk -v Q="$qt_prefix" '
                /=>/ && index($3, Q) == 1 { print $3 }
                /^\t.*=> \// && index($3, Q) == 1 { print $3 }
            ' >> "$out" || true
        done
        sort -u "$out" -o "$out"
        # 把还没收录的库再放进队列
        while read -r so; do
            [ -n "$so" ] || continue
            local base; base="$(basename "$so")"
            if [ ! -f "$STAGE$INSTALL_DIR/lib/$base" ] && [ ! -f "$STAGE/.seen/$base" ]; then
                mkdir -p "$STAGE/.seen"
                : > "$STAGE/.seen/$base"
                echo "$so" >> "$STAGE/.libqueue"
            fi
        done < "$out"
    done
    rm -rf "$STAGE/.seen" "$STAGE/.libqueue"
}

if command -v ldd >/dev/null 2>&1; then
    collect_libs "$STAGE/.qtlibs"
    while read -r so; do
        [ -n "$so" ] || continue
        cp -Lf "$so" "$STAGE$INSTALL_DIR/lib/$(basename "$so")" 2>/dev/null || true
    done < "$STAGE/.qtlibs"
    rm -f "$STAGE/.qtlibs"
    chmod 755 "$STAGE$INSTALL_DIR/lib/"*.so* 2>/dev/null || true
    ok "Qt 运行库：$(ls "$STAGE$INSTALL_DIR/lib" | wc -l) 个"
else
    info "没有 ldd，跳过运行库收集（请自行确认系统已安装 Qt 6 运行时）"
fi

# 关键库必须齐全，否则装了也起不来
missing=""
for need in libQt6Core.so.6 libQt6Gui.so.6 libQt6Widgets.so.6 libQt6Network.so.6; do
    [ -f "$STAGE$INSTALL_DIR/lib/$need" ] || missing="$missing $need"
done
if [ -n "$missing" ]; then
    die "缺少关键 Qt 库：$missing（Qt 套件可能不完整：$qt_prefix）"
fi
ok "关键库齐全"

# --- 启动器 -----------------------------------------------------------------
cat > "$STAGE/usr/bin/$PACKAGE_NAME" <<WRAP
#!/bin/sh
# 使用随包附带的 Qt 6 运行库，不依赖发行版自带的 Qt 版本。
DIR=\${UUPISOMAKER_HOME:-$INSTALL_DIR}
export LD_LIBRARY_PATH="\$DIR/lib\${LD_LIBRARY_PATH:+:\$LD_LIBRARY_PATH}"
export QT_PLUGIN_PATH="\$DIR/plugins\${QT_PLUGIN_PATH:+:\$QT_PLUGIN_PATH}"
# 不强制 QT_QPA_PLATFORM：写死 xcb 会让无显示环境（服务器 / 容器 / 无 X 的
# SSH 会话）直接起不来。但 Qt 自己也不会降级 —— xcb 插件"存在却加载失败"
# (例如缺 libxcb-cursor0) 对它是硬错误，不会自动回落到 offscreen。
# 所以这里只在"完全没有图形会话"时显式选 offscreen。
if [ -z "\$QT_QPA_PLATFORM" ] && [ -z "\$DISPLAY" ] && [ -z "\$WAYLAND_DISPLAY" ]; then
    export QT_QPA_PLATFORM=offscreen
fi
exec "\$DIR/$PACKAGE_NAME" "\$@"
WRAP
chmod 755 "$STAGE/usr/bin/$PACKAGE_NAME"
ok "启动器：/usr/bin/$PACKAGE_NAME"

# --- 桌面项 / 图标 / 元信息 -------------------------------------------------
cp -f "$SRC_DIR/packaging/$PACKAGE_NAME.desktop" "$STAGE/usr/share/applications/"
cp -f "$SRC_DIR/packaging/$PACKAGE_NAME.png" "$STAGE/usr/share/icons/hicolor/256x256/apps/"
cp -f "$SRC_DIR/packaging/com.slexion.$PACKAGE_NAME.metainfo.xml" "$STAGE/usr/share/metainfo/"
cp -f "$SRC_DIR/packaging/copyright" "$STAGE/usr/share/doc/$PACKAGE_NAME/"
cp -f "$SRC_DIR/README.md" "$STAGE/usr/share/doc/$PACKAGE_NAME/README.md" 2>/dev/null || true
if [ -f "$SRC_DIR/packaging/changelog.Debian" ]; then
    cp -f "$SRC_DIR/packaging/changelog.Debian" "$STAGE/usr/share/doc/$PACKAGE_NAME/changelog.Debian"
    if command -v gzip >/dev/null 2>&1; then
        gzip -9nc "$STAGE/usr/share/doc/$PACKAGE_NAME/changelog.Debian" \
              > "$STAGE/usr/share/doc/$PACKAGE_NAME/changelog.Debian.gz"
        rm -f "$STAGE/usr/share/doc/$PACKAGE_NAME/changelog.Debian"
    fi
fi
ok "桌面项 / 图标 / 元信息 / 文档"

# --- DEBIAN/control ---------------------------------------------------------
INSTALLED_KB="$(du -sk --exclude=DEBIAN "$STAGE" | cut -f1)"
cat > "$STAGE/DEBIAN/control" <<CTRL
Package: $PACKAGE_NAME
Version: $PACKAGE_VERSION
Section: utils
Priority: optional
Architecture: $ARCH
Installed-Size: $INSTALLED_KB
Maintainer: Slexion <noreply@slexion.com>
Homepage: https://www.slexion.com/
Depends: libc6 (>= 2.28), libstdc++6, libgcc-s1, libglib2.0-0, libpcre2-8-0, zlib1g,
 libdbus-1-3, libfontconfig1, libfreetype6, libpng16-16, libharfbuzz0b, libbrotli1,
 libgraphite2-3, libexpat1, libx11-6, libx11-xcb1, libxext6, libxcb1, libxcb-cursor0,
 libxcb-icccm4, libxcb-image0, libxcb-keysyms1, libxcb-randr0, libxcb-render0,
 libxcb-render-util0, libxcb-shape0, libxcb-shm0, libxcb-sync1, libxcb-xfixes0,
 libxcb-xkb1, libxkbcommon0, libxkbcommon-x11-0, libgl1, libegl1, libsm6, libice6,
 libgssapi-krb5-2, aria2, cabextract, wimtools, chntpw, genisoimage
Recommends: pkexec | policykit-1, libibus-1.0-5, fonts-noto-cjk
Description: Build installable Windows ISOs from Microsoft UUP files
 A graphical front end for the UUP Dump conversion scripts. Browse builds
 from Microsoft's update servers, pick language and edition, and get a
 ready-to-install Windows 10 or 11 ISO without touching a command line.
 .
 Qt 6 is bundled in $INSTALL_DIR so the package does not care which
 Qt version the distribution ships.
CTRL

# --- 维护脚本 ---------------------------------------------------------------
cat > "$STAGE/DEBIAN/postinst" <<'POST'
#!/bin/sh
set -e
if [ "$1" = "configure" ]; then
    command -v update-desktop-database >/dev/null 2>&1 && update-desktop-database -q /usr/share/applications || true
    command -v gtk-update-icon-cache >/dev/null 2>&1 && gtk-update-icon-cache -q -t -f /usr/share/icons/hicolor || true
    echo "UUP ISO Maker 已安装。运行 uupisomaker 启动。"
    echo "转换镜像需要 root 权限（官方脚本要挂载 WIM），请用 sudo 运行。"
fi
exit 0
POST

cat > "$STAGE/DEBIAN/prerm" <<'PRERM'
#!/bin/sh
set -e
exit 0
PRERM

cat > "$STAGE/DEBIAN/postrm" <<'POSTRM'
#!/bin/sh
set -e
if [ "$1" = "remove" ] || [ "$1" = "purge" ]; then
    command -v update-desktop-database >/dev/null 2>&1 && update-desktop-database -q /usr/share/applications || true
    command -v gtk-update-icon-cache >/dev/null 2>&1 && gtk-update-icon-cache -q -t -f /usr/share/icons/hicolor || true
fi
exit 0
POSTRM
chmod 755 "$STAGE/DEBIAN/postinst" "$STAGE/DEBIAN/prerm" "$STAGE/DEBIAN/postrm"

# --- md5sums ----------------------------------------------------------------
( cd "$STAGE" && find usr -type f -print0 | sort -z | xargs -0 md5sum > DEBIAN/md5sums ) 2>/dev/null || true

# --- 组包 -------------------------------------------------------------------
mkdir -p "$OUT_DIR"
OUT="$OUT_DIR/${PACKAGE_NAME}_${PACKAGE_VERSION}_${ARCH}.deb"
rm -f "$OUT"

# The root of data.tar.xz must be 0755. $STAGE comes from mktemp -d and is
# 0700, which would end up as a 0700 root directory in the package (and
# dpkg-deb copies the staging directory's own mode into the archive too).
chmod 755 "$STAGE"

if [ "${FORCE_AR_PACK:-0}" != "1" ] && command -v dpkg-deb >/dev/null 2>&1; then
    info "用 dpkg-deb 组包"
    dpkg-deb --root-owner-group --build "$STAGE" "$OUT"
else
    if [ "${FORCE_AR_PACK:-0}" = "1" ]; then
        info "FORCE_AR_PACK=1：跳过 dpkg-deb，改用 ar + tar 手工组包"
    else
        info "系统没有 dpkg-deb，改用 ar + tar 手工组包（产物格式一致）"
    fi
    command -v ar >/dev/null 2>&1 || die "ar 也没有，无法组包"

    compress() {
        # $1=输出文件 $2..=tar 参数
        local out="$1"; shift
        if command -v xz >/dev/null 2>&1; then
            tar "$@" -cJf "$out"
        elif command -v gzip >/dev/null 2>&1; then
            tar "$@" -czf "$out"
        else
            tar "$@" -cf "$out"
        fi
    }

    printf '2.0\n' > "$AR_DIR/debian-binary"

    # dpkg expects the control archive to hold ./control, ./md5sums, ./postinst
    # at the top level -- NOT a DEBIAN/ subdirectory. Packing "DEBIAN" as a
    # member produces a package that dpkg-deb --info calls "no 'control' file"
    # and dpkg -i refuses to install.
    ( cd "$STAGE/DEBIAN" && compress "$AR_DIR/control.tar.xz" --owner=0 --group=0 . )
    ( cd "$STAGE" && compress "$AR_DIR/data.tar.xz" --owner=0 --group=0 --exclude=DEBIAN . )
    ( cd "$AR_DIR" && ar rc "$OUT" debian-binary control.tar.xz data.tar.xz )
fi

[ -f "$OUT" ] || die "组包失败：$OUT 不存在"
ok "产物：$OUT"
ls -lh "$OUT"

echo
echo "=== 自检 ==="
if command -v dpkg-deb >/dev/null 2>&1; then
    dpkg-deb --info "$OUT" | sed 's/^/  /'
    echo "  --- 文件清单（前 25 条）---"
    dpkg-deb --contents "$OUT" 2>/dev/null | sed 's/^/  /' | sed -n '1,25p'
    echo "  --- 权限分布 ---"
    dpkg-deb --contents "$OUT" | awk '{print $1}' | sort | uniq -c | sed 's/^/  /'
else
    ar t "$OUT" | sed 's/^/  ar: /'
fi

# --- 解包自检 ---------------------------------------------------------------
# 这段是本脚本最要紧的验收：解包之后逐个文件过 ldd，凡是"来自 Qt 套件、
# 又不在包内 lib/ 里"的库都要报出来 —— 少了任何一个，装到没装 Qt 的机器上
# 都起不来。
echo
echo "=== 解包自检 ==="
CHK="$(mktemp -d "${TMPDIR:-/tmp}/uupisomaker-check.XXXXXX")"
( cd "$CHK" && ar x "$OUT" && tar xf data.tar.xz ) || die "解包失败"

echo "  --- DEBIAN/control ---"
tar xf "$CHK/control.tar.xz" -C "$CHK" DEBIAN/control 2>/dev/null \
    && sed 's/^/    /' "$CHK/DEBIAN/control"

: > "$CHK/.missing"
for f in "$CHK$INSTALL_DIR/$PACKAGE_NAME" \
         $(find "$CHK$INSTALL_DIR/plugins" -type f \( -name '*.so' -o -name '*.so.*' \) 2>/dev/null); do
    LD_LIBRARY_PATH="$CHK$INSTALL_DIR/lib" ldd "$f" 2>/dev/null \
        | awk -v Q="$qt_prefix" '/=>/ && index($3, Q) == 1 { print $3 }' \
        | while read -r so; do
            [ -n "$so" ] || continue
            b="$(basename "$so")"
            [ -f "$CHK$INSTALL_DIR/lib/$b" ] || echo "$b" >> "$CHK/.missing"
        done
done

if [ -s "$CHK/.missing" ]; then
    echo "  !! 以下 Qt 库该随包走但没带上："
    sort -u "$CHK/.missing" | sed 's/^/     /'
    die "Qt 库不闭合，这个包装了也起不来"
else
    ok "Qt 库闭合检查通过（主程序 + 全部插件）"
fi

echo "  --- 启动器试跑（offscreen 平台）---"
if command -v timeout >/dev/null 2>&1; then
    rc=0
    # Test the launcher itself, not just the binary: the launcher is what
    # users actually run, and it is where LD_LIBRARY_PATH / QT_PLUGIN_PATH
    # (and a wrong QT_QPA_PLATFORM) would bite.
    UUPISOMAKER_HOME="$CHK$INSTALL_DIR" \
    QT_QPA_PLATFORM=offscreen \
        timeout 8 "$CHK/usr/bin/$PACKAGE_NAME" >"$CHK/run.log" 2>&1 || rc=$?
    if [ "$rc" -eq 124 ]; then
        ok "启动器正常启动并持续运行（8 秒后被 timeout 终止，符合 GUI 预期）"
    elif [ "$rc" -eq 0 ]; then
        ok "启动器正常退出（退出码 0）"
    else
        echo "  !! 启动失败，退出码 $rc，日志："
        sed 's/^/     /' "$CHK/run.log" | sed -n '1,20p'
        die "解包后的程序跑不起来"
    fi
else
    note "" "没有 timeout 命令，跳过启动试跑"
fi

echo "  --- 包内文件统计 ---"
echo "    主程序 1 个 / Qt 库 $(ls "$CHK$INSTALL_DIR/lib" 2>/dev/null | wc -l) 个 / 插件 $(find "$CHK$INSTALL_DIR/plugins" -type f 2>/dev/null | wc -l) 个"

cat <<EOF

安装：
  sudo dpkg -i $(basename "$OUT")

安装后：
  uupisomaker            # 启动
  转换镜像需要 root：sudo uupisomaker

卸载：
  sudo apt remove $PACKAGE_NAME
EOF
