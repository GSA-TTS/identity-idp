import {
  AsYouType,
  isValidNumber,
  isValidNumberForRegion,
  parsePhoneNumberFromString,
} from 'libphonenumber-js';
import type { CountryCode } from 'libphonenumber-js';
import {
  createErrorIcon,
  editedControls,
  skipsBlurValidation,
} from '@18f/identity-input-validation/shared';

const DEFAULT_COUNTRY: CountryCode = 'US';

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
    field.focus();
  });

  radios.forEach((radio) => {
    radio.addEventListener('change', () => {
      if (dial) {
        dial.textContent = radio.dataset.dial || '';
      }
      if (details) {
        details.open = false;
      }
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
      if ((event as KeyboardEvent).key === 'Escape') {
        details.open = false;
        details.querySelector<HTMLElement>('.usa-phone-input__country-toggle')?.focus();
      }
    });
  }

  if (field.value.trim()) {
    formatPhoneInput(field, country(), { preserveCaret: false });
  }
};

export const enhanceNdsPhoneGroups = (root: ParentNode = document) => {
  root
    .querySelectorAll<HTMLElement>('.usa-phone-input-group[data-nds-phone]')
    .forEach(bindNdsPhoneGroup);
};

enhancePhoneInputs();
enhanceNdsPhoneGroups();
