# Running LINE (Windows desktop app) in Bottles on Linux

Unofficial, reproducible notes from one working setup. LINE does not support Linux or Wine, and a LINE update can break this at any time. Use it at your own risk.

This repo contains:

| File | Purpose |
|---|---|
| `README.md` | The guide: steps, a check after each step, and a table of symptoms and fixes |
| `install-line.sh` | Quick start: runs the whole setup below in order |
| `line-shadow-fix.c` | Small helper that removes LINE's stuck shadow overlay (step 11) |
| `line-open.sh` | Launcher: opens or re-opens LINE without starting a second copy, and can quit it (step 12) |
| `extract-icon.py` | Takes LINE's icon out of its program file for the launcher |
| `sign-line-dlls.sh` | Signs the DLLs in one bottle so LINE's signature check passes (the key step) |
| `verify.sh` | Read-only checks of a bottle. Prints PASS / FAIL / WARN / SKIP lines |
| `AGENTS.md` | Rules for an AI agent following the guide |

## Quick start

```bash
git clone https://github.com/ArifBryan/line-on-linux-bottles && cd line-on-linux-bottles
bash install-line.sh
```

Download LINE's Windows installer into `~/Downloads` first, and install the `soda-11.0-10` runner in Bottles. The script asks before anything risky (apt install, `flatpak update`, signing, folder access), pauses for the three dependencies (install them in the Bottles app) and for the LINE installer, then applies the font, sound, graphics and shadow-overlay fixes, adds an app-menu launcher and runs `verify.sh`. It is safe to re-run, but it closes LINE while changing settings. Read the **Risks** section first. The steps below explain each part.

## Summary

LINE 26.x checks that the Windows system DLLs are digitally signed, and by whom. Wine's DLLs are unsigned, so the installer stops with a "Security verification failed" box. The fix is to sign every DLL in one dedicated bottle with a self-made certificate named like Microsoft's, then install LINE. Three smaller problems follow on a typical Ubuntu setup: a mismatched NVIDIA Flatpak add-on, a serif font, and no access to your files.

## Tested environment

| Item | Value |
|---|---|
| OS and desktop | Ubuntu 26.04, GNOME on Wayland |
| Bottles | 67.11, Flatpak (`com.usebottles.bottles`) |
| Runner | `soda-11.0-10` |
| Bottle | name `LINE`, type Application, Windows 10, 64-bit |
| Dependencies | `cjkfonts`, `vcredist2022`, `d3dcompiler_47` |
| GPU | NVIDIA, host driver 595.112.07 |
| LINE | desktop 26.x, installed December 2026 |

**Worked:** install, login, chat window, LINE's own notification banner, saving files, a cleanly readable font after step 6.
**Also worked** on a second machine with the same Bottles version (67.11) and runner (`soda-11.0-10`).
**Not tested:** voice and video calls, screenshots, camera and microphone, other runners, X11, AMD or Intel GPUs.

## Risks, read before step 3

