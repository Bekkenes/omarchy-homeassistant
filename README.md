# HAOS App for Omarchy

Your Home Assistant dashboard as a desktop app that lives in the Omarchy bar.

![HAOS App: a Home Assistant dashboard next to the plugin's settings panel](preview.png)

- Click the Home Assistant icon (󰟐) to show the dashboard. It drops in over
  whatever you are doing on its own special workspace, like the scratchpad.
  Click again and it's gone.
- The app starts hidden when you log in, so it is already loaded the first time
  you open it. You can turn this off.
- It runs as a Chromium web app with its own profile
  (`~/.local/share/omarchy-homeassistant/browser`). You sign in to Home
  Assistant once and it stays signed in, separate from your normal browser.
- Right-click the icon to set the dashboard URL, turn autostart on or off,
  show or hide Home Assistant's sidebar, choose how the app is shown, or
  reload the app. **Fullscreen** covers the whole screen, bar included.
  **Tiled** puts it beside the windows on your current workspace and takes it
  away again. **Floating** is a centered window over everything.
- Toggle it from the keyboard by binding `omarchy-shell homeassistant toggle`,
  for example in `~/.config/hypr/bindings.lua`:
  `o.bind("SUPER + SHIFT + H", "Toggle Home Assistant", "omarchy-shell homeassistant toggle")`.
  You'll want this in fullscreen mode, where the app covers the bar.

## Requirements

- A Home Assistant instance you can reach from this computer.
- A Chromium-based browser (Chromium, Chrome, Brave, Edge, Vivaldi or Helium).
  Install Chromium with `omarchy install browser chromium` if you have none.
  The app runs in its own profile, so your normal browser is left alone.

## Install

```bash
omarchy plugin add https://github.com/Bekkenes/omarchy-homeassistant --enable
```

Then right-click the icon in the bar and enter your dashboard URL, for example
`http://homeassistant.local:8123/lovelace/0`. You can also set it in
`~/.config/omarchy/shell.json`:

```json
{ "id": "io.github.bekkenes.homeassistant", "url": "http://homeassistant.local:8123/lovelace/0", "autostart": true, "mode": "tiled", "sidebar": false }
```

Web apps need a Chromium-based browser. If you don't have one:
`omarchy install browser chromium`.

## Remove

```bash
omarchy plugin remove io.github.bekkenes.homeassistant
```

Then close the app window if it is open. To also delete its browser profile,
including the Home Assistant sign-in, remove
`~/.local/share/omarchy-homeassistant`. If you added a keybinding, remove that
line from `~/.config/hypr/bindings.lua`.

## Optional: a clean, app-like dashboard (`extras/ha-kiosk`)

By default you see the dashboard with Home Assistant's own header and sidebar.
`extras/ha-kiosk` is a small page you host on Home Assistant itself. It shows a
single dashboard full-screen without those, and it's also an installable PWA
for phones and tablets.

1. Copy the three files in `extras/ha-kiosk/` to `/config/www/ha-kiosk/` on
   Home Assistant (for example with the File editor or Samba app).
2. Point the plugin at
   `http://<your-ha>:8123/local/ha-kiosk/index.html?dash=/<dashboard>/<view>`.
   The plugin's sidebar switch adds `sidebar=1` to this address, which keeps
   Home Assistant's sidebar.

The page sits on the same origin as Home Assistant, so it can embed the
dashboard and use your existing sign-in. Installing it as a PWA on a phone
needs HTTPS, for example through Nabu Casa or a reverse proxy.

## License

MIT
