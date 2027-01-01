import { useState } from 'react';

export interface SuspenseResource<T> {
  /**
   * Resource reader, called from a descendent of a Suspense element. The reader will either throw
   * an error, throw the pending promise, or return the value of the resolved promise upon
   * completion.
   */
  read: () => T;
}

/**
 * Given a function which returns a promise, returns a Suspense resource object.
 * The resource object can be read from a descendent of a Suspense element,
 * allowing for fallback states for loading or error handling. Any additional
 * arguments are passed through to the promise creator, and are treated as
 * dependencies to trigger a new promise to be issued.
 *
 * @see https://reactjs.org/docs/concurrent-mode-suspense.html
 *
 * @param createPromise Promise creator.
 * @param args Additional arguments to pass to promise creator.
 *
 * @return Suspense resource object.
 */
function useAsync<T, A extends unknown[]>(
  createPromise: (...args: A) => Promise<T>,
  ...args: A
): SuspenseResource<T> {
  const [read] = useState(() => {
    let hasData = false;
    let data: T;
    let hasError = false;
    let error: unknown;

    const promise = createPromise(...args)
      .then((nextData) => {
        hasData = true;
        data = nextData;
      })
      .catch((nextError) => {
        hasError = true;
        error = nextError;
      });

    return () => {
      if (hasData) {
        return data;
      }

      if (hasError) {
        throw error;
      }

      throw promise;
    };
  });

  return { read };
}

export default useAsync;
