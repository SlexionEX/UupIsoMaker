#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# 在 Linux 上构建 Slexion UUP Builder（发行名 UupIsoMaker）。
#
#   ./build_linux.sh                      # 自动探测 Qt 6 并构建
#   QT_ROOT_DIR=/opt/qt6 ./build_linux.sh # 指定 Qt 6 套件
#   BUILD_DIR=out JOBS=8 ./build_linux.sh # 指定输出目录与并行度
#
# 脚本不写死任何机器专用路径。Qt 6 的定位顺序：
#   1. 环境变量 QT_ROOT_DIR
#   2. qmake6 / qmake 的 -query QT_INSTALL_PREFIX
#   3. 发行版常见安装位置（/usr/lib64/qt6、/usr/lib/qt6、...）
#   4. /opt/Qt/<版本>/gcc_64
#   5. 在 QT_SEARCH_ROOT（默认 /opt /usr/local /root）下搜索 Qt6Config.cmake
#
# 依赖见 packaging/check-deps.sh。
# ---------------------------------------------------------------------------
set -euo pipefail

BUILD_DIR="${BUILD_DIR:-build-linux}"
BUILD_TYPE="${BUILD_TYPE:-Release}"
JOBS="${JOBS:-$(nproc 2>/dev/null || echo 2)}"
QT_SEARCH_ROOT="${QT_SEARCH_ROOT:-/opt /usr/local /root /home}"

die() { echo "[ERROR] $*" >&2; exit 1; }
info() { echo "[INFO] $*"; }
ok() { echo "[OK] $*"; }

# --- 工具链 ----------------------------------------------------------------
command -v cmake >/dev/null 2>&1 || die "找不到 cmake，请先安装（Debian/Ubuntu: apt install cmake；Fedora/RHEL: dnf install cmake）"
command -v c++ >/dev/null 2>&1 || command -v g++ >/dev/null 2>&1 \
    || die "找不到 C++ 编译器，请先安装（apt install build-essential / dnf install gcc-c++）"

CMAKE_BIN="$(command -v cmake)"
cmake_version="$("$CMAKE_BIN" --version | sed -n '1p' | awk '{print $3}')"
info "cmake $cmake_version"
# Compare numerically: a pattern like 3.[0-9]* would also match 3.26.x.
cmake_major="${cmake_version%%.*}"
cmake_minor="${cmake_version#*.}"
cmake_minor="${cmake_minor%%.*}"
case "$cmake_major$cmake_minor" in
    ''|*[!0-9]*) die "无法解析 cmake 版本号：$cmake_version" ;;
esac
if [ "$cmake_major" -lt 3 ] || { [ "$cmake_major" -eq 3 ] && [ "$cmake_minor" -lt 16 ]; }; then
    die "CMake $cmake_version 过低，工程要求 >= 3.16"
fi

# Ninja 优先；没有就退回 Unix Makefiles（功能等价，只是稍慢）
if command -v ninja >/dev/null 2>&1; then
    GENERATOR="Ninja"
    info "ninja $("$(command -v ninja)" --version)"
elif command -v make >/dev/null 2>&1; then
    GENERATOR="Unix Makefiles"
    info "未找到 ninja，改用 Unix Makefiles"
else
    die "找不到 ninja 或 make"
fi

# --- 定位 Qt 6 -------------------------------------------------------------
qt_prefix=""

qt_usable() {
    [ -n "$1" ] && [ -d "$1/lib/cmake/Qt6" ]
}

# 1) 显式指定
if [ -n "${QT_ROOT_DIR:-}" ]; then
    if qt_usable "$QT_ROOT_DIR"; then
        qt_prefix="$QT_ROOT_DIR"
        info "Qt 6 来自 QT_ROOT_DIR"
    else
        die "QT_ROOT_DIR=$QT_ROOT_DIR 里没有 lib/cmake/Qt6"
    fi
fi

# 2) qmake
if [ -z "$qt_prefix" ]; then
    for q in qmake6 qmake; do
        command -v "$q" >/dev/null 2>&1 || continue
        p="$("$q" -query QT_INSTALL_PREFIX 2>/dev/null || true)"
        if qt_usable "$p"; then
            qt_prefix="$p"
            info "Qt 6 来自 $q"
            break
        fi
    done
fi

