import {
  AsYouType,
  isValidNumber,
  isValidNumberForRegion,
  parsePhoneNumberFromString,
} from 'libphonenumber-js';
import type { CountryCode } from 'libphonenumber-js';

const DEFAULT_COUNTRY: CountryCode = 'US';
const NDS_VALIDATION_READY = 'ndsValidationReady';
const NDS_FORM_VALIDATION_READY = 'ndsFormValidationReady';
const IGNORE_BLUR_VALIDATION = 'ndsIgnoreBlurValidation';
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

type ValidationControl = HTMLInputElement | HTMLSelectElement | HTMLTextAreaElement;

const SVG_NAMESPACE = 'http://www.w3.org/2000/svg';

// TODO: Not from the design-system icon catalog. Should match `NDS::IconComponent.new(icon: :error)`
// (identity-design-system nds-icons sprite `#error`).
const ERROR_ICON_PATH =
  'M11 15h2v2h-2zm0-8h2v6h-2zm.99-5C6.47 2 2 6.48 2 12s4.47 10 9.99 10C17.52 22 22 17.52 22 12S17.52 2 11.99 2M12 20c-4.42 0-8-3.58-8-8s3.58-8 8-8 8 3.58 8 8-3.58 8-8 8';

const createErrorIcon = (): SVGSVGElement => {
  const icon = document.createElementNS(SVG_NAMESPACE, 'svg');
  icon.setAttribute('class', 'usa-icon');
  icon.setAttribute('width', '24');
  icon.setAttribute('height', '24');
  icon.setAttribute('viewBox', '0 0 24 24');
  icon.setAttribute('fill', 'none');
  icon.setAttribute('focusable', 'false');
  icon.setAttribute('aria-hidden', 'true');
  const path = document.createElementNS(SVG_NAMESPACE, 'path');
  path.setAttribute('fill', 'currentColor');
  path.setAttribute('d', ERROR_ICON_PATH);
  icon.appendChild(path);
  return icon;
};

const ensureErrorIcon = (error: HTMLElement) => {
  if (!error.querySelector(':scope > .usa-icon')) {
    error.prepend(createErrorIcon());
  }
};

const editedControls = new WeakSet<ValidationControl>();

/** True once, when blur was caused by pressing one of the form's submit buttons. */
const consumeIgnoreBlurValidation = (form: HTMLFormElement | null | undefined) => {
  if (!form || form.dataset[IGNORE_BLUR_VALIDATION] !== 'true') {
    return false;
  }

  delete form.dataset[IGNORE_BLUR_VALIDATION];
  return true;
};

const isValidationControl = (element: Element): element is ValidationControl =>
  element instanceof HTMLInputElement ||
  element instanceof HTMLSelectElement ||
  element instanceof HTMLTextAreaElement;

const firstInvalidControl = (form: HTMLFormElement) =>
  Array.from(form.elements).find(
    (element): element is ValidationControl =>
      isValidationControl(element) && element.willValidate && !element.validity.valid,
  );

/** The select-only combo box moves its native select off screen behind a visible field. */
const focusTarget = (control: ValidationControl | undefined): HTMLElement | null | undefined =>
  (control instanceof HTMLSelectElement &&
    control
      .closest('.usa-combo-box[data-select-only]')
      ?.querySelector<HTMLInputElement>('.usa-combo-box__input')) ||
  control;

const pendingFocusForms = new WeakSet<HTMLFormElement>();

/**
 * Moves focus to the form's first invalid field once the browser has fired `invalid` on every
 * invalid field of a submit attempt. The browser itself focuses the first field whose `invalid`
 * event wasn't canceled (a native checkbox, say), which may come after an NDS field.
 */
const focusFirstInvalidControl = (form: HTMLFormElement) => {
  if (pendingFocusForms.has(form)) {
    return;
  }

  pendingFocusForms.add(form);
  setTimeout(() => {
    pendingFocusForms.delete(form);
    const target = focusTarget(firstInvalidControl(form));
    if (target && document.activeElement !== target) {
      target.focus();
    }
  });
  focusTarget(firstInvalidControl(form))?.focus();
};

/**
 * Leaving an empty required field the user hasn't edited yet (e.g. one that was autofocused) is not
 * a mistake to flag. Showing the error on that blur would also shift the page during the mousedown
 * of a click elsewhere, so the click would miss its target. The same goes for a blur caused by
 * pressing a submit button: submitting validates every field anyway.
 */
const skipsBlurValidation = (control: ValidationControl) =>
  consumeIgnoreBlurValidation(control.form) ||
  (control.validity.valueMissing && !editedControls.has(control));

const digitCount = (value: string) => value.replace(/\D/g, '').length;

const caretPositionAfterDigits = (value: string, count: number) => {
  if (count <= 0) {
    return 0;
  }

  let seen = 0;
  for (let i = 0; i < value.length; i += 1) {
    if (/\d/.test(value[i])) {
      seen += 1;
      if (seen === count) {
        return i + 1;
      }
    }
  }

  return value.length;
};

