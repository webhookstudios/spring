#!/bin/bash
# Theme checks: Spring's accents follow the Sedge theme picked in Settings.
#   CHECKS=test/themes.sh test/headless.sh
# Sourced by headless-inner.sh, which provides eval_js, val, $UUID, $ROOT and $WORK.
# For each case it sets the theme keys, then compares the colors the shell
# really shows (processor bar, processor graph, confirm button) with the ones
# the shared kit works out, and saves a screenshot of the panel and Settings.
SHOTS="${SHOTS:-$WORK/shots}"
mkdir -p "$SHOTS"
export GSETTINGS_SCHEMA_DIR="$ROOT/$UUID/schemas"
SCHEMA=org.gnome.shell.extensions.spring
BTN="Main.panel.statusArea['$UUID']"
PASS=0
FAIL=0

check() {
    if [ "$2" = "$3" ]; then
        PASS=$((PASS + 1)); echo "PASS $1: $3"
    else
        FAIL=$((FAIL + 1)); echo "FAIL $1: wanted '$2', got '$3'"
    fi
}
shot() {
    sleep 1.5
    timeout 15 gdbus call --session --dest org.gnome.Shell.Screenshot --object-path /org/gnome/Shell/Screenshot \
        --method org.gnome.Shell.Screenshot.Screenshot false false "$SHOTS/$1.png" >/dev/null 2>&1
    echo "   (screenshot $1)"
}

# "accent_bg accent_fg" for the current keys, from the shared kit itself.
expected() {
    cat > "$WORK/expected.js" <<EOF
import Gio from 'gi://Gio';
import {desktopDark, palette} from 'file://$ROOT/$UUID/sedge/themes.js';
const s = new Gio.Settings({schema_id: '$SCHEMA'});
const state = {theme: s.get_string('theme'), scheme: s.get_string('scheme'), accent: s.get_string('accent')};
const [pal] = palette(state, desktopDark());
print([pal.accent_bg, pal.accent_fg].join(' '));
EOF
    gjs -m "$WORK/expected.js"
}

# "bar graph button-bg button-fg" as the shell draws them now. The panel is
# open on the process list, with a confirm strip open.
HEX="c => '#' + [c.red, c.green, c.blue].map(v => v.toString(16).padStart(2, '0')).join('')"
shown() {
    val "(() => {
        const hex = $HEX;
        const b = $BTN;
        const row = [...b._procRows.values()][0];
        const ok = row?.confirm?.okButton;
        return [
            hex(b._bars._cpuFill.get_theme_node().get_background_color()),
            hex(b._cpuCard._graph.get_theme_node().get_foreground_color()),
            ok ? hex(ok.get_theme_node().get_background_color()) : 'none',
            ok ? hex(ok.get_theme_node().get_foreground_color()) : 'none',
        ].join(' ');
    })()"
}

# One case: set the keys, ask to end the test process, compare, screenshot.
run_case() {
    local name=$1 theme=$2 scheme=$3 accent=$4 desktop=$5
    echo "##### $name"
    gsettings set org.gnome.desktop.interface color-scheme "$desktop"
    gsettings set $SCHEMA theme "$theme"
    gsettings set $SCHEMA scheme "$scheme"
    gsettings set $SCHEMA accent "$accent"
    sleep 1.5
    eval_js "$BTN.menu.open()" >/dev/null
    eval_js "$BTN._setView('procs')" >/dev/null
    eval_js "$BTN._search.text = 'spring-test'" >/dev/null
    sleep 3
    eval_js "[...$BTN._procRows.values()][0]?.endButton.emit('clicked', 1)" >/dev/null
    sleep 0.5
    local want got
    want=$(expected)
    got=$(shown)
    local bg=${want% *} fg=${want#* }
    check "$name: processor bar" "$bg" "$(echo "$got" | cut -d' ' -f1)"
    check "$name: processor graph" "$bg" "$(echo "$got" | cut -d' ' -f2)"
    check "$name: confirm button" "$bg $fg" "$(echo "$got" | cut -d' ' -f3-4)"
    shot "panel-$name"
    eval_js "[...$BTN._procRows.values()][0]?.closeConfirm()" >/dev/null
    eval_js "$BTN.menu.close()" >/dev/null
    shot "settings-$name"
}

cp /usr/bin/sleep "$WORK/spring-test-sleep"
"$WORK/spring-test-sleep" 600 & SLEEPER=$!

check "extension is enabled" true "$(val "Main.extensionManager.lookup('$UUID').state === 1")"

export WAYLAND_DISPLAY=wayland-0 XDG_SESSION_TYPE=wayland
(timeout 120 gnome-extensions prefs "$UUID" > "$WORK/prefs.log" 2>&1 &)
sleep 5

# The shell is dark unless the desktop asks for light, so 'default' counts as dark.
run_case sedge-light sedge system '' prefer-light
run_case sedge-dark sedge system '' default
run_case ember ember system '' prefer-light
run_case sky sky system '' prefer-dark
run_case accent sedge system '#8a4fd1' prefer-dark

echo "##### back to the defaults"
gsettings reset $SCHEMA theme
gsettings reset $SCHEMA scheme
gsettings reset $SCHEMA accent
sleep 1.5
check "theme keys back to defaults" "sedge system " \
    "$(gsettings get $SCHEMA theme | tr -d "'") $(gsettings get $SCHEMA scheme | tr -d "'") $(gsettings get $SCHEMA accent | tr -d "'")"

kill $SLEEPER 2>/dev/null
head -5 "$WORK/prefs.log"
ERRORS=$(grep -cE "extensions/$UUID/|Spring:" "$LOG")
check "no JS errors or warnings from Spring" 0 "$ERRORS"
echo "##### $PASS passed, $FAIL failed"
