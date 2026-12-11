import { getAssetPath } from '@18f/identity-assets';

interface NDSErrorMessageProps {
  /**
   * Id the field references from `aria-describedby` while the message shows.
   */
  id: string;

  /**
   * Message to show. The region stays hidden while empty.
   */
  children?: string;
}

/**
 * NDS input validation message, in the markup of `NDS::InputComponent`'s `[data-nds-error]` region:
 * the design system's error status icon followed by the message.
 */
function NDSErrorMessage({ id, children }: NDSErrorMessageProps) {
  return (
    <p
      id={id}
      className={['usa-input__error usa-error-message', children && 'usa-input__error--visible']
        .filter(Boolean)
        .join(' ')}
      data-nds-error=""
      aria-live="polite"
    >
      {children && (
        <svg
          className="usa-icon"
          width={20}
          height={20}
          viewBox="0 0 24 24"
          aria-hidden="true"
          focusable="false"
        >
          <use href={`${getAssetPath('nds-icons/symbols.svg')}#error`} />
        </svg>
      )}
      <span className="usa-input__error-inner">{children}</span>
    </p>
  );
}

export default NDSErrorMessage;
