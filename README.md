# Slexion Windows Image Foundry（UUP → ISO）

一个 Qt 6 图形化的 UUP dump 拉取器：搜索官方 UUP 更新集 → 生成官方转换脚本包 → 自动下载并转换为可安装的 Windows ISO。不重造下载器，直接复用 UUP dump 官方 `uup_download_windows.cmd`（abbodi1406 的转换脚本），因此镜像来源、校验和转换逻辑都与 UUP dump 一致。

## 工作流程

1. `api.uupdump.net/listid.php` 搜索可用版本（标题 / 内部版本 / 架构 / 收录时间）。
2. 选择语言与 edition 后，POST `uupdump.net/get.php`（`autodl=2` = 下载并转 ISO）获取官方脚本包 ZIP。
3. 解压到无空格工作目录，以管理员权限执行 `uup_download_windows.cmd`。
   - 脚本自动下载 aria2c、7zr、uup-converter-wimlib。
   - aria2 多线程下载 UUP 文件到 `UUPs/`，官方脚本做 SHA-1 校验。
   - `convert-UUP.cmd` 转换出 ISO。
4. 程序实时显示脚本日志与阶段，完成后定位 ISO 并提供“打开所在文件夹”。

## 构建

要求 Qt 6.11.1 MSVC 2022 64-bit、MSVC 2022、CMake、Ninja。

```powershell
.\build.ps1     # 生成 build\SlexionUUPBuilder.exe
.\deploy.ps1    # 组装 dist\ 绿色目录（Qt 运行库 + MSVC 运行库）
```

`build.ps1` 会按以下顺序定位 Qt：环境变量 `QT_ROOT_DIR` → 历史路径 `D:\Programs\Qt\6.11.1\msvc2022_64` → 在 `D:\Programs` 下搜索 `Qt6Config.cmake`。若 Qt 已移动，设置 `QT_ROOT_DIR` 即可，无需改脚本。

![界面截图](docs/screenshot_main.png)

## Linux 构建与打包

Linux 版与 Windows 版共用同一套 C++ 源码。构建产物叫 `SlexionUUPBuilder`，
Debian 包里的命令叫 `uupisomaker`。

### 依赖自检

先跑自检，缺什么一目了然（脚本会同时给出 Debian/Ubuntu 与 Fedora/RHEL 两套安装命令）：

```bash
./packaging/check-deps.sh              # 全部检查
./packaging/check-deps.sh --build      # 只查构建依赖
./packaging/check-deps.sh --runtime    # 只查运行时依赖
./packaging/check-deps.sh --package    # 只查打包依赖
```

| 组别 | 需要的东西 | 装它的理由 |
|---|---|---|
| 构建 | `cmake` ≥ 3.16、C++17 编译器、`ninja`、Qt 6（Widgets + Network） | 编译本体 |
| 运行时 | `aria2`、`cabextract`、`wimtools`、`chntpw`、`genisoimage`、`unzip` | 官方转换脚本要用的系统工具 |
| 打包 | `dpkg-deb`（可选）、`ar`、`tar`、`xz` 或 `gzip` | 组 .deb；没有 `dpkg-deb` 时脚本退回 `ar` + `tar` |

> `aria2` / `cabextract` / `wimtools` / `chntpw` / `genisoimage` 这几个是**官方 UUP dump 转换脚本**的硬依赖，
> 不是本程序直接调用的，但缺了它们转换会中途失败。Debian/Ubuntu 一条命令装齐：
> `sudo apt install aria2 cabextract wimtools chntpw genisoimage unzip`
> Fedora/RHEL：`sudo dnf install aria2 cabextract wimtools chntpw genisoimage unzip`
>
> 另外 Qt 6.5 的 xcb 平台插件需要 `libxcb-cursor0`（Debian/Ubuntu 12+ 已自带，
> 已写进 deb 的 `Depends`）。缺它时 Qt 会报
> “Could not load the Qt platform plugin "xcb" in "" even though it was found”。

### 构建

```bash
./build_linux.sh
```

脚本不写死任何机器专用路径，Qt 6 的定位顺序是：
`QT_ROOT_DIR` → `qmake6`/`qmake` → 发行版常见安装位置 → `/opt/Qt/<版本>/gcc_64` → 磁盘搜索。

常用变量：

```bash
QT_ROOT_DIR=/opt/qt6 ./build_linux.sh     # 指定 Qt 6 套件
BUILD_DIR=out JOBS=8 ./build_linux.sh     # 指定输出目录与并行度
```

产物在 `build-linux/SlexionUUPBuilder`。脚本末尾会自动跑一遍 `ldd`，确认没有 `not found`。

### 打包 .deb

```bash
./build_linux.sh && ./make_deb.sh
```

产物：`dist/uupisomaker_1.0.0_amd64.deb`。

