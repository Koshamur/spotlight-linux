// ─────────────────────────────────────────────────────────────────────────────
// Spotlight — a standalone macOS-style Spotlight for Hyprland + Quickshell.
//
// This file contains ONLY Spotlight: its search, applications, files, actions,
// calculator / unit converter, clipboard history and emoji picker, plus the
// settings those features need. Nothing from the rest of MacShell (menu bar,
// Dock, Control Center, notifications, wallpaper picker, lock screen, …).
//
// Run from this folder:   qs -p ~/.config/quickshell/Spotlight
// Short command:          spotlight toggle        (./spotlight, linked into ~/.local/bin)
// IPC:                    qs ipc -p ~/.config/quickshell/Spotlight call spotlight toggle
//
// Settings live next to this file: settings.json (Spotlight keys only).
// ─────────────────────────────────────────────────────────────────────────────

import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import "EmojiData.js" as EmojiData
import "I18n.js" as I18n

Scope {
    id: root

    // ═════════════ BUNDLED FONT ═════════════
    FontLoader { id: fontRegular;  source: "assets/fonts/OpenRunde-Regular.otf" }
    FontLoader { id: fontSemibold; source: "assets/fonts/OpenRunde-Semibold.otf" }

    // ═════════════ SETTINGS (Spotlight only) ═════════════
    // Everything persisted to settings.json is listed in settingKeys below.
    property bool spotlightEnabled: true        // the whole Spotlight (hotkey, IPC, UI)
    property bool reduceMotion: false           // no pop / stagger / slide animations
    property string appearanceMode: "dark"      // light | dark | auto (auto = light by day, dark by night)
    property bool darkMode: true                // resolved look, follows appearanceMode
    property color accent: "#0A84FF"            // selection colour
    property real glassOpacity: 0.42            // Liquid Glass tint
    property real glassRim: 0.45                // Liquid Glass rim light
    property real glassGrain: 0.015             // Liquid Glass grain
    property real glassLiquid: 1.0              // Liquid Glass refraction strength
    property string language: "auto"            // auto | en | ru | es
    property bool use24h: true                  // clock format in clipboard timestamps
    property string terminal: "kitty"           // terminal for TUI apps (htop, btop, …)
    property string launcher: ""                // "" = this Spotlight; otherwise an external launcher command
    property var appUsage: ({})                 // launch counts (Suggestions / ranking)
    property bool clipHistory: true             // clipboard history (needs wl-clipboard + cliphist)
    property bool clipAutoPaste: true           // paste the picked entry into the focused app
    property var emojiRecent: []                // recently used emoji, newest first
    property int spotOffsetX: -120              // horizontal panel offset (see below)
    property int spotOffsetY: -40               // vertical panel offset (see below)

    // The complete settings surface. Nothing outside Spotlight is saved.
    readonly property var settingKeys: [
        "spotlightEnabled", "reduceMotion", "appearanceMode", "darkMode", "accent",
        "glassOpacity", "glassRim", "glassGrain", "glassLiquid",
        "language", "use24h", "terminal", "launcher",
        "appUsage", "clipHistory", "clipAutoPaste", "emojiRecent",
        "spotOffsetX", "spotOffsetY"
    ]
    readonly property string settingsSig: settingKeys.map(function (k) { return String(root[k]); }).join("|")
    property bool settingsReady: false

    // ═════════════ PATHS ═════════════
    // The folder this file lives in (settings.json sits next to shell.qml).
    readonly property string baseDir: decodeURIComponent(String(Qt.resolvedUrl(".")).replace(/^file:\/\//, ""))
    readonly property string settingsPath: decodeURIComponent(String(Qt.resolvedUrl("settings.json")).replace(/^file:\/\//, ""))
    readonly property string cacheDir: Quickshell.env("HOME") + "/.cache/spotlight"
    readonly property string backdropDir: Quickshell.env("XDG_RUNTIME_DIR") !== "" ? Quickshell.env("XDG_RUNTIME_DIR") : "/tmp"

    // ═════════════ PALETTE ═════════════
    readonly property string fontFamily: fontRegular.status === FontLoader.Ready ? fontRegular.name : "Noto Sans"
    readonly property string boldFontFamily: fontSemibold.status === FontLoader.Ready ? fontSemibold.name : fontFamily
    function fontForWeight(weight, regularFamily) {
        return (Number(weight) >= Font.DemiBold && regularFamily === fontRegular.name) ? boldFontFamily : regularFamily;
    }

    // Whole Spotlight scale: 1.0 = native size, 0.9 = 10% smaller (layout, text and panels scale together).
    readonly property real barPopupScale: 0.9
    // Where the panel sits: 0,0 = horizontally centred, vertically at 40% of the screen.
    // Negative X moves it left, negative Y moves it up. Values are in layout pixels
    // (they are divided by barPopupScale when placed) and persist in settings.json.
    // Drag the search icon to move the panel, or hold Alt and drag anywhere on it.
    function clampSpotOffsetX(off, screenW) {
        var s = barPopupScale, w = 640;
        var baseLeft = (screenW - w) / 2 + w * (1 - s) / 2;
        var visW = w * s, m = 12;
        var minOff = (m - baseLeft) * s;
        var maxOff = (screenW - m - visW - baseLeft) * s;
        return Math.round(Math.max(minOff, Math.min(maxOff, off)));
    }
    function applySpotDrag(startOffX, startOffY, dx, dy, screenW) {
        spotOffsetX = clampSpotOffsetX(Math.round(startOffX + dx * barPopupScale), screenW);
        spotOffsetY = Math.round(startOffY + dy * barPopupScale);
    }
    function moveSpotBy(dx, dy) {
        if (!dx && !dy) return;
        var sw = Quickshell.screens.length > 0 ? Quickshell.screens[0].width : 1920;
        spotOffsetX = clampSpotOffsetX(Math.round(spotOffsetX + dx * barPopupScale), sw);
        spotOffsetY = Math.round(spotOffsetY + dy * barPopupScale);
    }
    function resetSpotPosition() {
        spotOffsetX = -120;
        spotOffsetY = -40;
    }
    property bool spotDragging: false          // true while the panel is being dragged

    readonly property bool panelDarkMode: darkMode
    readonly property bool panelTextWhite: darkMode
    readonly property bool panelTextDark: !panelTextWhite
    readonly property bool effDark: panelDarkMode
    property real dk: effDark ? 1 : 0
    Behavior on dk { NumberAnimation { duration: 360; easing.type: Easing.OutCubic } }
    property real ptk: panelTextDark ? 0 : 1
    Behavior on ptk { NumberAnimation { duration: 320; easing.type: Easing.OutCubic } }
    function mixp(l, d) { return Qt.rgba(l.r + (d.r - l.r) * ptk, l.g + (d.g - l.g) * ptk, l.b + (d.b - l.b) * ptk, l.a + (d.a - l.a) * ptk); }
    function mixc(l, d) { return Qt.rgba(l.r + (d.r - l.r) * dk, l.g + (d.g - l.g) * dk, l.b + (d.b - l.b) * dk, l.a + (d.a - l.a) * dk); }

    // The menu border leans towards the accent colour, lifted in dark mode.
    readonly property color menuBorderColor: {
        var c = root.accent, h = c.hslHue < 0 ? 0 : c.hslHue;
        return Qt.hsla(h, Math.max(0.28, Math.min(0.70, c.hslSaturation)), root.panelDarkMode ? 0.78 : 0.42, 1);
    }

    QtObject {
        id: panelPal
        readonly property bool dark: root.panelDarkMode
        readonly property string fam: root.fontFamily
        readonly property color accent: root.accent
        readonly property color fg: root.mixp(Qt.color("#1D1D1F"), Qt.color("#FFFFFF"))
        readonly property color fg2: root.mixp(Qt.rgba(0, 0, 0, 0.55), Qt.rgba(1, 1, 1, 0.62))
        readonly property color fg3: root.mixp(Qt.rgba(0, 0, 0, 0.32), Qt.rgba(1, 1, 1, 0.34))
        readonly property color tile: dark ? Qt.rgba(1, 1, 1, 0.10) : Qt.rgba(1, 1, 1, 0.42)
        readonly property color tileBorder: dark ? Qt.rgba(1, 1, 1, 0.16) : Qt.rgba(1, 1, 1, 0.70)
        readonly property color btnOff: dark ? Qt.rgba(1, 1, 1, 0.20) : Qt.rgba(0, 0, 0, 0.10)
        readonly property color btnHover: dark ? Qt.rgba(1, 1, 1, 0.30) : Qt.rgba(0, 0, 0, 0.16)
        readonly property color hover: dark ? Qt.rgba(1, 1, 1, 0.14) : Qt.rgba(0, 0, 0, 0.09)
        readonly property color sep: dark ? Qt.rgba(1, 1, 1, 0.14) : Qt.rgba(0, 0, 0, 0.12)
        readonly property color track: dark ? Qt.rgba(1, 1, 1, 0.20) : Qt.rgba(0, 0, 0, 0.12)
        readonly property color content: dark ? "#1E1E1E" : "#F5F5F7"
        readonly property color card: dark ? "#2B2B2D" : "#FFFFFF"
        readonly property color cardBorder: dark ? Qt.rgba(1, 1, 1, 0.07) : Qt.rgba(0, 0, 0, 0.08)
        readonly property color switchOff: dark ? Qt.rgba(1, 1, 1, 0.22) : Qt.rgba(0, 0, 0, 0.16)
    }
    QtObject {
        id: pal
        readonly property bool dark: root.effDark
        readonly property string fam: root.fontFamily
        readonly property color accent: root.accent
        readonly property color fg: root.mixp(Qt.color("#1D1D1F"), Qt.color("#FFFFFF"))
        readonly property color fg2: root.mixp(Qt.rgba(0, 0, 0, 0.55), Qt.rgba(1, 1, 1, 0.62))
        readonly property color fg3: root.mixp(Qt.rgba(0, 0, 0, 0.32), Qt.rgba(1, 1, 1, 0.34))
        readonly property color tile: root.mixc(Qt.rgba(1, 1, 1, 0.42), Qt.rgba(1, 1, 1, 0.10))
        readonly property color tileBorder: root.mixc(Qt.rgba(1, 1, 1, 0.70), Qt.rgba(1, 1, 1, 0.16))
        readonly property color btnOff: root.mixc(Qt.rgba(0, 0, 0, 0.10), Qt.rgba(1, 1, 1, 0.20))
        readonly property color btnHover: root.mixc(Qt.rgba(0, 0, 0, 0.16), Qt.rgba(1, 1, 1, 0.30))
        readonly property color hover: root.mixc(Qt.rgba(0, 0, 0, 0.09), Qt.rgba(1, 1, 1, 0.14))
        readonly property color sep: root.mixc(Qt.rgba(0, 0, 0, 0.12), Qt.rgba(1, 1, 1, 0.14))
        readonly property color track: root.mixc(Qt.rgba(0, 0, 0, 0.12), Qt.rgba(1, 1, 1, 0.20))
        readonly property color content: dark ? "#1E1E1E" : "#F5F5F7"
        readonly property color card: dark ? "#2B2B2D" : "#FFFFFF"
        readonly property color cardBorder: root.mixc(Qt.rgba(0, 0, 0, 0.08), Qt.rgba(1, 1, 1, 0.07))
        readonly property color switchOff: root.mixc(Qt.rgba(0, 0, 0, 0.16), Qt.rgba(1, 1, 1, 0.22))
    }

    // ═════════════ SMALL HELPERS ═════════════
    function sh(cmd) { Quickshell.execDetached(["sh", "-c", cmd]); }
    function autoIsDark() { var h = new Date().getHours(); return h < 7 || h >= 19; }
    onAppearanceModeChanged: {
        darkMode = appearanceMode === "auto" ? autoIsDark() : appearanceMode === "dark";
        saveTimer.restart();
    }
    onDarkModeChanged: saveTimer.restart()
    onLanguageChanged: { Qt.uiLanguage = language === "auto" ? "" : language; saveTimer.restart(); }

    Timer {
        interval: 60000; repeat: true; triggeredOnStart: true
        running: root.appearanceMode === "auto"
        onTriggered: { var d = root.autoIsDark(); if (d !== root.darkMode) root.darkMode = d; }
    }

    // ═════════════ SETTINGS PERSISTENCE ═════════════
    onSettingsSigChanged: if (settingsReady) saveTimer.restart()
    Timer { id: saveTimer; interval: 400; onTriggered: root.saveSettings() }
    function saveSettings() {
        var o = {};
        for (var i = 0; i < settingKeys.length; i++) {
            var k = settingKeys[i];
            o[k] = (k === "accent") ? String(root[k]) : root[k];
        }
        store.setText(JSON.stringify(o, null, 2));
    }
    function applySettings(o) {
        if (!o || typeof o !== "object") return;
        for (var i = 0; i < settingKeys.length; i++) {
            var k = settingKeys[i];
            if (o[k] === undefined) continue;
            try { root[k] = o[k]; } catch (err) { }
        }
    }
    FileView {
        id: store
        path: root.settingsPath
        printErrors: false
        onLoaded: {
            try { root.applySettings(JSON.parse(text())); } catch (err) { }
            root.settingsReady = true;
            root.startGlass();
            root.clipStart();
            root.emojiEnsure();
        }
        onLoadFailed: {
            root.settingsReady = true;
            root.startGlass();
            root.clipStart();
            root.emojiEnsure();
        }
    }
    Component.onCompleted: {
        Qt.uiLanguage = language === "auto" ? "" : language;
        Quickshell.execDetached(["mkdir", "-p", root.cacheDir + "/clip"]);
    }

    // ═════════════ SYSTEM ACTIONS ═════════════
    function lockScreen() {
        sh('if [ -x "$HOME/.config/quickshell/MacLock/lock-via-ipc.sh" ]; then sh "$HOME/.config/quickshell/MacLock/lock-via-ipc.sh"; '
           + 'elif command -v hyprlock >/dev/null 2>&1; then hyprlock; '
           + 'else loginctl lock-session 2>/dev/null || true; fi');
    }
    function sleepMachine() {
        sh('if [ -x "$HOME/.config/quickshell/MacLock/lock-via-ipc.sh" ]; then sh "$HOME/.config/quickshell/MacLock/lock-via-ipc.sh"; '
           + 'elif command -v hyprlock >/dev/null 2>&1; then hyprlock; fi; sleep 0.5; systemctl suspend');
    }
    function logOut() {
        sh('if command -v uwsm >/dev/null 2>&1 && uwsm check is-active >/dev/null 2>&1; then uwsm stop; '
           + 'else hyprctl dispatch "hl.dsp.exit()" || hyprctl dispatch exit; fi');
    }

    // ═════════════ ACTIVE WINDOW / KEY SENDING ═════════════
    function lookup(appId) {
        if (!appId) return null;
        var e = DesktopEntries.byId(appId);
        if (!e && DesktopEntries.heuristicLookup) e = DesktopEntries.heuristicLookup(appId);
        return e;
    }
    readonly property var activeTl: ToplevelManager.activeToplevel
    readonly property string activeAppId: activeTl ? (activeTl.appId || "") : ""
    property var activeWin: null
    function refreshActive() { if (!awProc.running) awProc.running = true; }
    onActiveTlChanged: refreshActive()
    Process {
        id: awProc
        command: ["hyprctl", "-j", "activewindow"]
        stdout: StdioCollector {
            onStreamFinished: {
                var o = null;
                try { o = JSON.parse(text); } catch (err) { o = null; }
                root.activeWin = (o && o.address) ? o : null;
            }
        }
    }
    function appKind(id) {
        var c = (id || "").toLowerCase();
        function any(list) { for (var i = 0; i < list.length; i++) if (c.indexOf(list[i]) >= 0) return true; return false; }
        if (any(["kitty", "alacritty", "foot", "wezterm", "ghostty", "konsole", "terminal", "xterm", "urxvt", "terminator", "tilix", "ptyxis"])) return "terminal";
        if (c === "zen" || any(["firefox", "chromium", "chrome", "brave", "zen-browser", "zen_browser", "vivaldi", "librewolf", "floorp", "waterfox", "opera", "epiphany", "falkon", "helium", "thorium", "microsoft-edge", "qutebrowser"])) return "browser";
        if (any(["nautilus", "dolphin", "thunar", "nemo", "pcmanfm", "caja", "krusader"])) return "files";
        if (any(["code", "codium", "cursor", "dev.zed", "kate", "gedit", "sublime", "geany", "neovide", "emacs", "jetbrains", "pycharm", "intellij", "clion", "webstorm"])) return "editor";
        return "";
    }
    // Send a shortcut to the window that had focus before Spotlight.
    function keys(mods, k) {
        return function () {
            var targetAddr = root.activeWin ? (root.activeWin.address || "") : "";
            var modMap = { "ctrl": "ctrl", "control": "ctrl", "shift": "shift", "alt": "alt", "super": "logo", "win": "logo", "cmd": "logo" };
            var wtypeMods = mods.map(function (m) { return modMap[m.toLowerCase()] || m.toLowerCase(); });
            var hyprMods = mods.map(function (m) { return m.toUpperCase(); }).join(" ");
            var kNorm = k, wtypeK = k;
            var wtypeCmd = "wtype";
            for (var i = 0; i < wtypeMods.length; i++) wtypeCmd += " -M " + wtypeMods[i];
            wtypeCmd += " -k " + wtypeK;
            for (var j = wtypeMods.length - 1; j >= 0; j--) wtypeCmd += " -m " + wtypeMods[j];
            var focusCmd = targetAddr !== "" ? "hyprctl dispatch focuswindow address:" + targetAddr + " >/dev/null 2>&1; sleep 0.04; " : "sleep 0.03; ";
            var sendArg = targetAddr !== "" ? (hyprMods !== "" ? hyprMods + ", " : "") + kNorm + ", address:" + targetAddr
                                           : (hyprMods !== "" ? hyprMods + ", " : "") + kNorm + ", activewindow";
            var fullScript = focusCmd + 'if command -v wtype >/dev/null 2>&1; then ' + wtypeCmd + '; '
                           + 'elif command -v ydotool >/dev/null 2>&1; then ydotool key ' + (mods.length ? mods.join("+") + "+" : "") + kNorm + '; '
                           + 'else hyprctl dispatch sendshortcut "' + sendArg + '" 2>/dev/null || true; fi';
            Quickshell.execDetached(["sh", "-c", fullScript]);
        };
    }

    // ═════════════ SPOTLIGHT OPENING / BACKDROP ═════════════
    property int spotRequest: 0
    property string spotWant: "home"          // home | clip | emoji | apps
    property string spotScreen: ""
    property bool spotOpen: false             // updated by the per-screen layer when `spot` opens / closes
    property bool pendingOpen: false
    property string backdropPath: ""
    property string backdropScreen: ""
    property string backdropRev: ""

    function focusedScreenName() {
        var fm = Hyprland.focusedMonitor;
        if (fm && fm.name) return fm.name;
        return Quickshell.screens.length > 0 ? Quickshell.screens[0].name : "";
    }
    function search() {
        if (!spotlightEnabled && launcher === "") return;
        spotWant = "home";
        if (launcher !== "") { sh(launcher); return; }
        root.requestSpot("home");
    }
    function spotOpenMode(mode) { if (!spotlightEnabled) return; root.spotWant = mode; root.requestSpot(mode); }
    function requestSpot(mode) {
        root.spotWant = mode;
        root.spotScreen = root.focusedScreenName();
        if (root.spotOpen) { root.spotRequest++; return; }   // already open: the layer toggles / switches panel
        var rev = String(Date.now());
        var path = root.backdropDir + "/spotlight-bg-"
                 + root.spotScreen.replace(/[^A-Za-z0-9_.-]/g, "_") + "-" + rev + ".png";
        root.backdropScreen = root.spotScreen;
        root.backdropPath = "";
        root.pendingOpen = true;
        // A still frame of the desktop, taken BEFORE the layer is mapped: the glass then refracts
        // the real screen (wallpaper + windows) and never its own pill.
        grimProc.outPath = path;
        grimProc.command = ["sh", "-c", 'grim -o "$1" -t png "$2" >/dev/null 2>&1 || true', "sh", root.spotScreen, path];
        grimProc.running = true;
    }
    Process {
        id: grimProc
        property string outPath: ""
        onExited: {
            if (grimProc.outPath !== "") root.backdropPath = grimProc.outPath;
            root.backdropRev = String(Date.now());
            if (root.pendingOpen) { root.pendingOpen = false; root.spotRequest++; }
            Quickshell.execDetached(["sh", "-c", 'find "$1" -maxdepth 1 -name "spotlight-bg-*.png" -mmin +30 -delete 2>/dev/null', "sh", root.backdropDir]);
        }
    }

    // ═════════════ LIQUID GLASS SHADER ═════════════
    property string glassState: "idle"        // idle → building → ready | failed
    readonly property bool liquidActive: glassState === "ready"
    readonly property string glassShaderSrc: decodeURIComponent(Qt.resolvedUrl("liquidglass.frag").toString().replace(/^file:\/\//, ""))
    readonly property string glassShaderOut: root.cacheDir + "/liquidglass.frag.qsb"
    readonly property url glassShaderUrl: "file://" + glassShaderOut
    property bool glassDebug: false
    function startGlass() {
        if (glassState === "ready" || glassState === "building") return;
        glassState = "building";
        qsbProc.running = true;
    }
    Process {
        id: qsbProc
        command: ["sh", "-c",
            "mkdir -p \"$(dirname \"$2\")\"; "
            + "for q in qsb qsb6 qsb-qt6 /usr/lib/qt6/bin/qsb /usr/lib64/qt6/bin/qsb /usr/lib/qt/bin/qsb; do "
            + "  if command -v \"$q\" >/dev/null 2>&1; then \"$q\" --qt6 -o \"$2\" \"$1\" && exit 0; fi; "
            + "done; "
            + "[ -f \"$1.qsb\" ] && cp \"$1.qsb\" \"$2\" && exit 0; "
            + "exit 1",
            "sh", root.glassShaderSrc, root.glassShaderOut]
        stderr: StdioCollector { onStreamFinished: if (text.trim() !== "") console.log("[spotlight-glass]", text.trim()) }
        onExited: (code, status) => root.glassState = (code === 0 ? "ready" : "failed")
    }

    // ═════════════ APPLICATIONS ═════════════
    function iconSrc(name) {
        var fb = Quickshell.iconPath("application-x-executable", true);
        if (!name) return fb;
        if (name.indexOf("/") === 0) return "file://" + name;
        var p = Quickshell.iconPath(name, true);
        return p !== "" ? p : fb;
    }
    readonly property var appList: {
        var vals = DesktopEntries.applications.values, out = [];
        for (var i = 0; i < vals.length; i++) if (!vals[i].noDisplay) out.push(vals[i]);
        out.sort(function (a, b) { return a.name.localeCompare(b.name); });
        return out;
    }
    readonly property var appCats: [
        ["Game", "Games"], ["Office", "Productivity & Finance"], ["Finance", "Productivity & Finance"],
        ["Network", "Internet & Social"], ["WebBrowser", "Internet & Social"], ["Development", "Developer Tools"],
        ["Graphics", "Graphics & Design"], ["AudioVideo", "Music & Video"], ["Audio", "Music & Video"],
        ["Video", "Music & Video"], ["Education", "Education & Science"], ["Science", "Education & Science"],
        ["Settings", "System"], ["System", "System"], ["Utility", "Utilities"]
    ]
    readonly property var catOrder: ["Games", "Productivity & Finance", "Internet & Social", "Developer Tools",
                                     "Graphics & Design", "Music & Video", "Education & Science", "Utilities", "System"]
    function appCategory(e) {
        var c = e.categories || [];
        for (var i = 0; i < appCats.length; i++)
            for (var j = 0; j < c.length; j++)
                if (c[j] === appCats[i][0]) return appCats[i][1];
        return "Utilities";
    }
    readonly property var appSections: {
        var list = appList, usage = appUsage, i, j;
        var used = list.filter(function (e) { return (usage[e.id] || 0) > 0; });
        used.sort(function (a, b) { return (usage[b.id] || 0) - (usage[a.id] || 0); });
        var sug = used.slice(0, 10);
        for (i = 0; i < list.length && sug.length < 5; i++) {
            var dup = false;
            for (j = 0; j < sug.length; j++) if (sug[j].id === list[i].id) { dup = true; break; }
            if (!dup) sug.push(list[i]);
        }
        var map = {};
        for (i = 0; i < list.length; i++) {
            var cat = appCategory(list[i]);
            if (!map[cat]) map[cat] = [];
            map[cat].push(list[i]);
        }
        var secs = [{ name: "Suggestions", apps: sug }];
        for (i = 0; i < catOrder.length; i++) if (map[catOrder[i]]) secs.push({ name: catOrder[i], apps: map[catOrder[i]] });
        return secs;
    }
    function searchApps(q) {
        q = (q || "").trim().toLowerCase();
        if (q === "") return [];
        var list = appList, hits = [];
        for (var i = 0; i < list.length; i++) {
            var e = list[i], n = e.name.toLowerCase(), sc = 0;
            if (n === q) sc = 100;
            else if (n.indexOf(q) === 0) sc = 80;
            else if (n.indexOf(" " + q) >= 0) sc = 60;
            else if (n.indexOf(q) >= 0) sc = 40;
            else if ((e.genericName || "").toLowerCase().indexOf(q) >= 0) sc = 25;
            else if ((e.comment || "").toLowerCase().indexOf(q) >= 0) sc = 10;
            else {
                var kw = e.keywords || [];
                for (var k = 0; k < kw.length; k++) if (String(kw[k]).toLowerCase().indexOf(q) >= 0) { sc = 15; break; }
            }
            if (sc > 0) hits.push({ e: e, s: sc + Math.min(appUsage[e.id] || 0, 20) });
        }
        hits.sort(function (a, b) { return b.s - a.s; });
        return hits.map(function (h) { return h.e; });
    }
    function appSearchSection(q) {
        var r = searchApps(q);
        return r.length > 0 ? [{ name: "Top Hits", apps: r }] : [];
    }
    function launchApp(e) {
        var u = {};
        for (var k in appUsage) u[k] = appUsage[k];
        u[e.id] = (u[e.id] || 0) + 1;
        root.appUsage = u;
        saveTimer.restart();
        runEntry(e);
    }
    function runEntry(e) {
        if (!e) return;
        var cmd = [];
        try { cmd = e.command ? Array.prototype.slice.call(e.command) : []; } catch (err) { cmd = []; }
        if (e.runInTerminal === true && cmd.length > 0) {
            var t = (terminal || "").trim() !== "" ? terminal : "kitty";
            var wd = "";
            try { wd = e.workingDirectory || ""; } catch (err2) { wd = ""; }
            var script = (wd !== "" ? "cd \"$MS_WD\" 2>/dev/null; " : "")
                       + "if command -v " + t.split(/\s+/)[0] + " >/dev/null 2>&1; then exec " + t + " -e \"$@\"; fi; "
                       + "for tm in kitty alacritty foot wezterm ghostty konsole xterm; do command -v $tm >/dev/null 2>&1 && exec $tm -e \"$@\"; done";
            Quickshell.execDetached(["env", "MS_WD=" + wd, "sh", "-c", script, "sh"].concat(cmd));
            return;
        }
        e.execute();
    }
    function appRunner(e) { return function () { launchApp(e); }; }
    function appItems(q, limit) {
        var r = searchApps(q), out = [];
        for (var i = 0; i < r.length && i < limit; i++)
            out.push({ title: r[i].name, sub: r[i].genericName || I18n.tr("Application"), icon: iconSrc(r[i].icon),
                       glyph: "", confirm: false, run: appRunner(r[i]) });
        return out;
    }

    // ═════════════ ACTIONS / CALCULATOR / CONVERTER / WINDOWS / FILES ═════════════
    function actionItems(q) {
        var all = [
            { title: I18n.tr("Lock Screen"), glyph: "lock", run: function () { root.lockScreen(); } },
            { title: I18n.tr("Sleep"), glyph: "moon", run: function () { root.sleepMachine(); } },
            { title: I18n.tr("Log Out"), glyph: "logout", confirm: true, run: function () { root.logOut(); } },
            { title: I18n.tr("Restart"), glyph: "restart", confirm: true, run: function () { sh("systemctl reboot"); } },
            { title: I18n.tr("Shut Down"), glyph: "power", confirm: true, run: function () { sh("systemctl poweroff"); } }
        ];
        var s = (q || "").trim().toLowerCase(), out = [];
        for (var i = 0; i < all.length; i++) {
            if (s !== "" && all[i].title.toLowerCase().indexOf(s) < 0) continue;
            out.push({ title: all[i].title, sub: I18n.tr("Action"), icon: "", glyph: all[i].glyph,
                       confirm: all[i].confirm === true, run: all[i].run });
        }
        return out;
    }
    function calcValue(expr) {
        var t = String(expr || "").replace(/[xX×]/g, "*").replace(/÷/g, "/");
        if (!/^[0-9+\-*/%.()\s]+$/.test(t) || !/[0-9]/.test(t)) return null;
        var i = 0;
        function ws() { while (i < t.length && /\s/.test(t[i])) i++; }
        function atom() { ws(); if (t[i] === "+") { i++; return atom(); } if (t[i] === "-") { i++; return -atom(); } if (t[i] === "(") { i++; var v = sum(); ws(); if (t[i] !== ")") throw 0; i++; return v; } var m = t.substring(i).match(/^(?:\d+(?:\.\d*)?|\.\d+)/); if (!m) throw 0; i += m[0].length; return Number(m[0]); }
        function term() { var v = atom(); for (;;) { ws(); var op = t[i]; if (op !== "*" && op !== "/" && op !== "%") break; i++; var r = atom(); if ((op === "/" || op === "%") && r === 0) throw 0; v = op === "*" ? v * r : (op === "/" ? v / r : v % r); } return v; }
        function sum() { var v = term(); for (;;) { ws(); var op = t[i]; if (op !== "+" && op !== "-") break; i++; var r = term(); v = op === "+" ? v + r : v - r; } return v; }
        try { var v = sum(); ws(); return i === t.length && isFinite(v) ? v : null; } catch (e) { return null; }
    }
    function conversion(q) {
        var m = (q || "").trim().match(/^(-?\d+(?:\.\d+)?)\s*([a-z°]+)\s+(?:to|in)\s+([a-z°]+)$/i); if (!m) return null;
        var val = Number(m[1]), a = m[2].toLowerCase(), b = m[3].toLowerCase();
        var units = { mm: ["len", .001], cm: ["len", .01], m: ["len", 1], km: ["len", 1000], in: ["len", .0254], ft: ["len", .3048], mi: ["len", 1609.344], g: ["mass", .001], kg: ["mass", 1], lb: ["mass", .45359237], oz: ["mass", .0283495], ml: ["vol", .001], l: ["vol", 1], gal: ["vol", 3.78541], ms: ["time", .001], s: ["time", 1], min: ["time", 60], h: ["time", 3600], c: ["temp", 1], "°c": ["temp", 1], f: ["temp", 1], "°f": ["temp", 1] };
        if (!units[a] || !units[b] || units[a][0] !== units[b][0]) return null;
        var result;
        if (units[a][0] === "temp") result = (a === "f" || a === "°f") ? (val - 32) * 5 / 9 : val, result = (b === "f" || b === "°f") ? result * 9 / 5 + 32 : result;
        else result = val * units[a][1] / units[b][1];
        return { title: Number(result.toPrecision(7)) + " " + b, sub: I18n.tr("Unit conversion"), glyph: "link", run: function () { Quickshell.execDetached(["wl-copy", String(result)]); } };
    }
    property var swPending: null
    Timer {
        id: swFocusTimer
        interval: 60
        onTriggered: {
            var t = root.swPending;
            root.swPending = null;
            if (!t) return;
            var lua = "";
            if (t.ws > 0) lua += "hl.dispatch(hl.dsp.focus({ workspace = \"" + t.ws + "\" })); ";
            lua += "hl.dispatch(hl.dsp.focus({ window = \"" + (t.addr !== "" ? "address:" + t.addr : "class:^(" + t.cls + ")$") + "\" })); ";
            lua += "hl.dispatch(hl.dsp.window.bring_to_top())";
            Quickshell.execDetached(["hyprctl", "eval", lua]);
        }
    }
    function windowItems(q) {
        var out = [], s = (q || "").trim().toLowerCase(); if (!s) return out;
        var ts = Hyprland.toplevels.values;
        for (var i = 0; i < ts.length && out.length < 4; i++) {
            var t = ts[i], o = t.lastIpcObject || {}, title = String(o.title || t.title || ""), cls = String(o["class"] || t.appId || ""), app = root.lookup(cls), label = title || app && app.name || cls;
            if ((label + " " + cls + " " + (app ? app.name : " ")).toLowerCase().indexOf(s) < 0) continue;
            var addr = String(o.address || t.address || ""); if (addr !== "" && addr.indexOf("0x") !== 0) addr = "0x" + addr;
            (function (win, addr, workspace, cl, name, icon) { out.push({ title: name, sub: I18n.tr("Open Window"), icon: icon || "", glyph: "layers", run: function () { root.swPending = { addr: addr, ws: workspace, cls: cl }; swFocusTimer.restart(); } }); })(t, addr, o.workspace && o.workspace.id > 0 ? o.workspace.id : 0, cls, label, app ? root.iconSrc(app.icon) : "");
        }
        return out;
    }
    function pathItem(path, isDir, subPrefix) {
        var home = Quickshell.env("HOME") || "";
        var shown = (home && path.indexOf(home + "/") === 0) ? "~" + path.substring(home.length) : path;
        return { title: path.substring(path.lastIndexOf("/") + 1) || path, sub: (subPrefix ? subPrefix + " \u00b7 " : "") + shown, path: true,
                 glyph: isDir ? "folder" : "doc", run: (function (p) { return function () { root.openPath(p); }; })(path) };
    }

    // ── files ──
    property string fileQuery: ""
    property string fileSearchFor: ""
    property bool fileSearchPending: false
    property var fileHits: []
    property var recentHits: []
    property bool recentLoading: false
    readonly property string recentScript: decodeURIComponent(String(Qt.resolvedUrl("assets/recent-files.sh")).replace(/^file:\/\//, ""))
    readonly property string openPathScript: decodeURIComponent(String(Qt.resolvedUrl("assets/open-path.sh")).replace(/^file:\/\//, ""))
    Process {
        id: fileSearchProc
        command: ["sh", "-c", "find \"$HOME\" \\( -type f -o -type d \\) -iname \"*$1*\" -not -path '*/.cache/*' -not -path '*/.local/share/Trash/*' -not -path '*/.git/*' -not -path '*/node_modules/*' 2>/dev/null | head -n 60", "sh", root.fileQuery]
        stdout: StdioCollector { onStreamFinished: {
            var a = text.trim().split("\n").filter(function (x) { return x !== ""; });
            if (root.fileSearchFor === root.fileQuery) { root.fileHits = a; root.fileSearchPending = false; }
            else fileDebounce.restart();
        } }
        onExited: if (root.fileSearchFor !== root.fileQuery) fileDebounce.restart()
    }
    Timer { id: fileDebounce; interval: 260; onTriggered: {
        if (root.fileQuery.length > 0 && !fileSearchProc.running) { root.fileSearchFor = root.fileQuery; root.fileSearchPending = true; fileSearchProc.running = true; }
    } }
    function updateFileSearch(q) { fileQuery = q; fileHits = []; fileSearchPending = true; fileDebounce.restart(); }
    Process {
        id: recentProc
        command: ["bash", root.recentScript, "40"]
        stdout: StdioCollector { onStreamFinished: {
            var out = [], lines = text.split("\n");
            for (var i = 0; i < lines.length; i++) {
                var f = lines[i].split("\t");
                if (f.length < 3 || f[2] === "") continue;
                out.push({ t: Number(f[0]) || 0, kind: f[1], path: f.slice(2).join("\t") });
            }
            root.recentHits = out;
            root.recentLoading = false;
        } }
        onExited: root.recentLoading = false
    }
    function loadRecents() {
        if (recentProc.running) return;
        recentLoading = true;
        recentProc.running = true;
    }
    function openPath(p) { Quickshell.execDetached(["bash", openPathScript, p]); }
    function relTime(t) {
        var d = Math.max(0, Math.round(Date.now() / 1000 - t));
        if (d < 90) return I18n.tr("Just now");
        if (d < 3600) return Math.round(d / 60) + " " + I18n.tr("min ago");
        if (d < 86400) { var h = Math.round(d / 3600); return h + (h === 1 ? " " + I18n.tr("hour ago") : " " + I18n.tr("hours ago")); }
        if (d < 172800) return I18n.tr("Yesterday");
        if (d < 2592000) return Math.round(d / 86400) + " " + I18n.tr("days ago");
        return Qt.formatDate(new Date(t * 1000), "d MMM yyyy");
    }
    function fileItems(q) {
        var out = [];
        for (var i = 0; i < fileHits.length && out.length < 60; i++) out.push(pathItem(fileHits[i], false, ""));
        return out;
    }
    function recentItems() {
        var out = [];
        for (var i = 0; i < recentHits.length && out.length < 40; i++) out.push(pathItem(recentHits[i].path, recentHits[i].kind === "d", relTime(recentHits[i].t)));
        return out;
    }
    function homeItems(q) {
        var out = [], s = (q || "").trim().toLowerCase();
        if (/^(file|find)\s+/i.test(q || "")) {
            var fq = s.replace(/^(file|find)\s+/, "").trim();
            if (fq === "") {
                out = recentItems();
                if (out.length === 0) out.push({ title: recentLoading ? I18n.tr("Loading recent files…") : I18n.tr("No recent files"), sub: I18n.tr("Files"), glyph: "folder", run: function () { } });
                return out;
            }
            if (fileQuery !== fq) updateFileSearch(fq);
            out = fileItems(fq); if (out.length === 0) out.push({ title: fileSearchPending ? I18n.tr("Searching files…") : I18n.tr("No matching files"), sub: I18n.tr("Files"), glyph: "folder", run: function () { } });
            return out;
        }
        if (s.length > 0) out = appItems(q, 4);
        var cv = conversion(s); if (cv) out.unshift(cv);
        else { var expr = s.replace(/^=\s*/, ""); var v = calcValue(expr); if (v !== null && (s.charAt(0) === "=" || /[+*/%xX×÷()]/.test(s))) out.unshift({ title: String(Number(v.toPrecision(10))), sub: I18n.tr("Calculator · Return to copy"), glyph: "search", run: function () { Quickshell.execDetached(["wl-copy", String(v)]); } }); }
        var wins = windowItems(q); for (var j = 0; j < wins.length && out.length < 6; j++) out.push(wins[j]);
        var acts = actionItems(q); for (var k = 0; k < acts.length && out.length < 6; k++) if (acts[k].title.toLowerCase().indexOf(s) === 0) out.push(acts[k]);
        if (s.length > 0 && out.length < 7) out.push({ title: I18n.tr("Search the web for “") + q.trim() + "”", sub: I18n.tr("Web Search · Return to open"), glyph: "search", run: function () { Quickshell.execDetached(["xdg-open", "https://search.brave.com/search?q=" + encodeURIComponent(q.trim())]); } });
        return out.slice(0, 8);
    }

    // ═════════════ CLIPBOARD HISTORY ═════════════
    property string clipState: "unknown"      // unknown | ok | external | missing
    property var clipEntries: []
    property bool clipLoading: false
    readonly property string clipDir: root.cacheDir
    property string emojiFont: "Noto Color Emoji"
    Process {
        running: true
        command: ["sh", "-c", "fc-match -f '%{family[0]}|%{color}' emoji 2>/dev/null"]
        stdout: StdioCollector {
            onStreamFinished: {
                var p = text.trim().split("|");
                if (p.length === 2 && p[0] !== "" && p[1].toLowerCase() === "true") root.emojiFont = p[0];
            }
        }
    }
    readonly property string clipStoreCmd: "cliphist store; id=$(cliphist list | head -n1 | cut -f1); t=\"$HOME/.cache/spotlight/clip-times\"; "
        + "[ -n \"$id\" ] && [ \"$id\" != \"$(tail -n1 \"$t\" 2>/dev/null | cut -f1)\" ] && printf '%s\\t%s\\n' \"$id\" \"$(date +%s)\" >> \"$t\""
    readonly property string clipListCmd: [
        "if ! command -v cliphist >/dev/null 2>&1; then echo '@@MISSING@@'; exit 0; fi",
        "d=\"$HOME/.cache/spotlight\"; mkdir -p \"$d/clip\"; t=\"$d/clip-times\"; touch \"$t\"",
        "l=$(mktemp); cliphist list 2>/dev/null | head -n 300 > \"$l\"",
        "awk -F'\\t' -v now=\"$(date +%s)\" 'FILENAME==ARGV[1]{s[$1]=1;next} !($1 in s){print $1\"\\t\"now}' \"$t\" \"$l\" >> \"$t\"",
        "tail -n 3000 \"$t\" > \"$t.tmp\" && mv \"$t.tmp\" \"$t\"",
        "awk -F'\\t' '$2 ~ /^\\[\\[ binary data/ {print $1}' \"$l\" | head -n 30 | while read -r id; do [ -s \"$d/clip/$id.img\" ] || cliphist decode \"$id\" > \"$d/clip/$id.img\" 2>/dev/null; done",
        "find \"$d/clip\" -type f -mtime +3 -delete 2>/dev/null",
        "cat \"$l\"; echo '@@TIMES@@'; cat \"$t\"; rm -f \"$l\""
    ].join("\n")
    function clipStart() {
        if (clipHistory && settingsReady) clipProbe.running = true;
        else { clipWatchText.running = false; clipWatchImg.running = false; }
    }
    onSettingsReadyChanged: { clipStart(); emojiEnsure(); }
    onClipHistoryChanged: clipStart()
    Process {
        id: clipProbe
        command: ["sh", "-c",
            "if ! command -v wl-paste >/dev/null 2>&1 || ! command -v cliphist >/dev/null 2>&1; then echo missing; exit 0; fi; "
            + "mkdir -p \"$HOME/.cache/spotlight/clip\"; "
            + "ext=0; for p in $(pgrep -x wl-paste 2>/dev/null); do "
            + "if tr '\\0' ' ' < /proc/$p/cmdline 2>/dev/null | grep -q cliphist; then ext=1; fi; done; "
            + "if [ $ext = 1 ]; then echo external; else echo ok; fi"]
        stdout: StdioCollector {
            onStreamFinished: {
                root.clipState = text.trim();
                if (root.clipState === "ok") { clipWatchText.running = true; clipWatchImg.running = true; }
            }
        }
    }
    Process { id: clipWatchText; command: ["wl-paste", "--type", "text", "--watch", "sh", "-c", root.clipStoreCmd, "sh"] }
    Process { id: clipWatchImg; command: ["wl-paste", "--type", "image", "--watch", "sh", "-c", root.clipStoreCmd, "sh"] }
    function clipRefresh() {
        if (clipLoading) return;
        clipLoading = true;
        clipListProc.running = true;
    }
    Process {
        id: clipListProc
        command: ["sh", "-c", root.clipListCmd]
        stdout: StdioCollector {
            onStreamFinished: {
                root.clipLoading = false;
                if (text.indexOf("@@MISSING@@") === 0) { root.clipState = "missing"; root.clipEntries = []; return; }
                root.clipEntries = root.clipParse(text);
            }
        }
    }
    function clipWhen(ts) {
        if (!ts) return "";
        var d = new Date(ts * 1000), n = new Date();
        var tm = Qt.formatDateTime(d, root.use24h ? "HH:mm" : "h:mm ap");
        var today = new Date(n.getFullYear(), n.getMonth(), n.getDate()).getTime();
        var day = new Date(d.getFullYear(), d.getMonth(), d.getDate()).getTime();
        if (day === today) return "Copied " + tm;
        if (day === today - 86400000) return "Copied Yesterday, " + tm;
        return I18n.tr("Copied ") + I18n.locale().toString(d, "d MMM") + ", " + tm;
    }
    function clipEntry(id, txt, ts) {
        var en = { id: id, text: txt, kind: "text", title: txt, label: I18n.tr("Text"), host: "", thumb: "", color: "" };
        var m = /^\[\[ binary data ([\d.]+ \w+) (\w+) (\d+x\d+) \]\]$/.exec(txt);
        if (m) {
            en.kind = "image";
            en.title = "Image " + m[3].replace("x", "\u00D7");
            en.label = "Image \u2022 " + m[2].toUpperCase() + " \u2022 " + m[1];
            en.thumb = "file://" + clipDir + "/clip/" + id + ".img";
        } else if (/^(https?|ftp):\/\/\S+$/i.test(txt) || /^www\.\S+\.\S+$/i.test(txt)) {
            en.kind = "url";
            en.host = txt.replace(/^[a-z]+:\/\//i, "").split(/[\/?#]/)[0];
            en.label = "URL \u2022 " + en.host;
        } else if (/^#([0-9a-f]{3}|[0-9a-f]{6}|[0-9a-f]{8})$/i.test(txt)) {
            en.kind = "color";
            en.color = txt;
            en.label = "Color";
        }
        var w = clipWhen(ts);
        en.sub = en.label + (w !== "" ? " \u2022 " + w : "");
        return en;
    }
    function clipParse(out) {
        var parts = out.split("@@TIMES@@\n");
        var lines = parts[0].split("\n"), tl = (parts[1] || "").split("\n"), times = {}, res = [], i;
        for (i = 0; i < tl.length; i++) {
            var p = tl[i].split("\t");
            if (p.length >= 2) times[p[0]] = parseInt(p[1]);
        }
        for (i = 0; i < lines.length; i++) {
            var tab = lines[i].indexOf("\t");
            if (tab < 1) continue;
            var id = lines[i].substring(0, tab);
            res.push(clipEntry(id, lines[i].substring(tab + 1), times[id] || 0));
        }
        return res;
    }
    function clipRunner(en) { return function () { root.clipPick(en, undefined); }; }
    function clipFiltered(q) {
        q = (q || "").trim().toLowerCase();
        var src = clipEntries, out = [];
        for (var i = 0; i < src.length && out.length < 150; i++) {
            var en = src[i];
            if (q !== "" && en.text.toLowerCase().indexOf(q) < 0 && en.label.toLowerCase().indexOf(q) < 0) continue;
            var it = {};
            for (var k in en) it[k] = en[k];
            it.confirm = false;
            it.run = clipRunner(en);
            out.push(it);
        }
        return out;
    }
    function clipPick(en, paste) {
        var id = parseInt(en.id);
        if (isNaN(id)) return;
        sh("cliphist decode " + id + " | wl-copy");
        if (paste === undefined ? clipAutoPaste : paste) pasteSoon();
    }
    function clipOpen(en) {
        var id = parseInt(en.id);
        if (isNaN(id)) return;
        if (en.kind === "url") { Quickshell.execDetached(["xdg-open", /^www\./i.test(en.text) ? "https://" + en.text : en.text]); return; }
        var ext = en.kind === "image" ? (/(png|jpe?g|webp|gif|bmp)/i.exec(en.label) || ["png"])[0].toLowerCase() : "txt";
        Quickshell.execDetached(["sh", "-c", 'd="${XDG_RUNTIME_DIR:-/tmp}/spotlight-clip"; mkdir -p "$d"; f="$d/clip-$1.$2"; cliphist decode "$1" > "$f" && exec xdg-open "$f"',
                                 "sh", String(id), ext]);
    }
    function clipDelete(en) {
        if (!en) return;
        var id = parseInt(en.id);
        if (isNaN(id)) return;
        clipEntries = clipEntries.filter(function (x) { return x.id !== en.id; });
        sh("printf '%s\\t\\n' " + id + " | cliphist delete; rm -f \"$HOME/.cache/spotlight/clip/" + id + ".img\"");
    }
    function clipClear() {
        clipEntries = [];
        sh("cliphist wipe; rm -f \"$HOME/.cache/spotlight/clip-times\" \"$HOME/.cache/spotlight/clip/\"*");
    }
    property var pasteFn: null
    function pasteSoon() {
        pasteFn = appKind(activeAppId) === "terminal" ? keys(["ctrl", "shift"], "v") : keys(["ctrl"], "v");
        pasteTimer.restart();
    }
    Timer { id: pasteTimer; interval: 230; onTriggered: if (root.pasteFn) root.pasteFn() }

    // ═════════════ EMOJI ═════════════
    property var emojiList: EmojiData.list
    property string emojiSource: "bundled"
    property bool emojiTried: false
    readonly property var emojiIndex: {
        var m = {}, L = root.emojiList;
        for (var i = 0; i < L.length; i++) m[L[i][0]] = L[i];
        return m;
    }
    function emojiEnsure() {
        if (emojiTried) return;
        emojiTried = true;
        emojiLoadProc.running = true;
    }
    readonly property string emojiLoadCmd: [
        "t=''; for f in /usr/share/unicode/emoji/emoji-test.txt /usr/share/unicode/ucd/emoji/emoji-test.txt /usr/share/unicode-emoji/emoji-test.txt /usr/local/share/unicode/emoji/emoji-test.txt \"$HOME/.local/share/unicode/emoji-test.txt\"; do [ -r \"$f\" ] && { t=\"$f\"; break; }; done",
        "[ -z \"$t\" ] && t=$(find /usr/share /usr/local/share -maxdepth 6 -name emoji-test.txt 2>/dev/null | head -n1)",
        "[ -z \"$t\" ] && { echo '@@NONE@@'; exit 0; }",
        "echo '@@TEST@@'; grep -E '^(# (sub)?group:|[0-9A-F])' \"$t\"",
        "echo '@@CLDR@@'",
        "for d in annotations annotationsDerived; do f=''; for b in /usr/share/unicode/cldr/common /usr/share/unicode-cldr/common /usr/share/cldr/common /usr/share/unicode/cldr; do [ -r \"$b/$d/en.xml\" ] && { f=\"$b/$d/en.xml\"; break; }; done",
        "  [ -z \"$f\" ] && f=$(find /usr/share /usr/local/share -maxdepth 7 -path \"*/$d/en.xml\" 2>/dev/null | head -n1)",
        "  [ -n \"$f\" ] && grep -h '<annotation ' \"$f\"; done; true"
    ].join("\n")
    Process {
        id: emojiLoadProc
        command: ["sh", "-c", root.emojiLoadCmd]
        stdout: StdioCollector { onStreamFinished: root.emojiLoad(text) }
    }
    function emojiLoad(out) {
        var iT = out.indexOf("@@TEST@@\n"), iC = out.indexOf("@@CLDR@@\n");
        if (iT < 0 || iC < iT) return;
        var testTxt = out.substring(iT + 9, iC), cldrTxt = out.substring(iC + 9), m, i;
        function unesc(x) { return x.replace(/&quot;/g, "\"").replace(/&apos;/g, "'").replace(/&lt;/g, "<").replace(/&gt;/g, ">").replace(/&amp;/g, "&"); }
        var kw = {}, re = /<annotation cp="([^"]+)"( type="tts")?>([^<]*)<\/annotation>/g;
        while ((m = re.exec(cldrTxt)) !== null) {
            if (m[2]) continue;
            var key = m[1].replace(/\uFE0F/g, "");
            kw[key] = (kw[key] ? kw[key] + " | " : "") + unesc(m[3]);
        }
        var cats = { "Smileys & Emotion": 0, "People & Body": 1, "Animals & Nature": 2, "Food & Drink": 3, "Travel & Places": 4,
                     "Activities": 5, "Objects": 6, "Symbols": 7, "Flags": 8 };
        var cat = -1, list = [], lines = testTxt.split("\n");
        for (i = 0; i < lines.length; i++) {
            var ln = lines[i];
            if (ln.charAt(0) === "#") {
                m = /^# group: (.+)$/.exec(ln);
                if (m) cat = cats[m[1].trim()] !== undefined ? cats[m[1].trim()] : -1;
                continue;
            }
            if (cat < 0) continue;
            m = /^[0-9A-F ]+;\s*(\S+)\s*#\s*(\S+)\s+E\d+(?:\.\d+)?\s+(.+)$/.exec(ln);
            if (!m || m[1] !== "fully-qualified") continue;
            var name = m[3].trim();
            if (name.indexOf("skin tone") >= 0) continue;
            var extra = (kw[m[2].replace(/\uFE0F/g, "")] || "").replace(/ \| /g, " ");
            list.push([m[2], name, extra, cat, (name + " " + extra).toLowerCase()]);
        }
        if (list.length < 800) return;
        root.emojiList = list;
        root.emojiSource = "system";
    }
    function emojiItems(q, cat) {
        var L = root.emojiList, out = [], i;
        q = (q || "").trim().toLowerCase();
        if (q !== "") {
            var hits = [];
            for (i = 0; i < L.length; i++) {
                var p = L[i][4].indexOf(q);
                if (p < 0) continue;
                var nm = L[i][1].toLowerCase();
                hits.push([nm === q ? 0 : (nm.indexOf(q) === 0 ? 1 : ((" " + L[i][2] + " ").indexOf(" " + q + " ") >= 0 ? 2
                           : (nm.indexOf(" " + q) >= 0 ? 3 : (p === 0 ? 4 : 5)))), i]);
            }
            hits.sort(function (a, b) { return a[0] - b[0] || a[1] - b[1]; });
            for (i = 0; i < hits.length && i < 240; i++) out.push(L[hits[i][1]]);
            return out;
        }
        if (cat === 0) {
            for (i = 0; i < emojiRecent.length; i++) if (emojiIndex[emojiRecent[i]]) out.push(emojiIndex[emojiRecent[i]]);
            return out;
        }
        for (i = 0; i < L.length; i++) if (L[i][3] === cat - 1) out.push(L[i]);
        return out;
    }
    function emojiPick(en) {
        if (!en) return;
        var r = [en[0]];
        for (var i = 0; i < emojiRecent.length && r.length < 24; i++) if (emojiRecent[i] !== en[0]) r.push(emojiRecent[i]);
        root.emojiRecent = r;
        Quickshell.execDetached(["sh", "-c", "printf %s \"$1\" | wl-copy", "sh", en[0]]);
        if (clipAutoPaste) pasteSoon();
    }

    // ═════════════ IPC ═════════════
    IpcHandler {
        target: "spotlight"
        function toggle(): void { root.search(); }
        function open(): void { if (!root.spotOpen) root.requestSpot("home"); }
        function close(): void { root.pendingOpen = false; if (root.spotOpen) root.spotRequest++; }
        function clipboard(): void { root.spotOpenMode("clip"); }
        function emoji(): void { root.spotOpenMode("emoji"); }
        function apps(): void { root.spotOpenMode("apps"); }
        function move(dx: int, dy: int): void { root.moveSpotBy(dx, dy); }
        function resetPosition(): void { root.resetSpotPosition(); }
    }

    // ═════════════ UI COMPONENTS (copied from MacShell, unchanged) ═════════════
    component Glyph: Canvas {
        id: gl
        property string kind: ""
        property color color: "white"
        property real level: 3          // speaker / sun intensity 0..3, wifi bars 0..3, battery 0..100
        property bool flag: false       // "disabled" slash for wifi / bluetooth
        property real zoom: 1           // speaker only: scales the drawing about its centre (the bar's speaker is drawn larger)
        width: 18; height: 18
        antialiasing: true
        onKindChanged: requestPaint()
        onColorChanged: requestPaint()
        onLevelChanged: requestPaint()
        onFlagChanged: requestPaint()
        onZoomChanged: requestPaint()
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        onPaint: {
            var ctx = getContext("2d");
            ctx.reset();
            var s = Math.min(width, height) / 18;
            ctx.scale(s, s);
            ctx.strokeStyle = color;
            ctx.fillStyle = color;
            ctx.lineWidth = 1.5;
            ctx.lineCap = "round";
            ctx.lineJoin = "round";
            var PI = Math.PI;
            function circ(x, y, r) { ctx.beginPath(); ctx.arc(x, y, r, 0, PI * 2); }
            function line(x1, y1, x2, y2) { ctx.beginPath(); ctx.moveTo(x1, y1); ctx.lineTo(x2, y2); ctx.stroke(); }
            function poly(p, fill) {
                ctx.beginPath(); ctx.moveTo(p[0], p[1]);
                for (var i = 2; i < p.length; i += 2) ctx.lineTo(p[i], p[i + 1]);
                if (fill) { ctx.closePath(); ctx.fill(); } else ctx.stroke();
            }
            // filled polygon with rounded corners (radius r), used by the media icons
            function rpoly(p, r) {
                var n = p.length / 2;
                ctx.beginPath();
                ctx.moveTo((p[0] + p[2 * (n - 1)]) / 2, (p[1] + p[2 * (n - 1) + 1]) / 2);
                for (var q = 0; q < n; q++) {
                    var x = p[2 * q], y = p[2 * q + 1];
                    var nx = p[2 * ((q + 1) % n)], ny = p[2 * ((q + 1) % n) + 1];
                    ctx.arcTo(x, y, (x + nx) / 2, (y + ny) / 2, r);
                }
                ctx.closePath(); ctx.fill();
            }
            function rrect(x, y, w, h, r) {
                ctx.beginPath(); ctx.moveTo(x + r, y); ctx.lineTo(x + w - r, y); ctx.arcTo(x + w, y, x + w, y + r, r);
                ctx.lineTo(x + w, y + h - r); ctx.arcTo(x + w, y + h, x + w - r, y + h, r);
                ctx.lineTo(x + r, y + h); ctx.arcTo(x, y + h, x, y + h - r, r);
                ctx.lineTo(x, y + r); ctx.arcTo(x, y, x + r, y, r); ctx.closePath();
            }
            // Tahoe-style speaker (speaker.wave.fill): a soft, rounded cone + body, and bold separated sound arcs
            function speaker(lv, slash) {
                ctx.save();
                if (gl.zoom !== 1) { ctx.translate(8.9, 9); ctx.scale(gl.zoom, gl.zoom); ctx.translate(-8.9, -9); }
                rpoly([1.4, 6.6, 4.5, 6.6, 8.3, 3.4, 8.3, 14.6, 4.5, 11.4, 1.4, 11.4], 1.1);
                ctx.lineWidth = 1.7;
                if (slash || lv <= 0) {
                    ctx.beginPath(); ctx.moveTo(11.2, 6.9); ctx.lineTo(15.8, 11.1); ctx.moveTo(15.8, 6.9); ctx.lineTo(11.2, 11.1); ctx.stroke();
                } else {
                    var n = Math.min(2, Math.ceil(lv / 1.5));
                    for (var a = 1; a <= n; a++) {
                        ctx.beginPath(); ctx.arc(7.6, 9, 2.5 + a * 3.1, -0.72, 0.72); ctx.stroke();
                    }
                }
                ctx.lineWidth = 1.5;
                ctx.restore();
            }
            var k = kind, i2;

            if (k === "arch") {
                ctx.translate(0.43, 0);
                ctx.beginPath();
                ctx.moveTo(8.54, 0.45);
                ctx.bezierCurveTo(7.78, 2.32, 7.32, 3.54, 6.48, 5.35);
                ctx.bezierCurveTo(7, 5.9, 7.63, 6.54, 8.67, 7.26);
                ctx.bezierCurveTo(7.56, 6.81, 6.8, 6.35, 6.23, 5.87);
                ctx.bezierCurveTo(5.15, 8.13, 3.45, 11.35, 0, 17.55);
                ctx.bezierCurveTo(2.71, 15.98, 4.81, 15.02, 6.77, 14.65);
                ctx.lineTo(6.64, 13.49);
                ctx.lineTo(6.64, 13.4);
                ctx.bezierCurveTo(6.68, 11.67, 7.59, 10.33, 8.66, 10.42);
                ctx.bezierCurveTo(9.72, 10.51, 10.56, 12, 10.51, 13.73);
                ctx.lineTo(10.4, 14.66);
                ctx.bezierCurveTo(12.34, 15.04, 14.44, 16, 17.13, 17.55);
                ctx.bezierCurveTo(16.6, 16.58, 16.12, 15.71, 15.67, 14.88);
                ctx.bezierCurveTo(14.96, 14.33, 14.22, 13.61, 12.75, 12.86);
                ctx.bezierCurveTo(13.77, 13.13, 14.51, 13.44, 15.08, 13.78);
                ctx.bezierCurveTo(10.24, 6.35, 9.4, 3.82, 8.54, 0.45);
                ctx.closePath();
                ctx.fill();
            } else if (k === "wifi") {
                // Filled fan: a wedge (the dot) and two bold arcs above it, flat sharp ends with a very slight rounding
                var wcx = 9, wcy = 15, a0 = -PI * 0.75, a1 = -PI * 0.25;
                var wr = [[0, 3.6], [5.6, 7.7], [9.7, 11.8]];      // [inner, outer] radius per bar, bottom to top
                for (i2 = 0; i2 < 3; i2++) {
                    ctx.globalAlpha = (i2 >= level) ? 0.3 : 1;
                    ctx.beginPath();
                    ctx.arc(wcx, wcy, wr[i2][1], a0, a1, false);
                    if (wr[i2][0] > 0) ctx.arc(wcx, wcy, wr[i2][0], a1, a0, true);
                    else ctx.lineTo(wcx, wcy);
                    ctx.closePath();
                    ctx.fill();
                    ctx.lineWidth = 0.7; ctx.lineJoin = "round"; ctx.lineCap = "round";
                    ctx.stroke();
                }
                ctx.globalAlpha = 1;
                ctx.lineWidth = 1.5;
                if (flag) line(2.5, 2.5, 15.5, 15.5);
            } else if (k === "bluetooth") {
                ctx.lineWidth = 2.1;
                poly([5, 5.5, 13, 12.5, 9, 16, 9, 2, 13, 5.5, 5, 12.5], false);
                ctx.lineWidth = 1.5;
                if (flag) line(2.5, 2.5, 15.5, 15.5);
            } else if (k === "airplane") {
                line(9, 1.8, 9, 16.2);
                poly([2, 10.5, 9, 7, 16, 10.5], false);
                poly([6, 15.5, 9, 13.5, 12, 15.5], false);
            } else if (k === "moon") {
                circ(9, 9, 6.8); ctx.fill();
                ctx.globalCompositeOperation = "destination-out";
                circ(12.2, 6.4, 5.6); ctx.fill();
                ctx.globalCompositeOperation = "source-over";
            } else if (k === "sun") {
                var r = 2.2 + level * 0.5, a = r + 2.2, b = a + 1.2 + level * 0.4;
                circ(9, 9, r); ctx.stroke();
                for (i2 = 0; i2 < 8; i2++) {
                    var ang = i2 * PI / 4;
                    line(9 + Math.cos(ang) * a, 9 + Math.sin(ang) * a, 9 + Math.cos(ang) * b, 9 + Math.sin(ang) * b);
                }
            } else if (k === "nightshift") {
                ctx.beginPath(); ctx.arc(9, 11, 4, PI, PI * 2); ctx.stroke();
                line(2, 11, 16, 11);
                line(5.5, 14.5, 12.5, 14.5);
                line(9, 3.2, 9, 5);
                line(3.6, 5.6, 4.9, 6.9);
                line(14.4, 5.6, 13.1, 6.9);
            } else if (k === "coffee") {
                ctx.beginPath(); ctx.moveTo(3.5, 7.5); ctx.lineTo(12, 7.5); ctx.lineTo(12, 11.5);
                ctx.quadraticCurveTo(12, 15, 7.75, 15); ctx.quadraticCurveTo(3.5, 15, 3.5, 11.5); ctx.closePath(); ctx.stroke();
                ctx.beginPath(); ctx.arc(12.4, 10, 2.2, -PI * 0.5, PI * 0.5); ctx.stroke();
                ctx.beginPath(); ctx.moveTo(6, 2.6); ctx.quadraticCurveTo(7.2, 4, 6, 5.4); ctx.stroke();
                ctx.beginPath(); ctx.moveTo(9.4, 2.6); ctx.quadraticCurveTo(10.6, 4, 9.4, 5.4); ctx.stroke();
            } else if (k === "speaker") {
                speaker(level, false);
            } else if (k === "record") {
                circ(9, 9, 7); ctx.stroke();
                circ(9, 9, 3.7); ctx.fill();
            } else if (k === "stoprec") {
                circ(9, 9, 7); ctx.stroke();
                rrect(5.9, 5.9, 6.2, 6.2, 1.6); ctx.fill();
            } else if (k === "mic") {
                rrect(6.5, 1.8, 5, 8.6, 2.5); ctx.stroke();
                ctx.beginPath(); ctx.arc(9, 8.4, 5, 0.12, PI - 0.12, false); ctx.stroke();
                line(9, 13.4, 9, 16); line(6.2, 16, 11.8, 16);
                if (flag) line(2.5, 2.5, 15.5, 15.5);
            } else if (k === "headphones") {
                ctx.beginPath(); ctx.arc(9, 9.8, 5.9, PI, 0, false); ctx.stroke();
                rrect(2.5, 9.4, 3.3, 5.8, 1.5); ctx.fill();
                rrect(12.2, 9.4, 3.3, 5.8, 1.5); ctx.fill();
            } else if (k === "monitor") {
                rrect(2, 3, 14, 9.4, 1.8); ctx.stroke();
                line(6.4, 15.4, 11.6, 15.4); line(9, 12.4, 9, 15.4);
            } else if (k === "camera") {
                rrect(2, 4.6, 14, 9.6, 2.2); ctx.stroke();
                circ(9, 9.4, 2.7); ctx.stroke();
                line(6.8, 3, 11.2, 3);
            } else if (k === "gamepad") {
                // game controller: rounded body, d-pad, two buttons
                ctx.beginPath();
                ctx.moveTo(5, 5); ctx.lineTo(13, 5);
                ctx.bezierCurveTo(16.4, 5, 17.4, 9.5, 16.6, 12.6); ctx.bezierCurveTo(16.1, 14.4, 14.2, 14.6, 13.1, 13.2);
                ctx.lineTo(11.8, 11.6); ctx.lineTo(6.2, 11.6); ctx.lineTo(4.9, 13.2);
                ctx.bezierCurveTo(3.8, 14.6, 1.9, 14.4, 1.4, 12.6); ctx.bezierCurveTo(0.6, 9.5, 1.6, 5, 5, 5);
                ctx.closePath(); ctx.stroke();
                line(5.3, 7.4, 5.3, 10.2); line(3.9, 8.8, 6.7, 8.8);
                circ(12.4, 8.0, 0.9); ctx.fill();
                circ(14.0, 9.6, 0.9); ctx.fill();
            } else if (k === "ethernet") {
                // Apple's Ethernet symbol: <···>
                ctx.lineWidth = 2.1;
                poly([5.2, 4.6, 1.6, 9, 5.2, 13.4], false);
                poly([12.8, 4.6, 16.4, 9, 12.8, 13.4], false);
                ctx.lineWidth = 1.5;
                circ(6.5, 9, 1.4); ctx.fill();
                circ(9, 9, 1.4); ctx.fill();
                circ(11.5, 9, 1.4); ctx.fill();
            } else if (k === "play") {
                rpoly([5, 3.2, 15, 9, 5, 14.8], 0.8);
            } else if (k === "pause") {
                rrect(4.2, 3.4, 3.4, 11.2, 0.7); ctx.fill();
                rrect(10.4, 3.4, 3.4, 11.2, 0.7); ctx.fill();
            } else if (k === "next") {
                rpoly([1.8, 4, 8.6, 9, 1.8, 14], 0.6);
                rpoly([9.4, 4, 16.2, 9, 9.4, 14], 0.6);
            } else if (k === "prev") {
                rpoly([16.2, 4, 9.4, 9, 16.2, 14], 0.6);
                rpoly([8.6, 4, 1.8, 9, 8.6, 14], 0.6);
            } else if (k === "note") {
                line(7, 12.5, 7, 3.5); line(7, 3.5, 14, 2.2); line(14, 2.2, 14, 11);
                circ(5.2, 13, 2); ctx.fill();
                circ(12.2, 11.6, 2); ctx.fill();
            } else if (k === "search") {
                ctx.lineWidth = 2.1;
                circ(7.6, 7.6, 4.8); ctx.stroke();
                line(11.2, 11.2, 15.4, 15.4);
                ctx.lineWidth = 1.5;
            } else if (k === "cc") {
                // two switches, as in the Tahoe menu bar: top = outline with a big knob on the left,
                // bottom = solid pill with a darker, see-through knob on the right
                ctx.lineWidth = 1.3;
                rrect(1.55, 1.55, 14.9, 5.5, 2.75); ctx.stroke();
                circ(4.5, 4.3, 1.95); ctx.fill();
                rrect(0.9, 10.3, 16.2, 6.8, 3.4); ctx.fill();
                ctx.globalCompositeOperation = "destination-out";
                ctx.fillStyle = "rgba(0,0,0,0.78)";
                circ(13.5, 13.7, 2.3); ctx.fill();
                ctx.globalCompositeOperation = "source-over";
                ctx.fillStyle = color;
                ctx.lineWidth = 1.5;
            } else if (k === "volume") {
                speaker(3, false);
            } else if (k === "bolt") {
                poly([10, 1.5, 4.5, 10, 8.4, 10, 7.6, 16.5, 13.5, 7.6, 9.6, 7.6], true);
            } else if (k === "appstore") {
                ctx.lineWidth = 2.3;
                line(10.0, 2.56, 5.5, 11.56);                       // left leg
                ctx.lineWidth = 1.9;
                line(1.74, 11.56, 15.78, 11.56);                    // bar
                ctx.lineWidth = 1.7;
                line(4.0, 13.47, 3.07, 15.34);                      // foot (detached below the bar)
                // the right leg cuts a thin gap on its left side through the bar and the left leg, below where the legs cross
                ctx.save();
                ctx.beginPath(); ctx.rect(0, 5.6, 18, 13); ctx.clip();
                ctx.globalCompositeOperation = "destination-out";
                ctx.lineWidth = 2.3;
                line(6.9, 2.56, 13.02, 15.34);
                ctx.restore();
                ctx.lineWidth = 2.3;
                line(7.5, 2.56, 13.62, 15.34);                      // right leg
                ctx.lineWidth = 1.5;
            } else if (k === "folder") {
                ctx.beginPath();
                ctx.moveTo(2.2, 13);
                ctx.lineTo(2.2, 5.6);
                ctx.arcTo(2.2, 3.8, 4, 3.8, 1.8);
                ctx.lineTo(6.6, 3.8);
                ctx.lineTo(8.2, 5.8);
                ctx.lineTo(14, 5.8);
                ctx.arcTo(15.8, 5.8, 15.8, 7.6, 1.8);
                ctx.lineTo(15.8, 13);
                ctx.arcTo(15.8, 15.2, 13.6, 15.2, 2.2);
                ctx.lineTo(4.4, 15.2);
                ctx.arcTo(2.2, 15.2, 2.2, 13, 2.2);
                ctx.closePath(); ctx.stroke();
            } else if (k === "layers") {
                ctx.beginPath(); ctx.moveTo(9, 2.4); ctx.lineTo(15.6, 5.8); ctx.lineTo(9, 9.2); ctx.lineTo(2.4, 5.8); ctx.closePath(); ctx.stroke();
                poly([2.4, 9.2, 9, 12.6, 15.6, 9.2], false);
                poly([2.4, 12.4, 9, 15.8, 15.6, 12.4], false);
            } else if (k === "clipboard") {
                rrect(3.6, 3.4, 10.8, 12.6, 2); ctx.stroke();
                rrect(6.4, 1.9, 5.2, 3.4, 1.2); ctx.stroke();
                line(6.4, 9, 11.6, 9);
                line(6.4, 12, 10, 12);
            } else if (k === "smile") {
                circ(9, 9, 6.6); ctx.stroke();
                circ(6.7, 7.5, 0.95); ctx.fill();
                circ(11.3, 7.5, 0.95); ctx.fill();
                ctx.beginPath(); ctx.arc(9, 9.2, 3.7, 0.25, PI - 0.25, false); ctx.stroke();
            } else if (k === "doc") {
                ctx.beginPath(); ctx.moveTo(4.6, 2.2); ctx.lineTo(10.2, 2.2); ctx.lineTo(13.8, 5.8); ctx.lineTo(13.8, 15.8); ctx.lineTo(4.6, 15.8); ctx.closePath(); ctx.stroke();
                poly([10.2, 2.2, 10.2, 5.8, 13.8, 5.8], false);
                line(6.8, 9.6, 11.6, 9.6);
                line(6.8, 12.4, 11.6, 12.4);
            } else if (k === "link") {
                ctx.save(); ctx.translate(9, 9); ctx.rotate(-PI / 4);
                rrect(-7.2, -2.7, 8.2, 5.4, 2.7); ctx.stroke();
                rrect(-1, -2.7, 8.2, 5.4, 2.7); ctx.stroke();
                ctx.restore();
            } else if (k === "photo") {
                rrect(2.4, 3.4, 13.2, 11.2, 2.2); ctx.stroke();
                circ(6.4, 7.4, 1.3); ctx.fill();
                poly([3.2, 13.4, 7.6, 9.4, 10.4, 12, 12.4, 10.2, 14.8, 13.4], false);
            } else if (k === "return") {
                poly([14.5, 4, 14.5, 10, 4.5, 10], false);
                poly([7.5, 7, 4.5, 10, 7.5, 13], false);
            } else if (k === "dots") {
                circ(3.6, 9, 1.35); ctx.fill();
                circ(9, 9, 1.35); ctx.fill();
                circ(14.4, 9, 1.35); ctx.fill();
            } else if (k === "lock") {
                rrect(3.6, 8, 10.8, 7.8, 2); ctx.stroke();
                ctx.beginPath(); ctx.moveTo(6, 8); ctx.lineTo(6, 6); ctx.arc(9, 6, 3, PI, 0, false); ctx.lineTo(12, 8); ctx.stroke();
            } else if (k === "power") {
                ctx.beginPath(); ctx.arc(9, 9.6, 6, -PI / 2 + 0.65, -PI / 2 - 0.65 + PI * 2, false); ctx.stroke();
                line(9, 2.2, 9, 8.4);
            } else if (k === "restart") {
                ctx.beginPath(); ctx.arc(9, 9, 5.8, -1.0, 4.4, false); ctx.stroke();
                poly([9.7, 2.7, 6.6, 1.6, 7.8, 5.4], true);
            } else if (k === "logout") {
                poly([9, 3, 3.5, 3, 3.5, 15, 9, 15], false);
                line(7.5, 9, 15.5, 9);
                poly([12.5, 6, 15.5, 9, 12.5, 12], false);
            } else if (k === "contrast") {
                circ(9, 9, 6.5); ctx.stroke();
                ctx.beginPath(); ctx.arc(9, 9, 6.5, -PI / 2, PI / 2, false); ctx.closePath(); ctx.fill();
            } else if (k === "check") {
                poly([3.5, 9.5, 7.5, 13.5, 14.5, 4.5], false);
            } else if (k === "chevL") {
                poly([11, 3.5, 5.5, 9, 11, 14.5], false);
            } else if (k === "chevR") {
                poly([7, 3.5, 12.5, 9, 7, 14.5], false);
            } else if (k === "airplay") {          // AirPlay Audio: two open rings with a little triangle under them
                ctx.lineWidth = 1.6;
                ctx.beginPath(); ctx.arc(9, 8.1, 7.1, PI * 0.80, PI * 2.20, false); ctx.stroke();
                ctx.beginPath(); ctx.arc(9, 8.1, 3.9, PI * 0.72, PI * 2.28, false); ctx.stroke();
                circ(9, 8.1, 1.15); ctx.fill();
                rpoly([9, 11.3, 13.6, 16.8, 4.4, 16.8], 0.8);
                ctx.lineWidth = 1.5;
            } else if (k === "bell") {
                ctx.beginPath(); ctx.moveTo(3.4, 12.9);
                ctx.bezierCurveTo(4.6, 11.8, 5.0, 10.6, 5.0, 8.2);
                ctx.bezierCurveTo(5.0, 5.6, 6.8, 3.9, 9.0, 3.9);
                ctx.bezierCurveTo(11.2, 3.9, 13.0, 5.6, 13.0, 8.2);
                ctx.bezierCurveTo(13.0, 10.6, 13.4, 11.8, 14.6, 12.9);
                ctx.closePath(); ctx.fill(); ctx.lineWidth = 1.2; ctx.stroke();
                line(9, 2.2, 9, 3.9);
                ctx.lineWidth = 2;
                ctx.beginPath(); ctx.arc(9, 14.3, 1.7, 0.25, PI - 0.25); ctx.stroke();
                ctx.lineWidth = 1.5;
            } else if (k === "close") {
                line(5, 5, 13, 13); line(13, 5, 5, 13);
            } else if (k === "gear") {
                circ(9, 9, 2.6); ctx.stroke();
                for (i2 = 0; i2 < 8; i2++) {
                    var g2 = i2 * PI / 4;
                    line(9 + Math.cos(g2) * 5.6, 9 + Math.sin(g2) * 5.6, 9 + Math.cos(g2) * 7.6, 9 + Math.sin(g2) * 7.6);
                }
                circ(9, 9, 5.6); ctx.stroke();
            } else if (k.indexOf("m_") === 0) {
                // ── Apple-menu icons (drawn after the macOS ones; 18x18 grid, 1.5 px strokes) ──
                ctx.lineWidth = 1.4;
                var ell = function (cx, cy, rx, ry, fill) {
                    ctx.save(); ctx.translate(cx, cy); ctx.scale(rx, ry); ctx.beginPath(); ctx.arc(0, 0, 1, 0, PI * 2); ctx.restore();
                    if (fill) ctx.fill(); else ctx.stroke();
                };
                if (k === "m_about") {                       // Linux penguin (Tux), outline
                    ell(9, 9.2, 4.6, 6.6, false);
                    ctx.lineWidth = 1.1; ell(9, 11.6, 2.7, 3.5, false); ctx.lineWidth = 1.4;
                    circ(7.5, 6.2, 0.85); ctx.fill(); circ(10.5, 6.2, 0.85); ctx.fill();
                    poly([7.7, 7.6, 10.3, 7.6, 9, 9.1], true);
                    ell(6.1, 16.3, 2.1, 0.95, true); ell(11.9, 16.3, 2.1, 0.95, true);
                    line(4.5, 10, 3.1, 13.6); line(13.5, 10, 14.9, 13.6);
                } else if (k === "m_settings") {             // System Settings: ring with a half-disc
                    circ(9, 9, 6.7); ctx.stroke();
                    ctx.beginPath(); ctx.arc(9, 9, 3.2, -PI / 2, PI / 2, false); ctx.closePath(); ctx.fill();
                    line(9, 5.6, 9, 12.4);
                } else if (k === "m_sleep") {                // Sleep: ring, lower half filled
                    circ(9, 9, 6.7); ctx.stroke();
                    ctx.beginPath(); ctx.arc(9, 9, 6.7, 0, PI, false); ctx.closePath(); ctx.fill();
                } else if (k === "m_restart") {              // Restart: left-pointing triangle
                    ctx.lineWidth = 1.5;
                    poly([12.6, 3.6, 4.6, 9, 12.6, 14.4, 12.6, 3.6], false);
                } else if (k === "m_power") {                // Shut Down
                    ctx.beginPath(); ctx.arc(9, 9.6, 5.8, -PI / 2 + 0.7, -PI / 2 - 0.7 + PI * 2, false); ctx.stroke();
                    line(9, 2.6, 9, 8.4);
                } else if (k === "m_lock") {                 // Lock Screen: padlock
                    rrect(4, 8, 10, 7.6, 1.8); ctx.stroke();
                    ctx.beginPath(); ctx.moveTo(6.4, 8); ctx.lineTo(6.4, 6.4); ctx.arc(9, 6.4, 2.6, PI, 0, false); ctx.lineTo(11.6, 8); ctx.stroke();
                    circ(9, 11.8, 1.1); ctx.fill();
                } else if (k === "m_logout") {               // Log Out: ring with a person
                    circ(9, 9, 6.7); ctx.stroke();
                    circ(9, 7.2, 1.9); ctx.fill();
                    ctx.beginPath(); ctx.arc(9, 14.4, 4.2, PI * 1.22, PI * 1.78, false); ctx.stroke();
                }
            }
        }
    }

    component GlassCtx: QtObject {
        property var src: null                          // the ShaderEffectSource holding the backdrop
        property rect srcRect: Qt.rect(0, 0, 1, 1)      // where that texture sits, in `frame` coordinates
        property Item frame: null                       // coordinate space of srcRect (the popover layer)
        property bool liquid: false
        property url shaderUrl: ""
        property bool dark: true
        property real tint: 0.4
        property real veil: 0               // >0: a Dock-label style dark layer over the glass (0..1 strength), for dark mode
        property real lightVeil: 1.0        // light mode: strength of the frosted-white layer over the glass (0 = none)
        property real strength: 1.0
        property real blur: 5               // base backdrop blur radius, px (settings slider)
        property real blurMul: 1.0          // scales the backdrop blur radius of every slab in this context
        property real liquidMul: 1.0        // scales refraction / dispersion / magnify of every slab in this context
        property real magnifyMul: 1.0       // 0 = no vertical lens across the whole slab: what is behind lines up exactly with the real screen
        property real paneOpacity: 1.0      // <1 lets the compositor blur show through the shader pane
        property real rim: 0.45
        property real rimTint: 0            // 1 = rim + border line take a brighter shade of the glass's own local colour
        property real ringW: 0              // width (px) of the thin border line along the edge, 0 = none
        property color borderTint: "#8A9AB5"   // wallpaper's dominant colour, for the MenuBorder drawn over each slab
        property real borderAmount: 1          // strength of that MenuBorder
        property bool whiteEdge: true       // the light inner ring of the non-liquid pane (off for Spotlight: dark outline only)
        property real grain: 0.03
        property bool debug: false
        signal failed()
    }

    component GGlass: Item {
        id: gg
        required property var gx
        property real cornerR: 22
        property real thickness: 24
        property real strengthMul: 1.0
        property real tintMul: 1.0
        property real shadowAmt: 0.5
        property real flatInner: 0          // 1 = drop the darker inner edge shading (needs the rebuilt liquidglass shader)
        readonly property real pad: 10

        // position inside the popover layer; reads every ancestor's x/y so it re-evaluates when anything moves
        function framePos() {
            var px = 0, py = 0, it = gg;
            while (it && it !== gx.frame) { px += it.x; py += it.y; it = it.parent; }
            return Qt.point(px, py);
        }
        readonly property point fp: framePos()

        Rectangle {
            visible: !gg.gx.liquid
            anchors.fill: parent
            radius: gg.cornerR
            // identical to the Dock's "Normal Blur" pane: a translucent tint over the compositor blur
            color: gg.gx.dark ? Qt.rgba(0.10, 0.10, 0.11, gg.gx.tint) : Qt.rgba(1, 1, 1, gg.gx.tint * 0.55)
            border.width: 1
            border.color: gg.gx.dark ? Qt.rgba(0, 0, 0, 0.45) : Qt.rgba(0, 0, 0, 0.12)
            Rectangle {
                anchors.fill: parent
                visible: gg.gx.whiteEdge
                anchors.margins: 1
                radius: parent.radius - 1
                color: "transparent"
                border.width: 1
                border.color: gg.gx.dark ? Qt.rgba(1, 1, 1, 0.22) : Qt.rgba(1, 1, 1, 0.45)
            }
        }
        Loader {
            anchors.fill: parent
            active: gg.gx.liquid && gg.gx.src !== null && gg.visible
            sourceComponent: Item {
                ShaderEffect {
                    x: -gg.pad; y: -gg.pad
                    width: gg.width + 2 * gg.pad
                    height: gg.height + 2 * gg.pad
                    fragmentShader: gg.gx.shaderUrl
                    onStatusChanged: if (status === ShaderEffect.Error) gg.gx.failed()
                    opacity: gg.gx.paneOpacity
                    property variant src: gg.gx.src
                    property vector2d itemSize: Qt.vector2d(width, height)
                    property vector2d glassSize: Qt.vector2d(gg.width, gg.height)
                    property vector2d srcSize: Qt.vector2d(gg.gx.srcRect.width, gg.gx.srcRect.height)
                    property vector2d srcOffset: Qt.vector2d(gg.fp.x - gg.pad - gg.gx.srcRect.x,
                                                             gg.fp.y - gg.pad - gg.gx.srcRect.y)
                    property real pad: gg.pad
                    property real radius: gg.cornerR
                    property real bezel: Math.min(gg.height * 0.36, 26)
                    property real thickness: gg.thickness * gg.gx.strength * gg.strengthMul * gg.gx.liquidMul * 1.6
                    property real dispersion: 0.06 * gg.gx.strength * gg.strengthMul * gg.gx.liquidMul * 1.3
                    property real magnify: 0.05 * gg.gx.strength * gg.strengthMul * gg.gx.liquidMul * gg.gx.magnifyMul * 1.6
                    property real rim: gg.gx.rim
                    property real grain: gg.gx.grain * 0.2
                    property real blurPx: 1.5
                    property real tintMix: gg.gx.tint * 0.55 * gg.tintMul
                    property real saturation: 1.25
                    property real dark: gg.gx.dark ? 1 : 0
                    property real debug: gg.gx.debug ? 1 : 0
                    property real shadowAmt: gg.shadowAmt
                    property real flatInner: gg.flatInner
                    property real rimTint: gg.gx.rimTint
                    property real ringW: gg.gx.ringW
                }
            }
        }
        // light mode: a soft frosted-white layer (brighter at the top, like a lit pane) so dark text stays readable on any backdrop
        Rectangle {
            visible: !gg.gx.dark && gg.gx.lightVeil > 0.001
            anchors.fill: parent
            radius: gg.cornerR
            gradient: Gradient {
                GradientStop { position: 0.0; color: Qt.rgba(1, 1, 1, Math.min(1, 0.40 * gg.gx.lightVeil)) }
                GradientStop { position: 1.0; color: Qt.rgba(0.96, 0.96, 0.98, Math.min(1, 0.30 * gg.gx.lightVeil)) }
            }
            border.width: 1
            border.color: Qt.rgba(1, 1, 1, 0.55)
        }
        // dark mode: the same deep, even dark tint the Dock's labels / right-click menu have
        Rectangle {
            visible: gg.gx.veil > 0.001
            anchors.fill: parent
            radius: gg.cornerR
            gradient: Gradient {
                GradientStop { position: 0.0; color: Qt.rgba(56 / 255, 56 / 255, 62 / 255, Math.min(1, 0.50 * gg.gx.veil)) }
                GradientStop { position: 1.0; color: Qt.rgba(30 / 255, 30 / 255, 34 / 255, Math.min(1, 0.58 * gg.gx.veil)) }
            }
        }
    }

    component CCBtn: Item {
        id: b
        required property var t
        required property var gx
        property string kind: ""
        property bool on: false
        property real level: 3
        property bool flag: false
        property string onTint: ""
        property real d: 40
        property real shadow: 0
        signal clicked()
        property bool bounce: false
        property bool glass: true       // false: a flat circle instead of a Liquid Glass disc
        property bool matchMenuBorder: false // use the same outline primitive as Spotlight's search pill
        property bool plain: false      // icon only: no glass disc and no click area of its own (the tile is the button)
        property bool bare: false       // icon only but still clickable: no glass disc, no border, no background fill
        readonly property bool inWide: plain && parent && parent.width > 110     // icon on a wide (two-cell) tile
        // icon on a small (one-cell) tile = a "circle button": a little smaller circle with a bigger icon
        readonly property bool circleBtn: plain && parent && parent.width <= 110
        width: circleBtn ? 21 : d; height: width
        scale: (bounce && bma.pressed) ? 0.88 : 1
        Behavior on scale { NumberAnimation { duration: 230; easing.type: Easing.OutBack; easing.overshoot: 3.2 } }
        GGlass { visible: !b.plain && !b.bare && b.glass; anchors.fill: parent; gx: b.gx; cornerR: b.d / 2; thickness: 14; strengthMul: 0.6; shadowAmt: 0; flatInner: 1 }
        CornerBorder { visible: !b.plain && !b.bare && b.glass && !b.matchMenuBorder; z: 2; anchors.fill: parent; cornerR: b.d / 2; dark: b.gx.dark; tint: b.gx.borderTint; amount: b.gx.borderAmount; lineW: 0.8 }
        MenuBorder { visible: !b.plain && !b.bare && b.glass && b.matchMenuBorder; z: 2; anchors.fill: parent; cornerR: b.d / 2; dark: root.panelDarkMode; tint: root.menuBorderColor; amount: 1 }
        Rectangle {
            visible: !b.bare
            anchors.fill: parent
            radius: b.width / 2
            // enabled: solid white fill (the icon carries the accent colour); off: grey circle only on wide tiles
            color: b.on ? "white"
                        : (b.plain ? (b.inWide ? (b.t.dark ? Qt.rgba(1, 1, 1, 0.16) : Qt.rgba(0, 0, 0, 0.14))      // wide tile: grey circle while off
                                               : Qt.rgba(1, 1, 1, 0))                                                 // small tile: none
                                   : (!b.glass ? (b.t.dark ? Qt.rgba(1, 1, 1, bma.containsMouse ? 0.22 : 0.16) : Qt.rgba(0, 0, 0, bma.containsMouse ? 0.18 : 0.14))   // flat, no glass
                                               : (bma.containsMouse ? (b.t.dark ? Qt.rgba(1, 1, 1, 0.04) : Qt.rgba(1, 1, 1, 0.09)) : Qt.rgba(1, 1, 1, 0))))
            Behavior on color { ColorAnimation { duration: 320; easing.type: Easing.OutCubic } }
        }
        // state flip: the icon dips, turns a touch and springs back (motion), while the fill fades
        property real pop: 0
        onOnChanged: popAnim.restart()
        SequentialAnimation {
            id: popAnim
            NumberAnimation { target: b; property: "pop"; to: 1; duration: 120; easing.type: Easing.OutCubic }
            NumberAnimation { target: b; property: "pop"; to: 0; duration: 420; easing.type: Easing.OutQuint }
        }
        Glyph {
            scale: 1 - 0.22 * b.pop
            rotation: (b.on ? -14 : 14) * b.pop
            anchors.centerIn: parent
            width: b.circleBtn ? 23 : b.width * 0.46; height: width
            kind: b.kind; level: b.level; flag: b.flag
            color: b.on ? (b.onTint !== "" ? Qt.color(b.onTint) : b.t.accent) : b.t.fg
            Behavior on color { ColorAnimation { duration: 320; easing.type: Easing.OutCubic } }
        }
        MouseArea { id: bma; anchors.fill: parent; enabled: !b.plain; hoverEnabled: true; onClicked: b.clicked() }
    }

    // ═════════════ PER-SCREEN SPOTLIGHT LAYER ═════════════
    Variants {
        model: Quickshell.screens

        PanelWindow {
            id: spotWin
            required property var modelData
            screen: modelData
            anchors { left: true; right: true; top: true; bottom: true }
            color: "transparent"
            exclusionMode: ExclusionMode.Ignore
            visible: root.spotlightEnabled && openish && root.spotScreen === modelData.name
            readonly property bool openish: ui.pop === "spot" || spot.vis > 0
            onOpenishChanged: if (!openish) spotWin.glassGo = false
            property bool glassGo: false
            Timer { interval: 420; running: spotWin.openish && !spotWin.glassGo; onTriggered: spotWin.glassGo = true }

            // Only the Spotlight panel itself takes pointer input: clicks outside it
            // pass through to the windows underneath instead of closing Spotlight.
            mask: Region {
                x: spotWin.openish ? Math.round(spot.x + spot.width * (1 - spot.uiS) / 2 - 12) : 0
                y: spotWin.openish ? Math.round(spot.y + spot.height * (1 - spot.uiS) / 2 - 12) : 0
                width: spotWin.openish ? Math.round(spot.width * spot.uiS + 24) : 0
                height: spotWin.openish ? Math.round(spot.height * spot.uiS + 24) : 0
            }

            WlrLayershell.namespace: "spotlight"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: ui.pop === "spot" ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

            Item {
                id: spotRoot
                anchors.fill: parent

                // ── still frame of the desktop, captured before the layer was mapped ──
                Item {
                    id: bgItem
                    width: spotRoot.width; height: spotRoot.height
                    opacity: 0
                    Rectangle {
                        anchors.fill: parent
                        gradient: Gradient {
                            GradientStop { position: 0.0; color: "#23262e" }
                            GradientStop { position: 0.55; color: "#2e2436" }
                            GradientStop { position: 1.0; color: "#111318" }
                        }
                    }
                    Image {
                        anchors.fill: parent
                        source: (root.backdropScreen === spotWin.modelData.name && root.backdropPath !== "") ? "file://" + root.backdropPath : ""
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        cache: false
                        smooth: true
                    }
                }

                // a clipboard entry being dragged out of Spotlight
                Item {
                    id: clipGhost
                    z: 50
                    property var en: null
                    property real px: 0
                    property real py: 0
                    property real zoom: 1
                    property real wob: 0
                    property real homeX: 0
                    property real homeY: 0
                    visible: en !== null
                    width: 220; height: en && en.kind === "image" ? 150 : 64
                    x: px - width / 2; y: py - height / 2
                    scale: zoom; rotation: wob
                    function start(e) { en = e; zoom = 1.06; opacity = 1; homeX = px; homeY = py; wiggleClip.restart(); }
                    function drop(out) {
                        wiggleClip.stop();
                        if (out) { clipLaunch.restart(); }
                        else { clipBack.restart(); }
                    }
                    Rectangle {
                        anchors.fill: parent; radius: 14
                        color: root.panelDarkMode ? Qt.rgba(0.16, 0.16, 0.18, 0.92) : Qt.rgba(0.97, 0.97, 0.98, 0.95)
                        border.width: 1; border.color: Qt.rgba(1, 1, 1, 0.18)
                    }
                    Image {
                        visible: clipGhost.en && clipGhost.en.kind === "image"
                        anchors.fill: parent; anchors.margins: 6
                        source: clipGhost.en && clipGhost.en.thumb ? clipGhost.en.thumb : ""
                        fillMode: Image.PreserveAspectCrop; asynchronous: true
                    }
                    Text {
                        visible: !(clipGhost.en && clipGhost.en.kind === "image")
                        anchors.fill: parent; anchors.margins: 12
                        text: clipGhost.en ? clipGhost.en.text : ""
                        wrapMode: Text.Wrap; elide: Text.ElideRight; maximumLineCount: 2
                        color: root.panelTextWhite ? "white" : "#1d1d1f"; font.family: root.fontForWeight(Font.Normal, root.fontFamily); font.pixelSize: 13
                    }
                    SequentialAnimation {
                        id: wiggleClip; loops: Animation.Infinite
                        NumberAnimation { target: clipGhost; property: "wob"; to: 3; duration: 90; easing.type: Easing.InOutSine }
                        NumberAnimation { target: clipGhost; property: "wob"; to: -3; duration: 180; easing.type: Easing.InOutSine }
                        NumberAnimation { target: clipGhost; property: "wob"; to: 0; duration: 90; easing.type: Easing.InOutSine }
                    }
                    SequentialAnimation {
                        id: clipLaunch
                        ParallelAnimation {
                            NumberAnimation { target: clipGhost; property: "zoom"; to: 2.2; duration: 460; easing.type: Easing.OutQuint }
                            NumberAnimation { target: clipGhost; property: "opacity"; to: 0; duration: 460; easing.type: Easing.OutCubic }
                            NumberAnimation { target: clipGhost; property: "wob"; to: 0; duration: 200 }
                        }
                        ScriptAction { script: { var e = clipGhost.en; clipGhost.en = null; ui.pop = ""; if (e) root.clipOpen(e); } }
                    }
                    SequentialAnimation {
                        id: clipBack
                        ParallelAnimation {
                            NumberAnimation { target: clipGhost; property: "px"; to: clipGhost.homeX; duration: 380; easing.type: Easing.OutQuint }
                            NumberAnimation { target: clipGhost; property: "py"; to: clipGhost.homeY; duration: 380; easing.type: Easing.OutQuint }
                            NumberAnimation { target: clipGhost; property: "wob"; to: 0; duration: 200 }
                            NumberAnimation { target: clipGhost; property: "opacity"; to: 0; duration: 380; easing.type: Easing.InCubic }
                        }
                        ScriptAction { script: clipGhost.en = null }
                    }
                }

                // Clicking outside Spotlight no longer dismisses it: pointer input outside
                // the panel is excluded from the layer mask, so clicks reach other windows.

                // ── backdrop capture + blur for Spotlight's glass ──
                readonly property rect spCapLocal: Qt.rect(spot.x - 128, spot.y - 128, spot.width + 256, 684)
                ShaderEffectSource {
                    id: spSrc
                    sourceItem: bgItem
                    hideSource: true
                    live: true
                    visible: false
                    sourceRect: spotRoot.spCapLocal
                }
                MultiEffect {
                    id: spBlurFx
                    source: spSrc
                    width: spSrc.sourceRect.width; height: spSrc.sourceRect.height
                    blurEnabled: true
                    blurMax: 64
                    blur: Math.min(1.0, (spg.blur * spg.blurMul) * 1.4 / 64.0)
                    autoPaddingEnabled: false
                    visible: false
                }
                ShaderEffectSource {
                    id: spBlur
                    sourceItem: spBlurFx
                    live: true
                    mipmap: true
                    visible: false
                }
                GlassCtx {
                    id: spg
                    src: spBlur
                    srcRect: spotRoot.spCapLocal
                    frame: spotRoot
                    liquid: root.liquidActive
                    shaderUrl: root.glassShaderUrl
                    dark: root.panelDarkMode
                    veil: root.panelDarkMode ? 0.6 : 0
                    tint: root.glassOpacity
                    strength: root.glassLiquid * 0.6
                    rim: root.glassRim * 0.35
                    rimTint: 1
                    ringW: 0.35
                    whiteEdge: false
                    grain: root.glassGrain
                    blur: 15
                    blurMul: 7.0
                    debug: root.glassDebug
                    onFailed: root.glassState = "failed"
                }

                // ═════════ Spotlight (Liquid Glass) ═════════
                Item {
                    id: spot
                    z: 10
                    width: 640
                    readonly property var curPanel: ui.spMode === "apps" ? appsPanel : (ui.spMode === "clip" ? clipPanel : emojiPanel)
                    height: ui.spFull ? curPanel.height : (resPanel.visible ? resPanel.y + resPanel.height : spRow.height)
                    x: Math.round((spotRoot.width - width) / 2 + root.clampSpotOffsetX(root.spotOffsetX, spotRoot.width) / root.barPopupScale)
                    // the search pill sits a little above the vertical centre of the screen (0.4 of the height; 0.5 = dead centre); the Applications panel centres itself instead
                    y: Math.round(spotRoot.height * 0.4 - (ui.spFull ? curPanel.height / 2 : 24) + root.spotOffsetY / root.barPopupScale)
                    Behavior on y { enabled: spot.vis > 0.99 && !root.spotDragging; NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
                    // Alt + drag anywhere on the panel moves it (plain drag works on the search icon below)
                    DragHandler {
                        id: spotAltDrag
                        target: null
                        acceptedButtons: Qt.LeftButton
                        acceptedModifiers: Qt.AltModifier
                        enabled: ui.pop === "spot"
                        property real pressX: 0
                        property real pressY: 0
                        property int startOffX: 0
                        property int startOffY: 0
                        onActiveChanged: {
                            if (active) {
                                pressX = centroid.scenePressPosition.x;
                                pressY = centroid.scenePressPosition.y;
                                startOffX = root.spotOffsetX;
                                startOffY = root.spotOffsetY;
                                root.spotDragging = true;
                                // apply the movement that happened before the drag threshold was crossed
                                root.applySpotDrag(startOffX, startOffY,
                                    centroid.scenePosition.x - pressX, centroid.scenePosition.y - pressY,
                                    spotRoot.width);
                            } else {
                                root.spotDragging = false;
                            }
                        }
                        onTranslationChanged: {
                            if (!active) return;
                            var dx = centroid.scenePosition.x - pressX;
                            var dy = centroid.scenePosition.y - pressY;
                            root.applySpotDrag(startOffX, startOffY, dx, dy, spotRoot.width);
                        }
                    }
                    // opens with a springy pop; dismiss: quick fade + shrink
                    property real vis: 0
                    // fully closed (fade finished, not reopening): reset to the home layout
                    onVisChanged: if (vis <= 0.001 && ui.pop !== "spot") ui.spResetClosed()
                    opacity: vis
                    visible: vis > 0.001
                    readonly property real uiS: root.barPopupScale      // Settings → Menu Bar → UI scale
                    scale: uiS * (ui.spCalm ? 0.98 : 0.97)
                    transformOrigin: Item.Center
                    states: State {
                        name: "open"
                        when: ui.pop === "spot"
                        PropertyChanges { target: spot; vis: 1; scale: spot.uiS }
                    }
                    transitions: [
                        Transition {
                            from: ""; to: "open"
                            ParallelAnimation {
                                // opening: 220 ms OutCubic, opacity 0 -> 1 and scale 0.97 -> 1 (no bounce: the surface is revealed, it doesn't fly in)
                                NumberAnimation { property: "vis"; duration: root.reduceMotion ? 0 : 220; easing.type: Easing.OutCubic }
                                NumberAnimation { property: "scale"; duration: root.reduceMotion ? 0 : 220; easing.type: Easing.OutCubic }
                            }
                        },
                        Transition {
                            from: "open"; to: ""
                            ParallelAnimation {
                                // closing: faster than opening (160 ms InCubic), opacity 1 -> 0 and scale 1 -> 0.98
                                NumberAnimation { property: "vis"; duration: root.reduceMotion ? 0 : 160; easing.type: Easing.InCubic }
                                NumberAnimation { property: "scale"; to: spot.uiS * 0.98; duration: root.reduceMotion ? 0 : 160; easing.type: Easing.InCubic }
                            }
                        }
                    ]

                    // results are showing under the search field: the field melts into the results card (no buttons, no own border)
                    readonly property bool joined: !ui.spFull && resPanel.items.length > 0
                    Timer { id: spHoverClear; interval: 350; onTriggered: ui.spHoverLabel = "" }
                    Timer {
                        id: spFocusTimer
                        interval: 60
                        onTriggered: (ui.spMode === "apps" ? appsInput : (ui.spMode === "clip" ? clipInput : (ui.spMode === "emoji" ? emojiInput : spInput))).forceActiveFocus()
                    }

                    // ── search pill + the five round buttons ──
                    Row {
                        id: spRow
                        z: 2                                    // above the results card that wraps it
                        spacing: 12
                        opacity: !ui.spFull ? 1 : 0
                        visible: opacity > 0
                        Behavior on opacity { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }

                        Item {
                            id: spPill
                            width: spot.joined ? spot.width : spot.width - 5 * 60
                            Behavior on width { NumberAnimation { duration: root.reduceMotion ? 0 : 200; easing.type: Easing.OutCubic } }
                            height: 48
                            GGlass { anchors.fill: parent; gx: spg; cornerR: 24; thickness: 22; strengthMul: 1.0; shadowAmt: 0; flatInner: 1      // flatInner: no darker inner edge
                                     opacity: spot.joined ? 0 : 1; Behavior on opacity { NumberAnimation { duration: root.reduceMotion ? 0 : 160; easing.type: Easing.OutCubic } } }
                            MenuBorder { amount: 0.3; anchors.fill: parent; cornerR: 24; dark: root.panelDarkMode; tint: root.menuBorderColor
                                         opacity: spot.joined ? 0 : 1; Behavior on opacity { NumberAnimation { duration: root.reduceMotion ? 0 : 160; easing.type: Easing.OutCubic } } }
                            Glyph {
                                x: 18; anchors.verticalCenter: parent.verticalCenter
                                width: 18; height: 18
                                kind: "search"; color: panelPal.fg2
                            }
                            // drag handle: grab the search icon to move the panel
                            MouseArea {
                                id: spDragHandle
                                x: 0; width: 46; height: parent.height
                                acceptedButtons: Qt.LeftButton
                                hoverEnabled: true
                                cursorShape: Qt.SizeAllCursor
                                property point press: Qt.point(0, 0)
                                property int startOffX: 0
                                property int startOffY: 0
                                onPressed: mouse => {
                                    press = mapToItem(spotRoot, mouse.x, mouse.y);
                                    startOffX = root.spotOffsetX;
                                    startOffY = root.spotOffsetY;
                                    root.spotDragging = true;
                                }
                                onPositionChanged: mouse => {
                                    if (!pressed) return;
                                    var p = mapToItem(spotRoot, mouse.x, mouse.y);
                                    root.applySpotDrag(startOffX, startOffY, p.x - press.x, p.y - press.y, spotRoot.width);
                                }
                                onReleased: root.spotDragging = false
                                onCanceled: root.spotDragging = false
                            }
                            // placeholder: blur-morphs between "Spotlight Search" and the hovered button's name
                            MorphText {
                                x: spInput.x + 3
                                width: spInput.width
                                anchors.verticalCenter: parent.verticalCenter
                                visible: spInput.text === ""
                                animateWidth: false
                                duration: 460
                                blurMax: 48
                                text: ui.spHoverLabel !== "" ? ui.spHoverLabel : I18n.tr("Spotlight Search")
                                color: panelPal.fg2
                                font.family: root.fontForWeight(Font.Normal, panelPal.fam); font.pixelSize: 17
                                elide: Text.ElideRight
                            }
                            TextInput {
                                id: spInput
                                x: 46
                                width: parent.width - 46 - 44          // constant width: the field never changes size while typing
                                anchors.verticalCenter: parent.verticalCenter
                                clip: true
                                color: panelPal.fg
                                selectionColor: root.accent
                                selectedTextColor: "white"
                                font.family: root.fontForWeight(Font.Normal, panelPal.fam); font.pixelSize: 17
                                horizontalAlignment: /[\u0590-\u08ff]/.test(text) ? Text.AlignRight : Text.AlignLeft
                                onTextChanged: { if (!ui.spFull) { ui.spQuery = text; ui.spSel = 0; ui.armed = ""; if (/^(file|find)\s+/i.test(text)) { var fq0 = text.replace(/^(file|find)\s+/i, "").trim(); if (fq0 === "") root.loadRecents(); else root.updateFileSearch(fq0); } } }
                                Keys.onPressed: event => ui.spKey(event)
                            }
                            // clear button: appears once there is a query; keeps focus in the field
                            Item {
                                id: spClear
                                anchors.right: parent.right; anchors.rightMargin: 14
                                anchors.verticalCenter: parent.verticalCenter
                                width: 22; height: 22
                                opacity: spInput.text !== "" && !ui.spFull ? 1 : 0
                                visible: opacity > 0
                                scale: 0.8 + 0.2 * opacity
                                Behavior on opacity { NumberAnimation { duration: root.reduceMotion ? 0 : 140; easing.type: Easing.OutCubic } }
                                Rectangle {
                                    anchors.fill: parent; radius: 11
                                    color: root.panelDarkMode ? Qt.rgba(1, 1, 1, clearMa.containsMouse ? 0.24 : 0.14) : Qt.rgba(0, 0, 0, clearMa.containsMouse ? 0.16 : 0.09)
                                    Behavior on color { ColorAnimation { duration: root.reduceMotion ? 0 : 120 } }
                                }
                                Glyph { anchors.centerIn: parent; width: 14; height: 14; kind: "close"; color: panelPal.fg2 }
                                MouseArea {
                                    id: clearMa
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    onClicked: { spInput.text = ""; spInput.forceActiveFocus(); }
                                }
                            }
                        }
                        Repeater {
                            model: [
                                { k: "appstore", id: "apps", label: I18n.tr("Apps") }, { k: "folder", id: "files", label: I18n.tr("Files") },
                                { k: "layers", id: "actions", label: I18n.tr("Actions") }, { k: "clipboard", id: "clip", label: I18n.tr("Clipboard") }, { k: "smile", id: "emoji", label: I18n.tr("Emoji") }
                            ]
                            delegate: CCBtn {
                                id: navBtn
                                required property var modelData
                                required property int index
                                t: pal; gx: spg
                                d: 48
                                matchMenuBorder: true
                                // entrance when Spotlight opens: fade + scale 0.88 -> 1 + rise 4 px, 24 ms stagger (never blocks clicks / keys)
                                property real inT: 1
                                opacity: inT * (spot.joined ? 0 : 1)
                                enabled: !spot.joined
                                Behavior on opacity { NumberAnimation { duration: root.reduceMotion ? 0 : 140; easing.type: Easing.OutCubic } }
                                transform: [
                                    Translate { y: (1 - navBtn.inT) * 4 },
                                    Scale { origin.x: navBtn.d / 2; origin.y: navBtn.d / 2; xScale: 0.88 + 0.12 * navBtn.inT; yScale: 0.88 + 0.12 * navBtn.inT }
                                ]
                                SequentialAnimation {
                                    id: navEnter
                                    PropertyAction { target: navBtn; property: "inT"; value: 0 }
                                    PauseAnimation { duration: navBtn.index * 24 }
                                    NumberAnimation { target: navBtn; property: "inT"; to: 1; duration: 200; easing.type: Easing.OutCubic }
                                }
                                Connections {
                                    target: ui
                                    function onPopChanged() { if (ui.pop === "spot" && !root.reduceMotion && !ui.spCalm) navEnter.restart(); }
                                }
                                bounce: true
                                shadow: 0.18
                                kind: modelData.k
                                on: modelData.id === "files" ? (ui.spMode === "home" && /^(file|find)\s/i.test(ui.spQuery)) : ui.spMode === modelData.id
                                HoverHandler {
                                    id: btnHover
                                    // crossing the gap to the next button must not flash "Spotlight Search": only go back
                                    // to it once the pointer has been off every button for 0.35 s
                                    onHoveredChanged: {
                                        if (hovered) { spHoverClear.stop(); ui.spHoverLabel = modelData.label; }
                                        else if (ui.spHoverLabel === modelData.label) spHoverClear.restart();
                                    }
                                }
                                onClicked: {
                                    if (modelData.id === "apps") ui.spSetMode(ui.spMode === "apps" ? "home" : "apps");
                                    else if (modelData.id === "actions") ui.spSetMode(ui.spMode === "actions" ? "home" : "actions");
                                    else if (modelData.id === "files") {
                                        // Files = file search: prefill the "file " prefix in the Spotlight field (click again to clear)
                                        if (ui.spMode !== "home") ui.spSetMode("home");
                                        if (/^(file|find)\s/i.test(spInput.text)) { spInput.text = ""; }
                                        else { spInput.text = "file "; spInput.cursorPosition = spInput.text.length; }
                                        spInput.forceActiveFocus();
                                    }
                                    else if (modelData.id === "clip") ui.spSetMode(ui.spMode === "clip" ? "home" : "clip");
                                    else ui.spSetMode(ui.spMode === "emoji" ? "home" : "emoji");
                                }
                            }
                        }
                    }

                    // ── results under the pill ──
                    Item {
                        id: resPanel
                        // One card with the search row: it reaches 8 px around the pill and the buttons and carries the results
                        // under them, so the results are attached to Spotlight instead of floating apart. The pill never moves.
                        readonly property int pad: 8
                        readonly property int listTop: pad + spRow.height + 4
                        x: -pad; y: -pad
                        width: spot.width + 2 * pad
                        readonly property var items: ui.spFull ? [] : ui.spResults      // clipboard / emoji / apps have their own panels
                        property int keep: 1                         // last non-empty row count, so the panel shrinks while it fades out
                        onItemsChanged: if (items.length > 0) keep = items.length
                        onSelIdxChanged: {
                            // keep the selected row inside the 5-row window (pointer hover must not scroll)
                            if (ui.spHover) { ui.spHover = false; return; }
                            var top = selIdx * 46, vh = resFlick.height;
                            if (top < resFlick.contentY) resFlick.contentY = top;
                            else if (top + 46 > resFlick.contentY + vh) resFlick.contentY = top + 46 - vh;
                        }
                        readonly property int selIdx: Math.max(0, Math.min(ui.spSel, items.length - 1))
                        opacity: (!ui.spFull && items.length > 0) ? 1 : 0
                        visible: opacity > 0
                        Behavior on opacity { NumberAnimation { duration: root.reduceMotion ? 0 : 160; easing.type: Easing.OutCubic } }
                        // file search shows 5 rows at a time; more results scroll
                        readonly property int maxRows: /^(file|find)\s+/i.test(ui.spQuery) ? 5 : 99
                        height: listTop + Math.min(items.length > 0 ? items.length : keep, maxRows) * 46 + pad
                        // expands / contracts downward only: the pill above never moves
                        Behavior on height { NumberAnimation { duration: root.reduceMotion ? 0 : 220; easing.type: Easing.OutCubic } }
                        GGlass { anchors.fill: parent; gx: spg; cornerR: 32; thickness: 30; strengthMul: 1.0; shadowAmt: 0.14 }
                        MenuBorder { amount: 0.3; anchors.fill: parent; cornerR: 32; dark: root.panelDarkMode; tint: root.menuBorderColor }
                        Item {
                            x: 8; y: resPanel.listTop
                            width: parent.width - 16
                            height: parent.height - resPanel.listTop - resPanel.pad
                            clip: true
                        Flickable {
                            id: resFlick
                            anchors.fill: parent
                            contentWidth: width
                            contentHeight: resPanel.items.length * 46
                            boundsBehavior: Flickable.StopAtBounds
                            interactive: contentHeight > height
                            flickableDirection: Flickable.VerticalFlick
                            Behavior on contentY { enabled: !resFlick.moving && !resFlick.dragging; NumberAnimation { duration: root.reduceMotion ? 0 : 120; easing.type: Easing.OutCubic } }
                            Rectangle {
                                y: resPanel.selIdx * 46
                                width: parent.width; height: 46; radius: 16
                                color: (resPanel.items[resPanel.selIdx] && resPanel.items[resPanel.selIdx].confirm === true
                                        && ui.armed === resPanel.items[resPanel.selIdx].title) ? "#FF453A" : root.accent
                                Behavior on y { NumberAnimation { duration: root.reduceMotion ? 0 : 120; easing.type: Easing.OutCubic } }
                                Behavior on color { ColorAnimation { duration: root.reduceMotion ? 0 : 120 } }
                            }
                        Column {
                            width: parent.width
                            Repeater {
                                model: resPanel.items
                                delegate: Item {
                                    id: rr
                                    required property var modelData
                                    required property int index
                                    readonly property string ico: (modelData && modelData.icon) ? String(modelData.icon) : ""
                                    readonly property bool twoLine: !!(modelData && modelData.path)
                                    readonly property bool sel: index === Math.min(ui.spSel, resPanel.items.length - 1)
                                    readonly property bool armedNow: modelData.confirm === true && ui.armed === modelData.title
                                    width: parent.width
                                    height: 46
                                    // Entrance: fade + rise 4 px, 16 ms stagger. Delegates are rebuilt on every keystroke, so this only
                                    // plays while the results panel itself is still (almost) invisible, i.e. when results first appear.
                                    property real enterY: 0
                                    transform: Translate { y: rr.enterY }
                                    Component.onCompleted: {
                                        if (!root.reduceMotion && resPanel.opacity < 0.5) { rr.opacity = 0; rr.enterY = 4; rowEnter.start(); }
                                    }
                                    SequentialAnimation {
                                        id: rowEnter
                                        PauseAnimation { duration: Math.min(rr.index, 7) * 16 }
                                        ParallelAnimation {
                                            NumberAnimation { target: rr; property: "opacity"; to: 1; duration: 160; easing.type: Easing.OutCubic }
                                            NumberAnimation { target: rr; property: "enterY"; to: 0; duration: 160; easing.type: Easing.OutCubic }
                                        }
                                    }
                                    Item {
                                        x: 12
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: 30; height: 30
                                        Image {
                                            visible: rr.ico !== ""
                                            anchors.fill: parent
                                            source: rr.ico
                                            sourceSize: Qt.size(64, 64)
                                            fillMode: Image.PreserveAspectFit
                                            asynchronous: true
                                            smooth: true
                                        }
                                        Glyph {
                                            visible: rr.ico === ""
                                            anchors.centerIn: parent
                                            width: 20; height: 20
                                            kind: (rr.modelData && rr.modelData.glyph) ? rr.modelData.glyph : ""
                                            color: rr.sel ? "white" : panelPal.fg
                                        }
                                    }
                                    Text {
                                        x: 54
                                        anchors.verticalCenter: parent.verticalCenter
                                        anchors.verticalCenterOffset: rr.twoLine ? -8 : 0
                                        width: rr.twoLine ? parent.width - 54 - 16
                                               : parent.width - 54 - 16 - Math.min(rowSub.implicitWidth, parent.width * 0.4) - 12
                                        elide: Text.ElideRight
                                        text: rr.armedNow ? I18n.tr("Press Return again to confirm") : (rr.modelData ? rr.modelData.title : "")
                                        color: rr.sel ? "white" : panelPal.fg
                                        font.family: root.fontForWeight(Font.Normal, panelPal.fam); font.pixelSize: 14
                                    }
                                    Text {
                                        id: rowSub
                                        // file results: the path sits on its own line under the name, so long names/paths never overlap
                                        x: rr.twoLine ? 54 : parent.width - 16 - width
                                        anchors.verticalCenter: parent.verticalCenter
                                        anchors.verticalCenterOffset: rr.twoLine ? 9 : 0
                                        width: rr.twoLine ? parent.width - 54 - 16 : Math.min(implicitWidth, parent.width * 0.4)
                                        elide: rr.twoLine ? Text.ElideMiddle : Text.ElideRight
                                        text: rr.modelData ? rr.modelData.sub : ""
                                        color: rr.sel ? Qt.rgba(1, 1, 1, 0.8) : panelPal.fg2
                                        font.family: root.fontForWeight(Font.Normal, panelPal.fam); font.pixelSize: rr.twoLine ? 11 : 12
                                    }
                                    MouseArea {
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        onEntered: { if (ui.spSel !== rr.index) { ui.spHover = true; ui.spSel = rr.index; } }
                                        onClicked: ui.spActivate(rr.index)
                                    }
                                }
                            }
                        }
                        }
                        LiquidScrollBar { flick: resFlick; compact: true; alwaysVisible: true; anchors.right: parent.right; anchors.rightMargin: 2; anchors.top: parent.top; anchors.topMargin: resPanel.listTop + 4; anchors.bottom: parent.bottom; anchors.bottomMargin: 6; dark: root.panelDarkMode }
                        }
                    }

                    // ── Clipboard history panel (macOS Tahoe style) ──
                    Item {
                        id: clipPanel
                        opacity: ui.spMode === "clip" ? 1 : 0
                        visible: opacity > 0
                        scale: ui.spMode === "clip" ? 1 : 0.96
                        transformOrigin: Item.Top
                        Behavior on opacity { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
                        Behavior on scale { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
                        width: spot.width
                        readonly property var items: ui.spMode === "clip" ? ui.spResults : []
                        readonly property int rowH: 56
                        readonly property int shown: Math.min(items.length, 7)
                        readonly property string emptyTitle: root.clipState === "missing" ? "Clipboard history isn't set up"
                            : (!root.clipHistory ? "Clipboard history is off"
                            : (root.clipLoading && root.clipEntries.length === 0 ? "Loading\u2026"
                            : (ui.spQuery.trim() !== "" ? "No Results" : "Nothing copied yet")))
                        readonly property string emptySub: root.clipState === "missing" ? "Install cliphist and wl-clipboard, then open this tab again"
                            : (!root.clipHistory ? "Turn it on in System Settings \u2192 Menu Bar"
                            : (ui.spQuery.trim() === "" && !root.clipLoading ? "Copy some text or an image and it will show up here" : ""))
                        height: 64 + (items.length > 0 ? shown * rowH + 14 : 118)
                        Behavior on height { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                        GGlass { anchors.fill: parent; gx: spg; cornerR: 32; thickness: 34; strengthMul: 1.0; shadowAmt: 0.22 }
                        MenuBorder { amount: 0.3; anchors.fill: parent; cornerR: 32; dark: root.panelDarkMode; tint: root.menuBorderColor }

                        Item {
                            id: clipHeader
                            x: 20
                            width: parent.width - 40
                            height: 64
                            Rectangle {
                                id: clipChip
                                anchors.verticalCenter: parent.verticalCenter
                                width: 34; height: 34; radius: 10
                                color: root.accent
                                Glyph { anchors.centerIn: parent; width: 20; height: 20; kind: "clipboard"; color: "white" }
                            }
                            Text {
                                id: clipLabel
                                x: 46
                                anchors.verticalCenter: parent.verticalCenter
                                text: I18n.tr("Clipboard")
                                color: panelPal.fg
                                font.family: root.fontForWeight(Font.Medium, panelPal.fam); font.pixelSize: 24; font.weight: Font.Medium
                            }
                            TextInput {
                                id: clipInput
                                x: clipLabel.x + clipLabel.width + 14
                                width: parent.width - x - 48
                                anchors.verticalCenter: parent.verticalCenter
                                clip: true
                                color: panelPal.fg
                                selectionColor: root.accent
                                selectedTextColor: "white"
                                font.family: root.fontForWeight(Font.Normal, panelPal.fam); font.pixelSize: 24
                                onTextChanged: { if (ui.spMode === "clip") { ui.spQuery = text; ui.spSel = 0; } }
                                Keys.onPressed: event => ui.spKey(event)
                            }
                            CCBtn {
                                t: pal; gx: spg
                                d: 34
                                bounce: true
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                kind: "dots"
                                bare: true
                                on: ui.clipMenu
                                onClicked: ui.clipMenu = !ui.clipMenu
                            }
                        }

                        ListView {
                            id: clipListView
                            x: 8; y: 64
                            width: parent.width - 16
                            height: clipPanel.shown * clipPanel.rowH
                            visible: clipPanel.items.length > 0
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds
                            model: clipPanel.items
                            Connections {
                                target: ui
                                function onSpSelChanged() {
                                    if (ui.spHover) { ui.spHover = false; return; }
                                    if (ui.spMode === "clip" && clipPanel.items.length > 0)
                                        clipListView.positionViewAtIndex(Math.min(ui.spSel, clipPanel.items.length - 1), ListView.Contain);
                                }
                            }
                            delegate: Item {
                                id: cr
                                required property var modelData
                                required property int index
                                readonly property bool sel: index === Math.min(ui.spSel, clipPanel.items.length - 1)
                                width: ListView.view.width
                                height: clipPanel.rowH
                                Rectangle {
                                    anchors.fill: parent
                                    anchors.topMargin: 2; anchors.bottomMargin: 2
                                    radius: 16
                                    color: root.accent
                                    opacity: cr.sel ? 1 : 0
                                    Behavior on opacity { NumberAnimation { duration: 90 } }
                                }
                                Item {
                                    x: 14
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 36; height: 36
                                    Rectangle {
                                        visible: cr.modelData.kind === "text" || cr.modelData.kind === "url"
                                        anchors.fill: parent
                                        radius: 10
                                        color: cr.sel ? Qt.rgba(1, 1, 1, 0.22) : (root.panelDarkMode ? Qt.rgba(1, 1, 1, 0.10) : Qt.rgba(0, 0, 0, 0.06))
                                        Glyph {
                                            anchors.centerIn: parent
                                            width: 20; height: 20
                                            kind: cr.modelData.kind === "url" ? "link" : "doc"
                                            color: cr.sel ? "white" : panelPal.fg2
                                        }
                                    }
                                    Rectangle {
                                        visible: cr.modelData.kind === "color"
                                        anchors.fill: parent
                                        radius: 10
                                        color: cr.modelData.kind === "color" ? cr.modelData.color : "transparent"
                                        border.width: 1; border.color: Qt.rgba(0, 0, 0, 0.25)
                                    }
                                    Item {
                                        visible: cr.modelData.kind === "image"
                                        anchors.fill: parent
                                        Rectangle { anchors.fill: parent; radius: 10; color: root.panelDarkMode ? Qt.rgba(1, 1, 1, 0.10) : Qt.rgba(0, 0, 0, 0.06) }
                                        Image {
                                            anchors.fill: parent
                                            source: cr.modelData.kind === "image" ? cr.modelData.thumb : ""
                                            sourceSize: Qt.size(72, 72)
                                            fillMode: Image.PreserveAspectCrop
                                            asynchronous: true
                                            layer.enabled: true
                                            layer.effect: MultiEffect {
                                                maskEnabled: true
                                                maskSource: thMask
                                                maskThresholdMin: 0.5
                                                maskSpreadAtMin: 1.0
                                            }
                                        }
                                        Item {
                                            id: thMask
                                            anchors.fill: parent
                                            visible: false
                                            layer.enabled: true
                                            Rectangle { anchors.fill: parent; radius: 10; color: "black" }
                                        }
                                    }
                                }
                                Text {
                                    x: 62; y: 9
                                    width: parent.width - 62 - 56
                                    elide: Text.ElideRight
                                    text: cr.modelData ? cr.modelData.title : ""
                                    color: cr.sel ? "white" : panelPal.fg
                                    font.family: root.fontForWeight(Font.Normal, panelPal.fam); font.pixelSize: 14
                                }
                                Text {
                                    x: 62; y: 31
                                    width: parent.width - 62 - 56
                                    elide: Text.ElideRight
                                    text: cr.modelData ? cr.modelData.sub : ""
                                    color: cr.sel ? Qt.rgba(1, 1, 1, 0.8) : panelPal.fg2
                                    font.family: root.fontForWeight(Font.Normal, panelPal.fam); font.pixelSize: 12
                                }
                                Glyph {
                                    visible: cr.sel
                                    anchors.right: parent.right
                                    anchors.rightMargin: 18
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 18; height: 18
                                    kind: "return"; color: "white"
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    property point press: Qt.point(0, 0)
                                    property bool dragged: false
                                    onEntered: { if (ui.spSel !== cr.index) { ui.spHover = true; ui.spSel = cr.index; } }
                                    onPressed: mouse => { press = mapToItem(spotRoot, mouse.x, mouse.y); dragged = false; }
                                    onPositionChanged: mouse => {
                                        if (!pressed) return;
                                        var p = mapToItem(spotRoot, mouse.x, mouse.y);
                                        if (!dragged && Math.abs(p.x - press.x) + Math.abs(p.y - press.y) > 14) { dragged = true; clipGhost.start(cr.modelData); }
                                        if (dragged) { clipGhost.px = p.x; clipGhost.py = p.y; }
                                    }
                                    onReleased: mouse => {
                                        if (!dragged) return;
                                        var p = mapToItem(spotRoot, mouse.x, mouse.y);
                                        // outside Spotlight = on the desktop → open it; inside → it flies back
                                        var out = p.x < spot.x || p.x > spot.x + spot.width || p.y < spot.y || p.y > spot.y + spot.height;
                                        clipGhost.drop(out);
                                    }
                                    onClicked: if (!dragged) ui.spActivate(cr.index)
                                }
                            }
                        }

                        Column {
                            visible: clipPanel.items.length === 0
                            x: 20; y: 64
                            width: parent.width - 40
                            height: 118
                            spacing: 6
                            topPadding: 30
                            Text {
                                width: parent.width
                                horizontalAlignment: Text.AlignHCenter
                                text: clipPanel.emptyTitle
                                color: panelPal.fg
                                font.family: root.fontForWeight(Font.Medium, panelPal.fam); font.pixelSize: 15; font.weight: Font.Medium
                            }
                            Text {
                                width: parent.width
                                horizontalAlignment: Text.AlignHCenter
                                wrapMode: Text.WordWrap
                                text: clipPanel.emptySub
                                color: panelPal.fg2
                                font.family: root.fontForWeight(Font.Normal, panelPal.fam); font.pixelSize: 12
                            }
                        }

                        // the round "..." menu
                        MouseArea { anchors.fill: parent; z: 4; visible: ui.clipMenu; onClicked: ui.clipMenu = false }
                        Item {
                            id: clipMenuPop
                            z: 5
                            visible: ui.clipMenu
                            x: parent.width - width - 20
                            y: 58
                            width: 250
                            height: 3 * 40 + 12
                            GGlass { anchors.fill: parent; gx: spg; cornerR: 20; thickness: 26; strengthMul: 1.0; shadowAmt: 0.26 }
                            MenuBorder { amount: 0.3; anchors.fill: parent; cornerR: 20; dark: root.panelDarkMode; tint: root.menuBorderColor }
                            Column {
                                x: 6; y: 6
                                width: parent.width - 12
                                Repeater {
                                    model: ["auto", "del", "clear"]
                                    delegate: Item {
                                        id: cm
                                        required property string modelData
                                        width: parent.width; height: 40
                                        readonly property bool armedNow: modelData === "clear" && ui.armed === "clipclear"
                                        Rectangle {
                                            anchors.fill: parent
                                            radius: 14
                                            color: cm.armedNow ? "#FF453A" : root.accent
                                            opacity: cmMa.containsMouse ? 1 : 0
                                        }
                                        Glyph {
                                            visible: cm.modelData === "auto" && root.clipAutoPaste
                                            x: 12; anchors.verticalCenter: parent.verticalCenter
                                            width: 16; height: 16
                                            kind: "check"; color: cmMa.containsMouse ? "white" : panelPal.fg
                                        }
                                        Text {
                                            x: 38
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: cm.modelData === "auto" ? I18n.tr("Paste Automatically")
                                                  : (cm.modelData === "del" ? "Delete Selected"
                                                  : (cm.armedNow ? "Click again to confirm" : "Clear History"))
                                            color: cmMa.containsMouse ? "white" : ((cm.modelData === "clear") ? "#FF453A" : panelPal.fg)
                                            font.family: root.fontForWeight(Font.Normal, panelPal.fam); font.pixelSize: 14
                                        }
                                        MouseArea {
                                            id: cmMa
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            onClicked: {
                                                if (cm.modelData === "auto") root.clipAutoPaste = !root.clipAutoPaste;
                                                else if (cm.modelData === "del") {
                                                    var n = clipPanel.items.length;
                                                    if (n > 0) root.clipDelete(clipPanel.items[Math.min(ui.spSel, n - 1)]);
                                                    ui.clipMenu = false;
                                                } else {
                                                    if (ui.armed === "clipclear") { ui.armed = ""; root.clipClear(); ui.clipMenu = false; }
                                                    else ui.armed = "clipclear";
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // ── Emoji panel ──
                    Item {
                        id: emojiPanel
                        opacity: ui.spMode === "emoji" ? 1 : 0
                        visible: opacity > 0
                        scale: ui.spMode === "emoji" ? 1 : 0.96
                        transformOrigin: Item.Top
                        Behavior on opacity { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
                        Behavior on scale { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
                        width: spot.width
                        readonly property int cell: 50
                        readonly property int gridRows: 6
                        readonly property var items: ui.spMode === "emoji" ? ui.spResults : []
                        readonly property var cur: items[Math.min(ui.spSel, items.length - 1)]
                        height: 64 + 42 + gridRows * cell + 46
                        GGlass { anchors.fill: parent; gx: spg; cornerR: 32; thickness: 34; strengthMul: 1.0; shadowAmt: 0.22 }
                        MenuBorder { amount: 0.3; anchors.fill: parent; cornerR: 32; dark: root.panelDarkMode; tint: root.menuBorderColor }

                        Item {
                            x: 20
                            width: parent.width - 40
                            height: 64
                            Rectangle {
                                id: emojiChip
                                anchors.verticalCenter: parent.verticalCenter
                                width: 34; height: 34; radius: 10
                                color: root.accent
                                Glyph { anchors.centerIn: parent; width: 20; height: 20; kind: "smile"; color: "white" }
                            }
                            Text {
                                id: emojiLabel
                                x: 46
                                anchors.verticalCenter: parent.verticalCenter
                                text: I18n.tr("Emoji")
                                color: panelPal.fg
                                font.family: root.fontForWeight(Font.Medium, panelPal.fam); font.pixelSize: 24; font.weight: Font.Medium
                            }
                            TextInput {
                                id: emojiInput
                                x: emojiLabel.x + emojiLabel.width + 14
                                width: parent.width - x
                                anchors.verticalCenter: parent.verticalCenter
                                clip: true
                                color: panelPal.fg
                                selectionColor: root.accent
                                selectedTextColor: "white"
                                font.family: root.fontForWeight(Font.Normal, panelPal.fam); font.pixelSize: 24
                                onTextChanged: { if (ui.spMode === "emoji") { ui.spQuery = text; ui.spSel = 0; } }
                                Keys.onPressed: event => ui.spKey(event)
                            }
                        }

                        // category tabs
                        Row {
                            x: 20; y: 64
                            opacity: ui.spQuery.trim() === "" ? 1 : 0.35
                            Repeater {
                                model: ["\uD83D\uDD58", "\uD83D\uDE00", "\uD83E\uDDD1", "\uD83D\uDC3B", "\uD83C\uDF54", "\u2708\uFE0F", "\u26BD", "\uD83D\uDCA1", "\uD83D\uDD23", "\uD83C\uDFF3\uFE0F"]
                                delegate: Item {
                                    id: tab
                                    required property string modelData
                                    required property int index
                                    width: 60; height: 36
                                    Rectangle {
                                        anchors.centerIn: parent
                                        width: 48; height: 32; radius: 12
                                        color: root.accent
                                        opacity: (ui.emCat === tab.index && ui.spQuery.trim() === "") ? 0.9 : (tabMa.containsMouse ? 0.25 : 0)
                                        Behavior on opacity { NumberAnimation { duration: 100 } }
                                    }
                                    Text {
                                        anchors.centerIn: parent
                                        text: tab.modelData
                                        font.family: root.emojiFont; font.pixelSize: 22
                                    }
                                    MouseArea {
                                        id: tabMa
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        onClicked: {
                                            emojiInput.text = "";
                                            ui.emCat = tab.index; ui.spSel = 0;
                                            emojiInput.forceActiveFocus();
                                        }
                                    }
                                }
                            }
                        }

                        GridView {
                            id: emojiGrid
                            x: 20; y: 64 + 42
                            width: ui.emCols * emojiPanel.cell
                            height: emojiPanel.gridRows * emojiPanel.cell
                            cellWidth: emojiPanel.cell
                            cellHeight: emojiPanel.cell
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds
                            model: emojiPanel.items
                            Connections {
                                target: ui
                                function onSpSelChanged() {
                                    if (ui.spHover) { ui.spHover = false; return; }
                                    if (ui.spMode === "emoji" && emojiPanel.items.length > 0)
                                        emojiGrid.positionViewAtIndex(Math.min(ui.spSel, emojiPanel.items.length - 1), GridView.Contain);
                                }
                            }
                            delegate: Item {
                                id: ec
                                required property var modelData
                                required property int index
                                readonly property bool sel: index === Math.min(ui.spSel, emojiPanel.items.length - 1)
                                width: emojiPanel.cell; height: emojiPanel.cell
                                Rectangle {
                                    anchors.centerIn: parent
                                    width: parent.width - 4; height: parent.height - 4
                                    radius: 14
                                    color: root.accent
                                    opacity: ec.sel ? 1 : 0
                                }
                                Text {
                                    anchors.centerIn: parent
                                    text: ec.modelData ? ec.modelData[0] : ""
                                    font.family: root.emojiFont; font.pixelSize: 36
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    onEntered: { if (ui.spSel !== ec.index) { ui.spHover = true; ui.spSel = ec.index; } }
                                    onClicked: { ui.pop = ""; root.emojiPick(ec.modelData); }
                                }
                            }
                        }
                        Text {
                            visible: emojiPanel.items.length === 0
                            x: 20; y: 64 + 42
                            width: parent.width - 40
                            height: emojiPanel.gridRows * emojiPanel.cell
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                            text: ui.spQuery.trim() !== "" ? I18n.tr("No Results") : I18n.tr("No recently used emoji")
                            color: panelPal.fg2
                            font.family: root.fontForWeight(Font.Normal, panelPal.fam); font.pixelSize: 14
                        }

                        // footer: name of the highlighted emoji
                        Item {
                            x: 20; y: parent.height - 46
                            width: parent.width - 40; height: 46
                            Rectangle { width: parent.width; height: 1; color: panelPal.sep }
                            Text {
                                x: 4
                                anchors.verticalCenter: parent.verticalCenter
                                width: parent.width - 180
                                elide: Text.ElideRight
                                text: emojiPanel.cur ? (emojiPanel.cur[0] + "  " + emojiPanel.cur[1]) : ""
                                color: panelPal.fg2
                                font.family: root.fontForWeight(Font.Normal, panelPal.fam); font.pixelSize: 13
                            }
                            Text {
                                anchors.right: parent.right
                                anchors.rightMargin: 4
                                anchors.verticalCenter: parent.verticalCenter
                                text: root.clipAutoPaste ? I18n.tr("Return to insert") : I18n.tr("Return to copy")
                                color: panelPal.fg3
                                font.family: root.fontForWeight(Font.Normal, panelPal.fam); font.pixelSize: 12
                            }
                        }
                    }

                    // ── Applications panel ──
                    Item {
                        id: appsPanel
                        opacity: ui.spMode === "apps" ? 1 : 0
                        visible: opacity > 0
                        scale: ui.spMode === "apps" ? 1 : 0.96
                        transformOrigin: Item.Top
                        Behavior on opacity { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
                        Behavior on scale { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
                        // morph blur: the panel comes into focus as it fades in (a touch slower than the fade, so the blur is
                        // still resolving as the panel lands) and softens again as it leaves. The layer only exists while this
                        // runs, so the open panel is drawn directly: crisp text, no extra render pass. "Reduce motion" skips it.
                        property real focusT: ui.spMode === "apps" ? 1 : 0
                        Behavior on focusT {
                            NumberAnimation {
                                duration: root.reduceMotion ? 0 : (ui.spMode === "apps" ? 380 : 200)
                                easing.type: ui.spMode === "apps" ? Easing.OutCubic : Easing.InQuad
                            }
                        }
                        readonly property real blurAmt: Math.pow(Math.max(0, 1 - focusT), 1.5)
                        readonly property bool morphing: !root.reduceMotion && focusT > 0.002 && focusT < 0.998
                        layer.enabled: morphing
                        layer.smooth: true
                        layer.effect: MultiEffect {
                            blurEnabled: true
                            blurMax: 48
                            blur: appsPanel.blurAmt * 0.9
                            autoPaddingEnabled: true
                        }
                        width: spot.width
                        height: Math.min(64 + appsCol.height + 14, 520)
                        GGlass { anchors.fill: parent; gx: spg; cornerR: 32; thickness: 34; strengthMul: 1.0; shadowAmt: 0.22 }
                        MenuBorder { amount: 0.3; anchors.fill: parent; cornerR: 32; dark: root.panelDarkMode; tint: root.menuBorderColor }

                        Item {
                            id: appsHeader
                            x: 24
                            width: parent.width - 48
                            height: 64
                            Glyph {
                                anchors.verticalCenter: parent.verticalCenter
                                width: 24; height: 24
                                kind: "appstore"; color: panelPal.fg2
                            }
                            Text {
                                x: 40 + 3
                                anchors.verticalCenter: parent.verticalCenter
                                visible: appsInput.text === ""
                                text: I18n.tr("Applications")
                                color: panelPal.fg3
                                font.family: root.fontForWeight(Font.Normal, panelPal.fam); font.pixelSize: 24
                            }
                            TextInput {
                                id: appsInput
                                x: 40
                                width: parent.width - 40
                                anchors.verticalCenter: parent.verticalCenter
                                clip: true
                                color: panelPal.fg
                                selectionColor: root.accent
                                selectedTextColor: "white"
                                font.family: root.fontForWeight(Font.Normal, panelPal.fam); font.pixelSize: 24
                                onTextChanged: { if (ui.spMode === "apps") { ui.spQuery = text; ui.spSel = 0; } }
                                Keys.onPressed: event => ui.spKey(event)
                            }
                        }

                        Flickable {
                            id: appsFlick
                            y: 64
                            width: parent.width
                            height: parent.height - 64 - 6
                            contentWidth: width
                            contentHeight: appsCol.height + 8
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds

                            Column {
                                id: appsCol
                                x: 24
                                width: appsFlick.width - 48

                                Repeater {
                                    id: appsRep
                                    model: ui.spQuery.trim() === "" ? root.appSections : root.appSearchSection(ui.spQuery)
                                    delegate: Column {
                                        id: sec
                                        required property var modelData
                                        required property int index
                                        readonly property bool searching: ui.spQuery.trim() !== ""
                                        readonly property bool expanded: searching || ui.spExpanded[modelData.name] === true
                                        readonly property int shown: expanded ? modelData.apps.length : Math.min(5, modelData.apps.length)
                                        width: appsCol.width

                                        // no line above the first section (it sat right under the search field)
                                        Rectangle { visible: sec.index > 0; width: parent.width; height: sec.index > 0 ? 1 : 0; color: panelPal.sep }
                                        Item {
                                            width: parent.width
                                            height: 38
                                            Text {
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: I18n.tr(sec.modelData.name)
                                                color: panelPal.fg
                                                font.family: root.fontForWeight(Font.Bold, panelPal.fam); font.pixelSize: 13; font.weight: Font.Bold
                                            }
                                            Text {
                                                visible: !sec.searching && sec.modelData.apps.length > 5
                                                anchors.right: parent.right
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: sec.expanded ? I18n.tr("Show Less") : I18n.tr("Show More")
                                                color: root.accent
                                                font.family: root.fontForWeight(Font.Bold, panelPal.fam); font.pixelSize: 12; font.weight: Font.Bold
                                                MouseArea {
                                                    anchors.fill: parent
                                                    anchors.margins: -6
                                                    onClicked: ui.spToggleSection(sec.modelData.name)
                                                }
                                            }
                                        }
                                        Grid {
                                            columns: 5
                                            Repeater {
                                                model: sec.shown
                                                delegate: Item {
                                                    id: cell
                                                    required property int index
                                                    readonly property var e: sec.modelData.apps[index]
                                                    width: appsCol.width / 5
                                                    height: 96
                                                                                                                                                            Rectangle {
                                                        anchors.fill: parent
                                                        anchors.margins: 2
                                                        radius: 16
                                                        color: cma.containsMouse ? panelPal.hover : "transparent"
                                                    }
                                                    Image {
                                                        anchors.horizontalCenter: parent.horizontalCenter
                                                        y: 10
                                                        width: 56; height: 56
                                                        source: root.iconSrc(cell.e.icon)
                                                        sourceSize: Qt.size(128, 128)
                                                        fillMode: Image.PreserveAspectFit
                                                        asynchronous: true
                                                        smooth: true
                                                    }
                                                    Text {
                                                        y: 72
                                                        width: parent.width - 8
                                                        x: 4
                                                        horizontalAlignment: Text.AlignHCenter
                                                        elide: Text.ElideRight
                                                        text: cell.e.name
                                                        color: panelPal.fg
                                                        font.family: root.fontForWeight(Font.Normal, panelPal.fam); font.pixelSize: 12
                                                    }
                                                    MouseArea {
                                                        id: cma
                                                        anchors.fill: parent
                                                        hoverEnabled: true
                                                        onClicked: { ui.pop = ""; root.launchApp(cell.e); }
                                                    }
                                                }
                                            }
                                        }
                                        Item { width: 1; height: 10 }
                                    }
                                }
                                Text {
                                    visible: ui.spQuery.trim() !== "" && appsRep.count === 0
                                    width: parent.width
                                    height: 90
                                    horizontalAlignment: Text.AlignHCenter
                                    verticalAlignment: Text.AlignVCenter
                                    text: I18n.tr("No Results")
                                    color: panelPal.fg2
                                    font.family: root.fontForWeight(Font.Normal, panelPal.fam); font.pixelSize: 14
                                }
                            }
                        }
                    }
                }

            }

            // ── Spotlight state for this screen ──
            QtObject {
                id: ui
                property string pop: ""
                property string armed: ""
                property string spMode: "home"          // home | actions | apps | clip | emoji
                property string spQuery: ""
                property string spHoverLabel: ""
                property int spSel: 0
                property var spExpanded: ({})
                property bool clipMenu: false
                property bool spCalm: false
                property bool spReqCalm: false
                property int emCat: 0
                property bool spHover: false
                property double openStamp: 0
                readonly property int emCols: 12
                readonly property bool spFull: spMode === "apps" || spMode === "clip" || spMode === "emoji"
                property var spResults: spMode === "actions" ? root.actionItems(spQuery)
                                        : (spMode === "clip" ? root.clipFiltered(spQuery)
                                        : (spMode === "emoji" ? root.emojiItems(spQuery, emCat)
                                        : (spQuery.trim() === "" ? [] : root.homeItems(spQuery))))

                function spSetMode(m) {
                    spMode = m; spQuery = ""; spHoverLabel = ""; spSel = 0; armed = ""; clipMenu = false;
                    spInput.text = ""; appsInput.text = ""; clipInput.text = ""; emojiInput.text = "";
                    if (m === "clip") root.clipRefresh();
                    if (m === "emoji") emCat = root.emojiRecent.length > 0 ? 0 : 1;
                    spFocusTimer.restart();
                }
                function spResetClosed() {
                    if (spMode === "home" && spQuery === "" && spInput.text === "" && !clipMenu && armed === "" && spHoverLabel === "") return;
                    spMode = "home"; spQuery = ""; spHoverLabel = ""; spSel = 0; spExpanded = ({}); armed = ""; clipMenu = false;
                    spInput.text = ""; appsInput.text = ""; clipInput.text = ""; emojiInput.text = "";
                }
                function spEscape() {
                    if (clipMenu) clipMenu = false;
                    else if (spQuery !== "") { spInput.text = ""; appsInput.text = ""; clipInput.text = ""; emojiInput.text = ""; spQuery = ""; }
                    else if (spMode !== "home") spSetMode("home");
                    else pop = "";
                }
                function spMove(d) {
                    var n = spResults.length;
                    if (n > 0) spSel = (Math.min(spSel, n - 1) + d + n) % n;
                }
                function spActivate(i) {
                    var it = spResults[i];
                    if (!it) return;
                    if (it.confirm === true && armed !== it.title) { armed = it.title; return; }
                    pop = "";
                    if (it.run) it.run();
                }
                function spEnter() {
                    if (spMode === "apps") {
                        var r = root.searchApps(spQuery);
                        if (r.length > 0) { pop = ""; root.launchApp(r[0]); }
                    } else if (spMode === "emoji") {
                        var em = spResults[Math.min(spSel, spResults.length - 1)];
                        if (em) { pop = ""; root.emojiPick(em); }
                    } else spActivate(Math.min(spSel, spResults.length - 1));
                }
                function spKey(ev) {
                    var k = ev.key, n = spResults.length;
                    if (k === Qt.Key_Escape) { spEscape(); ev.accepted = true; }
                    else if (spMode === "emoji" && (k === Qt.Key_Left || k === Qt.Key_Right || k === Qt.Key_Up || k === Qt.Key_Down)) {
                        var d = k === Qt.Key_Left ? -1 : (k === Qt.Key_Right ? 1 : (k === Qt.Key_Up ? -emCols : emCols));
                        if (n > 0) spSel = Math.max(0, Math.min(n - 1, Math.min(spSel, n - 1) + d));
                        ev.accepted = true;
                    }
                    else if (spMode === "emoji" && (k === Qt.Key_Tab || k === Qt.Key_Backtab)) {
                        if (spQuery.trim() === "") { emCat = (emCat + (k === Qt.Key_Tab ? 1 : 9)) % 10; spSel = 0; }
                        ev.accepted = true;
                    }
                    else if (k === Qt.Key_Down) { spMove(1); ev.accepted = true; }
                    else if (k === Qt.Key_Up) { spMove(-1); ev.accepted = true; }
                    else if (spMode === "clip" && k === Qt.Key_Delete) {
                        if (n > 0) root.clipDelete(spResults[Math.min(spSel, n - 1)]);
                        ev.accepted = true;
                    }
                    else if (k === Qt.Key_Return || k === Qt.Key_Enter) {
                        if (spMode === "clip" && (ev.modifiers & Qt.ShiftModifier) && n > 0) {
                            var it = spResults[Math.min(spSel, n - 1)];
                            pop = "";
                            root.clipPick(it, false);
                        } else spEnter();
                        ev.accepted = true;
                    }
                }
                function spToggleSection(name) {
                    var o = {};
                    for (var k in spExpanded) o[k] = spExpanded[k];
                    o[name] = !o[name];
                    spExpanded = o;
                }
                function openSpot(want) {
                    if (pop !== "spot") openStamp = Date.now();
                    if (pop === "spot") {
                        if (want === "home" || want === spMode) pop = "";
                        else spSetMode(want);
                        return;
                    }
                    spReqCalm = (want === "clip" || want === "emoji");
                    rootWant = want;
                    pop = "spot";
                }
                property string rootWant: "home"
                onPopChanged: {
                    armed = ""; spHoverLabel = ""; clipMenu = false;
                    root.spotOpen = (pop === "spot");
                    if (pop === "spot") {
                        spMode = "home"; spQuery = ""; spSel = 0; spExpanded = ({}); spCalm = spReqCalm; spReqCalm = false;
                        spInput.text = ""; appsInput.text = ""; clipInput.text = ""; emojiInput.text = "";
                        if (rootWant !== "home") spSetMode(rootWant);
                        spFocusTimer.restart();
                    }
                }
            }

            Connections {
                target: root
                function onSpotRequestChanged() {
                    if (root.spotScreen !== spotWin.modelData.name) return;
                    ui.openSpot(root.spotWant);
                }
            }
        }
    }
}
