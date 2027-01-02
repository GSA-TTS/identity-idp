import { Cancel, FlowContext } from '@18f/identity-verify-flow';
import { useI18n, HtmlTextWithStrongNoWrap } from '@18f/identity-react-i18n';
import { useContext, useEffect, useRef } from 'react';
import { Button } from '@18f/identity-components';
import { getAssetPath } from '@18f/identity-assets';
import { addSearchParams, removeUnloadProtection } from '@18f/identity-url';
import { FormStepError } from '@18f/identity-form-steps';
import type { I18n } from '@18f/identity-i18n';
import Warning from './warning';
import DocumentCaptureTroubleshootingOptions from './document-capture-troubleshooting-options';
import GeneralError from './general-error';
import { InPersonContext } from '../context';
import AnalyticsContext from '../context/analytics';
import SelfieCaptureContext from '../context/selfie-capture';

interface DocumentCaptureWarningProps {
  isResultCodeInvalid: boolean;
  isFailedDocType: boolean;
  isFailedResult: boolean;
  isFailedSelfie: boolean;
  isFailedSelfieLivenessOrQuality: boolean;
  remainingSubmitAttempts: number;
  actionOnClick?: () => void;
  unknownFieldErrors: FormStepError<{ front: string; back: string }>[];
  hasDismissed: boolean;
}

function getExpectedIdType(unknownFieldErrors) {
  const idType = unknownFieldErrors.find((error) => error.field === 'expected_id_type');
  return idType ? idType.error.message : null;
}

function getUnexpectedIdTypeHeading(expectedIdType, t) {
  const idTypeToHeading = {
    passport: t('doc_auth.errors.verify_passport_heading'),
    drivers_license: t('doc_auth.errors.verify_drivers_license_heading'),
  };

  return idTypeToHeading[expectedIdType];
}

type GetHeadingArguments = {
  isResultCodeInvalid: boolean;
  isFailedDocType: boolean;
  isFailedSelfie: boolean;
  isFailedSelfieLivenessOrQuality: boolean;
  unexpectedIdTypeError: boolean;
  unknownFieldErrors: FormStepError<{ front: string; back: string }>[];
  t: typeof I18n.prototype.t;
};
function getHeading({
  isResultCodeInvalid,
  isFailedDocType,
  isFailedSelfie,
  isFailedSelfieLivenessOrQuality,
  unexpectedIdTypeError,
  unknownFieldErrors,
  t,
}: GetHeadingArguments) {
  if (unexpectedIdTypeError) {
    return getUnexpectedIdTypeHeading(getExpectedIdType(unknownFieldErrors), t);
  }
  if (isFailedDocType) {
    return t('doc_auth.errors.rate_limited_heading');
  }
  if (isResultCodeInvalid) {
    return t('doc_auth.errors.rate_limited_heading');
  }
  if (isFailedSelfieLivenessOrQuality) {
    return t('doc_auth.errors.selfie_not_live_or_poor_quality_heading');
  }
  if (isFailedSelfie) {
    return t('doc_auth.errors.selfie_fail_heading');
  }
  return t('doc_auth.errors.rate_limited_heading');
}

function getSubheading({ nonIppOrFailedResult, passportError, t }) {
  const showSubheading = !nonIppOrFailedResult;

  if (showSubheading && !passportError) {
    return <h2>{t('doc_auth.errors.rate_limited_subheading')}</h2>;
  }
  return undefined;
}

function isPassportError(unknownFieldErrors) {
  return unknownFieldErrors.some((error) => error.field === 'passport');
}

function isUnexpectedIdTypeError(unknownFieldErrors) {
  return unknownFieldErrors.some((error) => error.field === 'unexpected_id_type');
}

