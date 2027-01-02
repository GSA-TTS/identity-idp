import { createContext } from 'react';

/**
 * Whether submitted ID photos are uploading or processing. NDS pages show this on the submit
 * button instead of a separate processing screen.
 */
const SubmissionPendingContext = createContext(false);

SubmissionPendingContext.displayName = 'SubmissionPendingContext';

export default SubmissionPendingContext;
