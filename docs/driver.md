# 苹果的 NFC 驱动接口

`Sources/Radio/NFC.h` 里的声明是从 iOS 16.3.1（20D67，iPhone15,2）的系统库反编译得来的，不是公开接口。换系统版本时先对照这里。

| 库 | 用途 |
| --- | --- |
| `/usr/lib/libPN548_API.dylib` | `NFDriver*`：打开芯片、扫描、读写、收发 |
| `/usr/lib/libNFC_Comet.dylib` | `phLibNfc_Mgt_SetCE_ConfigParams`：模拟时的 UID、ATQA、SAK |
| `/usr/lib/libnfshared.dylib` | `NFData*` |

布局由 `NFC.h` 的 `_Static_assert` 固定，写错了编译不过。

## 真机验证

2026-12-26，iPhone 14 Pro，iOS 16.3.1：

- 打开、扫描、模拟的配置都被驱动接受，苹果的日志逐项复述了传入的值。打开约 370 毫秒。
- 正常结束和强制结束两种情况下，系统都会起一个新的、正常运行的 `nfcd`。
- `NFDriverTriggerDelayedWake` 能让芯片自己发一次场信号，但这颗芯片不支持（状态 `0xFF`），所以场的回调只能用读卡器验证。

2026-12-27，同一台手机，用读卡器对照原版 TrollNFC：

- 模拟：读卡器认出手机，选中 NDEF 应用并读完内容。
- 模拟时场的回调照常到来，不需要打开场检测。

下面标了“同 TrollNFC”的值取自原版 TrollNFC 的反编译结果。它用实体标签和读卡器都正常，所以没有把握时以它为准。

看日志：`pymobiledevice3 syslog live --process-name Inlay`

## 接管芯片

1. 芯片平时由 `nfcd` 占用。结束它，再把 launchd 拉起的新进程用 `SIGSTOP` 停住。
2. 归还时结束停住的那个，launchd 会再起一个正常的，Apple Pay 随之恢复。
3. 这些都由 `keeper` 做。用芯片的是它启动的另一个进程，不管那个进程怎样结束，`keeper` 都会做第 2 步。

App 必须是 arm64，不能是 arm64e：驱动用带签名的跳转调用回调，只有在 arm64 进程里才不校验。

## 打开顺序

`NFDriverOpen` → `NFDriverPreventReset(true)` → 两个回调 → `NFDriverLoadStack(0)` → `SetExpressConfig(0)` → `ConfigureReaderModeRFForTransitPartner(0, 3)` → `SetConfiguration`（全空）→ `ConfigureVASPolling(NULL, 0)`

`NFDriverOpen` 的选项要传一个全零的结构，驱动会补上默认值（同 TrollNFC）。传 `NULL` 时不补，扫描间隔就成了 0，而不是 300 毫秒。

返回值不统一：`LoadStack` 和 `RemoteDev*` 返回 0 表示成功，`SetConfiguration`、`RestartDiscovery`、`RemoteDevSend` 返回真表示成功。

**模拟时 `NFMode.express` 必须为假。** 设为真时驱动同样返回成功，但会同时打开场检测（日志里 `emulation=3 field=1 express=1`），芯片就只看有没有场，读卡器完全认不出手机。正常的日志是 `emulation=3 field=0 express=0`（同 TrollNFC），这时 1 号回调仍会报告场的有无。

回调编号：1 场的有无，6 遇到读卡器，11 遇到标签。

## 扫描和读写

- 开始：`ChangeReaderModeDynamicRFSetting([-1], 1)` → `SetPollingConfig(技术, 0x6FF)` → `SetConfiguration(polling 1, host 3)`。
- `CheckNdef` 返回 12 表示不是 NDEF。没格式化过的标签也可能返回 1 或 6，所以检查失败时先格式化再下结论。
- **`FormatNdef` 失败也返回 0。** 格式化后要重新检查。标签可能因此睡着，断开再连接一次才有回应。
- 格式化 MIFARE Classic 要密钥，依次试 5 个（同 TrollNFC）。
- 一张卡支持几种协议，11 号回调的列表里就有几项，UID 相同，句柄不同。要逐个连接，找出有 NDEF 的那个。
- 读取缓冲区最大 `0x8000` 字节。
- 写入后本 App 会读回来比对，不只看返回值。

## 模拟

- `SetCE_ConfigParams` 只能在既不扫描也不模拟时调用。它是异步的：返回 13 表示已受理，49 表示句柄不对。
- 配置共 76 字节。ATQA 低 5 位只能有一位为 1，用 `0x02`（同 TrollNFC）；历史字节最多 48 个。
- **第 73 字节是 RATS 应答里的 TB(1)**，原样写进 NCI 参数 `0x58`：高 4 位是读卡器等待应答的时间（FWI，302 微秒 × 2 的 FWI 次方），低 4 位是第一条指令之前的等待（SFGI）。用 `0x70`，即 39 毫秒（同 TrollNFC）。写成 `0x07` 就只等 0.3 毫秒，手机来不及回答。
- 开始：`SetConfiguration(emulation = 3, host 2, everythingToHost)`。`emulation` 按位：1 是 A 型，2 是 B 型，4 是 F 型。扫描和模拟互斥。
- 能力文件声明一次最多读 `0x54` 字节（同 TrollNFC）。
- 应答不经过主线程，否则要等灵动岛画完。
- 收指令用 `RemoteDevReceiveAsync`。**同步版本等待超过 60 秒会直接 `exit`**，除非先调用 `PreventReset`。
- 异步回调里的 `NFData` 归接收方，用完要 `NFDataRelease`。
- 只认卡号的读卡器选中这张卡就断开，不会触发 6 号回调，驱动只在日志里写 `target lost`（状态 146，来自芯片的 RF Link Loss）。用 `NFLogSetLogger(0, 函数)` 能收到这些日志，参数是级别、格式和内容。
- 停止模拟时，还在等的那次接收会以状态 56 回调一次。这时可能已经换了一张卡，所以事件都带着它所属的任务。

## 状态码

| 值 | 含义 | 值 | 含义 |
| --- | --- | --- | --- |
| 0 | 成功 | 15 | 内容太大 |
| 1 | 协议栈出错 | 18 | 场消失 |
| 5 | 参数不对 | 19 | 不支持 |
| 6 | 标签移开 | 20 | 接收出错 |
| 7 | 收发失败 | 21 | 已释放 |
| 12 | 不是 NDEF | 23 | 读卡器暂停 |
