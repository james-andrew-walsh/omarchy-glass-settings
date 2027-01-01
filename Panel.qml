import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

// An icon in the bar, and under it a panel for the monitor that bar is on: what it can do, one button
// for the best of it, and the glass screensaver's own settings. display.sh does the work.
Panel {
  id: root
  moduleName: "io.github.james-andrew-walsh.glass-settings"
  ipcTarget: moduleName

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  readonly property color foreground: bar ? bar.foreground : Commons.Color.popups.text
  readonly property color dim: Qt.darker(foreground, 1.4)
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family
  readonly property string script: String(Qt.resolvedUrl("display.sh")).replace(/^file:\/\//, "")

  // ---- What display.sh says ----
  property var desk: ({ monitors: [], trial: null, installed: true, installer: true, current: true, glassHdr: false, quality: "", sound: "" })
  readonly property string screenName: button.QsWindow.window && button.QsWindow.window.screen ? button.QsWindow.window.screen.name : ""
  readonly property var monitor: {
    const all = desk.monitors
    return all.find((m) => m.name === screenName) || all.find((m) => m.focused) || all[0] || null
  }
  readonly property var info: monitor ? Model.view(monitor) : null
  readonly property var trial: desk.trial && info && desk.trial.output === info.output ? desk.trial : null
  readonly property string quality: ["low", "medium", "high"].indexOf(desk.quality) < 0 ? (desk.quality ? "low" : "medium") : desk.quality
  readonly property bool sound: desk.sound === "on"
  property string problem: ""
  readonly property bool busy: change.running

  function refresh() { if (!reader.running) reader.running = true }

  Process {
    id: reader
    command: ["bash", root.script, "state"]
    stdout: StdioCollector {
      onStreamFinished: {
        let read = null
        try { read = JSON.parse(text) } catch (e) { return }
        const was = root.trial
        root.desk = read
        if (root.trial && !was) {
          root.secondsLeft = Math.ceil(root.trial.until - Date.now() / 1000)
          root.since = Date.now()
          root.open() // also after the bar was rebuilt by the change itself
        }
      }
    }
  }

  // One change at a time. Anything asked for meanwhile is dropped, except the glass settings, which wait.
  property var waiting: []
  function run(args) {
    if (change.running) return
    problem = ""
    change.command = ["bash", script].concat(args)
    change.running = true
  }
  function set(key, value) {
    desk = Object.assign({}, desk, { [key]: value }) // shown at once
    if (change.running) { waiting = waiting.concat([[key, value]]); return }
    run(["set", key, value])
  }
  Process {
    id: change
    stderr: StdioCollector { id: said }
    onExited: function(code) {
      // 3: it had gone back by itself just before Keep
      if (code !== 0 && code !== 3) root.problem = strings.t("failed").arg(said.text.trim().split("\n").pop())
      if (root.waiting.length) {
        const next = root.waiting[0]
        root.waiting = root.waiting.slice(1)
        Qt.callLater(root.run, ["set"].concat(next))
      } else {
        root.refresh()
      }
    }
  }

  function attempt(mode, hdr) { if (info && mode) run(["try", info.output, mode, hdr ? "on" : "off"]) }
  function useBest() { if (info && info.improvable) attempt(info.best.mode, info.hdr) }
  // Not in the first moments, or the Enter that started the change could also keep it.
  function keep() { if (trial && Date.now() - since > 800) run(["keep"]) }
  // Omarchy's own installer, in the terminal window its menu opens for it, so its messages can be read.
  readonly property string screensaver: "https://github.com/james-andrew-walsh/omarchy-glass-screensaver.git"
  function install() {
    root.close()
    Quickshell.execDetached(["omarchy-launch-floating-terminal-with-presentation", "omarchy-screensaver-install " + screensaver])
  }
  function preview() {
    root.close()
    Quickshell.execDetached(desk.current ? ["omarchy-launch-screensaver", "force"] : ["omarchy-screensaver-set", "glass"])
  }

  property int secondsLeft: 0
  property real since: 0
  Timer {
    interval: 250
    repeat: true
    running: root.trial !== null
    onTriggered: {
      root.secondsLeft = Math.max(0, Math.ceil(root.trial.until - Date.now() / 1000))
      if (root.secondsLeft === 0) root.refresh()
    }
  }
  // Someone may change the monitor elsewhere, plug in another, or answer from another monitor's bar.
  Timer { interval: root.trial ? 1000 : 4000; repeat: true; running: root.opened && !root.busy; onTriggered: root.refresh() }
  Component.onCompleted: refresh()

  function words(width, height, rate, hdr, sized, coloured) {
    const hz = Commons.I18n.formatNumber(Math.round(rate))
    const text = sized ? strings.t("size").arg(width).arg(height).arg(hz) : strings.t("rate").arg(hz)
    return coloured ? strings.t(hdr ? "withHdr" : "withoutHdr").arg(text) : text
  }
  // The change being tried and what was before it, naming only what differs, and the rate.
  readonly property var tried: {
    if (!trial) return ({ now: "", was: "" })
    const m = /^(\d+)x(\d+)@([\d.]+)$/.exec(trial.mode), was = trial.was
    const sized = Number(m[1]) !== was.width || Number(m[2]) !== was.height, coloured = trial.hdr !== was.hdr
    return { now: words(m[1], m[2], Number(m[3]), trial.hdr, sized, coloured), was: words(was.width, was.height, was.rate, was.hdr, sized, coloured) }
  }

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  // ---- Keyboard: rows from top to bottom, and a place in each ----
  readonly property var rows: {
    const list = []
    if (desk.installed) list.push("preview")
    if (info && info.rates.length > 1) list.push("rate")
    if (info && (info.offersHdr || info.hdr)) list.push("hdr")
    if (info && info.improvable) list.push("best")
    return list.concat(desk.installed ? ["detail", "sound"] : desk.installer ? ["install"] : [])
  }
  readonly property var levels: ["low", "medium", "high"]
  property string row: ""
  property int place: 0
  function at(name, index) { return row === name && place === (index || 0) }
  function point(name, index) { row = name; place = index || 0 }
  function enter(name) {
    row = name
    place = name === "rate" ? Math.max(0, info.rates.findIndex((r) => r.on)) : name === "detail" ? levels.indexOf(quality) : 0
  }
  function move(dx, dy) {
    const i = rows.indexOf(row)
    if (!rows.length) return
    if (i < 0) enter(rows[0])
    else if (dy) enter(rows[Math.max(0, Math.min(rows.length - 1, i + dy))])
    else place = Math.max(0, Math.min((row === "rate" ? info.rates.length : row === "detail" ? 3 : 1) - 1, place + dx))
  }
  function activate() {
    if (row === "preview") preview()
    else if (row === "rate") pickRate(info.rates[place])
    else if (row === "hdr") attempt(info.mode, !info.hdr)
    else if (row === "best") useBest()
    else if (row === "install") install()
    else if (row === "detail") set("quality", levels[place])
    else if (row === "sound") set("sound", sound ? "off" : "on")
  }
  function pickRate(rate) { if (rate && !rate.on) attempt(rate.mode, info.hdr) }

  onOpenedChanged: if (opened) { row = ""; problem = ""; refresh() }

  Connections {
    target: root.bar
    ignoreUnknownSignals: true
    function onActivePopoutChanged() {
      if (root.opened && root.bar && root.bar.activePopout !== root) root.closeForPopoutSwitch()
    }
  }

  // Four tiles, two of them lit.
  component Tiles: Grid {
    property color ink: root.foreground
    property real size: 16
    columns: 2
    spacing: size / 8
    width: size
    height: size
    Repeater {
      model: [1, 0.45, 0.45, 1]
      Rectangle { required property real modelData; width: size * 7 / 16; height: width; radius: size / 11; color: ink; opacity: modelData }
    }
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    tooltipText: strings.t("tooltip")
    iconComponent: Component { Tiles { ink: button.foreground } }
    onPressed: function(which) { if (which === Qt.LeftButton) root.toggle() }
  }

  component Words: Text {
    textFormat: Text.PlainText
    color: root.foreground
    font.family: root.fontFamily
    font.pixelSize: Style.font.body
    wrapMode: Text.WordWrap
  }
  component Note: Words {
    color: root.dim
    font.pixelSize: Style.font.bodySmall
  }
  // A name and a line about it, with a control at the end.
  component Setting: Item {
    id: setting
    property string name: ""
    property string note: ""
    property bool attention: false
    property real overhang: 0 // room a switch leaves for its cursor ring
    default property alias control: holder.data
    width: parent ? parent.width : 0
    implicitHeight: Math.max(labels.implicitHeight, holder.childrenRect.height)
    Column {
      id: labels
      anchors.left: parent.left
      anchors.right: holder.left
      anchors.rightMargin: Style.space(12)
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.space(2)
      Words { width: parent.width; text: setting.name; font.bold: true }
      Note { width: parent.width; text: setting.note; visible: text !== ""; color: setting.attention ? Commons.Color.accent : root.dim }
    }
    Item {
      id: holder
      anchors.right: parent.right
      anchors.rightMargin: -setting.overhang
      anchors.verticalCenter: parent.verticalCenter
      width: childrenRect.width
      height: childrenRect.height
    }
  }
  component Pill: Button {
    property string spot: ""
    property int slot: 0
    foreground: root.foreground
    fontFamily: root.fontFamily
    bordered: true
    hasCursor: root.at(spot, slot)
    onHovered: function(over) { if (over) root.point(spot, slot) }
  }

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: panel.loadedContent
    contentWidth: panel.fittedContentWidth(Style.space(380))
    contentHeight: panel.fittedContentHeight(panel.loadedContentHeight)

    content: PanelKeyCatcher {
      implicitHeight: root.trial ? asking.implicitHeight : settings.implicitHeight
      anchors.fill: parent

      onMoveRequested: function(dx, dy) { if (!root.trial) root.move(dx, dy) }
      onActivateRequested: if (!root.trial) root.activate()
      onReturnRequested: if (root.trial) root.keep()
      onCloseRequested: root.trial ? root.run(["back"]) : root.close()
      onTabRequested: function(direction) { if (!root.trial) root.switchPanel(direction) }

      // ---- While a change is being tried ----
      Column {
        id: asking
        visible: root.trial !== null
        width: parent.width
        spacing: Style.space(14)

        Words { width: parent.width; text: strings.t("keepTitle"); font.pixelSize: Style.font.title; font.bold: true }
        Words { width: parent.width; text: strings.t("trying").arg(root.tried.now) }
        Rectangle {
          width: parent.width
          height: Style.space(6)
          radius: Math.min(Style.cornerRadius, height / 2)
          color: Style.normalFillFor(root.foreground, Commons.Color.accent)
          Rectangle {
            width: parent.width * Math.min(1, root.secondsLeft / 15)
            height: parent.height
            radius: parent.radius
            color: Commons.Color.accent
          }
        }
        Note { width: parent.width; text: strings.t("goingBack").arg(root.tried.was).arg(Commons.I18n.formatNumber(root.secondsLeft)) }
        Row {
          id: answers
          width: parent.width
          spacing: Style.space(10)
          Pill { width: (answers.width - answers.spacing) / 2; text: strings.t("keep"); selected: true; onClicked: root.keep() }
          Pill { width: (answers.width - answers.spacing) / 2; text: strings.t("back"); onClicked: root.run(["back"]) }
        }
        Note { width: parent.width; text: strings.t("keys") }
      }

      // ---- The settings ----
      Column {
        id: settings
        visible: root.trial === null
        width: parent.width
        spacing: Style.space(14)

        PanelHero {
          title: strings.t("title")
          meta: root.info ? root.info.title : ""
          foreground: root.foreground
          fontFamily: root.fontFamily
          iconComponent: Component { Tiles { ink: Commons.Color.accent; size: Style.font.display } }
          trailingControl: Component {
            Pill {
              visible: root.desk.installed
              spot: "preview"
              text: strings.t(root.desk.current ? "preview" : "use")
              onClicked: root.preview()
            }
          }
        }
        Note {
          width: parent.width
          visible: root.desk.installed && !root.desk.current
          text: strings.t("unused")
        }

        PanelSeparator { foreground: root.foreground }

        Setting {
          visible: root.info !== null
          name: strings.t("resolution")
          attention: root.info !== null && root.info.smaller
          note: !root.info ? "" : root.info.smaller ? strings.t("canSize").arg(root.info.best.w).arg(root.info.best.h) : strings.t("best")
          Words { text: root.info ? root.info.width + " × " + root.info.height : "" }
        }

        Setting {
          visible: root.info !== null
          name: strings.t("refresh")
          attention: root.info !== null && root.info.slower
          note: !root.info ? "" : root.info.slower ? strings.t("canRate").arg(Commons.I18n.formatNumber(root.info.top)) : strings.t("best")
          Row {
            spacing: Style.space(6)
            Repeater {
              model: root.info ? root.info.rates : []
              Pill {
                required property var modelData
                required property int index
                spot: "rate"
                slot: index
                horizontalPadding: Style.spacing.md
                text: strings.t("rate").arg(Commons.I18n.formatNumber(modelData.hz))
                selected: modelData.on
                onClicked: root.pickRate(modelData)
              }
            }
          }
        }

        Setting {
          visible: root.info !== null
          name: strings.t("hdr")
          note: !root.info ? "" : strings.t(root.info.hdr ? (root.desk.glassHdr ? "hdrBoth" : "hdrOn") : root.info.offersHdr ? "hdrOff" : "hdrNone")
          overhang: hdrSwitch.cursorPad
          ToggleSwitch {
            id: hdrSwitch
            visible: root.info !== null && (root.info.offersHdr || root.info.hdr)
            width: visible ? implicitWidth : 0
            checked: root.info !== null && root.info.hdr
            busy: root.busy
            foreground: root.foreground
            hasCursor: root.at("hdr")
            onHovered: function(over) { if (over) root.point("hdr") }
            onToggled: root.attempt(root.info.mode, !root.info.hdr)
          }
        }

        Column {
          visible: root.info !== null && root.info.improvable
          width: parent.width
          spacing: Style.space(8)
          Pill {
            spot: "best"
            width: parent.width
            verticalPadding: Style.space(10)
            selected: true
            text: strings.t(root.busy ? "switching" : "useBest")
            onClicked: root.useBest()
          }
          Note {
            width: parent.width
            text: root.info && root.info.best
              ? strings.t("bestNote").arg(root.words(root.info.best.w, root.info.best.h, root.info.best.rate, false, root.info.smaller, false)) : ""
          }
        }
        Words { visible: root.info !== null && !root.info.improvable; text: "✓ " + strings.t("atBest"); color: Commons.Color.accent }
        Note { visible: text !== ""; width: parent.width; text: root.problem; color: root.bar ? root.bar.urgent : root.foreground }

        PanelSeparator { foreground: root.foreground }

        Column {
          visible: !root.desk.installed
          width: parent.width
          spacing: Style.space(8)
          Words { text: strings.t("missing"); font.bold: true }
          Note { width: parent.width; text: strings.t(root.desk.installer ? "missingNote" : "tooOld") }
          Pill {
            visible: root.desk.installer
            spot: "install"
            width: parent.width
            text: strings.t("install")
            onClicked: root.install()
          }
        }

        Column {
          visible: root.desk.installed
          width: parent.width
          spacing: Style.space(8)
          Words { text: strings.t("detail"); font.bold: true }
          Row {
            id: details
            width: parent.width
            spacing: Style.space(6)
            Repeater {
              model: root.levels
              Pill {
                required property string modelData
                required property int index
                spot: "detail"
                slot: index
                width: (details.width - details.spacing * 2) / 3
                text: strings.t(modelData)
                selected: root.quality === modelData
                onClicked: root.set("quality", modelData)
              }
            }
          }
          Note { width: parent.width; text: strings.t(root.quality + "Note") }
        }

        Setting {
          visible: root.desk.installed
          name: strings.t("sound")
          note: strings.t("soundNote")
          overhang: soundSwitch.cursorPad
          ToggleSwitch {
            id: soundSwitch
            checked: root.sound
            foreground: root.foreground
            hasCursor: root.at("sound")
            onHovered: function(over) { if (over) root.point("sound") }
            onToggled: root.set("sound", root.sound ? "off" : "on")
          }
        }
      }
    }
  }
}
