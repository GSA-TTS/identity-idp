import { progress } from '@18f/identity-design-system';

// The DS header keeps the logo and progress stacked until this behavior has
// measured that they fit on one row (`data-progress-fits`), and centers the
// current step on narrow viewports.
progress.on(document.body);
