# 给 agent 的操作说明

你在替一位用户把这个仓库的效果装到他自己的 Windows 11 电脑上。先读 [README.md](README.md) 了解每一块是什么，再按这里的顺序做。命令都在仓库目录下的 PowerShell 里运行。

## 动手之前先和用户确认

- 这件事会安装 Windhawk。它是一个往 explorer 等系统进程里加载 mod 的工具，安装和写设置都需要管理员权限，过程中会弹出 UAC 提示，由用户自己点。取得明确同意后再开始。
- 问清楚屏幕分辨率、缩放比例、任务栏图标是否居中、是否开启自动隐藏。和 README 里的测试环境不一样时，告诉用户这种情况没有测过。
- 光标那一步是可选的，需要下载第三方文件，下载之前先问。
- 不要自己重启 explorer.exe。确实需要时先问用户，这会关掉他打开的资源管理器窗口。
- 不要下载或运行本仓库和下面写明的来源以外的代码。

## 你可能看不到的东西

- Windhawk 的界面以管理员身份运行，很多桌面自动化工具点不了它。第 2 步请用户自己点。
- 有些截图方式拍不到玻璃后面的模糊，透明的地方在截图里是一块纯色。玻璃看起来对不对，请用户自己看，或者请他发一张截图给你，不要凭自己截的图下结论。

## 步骤

### 0. 检查环境

```powershell
(Get-CimInstance Win32_OperatingSystem).Version
```

需要是 Windows 11。测试环境是 10.0.26100。

### 1. 安装 Windhawk

```powershell
winget install RamenSoftware.Windhawk
```

验证：

```powershell
Test-Path "C:\Program Files\Windhawk\windhawk.exe"
```

### 2. 安装五个商店 mod

请用户打开 Windhawk，在 Explore 里搜索并安装这五个：Windows 11 Taskbar Styler、Taskbar height and icon size、Taskbar Dock Animation、Windows 11 Start Menu Styler、Windows 11 Notification Center Styler。安装时不需要改设置。

验证，每个 mod 应该输出版本号和 `disabled 0`：

```powershell
'windows-11-taskbar-styler','taskbar-icon-size','taskbar-dock-animation','windows-11-start-menu-styler','windows-11-notification-center-styler' | ForEach-Object { $k = "HKLM:\SOFTWARE\Windhawk\Engine\Mods\$_"; if (Test-Path $k) { $p = Get-ItemProperty $k; "$_  version $($p.Version)  disabled $($p.Disabled)" } else { "$_  NOT INSTALLED" } }
```

用户不方便点界面时还有一条路，没有在全新机器上验证过，用之前先说明并取得同意：从官方仓库下载 mod 源码 `https://raw.githubusercontent.com/ramensoftware/windhawk-mods/main/mods/<id>.wh.cpp`，看过内容后用 `install-mod.ps1 -Source <文件>` 安装（不加 `-Local`）。这样安装不会写入 mod 自带的默认设置，缺失的数字会被读成 0。`glass.json` 里为 `taskbar-icon-size` 和 `taskbar-dock-animation` 列全了数值设置，三个 styler 的其余选项没有列。

### 3. 备份，然后写入配置

```powershell
reg export "HKLM\SOFTWARE\Windhawk\Engine\Mods" windhawk-mods-backup.reg
```

```powershell
powershell -ExecutionPolicy Bypass -File .\apply.ps1; $LASTEXITCODE
```

退出码 0 表示五个 mod 都输出了 `applied <id>`。3 表示有 mod 没装，对应一行 `SKIPPED <id>: not installed`，回到第 2 步。1 表示出错，输出里有一行 `ERROR: ...`。改动立即生效，不需要重启任何东西。

验证设置已写入，应该输出 `DockLike`：

```powershell
(Get-ItemProperty "HKLM:\SOFTWARE\Windhawk\Engine\Mods\windows-11-taskbar-styler\Settings").theme
```

验证 mod 已加载。这个文件夹里每个文件的名字以 `<进程 PID>_<mod id>` 结尾，任务栏相关的三个 mod 应该出现在 explorer 的 PID 下：

