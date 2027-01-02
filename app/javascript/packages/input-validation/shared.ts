const NDS_FORM_VALIDATION_READY = 'ndsFormValidationReady';
const IGNORE_BLUR_VALIDATION = 'ndsIgnoreBlurValidation';

export type ValidationControl = HTMLInputElement | HTMLSelectElement | HTMLTextAreaElement;

const SVG_NAMESPACE = 'http://www.w3.org/2000/svg';

// TODO: Not from the design-system icon catalog. Should match `NDS::IconComponent.new(icon: :error)`
// (identity-design-system nds-icons sprite `#error`).
const ERROR_ICON_PATH =
  'M11 15h2v2h-2zm0-8h2v6h-2zm.99-5C6.47 2 2 6.48 2 12s4.47 10 9.99 10C17.52 22 22 17.52 22 12S17.52 2 11.99 2M12 20c-4.42 0-8-3.58-8-8s3.58-8 8-8 8 3.58 8 8-3.58 8-8 8';

export const createErrorIcon = (): SVGSVGElement => {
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

export const ensureErrorIcon = (error: HTMLElement) => {
  if (!error.querySelector(':scope > .usa-icon')) {
    error.prepend(createErrorIcon());
  }
};

export const editedControls = new WeakSet<ValidationControl>();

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
export const focusFirstInvalidControl = (form: HTMLFormElement) => {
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
export const skipsBlurValidation = (control: ValidationControl) =>
  consumeIgnoreBlurValidation(control.form) ||
  (control.validity.valueMissing && !editedControls.has(control));

const isSubmitter = (element: Element | null): boolean =>
  (element instanceof HTMLButtonElement || element instanceof HTMLInputElement) &&
  element.type === 'submit';

/**
 * Pressing a submit button blurs the field first. Its error would appear during the mousedown
 * and push the button out from under the pointer, so the click would miss. Submitting validates
 * every field, so skip the validation of that blur.
 */
export const skipBlurValidationOnSubmit = (form: HTMLFormElement) => {
  if (form.dataset[NDS_FORM_VALIDATION_READY] === 'true') {
    return;
  }

  form.dataset[NDS_FORM_VALIDATION_READY] = 'true';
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
