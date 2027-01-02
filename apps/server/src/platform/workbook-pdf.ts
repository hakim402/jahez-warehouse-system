import { execFile } from 'node:child_process';
import { mkdtemp, readFile, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { promisify } from 'node:util';
import { pathToFileURL } from 'node:url';
import { Workbook } from 'exceljs';

const execute = promisify(execFile);

/** Landscape print copy only: the original Excel export and template remain unchanged. */
export async function renderWorkbookPdf(workbook: Buffer): Promise<Buffer> {
  const directory = await mkdtemp(join(tmpdir(), 'jahez-order-pdf-'));
  try {
    const input = join(directory, 'purchase-order.xlsx');
    const printCopy = new Workbook();
    await printCopy.xlsx.load(Uint8Array.from(workbook).buffer);
    for (const sheet of printCopy.worksheets) {
      sheet.pageSetup = {
        ...sheet.pageSetup, orientation: 'landscape', paperSize: 9,
        fitToPage: true, fitToWidth: 1, fitToHeight: 0,
        margins: { left: 0.2, right: 0.2, top: 0.2, bottom: 0.2, header: 0, footer: 0 },
        // Calc requires absolute row references to honor ExcelJS's print area.
        printArea: sheet.pageSetup.printArea?.replace(/\$?([A-Z]+)\$?(\d+)/g, (_, column, row) => `${column}$${row}`),
      };
      delete sheet.pageSetup.scale;
    }
    await writeFile(input, Buffer.from(await printCopy.xlsx.writeBuffer()), { mode: 0o600 });
    let fontConfig = process.env.FONTCONFIG_FILE;
    if (process.platform === 'darwin' && !fontConfig) {
      // Headless Calc's bundled fontconfig can choose invalid CJK collection faces on macOS.
      // Use installed TrueType fallbacks for printing; the workbook and its styles stay untouched.
      fontConfig = join(directory, 'fonts.conf');
      const cache = join(directory, 'font-cache').replaceAll('&', '&amp;').replaceAll('<', '&lt;');
      await writeFile(fontConfig, `<?xml version="1.0"?><!DOCTYPE fontconfig SYSTEM "fonts.dtd"><fontconfig>
        <dir>/Library/Fonts</dir><dir>/System/Library/Fonts/Supplemental</dir><cachedir>${cache}</cachedir>
        <alias><family>sans-serif</family><prefer><family>Arial Unicode MS</family></prefer></alias>
        <alias><family>serif</family><prefer><family>Arial Unicode MS</family></prefer></alias>
      </fontconfig>`, { mode: 0o600 });
    }
    await execute(process.env.LIBREOFFICE_EXECUTABLE || 'soffice', [
      '-env:UserInstallation=' + pathToFileURL(join(directory, 'profile')).href,
      '--headless', '--nologo', '--nodefault', '--norestore',
      '--convert-to', 'pdf:calc_pdf_Export', '--outdir', directory, input,
    ], {
      timeout: 45_000, maxBuffer: 1024 * 1024,
      env: { PATH: process.env.PATH, HOME: directory, TMPDIR: directory, LANG: process.env.LANG,
        ...(fontConfig ? { FONTCONFIG_FILE: fontConfig } : {}) },
    });
    const pdf = await readFile(join(directory, 'purchase-order.pdf'));
    if (pdf.subarray(0, 5).toString() !== '%PDF-') throw new Error('Purchase order PDF was not generated');
    return pdf;
  } finally {
    await rm(directory, { recursive: true, force: true });
  }
}
