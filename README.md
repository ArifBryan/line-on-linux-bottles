# Running LINE (Windows desktop app) in Bottles on Linux

Unofficial notes from one working setup. LINE does not support Linux or Wine, and a LINE update can break this at any time. Use it at your own risk.

**Tested once on:** Ubuntu 26.04, GNOME on Wayland, Bottles 67.11 (Flatpak), runner `soda-11.0-10`, NVIDIA GPU, LINE desktop 26.x installed in December 2026.

## Why it needs extra work

Recent LINE builds check that Windows system DLLs carry a digital signature, and they check the signer name. Wine's DLLs are unsigned, so the installer fails with `NO_SIGNATURE`. A signature with an unrecognised name gives `UNTRUSTED_SIGNER`.

The workaround is to sign the DLLs in one bottle with a self-made certificate named like Microsoft's. Read the risks below first.

### Risks

- The certificate is **not** issued or trusted by Microsoft. It only fools LINE's check, and only inside that one bottle. Inside it, LINE's check no longer tells you whether the DLLs are genuine.
- LINE may block this in an update or object to it under its terms.
- The approach comes from the community project [joei007/Install_LINE_on_WINE](https://github.com/joei007/Install_LINE_on_WINE). I did not run its script, because it also installs a prebuilt DLL I could not verify. `sign-line-dlls.sh` here is a smaller script that does the signing only.

## Steps

### 1. Install the tools

```bash
flatpak install flathub com.usebottles.bottles
sudo apt install openssl osslsigncode
```

### 2. Create the bottle

In Bottles, create a bottle named `LINE` (type: Application) with the `soda-11.0-10` runner. In the bottle's settings:

- Set the Windows version to Windows 10.
- Under Dependencies, install `cjkfonts`, `vcredist2022` and `d3dcompiler_47`.

### 3. Sign the DLLs (before installing LINE)

Stop everything running in the bottle, then:

```bash
bash sign-line-dlls.sh LINE
```

The script backs up `system32` and `syswow64` inside the bottle, signs every DLL it can, and writes `.fonts_stamp` so Bottles doesn't run a forced `wineboot -u`, which would restore unsigned DLLs. About 35 old 16-bit DLLs are skipped because they can't be signed; this did not matter.

Run it again after you change the runner or recreate the bottle.

### 4. Install LINE

Download the installer from LINE's official site and use **Run Executable** in the bottle. After install the window may vanish for a few minutes while LINE updates itself. If nothing is running afterwards, start `LineLauncher.exe` from `drive_c/users/<you>/AppData/Local/LINE/bin/`.

### 5. If LINE starts and immediately exits: graphics

If the log shows Vulkan or OpenGL errors such as `Failed to enumerate physical devices`, your Flatpak NVIDIA add-on probably doesn't match the host driver. Compare:

```bash
cat /proc/driver/nvidia/version
flatpak list --runtime | grep -i nvidia
```

and fix with:

```bash
flatpak update
```

Then fully quit and reopen Bottles. If you ever see `NO_SIGNATURE` again after updating, re-run step 3.

### 6. If the text looks like a serif font

In my bottle, Wine's font replacement mapped `Segoe UI` to `Times New Roman`. Point it to Arial, then fully quit and restart LINE:

```bash
for f in "Segoe UI" "Segoe UI Semibold" "Verdana"; do
  flatpak run --command=bottles-cli com.usebottles.bottles shell -b LINE -i \
    "reg add \"HKCU\\Software\\Wine\\Fonts\\Replacements\" /v \"$f\" /d Arial /f"
done
```

Check afterwards that the values were kept in `user.reg`; the first attempt did not stick for me while LINE was running.

### 7. Access to your Linux files (optional)

LINE runs in Bottles' Flatpak sandbox and only sees folders you allow. A narrow choice:

```bash
flatpak override --user --filesystem=xdg-download --filesystem=xdg-documents --filesystem=xdg-pictures com.usebottles.bottles
```

Allowing the whole home folder is possible with `--filesystem=home`, but then everything running in any of your bottles can read and change all your files, including SSH keys and browser data. Undo it with `--nofilesystem=home`.

To make LINE's Downloads, Documents and so on open your real folders, replace the bottle's folders with links in `drive_c/users/<you>/`. Move the old folder aside first rather than deleting it:

```bash
cd ~/.var/app/com.usebottles.bottles/data/bottles/bottles/LINE/drive_c/users/<you>
mv Downloads Downloads.bottle-original
ln -s ~/Downloads Downloads
```

Deleting a file through a link deletes it on Linux too. I did not test how Bottles snapshots or backups treat these links.

### 8. Notifications

- LINE's own notification banner worked on GNOME.
- The "LINE is ready" notice is GNOME Shell reacting to a window asking for attention. Turning off LINE's entry under **Settings → Notifications** removed it for me.
- The Windows-notification option inside LINE may not work under Wine.

### 9. Extra `:Zone.Identifier` files

Files saved from LINE can arrive with a second file named `<name>:Zone.Identifier`. It is Windows' "downloaded from the internet" tag and is safe to delete. Setting `SaveZoneInformation=1` under `HKCU\Software\Microsoft\Windows\CurrentVersion\Policies\Attachments` did not stop LINE creating it. To remove them from Downloads (permanently):

```bash
find ~/Downloads -type f -name '*:Zone.Identifier' -print -delete
```

## Known limits

- Whatever else is unverified is not listed here as working. I tested install, login and notifications; I did not test calls, screenshots or the camera.
- A snapshot in Bottles is a restore point stored with the bottle, not a backup. Use **Backup → Full backup** and keep the file on another drive. It contains your LINE login data.
- LINE's Chrome extension or your phone is the simpler option if this breaks.

## Sources

- [Ivon's Bottles guide](https://ivonblog.com/posts/linux-bottles-install-line/) (March 2026)
- [joei007/Install_LINE_on_WINE](https://github.com/joei007/Install_LINE_on_WINE)
