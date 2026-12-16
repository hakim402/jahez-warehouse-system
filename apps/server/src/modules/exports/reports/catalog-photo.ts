import { Resolver } from 'node:dns/promises';
import { get } from 'node:https';
import { BlockList, isIP } from 'node:net';
import { imageSize } from 'image-size';

const nonPublic = new BlockList();
for (const [network, mask] of [
  ['0.0.0.0', 8], ['10.0.0.0', 8], ['100.64.0.0', 10], ['127.0.0.0', 8],
  ['169.254.0.0', 16], ['172.16.0.0', 12], ['192.0.0.0', 24], ['192.0.2.0', 24],
  ['192.88.99.0', 24], ['192.168.0.0', 16], ['198.18.0.0', 15], ['198.51.100.0', 24],
  ['203.0.113.0', 24], ['224.0.0.0', 3],
] as const) nonPublic.addSubnet(network, mask);
const resolver = new Resolver({ timeout: 1000, tries: 1 });
const maxBytes = 2 * 1024 * 1024;

export type CatalogPhoto = { buffer: Buffer; extension: 'jpeg' | 'png' };

/** Fetch only public catalog images. Pin the DNS result and reject redirects. */
export async function loadCatalogPhoto(source: string, signal: AbortSignal): Promise<CatalogPhoto | null> {
  try {
    const url = new URL(source);
    if (url.protocol !== 'https:' || url.username || url.password || url.port || isIP(url.hostname) || signal.aborted) {
      return null;
    }
    const [address] = await resolver.resolve4(url.hostname);
    if (!address || nonPublic.check(address)) return null;
    return await new Promise<CatalogPhoto | null>((resolve, reject) => {
      const request = get(url, {
        signal: AbortSignal.any([signal, AbortSignal.timeout(2500)]),
        family: 4,
        lookup: (_hostname, _options, callback) => callback(null, address, 4),
      }, response => {
        const type = response.headers['content-type']?.split(';')[0];
        const extension = type === 'image/png' ? 'png' : type === 'image/jpeg' ? 'jpeg' : null;
        if (response.statusCode !== 200 || !extension || Number(response.headers['content-length']) > maxBytes) {
          response.destroy();
          resolve(null);
          return;
        }
        let size = 0;
        const chunks: Buffer[] = [];
        response.on('data', (chunk: Buffer) => {
          size += chunk.length;
          if (size > maxBytes) {
            response.destroy();
            resolve(null);
          } else chunks.push(chunk);
        });
        response.once('error', reject);
        response.once('end', () => {
          const buffer = Buffer.concat(chunks);
          const signature = buffer.subarray(0, extension === 'png' ? 8 : 3).toString('hex');
          if (signature !== (extension === 'png' ? '89504e470d0a1a0a' : 'ffd8ff')) return resolve(null);
          try {
            const { width, height } = imageSize(buffer);
            resolve(width > 0 && height > 0 && width * height <= 16_000_000 ? { buffer, extension } : null);
          } catch {
            resolve(null);
          }
        });
      });
      request.once('error', reject);
    });
  } catch {
    return null;
  }
}
