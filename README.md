<p align="center">
    <picture>
        <source media="(prefers-color-scheme: dark)" srcset="docs/logo-dark.png" width="40%" />
        <source media="(prefers-color-scheme: light)" srcset="docs/logo-light.png" width="40%" />
        <img alt="T3 Gemstone" src="docs/logo-light.png" width="40%" />
    </picture>
</p>

# T3 Gemstone O1 Object Tracker

T3 Gemstone O1 üzerinde donanım hızlandırmalı yüz tespiti, kalıcı kimlikli
takip ve kamerayı pan/tilt servolarla hedefe çeviren kontrol döngüsü.

 [![T3 Vakfı](./docs/t3-foundation.svg)](https://www.t3vakfi.org/tr) [![Dokümantasyon](https://img.shields.io/badge/Dokümantasyon-gray?style=flat&logo=Mintlify)](https://docs.t3gemstone.org/tr/introduction) [![Kart](https://img.shields.io/badge/Kart-T3_Gemstone_O1-0b7285?style=flat)](https://docs.t3gemstone.org/tr/boards/o1) [![SoC](https://img.shields.io/badge/SoC-TI_AM67A_·_J722S-d9480f?style=flat&logo=texasinstruments&logoColor=white)](https://www.ti.com/product/AM67A) [![Processor SDK](https://img.shields.io/badge/Processor_SDK-11__00__00-5f3dc4?style=flat)](https://www.ti.com/tool/PROCESSOR-SDK-AM67A) [![Python](https://img.shields.io/badge/Python-3.10_·_3.12-3776ab?style=flat&logo=python&logoColor=white)](https://www.python.org/) [![Tespit](https://img.shields.io/badge/Tespit-C7x_MMA_·_TIDL-2b8a3e?style=flat)](https://software-dl.ti.com/jacinto7/esd/processor-sdk-rtos-jacinto7/latest/exports/docs/c7x-mma-tidl/ti_dl/docs/user_guide_html/index.html) [![Performans](https://img.shields.io/badge/Performans-10_FPS_·_tek_C7x-2b8a3e?style=flat)](#performans) [![Takip](https://img.shields.io/badge/Takip-Norfair_2.3-1864ab?style=flat)](https://github.com/tryolabs/norfair) [![Lisans](https://img.shields.io/badge/Lisans-NOTICE_dosyasına_bakın-868e96?style=flat)](NOTICE)

**Türkçe** · [English](README_en.md)

<p align="center">
    <img src="docs/demo.gif" width="720" alt="On saniye boyunca kimliği değişmeden tek kilitte tutulan kaykaycı">
</p>

<p align="center"><sub><code>lock</code> modunda demo videosu.</sub></p>

---

## İçindekiler

| Bölüm | İçerik |
|---|---|
| [Nasıl Çalışır?](#nasıl-çalışır) | Akış, donanım dağılımı ve üretilen çıktı |
| [Öne Çıkanlar](#öne-çıkanlar) | Yetenek özeti |
| [Takip Algoritması](#takip-algoritması) | `lock` ve `multi` modlarının davranışı |
| [Donanım Bağlantıları](#donanım-bağlantıları) | Kamera, ekran ve servo pinleri, besleme, overlay'ler |
| [Hızlı Başlangıç](#hızlı-başlangıç) | Kurulum, çalıştırma, izleme ve otomatik başlatma |
| [Yapılandırma](#yapılandırma) | `configs/tracking.yaml` ayarları |
| [Koordinat Çıktısı](#koordinat-çıktısı) | `dx` ve `dy` hesabı, koddan okuma |
| [Durum Rozeti](#durum-rozeti) | Ekrandaki durum göstergesi |
| [Performans](#performans) | Ölçüm sonuçları |
| [Sorun Giderme](#sorun-giderme) | Sık karşılaşılan hatalar |
| [Depo Yapısı](#depo-yapısı) | Dosya düzeni |
| [Lisans](#lisans) | Kullanım ve dağıtım koşulları |

---

## Nasıl Çalışır?

```mermaid
flowchart LR
    CAM["IMX219<br/>1920×1080 Bayer"]:::hw
    ISP["tiovxisp<br/><i>VPAC / ISP</i>"]:::hw
    MS["tiovxmultiscaler"]:::hw
    DRAW["Çizim karesi<br/>1280×720 RGB"]:::buf
    TIDL["YOLOX-s-lite yüz<br/><b>TIDL / C7x-MMA</b>"]:::accel
    NF["Norfair takip<br/><i>A53</i>"]:::cpu
    COORD["dx · dy · id · age"]:::out
    SERVO["Pan/tilt servo<br/><i>EPWM1</i>"]:::out
    VIEW["HDMI · DSI panel<br/>tarayıcı :8080"]:::out
    ENC["v4l2h264enc<br/><i>Wave5 donanım</i>"]:::hw
    NET["RTP / UDP → izleyici"]:::out

    CAM --> ISP --> MS
    MS -->|1280×720| DRAW
    MS -->|640×640| TIDL
    TIDL --> NF
    DRAW --> NF
    NF --> COORD --> SERVO
    NF --> VIEW
    NF --> ENC --> NET

    classDef hw fill:#0b7285,stroke:#0b7285,color:#fff
    classDef accel fill:#2b8a3e,stroke:#2b8a3e,color:#fff
    classDef cpu fill:#5f3dc4,stroke:#5f3dc4,color:#fff
    classDef buf fill:#495057,stroke:#495057,color:#fff
    classDef out fill:#d9480f,stroke:#d9480f,color:#fff
```

Kameradan gelen her kare C7x hızlandırıcısında yüz tespitinden geçer. Tespit
edilen kutular kareler arasında eşleştirilir ve her yüz kalıcı bir kimlik
alır. Uygulama kilitlendiği hedefin kare merkezine göre normalize sapmasını
`dx` ve `dy` olarak hesaplar. Hedef merkezdeyken değer `0.0`, sağ kenardayken
`+1.0`, sol kenardayken `-1.0` olur.

Bu sapma pan/tilt servo döngüsünün hata sinyalidir. Uygulama servoları kendisi
sürer ve hedefi kadrajın ortasında tutar. Hedef kaybolursa kısa bir beklemeden
sonra yatay eksende arama taraması yapar.

İşaretlenmiş görüntü aynı anda üç yere gider: karta bağlı HDMI ekran ve DSI
panel, tarayıcı (`http://<kart>:8080/`) ve ağ üzerinden H.264 RTP yayını.

> Bu depo Texas Instruments firmasının
> [`edgeai-gst-apps`](https://github.com/TexasInstruments/edgeai-gst-apps)
> uygulamasından türetilmiştir. Takip mantığı
> [`edgeai-gst-apps-people-tracking`](https://github.com/TexasInstruments-Sandbox/edgeai-gst-apps-people-tracking)
> forkundan uyarlanmıştır. Lisans durumu için [NOTICE](NOTICE) dosyasını okuyun.

---

## Öne Çıkanlar

| Yetenek | Açıklama |
|---|---|
| **Kalıcı kimlik** | Norfair kütüphanesi kutuları IoU ve Kalman süzgeciyle eşleştirir. Nesne kadrajda kaldığı sürece kimliği değişmez. |
| **Hedef kilidi** | Uygulama tek hedefe kilitlenir. Kimlik değişse bile kilit kopmaz, kontrolcü hedefini kaybetmez. |
| **Yüz takibi** | Varsayılan model WIDER FACE ile eğitilmiş YOLOX-s-lite'tır ve tek sınıf (`face`) tanır. COCO modeline dönülürse 80 sınıftan herhangi biri (`person`, `car`, `dog`...) adıyla seçilebilir. |
| **Pan/tilt servo** | Donanım PWM'i (EPWM1) ile titreşimsiz sürüş. Ölü bölge, hız ileri beslemesi ve kare hızından bağımsız adım. Hedef kaybolunca dur-kalk arama taraması |
| **Yerel ekran** | HDMI ve DSI panel KMS üzerinden her biri kendi çözünürlüğünde çalışır. HDMI'da sağ üstte FPS ile A53 ve C7x yükü gösterilir. |
| **Tarayıcı arayüzü** | `http://<kart>:8080/` adresinde canlı görüntü ve uzaktan kontrol: manuel yön, otomatik/manuel mod, servo durdurma, görüntü stili. Ek yazılım gerekmez. |
| **Dokunmatik panel** | Panelde bir yüze dokunmak ona kilitler. Yön tuşları, mod ve görüntü stili düğmeleri ekranda çizilir. |
| **Konum çıktısı** | Çözünürlükten bağımsız `dx` ve `dy` değerleri, ayrıca `bbox`, `cx`, `cy`, `age` alanları |
| **Donanım hızlandırma** | Tespit C7x üzerinde, görüntü işleme ve ölçekleme VPAC üzerinde, H.264 kodlama Wave5 üzerinde çalışır. A53 çekirdekleri takip, çizim ve servo döngüsünü yürütür. |
| **Düşük gecikme yayını** | Ham RTP yayını, jitter tamponu kapalı. MPEG-TS konteyneri ve oynatıcı tamponu devre dışı |
| **Ekranda durum rozeti** | Hedef aranıyor mu, kilitli mi, hangi kimliğe kilitli. Tek bakışta görülür |

---

## Takip Algoritması

Mod, `configs/tracking.yaml` dosyasındaki tek satırla seçilir: `track_mode: lock`

```mermaid
stateDiagram-v2
    [*] --> SEARCHING
    SEARCHING --> LOCKED: Hedef bulundu
    LOCKED --> SEARCHING: Hedef kayboldu

    note right of SEARCHING
        Aday, lock_policy ayarına göre seçilir
    end note

    note right of LOCKED
        Kimlik değişirse kilit kopmaz.
        Hedef, son bilinen konuma en yakın tespitten devralınır.
        Kayıp nesneler için (hit_counter_max) kadar kare beklenir.
    end note
```

| Mod | Davranış |
|---|---|
| **`lock`** | Uygulama tek hedefe kilitlenir ve yalnızca onu bildirir. Kimlik ölürse hedef, son bilinen konuma en yakın tespitten devralınır. |
| **`multi`** | Kilit yoktur. Her nesneye ayrı kimlik verilir ve hepsinin koordinatı basılır. |

---

## Donanım Bağlantıları

Kamera, ekran ve servolar aynı karta bağlanır. Başka bir bilgisayar ya da ağ
bağlantısı gerekmez.

| Parça | Kart üzerindeki yeri | Not |
|---|---|---|
| IMX219 kamera | **CSI0** konnektörü | Şerit kablonun temas yüzü konnektörün kontaklarına bakmalı. Kart açıkken takıp çıkarmayın. |
| DSI panel (isteğe bağlı) | **DSI** konnektörü | RPi uyumlu 800 × 480 panel. Dokunmatik ve arka ışık denetleyicisi I2C 3, adres `0x45` |
| HDMI ekran (isteğe bağlı) | **HDMI** çıkışı | Panelle aynı anda, kendi çözünürlüğünde çalışır |
| Pan servosu (yatay) | **Pin 31**, GPIO6 | EPWM1 kanal 0 (`23010000.pwm`) |
| Tilt servosu (dikey) | **Pin 33**, GPIO13 | EPWM1 kanal 1 (`23010000.pwm`) |
| Servo beslemesi | **Pin 2 / 4** (5V), **pin 6** (GND) ya da harici 5V | Ayrıntılar aşağıda |
| Kart beslemesi | USB-C | Bilgisayara bağlanırsa aynı kablo `192.168.7.2` ağını da açar |

### Servo Bağlantısı

```
             40 pinli başlık (Raspberry Pi uyumlu pin numaraları)

                         3V3  (1) (2)  5V   ◄── servo + (kırmızı)
                              (3) (4)  5V
                              (5) (6)  GND  ◄── servo - (kahverengi/siyah)
                                 ...
                              (29)(30) GND
  pan sinyali (turuncu) ──► GPIO6  (31)(32)
  tilt sinyali (turuncu) ─► GPIO13 (33)(34) GND
                                 ...
```

| Servo kablosu | Pan servosu | Tilt servosu |
|---|---|---|
| Sinyal (turuncu/sarı) | Pin 31 (GPIO6) | Pin 33 (GPIO13) |
| + (kırmızı) | 5V | 5V |
| - (kahverengi/siyah) | GND | GND |

Sinyal 50 Hz PWM'dir. Darbe genişliği 500–2500 µs arasında değişir; 1500 µs
orta konumdur (±90°). 3,3 V sinyal seviyesi SG90/MG90S gibi yaygın servolarda genellikle
dönüştürücü gerektirmez.

> [!WARNING]
> İki servo hareket ederken çektikleri akım karttan beslenirse kart rastgele
> yeniden başlayabilir. Bu özellikle kart bilgisayarın USB portundan
> besleniyorsa olur. Servoları harici bir 5 V / 2 A kaynaktan besleyin ve bu
> kaynağın GND'sini kartın GND'sine (örneğin pin 6 ya da 34) bağlayın.
> Ortak toprak olmazsa servolar titrer ya da hiç dönmez.

Kanal ve yön ayarları `configs/tracking.yaml` içindedir: `servo_pan_pwm_channel`,
`servo_tilt_pwm_channel`, `servo_pan_invert`, `servo_tilt_invert`. Servolar
bağlı değilken takibi denemek için `servo_backend: none` kullanın.

### Overlay'ler

Kamera, hızlandırıcı ve servo PWM'i için `/boot/uEnv.txt` dosyasındaki
`overlays=` satırında şu üç öğe bulunmalıdır. `install.sh` eksik olanları
kendisi ekler.

```text
overlays=k3-am67a-t3-gem-o1-csi0-imx219.dtbo k3-am67a-t3-gem-o1-edgeai-apps.dtbo k3-am67a-t3-gem-o1-pwm-epwm1-gpio6-gpio13.dtbo
```

DSI panel bağlıysa satırın sonuna `k3-am67a-t3-gem-o1-dsi-rpi-7inch-panel.dtbo`
de eklenir (`./install.sh --panel`).

> [!IMPORTANT]
> Panel overlay'i ekliyken panel bağlı değilse görüntü sürücüsü (tidss) hiç
> açılmaz ve HDMI de çalışmaz. Yalnızca HDMI kullanacaksanız panel overlay'ini
> eklemeyin.

---

## Hızlı Başlangıç

### Önkoşullar

<div align="center">
  <img src="docs/hardware.jpg" width="560" alt="T3 Gemstone O1 üzerine bağlı kamera modülü">
  <br>
  <sub>T3 Gemstone O1 üzerine bağlı kamera modülü</sub>
</div>

| Gereksinim | Not |
|---|---|
| T3 Gemstone O1 | Başka TI kartlarında da çalışabilir, yalnızca bu kartta doğrulandı. |
| Ubuntu 22.04 ya da 24.04 imajı | `t3-gem-o1-edgeai` paketi ikisi için de yayımlanır (Python 3.10 / 3.12). |
| İnternet bağlantısı | Kurulum `apt` ve `pip` kullanır. Kartı Wi-Fi ya da Ethernet ile bağlayın. |
| IMX219 kamera | CSI0 konnektörüne takılı olmalı. |
| Pan/tilt servo (isteğe bağlı) | İki adet SG90/MG90S benzeri servo. Yoksa `servo_backend: none` |
| `t3-gem-o1-edgeai` paketi| Ayrıca kurulur, kart imajıyla gelmez |
| Norfair kütüphanesi | 2. adımda kurulur |

### Tek Komutla Kurulum

Aşağıdaki adımların hepsini `install.sh` betiği tek seferde yapar: Edge AI
paketi, Python bağımlılıkları, overlay'ler ve açılışta otomatik başlatma.
Root değilseniz şifrenizi sorar. Tekrar çalıştırmak güvenlidir, kurulu olanı
atlar.

```bash
sudo apt update
sudo apt install -y git
git clone https://github.com/mehmetakiferdem/t3-gem-o1-tracker
cd t3-gem-o1-tracker
./install.sh
```

| Seçenek | Ne yapar |
|---|---|
| `--panel` | 7" DSI panel overlay'ini de ekler. Panel bağlı değilken eklemeyin, HDMI de çalışmaz. |
| `--autologin` | Uygulama kapalıyken ekran konsolu (tty1) şifresiz açılır |
| `--no-opencv` | Ayrı headless OpenCV'yi kurmaz, sistemdekini kullanır |
| `--no-service` | Açılışta otomatik başlatmayı kurmaz |

Overlay eklendiyse betik sonunda kartı yeniden başlatmanızı ister. Adımları
elle yapmak isterseniz aşağıdan devam edin.

### 1. Edge AI Paketini Kurun

Kart imajı bu paketi içermez. TIDL çalışma zamanı, model deposu ve TIOVX
GStreamer eklentileri bu paketle gelir.

```bash
sudo apt update
sudo apt install t3-gem-o1-edgeai
```

### 2. Depoyu ve Bağımlılıkları Kurun

Servis ve başlatma betiği depoyu `/home/gemstone/t3-gem-o1-tracker` klasöründe
arar. Depoyu bu klasöre indirin.

```bash
sudo apt install git
cd /home/gemstone
git clone https://github.com/mehmetakiferdem/t3-gem-o1-tracker
```

Uygulama root olarak çalıştığı için Python paketleri de sistem geneline
kurulur. Ubuntu 24.04 bunu varsayılan olarak engeller (PEP 668), bu yüzden
`--break-system-packages` bayrağı gerekir. Ubuntu 22.04'teki pip bu bayrağı
tanımaz; orada aşağıdaki komutlardan bayrağı çıkarın. Norfair, ihtiyaç duyduğu Pillow ve
SciPy paketlerini kendisi çeker.

```bash
sudo pip3 install --break-system-packages norfair==2.3.0
```

İsteğe bağlı olarak uygulamaya ayrı, hafif bir OpenCV kurun. Sistemdeki OpenCV
355 kütüphaneye bağlanır ve soğuk açılışa yaklaşık 9 saniye ekler; bu kopya
yaklaşık 1 saniyede yüklenir. `start_tracking.sh` klasör varsa onu kullanır,
yoksa sistemdekine düşer.

```bash
sudo pip3 install --break-system-packages --no-deps --target /opt/tracker-pylibs opencv-contrib-python-headless==4.10.0.84
```

### 3. Overlay'leri Etkinleştirin

Kamera, hızlandırıcılar ve servo PWM'i device tree overlay'leriyle açılır.
`/boot/uEnv.txt` dosyasındaki `overlays=` satırına, boşlukla ayırarak
[Overlay'ler](#overlayler) bölümündeki öğeleri ekleyin.

```bash
sudo nano /boot/uEnv.txt
```

```text
overlays=<diğer overlay'ler...> k3-am67a-t3-gem-o1-csi0-imx219.dtbo k3-am67a-t3-gem-o1-edgeai-apps.dtbo k3-am67a-t3-gem-o1-pwm-epwm1-gpio6-gpio13.dtbo
```

```bash
sudo reboot
```

> [!NOTE]
> Bu overlay olmadan C7x çekirdekleri açılmaz ve TIDL `bad phdr` hatası verir.
> Ayrıntılı kurulum için
> [T3 Gemstone Edge AI dökümantasyonuna](https://docs.t3gemstone.org/tr/boards/o1/ai/installation)
> bakın.

### 4. Kamerayı Hazırlayın

Kamera düğümleri her açılışta yeniden numaralandığı için `setup_cameras.sh`
betiği **her yeniden başlatmadan sonra bir kez** çalıştırılmalıdır. Betik CSI
alıcısını yapılandırır ve IMX219 sensörünü doğru formata bağlar. Bu adım
atlanırsa uygulama `Could not get allowed GstCaps of device` hatası verir.

```bash
sudo su
source /opt/t3-edgeai-env
bash /opt/edgeai-gst-apps/scripts/setup_cameras.sh
```

Betik, bulduğu kamerayı ve atadığı düğümü ekrana yazar. Çıktıda kameranız
görünmüyorsa uygulamayı çalıştırmadan önce kablo bağlantısını kontrol edin.

### 5. Uygulamayı Çalıştırın

```bash
cd /home/gemstone/t3-gem-o1-tracker/apps_python
./app_edgeai.py ../configs/tracking.yaml -n
```

`-n` bayrağı koordinat çıktısı için zorunludur. Varsayılan durumda uygulama
terminali ncurses performans tablosuna ayırır ve düz çıktıyı bastırır. FPS
ölçmek için uygulamayı `-n` bayrağı olmadan çalıştırın.

Elinizde kamera yoksa `tracking-video.yaml` aynı takipçiyi bir video dosyası
üzerinde çalıştırır ve yayın yerine işaretlenmiş bir kopya yazar. Bu dosyada
servolar kapalıdır (`servo_backend: none`). `source` satırını kendi klibinize
çevirin, girdiyi 1920 × 1080 tutun.

```bash
./app_edgeai.py ../configs/tracking-video.yaml
```

> [!IMPORTANT]
> Uygulamayı `sudo` ile çalıştırmayın, önce root olun. `sudo` komutu `-E`
> bayrağı verilse bile `PYTHONPATH` ve `LD_LIBRARY_PATH` değişkenlerini siler.
> Bu değişkenleri ayarlayan dosya `/opt/t3-edgeai-env` dosyasıdır. Aksi halde
> `ModuleNotFoundError: No module named 'edgeai_dl_inferer'` hatası alırsınız.
> Hatanın sebebi eksik modül değil, kaybolan yoldur.

> [!WARNING]
> Uygulamayı kapatırken `Ctrl+C` kullanın ve `APP: Deinit ... Done !!!` satırını
> gördüğünüzden emin olun. Süreci `kill -9` ile öldürmek TIOVX kaynaklarını asılı
> bırakır. Sonraki açılış `MEM: Init` satırında takılır ve tek çözüm kartı
> yeniden başlatmaktır.

### 6. Görüntüyü İzleyin

**HDMI ekran.** Karta HDMI ekran takılıysa işaretlenmiş görüntü doğrudan
ekrana çıkar. Sağ üstteki kutu FPS'i, her A53 çekirdeğinin ve C7x DSP'lerinin
yükünü gösterir. Ekranı kartı açmadan önce takın: uygulama başlarken hiçbir
ekran bağlı değilse yerel görüntü kapanır. Bu durumda ekranı takıp
`sudo systemctl restart object-tracker` komutunu çalıştırın.

**Tarayıcı.** Kartla aynı ağdaki bir bilgisayardan şu adresi açın:

| Bağlantı | Adres |
|---|---|
| USB kablosu | `http://192.168.7.2:8080/` |
| Wi-Fi ya da Ethernet | `http://<kartın adresi>:8080/` |

Sayfa canlı görüntünün yanında kontrol düğmelerini de içerir. Yön tuşuna
basmak uygulamayı **MANUEL** moda alır. Bu modda tespit sürer ama servolar
hedefi izlemez ve arama yapılmaz. Otomatik takibe dönmek için **OTO**
düğmesine basın. Aynı işlemler bir HTTP API ile de yapılabilir:

| İstek | Ne yapar |
|---|---|
| `GET /api/state` | Durum, kilitli kimlik, FPS, servo açıları, mod (JSON) |
| `POST /api/mode {"manual": false}` | Otomatik takibe döner |
| `POST /api/servo {"on": false}` | Servo darbelerini keser, `true` geri açar |
| `POST /api/move {"right": -1..1, "up": -1..1}` | Manuel yön, basılı tutuldukça tekrar gönderilir |
| `POST /api/tap {"x": 0..1, "y": 0..1}` | Görüntüde o noktadaki yüze kilitler ya da kilidi bırakır |
| `POST /api/effect {"effect": "aim"}` | Görüntü stili: `plain`, `aim`, `night`, `thermal` |

```bash
curl -X POST -d '{"manual": false}' http://192.168.7.2:8080/api/mode
```

> [!WARNING]
> Arayüzde kimlik doğrulama yoktur. Porta erişebilen herkes servoları
> yönetebilir. Kartı yalnızca güvendiğiniz ağlara bağlayın ya da
> `web_view_port: 0` ile arayüzü kapatın.

**RTP yayını.** `configs/tracking.yaml` içindeki `outputs.output0.host`
satırını yayını izleyecek bilgisayarın adresine çevirin, sonra o bilgisayarda
şu komutu çalıştırın. VLC bu ham RTP yayınını SDP dosyası olmadan açamaz.

```bash
gst-launch-1.0 udpsrc port=5000 \
  caps="application/x-rtp,media=video,encoding-name=H264,payload=96,clock-rate=90000" \
  ! rtpjitterbuffer latency=0 ! rtph264depay ! avdec_h264 \
  ! autovideosink sync=false
```

### 7. Açılışta Otomatik Başlatın

Karta güç verildiğinde takip, şifre sorulmadan kendiliğinden başlar.

```bash
cd /home/gemstone/t3-gem-o1-tracker
sudo cp systemd/object-tracker.service /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now object-tracker

# Uygulama kapalıyken ekranda giriş ekranı yerine açık bir konsol olsun
sudo mkdir -p /etc/systemd/system/getty@tty1.service.d
sudo cp systemd/getty-tty1-autologin.conf /etc/systemd/system/getty@tty1.service.d/autologin.conf
```

Servis `start_tracking.sh` betiğini çalıştırır. Betik ortamı yükler,
`setup_cameras.sh` betiğini kendisi çağırır ve uygulamayı başlatır. Böylece
4. adımı her açılışta elle tekrarlamanız gerekmez.

**Kamera takılı değilse** açılış engellenmez. `apps_python/camera_wait.py`
betiği ekranda kırmızı bir **KAMERA BAĞLI DEĞİL** uyarısı gösterir ve sensörü
iki saniyede bir yeniden arar. Kamera bağlandığında takip yeniden başlatma
gerektirmeden açılır. Kamera farklı bir I2C adresindeyse `CAMERA_I2C` ortam
değişkeniyle adresi verin (varsayılan `5-0010`).

```bash
systemctl status object-tracker          # çalışıyor mu
sudo journalctl -u object-tracker -f     # canlı çıktı
sudo systemctl stop object-tracker       # elle çalıştırmadan önce durdurun
```

---

## Yapılandırma

Tek dosya kullanılır: **`configs/tracking.yaml`**. Çalıştırmadan önce iki satır
seçersiniz.

```yaml
models:
    model0:
        model_path: /opt/model_zoo/ONR-OD-8420-yolox-s-lite-mmdet-widerface-640x640
        track_mode: lock        # Kilitlenme ya da çoklu takip modu
        track_classes: [face]   # Takip edilecek nesne
        enable_tracking: True
```

Yüz modeli tek sınıf tanır: `face`. Bütün bir kişiyi ya da başka nesneleri
takip etmek için COCO modeline dönün:

```yaml
        model_path: /opt/model_zoo/TFL-OD-2020-ssdLite-mobDet-DSP-coco-320x320
        track_classes: [person]
        viz_threshold: 0.6
        servo_aim_y: 0.15       # kutunun üst kısmına, kafaya nişan al
```

<details>
<summary><b>COCO modeliyle takip edilebilecek sınıflar</b></summary>

COCO veri kümesindeki 80 sınıfın tamamı kullanılabilir.

```
İNSAN/HAYVAN  person, cat, dog, horse, sheep, cow, elephant, bear, zebra,
              giraffe, bird
ARAÇ          car, truck, bus, motorcycle, bicycle, train, airplane, boat
EŞYA          backpack, umbrella, handbag, tie, suitcase, bottle, cup, fork,
              knife, spoon, bowl, chair, couch, bed, dining table, toilet, tv,
              laptop, mouse, remote, keyboard, cell phone, microwave, oven,
              sink, refrigerator, book, clock, vase, scissors, teddy bear,
              potted plant
SPOR          sports ball, frisbee, skis, snowboard, kite, baseball bat,
              skateboard, surfboard, tennis racket
YİYECEK       banana, apple, sandwich, orange, broccoli, carrot, hot dog,
              pizza, donut, cake
TRAFİK        traffic light, fire hydrant, stop sign, parking meter, bench
```

Birden fazla sınıf yazılabilir. Boş liste her sınıfı takip eder.

```yaml
track_classes: [person, dog]    # yalnızca insan ve köpek
track_classes: []               # tüm sınıflar
```

Ad çözümlemesi sabit sınıf indeksiyle değil `dataset_info` üzerinden yapıldığı
için model değiştiğinde de çalışır. Yanlış ad yazarsanız açılışta uyarı basılır
ve mevcut isimlerden örnek gösterilir.

</details>

<details>
<summary><b>İnce ayarlar</b></summary>

| Anahtar | Varsayılan | Ne yapar |
|---|---|---|
| `viz_threshold` | `0.5` | Tespit güven eşiğidir. Düşürmek daha çok nesne yakalar, yanlış pozitifi arttırır. COCO kişi modelinde `0.6` |
| `hit_counter_max` | `30` | Bir kimliğin, eşleşen tespit olmadan kaç kare yaşayacağını belirler. 10 FPS'te 30 kare yaklaşık üç saniyedir |
| `initialization_delay` | `4` | Bir nesnenin gerçek sayılması için gereken kare sayısıdır. Yanlış pozitif filtresi olarak çalışır |
| `lock_policy` | `closest_to_center` | Kilit yokken hangi adayın seçileceğini belirler: `closest_to_center`, `largest` veya `first` |
| `match_distance` | `diou` | Tespit ile iz eşleştirmesi. `diou`, kendi genişliğinden fazla kayan bir yüzü de aynı kimlikle tutar. Eski davranış `iou` |
| `infer_cores` | `1` | Çıkarımın kaç C7x çekirdeğinde çalışacağı. Aşağıdaki [Performans](#performans) bölümüne bakın |
| `rotate_180` | `True` | Kamera ters takılıysa görüntüyü yazılımla 180° çevirir (girdi ayarı) |
| `web_view_port` | `8080` | Tarayıcı arayüzünün portu, `0` kapatır |
| `display_fb` | `/dev/dri/card0` | Yerel ekran çıkışı. `""` kapatır |
| `hud_style` | `aim` | Açılıştaki görüntü stili: `plain`, `aim`, `night`, `thermal` |

`hit_counter_max` değeri başlangıçta `5` idi ve yaklaşık 0.17 saniyeye karşılık
geliyordu. Bu sürede sabit duran bir kişi bile dakikada birkaç kez kimlik
değiştiriyordu. Kimliğe kilitlenen her tüketici bu yeniden adlandırmalardan
etkilenir. Bir saniyelik tolerans sorunu ortadan kaldırdı.

</details>

<details>
<summary><b>Servo ayarları</b></summary>

| Anahtar | Varsayılan | Ne yapar |
|---|---|---|
| `servo_backend` | `hwpwm` | `hwpwm` donanım PWM'i, `lgpio` yazılım PWM'i, `none` servoları kapatır |
| `servo_pan_invert`, `servo_tilt_invert` | `False`, `True` | Bir eksen hedeften kaçıyorsa o eksenin işaretini çevirin |
| `servo_aim_y` | `0.5` | Kutunun içinde nişan alınan nokta, üstten oran. Yüz için `0.5`, kişi için `0.15` |
| `servo_gain` | `0.20` | Kare başına düzeltilen hata oranı. Yüksek değer hızlıdır ama salınım yapar |
| `servo_max_step` | `2.5` | Kare başına en büyük hareket, derece |
| `servo_deadzone` | `0.03` | Merkezde sayılan hata. `servo_deadzone_exit` (`0.05`) titremeyi önleyen histerezistir |
| `servo_lead` | `0.10` | Hız ileri beslemesi, saniye. Görüntünün gecikmesini telafi eder, `0` kapatır |
| `servo_search` | `True` | Hedef kaybolunca yatay tarama. Aralık `servo_search_pan`, dikey açı `servo_search_tilt` |
| `servo_pan_range` | `[-60, 60]` | Pan servosunun gidebileceği aralık. Uç noktalara dayanan servo takılabilir |

`servo_gain` ve `servo_max_step` `servo_ref_fps` (14) kare hızına göre
verilir. Döngü her adımı kareler arasındaki gerçek süreyle ölçekler, bu yüzden
FPS değişince ayarları yeniden yapmak gerekmez.

</details>

---

## Koordinat Çıktısı

<div align="center">
  <img src="docs/terminal_tr.svg" width="820" alt="Koordinat çıktısı örneği">
</div>

### Hesap

Kutunun merkezi köşe noktalarından bulunur:

$$
c_x = \frac{x_1 + x_2}{2}
\qquad\qquad
c_y = \frac{y_1 + y_2}{2}
$$

Normalize sapma, bu merkezin kare merkezine olan uzaklığının kare yarısına
bölünmesiyle elde edilir:

$$
d_x = \frac{c_x - \tfrac{W}{2}}{\tfrac{W}{2}}
\qquad\qquad
d_y = \frac{c_y - \tfrac{H}{2}}{\tfrac{H}{2}}
$$

Buradaki $W \times H$ çizim karesinin boyutudur ve 1280 × 720 değerindedir.
Model giriş boyutu bu hesaba girmez.

<div align="center">
  <img src="docs/coordinates_tr.svg" width="760" alt="dx ve dy değerlerinin kare üzerindeki karşılığı">
</div>

> [!CAUTION]
> İşaret yönü kritiktir. Görüntü y ekseni aşağı doğru büyür, dolayısıyla pozitif
> `dy` değeri hedefin merkezin altında olduğu anlamına gelir. Tilt servonuz yukarı
> yönü pozitif kabul ediyorsa `dy` değerini ters çevirerek besleyin. Yanlış işaret,
> döngünün hedefe yaklaşmak yerine hedeften kaçmasına yol açar.

`dx` ve `dy` değerleri bilinçli olarak `[-1, 1]` aralığına kırpılmaz. Bir nesne
kısa süre görüş alanından çıktığında tahmin edilen kutu kare sınırını aşabilir.
Tüketicinin bunu görmesi, sınıra sabitlenmiş bir değer görmesinden yararlıdır.
Yalnızca ekrana yapılan çizim kırpılır.

### Koddan Okuma

```python
# apps_python/post_process.py -> PostProcessTracking
self.tracked_positions = [
    {"id": 3, "dx": -0.42, "dy": 0.11,
     "bbox": [310, 250, 432, 548], "cx": 371, "cy": 399, "age": 47},
]
```

Liste her karede baştan oluşturulur, yerinde değiştirilmez. Bu nedenle başka bir
iş parçacığından okumak güvenlidir.

---

## Durum Rozeti

Karenin sol üst köşesinde uygulamanın o anda ne yaptığı gösterilir.

| Rozet | Anlamı | Renk |
|---|---|---|
| `SEARCHING` | Hedef yok | 🔵 |
| `LOCKED id=3` | `lock` modu, tek hedefe kilitli | 🟢 |
| `TRACKING: 4 objects` | `multi` modu, 4 nesne izleniyor | 🟢 |

Hangi modun yapılandırıldığı açılışta bir kez basılır, rozette tekrarlanmaz.

Bu rozet `hud_style: plain` stilindedir. Varsayılan `aim` stilinde rozetin
yerine kare ortasında Türkçe bir başlık görünür:

| Başlık | Anlamı |
|---|---|
| `HEDEF ARANIYOR` (yanıp söner) | Hedef yok, arama sürüyor |
| `HEDEF KILITLI` ve `ID 3  %87` | Hedefe kilitli, kimlik ve tespit güveni |
| `MANUEL KONTROL` | Manuel mod, servolar hedefi izlemiyor |

Alt ortadaki `PAN` ve `TILT` göstergesi servoların açısını derece olarak verir.

---

## Performans

Ölçümler canlı IMX219 kamera, 1920 × 1080 girdi, 1280 × 720 çıkış, donanım
H.264 kodlama, `track_mode: lock` ve yüz modeliyle alınmıştır.

| Yapılandırma | FPS |
|---|---|
| `infer_cores: 1`, `rotate_180: True` (varsayılan, servolar takılı) | **10,7** |
| `infer_cores: 2`, `rotate_180: True` | 16,5 |

Yüz modeli 640 × 640 girdi kullanır ve tek C7x'te kare başına yaklaşık 54 ms
çıkarım yapar. Bu yüzden önceki 320 × 320 COCO modelinden belirgin şekilde
yavaştır.

`infer_cores: 2` kareleri iki C7x arasında sırayla dağıtır. Daha çok kare
işlenir, ama iki çekirdek DDR bant genişliğini paylaştığı için her çıkarım
uzar ve her güncelleme biraz daha eski bir görüntüden gelir. Düzenekte bu ek
gecikme servoları kararsızlaştırdığı için varsayılan değer `1`'dir. İki
çekirdekle `servo_gain: 0.15`, `servo_max_step: 1.9` ve
`servo_motion_delay: 3` kullanın.

`rotate_180` görüntüyü A53'te çevirir. Bu işlem NumPy ile kare başına 52 ms
sürüyor ve kare hızını yarıya indiriyordu (6,9 FPS). `cv2.flip` ile 8,8 ms'ye
indi. Kamerayı düz monte edip `rotate_180: False` kullanmak bu maliyeti de
kaldırır.

<details>
<summary><b>COCO kişi modeliyle önceki ölçümler</b></summary>

| Girdi | dl-inference | Toplam | FPS |
|---|---|---|---|
| Canlı IMX219 kamera | 19.86 ms | 34.33 ms | **29.13** |
| Video dosyası | 19.09 ms | 45.07 ms | 22.19 |

Çıkarım süresi iki satırda da aynı. Fark toplam sürede ortaya çıkıyor ve sebebi
Wave5. Dosya okurken Wave5 hem gelen videoyu çözüyor hem çıkan videoyu
kodluyor. Kamerada ise ham Bayer kareler sensörden doğrudan ISP'ye gidiyor ve
Wave5 yalnızca kodlama yapıyor. Aradaki 11 milisaniye tam olarak bu.

Takibin kendi payı ölçülemeyecek kadar küçük. Tespit C7x'te çalışıyor. Takip
A53'te çalışıyor ama piksellerle uğraşmıyor, yalnızca birkaç kutunun
koordinatı üzerinde IoU ve Kalman hesabı yapıyor.

</details>

<details>
<summary><b>Neden görsel takip kullanılmıyor</b></summary>

Hedefi bir kez tespit edip sonrasında CSRT ya da KCF gibi bir görsel takipçiye
bırakma yaklaşımı bu donanımda daha yavaştır, çünkü işi hızlandırıcıdan alıp
genel amaçlı işlemciye taşır. Bu kartta 720p kare ve 160 × 320 kutu ile ölçülen
kare başına süreler şöyledir.

| Takipçi | Tam çözünürlük | 640×360 | 320×180 |
|---|---|---|---|
| CSRT | 375 ms | 188 ms | 166 ms |
| KCF | 217 ms | 50 ms | 49 ms |
| MOSSE | 29 ms | 7.3 ms | 1.9 ms |

Boru hattının kare başına toplam bütçesi COCO modeliyle yaklaşık 34 ms'dir.
CSRT ve KCF tek başına bu bütçeyi aşar. CSRT küçültmekle neredeyse hiç ucuzlamaz, çünkü maliyeti
taradığı alandan değil öğrendiği süzgeçten gelir.

MOSSE ve periyodik yeniden tespit birlikte denendi, uçtan uca 12.59 FPS ölçüldü.
Kod `post_process.py` içinde `track_mode: hybrid` olarak durur ancak
yapılandırmada sunulmaz. Yalnızca modelin adlandıramadığı bir nesneyi takip
etmeniz gerekirse anlamlıdır.

</details>

---

## Sorun Giderme

| Belirti | Sebep | Çözüm |
|---|---|---|
| `ModuleNotFoundError: edgeai_dl_inferer` | Ortam yüklenmemiş ya da uygulama `sudo` ile çalıştırılmış | `sudo su` komutundan sonra `source /opt/t3-edgeai-env` çalıştırın, `sudo` kullanmayın |
| `Could not get allowed GstCaps of device` | Yeniden başlatmadan sonra `setup_cameras.sh` çalıştırılmamış | Betiği tekrar çalıştırın |
| İnit temiz geçiyor, sonra sessizce `APP: Deinit` | Kamerayı başka bir süreç tutuyor | `pgrep -a -f app_edgeai.py` ile süreci bulun |
| `MEM: Init` ya da `IPC: Init` satırında takılıyor | Önceki süreç `kill -9` ile öldürülmüş, TIOVX kilitli | Kartı yeniden başlatın |
| Koordinat satırları basılmıyor | ncurses performans tablosu açık | Uygulamayı `-n` bayrağıyla çalıştırın |
| `Model Type: detection` yazıyor | `task_type` alanı modelin ne yaptığını söyler, takip bir son işleme katmanıdır | Normal davranıştır |
| Ekranda **KAMERA BAĞLI DEĞİL** uyarısı | IMX219 açılışta I2C'den yanıt vermedi (`failed to read chip id 219`) | Kartı kapatın, CSI0 kablosunu kontrol edip yeniden takın |
| Ne panel ne HDMI görüntü veriyor | Panel overlay'i ekli ama panel bağlı değil, `tidss` açılamıyor | Paneli bağlayın ya da panel overlay'ini `overlays=` satırından çıkarın |
| Servolar titriyor ya da dönmüyor | Harici beslemenin GND'si karta bağlı değil | Servo kaynağının GND'sini kartın GND pinine bağlayın |
| Kart takip sırasında kendiliğinden yeniden başlıyor | Servolar beslemeyi düşürüyor | Servoları harici 5 V kaynaktan besleyin, kartı en az 5 V / 3 A adaptörle besleyin |
| Kamera yüzü görüyor ama dönmüyor, ekranda `MANUEL KONTROL` | Yön tuşuna basıldı, uygulama manuel modda | Paneldeki ya da tarayıcıdaki **OTO** düğmesine basın ya da `/api/mode` isteğiyle `{"manual": false}` gönderin |
| Servolar bir uca gidip orada kalıyor | Eksen yönü ters ya da video girdisinde servolar açık | `servo_pan_invert` / `servo_tilt_invert` değerini çevirin, video için `servo_backend: none` |
| Görüntü baş aşağı | Kamera düz monte edilmiş ama `rotate_180: True` | `rotate_180: False` yapın |
| Görüntü yayılmış bloklar halinde bozuluyor | Oynatıcı tamponu fazla düşük, kareler atılıyor | Alıcıda tamponu sıfıra çekmeyin |

---

## Depo Yapısı

```
apps_python/
    app_edgeai.py       giriş noktası
    config_parser.py    YAML yapılandırmasını akış nesnelerine çevirir
    gst_wrapper.py      GStreamer boru hattı kurulumu
    infer_pipe.py       çıkarım iş parçacığı: yakala, çıkarım yap, son işle
    post_process.py     PostProcessTracking dahil tüm son işleme sınıfları
    path_draw.py        hareket izi çizimi
    tracking_math.py    eşleştirme ve hedef devralma geometrisi (kamerasız test edilebilir)
    hud.py              görüntü stilleri: plain, aim, night, thermal
    kms_view.py         HDMI ve DSI ekrana KMS ile çıkış
    fb_view.py          eski /dev/fb0 ekran çıkışı
    panel_ui.py         panel düğmeleri: yön, OTO/MANUEL, servo durdurma
    touch_input.py      panel dokunmatiği (evdev)
    controls.py         panel ve tarayıcının ortak kontrol durumu
    web_view.py         tarayıcı arayüzü (MJPEG) ve HTTP API
    web_ui.html         tarayıcı sayfası
    fire.py             ATEŞ düğmesi oyun mantığı
    perf_stats.py       HDMI'daki FPS ve A53/C7x yük kutusu
    camera_wait.py      kamera yoksa ekranda uyarı, takılınca uygulamayı başlatır
configs/
    tracking.yaml          canlı kamera girdisi, RTP yayını çıktısı
    tracking-video.yaml    video dosyası girdisi, video dosyası çıktısı
    gst_plugins_map.yaml   SoC'ye göre GStreamer eleman eşlemesi
systemd/
    object-tracker.service       açılışta otomatik başlatma
    getty-tty1-autologin.conf    ekran konsolu için şifresiz giriş
tools/
    sim_tracking.py        eşleştirme ayarlarını kayıtlı kutularla dener
    sim_servo.py           servo döngüsü simülasyonu
    prof_*.py              profil betikleri
install.sh                       tek komutla kurulum
start_tracking.sh                servisin çalıştırdığı başlatma betiği
docs/
    demo.gif               canlı takip demosu
    hardware.jpg           kart ve kamera fotoğrafı
    logo-dark.png          T3 Gemstone logosu, koyu tema
    logo-light.png         T3 Gemstone logosu, açık tema
    t3-foundation.svg      T3 Vakfı rozeti
    terminal_tr.svg        koordinat çıktısı görseli
    coordinates_tr.svg     dx ve dy şeması
```

Kamera kurulumu için `/opt/edgeai-gst-apps/scripts/setup_cameras.sh` betiği
kullanılır, bu depoda kopyası tutulmaz.

---

## Lisans

[LICENSE](LICENSE) ve [NOTICE](NOTICE) dosyalarına bakın.

