import { useEffect } from 'react';

interface CallbackOnMountProps {
  /**
   * Callback to trigger on mount.
   */
  onMount: () => void;

  /**
   * Element children.
   */
  children?: JSX.Element | null;
}

function CallbackOnMount({ onMount, children = null }: CallbackOnMountProps): JSX.Element | null {
  useEffect(() => {
    onMount();
  }, []);

  return children;
}

export default CallbackOnMount;
