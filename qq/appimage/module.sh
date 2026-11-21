#!/bin/bash
# QQ official AppImage installed to /opt/qq.
# Selected by the qq module (AUR vs AppImage) — or install directly.
# Re-running this module re-downloads the AppImage, which is the update path.

install_module() {
    log "Installing QQ (official AppImage)..."
    local DEST=/opt/qq/QQ.AppImage
    local CONFIG=https://qq-web.cdn-go.cn/im.qq.com_new/latest/rainbow/pcConfig.json
    local SIGN=https://im.qq.com/http2rpc/gotrpc/noauth/trpc.qqntv2.urlsign.UrlSign/GetSign

    # AppImage runtime needs FUSE2
    pac_ins fuse2

    # There is no stable link: pcConfig.json carries signed, versioned URLs
    # (currently e.g. QQ_3.2.35_261103_x86_64_01.AppImage), so read it each
    # run and pick the AppImage matching this machine.
    local arch_key=x64DownloadUrl
    case "$(uname -m)" in
        aarch64|arm64) arch_key=armDownloadUrl ;;
    esac
    local cfg
    cfg=$(curl -fsSL "$CONFIG") || { err "Failed to fetch QQ download config."; return 1; }
    cfg=${cfg//[[:space:]]/}
    local URL
    URL=$(sed -n "s/.*\"$arch_key\":{[^}]*\"appimage\":\"\([^\"]*\)\".*/\1/p" <<<"$cfg")
    [[ -n "$URL" ]] || { err "Failed to resolve QQ AppImage URL."; return 1; }

    # qqdl.gtimg.cn rejects unsigned requests with 403. The download page
    # asks this endpoint for a signed URL before handing it to the browser.
    local signed
    signed=$(curl -fsSL "$SIGN" \
        -H 'Content-Type: application/json' \
        -H 'x-oidb: {"uint32_command":"0x9b8e","uint32_service_type":1}' \
        --data-raw "{\"url\":\"$URL\"}" \
        | sed -n 's/.*"url":"\([^"]*\)".*/\1/p' | sed 's#\\/#/#g')
    [[ -n "$signed" ]] || warn "QQ download URL signing failed; trying the unsigned URL."
    URL=${signed:-$URL}

    sudo mkdir -p /opt/qq
    sudo curl -fL --retry 3 -o "$DEST" "$URL" || { err "QQ AppImage download failed."; return 1; }
    sudo chmod +x "$DEST"

    # Desktop entry; QQ is Electron-based, so use the native Wayland backend
    # and Chromium's Wayland IME support plus fcitx env for input.
    sudo mkdir -p /usr/local/share/applications
    sudo tee /usr/local/share/applications/qq-appimage.desktop >/dev/null <<'EOF'
[Desktop Entry]
Type=Application
Name=QQ (AppImage)
Exec=env QT_IM_MODULE=fcitx XMODIFIERS=@im=fcitx /opt/qq/QQ.AppImage --no-sandbox --enable-features=UseOzonePlatform --ozone-platform=wayland --enable-wayland-ime %U
Icon=qq
StartupWMClass=QQ
Terminal=false
Categories=Network;InstantMessaging;
EOF

    # Best-effort icon extraction for the desktop entry. The AppImage ships
    # qq.png as a symlink into usr/share/icons/hicolor, so extract the target.
    local tmp; tmp=$(mktemp -d)
    if (cd "$tmp" && "$DEST" --appimage-extract 'usr/share/icons/hicolor/*/apps/qq.png' >/dev/null 2>&1); then
        local icon
        icon=$(find "$tmp/squashfs-root" -path '*hicolor*' -name 'qq.png' | head -1)
        if [[ -n "$icon" ]]; then
            sudo mkdir -p /usr/local/share/pixmaps
            sudo cp "$icon" /usr/local/share/pixmaps/qq.png
        fi
    fi
    rm -rf "$tmp"

    log "QQ configured. Re-run this module to update."
}
