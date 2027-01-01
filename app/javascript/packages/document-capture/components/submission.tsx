import { useContext } from 'react';
import useAsync from '../hooks/use-async';
import UploadContext from '../context/upload';
import SubmissionComplete from './submission-complete';

/**
 * Given an object where some values may be promises, returns a promise which resolves to an object
 * with the same keys and all resolved promise values.
 *
 * @param object Object whose values may be promises.
 *
 * @return Object with all values resolved.
 */
export async function resolveObjectValues<T extends Record<string, unknown>>(
  object: T,
): Promise<{ [K in keyof T]: Awaited<T[K]> }> {
  const resolved: Record<string, unknown> = {};

  for (const [key, value] of Object.entries(object)) {
    // Disable reason: While typically inadvisable since await blocks continued iteration of the
    // loop, the intent of the function is to not resolve until all member values have settled.
    // eslint-disable-next-line no-await-in-loop
    resolved[key] = await value;
  }

  return resolved as { [K in keyof T]: Awaited<T[K]> };
}

/**
 * Returns a function which runs an array of promise creator functions in series (sequential) order.
 *
 * @param promiseCreators Promise creator functions.
 *
 * @return Promise resolving once all promise creators in series have run.
 */
// Each creator receives the previous creator's resolved value, so the chain cannot be typed
// without variadic generics. `any` keeps parity with the original JSDoc signature.
export const series =
  (...promiseCreators: Array<(...args: any[]) => Promise<any>>) =>
  (value: unknown): Promise<any> =>
    promiseCreators.reduce((current, next) => current.then(next), Promise.resolve(value));

interface SubmissionProps {
  /**
   * Payload object.
   */
  payload: Record<string, unknown>;
}

function Submission({ payload }: SubmissionProps) {
  const { upload } = useContext(UploadContext);
  const resource = useAsync(series(resolveObjectValues, upload), payload);

  return <SubmissionComplete resource={resource} />;
}

export default Submission;
