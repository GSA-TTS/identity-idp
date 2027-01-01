import { consumeIgnoreBlurValidation } from '@18f/identity-input-validation/form-submitters';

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

/**
 * Leaving an empty required field the user hasn't edited yet (e.g. one that was autofocused) is not
 * a mistake to flag. Showing the error on that blur would also shift the page during the mousedown
 * of a click elsewhere, so the click would miss its target.
 */
export const skipsBlurValidation = (control: ValidationControl) =>
  consumeIgnoreBlurValidation(control.form) ||
  (control.validity.valueMissing && !editedControls.has(control));
