<p align="center">
    <picture>
        <source media="(prefers-color-scheme: dark)" srcset="docs/logo-dark.png" width="40%" />
        <source media="(prefers-color-scheme: light)" srcset="docs/logo-light.png" width="40%" />
        <img alt="T3 Gemstone" src="docs/logo-light.png" width="40%" />
    </picture>
</p>

# T3 Gemstone O1 Object Tracker

Hardware accelerated face detection, persistent-identity tracking and a
pan/tilt servo loop that keeps the camera on its target, on the T3 Gemstone O1.

 [![T3 Foundation](./docs/t3-foundation.svg)](https://www.t3vakfi.org/en) [![Documentation](https://img.shields.io/badge/Documentation-gray?style=flat&logo=Mintlify)](https://docs.t3gemstone.org/en/introduction) [![Board](https://img.shields.io/badge/Board-T3_Gemstone_O1-0b7285?style=flat)](https://docs.t3gemstone.org/en/boards/o1) [![SoC](https://img.shields.io/badge/SoC-TI_AM67A_·_J722S-d9480f?style=flat&logo=texasinstruments&logoColor=white)](https://www.ti.com/product/AM67A) [![Processor SDK](https://img.shields.io/badge/Processor_SDK-11__00__00-5f3dc4?style=flat)](https://www.ti.com/tool/PROCESSOR-SDK-AM67A) [![Python](https://img.shields.io/badge/Python-3.10_·_3.12-3776ab?style=flat&logo=python&logoColor=white)](https://www.python.org/) [![Detection](https://img.shields.io/badge/Detection-C7x_MMA_·_TIDL-2b8a3e?style=flat)](https://software-dl.ti.com/jacinto7/esd/processor-sdk-rtos-jacinto7/latest/exports/docs/c7x-mma-tidl/ti_dl/docs/user_guide_html/index.html) [![Performance](https://img.shields.io/badge/Performance-10_FPS_·_one_C7x-2b8a3e?style=flat)](#performance) [![Tracking](https://img.shields.io/badge/Tracking-Norfair_2.3-1864ab?style=flat)](https://github.com/tryolabs/norfair) [![License](https://img.shields.io/badge/License-see_NOTICE-868e96?style=flat)](NOTICE)

[Türkçe](README.md) · **English**

<p align="center">
    <img src="docs/demo.gif" width="720" alt="A skateboarder held under a single lock for ten seconds without an id change">
</p>

<p align="center"><sub>Demo video in <code>lock</code> mode.</sub></p>

---

## Contents

| Section | What it covers |
|---|---|
| [How It Works](#how-it-works) | Flow, hardware split and the output produced |
| [Highlights](#highlights) | Capability summary |
| [Tracking Algorithm](#tracking-algorithm) | Behaviour of `lock` and `multi` |
| [Hardware Connections](#hardware-connections) | Camera, display and servo pins, power, overlays |
| [Quick Start](#quick-start) | Install, run, view and start at boot |
| [Configuration](#configuration) | Settings in `configs/tracking.yaml` |
| [Coordinate Output](#coordinate-output) | How `dx` and `dy` are computed and read |
| [Status Badge](#status-badge) | The status indicator drawn on the frame |
| [Performance](#performance) | Measurements |
| [Troubleshooting](#troubleshooting) | Common failures |
| [Repository Layout](#repository-layout) | File structure |
| [Licence](#licence) | Use and redistribution terms |

---

## How It Works

```mermaid
flowchart LR
    CAM["IMX219<br/>1920×1080 Bayer"]:::hw
    ISP["tiovxisp<br/><i>VPAC / ISP</i>"]:::hw
    MS["tiovxmultiscaler"]:::hw
    DRAW["Drawing frame<br/>1280×720 RGB"]:::buf
    TIDL["YOLOX-s-lite face<br/><b>TIDL / C7x-MMA</b>"]:::accel
    NF["Norfair tracking<br/><i>A53</i>"]:::cpu
    COORD["dx · dy · id · age"]:::out
    SERVO["Pan/tilt servo<br/><i>EPWM1</i>"]:::out
    VIEW["HDMI · DSI panel<br/>browser :8080"]:::out
    ENC["v4l2h264enc<br/><i>Wave5 hardware</i>"]:::hw
    NET["RTP / UDP → viewer"]:::out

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

Every frame goes through face detection on the C7x accelerator. The resulting
boxes are matched across frames so each face keeps a **persistent identity**.
The app computes the locked target's **normalised offset from the frame centre**
(`dx`, `dy`): `0.0` when the target is centred, `+1.0` at the right edge, `-1.0`
at the left.

That offset is the error signal of the pan/tilt servo loop. The app drives the
servos itself and keeps the target in the middle of the frame. When the target
is lost it waits briefly, then sweeps the pan axis to search for it.

The annotated picture goes to three places at once: an HDMI display and DSI
panel on the board, a browser (`http://<board>:8080/`), and an H.264 RTP
stream over the network.

> Derived from Texas Instruments'
> [`edgeai-gst-apps`](https://github.com/TexasInstruments/edgeai-gst-apps).
> The tracking logic is adapted from the
> [`edgeai-gst-apps-people-tracking`](https://github.com/TexasInstruments-Sandbox/edgeai-gst-apps-people-tracking)
> fork. Read [NOTICE](NOTICE) for the licence situation.

---

## Highlights

| Capability | Description |
|---|---|
| **Persistent identities** | Norfair matches boxes with IoU and a Kalman filter. An object keeps its id for as long as it stays in frame. |
| **Target lock** | The app locks onto one target. The lock survives an id change, so a controller never loses its target. |
| **Face tracking** | The default model is YOLOX-s-lite trained on WIDER FACE, with a single class (`face`). Switch back to the COCO model to pick any of 80 classes (`person`, `car`, `dog`...) by name. |
| **Pan/tilt servo** | Jitter-free hardware PWM (EPWM1). Dead zone, velocity feed forward and steps independent of the frame rate. Stop-and-go search sweep when the target is lost |
| **Local display** | HDMI and the DSI panel each run at their own resolution through KMS. On HDMI a box at the top right shows FPS and the A53 and C7x load. |
| **Browser interface** | Live picture and remote control at `http://<board>:8080/`: manual direction, auto/manual mode, servo stop, picture style. Nothing to install. |
| **Touch panel** | Tap a face on the panel to lock onto it. Direction, mode and style buttons are drawn on screen. |
| **Position output** | Resolution independent `dx` and `dy`, plus the `bbox`, `cx`, `cy` and `age` fields |
| **Hardware accelerated** | Detection runs on the C7x, image processing and scaling on the VPAC, H.264 encoding on the Wave5. The A53 cores run tracking, drawing and the servo loop. |
| **Low latency streaming** | Raw RTP with no jitter buffer; no MPEG-TS container, no player buffer |
| **On-screen status badge** | Searching or locked, and onto which id — at a glance |

---

## Tracking Algorithm

Selected by one line in `configs/tracking.yaml`: `track_mode: lock`

```mermaid
stateDiagram-v2
    [*] --> SEARCHING
    SEARCHING --> LOCKED: Target found
    LOCKED --> SEARCHING: Target lost

    note right of SEARCHING
        Candidate chosen by lock_policy
    end note

    note right of LOCKED
        An id change does not break the lock.
        It is inherited by the detection nearest the last known position.
        Lost objects wait (hit_counter_max) frames.
    end note
```

| Mode | Behaviour |
|---|---|
| **`lock`** | Locks onto one target and reports only that one. If its id dies, the lock is inherited by the detection nearest the last known position. |
| **`multi`** | No lock; every object gets its own id and every coordinate is printed. |

---

## Hardware Connections

Camera, display and servos all connect to the same board. No other computer or
network is needed.

| Part | Where on the board | Note |
|---|---|---|
| IMX219 camera | **CSI0** connector | Contacts of the ribbon face the connector contacts. Do not plug or unplug it while the board is powered. |
| DSI panel (optional) | **DSI** connector | RPi compatible 800 × 480 panel. Touch and backlight controller on I2C 3, address `0x45` |
| HDMI display (optional) | **HDMI** output | Runs at its own mode alongside the panel |
| Pan servo (horizontal) | **Pin 31**, GPIO6 | EPWM1 channel 0 (`23010000.pwm`) |
| Tilt servo (vertical) | **Pin 33**, GPIO13 | EPWM1 channel 1 (`23010000.pwm`) |
| Servo power | **Pin 2 / 4** (5V), **pin 6** (GND) or an external 5V supply | See below |
| Board power | USB-C | Connected to a computer, the same cable also brings up `192.168.7.2` |

### Wiring the Servos

```
             40-pin header (Raspberry Pi compatible pin numbers)

                         3V3  (1) (2)  5V   ◄── servo + (red)
                              (3) (4)  5V
                              (5) (6)  GND  ◄── servo - (brown/black)
                                 ...
                              (29)(30) GND
  pan signal (orange) ───► GPIO6  (31)(32)
  tilt signal (orange) ──► GPIO13 (33)(34) GND
                                 ...
```

| Servo wire | Pan servo | Tilt servo |
|---|---|---|
| Signal (orange/yellow) | Pin 31 (GPIO6) | Pin 33 (GPIO13) |
| + (red) | 5V | 5V |
| - (brown/black) | GND | GND |

The signal is 50 Hz PWM with a 500–2500 µs pulse, 1500 µs being the centre
(±90°). The 3.3 V signal level usually needs no level shifter with common
servos such as the SG90/MG90S.

> [!WARNING]
> Powered from the board, two moving servos can pull enough current to reset
> it, above all when the board itself runs off a computer's USB port. Power the
> servos from an external 5 V / 2 A supply and tie its GND to the board's GND
> (pin 6 or 34, for example). Without a common ground the servos jitter or do
> not move at all.

Channels and directions are in `configs/tracking.yaml`: `servo_pan_pwm_channel`,
`servo_tilt_pwm_channel`, `servo_pan_invert`, `servo_tilt_invert`. Use
`servo_backend: none` to try the tracking with no servos connected.

### Overlays

For the camera, the accelerators and the servo PWM, the `overlays=` line in
`/boot/uEnv.txt` needs these three entries. `install.sh` adds whichever are
missing.

```text
overlays=k3-am67a-t3-gem-o1-csi0-imx219.dtbo k3-am67a-t3-gem-o1-edgeai-apps.dtbo k3-am67a-t3-gem-o1-pwm-epwm1-gpio6-gpio13.dtbo
```

With a DSI panel connected, also append
`k3-am67a-t3-gem-o1-dsi-rpi-7inch-panel.dtbo` (`./install.sh --panel`).

> [!IMPORTANT]
> With the panel overlay in place but no panel connected, the display driver
> (tidss) never comes up and HDMI stays dark too. For HDMI only, leave the
> panel overlay out.

---

## Quick Start

### Prerequisites

<div align="center">
  <img src="docs/hardware.jpg" width="560" alt="Camera module attached to the T3 Gemstone O1">
  <br>
  <sub>Camera module attached to the T3 Gemstone O1</sub>
</div>

| Requirement | Note |
|---|---|
| T3 Gemstone O1 | May work on other TI boards, only verified on this one. |
| Ubuntu 22.04 or 24.04 image | `t3-gem-o1-edgeai` is published for both (Python 3.10 / 3.12). |
| Internet access | Setup uses `apt` and `pip`. Connect the board over Wi-Fi or Ethernet. |
| IMX219 camera | Plugged into the CSI0 connector. |
| Pan/tilt servos (optional) | Two SG90/MG90S style servos. Without them use `servo_backend: none` |
| `t3-gem-o1-edgeai` package | Installed separately, not part of the board image |
| Norfair library | Installed in step 2 |

### One-Command Install

`install.sh` does every step below in one go: the Edge AI package, the Python
dependencies, the overlays and starting at boot. It asks for your password if
you are not root. Running it again is safe; it skips what is already there.

```bash
sudo apt update
sudo apt install -y git
git clone https://github.com/mehmetakiferdem/t3-gem-o1-tracker
cd t3-gem-o1-tracker
./install.sh
```

| Option | What it does |
|---|---|
| `--panel` | Also adds the 7" DSI panel overlay. Leave it out when no panel is connected, or HDMI stops working too. |
| `--autologin` | The display console (tty1) logs in without a password while the app is off |
| `--no-opencv` | Skips the separate headless OpenCV and uses the system one |
| `--no-service` | Does not set up starting at boot |

If overlays were added, the script asks you to reboot at the end. To do the
steps by hand, continue below.

### 1. Install the Edge AI Package

The board image does not include it. This package provides the TIDL runtime,
the model zoo and the TIOVX GStreamer plugins.

```bash
sudo apt update
sudo apt install t3-gem-o1-edgeai
```

### 2. Install the Repository and Dependencies

The service and the start script look for the repository in
`/home/gemstone/t3-gem-o1-tracker`. Clone it there.

```bash
sudo apt install git
cd /home/gemstone
git clone https://github.com/mehmetakiferdem/t3-gem-o1-tracker
```

The app runs as root, so its Python packages are installed system-wide.
Ubuntu 24.04 blocks that by default (PEP 668), hence
`--break-system-packages`. The pip on Ubuntu 22.04 does not know the flag;
drop it from the commands below there. Norfair pulls in Pillow and SciPy by itself.

```bash
sudo pip3 install --break-system-packages norfair==2.3.0
```

Optionally give the app a separate, lightweight OpenCV. The system OpenCV links
355 libraries and adds about 9 s to a cold start; this copy loads in about 1 s.
`start_tracking.sh` uses the folder if it exists and falls back to the system
one otherwise.

```bash
sudo pip3 install --break-system-packages --no-deps --target /opt/tracker-pylibs opencv-contrib-python-headless==4.10.0.84
```

### 3. Enable the Overlays

The camera, the accelerators and the servo PWM are brought up by device tree
overlays. Add the entries from [Overlays](#overlays) to the `overlays=` line in
`/boot/uEnv.txt`, separated by spaces:

```bash
sudo nano /boot/uEnv.txt
```

```text
overlays=<other overlays...> k3-am67a-t3-gem-o1-csi0-imx219.dtbo k3-am67a-t3-gem-o1-edgeai-apps.dtbo k3-am67a-t3-gem-o1-pwm-epwm1-gpio6-gpio13.dtbo
```

```bash
sudo reboot
```

> [!NOTE]
> Without this overlay the C7x cores never come up and TIDL fails with
> `bad phdr`. Full instructions:
> [T3 Gemstone Edge AI documentation](https://docs.t3gemstone.org/en/boards/o1/ai/installation).

### 4. Prepare the Camera

Camera nodes are renumbered on every boot, so `setup_cameras.sh` must be run
**once after each reboot**. It configures the CSI receiver and binds the IMX219
sensor to the right format. Skip it and the app fails with
`Could not get allowed GstCaps of device`.

```bash
sudo su
source /opt/t3-edgeai-env
bash /opt/edgeai-gst-apps/scripts/setup_cameras.sh
```

The script prints the camera it found and the node it assigned. If the IMX219
does not appear, check the ribbon cable before starting the app.

### 5. Run the App

```bash
cd /home/gemstone/t3-gem-o1-tracker/apps_python
./app_edgeai.py ../configs/tracking.yaml -n
```

The `-n` flag is **required** to see coordinates: by default the app gives the
terminal to an ncurses performance table and suppresses plain output. Run
**without** `-n` to measure FPS.

No camera at hand? `tracking-video.yaml` runs the same tracker over a video file
and writes an annotated copy instead of streaming. The servos are off in this
file (`servo_backend: none`). Point its `source` at your own clip and keep the
input at 1920×1080.

```bash
./app_edgeai.py ../configs/tracking-video.yaml
```

> [!IMPORTANT]
> **Become root, do not run under `sudo`.** `sudo` strips `PYTHONPATH` and
> `LD_LIBRARY_PATH` even with `-E`, and those are exactly what
> `/opt/t3-edgeai-env` sets. `sudo -E ./app_edgeai.py` gives you
> `ModuleNotFoundError: No module named 'edgeai_dl_inferer'` — not because the
> module is missing, but because its path is gone.

> [!WARNING]
> **Stop with `Ctrl+C`** and wait for `APP: Deinit ... Done !!!`. Killing the
> process with `kill -9` leaves TIOVX resources held; the next start hangs at
> `MEM: Init` and only a reboot clears it.

### 6. View the Picture

**HDMI display.** With an HDMI display connected to the board, the annotated
picture goes straight to it. The box at the top right shows FPS and the load of
each A53 core and of the C7x DSPs. Connect the display before the board starts:
if no display is connected when the app starts, the local view stays off. In
that case plug it in and run `sudo systemctl restart object-tracker`.

**Browser.** Open this address from a computer on the same network as the board:

| Connection | Address |
|---|---|
| USB cable | `http://192.168.7.2:8080/` |
| Wi-Fi or Ethernet | `http://<board address>:8080/` |

Next to the live picture the page has control buttons. Pressing a direction
puts the app in manual mode (**MANUEL** on screen): detection keeps running, but the servos no
longer follow the target or search. Press **OTO** to go back to automatic
tracking. The same controls are available as an HTTP API:

| Request | What it does |
|---|---|
| `GET /api/state` | State, locked id, FPS, servo angles, mode (JSON) |
| `POST /api/mode {"manual": false}` | Back to automatic tracking |
| `POST /api/servo {"on": false}` | Cuts the servo pulses, `true` turns them back on |
| `POST /api/move {"right": -1..1, "up": -1..1}` | Manual direction, resend while held |
| `POST /api/tap {"x": 0..1, "y": 0..1}` | Locks onto the face at that point of the picture, or drops the lock |
| `POST /api/effect {"effect": "aim"}` | Picture style: `plain`, `aim`, `night`, `thermal` |

```bash
curl -X POST -d '{"manual": false}' http://192.168.7.2:8080/api/mode
```

> [!WARNING]
> There is no authentication. Anyone who can reach the port can steer the
> servos. Keep the board on networks you trust, or turn the interface off with
> `web_view_port: 0`.

**RTP stream.** Set `outputs.output0.host` in `configs/tracking.yaml` to the
address of the computer that will watch, then run this there. VLC cannot open
this raw RTP stream without an SDP file.

```bash
gst-launch-1.0 udpsrc port=5000 \
  caps="application/x-rtp,media=video,encoding-name=H264,payload=96,clock-rate=90000" \
  ! rtpjitterbuffer latency=0 ! rtph264depay ! avdec_h264 \
  ! autovideosink sync=false
```

### 7. Start It at Boot

With this the tracking starts on its own when the board is powered, with no
password prompt.

```bash
cd /home/gemstone/t3-gem-o1-tracker
sudo cp systemd/object-tracker.service /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now object-tracker

# An open console instead of a login prompt on the screen while the app is off
sudo mkdir -p /etc/systemd/system/getty@tty1.service.d
sudo cp systemd/getty-tty1-autologin.conf /etc/systemd/system/getty@tty1.service.d/autologin.conf
```

The service runs `start_tracking.sh`, which loads the environment, calls
`setup_cameras.sh` itself and starts the app, so step 4 need not be repeated by
hand after every boot.

**Without a camera** the boot goes on as usual. `apps_python/camera_wait.py`
puts a red **KAMERA BAĞLI DEĞİL** (camera not connected) warning on the screen
and probes the sensor again every two seconds. Once the camera is connected the
tracking starts without a reboot. If the sensor sits at another I2C address,
pass it in `CAMERA_I2C` (default `5-0010`).

```bash
systemctl status object-tracker          # is it running
sudo journalctl -u object-tracker -f     # live output
sudo systemctl stop object-tracker       # stop it before running by hand
```

---

## Configuration

One file: **`configs/tracking.yaml`**. Two lines to choose before you start.

```yaml
models:
    model0:
        model_path: /opt/model_zoo/ONR-OD-8420-yolox-s-lite-mmdet-widerface-640x640
        track_mode: lock        # Lock onto one target, or track many
        track_classes: [face]   # Object to track
        enable_tracking: True
```

The face model knows a single class: `face`. To track a whole person or other
objects, switch back to the COCO model:

```yaml
        model_path: /opt/model_zoo/TFL-OD-2020-ssdLite-mobDet-DSP-coco-320x320
        track_classes: [person]
        viz_threshold: 0.6
        servo_aim_y: 0.15       # aim at the top of the box, the head
```

<details>
<summary><b>Trackable classes with the COCO model</b> (COCO-80)</summary>

```
PEOPLE/ANIMALS  person, cat, dog, horse, sheep, cow, elephant, bear, zebra,
                giraffe, bird
VEHICLES        car, truck, bus, motorcycle, bicycle, train, airplane, boat
OBJECTS         backpack, umbrella, handbag, tie, suitcase, bottle, cup, fork,
                knife, spoon, bowl, chair, couch, bed, dining table, toilet, tv,
                laptop, mouse, remote, keyboard, cell phone, microwave, oven,
                sink, refrigerator, book, clock, vase, scissors, teddy bear,
                potted plant
SPORTS          sports ball, frisbee, skis, snowboard, kite, baseball bat,
                skateboard, surfboard, tennis racket
FOOD            banana, apple, sandwich, orange, broccoli, carrot, hot dog,
                pizza, donut, cake
TRAFFIC         traffic light, fire hydrant, stop sign, parking meter, bench
```

Multiple names are allowed (`[person, dog]`); an empty list (`[]`) tracks every
class. Names are resolved through `dataset_info` rather than a hardcoded index,
so the filter stays correct if the model changes. A misspelt name produces a
startup warning listing available names instead of silently tracking nothing.

</details>

<details>
<summary><b>Fine tuning</b></summary>

| Key | Default | What it does |
|---|---|---|
| `viz_threshold` | `0.5` | Detection confidence threshold. Lowering it catches more, and produces more false positives. `0.6` with the COCO person model |
| `hit_counter_max` | `30` | How many frames an id survives without a matching detection (30 at 10 FPS = about 3 seconds) |
| `initialization_delay` | `4` | Frames before an object counts as real — the false positive filter |
| `lock_policy` | `closest_to_center` | Which candidate to lock onto: `closest_to_center`, `largest`, `first` |
| `match_distance` | `diou` | Detection to track matching. `diou` keeps a face that moved more than its own width under the same id. The old behaviour is `iou` |
| `infer_cores` | `1` | How many C7x cores run inference. See [Performance](#performance) below |
| `rotate_180` | `True` | Turns the picture 180° in software for a camera mounted upside down (input setting) |
| `web_view_port` | `8080` | Port of the browser interface, `0` turns it off |
| `display_fb` | `/dev/dri/card0` | Local display output. `""` turns it off |
| `hud_style` | `aim` | Picture style at start: `plain`, `aim`, `night`, `thermal` |

`hit_counter_max` was originally `5` (~0.17 s), short enough that a stationary
person changed identity several times a minute. Every rename breaks anything
downstream that locked onto an id; one second of grace removed the churn.

</details>

<details>
<summary><b>Servo settings</b></summary>

| Key | Default | What it does |
|---|---|---|
| `servo_backend` | `hwpwm` | `hwpwm` hardware PWM, `lgpio` software PWM, `none` turns the servos off |
| `servo_pan_invert`, `servo_tilt_invert` | `False`, `True` | Flip an axis that runs away from the target |
| `servo_aim_y` | `0.5` | Aim point inside the box, fraction of its height from the top. `0.5` for a face, `0.15` for a person |
| `servo_gain` | `0.20` | Fraction of the error corrected per frame. Higher is faster but oscillates |
| `servo_max_step` | `2.5` | Largest move per frame, degrees |
| `servo_deadzone` | `0.03` | Error treated as centred. `servo_deadzone_exit` (`0.05`) is the hysteresis that stops twitching |
| `servo_lead` | `0.10` | Velocity feed forward, seconds. Makes up for the picture's latency, `0` turns it off |
| `servo_search` | `True` | Pan sweep when the target is lost. Range `servo_search_pan`, tilt `servo_search_tilt` |
| `servo_pan_range` | `[-60, 60]` | Range the pan servo may move in. A servo driven into its end stops can jam |

`servo_gain` and `servo_max_step` are given per frame at `servo_ref_fps` (14).
The loop scales every step by the real time between frames, so a different
frame rate needs no retuning.

</details>

---

## Coordinate Output

<div align="center">
  <img src="docs/terminal.svg" width="820" alt="Coordinate output example">
</div>

### How It Is Computed

The centre of the box comes from its corners:

$$
c_x = \frac{x_1 + x_2}{2}
\qquad\qquad
c_y = \frac{y_1 + y_2}{2}
$$

The normalised offset is that centre's distance from the frame centre, divided
by half the frame:

$$
d_x = \frac{c_x - \tfrac{W}{2}}{\tfrac{W}{2}}
\qquad\qquad
d_y = \frac{c_y - \tfrac{H}{2}}{\tfrac{H}{2}}
$$

Here $W \times H$ is the drawing frame, 1280 × 720. The model input size does not
enter this calculation.

<div align="center">
  <img src="docs/coordinates.svg" width="760" alt="What dx and dy mean on the frame">
</div>

> [!CAUTION]
> **The sign of `dy` matters.** The image y axis grows **downwards**, so a
> **positive `dy` means the target is BELOW the centre.** If your tilt servo
> treats "up" as positive, negate `dy` before feeding it; the wrong sign makes
> the loop run away from the target instead of towards it.

`dx` and `dy` are deliberately **not clamped** to `[-1, 1]`: while an object is
briefly occluded the predicted box can drift past the frame edge, and a consumer
is better off seeing that than a value pinned at the border. Drawing is clamped
separately.

### Reading It From Code

```python
# apps_python/post_process.py -> PostProcessTracking
self.tracked_positions = [
    {"id": 3, "dx": -0.42, "dy": 0.11,
     "bbox": [310, 250, 432, 548], "cx": 371, "cy": 399, "age": 47},
]
```

The list is rebuilt every frame rather than mutated in place, so reading it from
another thread is safe.

---

## Status Badge

Top left corner, what the flow is doing right now:

| Badge | Meaning | Colour |
|---|---|---|
| `SEARCHING` | No target, searching | 🔵 |
| `LOCKED id=3` | `lock` mode, locked onto one target | 🟢 |
| `TRACKING: 4 objects` | `multi` mode, 4 objects tracked | 🟢 |

Which mode is configured is printed once at startup, not repeated in the badge.

This badge belongs to `hud_style: plain`. The default `aim` style shows a
Turkish title near the top centre instead:

| Title | Meaning |
|---|---|
| `HEDEF ARANIYOR` (blinking) | No target, searching |
| `HEDEF KILITLI` with `ID 3  %87` | Locked on, with the id and detection confidence |
| `MANUEL KONTROL` | Manual mode, the servos do not follow the target |

The `PAN` and `TILT` readout at the bottom centre gives the servo angles in
degrees.

---

## Performance

Live IMX219 camera, 1920×1080 input, 1280×720 output, hardware H.264 encoding,
`track_mode: lock`, face model:

| Configuration | FPS |
|---|---|
| `infer_cores: 1`, `rotate_180: True` (default, servos connected) | **10.7** |
| `infer_cores: 2`, `rotate_180: True` | 16.5 |

The face model takes a 640×640 input and needs about 54 ms per inference on
one C7x, which makes it markedly slower than the earlier 320×320 COCO model.

`infer_cores: 2` hands frames to the two C7x cores in turn. More frames get
through, but the two cores share DDR bandwidth, so every inference takes longer
and every update comes from a slightly older picture. On the rig that extra
latency made the servos unsteady, so the default is `1`. With two cores use
`servo_gain: 0.15`, `servo_max_step: 1.9` and `servo_motion_delay: 3`.

`rotate_180` turns the picture on the A53. With NumPy this took 52 ms per frame
and halved the frame rate (6.9 FPS); `cv2.flip` does it in 8.8 ms. Mounting the
camera upright and setting `rotate_180: False` removes that cost as well.

<details>
<summary><b>Earlier measurements with the COCO person model</b></summary>

| Input | dl-inference | Total | FPS |
|---|---|---|---|
| Live IMX219 camera | 19.86 ms | 34.33 ms | **29.13** |
| Video file | 19.09 ms | 45.07 ms | 22.19 |

Inference costs the same either way, to within noise. The whole 11 ms gap sits in
the rest of the pipeline: on file input the Wave5 block decodes and encodes at the
same time, while on the camera path the decoder is idle and raw Bayer frames go
straight to the ISP.

The tracking layer itself is almost free: it runs on the A53 but only does IoU
and Kalman arithmetic on a handful of boxes, never touching pixels.

</details>

<details>
<summary><b>Why visual tracking (CSRT/KCF) is not used</b></summary>

"Detect once, then hand off to a visual tracker" is **slower** on this hardware,
because it moves the work off the accelerator and onto a general purpose CPU.
Measured on this board (720p frame, 160×320 box, ms per frame):

| | Full res | 640×360 | 320×180 |
|---|---|---|---|
| CSRT | 375 | 188 | 166 |
| KCF | 217 | 50 | 49 |
| MOSSE | 29 | 7.3 | 1.9 |

With the COCO model the pipeline has ~34 ms per frame in total; CSRT and KCF blow that budget on
their own. Note CSRT barely gets cheaper when the frame shrinks — its cost is
the filter it learns, not the area it scans.

MOSSE with periodic re-detection was built and measured end to end at
**12.59 FPS**. The code remains in `post_process.py` as `track_mode: hybrid` but
is not offered in the config: it only makes sense if you need to track something
the model cannot name.

</details>

---

## Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| **KAMERA BAĞLI DEĞİL** warning on the screen | The IMX219 did not answer on I2C at boot (`failed to read chip id 219`) | Power off, check and reseat the CSI0 ribbon |
| Neither the panel nor HDMI shows anything | Panel overlay present but no panel, `tidss` fails | Connect the panel or drop its overlay from `overlays=` |
| Servos jitter or do not move | GND of the external supply not tied to the board | Connect the servo supply's GND to a board GND pin |
| Board resets while tracking | The servos pull the supply down | External 5 V supply for the servos, at least a 5 V / 3 A adapter for the board |
| `ModuleNotFoundError: edgeai_dl_inferer` | Environment not loaded, or run under `sudo` | `sudo su` → `source /opt/t3-edgeai-env`, do not use `sudo` |
| `Could not get allowed GstCaps of device` | `setup_cameras.sh` not run after a reboot | Run the script again |
| Init looks clean, then a silent `APP: Deinit` | Another process is holding the camera | `pgrep -a -f app_edgeai.py` |
| Hangs at `MEM: Init` / `IPC: Init` | A previous process was `kill -9`ed, TIOVX is wedged | Reboot |
| No coordinate lines printed | The ncurses performance table owns the terminal | Run with `-n` |
| It says `Model Type: detection` — is tracking running? | `task_type` describes what the **model** does; tracking is a post-processing layer | Expected |
| The camera sees a face but does not turn, `MANUEL KONTROL` on screen | A direction was pressed, the app is in manual mode | Press **OTO** on the panel or in the browser, or send `{"manual": false}` to `/api/mode` |
| The servos run to one end and stay there | An axis runs the wrong way, or servos on with a video input | Flip `servo_pan_invert` / `servo_tilt_invert`, use `servo_backend: none` for video |
| Picture upside down | Camera mounted upright but `rotate_180: True` | Set `rotate_180: False` |
| Picture smears into blocks | Player buffer too small, frames being dropped | Do not set the receiver buffer to zero |

---

## Repository Layout

```
apps_python/
    app_edgeai.py       entry point
    config_parser.py    YAML config → flow/subflow objects
    gst_wrapper.py      GStreamer pipeline construction
    infer_pipe.py       inference thread: capture → inference → post-processing
    post_process.py     all post-processing classes, including PostProcessTracking
    path_draw.py        motion trail drawing
    tracking_math.py    matching and target re-acquisition geometry (testable without a camera)
    hud.py              picture styles: plain, aim, night, thermal
    kms_view.py         output to HDMI and the DSI panel through KMS
    fb_view.py          older /dev/fb0 display output
    panel_ui.py         panel buttons: direction, OTO/MANUEL (auto/manual), servo stop
    touch_input.py      panel touchscreen (evdev)
    controls.py         control state shared by the panel and the browser
    web_view.py         browser interface (MJPEG) and HTTP API
    web_ui.html         browser page
    fire.py             fire button game logic
    perf_stats.py       FPS and A53/C7x load box on HDMI
    camera_wait.py      warning on screen without a camera, starts the app once it is in
configs/
    tracking.yaml          live camera in, RTP stream out
    tracking-video.yaml    video file in, video file out
    gst_plugins_map.yaml   per-SoC GStreamer element map (read by the code)
systemd/
    object-tracker.service       start at boot
    getty-tty1-autologin.conf    passwordless console on the screen
tools/
    sim_tracking.py        tries matching settings on recorded boxes
    sim_servo.py           servo loop simulation
    prof_*.py              profiling scripts
install.sh                       one-command install
start_tracking.sh                start script the service runs
docs/
    demo.gif               live tracking demo
    hardware.jpg           board and camera photo
    logo-dark.png          T3 Gemstone logo, dark theme
    logo-light.png         T3 Gemstone logo, light theme
    t3-foundation.svg      T3 Foundation badge
    terminal.svg           coordinate output illustration
    coordinates.svg        dx / dy diagram
```

Camera setup uses `/opt/edgeai-gst-apps/scripts/setup_cameras.sh`; no copy is
kept in this repository.

---

## Licence

See [LICENSE](LICENSE) and [NOTICE](NOTICE).
