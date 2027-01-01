// node --test test/   Runs display.sh against a stand-in for Hyprland, systemd and Omarchy's commands.
import { test } from "node:test"
import assert from "node:assert/strict"
import { execFileSync, spawnSync } from "node:child_process"
import { mkdtempSync, mkdirSync, writeFileSync, readFileSync, existsSync, symlinkSync, lstatSync } from "node:fs"
import { tmpdir } from "node:os"
import { join, dirname } from "node:path"
import { fileURLToPath } from "node:url"
import { createRequire } from "node:module"
import { split, whole, tv, plain } from "./monitors.mjs"

const here = dirname(fileURLToPath(import.meta.url))
const Model = createRequire(import.meta.url)("../Model.js")
const wait = (ms) => new Promise((done) => setTimeout(done, ms))
const USERS = '-- mine\nhl.monitor({ output = "", mode = "preferred" })'

function desk(monitors, { seconds = 60, rules = USERS } = {}) {
  const dir = mkdtempSync(join(tmpdir(), "glass-")), F = join(dir, "fake"), config = join(dir, "config")
  for (const d of [F, join(config, "hypr"), join(dir, "run")]) mkdirSync(d, { recursive: true })
  for (const f of ["config.json", "now.json"]) writeFileSync(join(F, f), JSON.stringify(monitors))
  const lua = join(config, "hypr/monitors.lua")
  writeFileSync(lua, rules)
  const env = { ...process.env, PATH: `${join(here, "bin")}:${process.env.PATH}`, FAKE: F, FAKE_SECONDS: String(seconds), XDG_CONFIG_HOME: config, XDG_RUNTIME_DIR: join(dir, "run") }
  const run = (...args) => { const r = spawnSync("bash", [join(here, "../display.sh"), ...args], { env, encoding: "utf8" }); return { code: r.status, out: r.stdout, err: r.stderr.trim() } }
  return { dir, F, lua, conf: join(config, "omarchy-glass.conf"), run, now: () => JSON.parse(readFileSync(join(F, "now.json")))[0], log: () => readFileSync(join(F, "log"), "utf8"), rules: () => readFileSync(lua, "utf8"),
    state: () => JSON.parse(run("state").out), flag: (f) => writeFileSync(join(F, f), "") }
}

test("tries a faster rate, and keeps it", () => {
  const d = desk([split])
  assert.equal(d.run("try", "DP-1", "2560x1440@120.00", "off").code, 0)
  assert.equal(d.now().refreshRate, 120)
  assert.ok(d.log().indexOf("timer on") < d.log().indexOf("hl.monitor"), "the undo is set before the change")
  assert.equal(d.state().trial.mode, "2560x1440@120.00")
  assert.equal(d.run("keep").code, 0)
  assert.match(d.log(), /save DP-1 2560x1440@120.00[^]*timer off/)
  assert.equal(d.state().trial, null)
  assert.equal(d.rules(), USERS, "monitors.lua is left alone without HDR")
})

test("goes back by itself", async () => {
  const d = desk([split], { seconds: 0.6 })
  assert.equal(d.run("try", "DP-1", "2560x1440@120.00", "off").code, 0)
  await wait(1200)
  assert.equal(d.now().refreshRate, 59.95)
  assert.equal(d.state().trial, null)
  assert.equal(d.run("keep").code, 3, "too late to keep")
  assert.doesNotMatch(d.log(), /save/)
})

test("goes back when asked, and can be tried again", () => {
  const d = desk([split])
  d.run("try", "DP-1", "2560x1440@120.00", "off")
  assert.equal(d.run("back").code, 0)
  assert.equal(d.now().refreshRate, 59.95)
  assert.ok(!existsSync(join(d.F, "timer")))
  assert.equal(d.run("try", "DP-1", "2560x1440@120.00", "off").code, 0)
  d.run("back")
})

test("changes nothing without an undo timer", () => {
  const d = desk([split])
  d.flag("notimer")
  assert.notEqual(d.run("try", "DP-1", "2560x1440@120.00", "off").code, 0)
  assert.equal(d.now().refreshRate, 59.95)
  assert.equal(d.state().trial, null)
})

test("goes back when the monitor refuses, or it can't be saved", () => {
  const refused = desk([split])
  refused.flag("refuse")
  assert.equal(refused.run("try", "DP-1", "2560x1440@120.00", "off").code, 4)
  assert.equal(refused.state().trial, null)
  const unsaved = desk([split])
  unsaved.flag("nosave")
  unsaved.run("try", "DP-1", "2560x1440@120.00", "off")
  assert.notEqual(unsaved.run("keep").code, 0)
  assert.equal(unsaved.now().refreshRate, 59.95)
})

test("refuses what the monitor doesn't offer, and unsafe words", () => {
  const d = desk([split])
  for (const args of [["DP-1", "2560x1440@240.00", "off"], ["DP-1", "2560x1440@120.00", "on"], ["DP-9", "2560x1440@120.00", "off"], ['DP-1"', "2560x1440@120.00", "off"], ["DP-1", "2560x1440@120.00 }", "off"]])
    assert.notEqual(d.run("try", ...args).code, 0, args.join(" "))
  assert.equal(d.now().refreshRate, 59.95)
})

