import type { TFunction } from 'i18next';
import type { SessionDevice } from './account-security-api';

const browserNames = {
  chrome: 'Chrome',
  edge: 'Microsoft Edge',
  firefox: 'Firefox',
  safari: 'Safari',
  opera: 'Opera',
  samsung: 'Samsung Internet',
};

const platformNames = {
  windows: 'Windows',
  macos: 'macOS',
  linux: 'Linux',
  chromeos: 'ChromeOS',
  iphone: 'iPhone',
  ipad: 'iPad',
  android: 'Android',
};

export function sessionDeviceName(t: TFunction, device: SessionDevice | null | undefined) {
  const browser = device?.browser ? browserNames[device.browser] : undefined;
  const platform = device?.platform ? platformNames[device.platform] : undefined;
  if (browser && platform) return t('deviceBrowserOnPlatform', { browser, platform });
  return browser ?? platform ?? t('unknownDevice');
}
