export function accountEmailLink(configuredOrigin: string | undefined, path: string) {
  try {
    const origin = new URL(configuredOrigin?.trim() ?? '');
    if (origin.protocol === 'https:' && !origin.username && !origin.password &&
        origin.pathname === '/' && !origin.search && !origin.hash) return new URL(path, origin);
  } catch {
    // A missing or invalid operator origin leaves the email flow off.
  }
}
