#!/bin/bash
# T3 Gemstone O1 Tracker kurulum betiği
#
# Kullanım (depo klasöründe):
#   ./install.sh                  kur, servisi aç
#   ./install.sh --panel          7" DSI panel overlay'ini de ekle
#   ./install.sh --autologin      ekran konsolu (tty1) şifresiz açılsın
#   ./install.sh --no-opencv      ayrı headless OpenCV'yi kurma
#   ./install.sh --no-service     açılışta otomatik başlatmayı kurma
#
# Root değilseniz betik kendini sudo ile yeniden çalıştırır. Tekrar
# çalıştırmak güvenlidir: kurulu olanı atlar.

set -euo pipefail

PANEL=0
AUTOLOGIN=0
OPENCV=1
SERVICE=1
for arg in "$@"; do
    case "$arg" in
        --panel)      PANEL=1 ;;
        --autologin)  AUTOLOGIN=1 ;;
        --no-opencv)  OPENCV=0 ;;
        --no-service) SERVICE=0 ;;
        -h|--help)    sed -n '2,13p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) echo "Bilinmeyen seçenek: $arg (yardım: $0 --help)"; exit 2 ;;
    esac
done

if [ "$(id -u)" -ne 0 ]; then
    exec sudo -- "$(readlink -f "$0")" "$@"
fi

APP_DIR="$(dirname "$(readlink -f "$0")")"
UENV=/boot/uEnv.txt
SERVICE_FILE=/etc/systemd/system/object-tracker.service
REBOOT_NEEDED=0

info() { echo -e "\033[1;34m==>\033[0m $*"; }
ok()   { echo -e "\033[1;32m  ✓\033[0m $*"; }
warn() { echo -e "\033[1;33m  !\033[0m $*"; }
die()  { echo -e "\033[1;31m  ✗ $*\033[0m"; exit 1; }

# ---------------------------------------------------------------- 0. Ön kontrol
info "Sistem denetleniyor"
. /etc/os-release
if [ "${VERSION_ID:-}" != "24.04" ] && [ "${VERSION_ID:-}" != "22.04" ]; then
    warn "Ubuntu ${VERSION_ID:-?} bulundu; yalnızca 22.04 ve 24.04 üzerinde doğrulandı"
else
    ok "Ubuntu ${VERSION_ID}"
fi
[ -f "$APP_DIR/apps_python/app_edgeai.py" ] || die "Betik depo klasöründe değil: $APP_DIR"
ok "Depo: $APP_DIR"

# ---------------------------------------------------------------- 1. Edge AI paketi
info "Edge AI paketi (t3-gem-o1-edgeai)"
# dpkg -s also succeeds for a half-configured package: the postinst step pip
# installs the TIDL wheels from the internet, and a network drop there leaves
# the package unpacked but its Python runtime missing. Check the real state.
edgeai_state() { dpkg-query -W -f='${Status}' t3-gem-o1-edgeai 2>/dev/null || true; }
# Finish a half-done configuration; the postinst needs the internet, so retry.
edgeai_configure() {
    local i
    for i in 1 2 3; do
        DEBIAN_FRONTEND=noninteractive dpkg --configure -a && return 0
        warn "Paket yapılandırması başarısız (deneme $i/3); internet bekleniyor"
        sleep 10
    done
    return 1
}
case "$(edgeai_state)" in
    "install ok installed")
        ok "Zaten kurulu"
        ;;
    "")
        apt-get update -qq || die "apt-get update başarısız; internet bağlantısını kontrol edin"
        if ! DEBIAN_FRONTEND=noninteractive apt-get install -y t3-gem-o1-edgeai; then
            [ -n "$(edgeai_state)" ] \
                || die "t3-gem-o1-edgeai kurulamadı; kartın T3 Gemstone apt deposunu gördüğünden emin olun"
            edgeai_configure || die "t3-gem-o1-edgeai yapılandırılamadı; internet bağlantısını kontrol edip betiği tekrar çalıştırın"
        fi
        ok "Kuruldu"
        ;;
    *)
        warn "Paket yarım kurulu ($(edgeai_state)); kurulum tamamlanıyor"
        edgeai_configure || die "t3-gem-o1-edgeai yapılandırılamadı; internet bağlantısını kontrol edip betiği tekrar çalıştırın"
        ok "Kurulum tamamlandı"
        ;;
esac
[ "$(edgeai_state)" = "install ok installed" ] || die "t3-gem-o1-edgeai düzgün kurulamadı: $(edgeai_state)"
[ -f /opt/t3-edgeai-env ] || die "/opt/t3-edgeai-env yok; Edge AI paketi eksik kurulmuş"

# ---------------------------------------------------------------- 2. Python paketleri
info "Python paketleri"
# Ubuntu 24.04'teki pip sistem geneline kurulumu engeller (PEP 668) ve bu
# bayrakları ister; 22.04'teki pip 22.0 ise bunları hiç tanımaz.
command -v pip3 >/dev/null || { apt-get install -y python3-pip || die "pip3 kurulamadı"; }
PIP_FLAGS=()
PIP_HELP="$(pip3 install --help 2>/dev/null || true)"
case "$PIP_HELP" in *--break-system-packages*) PIP_FLAGS+=(--break-system-packages) ;; esac
case "$PIP_HELP" in *--root-user-action*) PIP_FLAGS+=(--root-user-action=ignore) ;; esac
if python3 -c 'import norfair' 2>/dev/null; then
    ok "norfair zaten kurulu"
