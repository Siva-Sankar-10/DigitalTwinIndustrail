# TwinGuard Edge on an Android phone

## Start the lab backend

On the Windows computer that hosts TwinGuard, double-click
`Start-TwinGuardPhoneLab.cmd`. It starts the backend hidden and prints the
private IPv4 API address. The computer and phone must be connected to the same
private Wi-Fi network. Leave the computer running while using the phone app.

If Windows Firewall asks, allow the backend only on the **Private** network
profile and TCP port 8765. Do not expose this development service to public
Wi-Fi or the internet.

## Install and connect the app

Install `frontend/build/app/outputs/flutter-apk/app-release.apk` on the phone.
On the sign-in page, enter the computer address printed by the launcher, without
the `/api/v1` suffix, then tap **Connect to backend**. The app stores this URL
on the phone. Sign in with the account created on the backend host.

The `10.0.2.2` default is for the Android emulator. A physical phone must use
the computer's private Wi-Fi IPv4 address, such as `http://192.168.1.20:8765`.

## Keep in mind

The Android app cannot start a Python process on the Windows computer. The
Windows launcher starts that process; the phone app connects to it over the
local network. The Android build permits HTTP for isolated lab Wi-Fi. Use HTTPS
through a trusted reverse proxy before connecting across an untrusted network.
