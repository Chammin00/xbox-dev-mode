# Xbox Dev Mode Toolkit

Everything prebuilt to go from a freshly activated **Xbox Dev Mode** console to a full emulation, PC streaming, and UWP development setup.

## Workspace Layout

```text
xbox dev mode/
├── Start-XboxDevToolkit.ps1          # Interactive menu launcher (start here)
├── config.json                       # Xbox IP, Device Portal port, USB folders, package manifest
├── scripts/
│   ├── Initialize-XboxUsbDrive.ps1   # Formats folder tree & sets ALL APPLICATION PACKAGES NTFS permissions
│   ├── Get-XboxDevPackages.ps1       # Downloads latest GitHub UWP releases into packages/
│   └── Deploy-XboxDevPackages.ps1    # Tests Device Portal & batch-uploads packages to Xbox
├── packages/                         # Downloaded .msix / .msixbundle / .appx files (+ optional dependencies/)
└── usb-staging/
    ├── BIOS/                         # Stage PS2, PS1, Dreamcast BIOS files here
    └── Games/                        # Optional local staging before syncing to USB
```

---

## Quick Start

### 1. Boot Xbox into Dev Mode
1. Leave the **Xbox Insider Program** (if enrolled).
2. Install the green-icon **Xbox Dev Mode** app from the Microsoft Store, activate at `aka.ms/activatexbox`, and reboot into **Dev Home**.
3. On Dev Home:
   - Sign in with your profile (**Add existing**).
   - Open **Remote Access Settings** → check **Enable Xbox Device Portal** and note your Xbox's IP address (`https://<xbox-ip>:11443`).
   - Open **Settings / Storage** and increase your Dev Mode internal storage allocation if desired.

### 2. Run the Toolkit
Open PowerShell in this folder and launch the menu:

```powershell
Set-Location "g:\My Drive\Antigravity\Projects\xbox dev mode"
.\Start-XboxDevToolkit.ps1
```

From the menu:
1. **Option 1** — Save your Xbox's local IP address (and optional Device Portal username/password) to `config.json`.
2. **Option 2** — Verify your PC can reach the Xbox Device Portal.
3. **Option 3** — Plug in an **NTFS-formatted** external USB drive and run the prep script. It creates the full `Games/`, `BIOS/`, `Saves/`, `Config/`, `Textures/` directory structure and grants `ALL APPLICATION PACKAGES` (`*S-1-15-2-1`) full read/write permissions automatically.
4. **Option 4** — Auto-download the latest GitHub UWP releases (DurangoFTP, Moonlight-Xbox, XBSX2, Dolphin-UWP, Flycast) into `packages/`, and print direct links for catalog-hosted packages (RetroArch, Safe Exit, Xenia Canary, PPSSPP, DuckStation).
5. **Option 5** — Batch-install every `.msix` / `.msixbundle` / `.appx` / `.appxbundle` in `packages/` straight to your Xbox over your local network.

---

## Essential Post-Install Tips

* **Set Emulators & Moonlight to "Game" Mode:** On Dev Home, highlight each emulator (and Moonlight), press the **View (Select)** button → **View details** → change **App type** from **App** to **Game**. This unlocks full GPU and RAM allocation.
* **Never Wipe Your Apps When Leaving Dev Mode:** Either use **Safe Exit**, or always **uncheck "Delete side loaded games and apps"** before selecting **Leave Dev Mode**.
* **PC Game Streaming:** Install **Sunshine** on your gaming PC, launch **Moonlight** on your Xbox, and pair with the 4-digit PIN.
* **Deploying Your Own UWP Apps:** In Visual Studio (with the UWP workload), set target to **x64 → Remote Machine**, enter your Xbox IP, choose **Universal (Unencrypted Protocol)**, and enter the pairing PIN from Dev Home's Remote Access Settings.
