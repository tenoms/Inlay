<p align="center"><img src="docs/media/hero.webp" alt="Inlay：点一下，手机就是那张卡。三台手机分别是桌面上的灵动岛、亮起的卡片和卡片详情" width="100%"></p>

用 iPhone 读、写和模拟 NFC 标签。需要 TrollStore，iOS 16.0 以上。

Inlay 是卡片里由线圈和芯片组成的那片内芯，图标画的就是它。

## 功能

- **用卡**：点一张卡，它就在原位亮起，灵动岛向下展开，用这张卡的颜色显示倒计时和名称。贴近读卡器，读完自动收起；再点一次就结束，没有读卡器时默认 10 秒自动结束，时间可以在设置里改。
- **小组件**：主屏幕和锁屏都能放。点一下就用卡，不打开任何 App，在锁屏上点也会留在锁屏。长按选“编辑小组件”指定卡片，或者选“自动”，按这个时间的习惯挑。
- **扫描**：A 型、B 型、FeliCa、ISO 15693、MIFARE。显示 UID、型号、厂商、内容和芯片内存，可以连续扫描。
- **写入**：写到任意标签、连续写多张、写入并永久锁定、清空。写完会读回来比对。
- **编辑**：链接、文本、Wi‑Fi、名片和自定义内容，卡面颜色或照片（可以选显示哪一部分），长按拖动排序。
- **用卡记录**：每次使用的时间、一天里的习惯，以及读卡器到了哪一步：没有读卡器、靠近了读卡器、读了卡号、读了内容。每张卡默认保留 100 次，存满后覆盖最早的，也可以随时清空。
- **文件**：导出为 `.inlay`，导入 TrollNFC 的 `.tnfc`、Flipper 的 `.nfc` 和裸 NDEF 文件。

<p align="center"><img src="docs/media/island.webp" alt="灵动岛的四种样子：用卡时倒计时、读完打勾、等待标签、读到标签" width="100%"></p>
<p align="center"><img src="docs/media/parts.webp" alt="主屏幕小组件、照片卡面和用卡记录" width="100%"></p>
<p align="center"><sub>画面取自模拟器里运行的 App，小组件由同一份代码画出。卡片、UID 和读卡器都是虚构的。</sub></p>

## 安装

1. 在 [Releases](https://github.com/tenoms/Inlay/releases/latest) 下载 `Inlay.tipa`，用 TrollStore 打开并安装。
2. 打开一次 Inlay，小组件才会出现在系统的小组件列表里。更新后也一样。

## 需要知道的

- 用卡和扫描时，系统的 NFC 服务会暂停，Apple Pay 用不了；结束后自动恢复。
- 模拟的是 UID 和 NDEF 内容，不能复制加密的门禁卡、交通卡或银行卡。
- 读卡器看到的一定是 4 类标签。只认 NTAG 或 MIFARE Classic 的读卡器，可能不接受手机。
- 没解锁时点锁屏上的小组件，会先要求面容或密码。

## 构建

需要 Xcode 命令行工具，以及 `brew install ldid jq`。

```sh
./build.sh              # 跑测试，生成 Inlay.tipa
Tests/run.sh            # 只跑测试
Tests/preview.sh booted # 在模拟器里运行，芯片是模拟，用法见文件开头
```

图标由 `Tools/icon.swift` 画出，芯片和卡面上的是同一个；改过之后按文件开头的命令重新生成。

## 代码

| 目录 | 内容 |
| --- | --- |
| `Sources/Core` | NDEF、4 类标签、芯片识别、文件格式、卡片和当前任务的存放 |
| `Sources/Radio` | 驱动接口、读写和模拟的流程，以及让系统 NFC 服务让路并恢复的 `keeper.c` |
| `Sources/App` | 界面、灵动岛、快捷指令 |
| `Widgets` | 小组件、它的选卡列表，以及接收点按的 `Runner` |
| `Tests` | 测试，以及代替苹果驱动的假芯片 |

一次用卡是这样进行的：App、小组件或快捷指令把任务写进 `job.json`，`keeper` 让 `nfcd` 停下，再启动一个独立进程做事并画出灵动岛。进度写回同一个文件，App 据此点亮卡片。删掉这个文件就是停止。

### 小组件为什么不会打开 App

系统的“快捷指令”小组件内置在桌面里，点按后由没有界面的 `BackgroundShortcutRunner` 执行。第三方不能注册这种内置组件，iOS 16 的普通小组件点按后又只能打开一个网址，所以这里照它的分工来做：

- 小组件属于 `Runner.app`。它装在 Inlay 里面，没有图标，也没有窗口，只在后台收下卡片编号、写下任务。
- 主屏幕：所属程序有图标时，点按后一定会把它打开；没有图标、小组件又带 `com.apple.chrono.open-urls-direct` 权限时，网址会直接交给 `Runner`。
- 锁屏：系统默认先解锁、离开锁屏，再交出点按。所属程序只在后台运行，又在桌面的图标名单里时，才会留在锁屏。名单认的是图标的名字，所以在桌面布局 `IconState.plist` 里加一条以 `Runner` 命名的记录，放在 iPhone 不显示的 `favoriteToday` 列表里，不会多出图标。这样交来的点按没有经过解锁，由 `Runner` 自己请求面容或密码。
- `Shelf.swift` 在 Inlay 启动时登记 `Runner.app`、补上这条记录。所以安装或更新后要打开一次 Inlay，小组件才会出现。

驱动接口的来历见 [docs/driver.md](docs/driver.md)。没有用第三方库：现成的 Swift NDEF 库都已多年没有维护，也没有找到能模拟 4 类标签的。
