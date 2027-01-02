import { launch } from 'puppeteer-core';

export async function renderPrivatePdf(html: string, options: { validateExpenseSheets?: boolean } = {}): Promise<Buffer> {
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
    if (options.validateExpenseSheets) {
      await page.emulateMediaType('print');
      const fits = await page.evaluate(async () => {
        await document.fonts.ready;
        return Array.from(document.querySelectorAll<HTMLElement>('.sheet')).every(sheet => {
          const boundary = sheet.getBoundingClientRect();
          const footer = sheet.querySelector<HTMLElement>('.footer')!.getBoundingClientRect();
          const content = sheet.querySelector<HTMLElement>('.content')!.getBoundingClientRect();
          return footer.bottom <= boundary.bottom && content.bottom <= footer.top &&
            Array.from(sheet.querySelectorAll<HTMLElement>('.content *')).every(element => {
              const rect = element.getBoundingClientRect();
              if (!element.getClientRects().length) return true;
              return rect.top >= content.top - 1 && rect.bottom <= content.bottom + 1 &&
                rect.left >= content.left - 1 && rect.right <= content.right + 1 &&
                element.scrollHeight <= element.clientHeight + 2 && element.scrollWidth <= element.clientWidth + 2;
            });
        });
      });
      if (!fits) throw new Error('Expense content exceeds one readable page. Shorten long details or evidence filenames and regenerate; no partial PDF was created.');
    }
    return Buffer.from(await page.pdf({ preferCSSPageSize: true, printBackground: true, waitForFonts: true, timeout: 20_000 }));
  } finally {
    await browser.close();
  }
}
