.pragma library

// Geometry of the workspace hover preview. Pure (no QML types) so
// qmltestrunner pins the behaviour; WorkspacePreview hands in the monitor and
// each window's Hyprland IPC object and places items where this says.
//
// Hyprland's scrolling layout parks columns outside the monitor, so the canvas
// is the monitor's rect grown to cover every window. "fit" shrinks that box
// into the card; "scroll" shows N columns at a time and slides a column per
// wheel notch.

var defaultFitMax = 5;
var minThumb = 8;
var notch = 120;

function parseMode(raw) {
    var mode = raw === undefined || raw === null ? "" : ("" + raw).trim().toLowerCase();
    return mode === "fit" || mode === "scroll" ? mode : "auto";
}

function parseFitMax(raw) {
    var text = raw === undefined || raw === null ? "" : ("" + raw).trim();
    return /^[0-9]+$/.test(text) ? parseInt(text, 10) : defaultFitMax;
}

// "fit" or "scroll" for a workspace of `count` columns.
function resolveMode(modeRaw, fitMaxRaw, count) {
    var mode = parseMode(modeRaw);
    if (mode !== "auto")
        return mode;
    return count <= parseFitMax(fitMaxRaw) ? "fit" : "scroll";
}

// Hyprland reports a monitor's position in logical pixels but its size in
// physical ones; windows are logical throughout.
function monitorRect(monitor) {
    if (!monitor)
        return null;
    var s = monitor.scale > 0 ? monitor.scale : 1;
    return { x: monitor.x, y: monitor.y, width: monitor.width / s, height: monitor.height / s };
}

function windowRect(ipc) {
    if (!ipc || !ipc.at || !ipc.size)
        return null;
    return { x: ipc.at[0], y: ipc.at[1], width: ipc.size[0], height: ipc.size[1] };
}

// Hyprland also lists windows that are not on screen: the terminal a window
// swallowed, and the inactive tabs of a group. It flags those `hidden`, and
// their last capture is stale, so the preview leaves them out. Windows on an
// unfocused workspace report `visible: false` without being hidden, so that
// alone is not a reason to hide a window.
function previewable(toplevel) {
    var ipc = toplevel ? toplevel.lastIpcObject : null;
    return !ipc || ipc.hidden !== true;
}

function shownToplevels(toplevels) {
    var out = [];
    for (var i = 0; i < toplevels.length; i++) {
        if (previewable(toplevels[i]))
            out.push(toplevels[i]);
    }
    return out;
}

// Union of the non-null rects; null when there are none.
function boundingBox(rects) {
    var box = null;
    for (var i = 0; i < rects.length; i++) {
        var r = rects[i];
        if (!r)
            continue;
        if (!box) {
            box = { x: r.x, y: r.y, right: r.x + r.width, bottom: r.y + r.height };
            continue;
        }
        box.x = Math.min(box.x, r.x);
        box.y = Math.min(box.y, r.y);
        box.right = Math.max(box.right, r.x + r.width);
        box.bottom = Math.max(box.bottom, r.y + r.height);
    }
    if (!box)
        return null;
    return { x: box.x, y: box.y, width: box.right - box.x, height: box.bottom - box.y };
}

// Windows whose horizontal extents overlap share a column (the scrolling
// layout stacks them); edges that only touch do not. Columns come back by
// left edge as { left, right, windows: [indices into rects] }.
function columns(rects) {
    var order = [];
    for (var i = 0; i < rects.length; i++) {
        if (rects[i])
            order.push(i);
    }
    order.sort(function (a, b) {
        return rects[a].x - rects[b].x || a - b;
    });
    var cols = [];
    var current = null;
    for (var k = 0; k < order.length; k++) {
        var r = rects[order[k]];
        if (current && r.x < current.right) {
            current.right = Math.max(current.right, r.x + r.width);
            current.windows.push(order[k]);
            continue;
        }
        current = { left: r.x, right: r.x + r.width, windows: [order[k]] };
        cols.push(current);
    }
    return cols;
}

function hidden() {
    return { x: 0, y: 0, width: 0, height: 0 };
}

// Maps a logical rect onto the content: `origin` is the logical point at the
// content's (offsetX, 0).
function place(rect, origin, scale, offsetX) {
    if (!rect)
        return hidden();
    return {
        x: offsetX + (rect.x - origin.x) * scale,
        y: (rect.y - origin.y) * scale,
        width: Math.max(minThumb, rect.width * scale),
        height: Math.max(minThumb, rect.height * scale)
    };
}

function placeAll(rects, origin, scale, offsetX) {
    var out = [];
    for (var i = 0; i < rects.length; i++)
        out.push(place(rects[i], origin, scale, offsetX));
    return out;
}

function outlineOf(mon, origin, scale, offsetX) {
    return {
        x: offsetX + (mon.x - origin.x) * scale,
        y: (mon.y - origin.y) * scale,
        width: mon.width * scale,
        height: mon.height * scale
    };
}

// The whole box shrunk into the card; with nothing off the monitor this is
// the monitor at card width.
function fitLayout(mon, box, rects, canvasWidth, maxHeight) {
    var scale = Math.min(canvasWidth / box.width, maxHeight / box.height);
    var origin = { x: box.x, y: box.y };
    var offsetX = (canvasWidth - box.width * scale) / 2;
    return {
        mode: "fit",
        scale: scale,
        viewportWidth: canvasWidth,
        viewportHeight: Math.round(box.height * scale),
        overflows: box.width > mon.width || box.height > mon.height,
        outline: outlineOf(mon, origin, scale, offsetX),
        positions: [0],
        initialPosition: 0,
        windows: placeAll(rects, origin, scale, offsetX)
    };
}

