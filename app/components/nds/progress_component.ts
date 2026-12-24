import { progress } from '@18f/identity-design-system';

// Design-system progress behavior: centers the current step on narrow screens
// and sets `data-progress-overflows` on the top chrome when the stepper doesn't
// fit inline beside the logo (the design system then stacks it below the logo).
progress.on(document.body);
