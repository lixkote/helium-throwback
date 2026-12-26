<div align="center">
    <img src="resources/branding/app_icon/raw.png" title="Helium Throwback" alt="Helium Throwback logo" width="120" />
    <h1>Helium Throwback</h1>
    <p>Helium browser fork for Windows 7, 8.1 and old GPUs. Made on top of Helium and Chromium-for-windows-7-REWORK</p>
</div>

## What is this
[Helium](https://github.com/imputnet/helium) needs Windows 10 and a Direct3D 11 class GPU. This fork merges it with the patches from
[Chromium-for-windows-7-REWORK](https://github.com/e3kskoy7wqk/Chromium-for-windows-7-REWORK), so it gets back:

- Windows 7, 8 and 8.1 support (x64)
- the Direct3D 9 backend that Google removed, for DX10 cards like the Quadro FX 570M
- its own name, icon and profile folder, so it can sit next to normal Helium

> [!WARNING]
> There are no auto updates, and i do not promise ANY support/updates. Use at your own discretion

## Building
Needs Windows 11 x64, 32 GB of RAM and about 120 GB free on an SSD

```powershell
git clone https://github.com/lixkote/helium-throwback
cd helium-throwback
Set-ExecutionPolicy -Scope Process Bypass

# first time only, from an elevated PowerShell. Installs Visual Studio, SDK, Python and 7-Zip
.\throwback\build.ps1 -Setup -Root D:\ht

# the build itself, from a new normal PowerShell. Run it again to continue if it stops
.\throwback\build.ps1 -Root D:\ht
```

Installer and portable zip end up in `D:\ht\helium-windows\build`

## Where stuff is
- `patches/throwback/rework` - the REWORK patches, rebased on Helium
- `patches/throwback/merge-fixups.patch` - fixes for places where the two didn't line up
- `patches/throwback/branding.patch` - name, ids and install folder
- `throwback` - build script and the installer patch for helium-windows

## Credits
- [Helium](https://github.com/imputnet/helium) by imput
- [Chromium-for-windows-7-REWORK](https://github.com/e3kskoy7wqk/Chromium-for-windows-7-REWORK) by e3kskoy7wqk
- [ungoogled-chromium](https://github.com/ungoogled-software/ungoogled-chromium) and the [Chromium Project](https://www.chromium.org/)

Not affiliated with imput

## License
GPL-3.0, same as Helium. Imported code and patches keep their original licenses, see [LICENSE](LICENSE) and [LICENSE.ungoogled_chromium](LICENSE.ungoogled_chromium)
