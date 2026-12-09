import { useContext } from 'react';
import { PageHeading } from '@18f/identity-components';
import { FormStepsButton } from '@18f/identity-form-steps';
import { Cancel } from '@18f/identity-verify-flow';
import { useI18n, HtmlTextWithStrongNoWrap } from '@18f/identity-react-i18n';
import type { FormStepComponentProps } from '@18f/identity-form-steps';
import GeneralError from './general-error';
import { DeviceContext, InPersonContext, SelfieCaptureContext, UploadContext } from '../context';
import NDSDocumentCapturePage from './nds-document-capture-page';
import { DocumentsCaptureStep } from './documents-step';
import { SelfieCaptureStep } from './selfie-step';
import type { ReviewIssuesStepValue } from './review-issues-step';

interface DocumentCaptureReviewIssuesProps extends FormStepComponentProps<ReviewIssuesStepValue> {
  isFailedSelfie: boolean;
  isFailedDocType: boolean;
  isFailedSelfieLivenessOrQuality: boolean;
  remainingSubmitAttempts: number;
  hasDismissed: boolean;
}

function DocumentCaptureReviewIssues({
  isFailedDocType,
  isFailedSelfie,
  isFailedSelfieLivenessOrQuality,
  remainingSubmitAttempts = Infinity,
  registerField = () => undefined,
  unknownFieldErrors = [],
  errors = [],
  onChange = () => undefined,
  onError = () => undefined,
  value,
  hasDismissed,
}: DocumentCaptureReviewIssuesProps) {
  const { t } = useI18n();
  const { isSelfieCaptureEnabled } = useContext(SelfieCaptureContext);
  const { idType } = useContext(UploadContext);
  const idIsPassport = idType === 'passport' || idType === 'passport_card';
  const { ndsLayout } = useContext(InPersonContext);
  const { isMobile } = useContext(DeviceContext);

  const pageHeading = idIsPassport
    ? t('doc_auth.headings.review_issues_passport')
    : t('doc_auth.headings.review_issues');

  const defaultSideProps = {
    registerField,
    onChange,
    errors,
    onError,
  };

  function ReviewDocumentImagesSubheader() {
    const heading = idIsPassport
      ? t('doc_auth.headings.passport_capture')
      : t('doc_auth.headings.document_capture');

    return <h2>{heading}</h2>;
  }

  const generalError = (
    <GeneralError
      unknownFieldErrors={unknownFieldErrors}
      isFailedDocType={isFailedDocType}
      isFailedSelfie={isFailedSelfie}
      isFailedSelfieLivenessOrQuality={isFailedSelfieLivenessOrQuality}
      altIsFailedSelfieDontIncludeAttempts
      altFailedDocTypeMsg={isFailedDocType ? t('doc_auth.errors.doc.doc_type_check') : null}
      hasDismissed={hasDismissed}
      isPassportError={idIsPassport}
    />
  );
  const remainingAttempts = Number.isFinite(remainingSubmitAttempts) && (
    <p>
      <HtmlTextWithStrongNoWrap
        text={t('idv.failure.attempts_html', { count: remainingSubmitAttempts })}
      />
    </p>
  );
  const selfieCapture = isSelfieCaptureEnabled && (
    <SelfieCaptureStep
      defaultSideProps={defaultSideProps}
      selfieValue={value.selfie}
      isReviewStep
      showHelp={false}
      showSelfieHelp={() => undefined}
    />
  );

  if (ndsLayout) {
    return (
      <NDSDocumentCapturePage
        title={pageHeading}
        intro={
          <>
            {generalError}
            {remainingAttempts}
          </>
        }
        tipsTitle={t('doc_auth.tips.photo_tips_and_requirements')}
        tips={[
          t('doc_auth.tips.document_capture_id_text1'),
          t('doc_auth.tips.document_capture_id_text2'),
          t('doc_auth.tips.document_capture_id_text3'),
          ...(isMobile ? [] : [t('doc_auth.tips.document_capture_id_text4')]),
          t('doc_auth.tips.document_capture_hint'),
        ]}
        submitLabel={t('forms.buttons.submit.default')}
      >
        <DocumentsCaptureStep defaultSideProps={defaultSideProps} value={value} isReviewStep />
        {selfieCapture}
      </NDSDocumentCapturePage>
    );
  }

  return (
    <>
      <PageHeading>{pageHeading}</PageHeading>
      {isSelfieCaptureEnabled && <ReviewDocumentImagesSubheader />}
      <GeneralError
        unknownFieldErrors={unknownFieldErrors}
        isFailedDocType={isFailedDocType}
        isFailedSelfie={isFailedSelfie}
        isFailedSelfieLivenessOrQuality={isFailedSelfieLivenessOrQuality}
        altIsFailedSelfieDontIncludeAttempts
        altFailedDocTypeMsg={isFailedDocType ? t('doc_auth.errors.doc.doc_type_check') : null}
        hasDismissed={hasDismissed}
        isPassportError={idIsPassport}
      />
      {Number.isFinite(remainingSubmitAttempts) && (
        <p>
          <HtmlTextWithStrongNoWrap
            text={t('idv.failure.attempts_html', { count: remainingSubmitAttempts })}
          />
        </p>
      )}
      <DocumentsCaptureStep defaultSideProps={defaultSideProps} value={value} isReviewStep />
      {isSelfieCaptureEnabled && (
        <SelfieCaptureStep
          defaultSideProps={defaultSideProps}
          selfieValue={value.selfie}
          isReviewStep
          showHelp={false}
          showSelfieHelp={() => undefined}
        />
      )}
      <FormStepsButton.Submit />
      <Cancel />
    </>
  );
}

export default DocumentCaptureReviewIssues;
