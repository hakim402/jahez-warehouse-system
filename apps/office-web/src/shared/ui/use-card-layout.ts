import { useSyncExternalStore } from 'react';

const cardLayout = window.matchMedia('(max-width: 700px)');
function subscribeToCardLayout(onChange: () => void) {
  cardLayout.addEventListener('change', onChange);
  return () => cardLayout.removeEventListener('change', onChange);
}
const isCardLayout = () => cardLayout.matches;

export function useCardLayout() {
  return useSyncExternalStore(subscribeToCardLayout, isCardLayout);
}
