-- Dock display path (the VG273U PRO is wired twice: dGPU direct and HP dock
-- HDMI on the APU's USB-C DP alt-mode).
--
-- Deliberately nothing to disable here: connector ids come from a kernel-global
-- per-type IDA handed out in creation order ("DP-4" = 4th DP connector
-- registered by any driver this boot), so `output = "DP-4", disabled` style
-- rules are exactly what silently rots — DP-5/DP-3 became DP-4/DP-2 between
-- kernel 7.2.3 and 7.2.6 and the old rule stopped matching.
--
-- The block lives in userspace instead:
--   * drm-ignore-dock.service (matched by GPU PCI id) force-offs every
--     connector of the APU — and re-enables them when no dGPU display is
--     present, so the iGPU still works as a rescue console;
--   * the same service pins the panel input back to dGPU DisplayPort-1
--     with DDC/CI, in case its auto input-select latched onto the dock HDMI.

-- VRR is off on both links (2026-11-13). On the dGPU DP link the panel
-- pulses in brightness with VRR on -- both at 4K160 (HBR3 + DSC) and at
-- 4K60 "preferred" (HBR2, no DSC) -- and is quiet with VRR off at the same
-- mode. Those two modes share no bandwidth/DSC/refresh property, so this is
-- not the link-margin fault described below for HDMI-A-1; it points at
-- adaptive-sync itself (compositor / driver / panel not yet separated).
-- Turned off temporarily.
--
-- Verifying VRR: `hyprctl monitors -j` reports the applied m_vrrActive, not
-- the rule. A vrr-only change never lands -- CMonitorRule::compare() does
-- not look at m_vrr, so the rule is a FULL_MATCH and the apply is skipped;
-- something hard (mode/scale) must change in the same reload. See TODO.md.
--
-- Current output is the motherboard HDMI (HDMI-A-1). Daily mode is 4K60.
-- After a DPMS wake from monitor deep sleep the HDMI link/receiver can
-- re-lock badly: brightness pulsing / stripes, worst on black content (low
-- TMDS transition density). This happens after the compositor (captured
-- frames stay constant). Power-cycling the monitor re-trains the link and
-- clears it; mode cycles / connector re-probes also clear it sometimes.
-- The fault is in the 4K60 link itself: 8-bit RGB uses 17.82 of HDMI 2.0's
-- 18 Gbps (99%). Cable / monitor RX / APU HDMI TX were not separated (no
-- spare cable, port or source to test). Keep using 4K60; on recurrence,
-- power-cycle the monitor. VRR is off here too: it never changed the HDMI
-- flicker, and it is what causes the DP-link pulsing (see above).
--
-- The panel is wired twice (dGPU DP and dock HDMI) and both links report
-- the same EDID description. A desc: rule cannot tell them apart, and a
-- bare DP-2 rule can outlive a different monitor on that port.
--
-- monitor_control supports three modes, in this priority:
--   dual (connector + description) > connector-only > description-only
-- Use only connector to target a port regardless of panel; use only
-- description to target a panel regardless of port.  These two entries use
-- the dual mode because the same panel appears on two links.
--
-- Description values are the "description" field from
-- `hyprctl monitors -j` (Hyprland's short description).  scale is normally
-- omitted: monitor_control infers it from the target mode / available modes
-- (4K -> 2x, <=1080p -> 1x).
local monitor_control = require("monitor_control")

monitor_control.define({
    {
        connector   = "DP-2",
        description = "HKC OVERSEAS LIMITED VG273U PRO 0000000000001",
        mode        = "highrr",
        position    = "auto",
        reserved    = { top = -5 },
        vrr         = 0,
    },
    {
        -- HDMI-A-1: the dGPU's HDMI while the dGPU is present, the
        -- motherboard HDMI when it is out (kernel-global per-type IDA names
        -- them the same). Daily 4K60; a DPMS wake can leave that link
        -- flickering until the monitor is power-cycled (see above).
        connector   = "HDMI-A-1",
        description = "HKC OVERSEAS LIMITED VG273U PRO 0000000000001",
        mode        = "3840x2160@60",
        position    = "auto",
        reserved    = { top = -5 },
        vrr         = 0,
    },
})
