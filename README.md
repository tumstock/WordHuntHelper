# WH Helper

Floating Word Hunt helper for iPhone. It reads the board from your screen and shows
the next word with arrows in a floating window.

## Build (free, on GitHub)
1. Make a free account at github.com.
2. Create a new repository (top right **+** → **New repository**). Choose **Public**
   (public repos get unlimited free Mac build minutes). Click **Create repository**.
3. On the new repo page click **uploading an existing file**. Drag in everything that's
   *inside* the unzipped `WordHuntHelper` folder (including the `.github` folder). Click
   **Commit changes**.
4. Open the **Actions** tab. The "Build iPhone app" run starts by itself (takes ~5 min).
5. When it has a green check, open it and download **WordHuntHelper-ipa** at the bottom.
   Unzip it to get `WordHuntHelper.ipa`.
   If it shows a red X, open it, copy the error lines and send them to Claude.

## Install (Windows, free Apple ID)
1. Install iTunes from apple.com (not the Microsoft Store version) and Sideloadly from sideloadly.io.
2. Plug in your iPhone, tap **Trust** on the phone.
3. Open Sideloadly, drag in `WordHuntHelper.ipa`, type your Apple ID, click **Start**.
   Don't tick "Remove app extensions" in the advanced options: the screen reader is an extension.
4. On the iPhone: Settings → General → VPN & Device Management → trust your Apple ID.
5. Settings → Privacy & Security → Developer Mode → On (the phone restarts).
6. Free Apple IDs expire after 7 days: just run Sideloadly again.

## Use
1. Open WH Helper, tap the round record button → **Start Broadcast**.
2. Tap **Start floating window**.
3. Open the game. Drag the floating window off the board (e.g. to the top).
4. Swipe the word with the arrows. When you lift your finger the next word appears.
   Floating window buttons: ⏩ next word, ⏪ previous word, ⏸ pause auto-next.
5. Stop with the red recording indicator in the status bar when you're done.
