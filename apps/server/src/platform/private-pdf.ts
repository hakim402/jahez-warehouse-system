import { launch } from 'puppeteer-core';

export async function renderPrivatePdf(html: string): Promise<Buffer> {
  const browser = await launch({
    executablePath: process.env.CHROME_EXECUTABLE || (process.platform === 'darwin'
      ? '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome' : '/usr/bin/chromium'),
    headless: true,
    pipe: true,
    timeout: 20_000,
    protocolTimeout: 25_000,
    env: { PATH: process.env.PATH, HOME: process.env.HOME, TMPDIR: process.env.TMPDIR, LANG: process.env.LANG },
    args: [
      '--no-sandbox', '--disable-setuid-sandbox', '--disable-dev-shm-usage', '--disable-background-networking',
      // This offline, one-page-at-a-time renderer runs within the rootless worker's process limit.
      ...(process.platform === 'linux' ? ['--no-zygote', '--single-process', '--disable-gpu', '--num-raster-threads=1'] : []),
    ],
  });
  try {
    const page = await browser.newPage();
    await page.setJavaScriptEnabled(false);
    await page.setRequestInterception(true);
    page.on('request', request => {
      void (request.url().startsWith('data:') ? request.continue() : request.abort()).catch(() => undefined);
    });
    await page.setContent(html, { waitUntil: 'load', timeout: 15_000 });
    return Buffer.from(await page.pdf({ preferCSSPageSize: true, printBackground: true, waitForFonts: true, timeout: 20_000 }));
  } finally {
    await browser.close();
  }
}
