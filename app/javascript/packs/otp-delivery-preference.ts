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
 * Delivery options the page arrived with disabled, because of a vendor outage. No country makes them
 * available.
 */
const unavailableMethods = new Set(getOTPDeliveryMethods().filter((method) => method.disabled));

/**
 * Returns true if the delivery option is valid for the selected option, or false otherwise.
 */
const isDeliveryOptionSupported = (delivery: string, selectedOption: HTMLElement): boolean =>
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

/**
 * Returns the element that describes the selected country: the selected option of the phone
 * input's country select, or the checked country radio of the NDS phone input.
 */
function getSelectedCountry(event: Event): HTMLElement | undefined {
  const { target, currentTarget } = event;
  if (target instanceof HTMLSelectElement) {
    const { textInput } = currentTarget as PhoneInputElement;
    return textInput ? target.options[target.selectedIndex] : undefined;
  }

  if (target instanceof HTMLInputElement && target.hasAttribute('data-nds-phone-country')) {
    return target;
  }

  return undefined;
}

function updateOTPDeliveryMethods(event: Event) {
  const selectedOption = getSelectedCountry(event);
  if (!selectedOption) {
    return;
  }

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

  // Choose once every option is up to date, so that there is always a choice if one is possible.
  if (!methods.some((method) => method.checked && !method.disabled)) {
    const nextInput = getFirstEnabledInput(methods);
    methods.forEach((method) => {
      method.checked = method === nextInput;
    });
  }

  const isAllMethodsDisabled = isAllDisabled(methods);
  toggleDeliveryPreferencesVisible(!isAllMethodsDisabled);
  if (isAllMethodsDisabled) {
    setHintText(
      t('two_factor_authentication.otp_delivery_preference.no_supported_options', { location }),
    );
  }
}

document.querySelectorAll('lg-phone-input, [data-nds-phone]').forEach((phoneInput) => {
  phoneInput.addEventListener('change', updateOTPDeliveryMethods);
});
