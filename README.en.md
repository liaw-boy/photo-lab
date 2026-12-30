<p align="center">
  <img src="assets/icon_1024.png" width="128" height="128" alt="Photo_Lab icon">
</p>

<h1 align="center">Photo_Lab</h1>

<p align="center">
  Adds a border and a line of camera details to photos and saves them as JPEGs for Instagram.<br>
  All photo work happens on your Mac. Nothing is uploaded.
</p>

<p align="center">
  <a href="../../releases/latest"><b>Download</b></a> ·
  <a href="#install">Install</a> ·
  <a href="#features">Features</a> ·
  <a href="#your-own-logos-and-fonts">Logos</a> ·
  <a href="#updates-and-going-back">Updates and going back</a> ·
  <a href="#privacy-and-network">Privacy</a> ·
  <a href="README.md">繁體中文</a>
</p>

<p align="center">
  <img src="docs/images/examples.jpg" alt="Three sample outputs: a white border with the classic layout, rounded corners with two centred lines, and a blurred background with one centred line" width="860">
</p>

<p align="center">Real output of three border styles, made with the 1.2.0 renderer. The photo is drawn and the camera details are made up.</p>

## Install

You need macOS 14 or later on a Mac with Apple silicon. The interface is in Traditional Chinese.

1. Download `PhotoLab-<version>-macOS.dmg` from [Releases](../../releases/latest), open it and drag `PhotoLab.app` into Applications. There is also a `.zip`.
2. macOS blocks the first launch because the app is not notarized by Apple.
   - **macOS 15 or later**: press Done, then go to System Settings > Privacy & Security and press Open Anyway near the bottom.
   - **macOS 14**: right-click the app, choose Open, then press Open again.
3. Brand logos and fonts are not included because of trademarks and licences. See [Your own logos and fonts](#your-own-logos-and-fonts).

## How to use

1. Press 加入資料夾… (Add folder), pick the folder with your photos, and tick the ones you want in the strip.
2. Choose the ratio, width and background of the border, then a layout for the camera details. The preview on the right updates as you go.
3. Choose an output folder and press 匯出勾選的照片 (Export ticked photos). Your original photos are not changed.

## Features

- **Borders**: ratios from 9:16 to 16:9, adjustable width, white or blurred background, rounded corners.
- **Camera details**: six ready layouts. Choose which of model, lens, focal length, exposure and date to show.
- **Layout editor**: drag the logo, model, lens, exposure, date or your own text into the left, middle or right block, and set size, colour and weight for each line. Layouts can be exported and imported.
- **Working with many photos**: several source folders, presets, and export of all ticked photos in one go.
- **Output**: full resolution, JPEG 4:4:4 with the ICC colour profile.

## Existing files

The output of `IMG_1234.jpg` is called `IMG_1234_ig.jpg`. Every output remembers which photo it was made from, so a file made from a different photo with the same name is never overwritten; the new one gets the next free number.

When a photo already has an output, the app asks what to do each time. You can also set it to always keep both, overwrite, or skip.

Give different versions of one photo (such as colour and black and white) different file names. In two folders under the same name they count as the same photo. Outputs made before 1.2 carry no source and are matched by name only.

## Your own logos and fonts

1. Create and open the folder:

   ```sh
   mkdir -p ~/Library/Application\ Support/Photo_Lab/logos
   open ~/Library/Application\ Support/Photo_Lab/logos
   ```

2. Put in PNG files named after the brand in lowercase letters and digits only, such as `canon.png`, `sony.png` or `omsystem.png`.
3. Use a dark logo on a transparent background, under 5 MB. For the blurred background you can add a light version, such as `sony_dark.png`.
4. Switch the layout or reopen the app. A brand without a file is shown as text.

Fonts (`.ttf`, `.otf`, `.ttc`) go in `~/Library/Application Support/Photo_Lab/fonts/`. Use only files you have the right to use.

## Updates and going back

- **Update**: since 1.1.0 the app checks once a day and shows what is new. It installs only after you press install, and only if the EdDSA signature is valid. From 1.0.x, install a newer version by hand once.
- **What changed**: see [CHANGELOG.md](CHANGELOG.md) and [Releases](../../releases).
- **Go back**: quit the app, download the older version from [Releases](../../releases) and replace the app in Applications. Versions from 1.2.0 have a dmg; 1.1.0 and earlier only have a zip, which you unzip first. When the update window appears, choose "Skip This Version".
- **Before changing versions**: copy `~/Library/Application Support/Photo_Lab/`. It holds your settings, presets and source key.

## Privacy and network

- Photos are read, edited and saved on your Mac only.
- The only network connection is the daily update check on GitHub, which sees your IP address and the app version.
- Outputs contain no GPS position and no camera serial number.
- Each output carries a source ID made with a key that stays on your Mac. The file name, path and shooting details cannot be read from it. Two pictures made from the same original on the same Mac have the same ID, so a person who has both can tell.

Settings, the source key, logos and fonts are in `~/Library/Application Support/Photo_Lab/`; thumbnails are in `~/Library/Caches/Photo_Lab/`. Delete both to start fresh. Without the old source key, earlier outputs are no longer recognised; new exports get a new number and overwrite nothing.

## Known limits

- Version 1.2.0 reads JPEG, PNG and TIFF. It does not read HEIC or RAW files.
- Output is JPEG only.

## Build and test

You need the Xcode command line tools with Swift 6.

```sh
cd swift/PhotoLab
./run.sh                     # build the release version and start it
swift test                   # unit tests
./package.sh                 # dist/PhotoLab.app, zip and dmg, without logos
```

There is also a Python version in `python/`, which runs on other systems and is the reference for the output (Python 3.12 with Tk 9 recommended):

```sh
python3 -m venv .venv && .venv/bin/pip install -r python/requirements.txt
.venv/bin/python python/ig_border_gui.py
```

## Licence and trademarks

The project has no licence yet.

It is not connected with or endorsed by Canon, Sony, Nikon, Fujifilm or any other camera maker. Brand names are used only to name camera models and belong to their owners.