function DocumentCaptureWarning({
  isResultCodeInvalid,
  isFailedDocType,
  isFailedResult,
  isFailedSelfie,
  isFailedSelfieLivenessOrQuality,
  remainingSubmitAttempts,
  actionOnClick,
  unknownFieldErrors = [],
  hasDismissed,
}: DocumentCaptureWarningProps) {
  const { t } = useI18n();
  const { inPersonURL, ndsLayout, chooseIdTypePath } = useContext(InPersonContext);
  const { cancelURL, currentStep } = useContext(FlowContext);
  const { isSelfieCaptureEnabled } = useContext(SelfieCaptureContext);
  const { trackEvent } = useContext(AnalyticsContext);

  const nonIppOrFailedResult = !inPersonURL || isFailedResult;
  const unexpectedIdTypeError = isUnexpectedIdTypeError(unknownFieldErrors);
  const heading = getHeading({
    isResultCodeInvalid,
    isFailedDocType,
    isFailedSelfie,
    isFailedSelfieLivenessOrQuality,
    unexpectedIdTypeError,
    unknownFieldErrors,
    t,
  });
  const actionText = nonIppOrFailedResult
    ? t('idv.failure.button.warning')
    : t('idv.failure.button.try_online');
  const passportError = isPassportError(unknownFieldErrors);
  const subheading = getSubheading({
    nonIppOrFailedResult,
    passportError,
    t,
  });

  const subheadingRef = useRef<HTMLDivElement>(null);
  const errorMessageDisplayedRef = useRef<HTMLDivElement>(null);

  useEffect(() => {
    const subheadingText = subheadingRef.current?.textContent;
    const errorMessageDisplayed = errorMessageDisplayedRef.current?.textContent;

    trackEvent('IdV: warning shown', {
      location: 'doc_auth_review_issues',
      remaining_submit_attempts: remainingSubmitAttempts,
      heading,
      subheading: subheadingText,
      error_message_displayed: errorMessageDisplayed,
      liveness_checking_required: isSelfieCaptureEnabled,
    });
  }, []);

  const generalError = (
    <GeneralError
      unknownFieldErrors={unknownFieldErrors}
      isFailedDocType={isFailedDocType}
      isFailedSelfie={isFailedSelfie}
      isFailedSelfieLivenessOrQuality={isFailedSelfieLivenessOrQuality}
      hasDismissed={hasDismissed}
      isPassportError={passportError}
      isUnexpectedIdTypeError={unexpectedIdTypeError}
    />
  );
  const remainingAttempts = (
    <p>
      <HtmlTextWithStrongNoWrap
        text={t('idv.failure.attempts_html', { count: remainingSubmitAttempts })}
      />
    </p>
  );

  if (ndsLayout) {
    return (
      <section className="auth auth--form-page">
        <div className="auth__header auth__header--with-media">
          <span className="nds-status-icon nds-status-icon--warning">
            <svg className="usa-icon" width={24} height={24} focusable="false" aria-hidden="true">
              <use href={`${getAssetPath('nds-icons/symbols.svg')}#warning`} />
            </svg>
          </span>
          <div className="stack stack--align-center auth__intro">
            <h1 tabIndex={-1} className="form-steps__focus-anchor">
              {heading}
            </h1>
            <div className="auth__intro-description">
              <div ref={subheadingRef}>
                {!!subheading && <p>{t('doc_auth.errors.rate_limited_subheading')}</p>}
              </div>
              <div className="document-capture-warning__message">
                <div ref={errorMessageDisplayedRef}>{generalError}</div> {remainingAttempts}
              </div>
            </div>
          </div>
        </div>
        <div className="auth__actions">
          <div className="actions actions--align-stretch">
            {actionOnClick && (
              <Button
                className="usa-button--lg"
                onClick={() => {
                  trackEvent('IdV: warning action triggered', {
                    location: 'doc_auth_review_issues',
                  });
                  actionOnClick();
                }}
              >
                {actionText}
              </Button>
            )}
            <Button
              href={chooseIdTypePath}
              className="usa-button--secondary usa-button--lg"
              onClick={removeUnloadProtection}
            >
              {t('idv.troubleshooting.options.use_another_id_type')}
            </Button>
            {nonIppOrFailedResult && (
              <Button
                href={addSearchParams(cancelURL, { step: currentStep })}
                className="usa-button--tertiary usa-button--lg"
              >
                {t('links.cancel')}
              </Button>
            )}
          </div>
        </div>
      </section>
    );
  }

  return (
    <>
      <Warning
        heading={heading}
        actionText={actionText}
        actionOnClick={actionOnClick}
        location="doc_auth_review_issues"
        troubleshootingOptions={
          <DocumentCaptureTroubleshootingOptions
            location="post_submission_warning"
            heading={t('components.troubleshooting_options.ipp_heading')}
          />
        }
      >
        <div ref={subheadingRef}>{!!subheading && subheading}</div>
        <div ref={errorMessageDisplayedRef}>
          <GeneralError
            unknownFieldErrors={unknownFieldErrors}
            isFailedDocType={isFailedDocType}
            isFailedSelfie={isFailedSelfie}
            isFailedSelfieLivenessOrQuality={isFailedSelfieLivenessOrQuality}
            hasDismissed={hasDismissed}
            isPassportError={passportError}
            isUnexpectedIdTypeError={unexpectedIdTypeError}
          />
        </div>
        <p>
          <HtmlTextWithStrongNoWrap
            text={t('idv.failure.attempts_html', { count: remainingSubmitAttempts })}
          />
        </p>
      </Warning>
      {nonIppOrFailedResult && <Cancel />}
    </>
  );
}

export default DocumentCaptureWarning;