export const formatPhoneInput = (
  phoneField: HTMLInputElement,
  country: CountryCode,
  { preserveCaret = true } = {},
) => {
  const before = phoneField.value;
  const caret = phoneField.selectionStart ?? before.length;
  const digitsBeforeCaret = digitCount(before.slice(0, caret));
  const after = new AsYouType(country).input(before);

  if (after === before) {
    return;
  }

  phoneField.value = after;

  if (preserveCaret && document.activeElement === phoneField) {
    const next = caretPositionAfterDigits(after, digitsBeforeCaret);
    phoneField.setSelectionRange(next, next);
  }
};

const syncDialCode = (countrySelect: HTMLSelectElement) => {
  const dialCode = countrySelect
    .closest('.usa-input__country-shell')
    ?.querySelector('[data-nds-phone-country-value]');
  const option = countrySelect.options[countrySelect.selectedIndex];
  if (dialCode && option) {
    dialCode.textContent = option.dataset.dialCode || '';
  }
};

const bindPhoneInput = (phoneField: HTMLInputElement) => {
  if (phoneField.dataset.ndsPhoneInputReady === 'true') {
    return;
  }
  phoneField.dataset.ndsPhoneInputReady = 'true';

  const countrySelect = phoneField
    .closest('.usa-input')
    ?.querySelector<HTMLSelectElement>('[data-nds-phone-country]');
  const country = () => (countrySelect?.value || DEFAULT_COUNTRY) as CountryCode;

  phoneField.addEventListener('input', () => formatPhoneInput(phoneField, country()));
  countrySelect?.addEventListener('change', () => {
    syncDialCode(countrySelect);
    formatPhoneInput(phoneField, country(), { preserveCaret: false });
  });

  if (countrySelect) {
    syncDialCode(countrySelect);
  }
  if (phoneField.value.trim()) {
    formatPhoneInput(phoneField, country(), { preserveCaret: false });
  }
};

export const enhancePhoneInputs = (root: ParentNode = document) => {
  root.querySelectorAll<HTMLInputElement>('[data-nds-phone-input]').forEach(bindPhoneInput);
};

const NDS_PHONE_GROUP_READY = 'ndsPhoneGroupReady';

interface NdsPhoneMessages {
  valueMissing?: string;
  invalidUs?: string;
  invalidInternational?: string;
  failedNumber?: string;
}

const parsePhoneMessages = (group: HTMLElement): NdsPhoneMessages => {
  try {
    return JSON.parse(group.dataset.ndsPhoneMessages || '{}');
  } catch {
    return {};
  }
};

/** E.164 numbers that already failed verification and must not be resubmitted. */
const parseFailedNumbers = (group: HTMLElement): string[] => {
  try {
    const parsed = JSON.parse(group.dataset.ndsPhoneFailedNumbers || '[]');
    return Array.isArray(parsed) ? parsed : [];
  } catch {
    return [];
  }
};

/**
 * Enhances the `.usa-phone-input-group` (`.usa-phone-input` pill + `<details>`
 * country picker) with as-you-type formatting and libphonenumber validation,
 * rendering inline errors into the group's `[data-nds-phone-error]` region
 * instead of the native validation bubble. Works with JavaScript disabled: the
 * radio picker still submits and native `required` still applies.
 */
