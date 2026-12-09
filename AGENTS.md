# Notes for AI agents

You are following `README.md` for a user. Read it fully first.

## Order of work

1. Run `bash verify.sh LINE` (read-only) to see the current state. It prints PASS, FAIL, WARN or SKIP per check and exits 1 on any FAIL.
2. Do only the README steps that a FAIL points to. Run `verify.sh` again after each step.
3. Confirm the result by checking that `LINE.exe` is running and the user sees a login window. You cannot see their screen, so ask.

## Ask the user first

Get a clear yes in chat before each of these:

- `sudo apt install` and `flatpak install` / `flatpak update` (downloads and system changes).
- Downloading `LineInst.exe`.
- Running `sign-line-dlls.sh`. Say plainly that it creates a self-made certificate that claims to be Microsoft, which defeats LINE's own check inside this bottle, and that LINE does not support this.
- Widening Flatpak access (`--filesystem=home`). Prefer the narrow folder options and explain the exposure.
- Replacing bottle folders with links to the user's real folders.
- Accepting LINE's terms in the installer. That is the user's decision.
- Publishing anything built from this guide.

## Do not

- Run the community script from `joei007/Install_LINE_on_WINE`. It embeds a prebuilt DLL that was not verified.
- Kill `wineserver` or other Wine processes to get past a locked bottle. Ask the user to stop the bottle in Bottles (Force Stop) instead.
- Delete the `dll-backup-*` folders or `*.bottle-original` folders. Rename, never remove.
- Put the user's name, email, home path, tokens or hardware details into anything you publish.

## Things that look like failures but are not

- `osslsigncode verify` printing "Failed" or "self-signed certificate". Expected. Check the subject line instead (`verify.sh` does).
- `skipped 35` from the signing script (old 16-bit DLLs).
- `err:module:use_lsteamclient lsteamclient disabled` and `err:hid:…` lines in the Bottles log. Harmless noise.

## Known traps

- Registry edits made through `bottles-cli` while LINE is running may not be saved. Quit LINE fully, repeat, then confirm with `verify.sh`.
- Changing the runner or recreating the bottle undoes the signing. Repeat README step 3.
- `bottles-cli shell -b LINE -i '<command>'` runs a command inside the bottle. Quote Windows paths and backslashes carefully.
