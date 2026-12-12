# UupIsoMaker（内部工程名 Slexion UUP Builder）

一个 Qt 6 图形化的 UUP dump 拉取器：搜索官方 UUP 更新集 → 生成官方转换脚本包 → 自动下载并转换为可安装的 Windows ISO。不重造下载器，直接复用 UUP dump 官方 `uup_download_windows.cmd`（abbodi1406 的转换脚本），因此镜像来源、校验和转换逻辑都与 UUP dump 一致。

| 项 | 值 |
|---|---|
| 许可 | **MIT**（见 `LICENSE`） |
| 界面 | Qt 6 Widgets（不使用 Qt Quick / QML） |
| 平台 | 仅 Windows（需要管理员权限） |
| 编译器 | MSVC 2022 |
| 外部依赖 | 仅链接 UUP dump 官方脚本包（运行时下载），无第三方库 |

## 工作流程

1. `api.uupdump.net/listid.php` 搜索可用版本（标题 / 内部版本 / 架构 / 收录时间）。
2. 选择语言与 edition 后，POST `uupdump.net/get.php`（`autodl=2` = 下载并转 ISO）获取官方脚本包 ZIP。
3. 解压到无空格工作目录，以管理员权限执行 `uup_download_windows.cmd`。
   - 脚本自动下载 aria2c、7zr、uup-converter-wimlib。
   - aria2 多线程下载 UUP 文件到 `UUPs/`，官方脚本做 SHA-1 校验。
   - `convert-UUP.cmd` 转换出 ISO。
4. 程序实时显示脚本日志与阶段，完成后定位 ISO 并提供“打开所在文件夹”。

## 构建

要求 Qt 6 MSVC 2022 64-bit、MSVC 2022、CMake、Ninja。

```powershell
.\build.ps1     # 生成 build\SlexionUUPBuilder.exe
.\deploy.ps1    # 组装 dist\ 绿色目录（Qt 运行库 + MSVC 运行库）
```

两个脚本都不含硬编码路径，工具链定位逻辑集中在 `toolchain.ps1`：

```powershell
. .\toolchain.ps1
Resolve-QtKit         # -> C:\Qt\6.12.0\msvc2022_64
Resolve-MsvcToolchain  # -> @{ Msvc = ...; Sdk = 10.0.28000.0 }
```

Qt 的查找顺序：`QT_ROOT_DIR` 环境变量 → 常见安装路径 → 在 `C:\Qt` / `D:\Qt` / `D:\Programs\Qt` / `Z:\Qt` 等目录下递归搜索
`Qt6Config.cmake`。若 Qt 装在别处，设置 `QT_ROOT_DIR` 即可，无需改脚本。

手动构建（不走 PowerShell 脚本）：

```bash
cmake -S . -B build -G Ninja -DCMAKE_BUILD_TYPE=Release -DCMAKE_PREFIX_PATH="<qt>"
cmake --build build
```

## 使用注意

- **管理员权限**：程序清单声明 `requireAdministrator`，因为官方转换脚本需要提权（DISM / 挂载 WIM）。Qt 应用继承该权限后，脚本不会二次弹 UAC，日志也能完整捕获。
- **路径不能含空格**：官方 `uup_download_windows.cmd` 检测到空格会 `pause` 等待，程序已把脚本 stdin 接到空设备避免挂死，但仍请选 `D:\UupWork` 这类无空格路径。
- **磁盘空间**：一个版本通常 10–20 GB（UUP 原文件 + 展开的 WIM + ISO），请留足空间。
- **网络**：微软 CDN 下载可能很慢；官方脚本支持 `all_proxy` 环境变量，如需代理可在启动程序前设置。
- **限流**：UUP dump API 有速率限制，连续搜索会返回 `USER_RATE_LIMITED`，程序会提示等待；按钮已做 8 秒防抖。
- **法律声明**：UUP dump 明确说明所得镜像仅用于评估，微软不提供支持。请自行遵守当地法律与微软许可条款。

## 常见问题

- **日志停在 `Downloading the UUP set`**：正常，这一步下载数 GB，aria2 进度写在同目录 `aria2_download.log`。
- **退出码非 0 且没有 ISO**：看日志末尾；常见原因是网络中断、磁盘空间不足、UUP 文件已被微软下架。
- **中文乱码**：官方脚本输出按本地 ANSI（GBK）解码；如需英文日志可把系统区域设置改为 UTF-8。