const bindNdsPhoneGroup = (group: HTMLElement) => {
  if (group.dataset[NDS_PHONE_GROUP_READY] === 'true') {
    return;
  }

  const field = group.querySelector<HTMLInputElement>('.usa-phone-input__input');
  if (!field) {
    return;
  }

  group.dataset[NDS_PHONE_GROUP_READY] = 'true';

  const details = group.querySelector<HTMLDetailsElement>('.usa-phone-input__country');
  const dial = group.querySelector<HTMLElement>('[data-nds-phone-dial]');
  const radios = Array.from(group.querySelectorAll<HTMLInputElement>('[data-nds-phone-country]'));
  const errorRegion = group.querySelector<HTMLElement>('[data-nds-phone-error]');
  const messages = parsePhoneMessages(group);
  const failedNumbers = parseFailedNumbers(group);

  const country = () =>
    (radios.find((radio) => radio.checked)?.value || DEFAULT_COUNTRY) as CountryCode;

  const renderError = (message: string) => {
    field.setAttribute('aria-invalid', String(Boolean(message)));
    if (!errorRegion) {
      return;
    }
    // The region is the hidden wrapper; the message renders into its
    // `.usa-error-message` child (which sets `display`, so it can't carry `hidden`).
    const errorText = errorRegion.querySelector<HTMLElement>('.usa-error-message') ?? errorRegion;
    errorText.textContent = message;
    if (message) {
      errorText.prepend(createErrorIcon());
    }
    errorRegion.hidden = !message;
  };

  const invalidFormatMessage = () =>
    (country() === 'US' ? messages.invalidUs : messages.invalidInternational) || '';

  const syncCustomValidity = () => {
    const value = field.value.trim();
    if (!value) {
      // Empty is governed by the native `required` constraint (valueMissing).
      field.setCustomValidity('');
      return;
    }
    const region = country();
    const invalid = !isValidNumberForRegion(value, region) || !isValidNumber(value, region);
    if (invalid) {
      field.setCustomValidity(invalidFormatMessage());
      return;
    }
    const e164 = parsePhoneNumberFromString(value, region)?.number;
    const failed = Boolean(e164 && failedNumbers.includes(e164));
    field.setCustomValidity(failed ? messages.failedNumber || invalidFormatMessage() : '');
  };

  const validate = () => {
    syncCustomValidity();
    if (field.validity.valid) {
      renderError('');
    } else if (field.validity.valueMissing) {
      renderError(messages.valueMissing || field.validationMessage);
    } else {
      renderError(field.validationMessage);
    }
    return field.validity.valid;
  };

  field.addEventListener('input', () => {
    editedControls.add(field);
    formatPhoneInput(field, country());
    syncCustomValidity();
    if (field.validity.valid) {
      renderError('');
    }
  });

  field.addEventListener('blur', () => {
    if (skipsBlurValidation(field)) {
      return;
    }
    validate();
  });

  field.addEventListener('invalid', (event) => {
    event.preventDefault();
    validate();
    if (field.form) {
      focusFirstInvalidControl(field.form);
    } else {
      field.focus();
    }
  });

  // Arrow keys move the checked radio and fire `change` at every step, so the list stays open
  // while the keyboard browses it and closes on Enter, Escape or when focus leaves it.
  let keyboardSelection = false;

  radios.forEach((radio) => {
    radio.addEventListener('keydown', (event) => {
      keyboardSelection = event.key.startsWith('Arrow');
    });
    radio.addEventListener('keyup', () => {
      keyboardSelection = false;
    });
    radio.addEventListener('change', () => {
      if (dial) {
        dial.textContent = radio.dataset.dial || '';
      }
      if (details && !keyboardSelection) {
        details.open = false;
      }
      keyboardSelection = false;
      formatPhoneInput(field, country(), { preserveCaret: false });
      syncCustomValidity();
      if (field.validity.valid) {
        renderError('');
      }
    });
  });

  if (details) {
    document.addEventListener('click', (event) => {
      if (details.open && !details.contains(event.target as Node)) {
        details.open = false;
      }
    });
    details.addEventListener('keydown', (event) => {
      const { key, target } = event as KeyboardEvent;
      const onCountry = radios.includes(target as HTMLInputElement);
      if (key === 'Escape' || (key === 'Enter' && onCountry)) {
        if (key === 'Enter') {
          // Enter confirms the country; it shouldn't also submit the form without a number.
          event.preventDefault();
        }
        details.open = false;
        details.querySelector<HTMLElement>('.usa-phone-input__country-toggle')?.focus();
      }
    });
    details.addEventListener('focusout', (event) => {
      const next = (event as FocusEvent).relatedTarget as Node | null;
      if (details.open && next && !details.contains(next)) {
        details.open = false;
      }
    });
  }

  if (field.value.trim()) {
    formatPhoneInput(field, country(), { preserveCaret: false });
    syncCustomValidity();
  }
};

export const enhanceNdsPhoneGroups = (root: ParentNode = document) => {
  root.querySelectorAll<HTMLElement>('.usa-phone-input-group[data-nds-phone]').forEach((group) => {
    bindNdsPhoneGroup(group);
    const form = group.querySelector<HTMLInputElement>('.usa-phone-input__input')?.form;
    if (form) {
      // eslint-disable-next-line @typescript-eslint/no-use-before-define
      bindFormValidation(form);
    }
  });
};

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

const isSubmitter = (element: Element | null): boolean =>
  (element instanceof HTMLButtonElement || element instanceof HTMLInputElement) &&
  element.type === 'submit';

/**
 * Submit buttons always stay enabled. The form keeps native constraint validation (no
 * `novalidate`), so pressing submit or Enter with an invalid field fires `invalid` on each invalid
 * control before any `submit` listener runs (reCAPTCHA, spinner buttons). Each NDS control cancels
 * the browser bubble, shows its own error message and moves focus to the first invalid field.
 */
const bindFormValidation = (form: HTMLFormElement) => {
  bindPasswordMatchValidation(form);

  if (form.dataset[NDS_FORM_VALIDATION_READY] === 'true') {
    return;
  }

  form.dataset[NDS_FORM_VALIDATION_READY] = 'true';
  // Pressing a submit button blurs the field first. Its error would appear during the mousedown
  // and push the button out from under the pointer, so the click would miss. Submitting validates
  // every field, so skip the validation of that blur.
  form.addEventListener(
    'mousedown',
    ({ target }) => {
      const submitter = target instanceof Element ? target.closest('button, input') : null;
      if (isSubmitter(submitter)) {
        form.dataset[IGNORE_BLUR_VALIDATION] = 'true';
        // Blur runs synchronously during mousedown; clear leftovers after that turn.
        requestAnimationFrame(() => {
          delete form.dataset[IGNORE_BLUR_VALIDATION];
        });
      } else {
        delete form.dataset[IGNORE_BLUR_VALIDATION];
      }
    },
    true,
  );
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

enhancePhoneInputs();
enhanceNdsPhoneGroups();
enhancePasswordToggles();
enhanceOverflowScrollFade();
normalizeInputErrors();
enhanceInputValidation();
