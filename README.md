# win11-liquid-glass

用 [Windhawk](https://windhawk.net/) 把 Windows 11 的任务栏改成一条居中的 Dock，再把 Dock、托盘、开始菜单、搜索、通知中心、日历和快速设置统一成同一种深色玻璃。仓库里是全部配置、应用配置的脚本、一个让 Dock 两侧空白处点击穿透的小 mod，以及把光标调成半透明的脚本。

![开始菜单打开时的桌面](figures/overview.jpg)

![通知中心和日历](figures/panels.jpg)

上面两张是照着配置里的数值画出来的示意图，界面尺寸按 Windows 11 实测，壁纸是画的。下面这张是真机截图，拍的是中途的一版：形状和现在一样，图标后来又改小了，玻璃也换成了下文那个更深的配方。右边那块面板是我桌面上另一个小窗，不在本仓库里。更多截图在 [screenshots](screenshots)。

![真机截图：Dock 和托盘，中途的一版](screenshots/03-dock-and-tray.jpg)

如果你想让 agent（Claude Code 之类）替你在自己电脑上装，把这个仓库交给它，让它读 [AGENTS.md](AGENTS.md)。

## 每一块是用什么做的

![各个部件和对应的 mod](figures/parts.jpg)

| 部件 | 用什么做的 |
| --- | --- |
| Dock 和托盘的玻璃、形状、运行指示点 | `windows-11-taskbar-styler`，DockLike 主题加上 [glass.json](glass.json) 里的样式 |
| 图标大小、Dock 高度 | `taskbar-icon-size` |
| 悬停时图标放大 | `taskbar-dock-animation` |
| 开始菜单、搜索 | `windows-11-start-menu-styler` |
| 通知中心、日历、快速设置、弹出通知、右键菜单 | `windows-11-notification-center-styler` |
| Dock 两侧空白处点击穿透 | [dock-click-through.wh.cpp](dock-click-through.wh.cpp)，本仓库自带 |
| 半透明光标 | [cursor/make_glass.py](cursor/make_glass.py) |

前五个是 Windhawk 商店里现成的 mod，本仓库不包含它们的代码，只包含写给它们的设置。

## 我的环境

下面的步骤只在这一套环境上跑通过，其他分辨率、缩放比例、任务栏不自动隐藏的情况都没有测。

- Windows 11 Pro 10.0.26100
- Windhawk 1.7.3
- 主屏 3840×2160，缩放 150%
- 任务栏图标居中，开启自动隐藏

| Windhawk 里的名字 | id | 测试时的版本 |
| --- | --- | --- |
| Windows 11 Taskbar Styler | `windows-11-taskbar-styler` | 1.11.2 |
| Taskbar height and icon size | `taskbar-icon-size` | 1.3.11 |
| Taskbar Dock Animation | `taskbar-dock-animation` | 1.9.2 |
| Windows 11 Start Menu Styler | `windows-11-start-menu-styler` | 1.8 |
| Windows 11 Notification Center Styler | `windows-11-notification-center-styler` | 1.8 |

## 照着做

所有命令都在仓库目录下的 PowerShell 里运行。`apply.ps1` 和 `install-mod.ps1` 会自己申请管理员权限，因为 Windhawk 的设置存在 `HKLM` 下。

**1. 安装 Windhawk**

```powershell
winget install RamenSoftware.Windhawk
```

**2. 在 Windhawk 界面里安装上面表格里的五个 mod**

打开 Windhawk，在 Explore 里按名字搜索，逐个点 Install。安装时不需要改任何设置，下一步会整体写入。

**3. 写入配置**

```powershell
powershell -ExecutionPolicy Bypass -File .\apply.ps1
```

每个 mod 会输出一行 `applied <id>`，改动立即生效，不需要重启 explorer。某个 mod 没装时输出 `SKIPPED <id>: not installed`，脚本以退出码 3 结束，装好后重新运行即可。

**4. 安装点击穿透的 mod**

```powershell
powershell -ExecutionPolicy Bypass -File .\install-mod.ps1 -Source .\dock-click-through.wh.cpp -Local
```

脚本用 Windhawk 自带的编译器编译这个文件，按 Windhawk 界面安装本地 mod 的方式放好，然后观察 explorer 20 秒。explorer 在这期间退出的话，mod 会被自动停用，脚本以退出码 2 结束。

只想确认它能编译、不安装：

```powershell
powershell -ExecutionPolicy Bypass -File .\install-mod.ps1 -Source .\dock-click-through.wh.cpp -Local -CompileOnly
```

**5. 半透明光标（可选）**

光标本体是 [Bibata](https://github.com/ful1e5/Bibata_Cursor)（作者 ful1e5，GPL-3.0），本仓库不分发。从它的 Releases 下载 `Bibata-Modern-Ice-Windows.zip`（我用的是 v2.0.7），解压后选一个尺寸的文件夹作为 `<src>`，150% 缩放下我用的是 Large。需要先装好 [uv](https://docs.astral.sh/uv/)。

```powershell
uv run --with pillow cursor\make_glass.py <src> <dst> --opacity 0.6 --install
```

`<dst>` 是生成的光标存放的位置，需要是一个长期保留的文件夹。`--install` 会把它注册成名为 Bibata Glass 的光标方案并立即启用。

有些程序会把光标换回系统默认的样子。把 `cursor` 文件夹加进 `PATH` 之后，在任意终端里运行 `mouse` 可以重新加载；`mouse watch` 会一直运行并记录每次光标被换掉时前台是哪个程序。

## 玻璃是怎么调出来的

所有面板用的是同一行：

```xml
<WindhawkBlur BlurAmount="4" TintColor="#A6202020" TintSaturation="1.3"/>
```

`TintColor` 的格式是 `#AARRGGBB`，`A6` 表示 65% 不透明，所以这是一层 65% 的 `#202020`。模糊只有 4，后面窗口的形状还在；着色压深，白字在浅色窗口上面也能看清。外面再加一圈 1 像素的描边，顶部 `#8FFFFFFF`，往下 3 像素过渡到 `#33FFFFFF`。

![玻璃的四层，以及前后三版的对比](figures/glass-recipe.png)

前两版被否掉的原因在图里：模糊 18 的那版只像磨砂，浅着色的那版压在白色窗口上看不清字。

## glass.json 怎么读

最外层的键是 mod 的 id。每个 mod 下面：

- `settings` 是这个 mod 的普通选项，名字和 Windhawk 设置页里的一致。
- `theme`、`styleConstants`、`controlStyles` 是三个 styler 的主题、常量和样式列表。`styleConstants` 里定义的名字在样式里用 `$名字` 引用，`Glass` 和 `Rim` 就是这样复用的。

`apply.ps1` 对带 `theme` 的 mod 会先清掉它原有的 `styleConstants` 和 `controlStyles`，再写入文件里的内容。你在这三个 styler 里已经有自己的样式的话，先备份：

```powershell
reg export "HKLM\SOFTWARE\Windhawk\Engine\Mods" windhawk-mods-backup.reg
```

改完 `glass.json` 重新运行 `apply.ps1` 就生效。也可以用 `-Json` 指定另一个文件。

## 需要按自己屏幕改的数

这些数是在 3840×2160、150% 缩放的屏幕上调的。单位是 Windows 的有效像素，150% 缩放下 1 个单位等于 1.5 个物理像素。

- `Taskbar.TaskbarFrame` 的 `Margin=120,0,120,0`。DockLike 主题原本是左右各 250，在窄屏上图标会被折叠进“…”，所以我改小了。
- `taskbar-icon-size` 的 `IconSize` 32、`TaskbarHeight` 70、`TaskbarButtonWidth` 52。
- `DockTopGap=10` 和 `DockBottomGap=6`。任务栏高 70，减掉这两个数，Dock 本身高 54。
- 圆角：Dock 20，托盘 19（托盘高 38），开始菜单、搜索和右侧面板 28。
- `taskbar-dock-animation` 的 `MaxScale` 125、`EffectRadius` 110、`SpacingFactor` 20。

## 已知问题和没做成的

- Dock 的玻璃偶尔会在顶部留下一条白带，出现在它后面的窗口刚关掉的时候，任务栏隐藏再弹出就恢复（[截图](screenshots/07-white-band.png)）。原因没有查清。`dock-click-through` 里顺带做了一个对策：任务栏后面放一个几乎看不见的窗口，每 100 毫秒重画一次。加上之后白带没有再出现。
- 点击穿透只处理主屏的任务栏，副屏没有做。它按任务栏中线推算 Dock 的右边界，所以任务栏图标需要居中。
- 没有边缘折射。`WindhawkBlur` 只能做模糊、着色和饱和度，所以这是深色玻璃，和 macOS 那种带折射的液态玻璃还有差距。
- 文件资源管理器的窗口试过，没有保留。
- 这些面板的文字被 `RequestedTheme=2` 固定成白色，系统切到浅色模式时也一样，因为玻璃本身是深色的。
- 运行指示点是图标下面的小圆点，放在最前的应用换成一条白色短线。
- 任务栏按钮闪烁提醒时的整块橙色底被去掉了，改成图标右上角的一个红点，有提醒时图标下面的指示点不会同时显示。红点的位置是 `TranslateTransform X="13" Y="-31"`，按 32 的图标算的，改了图标大小需要一起改。
- 应用多到任务栏放不下时，系统会在最近使用的应用和「…」按钮旁边画分隔线，这几条线被隐藏了。
- 搜索框下面的内容是一个网页，颜色跟随系统主题，不受 `RequestedTheme=2` 控制。`glass.json` 里给 `windows-11-start-menu-styler` 写了一段 `webContentCustomJs`，把页面上的 `lightTheme` 换成 `darkTheme`，让它在浅色模式下也用深色样式。浅色模式下实际看过，文字是白色的。
- 开始菜单和搜索面板顶部的搜索框，底色不受 `RequestedTheme=2` 控制，浅色模式下是白底白字，所以单独设成了深色半透明底。
- `install-mod.ps1` 不会写入 mod 自带的默认设置（Windhawk 界面安装时会写）。它在这里只用来装 `dock-click-through`，这个 mod 没有设置项，所以不受影响。

![只换样式时整条任务栏都在接点击，加上 mod 之后只剩 Dock 和托盘](figures/click-through.png)

## 还原

在 Windhawk 里停用或卸载这几个 mod，界面会立刻回到原样。点击穿透的 mod 用脚本卸载：

```powershell
powershell -ExecutionPolicy Bypass -File .\install-mod.ps1 -Source .\dock-click-through.wh.cpp -Local -Uninstall
```

explorer 因为某个 mod 起不来时，用安全模式启动 Windhawk，它不会加载任何 mod：

```powershell
& "C:\Program Files\Windhawk\windhawk.exe" -safe-mode
```

光标在“设置 > 蓝牙和其他设备 > 鼠标 > 其他鼠标设置 > 指针”里选回原来的方案。

## 致谢和许可

- [Windhawk](https://windhawk.net/) 和其中四个 mod 的作者是 [m417z](https://github.com/m417z)。
- Taskbar Dock Animation 的作者是 [Ph0en1x-dev](https://github.com/Ph0en1x-dev)。
- [DockLike 主题](https://github.com/ramensoftware/windows-11-taskbar-styling-guide/blob/main/Themes/DockLike/README.md)来自 Windows 11 taskbar styling guide。
- 光标是 [Bibata](https://github.com/ful1e5/Bibata_Cursor)，作者 ful1e5，GPL-3.0。

以上这些的代码和文件都不在本仓库里。本仓库自己的文件按 [MIT](LICENSE) 许可。
