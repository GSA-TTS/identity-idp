import { useState } from 'react';

/**
 * @param initialCount Optional initial count.
 */
function useCounter(
  initialCount = 0,
): [count: number, incrementCount: () => void, resetCount: () => void] {
  const [count, setCount] = useState(initialCount);

  const incrementCount = () => setCount((prevCount) => prevCount + 1);
  const resetCount = () => setCount(initialCount);

  return [count, incrementCount, resetCount];
}

export default useCounter;
