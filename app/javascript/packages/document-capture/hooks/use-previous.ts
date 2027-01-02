import { useEffect, useRef } from 'react';

/**
 * Returns the value from the previous render's same hook call argument.
 *
 * @param value Value to recall later.
 *
 * @return Previous value, or undefined on first render.
 */
function usePrevious<T>(value: T): T | undefined {
  const ref = useRef<T | undefined>(undefined);

  useEffect(() => {
    ref.current = value;
  }, [value]);

  return ref.current;
}

export default usePrevious;
