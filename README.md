# LoLBoard (stage 1)

PC app (Windows) talks to the League Client; phone app connects over Wi-Fi.
Stage 1: connect to the client, detect match found, accept/decline from the phone.

## Setup (once)

1. Extract this folder to `C:\dev\lolboard` and open it in VS Code (File -> Open Folder).
2. In the terminal:
   ```
   flutter create --platforms=windows,android --project-name lolboard .
   flutter pub add shelf shelf_web_socket web_socket_channel
   ```
3. If `test/widget_test.dart` was generated, delete it.
4. Android release builds only: add
   `<uses-permission android:name="android.permission.INTERNET"/>`
   to `android/app/src/main/AndroidManifest.xml` (debug runs work without it).

## Run

- PC: `flutter run -d windows` (allow Windows Firewall on **Private networks** when asked)
- Phone: enable USB debugging, plug in, `flutter devices`, then `flutter run -d <device id>`

Use: open the League client, open LoLBoard on the PC, then enter the PC's
address and 6-digit code in the phone app. Queue for a match and press ACCEPT on the phone.

No Riot API key is needed in stage 1.
