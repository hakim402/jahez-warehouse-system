export type DeviceBrowser = 'chrome' | 'edge' | 'firefox' | 'safari' | 'opera' | 'samsung';
export type DevicePlatform = 'windows' | 'macos' | 'linux' | 'chromeos' | 'iphone' | 'ipad' | 'android';

interface DeviceColumns {
  device_browser: DeviceBrowser | null;
  device_platform: DevicePlatform | null;
}

const browsers: ReadonlyArray<[DeviceBrowser, RegExp]> = [
  ['edge', /(?:Edg|Edge|EdgA|EdgiOS)\//i],
  ['opera', /(?:OPR|Opera|OPT)\//i],
  ['samsung', /SamsungBrowser\//i],
  ['firefox', /(?:Firefox|FxiOS)\//i],
  ['chrome', /(?:Chrome|CriOS|Chromium)\//i],
  ['safari', /Version\/[^ ]+.*Safari\//i],
];

const platforms: ReadonlyArray<[DevicePlatform, RegExp]> = [
  ['ipad', /iPad/i],
  ['iphone', /iPhone|iPod/i],
  ['android', /Android/i],
  ['chromeos', /CrOS/i],
  ['windows', /Windows/i],
  ['macos', /Macintosh|Mac OS X/i],
  ['linux', /Linux/i],
];

export function describeSessionDevice(userAgent: string | undefined) {
  const agent = userAgent?.slice(0, 1024) ?? '';
  return {
    browser: browsers.find(([, pattern]) => pattern.test(agent))?.[0] ?? null,
    platform: platforms.find(([, pattern]) => pattern.test(agent))?.[0] ?? null,
  };
}

export function sessionDeviceInfo({ device_browser: browser, device_platform: platform }: DeviceColumns) {
  return browser || platform ? { browser, platform } : null;
}