# 3) 发行版常见位置
if [ -z "$qt_prefix" ]; then
    for p in /usr/lib64/qt6 /usr/lib/qt6 /usr/lib/x86_64-linux-gnu/qt6 \
             /usr/lib/aarch64-linux-gnu/qt6 /usr/lib/arm-linux-gnueabihf/qt6 \
             /usr/local/lib64/qt6 /usr/local/lib/qt6; do
        if qt_usable "$p"; then
            qt_prefix="$p"
            info "Qt 6 来自常见安装位置 $p"
            break
        fi
    done
fi

# 4) /opt/Qt/<版本>/gcc_64
if [ -z "$qt_prefix" ] && [ -d /opt/Qt ]; then
    for p in $(ls -d /opt/Qt/*/gcc_64 /opt/Qt/*/gcc_64 2>/dev/null | sort -rV); do
        if qt_usable "$p"; then
            qt_prefix="$p"
            info "Qt 6 来自 $p"
            break
        fi
    done
fi

# 5) 搜索
if [ -z "$qt_prefix" ]; then
    info "在 [$QT_SEARCH_ROOT] 下搜索 Qt6Config.cmake …"
    for root in $QT_SEARCH_ROOT; do
        [ -d "$root" ] || continue
        hit="$(find "$root" -maxdepth 6 -name Qt6Config.cmake -type f 2>/dev/null | sed -n '1p')"
        if [ -n "$hit" ]; then
            # <prefix>/lib/cmake/Qt6/Qt6Config.cmake -> <prefix>
            qt_prefix="$(dirname "$(dirname "$(dirname "$(dirname "$hit")")")")"
            info "Qt 6 来自 $hit"
            break
        fi
    done
fi

[ -n "$qt_prefix" ] || die "找不到 Qt 6。请安装发行版的 Qt 6 开发包（apt install qt6-base-dev / dnf install qt6-qtbase-devel），或设置 QT_ROOT_DIR。"
ok "Qt 6 套件：$qt_prefix"

# --- 配置 ------------------------------------------------------------------
SRC_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
info "源码目录：$SRC_DIR"
info "输出目录：$BUILD_DIR"

"$CMAKE_BIN" -S "$SRC_DIR" -B "$BUILD_DIR" \
    -G "$GENERATOR" \
    -DCMAKE_BUILD_TYPE="$BUILD_TYPE" \
    -DCMAKE_PREFIX_PATH="$qt_prefix" \
    -DCMAKE_INSTALL_PREFIX="$BUILD_DIR/install"

# --- 编译 ------------------------------------------------------------------
"$CMAKE_BIN" --build "$BUILD_DIR" -j "$JOBS"

BIN="$BUILD_DIR/SlexionUUPBuilder"
[ -x "$BIN" ] || die "编译结束但没有找到可执行文件：$BIN"

ok "构建完成：$BIN"
ls -lh "$BIN"

# --- 依赖体检 --------------------------------------------------------------
echo
echo "=== 链接到的库（确认 Qt 来自上面选定的套件，而不是系统里的其它版本）==="
if command -v ldd >/dev/null 2>&1; then
    ldd "$BIN" | sed 's/^/  /'
    missing="$(ldd "$BIN" 2>/dev/null | grep -c 'not found' || true)"
    if [ "${missing:-0}" -ne 0 ]; then
        echo "  !! 有 $missing 个库找不到，运行时会失败"
        ldd "$BIN" | grep 'not found' | sed 's/^/     /'
        exit 1
    fi
    ok "动态库齐全"
else
    info "没有 ldd，跳过"
fi

echo
echo "=== 运行时依赖提醒 ==="
echo "  搜索 / 下载 UUP 与转换 ISO 需要（脚本会自动下载，但系统工具要预装）："
echo "    aria2        多线程下载器"
echo "    cabextract   解 CAB"
echo "    wimtools     处理 WIM"
echo "    chntpw       修改 WIM 注册表"
echo "    genisoimage  生成 ISO"
echo "    unzip        解脚本包 ZIP"
echo "  自检：./packaging/check-deps.sh --runtime"
echo
echo "注意：官方转换脚本需要 root 权限（挂载 WIM / DISM），"
echo "      直接运行 GUI 程序不会自动提权，请用 sudo 运行或按提示授权。"
