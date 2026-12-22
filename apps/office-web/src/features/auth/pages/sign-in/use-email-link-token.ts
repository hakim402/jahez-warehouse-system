import { useEffect, useState } from 'react';
import { useLocation, useNavigate } from 'react-router';

export function useEmailLinkToken() {
  const { pathname, hash } = useLocation();
  const navigate = useNavigate();
  const [token, setToken] = useState(() => {
    const value = new URLSearchParams(hash.slice(1)).get('token');
    return value && /^[a-zA-Z0-9_-]{43}$/.test(value) ? value : null;
  });
  useEffect(() => {
    if (hash) void navigate({ pathname }, { replace: true });
  }, [hash, pathname, navigate]);
  return [token, () => setToken(null)] as const;
}
