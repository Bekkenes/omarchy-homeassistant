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

  // Chromium names an --app window "chrome-<host>__<path>-<profile>", so the
  // host is enough to recognise the window we just started.
  readonly property string classPrefix: {
    var m = /^https?:\/\/([^\/:?#]+)/i.exec(url)
    return m ? "chrome-" + m[1].toLowerCase() : ""
  }

  property bool shown: false          // our special workspace is on screen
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
    Quickshell.execDetached(["omarchy-launch-webapp", root.url, "--user-data-dir=" + root.profileDir])
    adoptTimer.start()
  }

  function toggle() {
    if (!root.url) { root.popupOpen = true; return }
    pendingToggle = true
    poll()
  }
  property bool pendingToggle: false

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
    command: ["hyprctl", "-j", "clients"]
    stdout: StdioCollector {
      onStreamFinished: root.handleClients(this.text)
    }
  }

  function handleClients(text) {
    var list = []
    try { list = JSON.parse(text) || [] } catch (e) { list = [] }
    var mine = null, stray = null
    for (var i = 0; i < list.length && i < 1000; i++) {
      var c = list[i]
      var ws = c && c.workspace ? String(c.workspace.name || "") : ""
      var cls = String((c && c["class"]) || "")
      if (ws === root.special && !mine) mine = c
      else if (root.classPrefix && cls.indexOf(root.classPrefix) === 0 && Date.now() < root.adoptUntil && !stray) stray = c
    }

    if (root.pendingRestart) {
      root.pendingRestart = false
      for (var j = 0; j < list.length; j++) {
        var w = list[j]
        if (w && w.workspace && w.workspace.name === root.special)
          dispatch("hl.dsp.window.close({ window = " + luaString("address:" + w.address) + " })")
      }
      root.running = false
      root.launch(true)
      return
    }

    if (stray) {
      // The window we started: move it onto the special workspace without
      // following it, then open the workspace if it was asked for.
      dispatch("hl.dsp.window.move({ workspace = " + luaString(root.special) + ", follow = false, window = " + luaString("address:" + stray.address) + " })")
      root.adoptUntil = 0
      adoptTimer.stop()
      root.running = true
      if (root.showWhenAdopted && !root.shown) dispatch("hl.dsp.workspace.toggle_special(" + luaString(root.workspaceName) + ")")
      return
    }

    root.running = !!mine
    if (root.pendingToggle) {
      root.pendingToggle = false
      if (mine) dispatch("hl.dsp.workspace.toggle_special(" + luaString(root.workspaceName) + ")")
      else if (Date.now() >= root.adoptUntil) root.launch(true)
    }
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
        for (var i = 0; i < list.length; i++)
          if (list[i] && list[i].workspace && list[i].workspace.name === root.special) { root.running = true; return }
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
        root.shown = name === root.special
      } else if (event.name === "closewindow" || event.name === "openwindow" || event.name === "movewindowv2") {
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
