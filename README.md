# SilentVane

Detects, decodes, records and locates LoRa transmissions in the US 902–928 MHz band on a
Raspberry Pi 4 or 5. It only receives. It works with a KrakenSDR, an RTL-SDR, a HackRF or an Ettus
USRP B205mini; **Planchette**, its direction finding, takes bearings with the KrakenSDR's five
antennas (with any other radio, it guides a hunt with a directional antenna).

Status: the monitor receives, decodes and decrypts real Meshtastic packets (default channel) with
a B205mini and with a KrakenSDR. LoRaWAN and MeshCore have only been tested on simulated packets,
and so have GPS, finding a transmitter with a directional antenna, and the KrakenSDR's bearings
against a transmitter in a known direction. The RTL-SDR and HackRF drivers are tested against
simulated radios only: no RTL-SDR dongle or HackRF has been tried yet.

## Install

On a Raspberry Pi 4 or 5 with 64-bit Raspberry Pi OS (Lite is enough), or on another Debian or Ubuntu
computer, run this one line:

    curl -fsSL https://raw.githubusercontent.com/baggedlunch12/silentvane/main/install.sh | bash

It asks for your password, to install the packages it needs. Then plug in the radio and start it:

    silentvane start

It prints the address to open on a phone or laptop on the same network. No radio yet? Use
`silentvane start --demo`; its first start takes a few minutes, while it makes the signals.

