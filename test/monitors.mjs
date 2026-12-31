// Monitors as Hyprland 0.57 describes them.
const monitor = (over) => ({
  id: 0, name: "DP-1", make: "Samsung Electric Company", model: "Odyssey G93SD", width: 2560, height: 1440,
  physicalWidth: 600, physicalHeight: 340, refreshRate: 59.95, x: 0, y: 0, scale: 1, transform: 0, focused: true,
  currentFormat: "XRGB8888", colorManagementPreset: "srgb",
  availableModes: ["2560x1440@59.95Hz", "2560x1440@120.00Hz", "1920x1080@60.00Hz"],
  hardwareDetails: { backend: "drm", hdr: false, bt2020: false, vrrCapable: true }, ...over,
})
export const split = monitor()
export const whole = monitor({
  width: 5120, physicalWidth: 1190, physicalHeight: 340,
  availableModes: ["5120x1440@59.98Hz", "5120x1440@119.97Hz", "5120x1440@239.76Hz", "2560x1440@120.00Hz", "3840x2160@60.00Hz"],
  hardwareDetails: { backend: "drm", hdr: true, bt2020: true, vrrCapable: true },
})
export const tv = monitor({
  name: "HDMI-A-1", make: "LG", model: "TV", width: 1920, height: 1080, physicalWidth: 1600, physicalHeight: 900, refreshRate: 60, scale: 1,
  availableModes: ["4096x2160@120.00Hz", "3840x2160@60.00Hz", "3840x2160@119.88Hz", "1920x1080@60.00Hz"],
})
export const plain = monitor({ make: "Dell Inc.", model: "P2419H", width: 1920, height: 1080, physicalWidth: 527, physicalHeight: 296, refreshRate: 60, availableModes: ["1920x1080@60.00Hz"] })
