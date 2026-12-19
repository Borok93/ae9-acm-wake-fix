# Creative Sound Blaster AE-9 ACM won't turn on after cold boot or sleep

If your Sound Blaster AE-9 shows up in Windows 11 but the external Audio Control Module (ACM) stays black at startup or won't wake up after sleep, try this [reversible PowerShell workaround](#try-it). It enables a recovery delay in Creative's AE Series driver.

On one affected PC, enabling Creative's undocumented `AcmEnable12VLowWait` setting was followed by four successful tests, including overnight sleep. **The physical cause remains unconfirmed.** The issue was intermittent, and some boots succeeded before the change too.

## AE-9 ACM not working even though Windows detects the sound card?

All three symptoms occurred together on the affected PC.

- **No LED or display.** The desktop module looks like it has no power. Both the volume display and the LED ring stay dark.
- **Volume knob not responding.** Turning it does nothing, even after restarting the Creative audio services.
- **Sound card still detected.** Device Manager shows the AE-9 without a warning, and all six Windows audio endpoints are active.

The same issue can look like an intermittent connection. On this PC, the ACM sometimes came back after reconnecting the cable. A shutdown and power-on also restored it on one occasion when a restart alone failed.

If the card itself is missing, or only the lights are off, start with [Creative's AE-9 troubleshooting guide](https://support.creative.com/kb/ShowArticle.aspx?sid=200220). It covers the ACM cable, the card's six-pin power connection and LED settings.

## Try it

The script targets **Sound Blaster AE-9, subsystem `11020071`, CtxHda driver `6.0.105.65`**. It stops on other driver versions, the AE-9 PE, or an ambiguous device match. No extra software is required.

1. Download [the ZIP](https://github.com/Borok93/ae9-acm-wake-fix/archive/refs/heads/main.zip), extract it and review [AE9.ps1](AE9.ps1).
2. Open Windows PowerShell in the extracted folder. Check the current value without changing anything.

   ```powershell
   .\AE9.ps1
   ```

   If Windows blocks the downloaded file, review it before using `Unblock-File .\AE9.ps1`. If the value already exists, leave it alone. A DWORD of 1 means the workaround is already configured.

3. If the value is absent, open Windows PowerShell **as administrator** in the same folder. Preview the change, then apply it.

   ```powershell
   .\AE9.ps1 Apply -WhatIf
   .\AE9.ps1 Apply
   ```

4. Restart Windows. Run `.\AE9.ps1` again to verify the DWORD is 1. Check the display and knob after several cold boots and sleep cycles. The script does not wake an already stalled ACM on demand.

## Undo

Use this only if the value was absent before you applied the workaround. Undo removes the DWORD, including a pre-existing 1 if you skipped the initial check. It leaves other values alone.

```powershell
.\AE9.ps1 Undo
```

Run as administrator, then restart Windows. A driver reinstall may also reset the setting or change the device key.

## How the AE-9 registry workaround works

The script gets the current driver key from Windows Plug and Play. Never copy another PC's four-digit class index. Only one value changes.

```text
HKLM\SYSTEM\CurrentControlSet\Control\Class\{4d36e96c-e325-11ce-bfc1-08002be10318}\<device index>\HwSettings\11020071
AcmEnable12VLowWait    REG_DWORD    1
```

Inspection of the installed Creative driver showed that its ACM recovery code reads this flag. By default, the flag is off. When enabled, the driver can skip two detection polls after it requests a reset, giving the module more time before the next attempt. This affects recovery after detection failures. It does not add a delay before the first detection attempt.

The driver name suggests a longer low interval on the 12 V control line. We did not measure that line or confirm that the reset path ran during a failed boot. No driver binary, BIOS setting or firmware changes are required.

## Test results

Tested on Windows 11 build 26300 with a Gigabyte X870 EAGLE WIFI7 (BIOS F13), Ryzen 7 9800X3D and Sound Blaster Command 3.5.10.0.

Before the change, one failed cold boot stayed dark through a restart. A subsequent shutdown and power-on restored the ACM without touching the cable. Working and failed captures showed identical device states, Creative settings and audio endpoint activation order.

| Test after enabling the setting | ACM result |
| --- | --- |
| Restart | Woke up |
| Cold boot | Woke up |
| Resume after 5 hours | Woke up |
| Resume after overnight sleep | Woke up |

These are four observations on one PC. If you try it, [report your results](https://github.com/Borok93/ae9-acm-wake-fix/issues) with driver version, motherboard, BIOS, number of cycles and any failures. Please omit personal identifiers and raw system logs.

## Optional tweaks

[AE9-Tweaks.ps1](AE9-Tweaks.ps1) is separate from the ACM wake fix and not needed for it. It makes five small, reversible changes that cut startup clutter. None of them changes sound quality, latency or DPC time. In a 30-second idle trace on the test PC, the Creative drivers had no measurable DPC or interrupt time.

| Change | Gain | Cost |
| --- | --- | --- |
| Remove the Sound Blaster Command autostart entry | One fewer background app at login, no update check over plain HTTP | Open Sound Blaster Command yourself to change settings |
| Set Creative Audio Service (`CTAudSvcService`) to manual | One fewer LocalSystem service | Dolby Digital Live, DTS encoding and input monitoring stop until you start the service |
| Lower `CTHDASVC_Delay` from 10000 to 3000 ms | Saved settings are restored about 7 s sooner after login | None seen on the test PC |
| Block Sound Blaster Command outbound traffic in Windows Firewall | Stops update checks and any analytics | No in-app update notices |
| Set `AcmPollIntervalMs` to 250 ms (default 500) | The ACM knob is checked twice as often while idle | No clear difference noticed on the test PC; any gain is at most 250 ms on the first turn |

Tested on the same PC across two shutdown and power-on cycles. All five changes persisted, the ACM woke both times, no codec recovery ran and the System event log showed no Creative errors.

Settings restore still works without the autostart entry, because the separate `CtxSvc32` service restores them. The `Acm*` value names and defaults come from [verzic/sb-ae9](https://github.com/verzic/sb-ae9)'s analysis of the Windows driver. They are stored per device under `HwSettings\11020071`, next to `AcmEnable12VLowWait`.

Use the same steps as the main fix. It checks the same driver version and leaves any value it does not recognise untouched.

```powershell
.\AE9-Tweaks.ps1
.\AE9-Tweaks.ps1 Apply -WhatIf
.\AE9-Tweaks.ps1 Apply
.\AE9-Tweaks.ps1 Undo
```

Apply and Undo need an administrator PowerShell. Shut down and power on afterwards to load the registry changes.
