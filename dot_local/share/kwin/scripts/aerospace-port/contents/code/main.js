// Port of dot_aerospace.toml to KWin: workspaces 1-10 on the main monitor, "sketch" (11) on the
// other one, and window routing. Tiling is Krohnkite's; its keys are set by the chezmoi script
// 20-kde-desktop. Needs kwinrc [Windows] PerOutputVirtualDesktops=true.
const SKETCH = 11;
const MAIN_MONITOR = /MPG321UX|PG27UCDM/;

function mainScreen() {
  return workspace.screens.find(s => MAIN_MONITOR.test(s.model)) || workspace.screenOrder[0];
}

function screenFor(n) {
  const main = mainScreen();
  return n === SKETCH ? workspace.screens.find(s => s !== main) || main : main;
}

const lastActive = {}; // desktop id -> window last focused there

function show(n, win) {
  const desktop = workspace.desktops[n - 1];
  const screen = screenFor(n);
  if (!desktop) return;
  workspace.setCurrentDesktopForScreen(desktop, screen);
  const here = workspace.stackingOrder.filter(
    w => w.normalWindow && !w.minimized && w.output === screen && w.desktops.indexOf(desktop) >= 0);
  const last = lastActive[desktop.id];
  const target = win || (here.indexOf(last) >= 0 ? last : here[here.length - 1]);
  if (target) {
    workspace.activeWindow = target;
  } else {
    // nothing to focus: still make that monitor the active one, so new windows open there
    for (let i = 1; i < workspace.screens.length && workspace.activeScreen !== screen; i++) workspace.slotSwitchToNextScreen();
  }
}

// AeroSpace's `move-node-to-workspace --focus-follows-window`
function moveActive(n) {
  const win = workspace.activeWindow;
  if (!win || !win.normalWindow) return;
  place(win, n);
  show(n, win);
}

function place(win, n) {
  const desktop = workspace.desktops[n - 1];
  const screen = screenFor(n);
  if (!desktop) return;
  if (win.output !== screen) workspace.sendClientToScreen(win, screen);
  win.desktops = [desktop];
}

// AeroSpace's `focus left|down|up|right`: stays in the workspace and stops at its edge. Left/right
// also step through windows stacked on each other (maximized, monocle), like its accordion;
// Krohnkite's own focus keys find no neighbour there and jump to another desktop.
function focusDirection(axis, step) {
  const active = workspace.activeWindow;
  if (!active || !active.normalWindow) return show(workspace.desktops.indexOf(workspace.currentDesktopForScreen(workspace.activeScreen)) + 1);
  const all = workspace.windowList(); // creation order: a stable order for stacked windows
  const recent = workspace.stackingOrder; // last used on top: decides between equally near ones
  const [pos, size, crossPos, crossSize] = axis === "x" ? ["x", "width", "y", "height"] : ["y", "height", "x", "width"];
  const overlap = (a, b, p, s) => Math.min(a[p] + a[s], b[p] + b[s]) - Math.max(a[p], b[p]);
  const from = active.frameGeometry;
  const fromIndex = all.indexOf(active);
  let best = null;
  all.forEach((win, index) => {
    if (win === active || !win.normalWindow || win.minimized || win.output !== active.output) return;
    if (!win.desktops.some(d => active.desktops.indexOf(d) >= 0)) return;
    const to = win.frameGeometry;
    if (overlap(from, to, crossPos, crossSize) <= 0) return;
    let distance = step * (to[pos] + to[size] / 2 - from[pos] - from[size] / 2);
    if (Math.abs(distance) <= 2) {
      if (axis !== "x" || overlap(from, to, pos, size) <= 0) return;
      distance = 0;
    }
    const order = distance === 0 ? step * (index - fromIndex) : -recent.indexOf(win);
    if (distance < 0 || (distance === 0 && order < 0)) return;
    if (!best || distance < best.distance || (distance === best.distance && order < best.order)) best = { win, distance, order };
  });
  if (best) workspace.activeWindow = best.win;
}
[["left", "x", -1, "H"], ["down", "y", 1, "J"], ["up", "y", -1, "K"], ["right", "x", 1, "L"]].forEach(([dir, axis, step, key]) =>
  registerShortcut("aerospace_focus_" + dir, "AeroSpace: focus " + dir, "Meta+Ctrl+" + key, () => focusDirection(axis, step)));