// `count` columns at a time. One scale for every position (the widest run of
// `count` columns), so sliding never zooms. The height cap also caps it at
// the monitor's own scale, because the box is at least the monitor's height.
function slideLayout(mon, box, rects, cols, count, activated, canvasWidth, maxHeight) {
    var last = cols.length - count;
    var span = 0;
    for (var i = 0; i <= last; i++)
        span = Math.max(span, cols[i + count - 1].right - cols[i].left);
    var scale = Math.min(canvasWidth / span, maxHeight / box.height);
    var origin = { x: box.x, y: box.y };

    var positions = [];
    for (var p = 0; p <= last; p++)
        positions.push((cols[p].left - box.x) * scale);

    return {
        mode: "scroll",
        scale: scale,
        viewportWidth: canvasWidth,
        viewportHeight: Math.round(box.height * scale),
        overflows: true,
        outline: outlineOf(mon, origin, scale, 0),
        positions: positions,
        initialPosition: initialPosition(cols, count, columnOf(cols, activated), mon),
        windows: placeAll(rects, origin, scale, 0)
    };
}

function columnOf(cols, windowIndex) {
    for (var c = 0; c < cols.length; c++) {
        if (cols[c].windows.indexOf(windowIndex) !== -1)
            return c;
    }
    return -1;
}

function clamp(value, low, high) {
    return Math.max(low, Math.min(value, high));
}

// The position that puts column `centre` (possibly fractional) in the middle
// of the window.
function centredOn(centre, count) {
    return Math.round(centre - (count - 1) / 2);
}

// Start where the monitor is: the on-screen columns centred in the window.
// When they do not all fit, keep the focused one in view if it is on screen,
// else lead with the first. With nothing on screen, centre the focused column.
function initialPosition(cols, count, focused, mon) {
    var last = cols.length - count;
    var first = -1;
    var lastOn = -1;
    for (var c = 0; c < cols.length; c++) {
        if (cols[c].left < mon.x + mon.width && cols[c].right > mon.x) {
            if (first === -1)
                first = c;
            lastOn = c;
        }
    }
    if (first === -1)
        return focused >= 0 ? clamp(centredOn(focused, count), 0, last) : 0;
    if (lastOn - first + 1 <= count)
        return clamp(centredOn((first + lastOn) / 2, count), 0, last);
    if (focused >= first && focused <= lastOn)
        return clamp(clamp(centredOn(focused, count), first, lastOn - count + 1), 0, last);
    return clamp(first, 0, last);
}

// Everything the preview needs, in card pixels. The viewport is the visible
// canvas; `positions` are the content offsets it can sit at (one for fit).
// `outline` is the monitor in content coordinates; `overflows` says whether
// it differs from the whole canvas, i.e. whether drawing it means anything.
// Windows without geometry come back zero-sized, which the caller hides.
//
// options: { mode, fitMax } as raw env strings, `activated` (index of the
// focused window, -1 for none), `canvasWidth`.
function layout(monitor, ipcs, options) {
    var canvasWidth = options.canvasWidth;
    var mon = monitorRect(monitor);
    var rects = [];
    for (var i = 0; i < ipcs.length; i++)
        rects.push(windowRect(ipcs[i]));

    if (!mon || mon.width <= 0) {
        var none = [];
        for (var j = 0; j < rects.length; j++)
            none.push(hidden());
        return {
            mode: "fit", scale: 1, viewportWidth: canvasWidth, viewportHeight: 270,
            overflows: false, outline: { x: 0, y: 0, width: canvasWidth, height: 270 },
            positions: [0], initialPosition: 0, windows: none
        };
    }

    var maxHeight = mon.height * canvasWidth / mon.width;
    var box = boundingBox(rects.concat([mon]));
    var cols = columns(rects);
    var mode = resolveMode(options.mode, options.fitMax, cols.length);
    // Sliding only helps sideways; anything else keeps the fitted view, which
    // is the plain monitor view when nothing overflows.
    if (mode === "scroll" && box.width > mon.width) {
        var count = Math.min(Math.max(1, parseFitMax(options.fitMax)), cols.length);
        return slideLayout(mon, box, rects, cols, count, options.activated, canvasWidth, maxHeight);
    }
    return fitLayout(mon, box, rects, canvasWidth, maxHeight);
}

// The position on show: the layout's start until the wheel has chosen one
// (`manual` >= 0), so a start that arrives late is never missed.
function shownPosition(manual, initial, maxPosition) {
    return clamp(manual >= 0 ? manual : initial, 0, maxPosition);
}

// One position per notch (120 angle units), accumulating the partial deltas
// touchpads send. A horizontal delta wins when there is one; down/right moves
// towards later columns. The leftover is dropped at either end so a long
// fling does not bank movement.
function wheel(position, remainder, deltaX, deltaY, maxPosition) {
    var total = remainder + (deltaX !== 0 ? deltaX : deltaY);
    var steps = Math.trunc(total / notch);
    var wanted = position - steps;
    var next = Math.max(0, Math.min(wanted, maxPosition));
    return { position: next, remainder: next === wanted ? total - steps * notch : 0 };
}
