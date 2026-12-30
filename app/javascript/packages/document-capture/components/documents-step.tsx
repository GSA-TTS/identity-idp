import { useContext } from 'react';
import { useI18n } from '@18f/identity-react-i18n';
import {
  FormStepComponentProps,
  FormStepsButton,
  FormStepsContext,
} from '@18f/identity-form-steps';
import { Cancel } from '@18f/identity-verify-flow';
import HybridDocCaptureWarning from './hybrid-doc-capture-warning';
import TipList from './tip-list';
import { DeviceContext, InPersonContext, UploadContext } from '../context';
import {
  ImageValue,
  DefaultSideProps,
  DocumentsAndSelfieStepValue,
} from '../interface/documents-image-selfie-value';
import DocumentSideAcuantCapture from './document-side-acuant-capture';
import NDSDocumentCapturePage from './nds-document-capture-page';

export function DocumentsCaptureStep({
  defaultSideProps,
  value,
  isReviewStep = false,
}: {
  defaultSideProps: DefaultSideProps;
  value: Record<string, ImageValue>;
  isReviewStep: boolean;
}) {
  const { idType } = useContext(UploadContext);
  const idIsPassport = idType === 'passport';
  const idIsPassportCard = idType === 'passport_card';

  type DocumentSide = 'front' | 'back' | 'passport';
  let documentsSides: DocumentSide[];
  if (idIsPassportCard && isReviewStep) {
    documentsSides = ['passport', 'back'];
  } else if (idIsPassport && isReviewStep) {
    documentsSides = ['passport'];
  } else {
    documentsSides = ['front', 'back'];
  }

  return (
    <>
      {documentsSides.map((side) => (
        <DocumentSideAcuantCapture
          {...defaultSideProps}
          key={side}
          side={side}
          value={value[side]}
          isReviewStep={isReviewStep}
          showSelfieHelp={() => undefined}
        />
      ))}
    </>
  );
}

export function DocumentCaptureHeader() {
  const { t } = useI18n();
  const { idType } = useContext(UploadContext);
  const idIsPassport = idType === 'passport';

  const heading = idIsPassport
    ? t('doc_auth.headings.passport_capture')
    : t('doc_auth.headings.document_capture');

  return <h1>{heading}</h1>;
}

export default function DocumentsStep({
  value = {},
  onChange = () => {},
  errors = [],
  onError = () => {},
  registerField = () => undefined,
}: FormStepComponentProps<DocumentsAndSelfieStepValue>) {
  const { t } = useI18n();
  const { isLastStep } = useContext(FormStepsContext);
  const { isMobile } = useContext(DeviceContext);
  const { flowPath, idType } = useContext(UploadContext);
  const { ndsLayout } = useContext(InPersonContext);
  const defaultSideProps: DefaultSideProps = {
    registerField,
    onChange,
    errors,
    onError,
  };
  const tipsTitle = t('doc_auth.tips.document_capture_selfie_id_header_text');
  const tips = [
    t('doc_auth.tips.document_capture_id_text1'),
    t('doc_auth.tips.document_capture_id_text2'),
    t('doc_auth.tips.document_capture_id_text3'),
  ].concat(!isMobile ? [t('doc_auth.tips.document_capture_id_text4')] : []);

  if (ndsLayout) {
    return (
      <NDSDocumentCapturePage
        title={
          idType === 'passport'
            ? t('doc_auth.headings.passport_capture')
            : t('doc_auth.headings.document_capture_short')
        }
        intro={
          idType === 'passport'
            ? t('doc_auth.info.passport_capture')
            : t('doc_auth.info.id_capture')
        }
        alert={flowPath === 'hybrid' && <HybridDocCaptureWarning />}
        tipsTitle={t('doc_auth.tips.photo_tips_and_requirements')}
        tips={[...tips, t('doc_auth.tips.document_capture_hint')]}
        submitLabel={isLastStep ? t('forms.buttons.submit.default') : t('forms.buttons.continue')}
      >
        <DocumentsCaptureStep
          defaultSideProps={defaultSideProps}
          value={value}
          isReviewStep={false}
        />
      </NDSDocumentCapturePage>
    );
  }

  return (
    <>
      {flowPath === 'hybrid' && <HybridDocCaptureWarning className="margin-bottom-4" />}
      <DocumentCaptureHeader />
      <TipList titleClassName="margin-bottom-0 text-bold" title={tipsTitle} items={tips} />
      <DocumentsCaptureStep
        defaultSideProps={defaultSideProps}
        value={value}
        isReviewStep={false}
      />
      {isLastStep ? <FormStepsButton.Submit /> : <FormStepsButton.Continue />}
      <Cancel />
    </>
  );
}