else
    pip3 install "${PIP_FLAGS[@]}" norfair==2.3.0
    ok "norfair kuruldu"
fi
if [ "$OPENCV" -eq 1 ]; then
    if [ -d /opt/tracker-pylibs/cv2 ]; then
        ok "Headless OpenCV zaten kurulu (/opt/tracker-pylibs)"
    else
        pip3 install "${PIP_FLAGS[@]}" --no-deps \
            --target /opt/tracker-pylibs opencv-contrib-python-headless==4.10.0.84
        ok "Headless OpenCV kuruldu (/opt/tracker-pylibs)"
    fi
fi
chmod +x "$APP_DIR/apps_python/app_edgeai.py" "$APP_DIR/start_tracking.sh"

# ---------------------------------------------------------------- 3. Overlay'ler
info "Overlay'ler ($UENV)"
[ -f "$UENV" ] || die "$UENV bulunamadı"
WANT="k3-am67a-t3-gem-o1-csi0-imx219.dtbo k3-am67a-t3-gem-o1-edgeai-apps.dtbo k3-am67a-t3-gem-o1-pwm-epwm1-gpio6-gpio13.dtbo"
[ "$PANEL" -eq 1 ] && WANT="$WANT k3-am67a-t3-gem-o1-dsi-rpi-7inch-panel.dtbo"
grep -q '^overlays=' "$UENV" || echo "overlays=" >> "$UENV"
CURRENT="$(grep -m1 '^overlays=' "$UENV" | cut -d= -f2-)"
# Overlays that claim the servo PWM block (EPWM1) or its pins (GPIO6, GPIO13)
# for something else, e.g. the image's own pwm-epwm1-gpio13: two overlays
# muxing the same pins leave the servo outputs in an undefined state.
KEEP=""
DROP=""
for o in $CURRENT; do
    case " $WANT " in *" $o "*) KEEP="$KEEP $o"; continue ;; esac
    case "$o" in
        *-epwm1-*|*-gpio6-*|*-gpio6.dtbo|*-gpio13-*|*-gpio13.dtbo) DROP="$DROP $o" ;;
        *) KEEP="$KEEP $o" ;;
    esac
done
ADD=""
for o in $WANT; do
    case " $KEEP " in
        *" $o "*) ;;
        *) ADD="$ADD $o" ;;
    esac
done
if [ -n "$ADD$DROP" ]; then
    BAK="$UENV.bak-$(date +%Y%m%d-%H%M%S)"
    cp "$UENV" "$BAK"
    NEW="$(echo "$KEEP$ADD" | sed 's/^ *//')"
    sed -i "0,/^overlays=.*/s##overlays=$NEW#" "$UENV"
    [ -n "$ADD" ] && ok "Eklendi:$ADD"
    [ -n "$DROP" ] && warn "Servo pinleriyle çakıştığı için çıkarıldı:$DROP"
    ok "Yedek: $BAK"
    REBOOT_NEEDED=1
else
    ok "Gerekli overlay'ler zaten var"
fi
case " $CURRENT " in
    *" k3-am67a-t3-gem-o1-dsi-rpi-7inch-panel.dtbo "*)
        [ "$PANEL" -eq 0 ] && warn "Panel overlay'i ekli: panel bağlı değilse HDMI de çalışmaz" ;;
esac

# ---------------------------------------------------------------- 4. Servis
if [ "$SERVICE" -eq 1 ]; then
    info "Açılışta otomatik başlatma (object-tracker.service)"
    sed -e "s#/home/gemstone/t3-gem-o1-tracker#$APP_DIR#g" \
        "$APP_DIR/systemd/object-tracker.service" > "$SERVICE_FILE"
    systemctl daemon-reload
    systemctl enable object-tracker >/dev/null 2>&1
    ok "Servis kuruldu ve etkinleştirildi"
fi
if [ "$AUTOLOGIN" -eq 1 ]; then
    mkdir -p /etc/systemd/system/getty@tty1.service.d
    cp "$APP_DIR/systemd/getty-tty1-autologin.conf" \
        /etc/systemd/system/getty@tty1.service.d/autologin.conf
    systemctl daemon-reload
    ok "tty1 şifresiz giriş açıldı"
fi

# ---------------------------------------------------------------- Bitti
echo
if [ "$REBOOT_NEEDED" -eq 1 ]; then
    echo -e "\033[1;32mKurulum tamam.\033[0m Overlay'ler değişti, kartı yeniden başlatın: sudo reboot"
elif [ "$SERVICE" -eq 1 ]; then
    systemctl restart object-tracker
    echo -e "\033[1;32mKurulum tamam.\033[0m Takip başlatıldı."
else
    echo -e "\033[1;32mKurulum tamam.\033[0m Elle çalıştırmak için README'deki 5. adıma bakın."
fi
if [ "$SERVICE" -eq 1 ]; then
    echo "  Durum : systemctl status object-tracker"
    echo "  Çıktı : sudo journalctl -u object-tracker -f"
fi
