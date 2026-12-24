import * as designSystem from '@18f/identity-design-system';

interface SelectOnlyBehavior {
  on(root?: HTMLElement | Document): void;
  off(root?: HTMLElement | Document): void;
}

// The design system's `comboBox` export wraps the USWDS combo box with its select-only behavior
// (`.usa-combo-box[data-select-only]`): a read-only floating field over the native select, which
// keeps the submitted name and value. The published typings don't describe the wrapper, so read
// it off the module without a static member check.
const { comboBox } = designSystem as unknown as { comboBox: SelectOnlyBehavior };

const SELECTOR = '.usa-combo-box[data-select-only]';

/**
 * The combo box hides the native select from assistive technology and moves its id onto the
 * visible field, so carry the server-rendered hint and error association (and invalid state)
 * over to that field.
 */
function carryDescription(group: Element) {
  const select = group.querySelector('select');
  const input = group.querySelector('.usa-combo-box__input');
  if (!select || !input) {
    return;
  }

  const describedBy = select.getAttribute('aria-describedby');
  if (describedBy) {
    const ids = new Set([
      ...describedBy.split(' '),
      ...(input.getAttribute('aria-describedby') || '').split(' '),
    ]);
    ids.delete('');
    input.setAttribute('aria-describedby', [...ids].join(' '));
  }

  if (select.getAttribute('aria-invalid') === 'true') {
    input.setAttribute('aria-invalid', 'true');
  }

  // A required select can't be emptied, so drop the combo box's "Remove" (clear) control, which
  // the NDS select design doesn't show.
  if (select.required) {
    group
      .querySelectorAll('.usa-combo-box__clear-input, .usa-combo-box__clear-input__wrapper')
      .forEach((element) => element.classList.add('display-none'));
  }
}

/**
 * Server-rendered NDS selects start as plain form groups (label above the native select) and
 * become floating-label groups only once the combo box takes over.
 */
function floatLabels(root: HTMLElement) {
  const groups = Array.from(root.querySelectorAll('[data-nds-floating-select]'));
  if (root.matches('[data-nds-floating-select]')) {
    groups.push(root);
  }
  groups.forEach((group) => group.classList.add('usa-input-group--floating'));
}

export function enhanceNDSSelects(root: HTMLElement = document.body) {
  floatLabels(root);
  comboBox.on(root);
  const groups = root.matches(SELECTOR) ? [root] : Array.from(root.querySelectorAll(SELECTOR));
  groups.forEach(carryDescription);
}

/**
 * Enhances NDS selects as a client-rendered app (e.g. the React document capture flow) adds them.
 */
export function observeNDSSelects(root: HTMLElement) {
  const enhanceNew = () =>
    root
      .querySelectorAll<HTMLElement>('[data-nds-floating-select]:not(.usa-input-group--floating)')
      .forEach((group) => enhanceNDSSelects(group));
  enhanceNew();
  const observer = new MutationObserver(enhanceNew);
  observer.observe(root, { childList: true, subtree: true });
  return observer;
}

export function removeNDSSelects(root: HTMLElement = document.body) {
  comboBox.off(root);
}

if (process.env.NODE_ENV !== 'test' && document.querySelector('[data-nds-floating-select]')) {
  enhanceNDSSelects();
}
