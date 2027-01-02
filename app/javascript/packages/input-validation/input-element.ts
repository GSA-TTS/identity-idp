import {
  editedControls,
  ensureErrorIcon,
  focusFirstInvalidControl,
  skipBlurValidationOnSubmit,
  skipsBlurValidation,
} from '@18f/identity-input-validation/shared';
import type { ValidationControl } from '@18f/identity-input-validation/shared';

const NDS_VALIDATION_READY = 'ndsValidationReady';
const NDS_OVERFLOW_SCROLL_FADE_READY = 'ndsOverflowScrollFadeReady';
const OVERFLOW_FADE_THRESHOLD = 1;
/** A checkbox whose own input is off screen, so the browser's message would have nowhere to show. */
const CHECKBOX_FIELD_SELECTOR = '[data-nds-checkbox-field]';
/** Controls that show an NDS error in place of the browser's validation message. */
const NDS_CONTROL_SELECTOR = `.usa-input__control, ${CHECKBOX_FIELD_SELECTOR} input[type='checkbox']`;
const VALIDATION_CONTROL_SELECTOR = `${NDS_CONTROL_SELECTOR}, .validated-field__input`;
/** Wrapper holding an NDS control with its label, `data-nds-validation-messages` and error region. */
const FIELD_CONTAINER_SELECTOR = `.usa-input, .input-otp, ${CHECKBOX_FIELD_SELECTOR}`;
const FIELD_SHELL_SELECTOR = '.usa-input__phone-shell, .usa-input__shell, .input-otp__shell';

const syncPasswordToggle = (input: HTMLInputElement, button: HTMLButtonElement) => {
  const showIcon = button.querySelector('[data-nds-password-icon-show]');
  const hideIcon = button.querySelector('[data-nds-password-icon-hide]');
  const isPassword = input.type === 'password';
  const label = isPassword ? button.dataset.labelShow : button.dataset.labelHide;

  showIcon?.toggleAttribute('hidden', !isPassword);
  hideIcon?.toggleAttribute('hidden', isPassword);

  if (label) {
    button.setAttribute('aria-label', label);
  }

  button.setAttribute('aria-pressed', String(!isPassword));
};

const passwordInputForToggle = (button: HTMLButtonElement) => {
  const controls = button.getAttribute('aria-controls');
  const byId = controls ? document.getElementById(controls) : null;
  return byId instanceof HTMLInputElement ? byId : null;
};

/** Password toggles in the same form stay in sync (password + confirmation). */
const relatedPasswordToggles = (button: HTMLButtonElement) => {
  const scope: ParentNode = button.closest('form') ?? document;
  return Array.from(scope.querySelectorAll<HTMLButtonElement>('[data-nds-password-toggle]'));
};

const savedInputSelection = (input: HTMLInputElement) => ({
  start: input.selectionStart ?? input.value.length,
  end: input.selectionEnd ?? input.value.length,
  direction: input.selectionDirection,
});

const restoreInputSelection = (
  input: HTMLInputElement,
  selection: ReturnType<typeof savedInputSelection>,
) => {
  const apply = () =>
    input.setSelectionRange(selection.start, selection.end, selection.direction ?? undefined);

  if (document.activeElement !== input) {
    input.focus({ preventScroll: true });
  }

  apply();
  requestAnimationFrame(apply);
};

const bindPasswordToggle = (button: HTMLButtonElement) => {
  if (button.dataset.ndsPasswordToggleReady === 'true') {
    return;
  }

  const input = passwordInputForToggle(button);
  if (!input) {
    return;
  }

  button.dataset.ndsPasswordToggleReady = 'true';
  syncPasswordToggle(input, button);

  let selectionOnPointerDown: ReturnType<typeof savedInputSelection> | null = null;

  button.addEventListener('mousedown', (event) => {
    event.preventDefault();
    selectionOnPointerDown = savedInputSelection(input);
  });

  button.addEventListener('click', () => {
    const selection = selectionOnPointerDown ?? savedInputSelection(input);
    selectionOnPointerDown = null;
    const nextType = input.type === 'password' ? 'text' : 'password';

    relatedPasswordToggles(button).forEach((relatedButton) => {
      const relatedInput = passwordInputForToggle(relatedButton);
      if (!relatedInput) {
        return;
      }
      relatedInput.type = nextType;
      syncPasswordToggle(relatedInput, relatedButton);
    });

    restoreInputSelection(input, selection);
  });
};

export const enhancePasswordToggles = (root: ParentNode = document) => {
  root
    .querySelectorAll<HTMLButtonElement>('[data-nds-password-toggle]')
    .forEach(bindPasswordToggle);
};

/**
 * Inputs are not CSS scroll containers, so scroll state is flagged here; the
 * fade itself is rendered by CSS overlays on the shell.
 */
