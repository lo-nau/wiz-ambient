import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

BarWidget {
  id: root

  moduleName: "lo.wiz-ambient"
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  readonly property string homeDir: Quickshell.env("HOME") || ""
  readonly property string stateDirPath: (Quickshell.env("XDG_STATE_HOME") || (homeDir + "/.local/state")) + "/wiz-ambient"
  readonly property string cliBin: homeDir ? (homeDir + "/.local/bin/wiz-ambient") : "wiz-ambient"

  property bool popupOpen: false
  property bool hasState: false
  property var luxValue: null
  property var ambientEstimate: null
  property real lightDelta: 0
  property bool lightsOn: false
  property bool autoMode: true
  property string pausedReason: ""
  property real onBelow: 40
  property real offAbove: 250
  property bool quietHoursEnabled: true
  property string quietHoursStart: "23:00"
  property string quietHoursEnd: "07:00"
  property var deviceList: []
  property var pendingDeviceList: null

  property string editingMac: ""
  property string editingDraft: ""

  property var cmdQueue: []

  readonly property bool anyUnreachable: {
    for (var i = 0; i < deviceList.length; i++) {
      if (deviceList[i] && deviceList[i].reachable === false) return true
    }
    return false
  }

  function close() {
    editingMac = ""
    editingDraft = ""
    if (pendingDeviceList !== null) {
      deviceList = pendingDeviceList
      pendingDeviceList = null
    }
    popupOpen = false
  }

  onPopupOpenChanged: {
    if (!popupOpen) {
      editingMac = ""
      editingDraft = ""
      if (pendingDeviceList !== null) {
        deviceList = pendingDeviceList
        pendingDeviceList = null
      }
    }
  }

  function sanitizePlain(text) {
    return String(text || "").replace(/[\x00-\x1f\x7f<>]/g, "").slice(0, 64)
  }

  function resetState() {
    root.hasState = false
    root.luxValue = null
    root.ambientEstimate = null
    root.lightDelta = 0
    root.lightsOn = false
    root.autoMode = true
    root.pausedReason = ""
    root.onBelow = 40
    root.offAbove = 250
    root.quietHoursEnabled = true
    root.quietHoursStart = "23:00"
    root.quietHoursEnd = "07:00"
    root.pendingDeviceList = null
    if (root.editingMac === "") root.deviceList = []
  }

  function parseState(rawText) {
    var content = String(rawText || "").trim()
    if (!content || content.length > 65536) {
      resetState()
      return
    }
    try {
      var data = JSON.parse(content)
      if (!data || typeof data !== "object") {
        resetState()
        return
      }
      root.hasState = true
      root.luxValue = (typeof data.lux === "number" && isFinite(data.lux)) ? data.lux : null
      root.ambientEstimate = (typeof data.ambient_estimate === "number" && isFinite(data.ambient_estimate)) ? data.ambient_estimate : null
      root.lightDelta = (typeof data.light_delta === "number" && isFinite(data.light_delta)) ? Math.max(0, data.light_delta) : 0
      root.lightsOn = Boolean(data.lights_on)
      root.autoMode = data.auto === undefined ? true : Boolean(data.auto)
      root.pausedReason = sanitizePlain(data.paused_reason || "")
      root.onBelow = (typeof data.on_below === "number" && isFinite(data.on_below)) ? data.on_below : 40
      root.offAbove = (typeof data.off_above === "number" && isFinite(data.off_above)) ? data.off_above : 250
      root.quietHoursEnabled = data.quiet_hours_enabled === undefined ? true : Boolean(data.quiet_hours_enabled)
      root.quietHoursStart = sanitizePlain(data.quiet_hours_start || "23:00")
      root.quietHoursEnd = sanitizePlain(data.quiet_hours_end || "07:00")

      var parsedDevices = []
      if (Array.isArray(data.devices)) {
        var limit = Math.min(data.devices.length, 32)
        for (var i = 0; i < limit; i++) {
          var item = data.devices[i]
          if (!item || typeof item !== "object") continue
          parsedDevices.push({
            name: sanitizePlain(item.name || "device"),
            mac: sanitizePlain(item.mac || item.name || String(i)),
            type: sanitizePlain(item.type || "bulb"),
            on: Boolean(item.on),
            reachable: item.reachable === undefined ? true : Boolean(item.reachable)
          })
        }
      }
      if (root.editingMac !== "") {
        root.pendingDeviceList = parsedDevices
      } else {
        root.deviceList = parsedDevices
        root.pendingDeviceList = null
      }
    } catch (e) {
      resetState()
    }
  }

  function enqueueCli(argv) {
    var next = root.cmdQueue.slice()
    next.push(argv)
    root.cmdQueue = next
    pumpCliQueue()
  }

  function pumpCliQueue() {
    if (cliProcess.running || root.cmdQueue.length === 0) return
    var next = root.cmdQueue.slice()
    var argv = next.shift()
    root.cmdQueue = next
    cliProcess.command = [root.cliBin].concat(argv)
    cliProcess.running = true
  }

  function toggleDevice(mac) {
    if (!mac) return
    enqueueCli(["device", String(mac), "toggle"])
  }

  function toggleQuietHours() {
    root.quietHoursEnabled = !root.quietHoursEnabled
    enqueueCli(["quiet", root.quietHoursEnabled ? "on" : "off"])
  }

  function startRename(mac, currentName) {
    root.editingMac = String(mac || "")
    root.editingDraft = String(currentName || "")
  }

  function cancelRename() {
    root.editingMac = ""
    root.editingDraft = ""
    if (root.pendingDeviceList !== null) {
      root.deviceList = root.pendingDeviceList
      root.pendingDeviceList = null
    }
  }

  function commitRename(mac, rawName) {
    var cleaned = sanitizePlain(rawName).trim().slice(0, 48)
    var targetMac = String(mac || "")
    root.editingMac = ""
    root.editingDraft = ""
    if (!cleaned || !targetMac) {
      if (root.pendingDeviceList !== null) {
        root.deviceList = root.pendingDeviceList
        root.pendingDeviceList = null
      }
      return
    }
    var baseList = root.pendingDeviceList !== null ? root.pendingDeviceList : root.deviceList
    root.pendingDeviceList = null
    var updated = []
    for (var i = 0; i < baseList.length; i++) {
      var d = baseList[i]
      if (d && d.mac === targetMac) {
        updated.push({ name: cleaned, mac: d.mac, type: d.type, on: d.on, reachable: d.reachable })
      } else {
        updated.push(d)
      }
    }
    root.deviceList = updated
    enqueueCli(["rename", targetMac, cleaned])
  }

  function setSensitivity(onVal) {
    var clamped = Math.max(5, Math.min(200, Math.round(Number(onVal) || 40)))
    root.onBelow = clamped
    root.offAbove = clamped + 210
    enqueueCli(["sensitivity", String(clamped)])
  }

  function modeLabel() {
    if (root.pausedReason === "quiet_hours") return strings.t("mode.quietHours")
    if (root.pausedReason === "manual_hold") return strings.t("mode.manualHold")
    if (root.pausedReason === "auto_off" || !root.autoMode) return strings.t("mode.autoOff")
    if (root.pausedReason !== "") {
      var key = "pause." + root.pausedReason
      var translated = strings.t(key)
      return strings.t("mode.paused").arg(translated === key ? root.pausedReason : translated)
    }
    return strings.t("mode.auto")
  }

  function glyphText() {
    if (root.anyUnreachable) return "󱧢"
    if (root.pausedReason === "quiet_hours") return root.lightsOn ? "󱩌" : "󱩍"
    if (root.lightsOn) return root.autoMode ? "󱠀" : "󰛨"
    return root.autoMode ? "󱠁" : "󰌶"
  }

  function formattedLux(val) {
    if (val === null || val === undefined || isNaN(val)) return "—"
    return Commons.I18n.formatNumber(Number(val), 1)
  }

  function tooltipSummary() {
    var luxLine
    if (root.luxValue === null) {
      luxLine = strings.t("tooltip.luxUnknown")
    } else if (root.ambientEstimate !== null && root.lightsOn && root.lightDelta > 0) {
      luxLine = strings.t("tooltip.lux").arg(formattedLux(root.luxValue)).arg(formattedLux(root.ambientEstimate))
    } else {
      luxLine = strings.t("tooltip.luxNoEst").arg(formattedLux(root.luxValue))
    }
    return sanitizePlain(luxLine) + "\n" + sanitizePlain(modeLabel())
  }

  Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
  }

  Process {
    id: cliProcess
    onExited: {
      stateFile.reload()
      root.pumpCliQueue()
    }
  }

  FileView {
    id: stateFile
    path: root.stateDirPath + "/state.json"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: root.parseState(text())
    onLoadFailed: root.resetState()
  }

  FileView {
    path: root.stateDirPath
    watchChanges: true
    printErrors: false
    onFileChanged: stateFile.reload()
  }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.glyphText()
    centerFigures: false
    active: root.anyUnreachable || (root.pausedReason !== "" && root.pausedReason !== "auto_off" && root.pausedReason !== "quiet_hours")
    dimmed: ((!root.autoMode || root.pausedReason === "quiet_hours") && !root.lightsOn && !root.anyUnreachable)
    tooltipText: root.tooltipSummary()
    onPressed: function(mouseButton) {
      if (mouseButton === Qt.RightButton) {
        root.enqueueCli(["auto", "toggle"])
      } else if (mouseButton === Qt.LeftButton) {
        root.popupOpen = !root.popupOpen
      }
    }
  }

  KeyboardPanel {
    id: popup
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen
    focusTarget: panelKeyScope
    contentWidth: popup.fittedContentWidth(Style.space(310))
    contentHeight: popup.fittedContentHeight(column.implicitHeight)

    FocusScope {
      id: panelKeyScope
      width: parent.width
      implicitHeight: column.implicitHeight

      Keys.onEscapePressed: function(event) {
        if (root.editingMac !== "") {
          root.cancelRename()
        } else {
          root.close()
        }
        event.accepted = true
      }

      Column {
        id: column
        width: parent.width
        spacing: Style.space(10)

        Row {
          width: parent.width
          spacing: Style.space(8)

          Text {
            textFormat: Text.PlainText
            text: strings.t("title")
            color: Commons.Color.popups.text
            font.family: Style.font.family
            font.pixelSize: Style.font.subtitle
            font.bold: true
            width: parent.width - modeText.implicitWidth - parent.spacing
            anchors.verticalCenter: parent.verticalCenter
            elide: Text.ElideRight
          }

          Text {
            id: modeText
            textFormat: Text.PlainText
            text: root.modeLabel()
            color: (root.anyUnreachable || (root.pausedReason !== "" && root.pausedReason !== "auto_off" && root.pausedReason !== "quiet_hours")) ? Commons.Color.urgent : Commons.Color.popups.text
            opacity: 0.8
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
            anchors.verticalCenter: parent.verticalCenter
          }
        }

        Column {
          width: parent.width
          spacing: Style.space(2)

          Text {
            textFormat: Text.PlainText
            text: strings.t("popup.luxReading").arg(root.formattedLux(root.luxValue))
            color: Commons.Color.popups.text
            font.family: Style.font.family
            font.pixelSize: Style.font.body
            width: parent.width
            wrapMode: Text.WordWrap
          }

          Text {
            visible: root.ambientEstimate !== null && (root.lightsOn || root.lightDelta > 0)
            textFormat: Text.PlainText
            text: strings.t("popup.luxEstimate").arg(root.formattedLux(root.ambientEstimate)).arg(root.formattedLux(root.lightDelta))
            color: Commons.Color.popups.text
            opacity: 0.75
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
            width: parent.width
            wrapMode: Text.WordWrap
          }
        }

        Column {
          width: parent.width
          spacing: Style.space(2)

          Row {
            width: parent.width
            spacing: Style.space(8)

            Text {
              textFormat: Text.PlainText
              text: strings.t("popup.sensitivity")
              color: Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
              font.bold: true
              width: parent.width - sensReadout.implicitWidth - parent.spacing
              anchors.verticalCenter: parent.verticalCenter
            }

            Text {
              id: sensReadout
              textFormat: Text.PlainText
              readonly property int liveOn: Math.round(sensitivitySlider.liveValue)
              readonly property int liveOff: sensitivitySlider.dragging ? (liveOn + 210) : Math.round(root.offAbove)
              text: strings.t("popup.sensitivityThresholds")
                .arg(Commons.I18n.formatNumber(liveOn, 0))
                .arg(Commons.I18n.formatNumber(liveOff, 0))
              color: Commons.Color.popups.text
              opacity: 0.75
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
              anchors.verticalCenter: parent.verticalCenter
            }
          }

          PanelSlider {
            id: sensitivitySlider
            bar: root.bar
            width: parent.width
            minimum: 5
            maximum: 200
            step: 5
            integer: true
            value: Math.max(5, Math.min(200, Math.round(root.onBelow)))
            onReleased: function(v) { root.setSensitivity(v) }
            onRightClicked: root.setSensitivity(40)
          }

          Item {
            width: parent.width
            height: darkerLabel.implicitHeight

            Text {
              id: darkerLabel
              anchors.left: parent.left
              textFormat: Text.PlainText
              text: strings.t("popup.sensitivityDarker")
              color: Commons.Color.popups.text
              opacity: 0.55
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
            }

            Text {
              anchors.right: parent.right
              textFormat: Text.PlainText
              text: strings.t("popup.sensitivityBrighter")
              color: Commons.Color.popups.text
              opacity: 0.55
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
            }
          }
        }

        Row {
          width: parent.width
          spacing: Style.space(8)

          Text {
            textFormat: Text.PlainText
            text: strings.t("popup.quietHours").arg(root.quietHoursStart).arg(root.quietHoursEnd)
            color: Commons.Color.popups.text
            opacity: root.quietHoursEnabled ? 0.9 : 0.55
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
            width: parent.width - quietSwitch.width - parent.spacing
            anchors.verticalCenter: parent.verticalCenter
            elide: Text.ElideRight
          }

          ToggleSwitch {
            id: quietSwitch
            checked: root.quietHoursEnabled
            anchors.verticalCenter: parent.verticalCenter
            onToggled: root.toggleQuietHours()
          }
        }

        Column {
          width: parent.width
          spacing: Style.space(6)

          Text {
            visible: root.deviceList.length === 0
            textFormat: Text.PlainText
            text: strings.t("popup.noDevices")
            color: Commons.Color.popups.text
            opacity: 0.65
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
            width: parent.width
          }

          Repeater {
            model: root.deviceList

            Item {
              id: deviceRow
              required property var modelData
              readonly property bool isEditing: root.editingMac === modelData.mac
              width: parent.width
              height: isEditing ? Math.max(Style.space(28), editRow.implicitHeight) : Math.max(Style.space(26), viewRow.implicitHeight)

              Row {
                id: viewRow
                visible: !deviceRow.isEditing
                width: parent.width
                spacing: Style.space(6)
                anchors.verticalCenter: parent.verticalCenter

                Item {
                  id: nameButton
                  width: parent.width - toggleBtn.implicitWidth - parent.spacing
                  height: Style.space(24)
                  anchors.verticalCenter: parent.verticalCenter

                  Row {
                    anchors.fill: parent
                    spacing: Style.space(5)

                    Text {
                      id: nameText
                      textFormat: Text.PlainText
                      text: deviceRow.modelData.name + " (" + deviceRow.modelData.type + ")"
                      color: Commons.Color.popups.text
                      font.family: Style.font.family
                      font.pixelSize: Style.font.body
                      width: Math.min(implicitWidth, nameButton.width - pencilIcon.implicitWidth - parent.spacing)
                      elide: Text.ElideRight
                      anchors.verticalCenter: parent.verticalCenter
                    }

                    Text {
                      id: pencilIcon
                      textFormat: Text.PlainText
                      text: "󰲶"
                      color: Commons.Color.popups.text
                      opacity: nameArea.containsMouse ? 0.9 : 0.35
                      font.family: Style.font.family
                      font.pixelSize: Style.font.bodySmall
                      anchors.verticalCenter: parent.verticalCenter
                    }
                  }

                  MouseArea {
                    id: nameArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.startRename(deviceRow.modelData.mac, deviceRow.modelData.name)
                  }
                }

                Button {
                  id: toggleBtn
                  height: Style.space(24)
                  horizontalPadding: Style.space(10)
                  verticalPadding: Style.space(2)
                  fontSize: Style.font.bodySmall
                  text: !deviceRow.modelData.reachable
                    ? strings.t("device.unreachable")
                    : (deviceRow.modelData.on ? strings.t("device.on") : strings.t("device.off"))
                  selected: deviceRow.modelData.reachable && deviceRow.modelData.on
                  foreground: !deviceRow.modelData.reachable ? Commons.Color.urgent : Commons.Color.popups.text
                  bordered: true
                  tooltipText: strings.t("device.toggleTooltip")
                  anchors.verticalCenter: parent.verticalCenter
                  onClicked: root.toggleDevice(deviceRow.modelData.mac)
                }
              }

              Row {
                id: editRow
                visible: deviceRow.isEditing
                width: parent.width
                spacing: Style.space(4)
                anchors.verticalCenter: parent.verticalCenter

                TextField {
                  id: renameField
                  width: parent.width - saveBtn.implicitWidth - cancelBtn.implicitWidth - parent.spacing * 2
                  verticalPadding: Style.space(3)
                  horizontalPadding: Style.space(6)
                  maximumLength: 48
                  placeholderText: strings.t("device.renamePlaceholder")
                  foreground: Commons.Color.popups.text
                  anchors.verticalCenter: parent.verticalCenter
                  onVisibleChanged: {
                    if (visible) {
                      text = root.editingDraft
                      Qt.callLater(function() {
                        if (renameField.visible) {
                          renameField.forceActiveFocus()
                          renameField.selectAll()
                        }
                      })
                    }
                  }
                  onAccepted: root.commitRename(deviceRow.modelData.mac, text)
                  Keys.onEscapePressed: function(event) {
                    root.cancelRename()
                    event.accepted = true
                  }
                }

                Button {
                  id: saveBtn
                  height: Style.space(26)
                  horizontalPadding: Style.space(7)
                  verticalPadding: Style.space(2)
                  text: "󰄬"
                  selected: true
                  bordered: true
                  tooltipText: strings.t("device.saveTooltip")
                  anchors.verticalCenter: parent.verticalCenter
                  onClicked: root.commitRename(deviceRow.modelData.mac, renameField.text)
                }

                Button {
                  id: cancelBtn
                  height: Style.space(26)
                  horizontalPadding: Style.space(7)
                  verticalPadding: Style.space(2)
                  text: "󰅖"
                  bordered: true
                  tooltipText: strings.t("device.cancelTooltip")
                  anchors.verticalCenter: parent.verticalCenter
                  onClicked: root.cancelRename()
                }
              }
            }
          }
        }

        Row {
          id: actionRow
          width: parent.width
          spacing: Style.space(6)

          Button {
            width: Math.floor((actionRow.width - actionRow.spacing * 2) / 3)
            height: Style.space(28)
            text: strings.t("action.allOn")
            bordered: true
            onClicked: root.enqueueCli(["on"])
          }

          Button {
            width: Math.floor((actionRow.width - actionRow.spacing * 2) / 3)
            height: Style.space(28)
            text: strings.t("action.allOff")
            bordered: true
            onClicked: root.enqueueCli(["off"])
          }

          Button {
            width: actionRow.width - Math.floor((actionRow.width - actionRow.spacing * 2) / 3) * 2 - actionRow.spacing * 2
            height: Style.space(28)
            text: root.autoMode ? strings.t("action.autoOn") : strings.t("action.autoOff")
            selected: root.autoMode
            bordered: true
            onClicked: root.enqueueCli(["auto", "toggle"])
          }
        }
      }
    }
  }
}