系统里没有 `dpkg-deb` 时（CentOS / RHEL / Alibaba Cloud Linux）脚本会自动退回 `ar` + `tar`
手工组包，产物格式完全一致。想强制走这条路径：

```bash
FORCE_AR_PACK=1 ./make_deb.sh
```

组完包脚本会自己解包复查：

- `dpkg-deb --info` / `--contents` 能否正常读出 control、md5sums、postinst
- 根目录权限是不是 0755（`mktemp -d` 是 0700，不改会被带进包里）
- **Qt 库闭合**：把主程序和每个插件都过一遍 `ldd`，凡是"来自 Qt 套件、
  又不在包内 `lib/` 里"的库都要报出来 —— 少一个，装到没装 Qt 的机器上就起不来
- **启动试跑**：用 `offscreen` 平台实际拉起启动器，跑不起来直接判失败

安装布局：

```
/usr/lib/uupisomaker/uupisomaker   主程序
/usr/lib/uupisomaker/lib/          随包附带的 Qt 6 运行库
/usr/lib/uupisomaker/plugins/       随包附带的 Qt 插件
/usr/bin/uupisomaker                启动器（设置 LD_LIBRARY_PATH / QT_PLUGIN_PATH）
/usr/share/applications/uupisomaker.desktop
/usr/share/icons/hicolor/256x256/apps/uupisomaker.png
/usr/share/metainfo/com.slexion.uupisomaker.metainfo.xml
```

Qt 运行库**随包附带**，所以不依赖发行版自带的 Qt 版本（发行版可能根本没有 Qt 6）。
代价是包体积约 16 MB。

### 安装与卸载

```bash
sudo dpkg -i dist/uupisomaker_1.0.0_amd64.deb
uupisomaker                 # 启动
sudo uupisomaker            # 转换镜像需要 root（见下）

sudo apt remove uupisomaker
```

启动器在**完全没有图形会话**时（服务器、容器、无 X 的 SSH 会话）自动切到 `offscreen`
平台，不会因为加载不了 xcb 而崩；有图形会话时照常用 xcb / Wayland。
用 `UUPISOMAKER_HOME` 可以把启动器指向别的安装目录：

```bash
UUPISOMAKER_HOME=/opt/uupisomaker uupisomaker
```

### Linux 版与 Windows 版的差异

- **转换脚本不同**：Windows 用官方包的 `uup_download_windows.cmd`，Linux 用 `uup_download_linux.sh`；
  程序按平台自动挑对应的那个。
- **解压脚本包**：Windows 走 PowerShell `Expand-Archive`，Linux 走 `unzip`（所以 `unzip` 是运行时依赖）。
- **权限模型不同**：Windows 版靠程序清单 `requireAdministrator` 自动提权；
  Linux 版不会自动提权，**转换镜像需要 root**（官方脚本要挂载 WIM、跑 DISM），请用 `sudo uupisomaker`，
  或者只在浏览器里搜索版本时用普通用户运行。
- **`.deb` 只适用于 Debian/Ubuntu 系**。在 CentOS / RHEL / Alibaba Cloud Linux 上虽然也能用
  `ar` + `tar` 组出格式一致的包，但要用 `dpkg-deb -x` 解包后手动放置，或直接跑
  `build-linux/SlexionUUPBuilder`。

## 使用注意

- **管理员权限**：程序清单声明 `requireAdministrator`，因为官方转换脚本需要提权（DISM / 挂载 WIM）。Qt 应用继承该权限后，脚本不会二次弹 UAC，日志也能完整捕获。
- **路径不能含空格**：官方 `uup_download_windows.cmd` 检测到空格会 `pause` 等待，程序已把脚本 stdin 接到空设备避免挂死，但仍请选 `D:\SlexionUUPWork` 这类无空格路径。
- **磁盘空间**：一个版本通常 10–20 GB（UUP 原文件 + 展开的 WIM + ISO），请留足空间。
- **网络**：微软 CDN 下载可能很慢；官方脚本支持 `all_proxy` 环境变量，如需代理可在启动程序前设置。
- **限流**：UUP dump API 有速率限制，连续搜索会返回 `USER_RATE_LIMITED`，程序会提示等待；按钮已做 8 秒防抖。
- **法律声明**：UUP dump 明确说明所得镜像仅用于评估，微软不提供支持。请自行遵守当地法律与微软许可条款。

## 常见问题

- **日志停在 `Downloading the UUP set`**：正常，这一步下载数 GB，aria2 进度写在同目录 `aria2_download.log`。
- **退出码非 0 且没有 ISO**：看日志末尾；常见原因是网络中断、磁盘空间不足、UUP 文件已被微软下架。
- **中文乱码**：官方脚本输出按本地 ANSI（GBK）解码；如需英文日志可把系统区域设置改为 UTF-8。
