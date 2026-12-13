#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# UUP ISO Maker 依赖自检。
#
#   ./packaging/check-deps.sh            # 全部检查
#   ./packaging/check-deps.sh --build    # 只查构建依赖
#   ./packaging/check-deps.sh --runtime  # 只查运行时依赖
#   ./packaging/check-deps.sh --package  # 只查打包依赖
#
# 退出码：0 = 全部齐备；1 = 有缺失。
# 每项缺失都会给出 Debian/Ubuntu 与 Fedora/RHEL 两套安装命令。
# ---------------------------------------------------------------------------
set -uo pipefail

MODE="all"
case "${1:-}" in
    --build)   MODE="build" ;;
    --runtime) MODE="runtime" ;;
    --package) MODE="package" ;;
    "")        MODE="all" ;;
    -h|--help) sed -n '2,14p' "$0"; exit 0 ;;
    *) echo "未知参数：$1" >&2; exit 2 ;;
esac

CHECKED=0
MISSING=0
MISSING_LIST=""

ok()   { printf "  [ OK ] %-26s %s\n" "$1" "$2"; }
bad()  { printf "  [MISS] %-26s %s\n" "$1" "$2"; MISSING=$((MISSING + 1)); MISSING_LIST="$MISSING_LIST $1"; }
note() { printf "         %-26s %s\n" "$1" "$2"; }

have() { command -v "$1" >/dev/null 2>&1; }

# check <名字> <命令> <apt 包名> <dnf 包名> [版本约束前缀]
check() {
    local name="$1" cmd="$2" apt_pkg="$3" dnf_pkg="$4" ver_prefix="${5:-}"
    CHECKED=$((CHECKED + 1))
    if have "$cmd"; then
        local v
        v="$("$cmd" --version 2>/dev/null | sed -n '1p' | awk '{print $NF}')"
        ok "$name" "$cmd${v:+ ($v)}"
    else
        bad "$name" "缺少 '$cmd'"
        note "" "Debian/Ubuntu: sudo apt install $apt_pkg"
        note "" "Fedora/RHEL:   sudo dnf install $dnf_pkg"
    fi
}

# check_min <名字> <命令> <最小版本> <apt> <dnf>
check_min() {
    local name="$1" cmd="$2" min="$3" apt_pkg="$4" dnf_pkg="$5"
    CHECKED=$((CHECKED + 1))
    if ! have "$cmd"; then
        bad "$name" "缺少 '$cmd'（需要 >= $min）"
        note "" "Debian/Ubuntu: sudo apt install $apt_pkg"
        note "" "Fedora/RHEL:   sudo dnf install $dnf_pkg"
        return
    fi
    local v major minor
    v="$("$cmd" --version 2>/dev/null | sed -n '1p' | awk '{print $NF}')"
    major="$(printf '%s' "$v" | cut -d. -f1)"
    minor="$(printf '%s' "$v" | cut -d. -f2)"
    if [ -n "$major" ] && [ -n "$minor" ] && [ "$major" -eq "$min" ] 2>/dev/null; then
        if [ "$minor" -lt 16 ] 2>/dev/null; then
            bad "$name" "$cmd $v 过低（需要 >= 3.16）"
            note "" "Debian/Ubuntu: sudo apt install $apt_pkg"
            note "" "Fedora/RHEL:   sudo dnf install $dnf_pkg"
            return
        fi
    fi
    ok "$name" "$cmd${v:+ ($v)}"
}

