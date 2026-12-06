// Hover preview of a workspace: a floating card under the workspace indicator
// showing every window on that workspace as a live capture at its Hyprland
// geometry, so windows that overlap on screen are both visible. Hyprland-hidden
// windows (a swallowed parent, an inactive group tab) are left out: they are
// not on screen and their capture is stale. Clicking a window focuses it,
// switching workspace if needed.
//
// Windows the scrolling layout has moved off the monitor are kept reachable:
// "fit" shrinks the monitor plus those windows into the card, "scroll" shows
// N columns at a time and the wheel slides a column per notch.
// QSHELL_PREVIEW_MODE picks auto|fit|scroll; N is QSHELL_PREVIEW_FIT_MAX (5),
// and auto fits up to N columns.
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import Quickshell.Widgets
import QtQuick
import "PreviewLayout.js" as PreviewLayout

PanelWindow {
    id: preview

    required property Theme theme

    // The workspace to preview (null hides the card) and the x of the bar item
    // it should drop under (the item's centre, in screen coordinates).
    property var workspace: null
    property real anchorX: 0

    // The owner closes us (it holds the open/closed state); assigning
    // `workspace` here would break the binding that feeds it.
    signal windowActivated()

    readonly property int padding: 8
    readonly property int canvasWidth: 480
    readonly property var monitor: workspace ? workspace.monitor : null
    readonly property var toplevels: PreviewLayout.shownToplevels(workspace ? workspace.toplevels.values : [])
    readonly property var layout: {
        const m = monitor ? {
            x: monitor.x,
            y: monitor.y,
            width: monitor.width,
            height: monitor.height,
            scale: monitor.scale
        } : null;
        const ipcs = toplevels.map(t => t.lastIpcObject);
        return PreviewLayout.layout(m, ipcs, {
            mode: Quickshell.env("QSHELL_PREVIEW_MODE"),
            fitMax: Quickshell.env("QSHELL_PREVIEW_FIT_MAX"),
            activated: toplevels.findIndex(t => t.activated),
            canvasWidth: canvasWidth
        });
    }
    readonly property int maxPosition: layout.positions.length - 1
    // The run of columns the wheel chose (-1: none yet, so the view follows
    // the layout's start by binding, however late the geometry arrives), and
    // the part of a notch not yet turned into a step (touchpads send small
    // deltas).
    property int manualPosition: -1
    property real wheelRemainder: 0
    readonly property int position: PreviewLayout.shownPosition(manualPosition, layout.initialPosition, maxPosition)
    // Hover is tracked from the card background and every thumbnail, since one
    // overlay would swallow the thumbnails' own hover.
    property int hoveredThumbs: 0
    readonly property bool hovered: bgArea.containsMouse || hoveredThumbs > 0

    function thumbHover(active): void {
        hoveredThumbs += active ? 1 : -1;
    }

    function slide(wheel): void {
        const next = PreviewLayout.wheel(position, wheelRemainder, wheel.angleDelta.x, wheel.angleDelta.y, maxPosition);
        manualPosition = next.position;
        wheelRemainder = next.remainder;
        wheel.accepted = true;
    }

    function resetPosition(): void {
        manualPosition = -1;
        wheelRemainder = 0;
    }

    visible: workspace !== null
    implicitWidth: canvasWidth + padding * 2
    implicitHeight: layout.viewportHeight + padding * 2
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "quickshell-preview"

    anchors {
        top: true
        left: true
    }
    margins.top: 38
    margins.left: {
        const maxLeft = (screen ? screen.width : 1280) - implicitWidth - 8;
        return Math.max(8, Math.min(Math.round(anchorX - implicitWidth / 2), maxLeft));
    }

    // Window geometry is only (re)fetched on request, so do it when we open.
    onWorkspaceChanged: {
        hoveredThumbs = 0;
        resetPosition();
        if (workspace)
            Hyprland.refreshToplevels();
    }

    onVisibleChanged: {
        if (!visible)
            resetPosition();
    }

    Rectangle {
        anchors.fill: parent
        radius: preview.theme.radius
        color: preview.theme.surface
        border.width: 1
        border.color: preview.theme.border

        // Wheel input is taken here and forwarded from every thumbnail (which
        // sits on top), so no item in between can swallow it.
        MouseArea {
            id: bgArea

            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.NoButton
            onWheel: wheel => preview.slide(wheel)
        }

        Text {
            anchors.centerIn: parent
            visible: preview.toplevels.length === 0
            text: "Empty workspace"
            color: preview.theme.overlay
            font.family: preview.theme.fontFamily
            font.pixelSize: preview.theme.fontSizeSmall
        }

        Item {
            id: canvas

            anchors.centerIn: parent
            width: preview.layout.viewportWidth
            height: preview.layout.viewportHeight
            clip: true

            Item {
                id: content

                width: canvas.width
                height: canvas.height
                x: -preview.layout.positions[preview.position]

                // Only while the pointer is on the card, so opening the
                // preview lands on its start position without a slide.
                Behavior on x {
                    enabled: preview.hovered

                    NumberAnimation {
                        duration: 120
                        easing.type: Easing.OutCubic
                    }
                }

                Repeater {
                    model: preview.toplevels

                    Item {
                        id: thumb

                        required property var modelData
                        required property int index

                        readonly property var rect: preview.layout.windows[thumb.index] || ({ x: 0, y: 0, width: 0, height: 0 })

                        visible: width > 0 && height > 0
                        x: rect.x
                        y: rect.y
                        width: rect.width
                        height: rect.height

                        // ClippingRectangle rounds the capture and keeps the border
                        // inside the thumbnail (so it is not clipped at the bottom).
                        ClippingRectangle {
                            anchors.fill: parent
                            radius: 3
                            color: "transparent"
                            contentUnderBorder: true
                            border.width: itemMouse.containsMouse ? 3 : modelData.activated ? 2 : 1
                            border.color: itemMouse.containsMouse || modelData.activated ? preview.theme.accent : preview.theme.border

                            ScreencopyView {
                                anchors.fill: parent
                                captureSource: preview.visible ? modelData.wayland : null
                                live: true
                            }

                            Rectangle {
                                anchors.fill: parent
                                color: preview.theme.accent
                                opacity: itemMouse.containsMouse ? 0.15 : 0
                            }

                            Rectangle {
                                anchors {
                                    left: parent.left
                                    right: parent.right
                                    bottom: parent.bottom
                                }
                                height: 18
                                visible: itemMouse.containsMouse
                                color: preview.theme.base
                                opacity: 0.8

                                Text {
                                    anchors {
                                        fill: parent
                                        leftMargin: 4
                                        rightMargin: 4
                                    }
                                    verticalAlignment: Text.AlignVCenter
                                    elide: Text.ElideRight
                                    text: modelData.title
                                    color: preview.theme.text
                                    font.family: preview.theme.fontFamily
                                    font.pixelSize: preview.theme.fontSizeTiny
                                }
                            }
                        }

                        MouseArea {
                            id: itemMouse

                            anchors.fill: parent
                            hoverEnabled: true
                            onContainsMouseChanged: preview.thumbHover(containsMouse)
                            onWheel: wheel => preview.slide(wheel)
                            onClicked: {
                                if (modelData.wayland)
                                    modelData.wayland.activate();
                                preview.windowActivated();
                            }
                        }
                    }
                }

                // The monitor's current view, once the canvas reaches beyond it.
                Rectangle {
                    visible: preview.layout.overflows
                    x: preview.layout.outline.x
                    y: preview.layout.outline.y
                    width: preview.layout.outline.width
                    height: preview.layout.outline.height
                    radius: 3
                    color: "transparent"
                    border.width: 2
                    border.color: preview.theme.subtext
                }
            }

            // More columns off either edge.
            Rectangle {
                visible: preview.position > 0
                anchors.verticalCenter: parent.verticalCenter
                x: 2
                width: 16
                height: 28
                radius: 4
                color: preview.theme.surface

                Glyph {
                    anchors.centerIn: parent
                    theme: preview.theme
                    name: "chevron-left"
                    size: 14
                    color: preview.theme.subtext
                }
            }

            Rectangle {
                visible: preview.position < preview.maxPosition
                anchors.verticalCenter: parent.verticalCenter
                x: canvas.width - width - 2
                width: 16
                height: 28
                radius: 4
                color: preview.theme.surface

                Glyph {
                    anchors.centerIn: parent
                    theme: preview.theme
                    name: "chevron-right"
                    size: 14
                    color: preview.theme.subtext
                }
            }
        }
    }
}