export const syncOverflowScrollFade = (element: HTMLElement) => {
  const shell = element.closest('.usa-input__phone-body, .usa-input__shell');
  if (!shell) {
    return;
  }

  const { scrollWidth, clientWidth, scrollLeft } = element;
  const maxScroll = scrollWidth - clientWidth;
  const hasOverflow = maxScroll > OVERFLOW_FADE_THRESHOLD;

  shell.toggleAttribute('data-nds-fade-start', hasOverflow && scrollLeft > OVERFLOW_FADE_THRESHOLD);
  shell.toggleAttribute(
    'data-nds-fade-end',
    hasOverflow && scrollLeft < maxScroll - OVERFLOW_FADE_THRESHOLD,
  );
};

const bindOverflowScrollFade = (element: HTMLElement) => {
  if (element.dataset[NDS_OVERFLOW_SCROLL_FADE_READY] === 'true') {
    return;
  }

  element.dataset[NDS_OVERFLOW_SCROLL_FADE_READY] = 'true';

  const sync = () => syncOverflowScrollFade(element);
  element.addEventListener('input', sync);
  element.addEventListener('scroll', sync);
  element.addEventListener('focus', sync);

  if (typeof ResizeObserver !== 'undefined') {
    const observer = new ResizeObserver(sync);
    observer.observe(element);
  }

  sync();
};

export const enhanceOverflowScrollFade = (root: ParentNode = document) => {
  root.querySelectorAll<HTMLElement>('.usa-input__control').forEach(bindOverflowScrollFade);
};

const ERROR_INNER_CLASS = 'usa-input__error-inner';
const VISIBLE_ERROR_CLASS = 'usa-input__error--visible';

const descriptorIdRefs = (input: ValidationControl) =>
  input.getAttribute('aria-describedby')?.split(' ').filter(Boolean) || [];

const fieldContainer = (input: ValidationControl) => input.closest(FIELD_CONTAINER_SELECTOR);

const existingErrorForInput = (input: ValidationControl) =>
  fieldContainer(input)?.querySelector<HTMLElement>('.usa-input__error') || null;

const errorIdForInput = (input: ValidationControl, errorMessage?: HTMLElement | null) => {
  if (errorMessage?.id) {
    return errorMessage.id;
  }

  const baseId = input.id || input.name || 'field';
  return `${baseId}_nds_error`;
};

const setInputDescribedBy = (input: ValidationControl, errorId: string, hasError: boolean) => {
  const idRefs = descriptorIdRefs(input).filter((idRef) => idRef !== errorId);
  if (hasError) {
    idRefs.push(errorId);
  }

  if (idRefs.length) {
    input.setAttribute('aria-describedby', idRefs.join(' '));
  } else {
    input.removeAttribute('aria-describedby');
  }
};

const ensureErrorInner = (error: HTMLElement) => {
  let inner = error.querySelector<HTMLElement>(`.${ERROR_INNER_CLASS}`);
  if (!inner) {
    inner = document.createElement('span');
    inner.className = ERROR_INNER_CLASS;
    inner.textContent = error.textContent;
    error.replaceChildren(inner);
  }
  error.classList.add('usa-error-message');
  ensureErrorIcon(error);
  return inner;
};

const insertErrorMessage = (input: ValidationControl, errorMessage: HTMLElement) => {
  const container = fieldContainer(input);
  if (!container) {
    return;
  }

  // The error sits directly below the field, as in every NDS control (and the select-only combo
  // box the design system renders), under the label and hint above it.
  const inputShell = container.querySelector(FIELD_SHELL_SELECTOR);
  if (inputShell) {
    inputShell.insertAdjacentElement('afterend', errorMessage);
  } else {
    container.appendChild(errorMessage);
  }
};

const getOrCreateErrorMessage = (input: ValidationControl) => {
  const existing = existingErrorForInput(input);
  if (existing) {
    return existing;
  }

  const errorMessage = document.createElement('p');
  errorMessage.className = 'usa-input__error';
  errorMessage.id = errorIdForInput(input);
  errorMessage.setAttribute('aria-live', 'polite');
  errorMessage.setAttribute('data-nds-error', '');
  ensureErrorInner(errorMessage);
  insertErrorMessage(input, errorMessage);

  return errorMessage;
};

const setNdsInputValidationMessage = (input: ValidationControl, message = '') => {
  const existingErrorMessage = existingErrorForInput(input);
  const errorId = errorIdForInput(input, existingErrorMessage);
  const hasError = Boolean(message);

  input.setAttribute('aria-invalid', String(hasError));
  setInputDescribedBy(input, errorId, hasError);

  if (hasError) {
    const errorMessage = getOrCreateErrorMessage(input);
    if (errorMessage) {
      errorMessage.id = errorId;
      ensureErrorInner(errorMessage).textContent = message;
      errorMessage.classList.add(VISIBLE_ERROR_CLASS);
      errorMessage.classList.remove('display-none');
      errorMessage.hidden = false;
    }
  } else if (existingErrorMessage) {
    ensureErrorInner(existingErrorMessage).textContent = '';
    existingErrorMessage.classList.remove(VISIBLE_ERROR_CLASS);
    existingErrorMessage.hidden = true;
  }
};

