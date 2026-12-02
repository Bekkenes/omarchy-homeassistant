import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import qs.Ui
import qs.Commons
import qs.Commons as Commons

// Home Assistant in the bar. The dashboard runs as a Chromium web app with a
// profile of its own (so its sign-in is kept apart from your browser) on a
// special workspace, the way the scratchpad works. Left-click drops it in or
// out; right-click sets the dashboard URL and whether it starts with the
// desktop. Started hidden, it is already loaded the first time you open it.
BarWidget {
  id: root
  moduleName: "io.github.bekkenes.homeassistant"

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  readonly property string workspaceName: "homeassistant"
  readonly property string special: "special:" + workspaceName
  readonly property string home: Quickshell.env("HOME") || ""
  readonly property string profileDir: (Quickshell.env("XDG_DATA_HOME") || home + "/.local/share") + "/omarchy-homeassistant/browser"

  readonly property string url: cleanUrl(setting("url", ""))
  readonly property bool autostart: setting("autostart", true) !== false
  // How the app is shown: fullscreen (over the bar too), tiled (beside the
  // windows on your current workspace) or floating (a centered window). While
  // hidden it always waits on its own special workspace.
  readonly property var modes: ["fullscreen", "tiled", "floating"]
  readonly property string mode: modes.indexOf(setting("mode", "tiled")) >= 0 ? setting("mode", "tiled") : "tiled"
  onModeChanged: poll()
  // Keep Home Assistant's sidebar. Passed to the page as ?sidebar=1, which the
  // ha-kiosk page reads; Home Assistant itself ignores it.
  readonly property bool sidebar: setting("sidebar", false) === true
  readonly property string launchUrl: !url || !sidebar ? url
    : url.replace(/(#.*)?$/, function(hash) { return (url.split("#")[0].indexOf("?") >= 0 ? "&" : "?") + "sidebar=1" + (hash || "") })

  // Chromium names an --app window "chrome-<host>__<path>-<profile>", so the
  // host is enough to recognise the window we just started.
  readonly property string classPrefix: {
    var m = /^https?:\/\/([^\/:?#]+)/i.exec(url)
    return m ? "chrome-" + m[1].toLowerCase() : ""
  }

  readonly property bool shown: specialShown || tiledOut
  property bool running: false        // an app window sits on it
  property bool popupOpen: false
  property bool showWhenAdopted: false
  property double adoptUntil: 0

  function close() { popupOpen = false }

  // Only plain http(s) addresses, bounded, and nothing that could break out of
  // the argument it is passed in.
  function cleanUrl(value) {
    var s = String(value || "").trim()
    if (s.length > 2048 || !/^https?:\/\/[^\s"'`\\]+$/i.test(s)) return ""
    return s
  }

  function dispatch(expr) { Hyprland.dispatch(expr) }
  function luaString(s) { return JSON.stringify(String(s)) }

  function launch(showIt) {
    if (!root.url) return
    root.showWhenAdopted = showIt
    root.adoptUntil = Date.now() + 30000
    Quickshell.execDetached(["omarchy-launch-webapp", root.launchUrl, "--user-data-dir=" + root.profileDir])
    adoptTimer.start()
  }

  function toggle() {
    if (!root.url) { root.popupOpen = true; return }
    pendingToggle = true
    poll()
  }
  property bool pendingToggle: false
  property string placedKey: ""

  // omarchy-shell homeassistant toggle — for a keybinding.
  ShellIpc {
    target: "homeassistant"
    enabled: !root.isSecondaryInstance()
    function toggle(): void { root.toggle() }
  }

  function restartApp() {
    // Close what is there, then start fresh, shown.
    pendingRestart = true
    poll()
  }
  property bool pendingRestart: false

  // One look at Hyprland's windows: is the app running, and is there a fresh
  // window of ours to tuck away?
  function poll() { if (!clients.running) clients.running = true }

  Process {
    id: clients
    command: ["sh", "-c", 'printf \'{"clients":%s,"monitors":%s}\' "$(hyprctl -j clients)" "$(hyprctl -j monitors)"']
    stdout: StdioCollector {
      onStreamFinished: root.handleClients(this.text)
    }
  }

  // Put the app window in the chosen mode. A floating window gets a
  // comfortable size in the middle of its monitor.
  function place(win, monitors) {
    var target = luaString("address:" + win.address)
    var fs = function(action) { dispatch("hl.dsp.window.fullscreen({ mode = \"fullscreen\", action = \"" + action + "\", window = " + target + " })") }
    var flt = function(action) { dispatch("hl.dsp.window.float({ action = \"" + action + "\", window = " + target + " })") }

    if (root.mode === "fullscreen") {
      if (win.floating) flt("off")
      fs("set")
      return
    }
    if (win.fullscreen) fs("unset")
    if (root.mode === "tiled") {
      if (win.floating) flt("off")
      return
    }

    var mon = null
    for (var i = 0; i < monitors.length; i++) if (monitors[i].id === win.monitor) mon = monitors[i]
    if (!mon && monitors.length) mon = monitors[0]
    var scale = mon && mon.scale > 0 ? mon.scale : 1
    var quarter = mon && mon.transform % 2 === 1
    var w = (mon ? (quarter ? mon.height : mon.width) : 1920) / scale
    var h = (mon ? (quarter ? mon.width : mon.height) : 1080) / scale
    var r = mon && mon.reserved ? mon.reserved : [0, 0, 0, 0]
    w -= (r[0] || 0) + (r[2] || 0)
    h -= (r[1] || 0) + (r[3] || 0)
    var width = Math.round(Math.min(w * 0.9, Math.max(1100, Math.min(1800, w * 0.6))))
    var height = Math.round(h * 0.88)
    flt("on")
    dispatch("hl.dsp.window.resize({ x = " + width + ", y = " + height + ", relative = false, window = " + target + " })")
    dispatch("hl.dsp.window.center({ window = " + target + " })")
  }

  property bool specialShown: false   // our special workspace is open
  property bool tiledOut: false       // tiled mode: sitting on a normal workspace
  property string appAddress: ""

  function addr(win) { return luaString("address:" + win.address) }
  function tuckAway(win) {
    dispatch("hl.dsp.window.move({ workspace = " + luaString(root.special) + ", follow = false, window = " + addr(win) + " })")
  }
  function bringHere(win, monitors) {
    var ws = null
    for (var i = 0; i < monitors.length; i++) if (monitors[i].focused) ws = monitors[i].activeWorkspace
    if (!ws && monitors.length) ws = monitors[0].activeWorkspace
    if (!ws) return
    dispatch("hl.dsp.window.move({ workspace = " + luaString(String(ws.id)) + ", follow = true, window = " + addr(win) + " })")
    dispatch("hl.dsp.focus({ window = " + addr(win) + " })")
  }
  function onScreen(win, monitors) {
    for (var i = 0; i < monitors.length; i++)
      if (monitors[i].activeWorkspace && monitors[i].activeWorkspace.id === win.workspace.id) return true
    return false
  }

  function handleClients(text) {
    var data = {}
    try { data = JSON.parse(text) || {} } catch (e) { data = {} }
    var list = Array.isArray(data.clients) ? data.clients : []
    var monitors = Array.isArray(data.monitors) ? data.monitors : []

    // Ours is the window on the special workspace, the one we last placed, or
    // (after a shell restart, with the app tiled out) an app window for the
    // same Home Assistant host.
    var mine = null, stray = null, byClass = null
    for (var i = 0; i < list.length && i < 1000; i++) {
      var c = list[i]
      var ws = c && c.workspace ? String(c.workspace.name || "") : ""
      var cls = String((c && c["class"]) || "")
      var hostMatch = root.classPrefix && cls.indexOf(root.classPrefix) === 0
      if (ws === root.special || (root.appAddress && c.address === root.appAddress)) { if (!mine) mine = c }
      else if (hostMatch && Date.now() < root.adoptUntil) { if (!stray) stray = c }
      else if (hostMatch && !byClass) byClass = c
    }
    if (!mine && !stray && byClass) mine = byClass

    if (root.pendingRestart) {
      root.pendingRestart = false
      if (mine) dispatch("hl.dsp.window.close({ window = " + addr(mine) + " })")
      root.running = false
      root.tiledOut = false
      root.appAddress = ""
      root.launch(true)
      return
    }

    if (stray) {
      // The window we started: tuck it onto the special workspace, put it in
      // the chosen mode, and show it if that was asked for.
      root.appAddress = stray.address
      root.adoptUntil = 0
      adoptTimer.stop()
      root.running = true
      tuckAway(stray)
      place(stray, monitors)
      root.placedKey = stray.address + "|" + root.mode
      if (root.showWhenAdopted) show(stray, monitors, true)
      return
    }

    root.running = !!mine
    root.appAddress = mine ? mine.address : ""
    var inSpecial = !!mine && mine.workspace.name === root.special
    root.tiledOut = !!mine && !inSpecial

    // Apply the mode once per window and whenever it changes; after that the
    // window is left as you arrange it. Leaving tiled mode while the app is
    // out sends it home first.
    if (mine && root.placedKey !== mine.address + "|" + root.mode) {
      root.placedKey = mine.address + "|" + root.mode
      if (!inSpecial && root.mode !== "tiled") { tuckAway(mine); root.tiledOut = false; inSpecial = true }
      place(mine, monitors)
    }

    if (root.pendingToggle) {
      root.pendingToggle = false
      if (!mine) { if (Date.now() >= root.adoptUntil) root.launch(true); return }
      if (!inSpecial) {
        // Tiled out: hide it if you can see it, otherwise fetch it here.
        if (onScreen(mine, monitors)) { tuckAway(mine); root.tiledOut = false }
        else bringHere(mine, monitors)
      } else if (root.specialShown) {
        dispatch("hl.dsp.workspace.toggle_special(" + luaString(root.workspaceName) + ")")
      } else {
        show(mine, monitors, false)
      }
    }
  }

  function show(win, monitors, fresh) {
    if (root.mode === "tiled") { bringHere(win, monitors); root.tiledOut = true }
    else if (!root.specialShown) dispatch("hl.dsp.workspace.toggle_special(" + luaString(root.workspaceName) + ")")
  }

  Timer {
    id: adoptTimer
    interval: 400
    repeat: true
    onTriggered: {
      if (Date.now() >= root.adoptUntil) { stop(); return }
      root.poll()
    }
  }

  // Start hidden with the desktop. Give Hyprland and the network a moment at
  // login; a window already on the workspace (a shell reload) is left alone.
  Timer {
    id: bootTimer
    interval: 2500
    onTriggered: root.bootCheck()
  }
  property bool bootChecking: false
  function bootCheck() {
    if (!root.autostart || !root.url || root.isSecondaryInstance()) return
    bootProbe.running = true
  }
  Process {
    id: bootProbe
    command: ["hyprctl", "-j", "clients"]
    stdout: StdioCollector {
      onStreamFinished: {
        var list = []
        try { list = JSON.parse(this.text) || [] } catch (e) { list = [] }
        for (var i = 0; i < list.length; i++) {
          var c = list[i]
          var cls = String((c && c["class"]) || "")
          if (c && ((c.workspace && c.workspace.name === root.special) || (root.classPrefix && cls.indexOf(root.classPrefix) === 0))) {
            root.poll()
            return
          }
        }
        root.launch(false)
      }
    }
  }

  // The bar draws one widget per monitor; only the first starts the app.
  function isSecondaryInstance() {
    var items = bar && typeof bar.moduleWidgets === "function" ? bar.moduleWidgets(moduleName) : [root]
    return items.length > 0 && items[0] !== root
  }

  Component.onCompleted: bootTimer.start()

  // Follow the special workspace opening and closing on any monitor.
  Connections {
    target: Hyprland
    function onRawEvent(event) {
      if (event.name === "activespecial") {
        var name = String(event.data || "").split(",")[0]
        root.specialShown = name === root.special
      } else if (event.name === "closewindow" || event.name === "openwindow" || event.name === "movewindowv2" || event.name === "workspacev2") {
        root.poll()
      }
    }
  }

  implicitWidth: button.implicitWidth
  implicitHeight: barSize

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    // nf-md-home_assistant
    text: "\u{F07D0}"
    active: root.shown
    opacity: root.running || !root.url ? 1.0 : 0.55
    tooltipText: !root.url ? strings.t("bar.tooltipNoUrl")
      : (root.shown ? strings.t("bar.tooltipShown") : strings.t("bar.tooltipHidden"))
    onPressed: function(buttonCode) {
      if (buttonCode === Qt.RightButton) root.popupOpen = !root.popupOpen
      else root.toggle()
    }
  }

  // ---- settings, written back to this widget's shell.json entry
  function persistSettings(values) {
    var entry = { id: root.moduleName }
    for (var existing in root.settings) if (existing !== "id") entry[existing] = root.settings[existing]
    for (var key in values) entry[key] = values[key]
    root.settings = entry
    if (root.bar && root.bar.shell && typeof root.bar.shell.updateEntryInline === "function")
      root.bar.shell.updateEntryInline(root.moduleName, entry)
  }

  KeyboardPanel {
    id: popup
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen
    contentWidth: popup.fittedContentWidth(Style.space(340))
    contentHeight: popup.fittedContentHeight(column.implicitHeight)

    readonly property color fg: root.bar ? root.bar.foreground : Commons.Color.foreground
    readonly property string fontFamily: root.bar ? root.bar.fontFamily : Style.font.family

    Column {
      id: column
      anchors.fill: parent
      spacing: Style.space(8)

      Text {
        textFormat: Text.PlainText
        text: strings.t("panel.title")
        color: popup.fg
        font.family: popup.fontFamily
        font.pixelSize: Style.font.subtitle
        font.bold: true
      }

      PanelSectionHeader { foreground: popup.fg; text: strings.t("panel.url") }

      TextField {
        id: urlField
        width: parent.width
        foreground: popup.fg
        text: root.setting("url", "")
        placeholderText: "http://homeassistant.local:8123/lovelace/0"
        onAccepted: saveButton.clicked()
      }

      Text {
        width: parent.width
        wrapMode: Text.Wrap
        textFormat: Text.PlainText
        readonly property bool bad: urlField.text.trim() !== "" && root.cleanUrl(urlField.text) === ""
        text: bad ? strings.t("panel.urlInvalid") : strings.t("panel.urlHint")
        color: bad ? Commons.Color.urgent : Qt.darker(popup.fg, 1.4)
        font.family: popup.fontFamily
        font.pixelSize: Style.font.caption
      }

      Item {
        width: parent.width
        height: Math.max(autoLabel.implicitHeight, autoToggle.implicitHeight)
        Text {
          id: autoLabel
          anchors.left: parent.left
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: strings.t("panel.autostart")
          color: popup.fg
          font.family: popup.fontFamily
          font.pixelSize: Style.font.body
        }
        ToggleSwitch {
          id: autoToggle
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          checked: root.autostart
          foreground: popup.fg
          onToggled: root.persistSettings({ autostart: !root.autostart })
        }
      }

      Item {
        width: parent.width
        height: Math.max(sideLabel.implicitHeight, sideToggle.implicitHeight)
        Text {
          id: sideLabel
          anchors.left: parent.left
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: strings.t("panel.sidebar")
          color: popup.fg
          font.family: popup.fontFamily
          font.pixelSize: Style.font.body
        }
        ToggleSwitch {
          id: sideToggle
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          checked: root.sidebar
          foreground: popup.fg
          onToggled: {
            root.persistSettings({ sidebar: !root.sidebar })
            if (root.running) Qt.callLater(root.restartApp)
          }
        }
      }

      PanelSectionHeader { foreground: popup.fg; text: strings.t("panel.mode") }

      Row {
        spacing: Style.space(6)
        Repeater {
          model: root.modes
          Button {
            required property string modelData
            text: strings.t("mode." + modelData)
            foreground: popup.fg
            selected: root.mode === modelData
            onClicked: root.persistSettings({ mode: modelData })
          }
        }
      }

      PanelSeparator { foreground: popup.fg }

      Row {
        spacing: Style.space(8)
        Button {
          id: saveButton
          text: strings.t("panel.save")
          foreground: popup.fg
          enabled: root.cleanUrl(urlField.text) !== ""
          onClicked: {
            var next = root.cleanUrl(urlField.text)
            if (!next) return
            var changed = next !== root.url
            root.persistSettings({ url: next })
            if (changed) Qt.callLater(root.restartApp)
            root.popupOpen = false
          }
        }
        Button {
          text: strings.t("panel.restart")
          foreground: popup.fg
          enabled: !!root.url
          onClicked: { root.restartApp(); root.popupOpen = false }
        }
      }

      Text {
        width: parent.width
        wrapMode: Text.Wrap
        textFormat: Text.PlainText
        text: strings.t("panel.signIn")
        color: Qt.darker(popup.fg, 1.4)
        font.family: popup.fontFamily
        font.pixelSize: Style.font.caption
      }
    }
  }
}
