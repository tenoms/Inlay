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
- 芯片接受模拟和场检测同时打开（`emulation=1 field=1 express=1`）。
- `NFDriverTriggerDelayedWake` 能让芯片自己发一次场信号，但这颗芯片不支持（状态 `0xFF`），所以场的回调只能用读卡器验证。
- 还没有用实体标签和读卡器验证读写、收发和场的回调。

看日志：`pymobiledevice3 syslog live --process-name Inlay`

## 接管芯片

1. 芯片平时由 `nfcd` 占用。结束它，再把 launchd 拉起的新进程用 `SIGSTOP` 停住。
2. 归还时结束停住的那个，launchd 会再起一个正常的，Apple Pay 随之恢复。
3. 这些都由 `keeper` 做。用芯片的是它启动的另一个进程，不管那个进程怎样结束，`keeper` 都会做第 2 步。

App 必须是 arm64，不能是 arm64e：驱动用带签名的跳转调用回调，只有在 arm64 进程里才不校验。

## 打开顺序

`NFDriverOpen` → `NFDriverPreventReset(true)` → 两个回调 → `NFDriverLoadStack(0)` → `SetExpressConfig(0)` → `ConfigureReaderModeRFForTransitPartner(0, 3)` → `SetConfiguration`（全空）→ `ConfigureVASPolling(NULL, 0)`

返回值不统一：`LoadStack` 和 `RemoteDev*` 返回 0 表示成功，`SetConfiguration`、`RestartDiscovery`、`RemoteDevSend` 返回真表示成功。

模拟时驱动默认会关掉场检测（日志里 `wantsFieldDetect=0`），收不到 1 号回调。把 `NFMode.express` 设为真就能同时打开，前提是 `SetExpressConfig(0)`，否则会真的启用快捷卡。

回调编号：1 场的有无，6 遇到读卡器，11 遇到标签。

## 扫描和读写

- 开始：`ChangeReaderModeDynamicRFSetting([-1], 1)` → `SetPollingConfig(技术, 0x6FF)` → `SetConfiguration(polling 1, host 3)`。
- `CheckNdef` 返回 12 表示不是 NDEF。
- **`FormatNdef` 失败也返回 0。** 格式化后要重新检查。
- 读取缓冲区最大 `0x8000` 字节。
- 写入后本 App 会读回来比对，不只看返回值。

## 模拟

- `SetCE_ConfigParams` 只能在既不扫描也不模拟时调用。它是异步的：返回 13 表示已受理，49 表示句柄不对。
- 配置共 76 字节。ATQA 低 5 位只能有一位为 1，苹果用 `0x02`；历史字节最多 48 个。
- 开始：`SetConfiguration(emulation = A 型, host 2, everythingToHost)`。扫描和模拟互斥。
- 收指令用 `RemoteDevReceiveAsync`。**同步版本等待超过 60 秒会直接 `exit`**，除非先调用 `PreventReset`。
- 异步回调里的 `NFData` 归接收方，用完要 `NFDataRelease`。

## 状态码

| 值 | 含义 | 值 | 含义 |
| --- | --- | --- | --- |
| 0 | 成功 | 15 | 内容太大 |
| 1 | 协议栈出错 | 18 | 场消失 |
| 5 | 参数不对 | 19 | 不支持 |
| 6 | 标签移开 | 20 | 接收出错 |
| 7 | 收发失败 | 21 | 已释放 |
| 12 | 不是 NDEF | 23 | 读卡器暂停 |
