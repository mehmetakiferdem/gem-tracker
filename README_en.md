<p align="center">
    <picture>
        <source media="(prefers-color-scheme: dark)" srcset="docs/logo-dark.png" width="40%" />
        <source media="(prefers-color-scheme: light)" srcset="docs/logo-light.png" width="40%" />
        <img alt="T3 Foundation" src="docs/logo-light.png" width="40%" />
    </picture>
</p>

# T3 Gemstone O1 Object Tracker

Hardware accelerated object detection, persistent-identity tracking and position
output on the T3 Gemstone O1.

 [![T3 Foundation](./docs/t3-foundation.svg)](https://www.t3vakfi.org/en) [![Documentation](https://img.shields.io/badge/Documentation-gray?style=flat&logo=Mintlify)](https://docs.t3gemstone.org/en/introduction) [![Board](https://img.shields.io/badge/Board-T3_Gemstone_O1-0b7285?style=flat)](https://docs.t3gemstone.org/en/boards/o1) [![SoC](https://img.shields.io/badge/SoC-TI_AM67A_·_J722S-d9480f?style=flat&logo=texasinstruments&logoColor=white)](https://www.ti.com/product/AM67A) [![Processor SDK](https://img.shields.io/badge/Processor_SDK-11__00__00-5f3dc4?style=flat)](https://www.ti.com/tool/PROCESSOR-SDK-AM67A) [![Python](https://img.shields.io/badge/Python-3.10_·_3.12-3776ab?style=flat&logo=python&logoColor=white)](https://www.python.org/) [![Detection](https://img.shields.io/badge/Detection-C7x_MMA_·_TIDL-2b8a3e?style=flat)](https://software-dl.ti.com/jacinto7/esd/processor-sdk-rtos-jacinto7/latest/exports/docs/c7x-mma-tidl/ti_dl/docs/user_guide_html/index.html) [![Performance](https://img.shields.io/badge/Performance-29_FPS_·_20_ms-2b8a3e?style=flat)](#performance) [![Tracking](https://img.shields.io/badge/Tracking-Norfair_2.3-1864ab?style=flat)](https://github.com/tryolabs/norfair) [![License](https://img.shields.io/badge/License-see_NOTICE-868e96?style=flat)](NOTICE)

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
    TIDL["ssdLite-MobDet-DSP<br/><b>TIDL / C7x-MMA</b>"]:::accel
    NF["Norfair tracking<br/><i>A53</i>"]:::cpu
    COORD["dx · dy · id · age"]:::out
    ENC["v4l2h264enc<br/><i>Wave5 hardware</i>"]:::hw
    NET["RTP / UDP → viewer"]:::out

    CAM --> ISP --> MS
    MS -->|1280×720| DRAW
    MS -->|320×320| TIDL
    TIDL --> NF
    DRAW --> NF
    NF --> COORD
    NF --> ENC --> NET

    classDef hw fill:#0b7285,stroke:#0b7285,color:#fff
    classDef accel fill:#2b8a3e,stroke:#2b8a3e,color:#fff
    classDef cpu fill:#5f3dc4,stroke:#5f3dc4,color:#fff
    classDef buf fill:#495057,stroke:#495057,color:#fff
    classDef out fill:#d9480f,stroke:#d9480f,color:#fff
```

Every frame goes through object detection on the C7x accelerator. The resulting
boxes are matched across frames so each object keeps a **persistent identity**,
and each object's **normalised offset from the frame centre** (`dx`, `dy`) is
drawn on screen, printed to the terminal, and exposed to code.

That coordinate output *is* the error signal of a pan/tilt servo loop: `0.0`
when the target is centred, `+1.0` at the right edge, `-1.0` at the left.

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
| **Tracked object selection** | Any of the 80 COCO classes can be chosen: `person`, `car`, `dog`, `bottle`. Selection is by name, not by a fixed index. |
| **Position output** | Resolution independent `dx` and `dy`, plus the `bbox`, `cx`, `cy` and `age` fields |
| **Hardware accelerated** | Detection runs on the C7x, image processing and scaling on the VPAC, H.264 encoding on the Wave5. The A53 core only does bookkeeping. |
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
| DSI panel (RPi 7") | **DSI** connector | Touch and backlight controller on I2C 3, address `0x45` |
| HDMI display (optional) | **HDMI** output | Runs at its own mode alongside the panel, can be plugged in later |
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

For the camera, the accelerators, the servo PWM and the panel, the `overlays=`
line in `/boot/uEnv.txt` should read:

```text
overlays=k3-am67a-t3-gem-o1-csi0-imx219.dtbo k3-am67a-t3-gem-o1-edgeai-apps.dtbo k3-am67a-t3-gem-o1-pwm-epwm1-gpio6-gpio13.dtbo k3-am67a-t3-gem-o1-dsi-rpi-7inch-panel.dtbo
```

> [!IMPORTANT]
> With the panel overlay in place but no panel connected, the display driver
> (tidss) never comes up and HDMI stays dark too. For HDMI only, drop
> `k3-am67a-t3-gem-o1-dsi-rpi-7inch-panel.dtbo` from the line.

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
| Camera | Must be reachable by the board. |
| `t3-gem-o1-edgeai` package | Installed separately, not part of the board image |
| Norfair library | Installed in step 2 |

### One-Command Install

`install.sh` does every step below in one go: the Edge AI package, the Python
dependencies, the overlays and starting at boot. It asks for your password if
you are not root. Running it again is safe; it skips what is already there.

```bash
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

### 3. Enable the C7x Overlay

The accelerators are brought up by a device tree overlay. Append
`k3-am67a-t3-gem-o1-edgeai-apps.dtbo` to the **end** of the `overlays=` line in
`/boot/uEnv.txt`, separated by a space:

```bash
sudo nano /boot/uEnv.txt
```

```text
overlays=<other overlays...> k3-am67a-t3-gem-o1-edgeai-apps.dtbo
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
and writes an annotated copy instead of streaming. Point its `source` at your own
clip and keep the input at 1920×1080.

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

### 6. View the Stream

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
        track_mode: lock        # Lock onto one target, or track many
        track_classes: [person] # Object to track
        enable_tracking: True
```

<details>
<summary><b>Trackable classes</b> (COCO-80)</summary>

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
| `viz_threshold` | `0.6` | Detection confidence threshold. Lowering it catches more, and produces more false positives |
| `hit_counter_max` | `30` | How many frames an id survives without a matching detection (30 at 30 FPS = 1 second) |
| `initialization_delay` | `4` | Frames before an object counts as real — the false positive filter |
| `lock_policy` | `closest_to_center` | Which candidate to lock onto: `closest_to_center`, `largest`, `first` |

`hit_counter_max` was originally `5` (~0.17 s), short enough that a stationary
person changed identity several times a minute. Every rename breaks anything
downstream that locked onto an id; one second of grace removed the churn.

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

---

## Performance

1920×1080 input, 1280×720 output, hardware H.264 encoding, `track_mode: lock`:

| Input | dl-inference | Total | FPS |
|---|---|---|---|
| Live IMX219 camera | 19.86 ms | 34.33 ms | **29.13** |
| Video file | 19.09 ms | 45.07 ms | 22.19 |

Inference costs the same either way, to within noise. The whole 11 ms gap sits in
the rest of the pipeline: on file input the Wave5 block decodes and encodes at the
same time, while on the camera path the decoder is idle and raw Bayer frames go
straight to the ISP.

Detection dominates the frame budget. The tracking layer itself is almost free:
it runs on the A53 but only does IoU and Kalman arithmetic on a handful of boxes,
never touching pixels. Detection runs on the C7x and does not occupy the A53 at
all.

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

The pipeline has ~34 ms per frame in total; CSRT and KCF blow that budget on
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
    camera_wait.py      warning on screen without a camera, starts the app once it is in
configs/
    tracking.yaml          live camera in, RTP stream out
    tracking-video.yaml    video file in, video file out
    gst_plugins_map.yaml   per-SoC GStreamer element map (read by the code)
systemd/
    object-tracker.service       start at boot
    getty-tty1-autologin.conf    passwordless console on the screen
install.sh                       one-command install
start_tracking.sh                start script the service runs
docs/
    demo.gif               live tracking demo
    hardware.jpg           board and camera photo
    logo-dark.png          project logo, dark theme
    logo-light.png         project logo, light theme
    t3-foundation.svg      T3 Foundation badge
    terminal.svg           coordinate output illustration
    coordinates.svg        dx / dy diagram
```

Camera setup uses `/opt/edgeai-gst-apps/scripts/setup_cameras.sh`; no copy is
kept in this repository.

---

## Licence

See [LICENSE](LICENSE) and [NOTICE](NOTICE).