const validationMessagesForInput = (input: ValidationControl): Record<string, string> => {
  const raw = fieldContainer(input)?.getAttribute('data-nds-validation-messages');
  if (!raw) {
    return {};
  }

  try {
    return JSON.parse(raw);
  } catch {
    return {};
  }
};

const validationMessageForInput = (input: ValidationControl) => {
  if (input.validity.valid) {
    return '';
  }

  const messages = validationMessagesForInput(input);
  const { validity } = input;
  const keys: (keyof ValidityState)[] = [
    'valueMissing',
    'typeMismatch',
    'patternMismatch',
    'badInput',
    'tooShort',
    'tooLong',
    'rangeUnderflow',
    'rangeOverflow',
    'stepMismatch',
  ];

  for (const key of keys) {
    if (validity[key] && messages[key]) {
      return messages[key];
    }
  }

  return input.validationMessage;
};

const validateNdsInput = (input: ValidationControl, { focus = false } = {}) => {
  const message = validationMessageForInput(input);
  setNdsInputValidationMessage(input, message);

  if (message && focus && input.form) {
    focusFirstInvalidControl(input.form);
  }

  return !message;
};

const bindInputValidation = (input: ValidationControl) => {
  if (input.dataset[NDS_VALIDATION_READY] === 'true') {
    return;
  }

  input.dataset[NDS_VALIDATION_READY] = 'true';
  input.addEventListener('blur', () => {
    if (skipsBlurValidation(input)) {
      return;
    }
    validateNdsInput(input);
  });
  // Clear stale errors while typing; full messages surface on blur / invalid.
  const clearValidationMessage = () => {
    editedControls.add(input);
    setNdsInputValidationMessage(input, '');
  };
  input.addEventListener('input', clearValidationMessage);
  input.addEventListener('change', clearValidationMessage);
  input.addEventListener('invalid', (event) => {
    event.preventDefault();
    validateNdsInput(input, { focus: true });
  });
};

const NDS_PASSWORD_MATCH_READY = 'ndsPasswordMatchReady';

const namedPasswordControl = (form: HTMLFormElement, name: 'password' | 'password_confirmation') =>
  form.querySelector<HTMLInputElement>(
    `.usa-input--password .usa-input__control[name$="[${name}]"], .usa-input--password .usa-input__control[name="${name}"]`,
  );

/**
 * Mirror of lg-password-confirmation: only sets constraint validity.
 * Messaging comes from the generic usa-input validation.
 */
const bindPasswordMatchValidation = (form: HTMLFormElement) => {
  if (form.dataset[NDS_PASSWORD_MATCH_READY] === 'true') {
    return;
  }

  const password = namedPasswordControl(form, 'password');
  const confirmation = namedPasswordControl(form, 'password_confirmation');
  if (!password || !confirmation) {
    return;
  }

  form.dataset[NDS_PASSWORD_MATCH_READY] = 'true';

  const sync = () => {
    const mismatch =
      Boolean(password.value) &&
      Boolean(confirmation.value) &&
      password.value !== confirmation.value;
    const message = mismatch
      ? validationMessagesForInput(confirmation).customError || confirmation.validationMessage
      : '';
    confirmation.setCustomValidity(message);
  };

  password.addEventListener('input', sync);
  confirmation.addEventListener('input', sync);
  sync();
};

/**
 * Submit buttons always stay enabled. The form keeps native constraint validation (no
 * `novalidate`), so pressing submit or Enter with an invalid field fires `invalid` on each invalid
 * control before any `submit` listener runs (reCAPTCHA, spinner buttons). Each NDS control cancels
 * the browser bubble, shows its own error message and moves focus to the first invalid field.
 */
const bindFormValidation = (form: HTMLFormElement) => {
  bindPasswordMatchValidation(form);
  skipBlurValidationOnSubmit(form);
};

export const enhanceInputValidation = (root: ParentNode = document) => {
  const controls = Array.from(
    root.querySelectorAll<ValidationControl>(VALIDATION_CONTROL_SELECTOR),
  );

  // Only controls with an NDS error region take over the browser's validation message.
  controls
    .filter((control) => control.matches(NDS_CONTROL_SELECTOR) && !!fieldContainer(control))
    .forEach(bindInputValidation);

  const forms = new Set<HTMLFormElement>();
  controls.forEach((control) => {
    if (control.form) {
      forms.add(control.form);
    }
  });
  forms.forEach(bindFormValidation);
};

export const normalizeInputErrors = (root: ParentNode = document) => {
  root.querySelectorAll<HTMLElement>('.usa-input__error').forEach((error) => {
    const inner = ensureErrorInner(error);
    const hasText = (inner.textContent?.trim().length ?? 0) > 0;
    error.classList.toggle(VISIBLE_ERROR_CLASS, hasText);
    if (!hasText) {
      inner.textContent = '';
    }
  });
};

enhancePasswordToggles();
enhanceOverflowScrollFade();
normalizeInputErrors();
enhanceInputValidation();