test("HDR is saved in monitors.lua, survives a reload, and comes out again", () => {
  const d = desk([whole])
  assert.equal(d.run("try", "DP-1", "5120x1440@59.98", "on").code, 0)
  assert.deepEqual([d.now().colorManagementPreset, d.now().currentFormat], ["hdr", "XRGB2101010"])
  assert.equal(d.rules(), USERS, "nothing is saved while trying")
  assert.equal(d.run("keep").code, 0)
  assert.ok(d.rules().startsWith(USERS + "\n-- omarchy-glass-settings"))
  assert.equal(d.run("try", "DP-1", "5120x1440@239.76", "on").code, 0)
  d.run("back")
  assert.equal(d.now().colorManagementPreset, "hdr")
  d.run("try", "DP-1", "5120x1440@239.76", "on")
  d.run("keep")
  assert.match(d.rules(), /239\.76/)
  assert.equal(d.rules().match(/begin/g).length, 1)
  assert.equal(d.run("try", "DP-1", "5120x1440@239.76", "off").code, 0)
  assert.equal(d.now().colorManagementPreset, "srgb")
  d.run("keep")
  assert.equal(d.rules(), USERS + "\n")
})

test("HDR someone set up by hand can be turned off", () => {
  const hand = 'hl.monitor({ output = "DP-1", mode = "5120x1440@59.98", bitdepth = 10, cm = "hdr" })\n'
  const d = desk([{ ...whole, refreshRate: 59.98, colorManagementPreset: "hdr", currentFormat: "XRGB2101010" }], { rules: hand })
  assert.equal(d.run("try", "DP-1", "5120x1440@59.98", "off").code, 0)
  d.run("keep")
  assert.ok(d.rules().startsWith(hand))
  assert.match(d.rules(), /begin\n.*cm = "srgb"/)
})

test("a linked monitors.lua stays a link", () => {
  const d = desk([whole]), real = join(d.dir, "dotfile.lua")
  writeFileSync(real, USERS)
  execFileSync("rm", [d.lua]); symlinkSync(real, d.lua)
  d.run("try", "DP-1", "5120x1440@59.98", "on"); d.run("keep")
  assert.ok(lstatSync(d.lua).isSymbolicLink())
  assert.match(readFileSync(real, "utf8"), /cm = "hdr"/)
})

test("keeps other lines of the glass settings", () => {
  const d = desk([split])
  d.run("set", "quality", "high")
  assert.equal(readFileSync(d.conf, "utf8"), "[General]\nquality=high\n")
  writeFileSync(d.conf, "# note\n[General]\nquality=low\nother=1\n\n[Else]\nsound=9\n")
  d.run("set", "sound", "on"); d.run("set", "quality", "medium")
  assert.equal(readFileSync(d.conf, "utf8"), "# note\n[General]\nquality=medium\nsound=on\nother=1\n\n[Else]\nsound=9\n")
  assert.deepEqual([d.state().quality, d.state().sound], ["medium", "on"])
  writeFileSync(d.conf, "sound=off\n")
  d.run("set", "sound", "on")
  assert.equal(readFileSync(d.conf, "utf8"), "sound=on\n")
  assert.notEqual(d.run("set", "quality", "ultra").code, 0)
})

test("knows a monitor's best", () => {
  const v = Model.view
  assert.equal(v(split).best.mode, "2560x1440@120.00")
  assert.ok(v(split).slower && !v(split).smaller && !v(split).offersHdr)
  assert.equal(v({ ...whole, width: 2560 }).best.mode, "5120x1440@239.76", "not the taller 4K it also lists")
  assert.ok(v({ ...whole, width: 2560 }).smaller)
  assert.deepEqual(v({ ...whole, refreshRate: 119.97 }).rates.map((r) => r.hz), [60, 120, 240])
  assert.equal(v(tv).best.mode, "3840x2160@119.88", "not 4096, which a TV squeezes")
  assert.ok(!v(plain).improvable && v(plain).rates.length === 1)
  assert.equal(v({ ...plain, availableModes: [] }).best, null)
})

test("HDR sets a readable brightness for ordinary windows, but keeps one set by hand", () => {
  const d = desk([whole])
  d.run("try", "DP-1", "5120x1440@59.98", "on")
  assert.match(d.log(), /cm = "hdr", sdr_max_luminance = 200 \}/)
  const e = desk([{ ...whole, colorManagementPreset: "hdr", currentFormat: "XRGB2101010", sdrMaxLuminance: 120 }])
  e.run("try", "DP-1", "5120x1440@119.97", "on")
  assert.match(e.log(), /sdr_max_luminance = 120 \}/)
  e.run("back")
  e.run("try", "DP-1", "5120x1440@59.98", "off")
  assert.match(e.log(), /cm = "srgb", sdr_max_luminance = 80 \}/)
})

test("knows whether the screensaver is there, and whether Omarchy can install one", () => {
  const d = desk([split])
  assert.deepEqual([d.state().installed, d.state().installer], [true, true])
  d.flag("no-glass")
  assert.deepEqual([d.state().installed, d.state().installer], [false, true])
})

test("leaves what the screensaver settled on alone", () => {
  const settled = "[settled]\nmedium-2560x1440=0.9\nquality=x\n"
  for (const [before, after] of [["[General]\nquality=low\n\n" + settled, "[General]\nquality=high\n\n" + settled], [settled + "[General]\nsound=on\n", settled + "[General]\nquality=high\nsound=on\n"], [settled, "quality=high\n" + settled]]) {
    const d = desk([split])
    writeFileSync(d.conf, before)
    assert.equal(d.run("set", "quality", "high").code, 0)
    assert.equal(readFileSync(d.conf, "utf8"), after)
    assert.equal(d.state().quality, "high")
  }
})

test("counts the HDR version of the glass as the glass", () => {
  const d = desk([split])
  const use = (name) => { writeFileSync(join(d.F, "current"), name + "\n"); const s = d.state(); return [s.current, s.glassHdr] }
  assert.deepEqual(use("glass"), [true, false])
  assert.deepEqual(use("omarchy-glass-hdr"), [true, true])
  assert.deepEqual(use("medusa"), [false, false])
})
