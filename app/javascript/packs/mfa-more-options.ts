import { mfaOptions } from '@18f/identity-design-system';
import { trackEvent } from '@18f/identity-analytics';

// Design-system authentication method list: shows the first two available
// methods and reveals the rest from More options.
mfaOptions.on(document.body);

// The design system finds More options as a sibling of the list, so the click is logged here
// rather than by wrapping the button in a click observer.
document
  .querySelector('.mfa-options__more')
  ?.addEventListener('click', () => trackEvent('user_registration_2fa_setup_more_options_clicked'));
