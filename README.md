<a id="readme-top"></a>
<div align="center">
  <a href="https://github.com/Desktop-Tooling/multimux/graphs/contributors"><img src="https://img.shields.io/github/contributors/Desktop-Tooling/multimux.svg?style=for-the-badge" alt="Contributors"></a>
  <a href="https://github.com/Desktop-Tooling/multimux/network/members"><img src="https://img.shields.io/github/forks/Desktop-Tooling/multimux.svg?style=for-the-badge" alt="Forks"></a>
  <a href="https://github.com/Desktop-Tooling/multimux/stargazers"><img src="https://img.shields.io/github/stars/Desktop-Tooling/multimux.svg?style=for-the-badge" alt="Stargazers"></a>
  <a href="https://github.com/Desktop-Tooling/multimux/issues"><img src="https://img.shields.io/github/issues/Desktop-Tooling/multimux.svg?style=for-the-badge" alt="Issues"></a>

  <h1>multimux</h1>
  <p>Multichannel audio mixdown tool for video files powered by ffmpeg — native D desktop app with <code>tgc</code>, <code>dui</code>, <code>dew</code>, and lossless video passthrough (<code>-c:v copy</code>).</p>
  <p>
    <a href="https://desktop-tooling.github.io/multimux/">Website &amp; Docs</a>
    &middot;
    <a href="https://github.com/Desktop-Tooling/multimux/issues">Report Bug</a>
    &middot;
    <a href="https://github.com/Desktop-Tooling/multimux/issues">Request Feature</a>
  </p>

  <img src="resources/icon.png" alt="multimux Logo" width="128" height="128" />
</div>

<details>
  <summary>Table of Contents</summary>
  <ol>
    <li>
      <a href="#about-the-project">About The Project</a>
      <ul>
        <li><a href="#built-with">Built With</a></li>
      </ul>
    </li>
    <li><a href="#getting-started">Getting Started</a></li>
    <li><a href="#usage">Usage</a></li>
    <li><a href="#explanation">Explanation</a></li>
    <li><a href="#changelog">Changelog</a></li>
    <li><a href="#contributing">Contributing</a></li>
    <li><a href="#contact">Contact</a></li>
  </ol>
</details>

## About The Project

Screen-recording apps (OBS, ShadowPlay, etc.) often capture mic, game, and voice chat on separate discrete tracks. Standard media players and upload platforms usually only play Track 1. **multimux** mixes selected tracks down to Track 1 using FFmpeg `amix` while copying the video stream bit-for-bit (`-c:v copy`), with zero video quality loss.

<p align="right">(<a href="#readme-top">back to top</a>)</p>

### Built With

* **Native UI & Runtime** — [![D Language][Dlang.org]][Dlang-url] (`tgc` thread-local GC, `dew` Vello GPU renderer, `dui` components, `app-essentials` updates & diagnostics)
* **Installer** — [Ibex](https://github.com/dev-centr/ibex-install-builder) (`installer.kdl` -> Windows NSIS setup + `osh-shim`)
* **Media Engine** — [![FFmpeg][FFmpeg.org]][FFmpeg-url] / FFprobe

<p align="right">(<a href="#readme-top">back to top</a>)</p>

## Getting Started

### Windows (WinGet / Installer)

```powershell
winget install DesktopTooling.multimux
```

Or download `multimux-<version>-windows-x64-setup.exe` from [GitHub Releases](https://github.com/Desktop-Tooling/multimux/releases).

### Prerequisites

* Windows 10/11 (GPU windowed console), Linux, or macOS (CLI / headless)
* `ffmpeg` and `ffprobe` on `PATH` (e.g. `winget install Gyan.FFmpeg`) or set via `FFMPEG_PATH` / `FFPROBE_PATH`

### Building from Source (Contributors)

Requires LDC (`ldc2`) + DUB, plus Rust (`cargo`) for the Windows GPU `vello_bridge` target:

```powershell
dub test -c unittest --compiler=ldc2
dub build -c application --compiler=ldc2 --build=release
```

For the GPU windowed build on Windows:

```powershell
dub build -c windowed --compiler=ldc2 --build=release
```

<p align="right">(<a href="#readme-top">back to top</a>)</p>

## Usage

### First mixdown

1. Launch `multimux` (from Start Menu or terminal shim `multimux`).
2. Drag a multi-track recording onto the dropzone or click **Open Video File...**.
3. Toggle channels and drag the vertical faders (or use `-` / `0dB` / `+`).
4. Choose **AAC** or **OPUS** and bitrate (`128k`–`320k`) under **Output Mux Specs**.
5. Click **Mix & Mux Master**, then click **Open File Location** when finished.

### CLI Subcommands

* `multimux [video_file]` — Launch desktop mixing console (optionally preloading a file)
* `multimux probe <file>` — Inspect container streams as JSON
* `multimux mux [json]` — Mix streams headlessly from a JSON spec (or stdin)
* `multimux --headless` — Run a single software-rendered smoke frame
* `multimux --version` — Print version and exit

<p align="right">(<a href="#readme-top">back to top</a>)</p>

## Explanation

Unlike full NLE re-encodes, multimux performs two operations simultaneously:

1. **Video stream copy (`-c:v copy`)** — lossless, fast container remux of video packets.
2. **Audio mixdown (`amix`)** — decodes selected tracks, applies per-track volume gain, sums them, and encodes one master audio track.

Example filter graph (CH1 at `1.00`, CH3 at `1.50`):

```text
[0:a:0]volume=1.00[a0]; [0:a:2]volume=1.50[a1]; [a0][a1]amix=inputs=2:duration=longest:dropout_transition=0:normalize=0[a]
```

<p align="right">(<a href="#readme-top">back to top</a>)</p>

## Changelog

See [CHANGELOG.adoc](CHANGELOG.adoc).

<p align="right">(<a href="#readme-top">back to top</a>)</p>

## Contributing

Fork, branch, and open a pull request.

<p align="right">(<a href="#readme-top">back to top</a>)</p>

## Contact

Ryan Johnson — [@amdphreak](https://twitter.com/amdphreak)

Project Link: [https://github.com/Desktop-Tooling/multimux](https://github.com/Desktop-Tooling/multimux)

<p align="right">(<a href="#readme-top">back to top</a>)</p>

<!-- MARKDOWN LINKS & IMAGES -->
[Dlang.org]: https://img.shields.io/badge/D-B03931?style=for-the-badge&logo=d&logoColor=white
[Dlang-url]: https://dlang.org/
[FFmpeg.org]: https://img.shields.io/badge/FFmpeg-007808?style=for-the-badge&logo=ffmpeg&logoColor=white
[FFmpeg-url]: https://ffmpeg.org/