```powershell
Get-ChildItem "C:\ProgramData\Windhawk\Engine\ModsWritable\mod-status" | Select-Object -ExpandProperty Name
```

然后请用户看一眼：任务栏是不是变成了居中的 Dock 加右侧的托盘药丸，图标有没有被折叠进“…”，开始菜单、搜索和通知中心是不是深色玻璃、白字。

### 4. 安装点击穿透的 mod

```powershell
powershell -ExecutionPolicy Bypass -File .\install-mod.ps1 -Source .\dock-click-through.wh.cpp -Local; $LASTEXITCODE
```

退出码 0 表示装好了，最后一行是 `installed; loaded in PID ...`。2 表示启用后 explorer 退出了，脚本已经把这个 mod 停用，如实告诉用户，不要重试。1 表示其他失败，例如编译错误。

验证，应该看到 `Version 1.1.0` 和 `Disabled 0`：

```powershell
Get-ItemProperty "HKLM:\SOFTWARE\Windhawk\Engine\Mods\local@dock-click-through" | Select-Object Version, Disabled
```

然后请用户试一下：让任务栏弹出来，点 Dock 左右两侧的空白处，点击应该落到后面的窗口上。

### 5. 半透明光标（可选）

1. 取得同意后，从 `https://github.com/ful1e5/Bibata_Cursor/releases` 下载 `Bibata-Modern-Ice-Windows.zip`，解压到一个单独的新文件夹。
2. 压缩包里按尺寸分了几个文件夹，选一个作为 `<src>`。它里面应该有这 17 个文件：`Pointer.cur Help.cur Work.ani Busy.ani Cross.cur Text.cur Handwriting.cur Unavailable.cur Vert.cur Horz.cur Dgn1.cur Dgn2.cur Move.cur Alternate.cur Link.cur Pin.cur Person.cur`。
3. 选一个会长期保留的位置作为 `<dst>`，运行：

```powershell
uv run --with pillow cursor\make_glass.py <src> <dst> --opacity 0.6 --install
```

验证，应该输出 `Bibata Glass`：

```powershell
(Get-ItemProperty "HKCU:\Control Panel\Cursors").'(default)'
```

脚本只支持帧是 PNG 的光标文件。换别的光标主题时，文件名需要和上面那 17 个对上。

## 按用户的屏幕调整

README 的“需要按自己屏幕改的数”列出了和屏幕有关的数值。改 `glass.json`，重新运行 `apply.ps1`，请用户看效果，一次只改一处。常见的情况：

- 图标被折叠进“…”：把 `Taskbar.TaskbarFrame` 的 `Margin` 左右两个数改小。
- Dock 太高或图标太大：改 `taskbar-icon-size` 的三个数，同时保持 `TaskbarHeight - DockTopGap - DockBottomGap` 等于你想要的 Dock 高度。
- 白字在浅色窗口上看不清：`TintColor` 的前两位是不透明度，调大。三个 styler 里各有一个 `Glass` 常量，三处保持一致。

## 出问题时

- explorer 反复退出或任务栏不见了：

```powershell
& "C:\Program Files\Windhawk\windhawk.exe" -safe-mode
```

  安全模式下不加载 mod。然后请用户在 Windhawk 里停用最后装的那个。
- 想回到写入配置之前的样式，在管理员 PowerShell 里：

```powershell
reg import windhawk-mods-backup.reg
```

- 卸载点击穿透的 mod：

```powershell
powershell -ExecutionPolicy Bypass -File .\install-mod.ps1 -Source .\dock-click-through.wh.cpp -Local -Uninstall
```

## 不要做的事

- 不要把 `install-mod.ps1` 用在源码里写着 `@include *` 的 mod 上，启用后它会被加载进每一个进程。
- 不要改 Windhawk 以外的系统设置，比如系统主题和深浅色模式，除非用户要求。
- 没有做过的步骤不要说成做过，没有验证的效果不要说成已经确认。
