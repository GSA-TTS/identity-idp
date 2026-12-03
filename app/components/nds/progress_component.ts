import { progress } from '@18f/identity-design-system';

// Design-system progress behavior: centers the current step on narrow screens
// and sets `data-progress-fits` on the top chrome when the stepper fits inline
// beside the logo (otherwise the design system stacks it below the logo).
progress.on(document.body);