- The signing certificate is **self-made** and only claims to be Microsoft. It is not issued or trusted by Microsoft. It fools LINE's check, and only inside this one bottle; there, LINE's check no longer says whether the DLLs are genuine.
- LINE may block this in an update or object to it under its terms.
- This approach comes from [joei007/Install_LINE_on_WINE](https://github.com/joei007/Install_LINE_on_WINE). Its script was **not** used here, because it also installs a prebuilt DLL that could not be verified. `sign-line-dlls.sh` only signs.
- Do not use this bottle for anything else, and do not reuse the approach in bottles that run other software.

## Steps

Each step ends with a check. Run the whole set at any time with `bash verify.sh LINE`.

### 1. Install the tools

```bash
flatpak install flathub com.usebottles.bottles
sudo apt install openssl osslsigncode
```

Check: `command -v openssl osslsigncode` prints two paths.

### 2. Create the bottle

In Bottles, click **+**, name it `LINE`, choose **Application**, and select the `soda-11.0-10` runner (download it under Preferences → Runners if it isn't listed). Then open the bottle's **Settings**:

- Compatibility: set the Windows version to **Windows 10**.
- Dependencies: install `cjkfonts`, `vcredist2022` and `d3dcompiler_47`. Dependencies can take a few minutes.

Check: `bash verify.sh LINE` shows PASS for the runner, Windows version and the three dependencies.

### 3. Sign the DLLs (before installing LINE)

Make sure nothing is running in the bottle (`pgrep -x wineserver` prints nothing), then:

```bash
bash sign-line-dlls.sh LINE
```

What it does:
1. Creates a throwaway certificate (subject `O=Microsoft Corporation, CN=Microsoft Windows`) and deletes the key when it ends.
2. Copies `system32` and `syswow64` to `dll-backup-<timestamp>` inside the bottle.
3. Signs every `.dll` in both folders with `osslsigncode` and replaces the original with the signed file. Any symlink into the runner becomes a real file, so the runner is untouched.
4. Writes `9999999999` to `<bottle>/.fonts_stamp` so Bottles does not trigger a forced `wineboot -u`, which would restore unsigned DLLs.

Expected: a line like `Signed 1271, skipped 35`. The skipped files are old 16-bit DLLs that cannot be signed; this did not matter. The exact numbers depend on the runner.

Check: `bash verify.sh LINE` shows PASS for `gdiplus.dll` in both folders. A plain `osslsigncode verify` will say "Failed" because the certificate is self-made; that is expected.

Run this step again after you change the runner or recreate the bottle.

### 4. Install LINE

Download the installer from LINE's official site and run it with **Run Executable** in the bottle. Bottles' Flatpak sandbox cannot see `~/Downloads` until you do the folder access in step 7. Either do that first, or copy `LineInst.exe` into the bottle's `drive_c` folder and run it from `C:\`. The button label may render blank at first; it is the Install button. After installing, the window can vanish for a few minutes while LINE updates itself.

If nothing is running afterwards, start `LineLauncher.exe` from `drive_c/users/<you>/AppData/Local/LINE/bin/`:

```bash
B=~/.var/app/com.usebottles.bottles/data/bottles/bottles/LINE
flatpak run --command=bottles-cli com.usebottles.bottles run -b LINE \
  -e "$B/drive_c/users/$USER/AppData/Local/LINE/bin/LineLauncher.exe"
```

Check: a `LINE.exe` process exists (`pgrep -af LINE.exe`) and a login window appears.

### 5. If LINE starts and immediately exits: GPU add-on (NVIDIA)

Typical log lines: `Failed to enumerate physical devices`, `couldn't initialize OpenGL`, `DxvkInstance::createInstance: Failed to create Vulkan instance`. The Flatpak NVIDIA add-on does not match the host driver, for example after a driver update.

```bash
cat /proc/driver/nvidia/version        # host driver version
flatpak list --runtime | grep -i nvidia # add-ons Flatpak has
flatpak update                          # installs the matching add-ons
```

Then fully quit Bottles and start LINE again. If `NO_SIGNATURE` returns afterwards, repeat step 3.

Check: `bash verify.sh LINE` shows PASS for both `GL` and `GL32` NVIDIA add-ons.

### 6. If the text looks like a serif font

In the tested bottle, Wine's font replacement mapped `Segoe UI` to `Times New Roman`. Point it to Arial:

```bash
for f in "Segoe UI" "Segoe UI Semibold" "Verdana"; do
  flatpak run --command=bottles-cli com.usebottles.bottles shell -b LINE -i \
    "reg add \"HKCU\\Software\\Wine\\Fonts\\Replacements\" /v \"$f\" /d Arial /f"
done
```

Then fully quit LINE (including the tray icon) and restart it. Changes made while LINE is running may not be saved, so re-run `bash verify.sh LINE` and repeat if the Segoe UI check fails.

### 7. Access to your Linux files (optional)

LINE runs inside Bottles' Flatpak sandbox, so its file dialog only sees folders you allow. Narrow option:

```bash
flatpak override --user --filesystem=xdg-download --filesystem=xdg-documents --filesystem=xdg-pictures com.usebottles.bottles
```

You can allow the whole home folder with `--filesystem=home`, but then everything running in any of your bottles can read and change all your files, including SSH keys and browser data. Undo with `flatpak override --user --nofilesystem=home com.usebottles.bottles`. Quit Bottles completely after changing it. In LINE's file dialog, go to drive `Z:`, then `home`.

To make LINE's Downloads, Documents, Pictures and so on open your real folders, link them inside the bottle. **Only do this for a folder Flatpak can see.** If a link points at a folder that is not shared with the sandbox, LINE crashes (a null-pointer fault in Wine's `COMDLG32.dll`) the moment you click the attach button. In one test, linking all six folders with only Downloads, Documents and Pictures shared crashed LINE; sharing all six first fixed it:

```bash
flatpak override --user \
  --filesystem=xdg-download --filesystem=xdg-documents --filesystem=xdg-pictures \
  --filesystem=xdg-desktop --filesystem=xdg-music --filesystem=xdg-videos \
  com.usebottles.bottles
```

Quit LINE and stop the bottle, then link each folder, moving the old one aside first:

```bash
cd ~/.var/app/com.usebottles.bottles/data/bottles/bottles/LINE/drive_c/users/$USER
for d in Desktop Documents Downloads Music Pictures Videos; do
  [ -L "$d" ] && continue
  if [ -z "$(ls -A "$d")" ]; then rmdir "$d"; else mv "$d" "$d.bottle-original"; fi
  ln -s ~/"$d" "$d"
done
```

(`$USER` is a link to `steamuser` in a Bottles bottle; that is fine.) If you only want to share some folders, link only those and leave the others alone. Check: click LINE's attach button and pick a file.

Deleting a file through a link deletes it on Linux too. How Bottles snapshots and backups treat these links was not tested.

### 8. Notifications

- LINE's own notification banner worked.
- The "LINE is ready" notice is GNOME Shell reacting to a window asking for attention. Turning off LINE's entry in **Settings → Notifications** removed it.
- LINE's "Windows notifications" option is not expected to work under Wine and was not relied on.

### 9. Extra `:Zone.Identifier` files

Files saved from LINE arrive with a second file called `<name>:Zone.Identifier`, which is Windows' "downloaded from the internet" tag. It is safe to delete. Setting `SaveZoneInformation=1` under `HKCU\Software\Microsoft\Windows\CurrentVersion\Policies\Attachments` did not stop LINE creating it. To remove them permanently from Downloads:

```bash
find ~/Downloads -type f -name '*:Zone.Identifier' -print -delete
```

### 10. High-pitched tone on the first notification

The first notification sound after a quiet period could play as a continuous high-pitched tone, while later ones sounded normal. It happened only with LINE in Bottles, not with native Linux apps. Turning on the bottle's PulseAudio latency setting fixed it:

```bash
flatpak run --command=bottles-cli com.usebottles.bottles edit -b LINE --params pulseaudio_latency:true
```

Then restart LINE. Check: `bash verify.sh LINE` shows PASS for PulseAudio latency.

### 11. A faint, clickable overlay on top of other windows

LINE draws the drop shadow of each window (main window, pop-out chats) as eight thin separate windows. Under Wine on Linux they stay above every other app, so you see a faint outline over the window in front, and clicking it focuses LINE. Changing the runner, turning off window decorations and disabling GNOME extensions did not help.

`line-shadow-fix.c` is a small Windows program that runs inside the bottle and hides those windows **while LINE is not the active window**. They are also LINE's resize edges, so they are put back when you switch to LINE. It uses almost no CPU and exits about a minute after LINE quits.

If you installed an earlier version and **cannot resize LINE**, update it: `git pull`, then run `bash install-line.sh` again (it closes LINE while it works). Without any update you can resize with **Super + middle-button drag**, or **Alt+F8**.

```bash
sudo apt install gcc-mingw-w64-x86-64
B=~/.var/app/com.usebottles.bottles/data/bottles/bottles/LINE
mkdir -p "$B/drive_c/line-shadow-fix"
x86_64-w64-mingw32-gcc -O2 -s -municode -mwindows line-shadow-fix.c -o "$B/drive_c/line-shadow-fix/line-shadow-fix.exe" -lshell32
flatpak run --command=bottles-cli com.usebottles.bottles reg add -b LINE \
  -k 'HKEY_LOCAL_MACHINE\Software\Microsoft\Windows\CurrentVersion\RunServices' \
  -v LineShadowFix -d 'C:\line-shadow-fix\line-shadow-fix.exe' -t REG_SZ
```

Stop the bottle and start LINE again. To remove it, delete that registry value and the `line-shadow-fix` folder.

### 12. Launcher: re-open and quit LINE without the tray

Starting LINE again from Bottles while it is running froze the running copy: Wine's server exited, the window and tray icon stopped responding, and a second tray icon could appear. The tray icon is also not reliable (see Known quirks), so you need another way to bring LINE back or close it.

`line-open.sh` does both. If LINE is running, it asks the step 11 helper to show it; if LINE is closed or frozen, it starts it fresh; `--quit` closes it. It needs the step 11 helper.

```bash
D=~/.var/app/com.usebottles.bottles/data/bottles/bottles/LINE/drive_c/line-shadow-fix
cp line-open.sh "$D/"
EXE=$(find "$D"/../users/*/AppData/Local/LINE/bin -maxdepth 1 -name LineLauncher.exe | head -1)
ICON=$(python3 extract-icon.py "$EXE" "$D/line-icon")
cat > ~/.local/share/applications/com.usebottles.bottles.LINE.desktop <<EOF
[Desktop Entry]
Type=Application
Name=LINE
Exec=/bin/bash $D/line-open.sh
Icon=$ICON
StartupWMClass=steam_proton
Actions=Quit;

[Desktop Action Quit]
Name=Quit LINE
Exec=/bin/bash $D/line-open.sh --quit
EOF
```

Click the icon to open LINE; right-click it for **Quit LINE**. For the dock to show this icon on LINE's windows, the file name must start with `com.usebottles.bottles.` (GNOME ties a Flatpak app's windows to such files) and `StartupWMClass=steam_proton` must match the window class the `soda` runner uses. If you edit a launcher that Bottles created, GNOME may keep running the old command, so a new file name is used here.

