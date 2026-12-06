# HP EliteBook 830 G5 Fingerprint Setup (`138a:00ab` / `0xd51`)

The `138a:00ab` Validity/Synaptics fingerprint reader is unsupported by mainline `libfprint` / `libfprint-git` (`60-autosuspend-libfprint-2.hwdb`). On Omarchy/Arch, it runs via `open-fprintd` + `fprintd-clients-git` + a `python-validity` build from `SimpleX-T/python-validity` (PR #256, pinned commit `2126c11c1af14232184ee30f49e12e4409440871`).

## Fresh Restore Steps

1. Install AUR prerequisites (replacing stock `fprintd` if present):
   ```bash
   yay -S --needed fprintd-clients-git open-fprintd
   ```

2. Build and install `python-validity` from this directory using system Python (avoid `mise` Python shadowing `python-setuptools`):
   ```bash
   cd ~/.config/anik-dots/fingerprint/python-validity
   PATH=/usr/local/sbin:/usr/local/bin:/usr/bin makepkg -si
   ```

3. Enroll and verify your fingerprint:
   ```bash
   fprintd-enroll
   fprintd-verify
   ```

4. Wire up `sudo`, `polkit`, and the Omarchy lock screen (`Super + Ctrl + L`):
   ```bash
   omarchy-apply-fingerprint-pam && omarchy-apply-lock
   ```

## Notes

- **Do not run `omarchy setup security fingerprint`** with this stack; it attempts to install stock `fprintd`, which conflicts with `fprintd-clients-git`.
- If the sensor was previously paired with Windows and fails initialization, reset fingerprint data in BIOS (**Security -> Fingerprint -> Reset Fingerprint Data**), or run `sudo validity-sensors-firmware` if clean-slate firmware upload is needed.
- On Arch (`pam_fprintd` + Quickshell), if an unrecognized finger on the lock screen crashes Quickshell, change `self.VerifyStatus('verify-no-match', False)` to `self.VerifyStatus('verify-retry-scan', False)` in `/usr/lib/python-validity/dbus-service`.