// AeroSpace has no "maximized": Krohnkite leaves such a window out of the tiling, and it hides the
// tiles behind it. Untile-by-maximize stays possible by hand; the layout key puts it back first.
function tileMaximized(windows) {
  const maximized = windows.filter(w => w.normalWindow && !w.minimized && w.maximizeMode !== 0);
  maximized.forEach(w => w.setMaximize(false, false));
  return maximized.length > 0;
}

// AeroSpace's `layout tiles accordion`
registerShortcut("aerospace_toggle_layout", "AeroSpace: toggle tiles/accordion", "Meta+Ctrl+T", () => {
  const screen = workspace.activeScreen;
  const desktop = workspace.currentDesktopForScreen(screen);
  if (tileMaximized(workspace.windowList().filter(w => w.output === screen && w.desktops.indexOf(desktop) >= 0))) return;
  callDBus("org.kde.kglobalaccel", "/component/kwin", "org.kde.kglobalaccel.Component", "invokeShortcut", "KrohnkiteMonocleLayout");
});

// KWin matches the character a key types, so Shift+digit is the US-layout symbol.
const SHIFTED = ["!", "@", "#", "$", "%", "^", "&", "*", "(", ")", "_"];
for (let n = 1; n <= SKETCH; n++) {
  const name = n === SKETCH ? "sketch" : String(n);
  const key = n === SKETCH ? "-" : String(n % 10);
  registerShortcut("aerospace_workspace_" + n, "AeroSpace: workspace " + name, "Meta+Ctrl+" + key, () => show(n));
  registerShortcut("aerospace_move_" + n, "AeroSpace: move window to workspace " + name, "Meta+Ctrl+" + SHIFTED[n - 1], () => moveActive(n));
}

// Called over D-Bus by ~/.local/libexec/terminal-links/xdg-open. The tab opens in the window used last.
let chromeWanted = false; // Chrome was not running: focus its first window
registerShortcut("aerospace_focus_chrome", "AeroSpace: focus Chrome", "", () => {
  const win = workspace.stackingOrder.filter(
    w => w.normalWindow && w.resourceClass === "google-chrome" && w.caption !== "Picture-in-picture").pop();
  if (win) workspace.activeWindow = win;
  else chromeWanted = true;
});

const ROUTES = [
  [/^(firefox|org\.mozilla\.firefox|google-chrome)$/i, 1],
  [/^(com\.mitchellh\.ghostty|alacritty|org\.kde\.konsole)$/i, 2],
  [/^(cursor|dev\.zed\.zed)$/i, 3],
  [/^(joplin|@joplin\/app-desktop|linear)$/i, 4],
  [/^claude(-desktop)?$/i, 5],
  [/^(tidal-hifi|tidalfast)$/i, 7],
  [/^(notion-calendar|org\.mozilla\.thunderbird|thunderbird)$/i, 8],
  [/^slack$/i, 9],
  [/^(org\.telegram\.desktop|telegramdesktop|whatsapp.*|zapfast)$/i, 10],
];

workspace.windowActivated.connect(win => {
  if (win && win.normalWindow && win.desktops.length === 1) lastActive[win.desktops[0].id] = win;
});
workspace.windowRemoved.connect(win => {
  for (const id in lastActive) if (lastActive[id] === win) delete lastActive[id];
});

workspace.windowAdded.connect(win => {
  if (!win.normalWindow || win.transient) return;
  // Chrome on Wayland cannot ask to stay on top; its PiP is a plain window to KWin
  if (win.caption === "Picture-in-picture") {
    win.keepAbove = true;
    win.onAllDesktops = true;
    return;
  }
  tileMaximized([win]);
  const route = ROUTES.find(r => r[0].test(win.resourceClass));
  if (route) place(win, route[1]);
  if (chromeWanted && win.resourceClass === "google-chrome") {
    chromeWanted = false;
    workspace.activeWindow = win;
  }
});

function pinSketch() {
  const side = screenFor(SKETCH);
  if (side !== mainScreen()) workspace.setCurrentDesktopForScreen(workspace.desktops[SKETCH - 1], side);
}
pinSketch();
workspace.screensChanged.connect(pinSketch);