- **Android app:** open [this download](https://github.com/baggedlunch12/silentvane/releases/download/android/silentvane.apk)
  on the phone, then open the file and allow installing from the browser. It needs Android 8 or later.
- **What the line does:** it runs [install.sh](install.sh), which installs packages with `apt`, downloads
  SilentVane into `~/silentvane`, builds it, lets you use the radio without being root, and adds the
  `silentvane` command. Read it first if you like.
- **Tested on** clean Debian 13 (which Raspberry Pi OS is based on), Debian 12 and Ubuntu 24.04, all
  64-bit ARM.
- **To update:** run the same line again, then `silentvane restart`. What you collected stays.
- **B205mini:** plug it in before installing, or end the line with `| bash -s -- --b205`. Its driver is
  large, so it is left out otherwise. Connect a 902–928 MHz antenna to **RX2**, and the radio to a
  blue USB 3 port.
- **To remove it:** `silentvane stop`, then delete `~/silentvane` and `/usr/local/bin/silentvane`.
  Everything you collected is in `~/silentvane/data`: copy that first if you want to keep it.

The parts also run one by one, from `~/silentvane`:

    ./monitor.py                     # cycle through the bands, 60 s each
    ./monitor.py --band meshtastic   # stay on one
    ./monitor.py --report            # summary
    make test                        # simulated signals, no radio needed (page checks need nodejs)

## KrakenSDR

Every program takes `--radio kraken` to use a KrakenSDR instead of the B205mini:

    ./monitor.py --radio kraken --band meshtastic --gain 40
    ./web.py --lan --radio kraken

- Give it its own 5 V supply of at least 2.4 A on the power port; the data port carries no power.
- The monitor and the survey use channel CH0 (serial 1000) as a single receiver. Direction
  finding uses all five; see below.
- It covers 24–1766 MHz and up to 2.4 MS/s, so `survey.py` steps 2 MHz at a time (more steps
  than the B205mini) and cannot reach 2.4 GHz. Gain is 0–49.6 dB, in the tuner's own steps.
- Samples are 8-bit, against 12-bit on the B205mini, so a strong nearby node limits how weak a
  signal can still be heard. The B205mini also has the better front end; use it where it matters.
- The library unloads the TV-tuner driver by itself. It prints `PLL not locked!` once as it sets
  up the radio, before tuning to the band; that one is harmless.

## Sweeping wider ranges

    ./survey.py                                  # all of 902–928 MHz
    ./survey.py --range 433 --range 868 --fast   # also 2.4g, or any LOW-HIGH in MHz
    ./survey.py --report

`survey.py` listens for 2 s at each step, so unlike `monitor.py` it samples the air rather than
hearing everything. On a Pi 4 a step takes about 15 s to process; `--fast` is much quicker but
misses LoRa weaker than the noise. Each range needs an antenna made for it.

- **LoRa**: searches every common SF and bandwidth. Packets strong enough to see are also
  recognised with unknown settings, from the length of their repeating preamble and their width.
- **Everything else**: each burst's frequency, width, duration and strength go in the `bursts`
  table, with short recordings in `data/bursts/`. They are not classified yet; these recordings
  are meant to become training data for that.

| band | centre | width | looks for |
|---|---|---|---|
| meshtastic | 906.875 MHz | 1 MHz | SF7–11 / 250 kHz, SF11 / 125 kHz |
| lorawan | 904.6 MHz | 2 MHz | US915 sub-band 2 uplinks |
| meshcore | 910.525 MHz | 1 MHz | SF7–8 / 62.5 kHz, SF10–11 / 250 kHz |

Bands are defined at the top of `monitor.py`. A signal outside them is not seen.

Each packet adds a row to `data/detections.db` (time, frequency, SF, bandwidth, SNR, sync word,
airtime) and a SigMF recording in `data/clips/`; the oldest recordings go once they reach 5 GB
(`--max-mb`). The network name comes from the sync word, so it is a strong hint, not proof.

## Decoding

Every packet whose checksum is right is decoded (`protocols.py`); the faintest are logged without,
because finding a packet takes less signal than reading it.

| Traffic | What is read |
|---|---|
| Meshtastic, default channel of any preset (public key) | Everything: text, positions, node names and hardware, battery and telemetry, routes, neighbours |
| Meshtastic, a channel whose key you add | Everything |
| Meshtastic direct messages, other private channels | The header only: sender, receiver, hops, the relay heard |
| MeshCore adverts | Name, role, position; checked by their signature |
| MeshCore public channel, or one whose key you add | Sender name and text; checked by their MAC |
| LoRaWAN | Header only: device address, frame count, port; join requests give the device EUI |

Nothing is cracked: it reads what any radio on those channels reads. Results are labelled
*verified* (a key or signature proves them), *header* (contents encrypted for someone else) or
*candidate* (the structure fits, nothing proves it).

Add channel keys in `data/keys.json`:

    {"meshtastic": [{"name": "MyChannel", "psk": "base64 key"}],
     "meshcore": [{"name": "Team", "key": "base64 key"}]}

With `"contents": false` in that file, nothing is decrypted and only headers are kept. Reading
other people's messages can be restricted by law where you are: that switch is there for when it is.

Tested in simulation for SF7–12 at 62.5, 125, 250 and 500 kHz; on the air, so far only SF11 at
250 kHz (Meshtastic LongFast). 41.67 kHz is not supported. One channel is watched at a time
(a band of 1–2 MHz), not the whole 26 MHz band at once.

## Other radios

| Radio | `--radio` | Covers | Rate here | Gain | Needs |
|---|---|---|---|---|---|
| KrakenSDR | `kraken` | 24–1766 MHz | 2.4 MS/s | 0–49.6 dB | `librtlsdr0`, or `librtlsdr2` on Ubuntu 24.04 |
| RTL-SDR dongle (Blog V3/V4, NooElec…) | `rtlsdr` | 24–1766 MHz | 2.4 MS/s | 0–49.6 dB | the same |
| HackRF One | `hackrf` | 1–6000 MHz | 6.5 MS/s | 0–102 dB (LNA, then VGA) | `python3-soapysdr soapysdr-module-hackrf` |
| B205mini | `b205` | 70–6000 MHz | 6.5 MS/s | 0–76 dB | `uhd-host python3-uhd` |

- The RTL-SDR is used exactly as one KrakenSDR channel is, so what is said above about 8-bit
  samples and 2 MHz survey steps holds for it too.
- The HackRF's own amplifier stays off, so a strong nearby transmitter cannot damage it. Below
  4 MS/s it runs at 4 MS/s and the samples are filtered and thinned on the Pi, since its filters
  are made for 2–20 MS/s; that costs about a third of one core.
- Other SoapySDR radios (Airspy, SDRplay, LimeSDR, PlutoSDR) each need a few lines in `sdr.py`.

## Starting it

The installer adds the `silentvane` command, which runs from any folder:

    silentvane start          # finds the radio plugged in, starts, and opens the page in the browser
    silentvane start --demo   # simulated signals, no radio needed
    silentvane status         # is it running, and its address
    silentvane open           # open the page again
    silentvane log            # follow what it prints
    silentvane restart        # again, with the same options
    silentvane stop
    silentvane field          # for use away from home, see below

Everything is on one page, port 9393: collecting and decoding, and Planchette in its own tab. It
opens the default browser where there is a screen, and always prints the address (most terminals
make it clickable); over SSH, open that address on the laptop or phone. It runs in the
background, so the terminal can be closed.

With several radios plugged in it takes the KrakenSDR first, then the B205mini, HackRF and
RTL-SDR; `--kraken`, `--b205`, `--hackrf` or `--rtlsdr` chooses. Other options go to `web.py`
unchanged (`--gps /dev/ttyUSB0`, `--size 0.12`, `--port 9400`); `--local` keeps it to this
computer only, and `--no-browser` only prints the address.

## Field mode: away from home

For a ruck or a car: no internet, no keyboard, only a phone. Once, at home (Raspberry Pi OS, or
another system with NetworkManager):

    silentvane field on

It asks for your password, then for a password for the Pi's own Wi-Fi. Choose a strong one: whoever
joins can use the page, which has no password of its own. From then on:

- **SilentVane starts when the Pi gets power,** and collects with the settings used last (the first time:
  Meshtastic). It starts again by itself if the radio drops out, until someone presses Stop.
- **Where none of its known Wi-Fi networks is in reach, the Pi makes its own,** called SilentVane, about a minute
  after power-up. Join it with the phone, choose to stay on it without internet, and open
  http://10.42.0.1:9393 or the app, which finds it by itself. With no phone on it for ten minutes, the Pi
  looks for a known network for half a minute, so it comes back to yours at home.
- **The phone sets the Pi's clock.** A Pi without a clock battery does not know the time off the internet;
  the first page opened sets it, and what was already recorded since power-up is corrected.

Try it at home with `silentvane field now`, and go back with `silentvane field home` or by restarting the
Pi. `silentvane field off` undoes it all. The Pi's Wi-Fi can be seen by anyone near, unlike the radio, which
only listens. Without internet, links to OpenStreetMap do not open; Planchette's own map needs none.

Before cutting the power, tap the power icon at the top right (shown in field mode) or press the Pi's
own power button, and wait until the page says Off: this protects the card. The KrakenSDR has its own power cable and runs until
you unplug it. The Pi starts again when you plug it back in.

## ATAK

SilentVane can draw on the map of ATAK, with no plugin to install. Tick **ATAK feed** on the System (gear icon) or Planchette tab, and
every phone on the same network with ATAK open shows:

- **nodes that report a position**, with their name, when they were last heard, and how far off the position may be
  (Meshtastic rounds it unless its owner chose otherwise);
- **the line of bearing** to the signal Planchette follows, and the bearings you saved. How far to go along a line
  is not known: they are all drawn 5 km long;
- **where saved bearings cross**, with a circle the transmitter is probably in.

A line needs two things besides a bearing: where you are, and which way the antennas face. The Android app gives both:
on the Planchette tab (which has the same tick box) switch on the compass, then open ATAK. The app goes on in the
background, with a notification to stop it, as long as "ATAK feed" is ticked. Without a compass the line is yellow
instead of red, and its name says which way it assumes the antennas face: north, or what you set on the Planchette tab.
A line stays for ten minutes, or until the next bearing.

In field mode, have the phones join the SilentVane Wi-Fi. They have no internet there, so download the map of the
area in ATAK first. If nothing appears, check in ATAK that Settings, Network Connections, Manage Inputs has the default
`0.0.0.0:4242:udp` and `239.2.3.1:6969:udp` switched on. Everyone on the network can see what is sent, so use it only
on a network you trust. `cot.py` writes the messages, in Cursor on Target, the format WinTAK and iTAK read too. They follow
the examples published with ATAK's source.

## Web page

    ./web.py --demo   # try it with simulated signals
    ./web.py          # this computer only, http://localhost:9393
    ./web.py --lan    # also from other devices on your network; it prints the address to open

While it collects, the page shows a live spectrum and waterfall. Its tabs: **Overview** (controls,
spectrum, signals over time), **Messages** (what decoded packets say), **Nodes** (every node heard,
its name, battery and reported position, and a **DF** link that starts direction finding on it),
**Packets**, **Other** signals, and **Planchette** (direction finding). The gear opens **System** (radio,
temperature, storage, ATAK feed, log). On a phone the tabs sit along
the bottom. "Add to Home screen" (or Chrome's "Install") opens it like an app.

### Android app

[Download silentvane.apk](https://github.com/baggedlunch12/silentvane/releases/download/android/silentvane.apk) on the
phone and open it (allow installing from the browser when asked). The app finds the receiver on
the Wi-Fi network the phone is on (or you type its address), shows its pages full screen, keeps the screen on,
and lends the phone's GPS and compass to direction finding, so the receiver needs neither
(also while [ATAK](#atak) is in front, if you ask for that).
The radio stays on the Pi or Gateworks board: Android cannot drive a KrakenSDR or a B205mini.
GitHub builds the APK (`.github/workflows/android.yml`) whenever `android/` changes.

To update it, uninstall the old app, then install the new APK. Each build is signed with a
throwaway key, so Android will not install one over another; uninstalling loses nothing but the
receiver's address, which the app finds again. To update in place instead, give the workflow a
fixed key as two repository secrets, `ANDROID_KEYSTORE_BASE64` (a PKCS12 keystore, base64, key
alias `lora-monitor`) and `ANDROID_KEYSTORE_PASSWORD`; keep a backup of that keystore, since
every later build must be signed with it.

Start and stop the monitor, browse signals, view recordings as spectrograms, and label the ones
that are not LoRa. With `--lan`, anyone on your network can do all of that: there is no password,
so never forward the port to the internet.

## Direction finding: Planchette

Open the **Planchette** tab on the web page (`/df`; practise with `--demo`). Pick a signal, point a
directional antenna, and measure the strength in at least four directions, better eight. The page
works out the bearing; bearings from two or more places give a location.

- `df.py` follows one signal and reports each packet's strength about half a second to a second
  after it is received (longer for slow settings). It works for other signals too, by strength alone.
  A Pi 4 can follow up to 500 kHz; for a wider signal that is not LoRa, follow 500 kHz inside it.
- Strength is in dB with the receiver gain taken off. It is not calibrated to dBm.
- The stated accuracy covers measurement scatter, not reflections, which can be far worse.
- With an antenna you turn by hand, compass directions are typed in.

### With a KrakenSDR's five antennas

    ./web.py --lan --radio kraken --array circle --size 0.1

Each packet gives a line of bearing by itself: no turning an antenna. Mount the plate with ANT0
facing forward. The page shows the line with straight ahead at the top, as degrees left or right.
Save a bearing, then save another from a different place to get a location on the map.

- **Array**: five identical antennas in a circle, ANT0 to ANT4 on CH0 to CH4, clockwise seen
  from above (the KrakenSDR guide's order), `--size` the radius in metres; or `--array line`
  with `--size` the spacing, ANT0 on the left when facing the way it points. A line cannot
  tell front from back. Neighbours must be under half a wavelength apart (16.5 cm at 906 MHz);
  a 10 cm radius suits 900 MHz. All five cables must be the same length, within a centimetre.
- **Base**: `hardware/kraken_base.scad` holds the five at a 10 cm radius on a camera tripod, under one
  continuous metal sheet that is their ground plane. One piece (240 mm), or front, back and two splices.
  The tripod screws into a 1/4"-20 hex nut (7/16" wide), slid into the hub from the side, a corner first.
  In files from before 2026-12-21 the nut stops 1.5 mm short of the screw: file 1 mm off its three leading corners.
  - `kraken_base_*.stl`: the whips on their magnetic bases, on adhesive steel sheet.
  - `kraken_base_sma_*.stl`: no magnetic bases. Five SMA female–female bulkheads go up through 6.6 mm holes,
    thread at least 9 mm above the flange. Their nuts clamp the sheet on top, which bonds the cable shields to it.
    The KrakenSDR whips screw straight on top, collapsed for 900 MHz, and the matched cables underneath.
    Printed and fits; below with three whips on, before its metal sheet.

    ![The SMA base, printed, with three whips](hardware/kraken_base_sma_printed.jpg)
- **Turning**: every packet measures the direction again, so the line is right when it is heard. For
  it to follow you between packets, something must sense the turn: in the Android app, switch on
  **Compass** and fix the phone so it turns with the plate (flat with its top edge forward, or
  upright with its back forward). Browsers do not give a page the compass over plain http.
- **Saving without a compass**: type which way you are facing beside **Save bearing**.
- **Calibration**: the KrakenSDR's noise source, switched on for about half a second, lines the
  channels up and measures their phases; again after 10 s, then every 30 s, or after a gain
  change or lost samples. Packets in those moments are missed.
- The standard librtlsdr leaves the tuners' frequency synthesizers dithering, so each channel
  drifts a fraction of a hertz from CH0 (a multiple of about 0.072 Hz). The drift is measured
  at each calibration and taken out; between calibrations it holds the phases within about
  3–6°. KrakenRF's own librtlsdr can turn the dithering off, which this does not use yet.
- Bearings come from MUSIC, using the strongest 15% of the signal's time-frequency cells, so
  LoRa packets below the noise still give them: in simulation, within 2° at −15 dB SNR. Each
  has a quality in dB; under 2 dB (pure noise reaches 1.5) it is left out. When combining,
  bearings far from the rest, mostly reflections, are left out.
- A Pi 4 keeps up with five channels at 1 MS/s (about 40% of its time).
- Each packet is decoded once it ends, and its bearing is labelled with the node that transmitted
  that copy: the sender if heard directly, otherwise the relay. A node's **DF** link uses only
  that node's bearings.
- Bearings under 5 dB quality are drawn faint and never used for the line or for saving.

A USB GPS (NMEA over serial) is logged while the web page runs, or with `./gps.py`. If it is not
found by itself, use `./web.py --gps /dev/ttyUSB0`. Positions are in the `track` table and are
matched to packets by time.

### Carrying it in a ruck

![The ruck panels, wired](hardware/ruck_panel_wired.png)

`hardware/ruck_panel.scad` (and its STL files) is a pair of 3D-printable panels for the MOLLE webbing
inside a ruck: one for a Pi 5 in an Argon NEO 5 case, one for the KrakenSDR. All four
parts have been printed and fit; below are the plates with both cases. They have been used in a ruck away from home.
The short data cable and the cooling in a closed ruck have not been checked yet.

![The printed plates, with a Pi 5 and a KrakenSDR strapped in](hardware/ruck_panel_printed.jpg)

- Each panel is a **plate** that holds the case and a **guard** that covers it. The Pi's guard has
  a place for a 40 mm fan. Side by side they take 288 × 162 mm and are 54 mm deep. The largest part is
  188 × 162 mm; all four print without supports. Use PETG or ASA.
- Two versions, with everything in the same place: separate panels (`ruck_panel_pi_*.stl` and
  `ruck_panel_kraken_*.stl`) for a bed of 200 mm or more, which can also go one above the other, or one panel for both
  (`ruck_panel_both_*.stl`) for a bed of 300 mm or more. The one-piece version has not been printed yet.
- The antenna sockets point up and the plugs down. The data cable between the two is a short one,
  USB-A to USB-C with 90° plugs, about 10 cm long; USB 2.0 is enough. The pairs of small slots below the cases are for
  cable ties that hold the cables in place. The Pi's power cable needs a 90° USB-C
  adapter.
- The KrakenSDR's sizes come from KrakenRF's drawings, and its panel fits both its older case and the
  newer one with two horns. The Argon case was measured: 71.25 × 94.65 × 30.25 mm. The 90° plugs may
  stick out up to 19.5 mm.
- To hold the guards on: eight M4 × 12 mm countersunk bolts (10 mm also works, 16 mm is too long) and
  eight M4 heat-set inserts, about 8 mm long, for a 5.6 mm hole. Melt them into the ends of the guards'
  posts with a soldering iron. Also needed: 25 mm strap.
- The fan is optional: both cases have their own, and this one only clears warm air out of a closed ruck.
  Add it if the Pi gets close to 80 °C. It is a 40 × 40 × 10 mm, 5 V fan with a USB plug, such as the
  Noctua NF-A4x10 5V PWM, held by four M3 × 20 mm bolts and lock nuts. Mount it on the inside of the
  guard's top wall, blowing out.
- The power bank goes at the bottom of the ruck or in a side pouch. It must give 5 V at 3 A on two
  USB-C ports at once; keep its cables short and thick, so the voltage holds up. In a first run,
  about two hours of collecting took a 24,000 mAh bank from full to about 80 %, so expect very roughly 8 to 10 hours.

## Files

`install.sh` installs and updates SilentVane, `silentvane` starts and stops it, `field.sh` is field mode, `monitor.py` runs the B205mini, `kraken.py` the KrakenSDR and RTL-SDR, `sdr.py` the HackRF, `doa.py` turns five channels into a bearing, `lora_dsp.py` and `kernel.c` find LoRa with known settings, `bursts.py` finds any burst and LoRa
with unknown settings, `web.py`, `web.html` and `df.html` are the web pages,
`decode.py` turns LoRa symbols into bytes, `protocols.py` reads Meshtastic, MeshCore and LoRaWAN, `nodes.py` lists the nodes heard, `df.py` and `dfsession.py` do the direction finding, `cot.py` feeds ATAK, `gps.py` reads the GPS, and `synth.py` makes test signals. `android/` is the Android app, `static/` the app manifest and icons, and `hardware/` the 3D-printable antenna base and ruck panels.

## License

[MIT](LICENSE)
