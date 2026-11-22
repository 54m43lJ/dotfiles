# FAQ / 故障记录

按「现象 → 根因 → 证据 → 处置」记录已经定位的问题。每个条目都留下可复查的日志特征和
命令；排查新问题先查这里，未定位的线索放在 `TODO.md`。

---

## 1. 冷启动后 greeter 黑屏：PCIe 5.0 延长线接触不良，dGPU 掉总线（2026-11-22）

### 环境

- 主板 ASUS ROG STRIX B850-I GAMING WIFI（BIOS 16.81），CPU Ryzen 7 9800X3D
- dGPU：XFX RX 9070 XT（Navi 48，`1002:7550`），经 **PCIe 5.0 x16 延长线**接在
  CPU 的 x16 槽（Root Port `0000:00:01.1`）
- iGPU：Radeon 610M（`1002:13c0`）；`drm-ignore-dock` 在 dGPU 有连接输出时会强制关闭
  iGPU 的全部输出
- 显示器 VG273U PRO：dGPU DP-2 直连 + dock HDMI（iGPU）双路
- 内核 `7.3.5-arch1-1`，Mesa `26.3.1`

### 现象

冷机启动，SDDM greeter（cage + sugar-dark）正常出现，约 6 秒后整屏变黑。
盲打密码无效（认证请求根本没到 SDDM）；按电源键能触发关机，但日志在 93 秒后停在
`Failed unmounting /var/cache`，最后只能长按强制关机。

### 根因

**PCIe 5.0 延长线与显卡/主板之间的接触不良。** dGPU 在 greeter 首次渲染后从
PCIe 总线上消失：

- 链路宽度长期只训练到 **x8**（槽位是 x16，本应 x16）
- 2026-11-13 把显卡重新插回同一根延长线后恶化到 **x1**
- 2026-11-22 冷启动时 x1 链路直接断开，整卡（VGA + HDMI audio 两个 function）不可访问
- 2026-11-22 12:00 延长线两端重新拔插后恢复 **Gen5 x16**，无总线错误

### 链路宽度历史

同一张卡、同一根延长线、同一 BIOS、同一个 Root Port：

| 日期 | 硬件状态 | 训练结果 |
|---|---|---|
| 9/5 – 11/7（109 次启动） | 显卡在延长线上 | 32 GT/s **x8** |
| 11/8 – 11/13 | 显卡拆下，延长线留在主板 | 仅核显 |
| 11/13 – 11/22（8 次启动） | 显卡装回同一根延长线 | 32 GT/s **x1** |
| 11/22 11:21 冷启动 | 同上 | x1 → 掉线 |
| 11/22 12:00 | 延长线两端重插 | 32 GT/s **x16** |

链路宽度由 BIOS/硬件在训练阶段决定，Linux 驱动不会改宽度。因此
**x8 → x1 → 掉线** 只能是物理层的问题。

### 时间线（故障 boot，`journalctl -b f649bdda45654600a6ef569e962d95c6`）

| 时间 | 事件 |
|---|---|
| 11:21:43 | SDDM 用 cage 启动，初始化 `/dev/dri/card1`（amdgpu） |
| 11:21:44 | DP-2 modeset 3840×2160@59.999，greeter 界面出现 |
| 11:21:50 | 首次 `device lost from bus!`；gfx ring timeout 在 greeter 渲染线程 |
| 11:21:54 | GPU 的 HDA function 也不可访问 |
| 11:21:50 起 | 每 4–5 秒重试一次 reset，至关机共 954 条掉线日志，全部 `GPU Recovery Failed: -19` |
| 11:23:05 | 电源键，开始正常关机 |
| 11:24:38 | 最后一条日志 `Failed unmounting /var/cache`，之后强制断电 |

### 关键日志

