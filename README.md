# Global Retake Installer

Lightweight installer for Global Retake Client.

## Windows
- Download the latest release from the [releases page](https://github.com/GlobalRetake/Installer/releases/latest)
- Run the tool
- Select your game's installation directory and click install
- Launch the game from Steam.

## Linux
Needs `bash`, `curl`, `unzip`, and `python3`.

```
git clone https://github.com/ThatOneRicsi/Installer.git
cd Installer
chmod +x install-linux.sh
./install-linux.sh
```

The script finds the Steam CS:GO folder, then asks whether to do a full install, update, or uninstall. Override the folder with `--path`.

Then launch the game from Steam.

## Compatibility

| Platform | |
| --- | --- |
| Windows 10 or newer | ✅ |
| Arch-based, including CachyOS | ✅ |
| Ubuntu / Debian | ✅ |
| Fedora | ✅ |
| NixOS | ✅ |
| Other Linux (maybe, not tested) | 🟧 |
| macOS | ❌ |

## Building
Requirements:
- .NET 8 SDK

`dotnet publish -c Release -r win-x64`