To capture Wine's output for debugging, create an empty file named `debug` next to the script, then quit and start LINE; the log is `line-debug.log` in the same folder.

### 13. Image preview is white or never appears

On a machine with an NVIDIA card and AMD integrated graphics, the image viewer ran on the integrated GPU and could not draw to the NVIDIA-driven screen. The log repeats `Presenter: Failed to create Vulkan swapchain`. Select the discrete GPU, then quit and restart LINE:

```bash
flatpak run --command=bottles-cli com.usebottles.bottles edit -b LINE --params discrete_gpu:true
```

### Known quirks (no fix found)

- When the desktop's tray restarts (screen lock, reloading GNOME extensions), LINE's tray icon can turn into a small floating window that stays even after the icon returns. Quit and reopen LINE with the launcher. Hiding that window made the tray icon unclickable, and asking LINE to add the icon again did nothing.
- In one test the microphone sent no sound in calls. The cause was not found.

- When a new message arrives, LINE's window reopens in the background, even if it was closed to the tray. It does not take focus. Seen on two machines. Setting Wine's `UseTakeFocus=N` did not help.

## Symptoms and fixes

| Symptom | Cause | Fix |
|---|---|---|
| "Security verification failed … Reason : NO_SIGNATURE" | DLLs in the bottle are unsigned | Step 3 |
| "… Reason : UNTRUSTED_SIGNER" | DLLs are signed under a name LINE does not accept | Use the script here (Microsoft-style subject), then retry |
| `NO_SIGNATURE` persists after installing native `gdiplus` (winetricks) | The check wants an embedded signature that Microsoft's `gdiplus.dll` does not carry (Windows signs system files with catalogs) | Does not help; use step 3 |
| `NO_SIGNATURE` becomes `INVALID_SIGNATURE` after stubbing `wintrust.dll` | LINE reads the signature itself with `CryptQueryObject`, not `WinVerifyTrust` | A `wintrust` stub does not help; use step 3 |
| Same error returns later | Runner changed, bottle recreated, or a forced `wineboot -u` restored the DLLs | Close everything in the bottle, repeat step 3 |
| LINE.exe starts then exits, log mentions Vulkan or OpenGL | Flatpak NVIDIA add-on does not match the host driver | Step 5 |
| Serif or odd font | `Segoe UI` mapped to Times New Roman | Step 6 |
| Install button has no label | Missing font in the installer window | Click it anyway; it is the green Install button |
| Window disappears right after install | LINE is updating itself | Wait a few minutes, then start `LineLauncher.exe` (step 4) |
| File dialog cannot see Linux folders | Flatpak sandbox | Step 7 |
| LINE crashes when you click the attach button, after linking folders | A bottle folder is linked to a Linux folder that Flatpak does not share | Step 7: share all linked folders, or remove the link and restore the `.bottle-original` folder |
| Extra `*:Zone.Identifier` files | Windows download tag, written as a separate file | Step 9 |
| "LINE is ready" notification | GNOME window-attention notice | Step 8 |
| LINE frozen, tray icon dead or doubled | LINE was started a second time while running | Step 12 |
| Image preview is white or does not open | Viewer runs on the integrated GPU | Step 13 |
| LINE's window cannot be resized by dragging its edges | An older overlay helper always hid the shadow windows, which are also the resize edges | Update, step 11 |
| Faint clickable overlay on top of other windows | LINE's shadow windows stay on top under Wine | Step 11 |
| Continuous high-pitched tone on the first notification | Wine audio buffer too small (likely) | Step 10 |
| LINE window reopens in the background on a new message | Unknown; LINE under Wine | No fix found |

## Backups

A snapshot in Bottles is a restore point stored with the bottle, not a backup. Use **Backup → Full backup** and keep the file on another drive. It contains your LINE login data, so keep it private. A bottle backup does not replace LINE's own chat backup on your phone.

## Sources

- [Ivon's Bottles guide](https://ivonblog.com/posts/linux-bottles-install-line/), March 2026: bottle setup and known issues
- [joei007/Install_LINE_on_WINE](https://github.com/joei007/Install_LINE_on_WINE): the signature check and the self-signing idea
