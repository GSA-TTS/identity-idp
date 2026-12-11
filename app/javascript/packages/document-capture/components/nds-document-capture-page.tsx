import { useContext, useRef } from 'react';
import type { ReactNode } from 'react';
import { Button } from '@18f/identity-components';
import { FormStepsContext } from '@18f/identity-form-steps';
import { useInstanceId } from '@18f/identity-react-hooks';
import { useI18n } from '@18f/identity-react-i18n';
import { addSearchParams } from '@18f/identity-url';
import { FlowContext } from '@18f/identity-verify-flow';
import { SubmissionPendingContext } from '../context';

interface NDSDocumentCapturePageProps {
  title: string;
  intro?: ReactNode;
  alert?: ReactNode;
  tipsTitle: string;
  tips: string[];
  submitLabel: string;
  children: ReactNode;
}

/**
 * NDS form page for the ID photo upload steps: header, the upload fields, a photo tips accordion,
 * then a full-width submit and Cancel, matching NDS::FormPageComponent.
 */
function NDSDocumentCapturePage({
  title,
  intro,
  alert,
  tipsTitle,
  tips,
  submitLabel,
  children,
}: NDSDocumentCapturePageProps) {
  const { t } = useI18n();
  const { isSubmitting: isStepSubmitting } = useContext(FormStepsContext);
  const isSubmissionPending = useContext(SubmissionPendingContext);
  const isSubmitting = isStepSubmitting || isSubmissionPending;
  const { cancelURL, currentStep } = useContext(FlowContext);
  // FormSteps focuses the step's first element (the section); hand focus to the heading so the
  // step is announced by name.
  const headingRef = useRef<HTMLHeadingElement>(null);
  // The design system's accordion script toggles the tips panel.
  const tipsId = `document-capture-tips-${useInstanceId()}`;

  return (
    <section
      className="auth auth--form-page"
      onFocus={(event) => event.target === event.currentTarget && headingRef.current?.focus()}
    >
      {alert}
      <div className="auth__header">
        <div className="stack stack--align-center auth__intro">
          <h1 ref={headingRef} tabIndex={-1} className="form-steps__focus-anchor">
            {title}
          </h1>
          {intro && <div className="auth__intro-description">{intro}</div>}
        </div>
      </div>
      <div className="auth__form-page-body">
        <div className="stack stack--gap-32">
          <div className="usa-accordion usa-accordion--bordered">
            <div className="usa-accordion__heading">
              <button
                type="button"
                className="usa-accordion__button"
                aria-expanded="false"
                aria-controls={tipsId}
              >
                {tipsTitle}
              </button>
            </div>
            <div id={tipsId} className="usa-accordion__content" hidden>
              <ul className="list">
                {tips.map((tip) => (
                  <li key={tip}>{tip}</li>
                ))}
              </ul>
            </div>
          </div>
          {children}
        </div>
      </div>
      <div className="auth__actions">
        <div className="actions actions--align-stretch">
          <Button
            type="submit"
            className={['usa-button--lg', isSubmitting && 'usa-button--active']
              .filter(Boolean)
              .join(' ')}
            aria-disabled={isSubmitting || undefined}
            onClick={(event) => isSubmitting && event.preventDefault()}
          >
            {isSubmitting ? (
              <>
                <span className="nds-spinner" aria-hidden="true" />
                <span className="usa-sr-only">{submitLabel}</span>
              </>
            ) : (
              submitLabel
            )}
          </Button>
          <div role="status" className="usa-sr-only">
            {isSubmissionPending &&
              `${t('doc_auth.headings.interstitial')}. ${t('doc_auth.info.interstitial_eta')}`}
          </div>
          <Button
            href={addSearchParams(cancelURL, { step: currentStep })}
            className="usa-button--tertiary usa-button--lg"
          >
            {t('links.cancel')}
          </Button>
        </div>
      </div>
    </section>
  );
}

export default NDSDocumentCapturePage;
