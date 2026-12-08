import * as designSystem from '@18f/identity-design-system';

interface NDSBehavior {
  on(root?: ParentNode): void;
  off(): void;
}

// `authEntry` ships in the design system's next release; until the published
// package and typings include it, read it off the module and skip it when absent.
const { authEntry } = designSystem as unknown as { authEntry?: NDSBehavior };

authEntry?.on(document.body);
