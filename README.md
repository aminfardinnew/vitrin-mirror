# Vitrin Mirror

Your iPhone, live on your Mac — inside a realistic device frame.

* **Wireless:** on the iPhone open Control Center › Screen Mirroring › *Vitrin Mirror*
* **USB cable:** connect, unlock, tap *Trust*
* Framed screenshots (⌘S), screen recording (⌘R), *Frame a Screenshot…* for existing images
* Frame colors, sizes, float on top, resize from any corner
* Universal app (Apple Silicon + Intel), macOS 14 Sonoma or later

Website and download: https://vitrinmirror.com

## Build

```bash
bash fetch-deps.sh     # UxPlay, libplist, OpenSSL (pinned) → deps/
bash build.sh          # → Vitrin Mirror.app (signed with your own identity: edit SIGN in build.sh)
```

## License

Vitrin Mirror is free software under the **GNU General Public License v3** (see `LICENSE`).
The wireless receiver is built on [UxPlay](https://github.com/FDH2/UxPlay) (GPL-3.0),
[libplist](https://github.com/libimobiledevice/libplist) (LGPL-2.1) and [OpenSSL](https://www.openssl.org) (Apache-2.0).

“Vitrin Mirror” name and logo © 2026 Vitrin Network GmbH. AirPlay and iPhone are trademarks of Apple Inc.;
this project is not affiliated with or endorsed by Apple.