# check_qt6 —— Qt 6 的 Widgets + Network 是硬依赖，缺一个都编译不过
check_qt6() {
    CHECKED=$((CHECKED + 1))
    local prefix="" q p
    if [ -n "${QT_ROOT_DIR:-}" ] && [ -d "$QT_ROOT_DIR/lib/cmake/Qt6" ]; then
        prefix="$QT_ROOT_DIR"
    fi
    if [ -z "$prefix" ]; then
        for q in qmake6 qmake; do
            have "$q" || continue
            p="$("$q" -query QT_INSTALL_PREFIX 2>/dev/null || true)"
            if [ -n "$p" ] && [ -d "$p/lib/cmake/Qt6" ]; then prefix="$p"; break; fi
        done
    fi
    if [ -z "$prefix" ]; then
        for p in /usr/lib64/qt6 /usr/lib/qt6 /usr/lib/x86_64-linux-gnu/qt6 \
                 /usr/lib/aarch64-linux-gnu/qt6 /usr/local/lib64/qt6; do
            if [ -d "$p/lib/cmake/Qt6" ]; then prefix="$p"; break; fi
        done
    fi
    if [ -z "$prefix" ] && [ -d /opt/Qt ]; then
        for p in $(ls -d /opt/Qt/*/gcc_64 2>/dev/null | sort -rV); do
            if [ -d "$p/lib/cmake/Qt6" ]; then prefix="$p"; break; fi
        done
    fi

    if [ -z "$prefix" ]; then
        bad "Qt 6 (Widgets+Network)" "找不到 Qt 6 套件"
        note "" "Debian/Ubuntu: sudo apt install qt6-base-dev"
        note "" "Fedora/RHEL:   sudo dnf install qt6-qtbase-devel"
        note "" "或设置 QT_ROOT_DIR 指向自己的 Qt 6 目录"
        return
    fi

    local missing=""
    [ -d "$prefix/lib/cmake/Qt6Widgets" ] || missing="$missing Widgets"
    [ -d "$prefix/lib/cmake/Qt6Network" ] || missing="$missing Network"
    if [ -n "$missing" ]; then
        bad "Qt 6 (Widgets+Network)" "缺少模块:$missing（$prefix）"
        note "" "Debian/Ubuntu: sudo apt install qt6-base-dev"
        note "" "Fedora/RHEL:   sudo dnf install qt6-qtbase-devel"
    else
        ok "Qt 6 (Widgets+Network)" "$prefix"
    fi
}

# --- 构建依赖 ---------------------------------------------------------------
if [ "$MODE" = "all" ] || [ "$MODE" = "build" ]; then
    echo "=== 构建依赖 ==="
    check_min "cmake"        cmake 3.16 cmake "cmake" "cmake"
    CHECKED=$((CHECKED + 1))
    if have g++ || have c++; then
        ok "C++ 编译器" "$(have g++ && echo g++ || echo c++)"
    else
        bad "C++ 编译器" "缺少 g++ / c++（需要 C++17）"
        note "" "Debian/Ubuntu: sudo apt install build-essential"
        note "" "Fedora/RHEL:   sudo dnf install gcc-c++"
    fi
    CHECKED=$((CHECKED + 1))
    if have ninja; then
        ok "ninja" "ninja $(ninja --version)"
    elif have make; then
        ok "make (无 ninja)" "$(make --version | sed -n '1p')"
        note "" "装 ninja 会更快：apt install ninja-build / dnf install ninja-build"
    else
        bad "ninja / make" "两者都没有"
        note "" "Debian/Ubuntu: sudo apt install ninja-build"
        note "" "Fedora/RHEL:   sudo dnf install ninja-build"
    fi
    check_qt6
    echo
fi

# --- 运行时依赖（官方转换脚本要用的系统工具）---------------------------------
if [ "$MODE" = "all" ] || [ "$MODE" = "runtime" ]; then
    echo "=== 运行时依赖（转换 ISO 需要）==="
    check "aria2"        aria2c        "aria2"           "aria2"
    check "cabextract"   cabextract    "cabextract"      "cabextract"
    check "wimtools"     wimlib-imagex "wimtools"        "wimtools"
    check "chntpw"       chntpw        "chntpw"          "chntpw"
    check "genisoimage"  genisoimage   "genisoimage"     "genisoimage"
    check "unzip"        unzip         "unzip"           "unzip"
    echo
fi

# --- 打包依赖 ---------------------------------------------------------------
if [ "$MODE" = "all" ] || [ "$MODE" = "package" ]; then
    echo "=== 打包依赖（做 .deb 用）==="
    CHECKED=$((CHECKED + 1))
    if have dpkg-deb; then
        ok "dpkg-deb" "dpkg-deb"
    else
        note "dpkg-deb" "没有也能打包：make_deb.sh 会退回 ar + tar"
        note "" "Debian/Ubuntu: sudo apt install dpkg-dev"
        note "" "Fedora/RHEL:   sudo dnf install dpkg"
    fi
    check "ar"        ar      "binutils"  "binutils"
    check "tar"       tar     "tar"       "tar"
    CHECKED=$((CHECKED + 1))
    if have xz; then
        ok "xz" "xz"
    elif have gzip; then
        ok "gzip (无 xz)" "gzip"
    else
        bad "xz / gzip" "压缩 control/data 都需要"
        note "" "Debian/Ubuntu: sudo apt install xz-utils"
        note "" "Fedora/RHEL:   sudo dnf install xz"
    fi
    echo
fi

# --- 汇总 -------------------------------------------------------------------
echo "=== 汇总 ==="
echo "  共检查 $CHECKED 项，缺失 $MISSING 项。"
if [ "$MISSING" -gt 0 ]; then
    echo "  缺失：$MISSING_LIST"
    exit 1
fi
echo "  全部齐备。"
exit 0
