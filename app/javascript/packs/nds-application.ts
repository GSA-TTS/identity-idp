import { animatedMedia, popoverMenu } from '@18f/identity-design-system';

// Behaviors that only NDS layouts need. They are kept out of the `application` pack so that
// legacy pages don't download them.
const components = [animatedMedia, popoverMenu];
components.forEach((component) => component.on());
