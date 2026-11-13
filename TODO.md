- [ ] 开机 dGPU DP 黑屏（2026-11-06 复现；拔掉 dock 可规避）
  - 已证实 A（RA24 greeter 失败）: boot 324d41aa 有 208 条 amdgpu RA24 + 24 条 kwin
    "Modeset failed"; 旧 sddm-greeter-guard 用 `journalctl -u sddm` 过滤 → 0 匹配,
    因为 PAM 把 sddm-helper-start-wayland 放进 session-c1.scope, 不在 sddm.service
    里 → guard 从未执行恢复。KWin 6.7+ 在 QHash 里随机排 RA24/AR24/AB24; amdgpu 在
    DCN4 拒绝 RA24 (drm/amd#5339, KDE 524476)。
  - 待确认 B（面板输入停在 dock 死输入）: VG273U PRO 同时接 dGPU DP 和 dock HDMI;
    当前 VCP 60 = 0x0f (DisplayPort-1)。拔 dock 后正常 → 面板自动输入选择可能停在
    dock HDMI, iGPU 被 force-off 后就是黑屏 (dGPU 其实正常)。
  - 最小化测试 (2026-11-06, 已部署): 只保留 drm-ignore-dock + DDC pin; 移除 video=
    cmdline、drm-wait-edid、sddm-greeter-guard。greeter 用 cage -s。下次开机观察:
    - cage 在没有 EDID wait 时能否自己起来;
    - drm-ignore-dock 日志里的 "panel: input ..." 读数;
    - 若黑屏, 先抓下面这些再决定是否恢复某一层。
  - 下次复现抓: `journalctl -b -1 -u drm-ignore-dock -u sddm`,
    `ddcutil getvcp 60`, `ls /sys/class/drm/*/status`, `lsusb | grep -i dock`;
    若 dGPU 正常但面板黑, 先看 drm-ignore-dock 日志里的 "panel: input ..."。
  - 2026-11-12 更新: RX 9070 XT 已拆，当天只有核显 + 主板 HDMI，此项暂不适用
    （2026-11-13 已装回，重新适用）。
- [x] Hyprland 0.57 4K60 闪屏（2026-11-06）
  - special/pc_beijing.lua 直接 hl.monitor({ mode=highrr, vrr=1, ... })；
    apply_monitor_scales() 只做 layout（position/scale/reserved），不再写 mode/vrr
    （hl.monitor 的增量为字段级，省略的字段保留原值）。
  - 2026-11-12 dGPU 已拆，面板改接主板 HDMI（HDMI-A-1）。4K60 平时稳定可用数天，
    但 DPMS 深睡唤醒后会亮度起伏/横条纹。当天定位结论：
    - 4K30 稳定；4K40 极微弱；4K50/59.94/60 明显；1440p120/144 稳定。
    - 4K60 自定义 modeline 降到 533MHz 仍脉动；1440p144 在 580MHz 稳定
      → 不是单纯 pixel clock；但 4K60 仍占 HDMI 2.0 线率 99%，链路余量仍是主因。
    - grim 抓合成器输出（亮画面和纯黑各 24 帧）YAVG 纹丝不动
      → 不是 Hyprland/Aquamarine 渲染或 dithering。
    - OSD 稳定、FreeSync 关掉无效、HDR/DCR 都关 → 不是背光 PWM/VRR/HDR/DCR。
    - 只给显示器断电 10 秒（PC 完全不动）脉动消失；模式循环 / HDMI 重探测也能
      恢复 → 故障在合成器之后的 HDMI 输出/接收链路状态，重新训练可恢复；
      但还不能区分 线材 / 端口 / 显示器 RX / APU HDMI TX。
    - 黑色场景最明显，符合高 TMDS 速率 + 黑画面低跳变密度导致 CDR/均衡在边缘：
      4K60 8-bit RGB 线率 17.82/18 Gbps（99%），4K30 ~50%，1440p120 ~83%；
      与“4K60/59.94 明显、4K30/1440p120 稳定”吻合。
    - 2026-11-12 决定：继续用 4K60；复发时手动给显示器断电重连（重新训练链路）。
      线材 / 显示器 RX / APU HDMI TX 仍未分离（没有备用线/口/源可测）；首要嫌疑
      是这根通用 "8K 30A 040" HDMI 线在 99% 带宽下的余量。
    - 4K60 配置：special/pc_beijing.lua 的 HDMI-A-1 profile = 3840x2160@60，
      scale 自动（2x），vrr=0；DP profile 保持 highrr，VRR 于 2026-11-13 关闭
      （4K160 与 4K60 下开 VRR 都会脉动，见 hypr.lua 注释）。
  - 运维坑：只改 VRR 的 reload 不生效 —— CMonitorRule::compare() 不比较 m_vrr，
    ensureMonitorStatus 对 FULL_MATCH 直接跳过、不更新 m_activeMonitorRule，
    随后 ensureVRR 读到的还是旧值。要让 mode/scale 等硬属性先变一次，再 reload。
- [ ] dpms off => on 后 float 窗口会跑到屏幕外面去
  - [ ] 而且必须要切换workspace才能正常输入/互动当前窗口
  - 根因(2026-10-17 调查): Hyprland <=v0.56.2 的 FALLBACK 占位输出状态机缺陷。dpms off 在 0.56
    是完整 disable output+DRM commit, VG273U PRO 深睡拉掉 HPD → DP-2 remove → FALLBACK → on 时
    re-add。恢复时 workspace orphan 状态损坏: float 按 stale monitor 位置平移出屏
    (WorkspacePlacementController::moveWorkspaceToMonitor 的 translate/modulo 分支); 单屏断开时
    focus window/surface/monitor 全被 onDisconnect 清空, 重连路径不补 window focus → 键盘假死,
    切 workspace 强制 focusWindow 才恢复。上游同族: #15800(crash 版), 修复 #15890 已进 main
    (2026-08-24) 但晚于 v0.56.2, 无 release 包含。
  - [x] 配置层 workaround: hyprland.lua `wake_recovery()` — monitor.added 后重试梯子(3s 起
        每 5s 一轮共 8 轮): 拉回屏外 float + 对活动窗口重发 focus 修复 seat 键盘焦点滞留
        (focus 对象在但 seat surface 陈旧 → 键盘假死; FocusState.cpp:155 的短路条件保证
        健康时为 no-op; hyprlock 持锁的轮次跳过重试)。2026-10-17 实测解锁后键盘立即可用;
        熄屏前光标不在输入框的场景未专门测, 日常使用覆盖
  - [ ] 等包含 #15890 的 release(≥0.56.3)发布: 升级 → 人工踩一次 dpms 循环验证 → 移除
        wake_recovery 和 hl.config{debug=...} 两段, 再勾掉本条
- [ ] suspend之后回来会黑屏
  - 根因(2026-10-17 取证, 日志回溯至 9/5 共 77 boots): 三层叠加
    L1 内核: RX 9070 XT (Navi48/DCN4.0.1/SMU 104.80.0) 每次 suspend 进入阶段失败并触发
      amdgpu MODE1 reset(整卡重置, 显示管线被拆) — 38 suspend↔38 MODE1 一一对应, 零运行时
      reset; 跨内核 7.2.3→7.2.6→7.2.9 + 固件 20260810→20260916 均复现 → 上游 amdgpu Navi4x
      S3 问题, 无前置错误日志(SMU 挂起失败的静默恢复路径)
    L2 面板: VG273U PRO 信号消失即深睡拉 HPD(同 TODO#1 已证), suspend 前 dpms 已关 300s,
      面板早已深睡、DP-2 早已移除、Hyprland 早已在 FALLBACK 状态
    L3 compositor: 唤醒后 DP-2 走 remove→FALLBACK→re-add 同一条坏路径(TODO#1 的 #15890
      家族), 叠加 mode1 reset 后内核显示状态重建, 恢复失败时 session 渲染到 headless
      FALLBACK → 系统活着、屏幕黑(所以能盲打重启)
  - 行为证据: 唤醒后数分钟内重启的 boot: -73(4min)/-52(3.6min)/-11(49s, 且该次 suspend 被
    "Wakeup pending" 打断没睡进去)/-10(2min, 唤醒 08:27→关机 08:29→08:31 你注释掉 suspend),
    之后现象绝迹; 9 月多数周期存活 ≥30min(显示有时能自己回来, 疑似 link retrain 竞态)
  - 复发判别法: 黑屏时 SSH/盲切 TTY → cat /sys/class/drm/card1-DP-2/status: disconnected=
    L1/L2(内核/面板), connected= L3(compositor); hyprctl monitors 只有 FALLBACK= L3
  - 修的方向(不急): 内核升级跟 Navi4x S3 修复; 或 suspend 前主动 dpms off 回 DPMS 而非 S3;
    L3 部分随 TODO#1 的 #15890 升级一并解决
- [ ] 让 Hyprland 能够处理窗口 minimize 事件
  - 2026-10-17 调查: 0.56.2 三条路径两条死路(xdg set_minimized / XWayland WM_CHANGE_STATE
    的 requestsMinimize 被丢弃, onUpdateState 只处理 fs/maximize); zwlr_foreign_toplevel 的
    set_minimized 只广播 socket2 事件不执行。main 已合 #16071(2026-09-01): Lua 原生事件
    hl.on("window.minimize", w, state) — 等下个 release 后在 Lua 里做 special-workspace 式
    最小化; 应用自带最小化按钮的路径上游仍未实现
- [x] ~~用Vicinae做launcher~~ 2026-10-17 确认完整集成: MODULES 含 vicinae(module.sh 装
      vicinae-bin + 部署 power-menu.sh); hyprland.lua 有 server 自启/SUPER+SPACE toggle/
      layer blur+no-anim 规则/SUPER+Q 电源菜单; vicinae-server 运行中, dmenu 依赖的
      /usr/local/bin/suspend.sh 由 system 模块提供
- [x] ~~滚轮切换workspace方向需要反过来~~ 2026-10-17: 垂直方向已由 d13e528 修正(下滚=next);
      倾斜滚轮 mouse_left/right 已补绑(m-1/m+1)。注意鼠标需发 REL_HWHEEL(倾斜时应用里能
      横向滚动即满足); 若鼠标倾斜发的是按键码则要改绑 mouse:8/9
- [x] ~~Vicinae需要重做样式~~ 2026-10-17 dev/vicinae: themes/palette-light.toml(palette light
      令牌→vicinae schema), 双槽位强制, Maple Mono 界面字体。坑: 主题扫描在
      ~/.local/share/vicinae/themes(data dir), ID=文件名 stem 非 meta.name
- [x] ~~Vicinae的电源菜单太丑了~~ 2026-10-17 dev/vicinae: extension/power-menu(Raycast 兼容
      List 视图+breeze 图标+confirmAlert), SUPER+Q → vicinae://launch/@john/power-menu/index
      ?toggle=true(入口 ID=@author/目录名:命令名)。power-menu.sh 留作 fallback 未删
- [ ] PC上hypridle不设置suspend
- [ ] 让 hyprland 能够处理窗口 maximize 事件