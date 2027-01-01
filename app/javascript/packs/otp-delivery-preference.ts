import { t } from '@18f/identity-i18n';
import type { PhoneInputElement } from '@18f/identity-phone-input';

/**
 * Returns the OTP delivery preference element.
 */
const getOTPDeliveryMethodContainer = (): HTMLElement =>
  document.querySelector<HTMLElement>('.js-otp-delivery-preferences')!;

const getOTPDeliveryMethods = () =>
  Array.from(document.querySelectorAll<HTMLInputElement>('.js-otp-delivery-preference'));

/**
 * Methods the page was rendered with as disabled (during a vendor outage), which stay disabled
 * whatever the selected country supports.
 */
const unavailableMethods = new Set(getOTPDeliveryMethods().filter((method) => method.disabled));

/**
 * Returns true if the delivery option is valid for the selected option, or false otherwise.
 */
const isDeliveryOptionSupported = (delivery: string, selectedOption: HTMLOptionElement): boolean =>
  selectedOption.getAttribute(`data-supports-${delivery}`) !== 'false';

const getHintTextForDisabledDeliveryOption = (
  delivery: string,
  location: string,
): string | undefined =>
  // i18n-tasks-use t('two_factor_authentication.otp_delivery_preference.voice_unsupported')
  // i18n-tasks-use t('two_factor_authentication.otp_delivery_preference.sms_unsupported')
  t(`two_factor_authentication.otp_delivery_preference.${delivery}_unsupported`, { location });

function setHintText(hintText?: string) {
  const hintElement = document.querySelector<HTMLElement>('#otp_delivery_preference_instruction');
  if (!hintElement) {
    return;
  }

  // NDS (Product Flows) shows no default instruction under the delivery options, only the
  // conditional "unsupported" message; the element opts in with data-hide-default-instruction.
  if (hintElement.hasAttribute('data-hide-default-instruction')) {
    hintElement.textContent = hintText ?? '';
    hintElement.hidden = !hintText;
    return;
  }

  hintElement.textContent =
    hintText ?? t('two_factor_authentication.otp_delivery_preference.instruction');
}

/**
 * Returns true if all inputs are disabled, or false otherwise.
 */
const isAllDisabled = (inputs: HTMLInputElement[]): boolean =>
  inputs.every((input) => input.disabled);

/**
 * Returns the next non-disabled input in the set of inputs, if one exists.
 */
const getFirstEnabledInput = (inputs: HTMLInputElement[]): HTMLInputElement | undefined =>
  inputs.find((input) => !input.disabled);

/**
 * Toggles the delivery preferences selection visible or hidden.
 *
 * @param isVisible Whether the selection element should be visible.
 */
const toggleDeliveryPreferencesVisible = (isVisible: boolean) =>
  getOTPDeliveryMethodContainer().classList.toggle('display-none', !isVisible);

function updateOTPDeliveryMethods(event: Event) {
  if (!(event.target instanceof HTMLSelectElement)) {
    return;
  }

  const { target: select, currentTarget } = event;
  const { textInput } = currentTarget as PhoneInputElement;
  if (!textInput) {
    return;
  }

  const selectedOption = select.options[select.selectedIndex];
  const methods = getOTPDeliveryMethods();
  setHintText();

  const location = selectedOption.dataset.countryName!;

  methods.forEach((method) => {
    const delivery = method.value;
    const isSupported = isDeliveryOptionSupported(delivery, selectedOption);
    method.disabled = !isSupported || unavailableMethods.has(method);
    if (!isSupported) {
      setHintText(getHintTextForDisabledDeliveryOption(delivery, location));
    }
  });

  // Once every method reflects the new country, keep one of its supported methods selected. This
  // includes a method that was disabled for the previous country.
  if (!methods.some((method) => method.checked && !method.disabled)) {
    methods.forEach((method) => {
      method.checked = false;
    });
    const nextEnabledInput = getFirstEnabledInput(methods);
    if (nextEnabledInput) {
      nextEnabledInput.checked = true;
    }
  }

  const isAllMethodsDisabled = isAllDisabled(methods);
  toggleDeliveryPreferencesVisible(!isAllMethodsDisabled);
}

document.querySelectorAll('lg-phone-input').forEach((phoneInput) => {
  phoneInput.addEventListener('change', updateOTPDeliveryMethods);
});
