import QtQuick
import QtTest
import "../qml/PreviewLayout.js" as PreviewLayout

// Geometry of the workspace hover preview: windows at their Hyprland rects on
// a canvas that is the monitor, or the monitor plus whatever the scrolling
// layout has pushed off it, either fitted whole or slid through a few
// columns at a time.
TestCase {
    name: "PreviewLayout"

    // 1920x1080 logical; the 480px card makes the scale exactly 1/4.
    readonly property var fhd: ({ x: 0, y: 0, width: 1920, height: 1080, scale: 1 })
    // Right of a 2560 monitor, physical 2880x1620 at 1.5: logically the same
    // 1920x1080 as fhd, so every expectation carries over shifted by its origin.
    readonly property var scaled: ({ x: 2560, y: 200, width: 2880, height: 1620, scale: 1.5 })

    function win(x, y, w, h) {
        return { at: [x, y], size: [w, h] };
    }

    // `count` full-height columns of `w`, the first at `x0`.
    function strip(x0, w, count) {
        var out = [];
        for (var i = 0; i < count; i++)
            out.push(win(x0 + i * w, 0, w, 1080));
        return out;
    }

    function opts(mode, fitMax, activated) {
        return { mode: mode, fitMax: fitMax, activated: activated === undefined ? -1 : activated, canvasWidth: 480 };
    }

    function rectsOf(wins) {
        return wins.map(w => PreviewLayout.windowRect(w));
    }

    function compareRect(actual, x, y, w, h, what) {
        fuzzyCompare(actual.x, x, 1e-9, what + ".x");
        fuzzyCompare(actual.y, y, 1e-9, what + ".y");
        fuzzyCompare(actual.width, w, 1e-9, what + ".width");
        fuzzyCompare(actual.height, h, 1e-9, what + ".height");
    }

    function test_parse_mode() {
        compare(PreviewLayout.parseMode("fit"), "fit");
        compare(PreviewLayout.parseMode(" SCROLL "), "scroll");
        compare(PreviewLayout.parseMode("auto"), "auto");
        compare(PreviewLayout.parseMode("bogus"), "auto");
        compare(PreviewLayout.parseMode(""), "auto");
        compare(PreviewLayout.parseMode(undefined), "auto");
    }

    function test_parse_fit_max() {
        compare(PreviewLayout.parseFitMax("3"), 3);
        compare(PreviewLayout.parseFitMax(" 7 "), 7);
        compare(PreviewLayout.parseFitMax("0"), 0);
        compare(PreviewLayout.parseFitMax(""), 5);
        compare(PreviewLayout.parseFitMax(undefined), 5);
        compare(PreviewLayout.parseFitMax("abc"), 5);
        compare(PreviewLayout.parseFitMax("-1"), 5);
        compare(PreviewLayout.parseFitMax("2.5"), 5);
        compare(PreviewLayout.parseFitMax("3x"), 5);
    }

    function test_resolve_mode() {
        compare(PreviewLayout.resolveMode("", "", 5), "fit");
        compare(PreviewLayout.resolveMode("", "", 6), "scroll");
        compare(PreviewLayout.resolveMode("auto", "", 0), "fit");
        compare(PreviewLayout.resolveMode("auto", "2", 2), "fit");
        compare(PreviewLayout.resolveMode("auto", "2", 3), "scroll");
        compare(PreviewLayout.resolveMode("bogus", "nope", 6), "scroll");
        compare(PreviewLayout.resolveMode("fit", "", 100), "fit");
        compare(PreviewLayout.resolveMode("scroll", "", 0), "scroll");
    }

    function test_preview_skips_hidden_windows() {
        var toplevels = [
            { address: "swallowed", lastIpcObject: { hidden: true } },
            { address: "active", lastIpcObject: { hidden: false } },
            { address: "other-workspace", lastIpcObject: { hidden: false, visible: false } },
            { address: "not-refreshed", lastIpcObject: {} },
            { address: "missing-ipc" },
        ];
        var shown = PreviewLayout.shownToplevels(toplevels);
        compare(shown.map(t => t.address).join(","), "active,other-workspace,not-refreshed,missing-ipc");
        compare(PreviewLayout.shownToplevels([]).length, 0);
    }

    function test_rects() {
        compareRect(PreviewLayout.monitorRect(scaled), 2560, 200, 1920, 1080, "monitor");
        compare(PreviewLayout.monitorRect(null), null);
        compareRect(PreviewLayout.windowRect(win(-5, 6, 7, 8)), -5, 6, 7, 8, "window");
        compare(PreviewLayout.windowRect({}), null);
        compare(PreviewLayout.windowRect(null), null);
        compare(PreviewLayout.windowRect({ at: [0, 0] }), null);
        compare(PreviewLayout.windowRect({ size: [1, 1] }), null);
        compareRect(PreviewLayout.boundingBox([{ x: 0, y: 0, width: 10, height: 10 }, null, { x: -5, y: 2, width: 3, height: 20 }]), -5, 0, 15, 22, "box");
        compare(PreviewLayout.boundingBox([null]), null);
    }

    function test_columns_group_stacked_windows() {
        // Edges that only touch are separate columns.
        var cols = PreviewLayout.columns(rectsOf([win(960, 0, 960, 1080), win(0, 0, 960, 540), win(0, 540, 960, 540)]));
        compare(cols.length, 2);
        compare(cols[0].left, 0);
        compare(cols[0].right, 960);
        compare(cols[0].windows, [1, 2]);
        compare(cols[1].left, 960);
        compare(cols[1].right, 1920);
        compare(cols[1].windows, [0]);
    }

    function test_columns_merge_partial_overlaps_transitively() {
        var cols = PreviewLayout.columns(rectsOf([win(140, 0, 30, 10), win(0, 0, 100, 10), win(50, 20, 100, 10)]));
        compare(cols.length, 1);
        compare(cols[0].left, 0);
        compare(cols[0].right, 170);
        compare(cols[0].windows, [1, 2, 0]);

        // A short window inside a wide one keeps the column's right edge.
        var nested = PreviewLayout.columns(rectsOf([win(0, 0, 300, 10), win(100, 20, 50, 10), win(200, 40, 50, 10)]));
        compare(nested.length, 1);
        compare(nested[0].right, 300);
    }

    function test_columns_keep_gaps_and_skip_unknown() {
        var cols = PreviewLayout.columns([{ x: 200, y: 0, width: 100, height: 10 }, null, { x: 0, y: 0, width: 100, height: 10 }]);
        compare(cols.length, 2);
        compare(cols[0].left, 0);
        compare(cols[0].right, 100);
        compare(cols[0].windows, [2]);
        compare(cols[1].left, 200);
        compare(cols[1].right, 300);
        compare(cols[1].windows, [0]);
        compare(PreviewLayout.columns([]).length, 0);
    }

    // What the preview did before overflow handling: monitor-relative
    // placement at width/logicalWidth, minimum 8px, monitor-aspect height.
    function test_no_overflow_matches_monitor_canvas() {
        var modes = ["fit", "scroll"];
        for (var i = 0; i < modes.length; i++) {
            var m = modes[i];
            var l = PreviewLayout.layout(fhd, [win(10, 40, 940, 1030), win(960, 40, 2, 2)], opts(m, ""));
            compare(l.mode, "fit", m);
            compare(l.scale, 0.25, m);
            compare(l.viewportWidth, 480, m);
            compare(l.viewportHeight, 270, m);
            compare(l.overflows, false, m);
            compare(l.positions, [0], m);
            compare(l.initialPosition, 0, m);
            compareRect(l.windows[0], 2.5, 10, 235, 257.5, m + " window");
            compareRect(l.windows[1], 240, 10, 8, 8, m + " tiny window");
        }
    }

    // More columns than N, all on the monitor: still the plain monitor view.
    function test_many_columns_on_screen_stay_unchanged() {
        var l = PreviewLayout.layout(fhd, strip(0, 320, 6), opts("auto", ""));
        compare(l.mode, "fit");
        compare(l.scale, 0.25);
        compare(l.viewportHeight, 270);
        compare(l.overflows, false);
        compare(l.positions, [0]);
        compareRect(l.windows[5], 400, 0, 80, 270, "last");
    }

    function test_empty_workspace() {
        var l = PreviewLayout.layout(fhd, [], opts("auto", ""));
        compare(l.scale, 0.25);
        compare(l.viewportHeight, 270);
        compare(l.overflows, false);
        compare(l.positions, [0]);
        compare(l.windows.length, 0);
    }

    function test_no_monitor() {
        var l = PreviewLayout.layout(null, [win(0, 0, 100, 100)], opts("auto", ""));
        compare(l.scale, 1);
        compare(l.viewportWidth, 480);
        compare(l.viewportHeight, 270);
        compare(l.overflows, false);
        compare(l.positions, [0]);
        compareRect(l.windows[0], 0, 0, 0, 0, "unplaced window");
    }

    function test_window_without_geometry_is_hidden() {
        var l = PreviewLayout.layout(fhd, [{}, win(0, 0, 1920, 1080)], opts("fit", ""));
        compareRect(l.windows[0], 0, 0, 0, 0, "unknown");
        compareRect(l.windows[1], 0, 0, 480, 270, "known");
        compare(l.overflows, false);
    }

    function test_fit_off_right() {
        var l = PreviewLayout.layout(fhd, [win(0, 0, 1920, 1080), win(1920, 0, 960, 1080)], opts("fit", ""));
        fuzzyCompare(l.scale, 1 / 6, 1e-12);
        compare(l.viewportWidth, 480);
        compare(l.viewportHeight, 180);
        compare(l.overflows, true);
        compare(l.positions, [0]);
        compareRect(l.windows[0], 0, 0, 320, 180, "on-screen");
        compareRect(l.windows[1], 320, 0, 160, 180, "off right");
        compareRect(l.outline, 0, 0, 320, 180, "outline");
    }

    function test_fit_off_left() {
        var l = PreviewLayout.layout(fhd, [win(-960, 0, 960, 1080), win(0, 0, 1920, 1080)], opts("fit", ""));
        compare(l.viewportHeight, 180);
        compare(l.initialPosition, 0);
        compareRect(l.windows[0], 0, 0, 160, 180, "off left");
        compareRect(l.windows[1], 160, 0, 320, 180, "on-screen");
        compareRect(l.outline, 160, 0, 320, 180, "outline");
    }

    // Overflow below makes the height the tighter fit: the box is centred
    // across the card's width and keeps the monitor-aspect height.
    function test_fit_vertical_overflow_limits_by_height() {
        var l = PreviewLayout.layout(fhd, [win(0, 0, 1920, 1080), win(0, 1080, 1920, 1080)], opts("fit", ""));
        compare(l.scale, 0.125);
        compare(l.viewportWidth, 480);
        compare(l.viewportHeight, 270);
        compareRect(l.windows[0], 120, 0, 240, 135, "top");
        compareRect(l.windows[1], 120, 135, 240, 135, "below");
        compareRect(l.outline, 120, 0, 240, 135, "outline");
        compare(l.overflows, true);
    }

    // Auto counts columns, not windows: stacking a second window into a
    // column does not tip five columns into sliding.
    function test_auto_threshold_counts_columns() {
        var five = strip(-1920, 960, 5);
        compare(PreviewLayout.layout(fhd, five, opts("auto", "")).mode, "fit");
        compare(PreviewLayout.layout(fhd, five.concat([win(-1920, 540, 960, 540)]), opts("auto", "")).mode, "fit");
        compare(PreviewLayout.layout(fhd, strip(-1920, 960, 6), opts("auto", "")).mode, "scroll");
        compare(PreviewLayout.layout(fhd, strip(-1920, 960, 3), opts("auto", "2")).mode, "scroll");
        compare(PreviewLayout.layout(fhd, strip(-1920, 960, 6), opts("fit", "")).mode, "fit");
    }

    // Seven 960-wide columns from -1920, five at a time: span 4800, so
    // scale 1/10 and each position is one 96px column further on.
    function test_slide_equal_columns() {
        var l = PreviewLayout.layout(fhd, strip(-1920, 960, 7), opts("auto", ""));
        compare(l.mode, "scroll");
        fuzzyCompare(l.scale, 0.1, 1e-12);
        compare(l.viewportWidth, 480);
        compare(l.viewportHeight, 108);
        compare(l.overflows, true);
        compare(l.positions.length, 3);
        fuzzyCompare(l.positions[0], 0, 1e-9);
        fuzzyCompare(l.positions[1], 96, 1e-9);
        fuzzyCompare(l.positions[2], 192, 1e-9);
        compareRect(l.windows[0], 0, 0, 96, 108, "first");
        compareRect(l.windows[6], 576, 0, 96, 108, "last");
        compareRect(l.outline, 192, 0, 192, 108, "outline");
        // On screen are columns 2 and 3: centred, that is position 1.
        compare(l.initialPosition, 1);
    }

    // Uneven columns: the widest run of N sets one scale for every position.
    function test_slide_scale_is_constant_across_positions() {
        var wins = [win(-1000, 0, 500, 1080), win(-500, 0, 500, 1080), win(0, 0, 1920, 1080), win(1920, 0, 300, 1080), win(2220, 0, 300, 1080)];
        var l = PreviewLayout.layout(fhd, wins, opts("auto", "2"));
        compare(l.mode, "scroll");
        var s = 480 / 2420;
        fuzzyCompare(l.scale, s, 1e-12);
        compare(l.positions.length, 4);
        var lefts = [-1000, -500, 0, 1920];
        for (var i = 0; i < lefts.length; i++)
            fuzzyCompare(l.positions[i], (lefts[i] + 1000) * s, 1e-9, "position " + i);
        compareRect(l.windows[3], 2920 * s, 0, 300 * s, 1080 * s, "narrow");
        compareRect(l.outline, 1000 * s, 0, 1920 * s, 1080 * s, "outline");
        compare(l.initialPosition, 2);
    }

    // Narrow columns would zoom in past the monitor's own scale: capped.
    function test_slide_scale_capped_by_monitor() {
        var l = PreviewLayout.layout(fhd, strip(-400, 200, 7), opts("auto", ""));
        compare(l.mode, "scroll");
        compare(l.scale, 0.25);
        compare(l.viewportHeight, 270);
        compare(l.positions, [0, 50, 100]);
        compareRect(l.windows[2], 100, 0, 50, 270, "on-screen column");
        compareRect(l.outline, 100, 0, 480, 270, "outline");
    }

    // A column stacked below the monitor caps the scale at the max height.
    function test_slide_scale_capped_by_height() {
        var wins = strip(-400, 200, 7).concat([win(0, 1080, 200, 1080)]);
        var l = PreviewLayout.layout(fhd, wins, opts("auto", ""));
        compare(l.mode, "scroll");
        compare(l.scale, 0.125);
        compare(l.viewportHeight, 270);
        compare(l.positions, [0, 25, 50]);
        compareRect(l.windows[7], 50, 135, 25, 135, "stacked below");

        var above = PreviewLayout.layout(fhd, strip(-400, 200, 7).concat([win(0, -1080, 200, 1080)]), opts("auto", ""));
        compare(above.scale, 0.125);
        compareRect(above.windows[2], 50, 135, 25, 135, "on-screen under a stacked one");
        compareRect(above.windows[7], 50, 0, 25, 135, "stacked above");
        compareRect(above.outline, 50, 135, 240, 135, "outline");
    }

    // Forced scroll with fewer columns than N: one position showing them all.
    function test_slide_fewer_columns_than_n() {
        var l = PreviewLayout.layout(fhd, strip(-1920, 960, 3), opts("scroll", ""));
        compare(l.mode, "scroll");
        fuzzyCompare(l.scale, 1 / 6, 1e-12);
        compare(l.positions, [0]);
        compare(l.initialPosition, 0);
        compareRect(l.windows[2], 320, 0, 160, 180, "on-screen");
    }

    function initial(wins, fitMax, activated) {
        return PreviewLayout.layout(fhd, wins, opts("auto", fitMax, activated)).initialPosition;
    }

    // The on-screen columns are centred in the N-column window; focus does
    // not pull them out of view.
    function test_initial_position_centres_on_screen_columns() {
        // Six columns, the last two on screen: positions 0..1, so 1.
        var six = strip(-3840, 960, 6);
        compare(initial(six, ""), 1);
        compare(initial(six, "", 4), 1);
        // Nine columns, the 4th and 5th on screen: centre 3.5, so 2.
        compare(initial(strip(-2880, 960, 9), ""), 2);
        compare(initial(strip(-2880, 960, 9), "", 0), 2);
        // A sliver on screen counts: 4th to 6th on screen, centre 4, so 2.
        compare(initial(strip(-2881, 960, 9), ""), 2);
    }

    function test_initial_position_clamps_at_both_ends() {
        compare(initial(strip(0, 960, 7), ""), 0);
        compare(initial(strip(-960, 960, 7), ""), 0);
        compare(initial(strip(-4800, 960, 7), ""), 2);
        compare(initial(strip(-5760, 960, 7), ""), 2);
    }

    // Ten 200px columns on screen, five at a time: the focused one stays in
    // view without leaving the on-screen run; otherwise the run's start.
    function test_initial_position_on_screen_run_wider_than_n() {
        var narrow = strip(-400, 200, 14);
        compare(initial(narrow, ""), 2);
        compare(initial(narrow, "", 6), 4);
        compare(initial(narrow, "", 9), 7);
        compare(initial(narrow, "", 11), 7);
        compare(initial(narrow, "", 3), 2);
        // Focus off screen does not count.
        compare(initial(narrow, "", 0), 2);
        compare(initial(narrow, "", 13), 2);
        compare(initial(narrow, "", 42), 2);
    }

    // Columns either side of an empty monitor: centre the focused column,
    // else start at the beginning.
    function test_initial_position_with_nothing_on_screen() {
        var apart = strip(-2880, 960, 3).concat(strip(1920, 960, 4));
        compare(initial(apart, ""), 0);
        compare(initial(apart, "", 3), 1);
        compare(initial(apart, "", 6), 2);
        compare(initial(apart, "", 0), 0);
        // The focused window may be one of several in its column.
        compare(initial(apart.concat([win(1920, 540, 960, 540)]), "", 7), 1);
        compare(initial(apart.concat([win(-2880, 540, 960, 540)]), "", 7), 0);
    }

    function test_offset_scaled_monitor() {
        var same = PreviewLayout.layout(scaled, [win(2570, 240, 940, 1030)], opts("fit", ""));
        compare(same.scale, 0.25);
        compare(same.viewportHeight, 270);
        compare(same.overflows, false);
        compareRect(same.windows[0], 2.5, 10, 235, 257.5, "on-screen");

        var windows = [win(1600, 200, 960, 1080), win(2560, 200, 1920, 1080), win(4480, 200, 960, 1080)];
        var fit = PreviewLayout.layout(scaled, windows, opts("fit", ""));
        fuzzyCompare(fit.scale, 1 / 8, 1e-12);
        compare(fit.viewportHeight, 135);
        compareRect(fit.windows[0], 0, 0, 120, 135, "fit left");
        compareRect(fit.windows[2], 360, 0, 120, 135, "fit right");
        compareRect(fit.outline, 120, 0, 240, 135, "fit outline");

        // Two at a time: spans 2880 either way, so 1/6.
        var slide = PreviewLayout.layout(scaled, windows, opts("auto", "2"));
        compare(slide.mode, "scroll");
        fuzzyCompare(slide.scale, 1 / 6, 1e-12);
        compare(slide.viewportHeight, 180);
        compare(slide.positions.length, 2);
        fuzzyCompare(slide.positions[1], 160, 1e-9);
        compareRect(slide.windows[2], 480, 0, 160, 180, "slide right");
        compareRect(slide.outline, 160, 0, 320, 180, "slide outline");
        compare(slide.initialPosition, 1);
    }

    // The shown position follows the layout's start until the wheel picks
    // one (manual >= 0); either is clamped to the positions that exist.
    function test_shown_position() {
        compare(PreviewLayout.shownPosition(-1, 2, 4), 2);
        compare(PreviewLayout.shownPosition(-1, 6, 4), 4);
        compare(PreviewLayout.shownPosition(-1, -3, 4), 0);
        compare(PreviewLayout.shownPosition(3, 2, 4), 3);
        compare(PreviewLayout.shownPosition(0, 2, 4), 0);
        compare(PreviewLayout.shownPosition(9, 2, 4), 4);
        compare(PreviewLayout.shownPosition(3, 0, 0), 0);
    }

    function test_wheel_steps_one_column_per_notch() {
        var r = PreviewLayout.wheel(0, 0, 0, -120, 2);
        compare(r.position, 1);
        compare(r.remainder, 0);
        r = PreviewLayout.wheel(1, 0, 0, 120, 2);
        compare(r.position, 0);
        compare(r.remainder, 0);
        compare(PreviewLayout.wheel(0, 0, 0, -240, 2).position, 2);
    }

    function test_wheel_accumulates_partial_deltas() {
        var r = PreviewLayout.wheel(0, 0, 0, -60, 2);
        compare(r.position, 0);
        compare(r.remainder, -60);
        r = PreviewLayout.wheel(r.position, r.remainder, 0, -90, 2);
        compare(r.position, 1);
        compare(r.remainder, -30);
        r = PreviewLayout.wheel(r.position, r.remainder, 0, 40, 2);
        compare(r.position, 1);
        compare(r.remainder, 10);
    }

    function test_wheel_prefers_horizontal_delta() {
        compare(PreviewLayout.wheel(1, 0, 120, -120, 2).position, 0);
        compare(PreviewLayout.wheel(1, 0, -120, 120, 2).position, 2);
    }

    function test_wheel_clamps_and_drops_the_excess() {
        var r = PreviewLayout.wheel(2, 0, 0, -120, 2);
        compare(r.position, 2);
        compare(r.remainder, 0);
        r = PreviewLayout.wheel(0, 0, 0, 360, 2);
        compare(r.position, 0);
        compare(r.remainder, 0);
        r = PreviewLayout.wheel(0, 0, 0, -600, 2);
        compare(r.position, 2);
        compare(r.remainder, 0);
        compare(PreviewLayout.wheel(0, 0, 0, -120, 0).position, 0);
        // A partial notch beyond the end is dropped, not banked.
        compare(PreviewLayout.wheel(2, 0, 0, -150, 2).remainder, 0);
    }
}
