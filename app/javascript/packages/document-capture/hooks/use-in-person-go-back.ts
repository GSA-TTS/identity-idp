import { useContext } from 'react';
import { forceRedirect } from '@18f/identity-url';
import { InPersonContext } from '../context';

/**
 * Returns a handler that leaves the first in-person step the way the user arrived: back to the page
 * that opened document capture straight into in person (hybrid handoff, How to verify, or the
 * Socure hybrid timeout page), otherwise to the previous form step.
 */
function useInPersonGoBack(toPreviousStep: () => void): () => void {
  const {
    skipDocAuthFromHowToVerify,
    skipDocAuthFromHandoff,
    skipDocAuthFromSocure,
    howToVerifyURL,
    socureErrorsTimeoutURL,
    previousStepURL,
  } = useContext(InPersonContext);

  return () => {
    if (skipDocAuthFromHandoff && previousStepURL) {
      forceRedirect(previousStepURL);
    } else if (skipDocAuthFromHowToVerify && howToVerifyURL) {
      forceRedirect(howToVerifyURL);
    } else if (skipDocAuthFromSocure && socureErrorsTimeoutURL) {
      forceRedirect(socureErrorsTimeoutURL);
    } else {
      toPreviousStep();
    }
  };
}

export default useInPersonGoBack;