```
amdgpu 0000:03:00.0: Dumping IP State
amdgpu 0000:03:00.0: device lost from bus!
amdgpu 0000:03:00.0: ring gfx_0.0.0 timeout, signaled seq=50, emitted seq=52
amdgpu 0000:03:00.0: Process sddm-greeter-qt pid 836 thread sddm-greet:cs0 pid 852
amdgpu 0000:03:00.0: GPU Recovery Failed: -19
snd_hda_intel 0000:03:00.1: Unable to change power state from D0 to D3hot, device inaccessible
```

- `device lost from bus!`：读 GPU 的 PCI 配置空间返回 `0xFFFFFFFF`，设备已不在总线上
- `-19`：`-ENODEV`
- 两者同时出现并反复重试，说明是物理链路掉线，不是渲染/驱动 hang

### 为什么判定是延长线，而不是显卡或软件

- 同一张卡、同一根线，只重新拔插两端，就从 x1 变成 x16 —— 卡、驱动、内核都没换
- 9/5–11/7 的 109 次启动全是 x8；重插后是 x16 —— **x8 本身就已经是接触不良**，
  不是 BIOS/配置限制
- 软件不是变量：前一次 9.4 小时会话（11-21 16:07 → 11-22 01:31）用同内核、同 Mesa 正常
- 显示器线材也不是：掉的是整个 PCI 设备（含音频 function），不只是 DP 显示链路

### 证据断点（复发时需要补的）

- Root Port `0000:00:01.1` **没有 AER / DPC 能力**（`lspci -vv` 的能力列表里都没有），
  链路层错误不会产生内核日志
- 本次 journald 报了 `Missed 24 kernel messages`（11:21:52），最早一批消息丢失
- `devcoredump` 只存在于 `/sys/class/drm/card*/device/devcoredump/data`，
  强制断电后不可恢复

### 处置

1. 断电，重新拔插延长线**两端**，确认卡扣锁到位；检查金手指/插槽有无灰尘、划痕
2. 开机确认满速（见下）
3. 若冷启动后再次降为 x8/x1：更换 PCIe 5.0 延长线；临时可把 BIOS 里该槽限制到 Gen4
4. 伴生的关机卡住（`Failed unmounting /var/cache`）是独立问题，见 `TODO.md`

### 判别命令

```bash
# 链路宽度：期望 16
cat /sys/bus/pci/devices/0000:00:01.1/current_link_width
cat /sys/bus/pci/devices/0000:00:01.1/current_link_speed

# 只有链路不满速时内核才会打印这条；没有输出 = 满速
journalctl -b -k | grep "available PCIe bandwidth"

# 本次启动有没有掉总线
journalctl -b -k | grep -c "device lost from bus"
```

健康状态：

```
LnkCap: Speed 32GT/s, Width x16
LnkSta: Speed 32GT/s, Width x16
```

### 与本机其它黑屏问题的区别

- **RA24 greeter 失败**（见 `TODO.md`）：日志是 `Unsupported screen format RA24` +
  `Modeset failed`，GPU 仍在总线上
- **面板输入停在 dock HDMI**（见 `TODO.md`）：dGPU 正常，用 `card1-DP-2` 状态 /
  DDC VCP 60 区分
- **suspend 后黑屏**（见 `TODO.md`）：发生在 S3 唤醒，伴随 amdgpu MODE1 reset
- 本条：`device lost from bus!` + `GPU Recovery Failed: -19`，
  且 `card1` 的 VGA/audio 两个 function 全部不可访问
- `REG_WAIT timeout ... optc401_disable_crtc` 是 DC 寄存器等待超时（显示管线），
  不是总线错误，不要混为一谈

### 复发时先抓这些

```bash
journalctl -b -1 -k > /var/tmp/kernel-prev.log
journalctl -b -1 -u sddm -u drm-ignore-dock > /var/tmp/boot-prev.log
sudo cat /sys/class/drm/card*/device/devcoredump/data > /var/tmp/amdgpu.bin
```

内核参数加 `log_buf_len=8M` 可以降低 amdgpu 刷屏时首批日志被 ring buffer 冲掉的概率。
