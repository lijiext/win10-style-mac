# WinFinder · Win10 Style for Mac

**English** | [简体中文](#简体中文)

A Windows 10–style **File Explorer** and **Task Manager** for macOS. It is a standalone app: it does not change Finder or Activity Monitor.

![File Explorer](screenshots/en-fm-view-ribbon.png)

| | |
|---|---|
| ![Quick access](screenshots/en-fm-quick-access.png) | ![Dark mode](screenshots/en-fm-pictures-dark.png) |
| ![Task Manager – CPU](screenshots/en-tm-cpu.png) | ![Task Manager – Disk](screenshots/en-tm-disk-dark.png) |

## On a real Mac

The File Explorer and Task Manager running side by side with other macOS apps (personal details blurred).

Compared with Finder and Activity Monitor (left: this app, right: macOS):

![Comparison with Finder and Activity Monitor](screenshots/desktop-comparison.jpg)

![This PC and drive properties](screenshots/desktop-drive-properties.jpg)
![Task Manager – Processes](screenshots/desktop-task-manager-processes.jpg)
![Task Manager – Performance](screenshots/desktop-task-manager-performance.jpg)

## Features

**File Explorer**
- Ribbon (Home / Share / View), Quick access, This PC, navigation pane, address bar with breadcrumbs, search box, preview and details panes.
- Eight views (extra large icons … details, tiles, content), sort and group by, column resizing.
- Copy, move, rename, delete to the Recycle Bin (the macOS Trash), undo, zip and unzip, new files and folders, Properties dialogs, Folder Options.
- Light, dark, or follow macOS.

**Task Manager** (built into the app)
- Processes, Performance, App history, Startup, Users, Details and Services tabs, plus the “Fewer details” mode.
- Live CPU (overall or per logical processor), memory, disk, network and GPU graphs.
- End task / end process tree, set priority, enable or disable startup items, start and stop services, Run new task.

**Languages**: English and Simplified Chinese. The app follows the macOS language; change it in **View › Language**.

All icons are original drawings in the Windows 10 style. No Microsoft assets are used.

## Install

1. Download `Win10StyleFileManager-*.zip` from [Releases](../../releases/latest) and unzip it.
2. Move **WinFinder.app** to your Applications folder. (In English, Finder shows it as “WinFinder”.)
3. The app is not notarized by Apple, so the first launch is blocked. Open it once, then go to **System Settings › Privacy & Security** and click **Open Anyway**.
   Or run this in Terminal:
   ```bash
   xattr -dr com.apple.quarantine "/Applications/WinFinder.app"
   ```

Requires macOS 13 or later. Runs natively on Apple silicon and Intel Macs.

**Open the Task Manager** with **Ctrl+Shift+Esc** in the File Explorer, from **Window › Task Manager**, or by right-clicking the app's Dock icon.

To show the Recycle Bin, allow the app in **System Settings › Privacy & Security › Full Disk Access**.

## Build from source

Needs the Xcode Command Line Tools (`xcode-select --install`).

```bash
./build.sh            # builds build/WinFinder.app (universal)
./build.sh install    # also copies it to /Applications
```

## Keyboard shortcuts

| File Explorer | |
|---|---|
| F2 | Rename |
| F5 | Refresh |
| F3 / ⌘F | Search |
| F4 / ⌘L | Address bar |
| Space | Quick Look |
| ⌘C / ⌘X / ⌘V | Copy / Cut / Paste (Ctrl works too) |
| ⌘Z | Undo |
| Delete / ⌘⌫ | Move to Recycle Bin |
| ⌥← / ⌥→ / ⌥↑ | Back / Forward / Up |
| ⌘N / ⇧⌘N | New window / New folder |
| ⌥⌘D | Dark mode |

| Task Manager | |
|---|---|
| F5 | Refresh now |
| Ctrl+Tab | Next tab |
| ⌘1–⌘7 | Go to a tab |
| ⌘D | Fewer / more details |
| Delete | End task |

## Limitations (macOS restrictions)

- Without root, macOS does not reveal CPU and memory use of system processes (root or other users), so those cells stay empty.
- Apple silicon does not report a CPU base speed.
- The Startup tab lists LaunchAgents only, and startup impact shows “Not measured”.
- App history covers the apps running now.
- Services are the current user's launchd services.

## License

[MIT](LICENSE). Windows is a trademark of Microsoft Corporation. This project is not affiliated with or endorsed by Microsoft.

---

## 简体中文

在 Mac 上使用 Windows 10 的“文件资源管理器”和“任务管理器”。这是一个独立 App，不会修改访达和活动监视器。

![文件资源管理器](screenshots/fm-details.png)

| | |
|---|---|
| ![此电脑](screenshots/fm-this-pc.png) | ![快速访问（暗色）](screenshots/fm-quick-access-dark.png) |
| ![大图标](screenshots/fm-large-icons.png) | ![详细信息（暗色）](screenshots/fm-details-dark.png) |
| ![文件夹选项](screenshots/fm-folder-options-dark.png) | ![磁盘属性](screenshots/fm-drive-properties.png) |
| ![任务管理器 · 性能](screenshots/tm-performance.png) | ![任务管理器 · 内存（暗色）](screenshots/tm-memory-dark.png) |

### 实际使用截图

文件资源管理器和任务管理器在真实 Mac 桌面上和其他应用一起运行（个人信息已打码）。

和访达、活动监视器对比（左边是本 App，右边是 macOS 自带）：

![和访达、活动监视器对比](screenshots/desktop-comparison.jpg)

![此电脑和磁盘属性](screenshots/desktop-drive-properties.jpg)
![任务管理器 · 进程](screenshots/desktop-task-manager-processes.jpg)
![任务管理器 · 性能](screenshots/desktop-task-manager-performance.jpg)

### 功能

**文件资源管理器**
- 功能区（主页 / 共享 / 查看）、快速访问、此电脑、导航窗格、可点击的地址栏、搜索框、预览窗格和详细信息窗格。
- 八种视图（超大图标 … 详细信息、平铺、内容），支持排序、分组和调整列宽。
- 复制、移动、重命名、删除到回收站（即 macOS 废纸篓）、撤销、压缩和解压、新建文件和文件夹、属性对话框、文件夹选项。
- 亮色 / 暗色 / 跟随系统。

**任务管理器**（内置在 App 里）
- 进程、性能、应用历史记录、启动、用户、详细信息、服务七个标签页，以及“简略信息”模式。
- CPU（总体或每个逻辑处理器）、内存、磁盘、网络、GPU 的实时曲线。
- 结束任务 / 结束进程树、设置优先级、启用或禁用启动项、启动或停止服务、运行新任务。

**语言**：简体中文和英文。默认跟随系统语言，可在菜单栏“查看 › 语言”切换。

所有图标都是原创绘制的 Win10 风格图标，没有使用微软的素材。

### 安装

1. 从 [Releases](../../releases/latest) 下载 `Win10StyleFileManager-*.zip` 并解压。
2. 把 **WinFinder.app** 拖进“应用程序”文件夹。
3. 这个 App 没有经过苹果公证，第一次打开会被拦下：先打开一次，再到 **系统设置 › 隐私与安全性** 里点 **仍要打开**。
   也可以在终端里运行：
   ```bash
   xattr -dr com.apple.quarantine "/Applications/WinFinder.app"
   ```

需要 macOS 13 或更新版本，Apple 芯片和 Intel 芯片的 Mac 都能原生运行。

**打开任务管理器**：在文件管理器里按 **Ctrl+Shift+Esc**，或用菜单“窗口 › 任务管理器”，或右键点程序坞里的图标。

要查看回收站，需要在 **系统设置 › 隐私与安全性 › 完全磁盘访问权限** 里允许本 App。

### 从源码构建

需要 Xcode Command Line Tools（`xcode-select --install`）。

```bash
./build.sh            # 生成 build/WinFinder.app（Universal）
./build.sh install    # 同时复制到 /Applications
```

### macOS 的限制

- 不以 root 运行时，系统进程（root 或其他用户的进程）读不到 CPU 和内存，这些格子会留空。
- Apple 芯片不提供 CPU 主频，“速度”显示为“—”。
- “启动”只列出 LaunchAgents，“启动影响”显示“未计量”。
- “应用历史记录”只统计当前正在运行的应用。
- “服务”是当前用户的 launchd 服务。

### 许可证

[MIT](LICENSE)。Windows 是 Microsoft Corporation 的商标，本项目与微软无关，也未获得微软认可。
