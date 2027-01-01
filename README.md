# Glass screensaver settings

An Omarchy bar button with a panel for the [glass screensaver](https://github.com/james-andrew-walsh/omarchy-glass-screensaver). It shows what your monitor can do and what it is doing now: resolution, refresh rate and HDR. One button switches it to its best resolution and refresh rate. The panel also sets the glass detail and turns the sound on or off.

![The panel under its button in the bar](preview.png)

It has been tried on one computer and monitor so far: an AMD mini PC with a Samsung Odyssey G93SD.

## Trying a change

Every change to the monitor is a trial of 15 seconds. Press Enter or Keep to save it. Press Esc or Go back, or do nothing, and the old picture returns. The countdown runs outside the bar, so it works even if the screen stays black or the bar crashes. Nothing is saved until you keep it, so a restart also brings the old picture back.

## HDR

HDR is a separate switch, and "Use the best settings" leaves it as it is. It puts the whole desktop in HDR, with ordinary windows at 200 nits. The glass itself needs the optional [HDR add-on](https://github.com/james-andrew-walsh/omarchy-glass-screensaver/tree/main/hdr-addon) to go brighter than white.

Some monitors hide HDR, and their higher refresh rates, while their screen is split between two computers. Turn the split off to get them back.

## Install

The panel is optional. The screensaver works without it, and the monitor settings work without the screensaver. If the screensaver is missing, the panel offers to install it with Omarchy's own installer.

The monitor settings work on Omarchy 4.6. The screensaver needs Omarchy 4.7 (the development version, as of December 2026).

```bash
omarchy plugin add https://github.com/james-andrew-walsh/omarchy-glass-settings.git --enable
```

Click the four tiles in the bar, or open the panel from the keyboard. Omarchy opens the panels at the right of the bar with Super + Ctrl + 1 to 9, counted from the left. For a shortcut that stays the same, add this line to `~/.config/hypr/bindings.lua`:

```lua
o.bind("SUPER + CTRL + G", "Glass screensaver settings", { panel = "io.github.james-andrew-walsh.glass-settings" })
```

The arrow keys move, Enter presses and Esc closes.

After an update, run `omarchy restart shell`. Until then the bar can keep running the old version.

## What it changes

- Resolution and refresh rate are saved with Omarchy's own `omarchy-hyprland-monitor-resolution`.
- HDR is saved in `~/.config/hypr/monitors.lua`, between two lines that start with `-- omarchy-glass-settings`. Omarchy's monitor settings have no place for it.
- Glass detail and sound are saved in `~/.config/omarchy-glass.conf`.

## Remove

```bash
omarchy plugin remove io.github.james-andrew-walsh.glass-settings
```

Your monitor keeps its settings. To take HDR out as well, turn it off in the panel first, or delete the marked lines from `monitors.lua`.

## Working on it

`display.sh` reads and changes the monitor, `Model.js` works out what to say about it, and `Panel.qml` draws the panel. Run the tests with `node --test test/display.test.mjs`. They use stand-ins, so they never touch your monitor.

## License

[MIT](LICENSE)
