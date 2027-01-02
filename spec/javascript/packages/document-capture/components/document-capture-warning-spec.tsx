import type { ComponentProps, ComponentType, ContextType } from 'react';
import type { SinonSpy } from 'sinon';
import sinon from 'sinon';
import { AnalyticsContext } from '@18f/identity-document-capture';
import { render, screen, within } from '@testing-library/react';
import { InPersonContext } from '@18f/identity-document-capture/context';
import { toFormEntryError as baseToFormEntryError } from '@18f/identity-document-capture/services/upload';
import type { UploadFieldError } from '@18f/identity-document-capture/context/upload';
import type { FormStepError } from '@18f/identity-form-steps';
import { expect } from 'chai';
import BaseDocumentCaptureWarning from '@18f/identity-document-capture/components/document-capture-warning';

// Specs exercise field names (e.g. `general`) beyond the typed server field union.
const toFormEntryError = (error: { field?: string; message: string | boolean; type?: string }) =>
  baseToFormEntryError(error as UploadFieldError);

type UnknownFieldErrors = FormStepError<Record<string, unknown>>[];

// Specs render these components with only the props relevant to each case.
const DocumentCaptureWarning = BaseDocumentCaptureWarning as ComponentType<
  Partial<Omit<ComponentProps<typeof BaseDocumentCaptureWarning>, 'unknownFieldErrors'>> & {
    unknownFieldErrors?: UnknownFieldErrors;
  }
>;

// Specs only provide `trackEvent`; the remaining analytics context members are unused.
const analyticsValue = (trackEvent: SinonSpy) =>
  ({ trackEvent }) as Partial<ContextType<typeof AnalyticsContext>> as ContextType<
    typeof AnalyticsContext
  >;

describe('DocumentCaptureWarning', () => {
  const trackEvent = sinon.spy();

  function validateHeader(headerName: string, level: number, existing: boolean) {
    const h = screen.queryByRole('heading', {
      name: headerName,
      level,
    });
    if (existing) {
      expect(h).to.be.ok();
    } else {
      expect(h).to.be.null();
    }
  }

  function validateTroubleShootingSection() {
    validateHeader('components.troubleshooting_options.ipp_heading', 2, true);
    /* list of troubleshooting links */
    const troubleShootingList = screen.getByRole('list');
    expect(troubleShootingList).to.be.ok();
    const troubleShootingListItem = within(troubleShootingList).getAllByRole('listitem');
    expect(troubleShootingListItem).to.be.ok();
    const hrefLinks = within(troubleShootingList).getAllByRole('link');
    hrefLinks.forEach((hrefLink) => {
      expect((hrefLink as HTMLAnchorElement).href).to.contains('location=post_submission_warning');
      expect((hrefLink as HTMLAnchorElement).href).to.contains('article=');
    });
  }

  function validateIppSection(existing: boolean) {
    validateHeader('in_person_proofing.headings.cta', 2, existing);
    /* ipp prompt */
    const prompt = screen.queryByText('in_person_proofing.body.cta.prompt_detail');
    if (existing) {
      expect(prompt).to.be.ok();
      expect(screen.getByRole('button', { name: 'in_person_proofing.body.cta.button' })).to.be.ok();
    } else {
      expect(prompt).to.be.null();
    }
  }

  interface RenderContentOptions {
    isFailedDocType: boolean;
    isFailedResult: boolean;
    isFailedSelfieLivenessOrQuality?: boolean;
    isFailedSelfieFaceMatch?: boolean;
    unknownFieldErrors?: UnknownFieldErrors;
    inPersonUrl: string;
  }

  function renderContent({
    isFailedDocType,
    isFailedResult,
    isFailedSelfieLivenessOrQuality = false,
    isFailedSelfieFaceMatch = false,
    unknownFieldErrors,
    inPersonUrl,
  }: RenderContentOptions) {
    const defaultUnknownFieldErrors = [
      {
        field: 'general',
        error: toFormEntryError({ field: 'general', message: 'general error' }),
      },
    ];
    const finalUnknownFieldErrors = unknownFieldErrors || defaultUnknownFieldErrors;
    return render(
      <AnalyticsContext.Provider value={analyticsValue(trackEvent)}>
        <InPersonContext.Provider
          value={{ inPersonURL: inPersonUrl } as ContextType<typeof InPersonContext>}
        >
          <DocumentCaptureWarning
            isResultCodeInvalid={false}
            isFailedDocType={isFailedDocType}
            isFailedResult={isFailedResult}
            isFailedSelfie={isFailedSelfieFaceMatch}
            isFailedSelfieLivenessOrQuality={isFailedSelfieLivenessOrQuality}
            remainingSubmitAttempts={2}
            unknownFieldErrors={finalUnknownFieldErrors}
            actionOnClick={() => {}}
            hasDismissed={false}
          />
          ,
        </InPersonContext.Provider>
      </AnalyticsContext.Provider>,
    );
  }

  context('ipp ', () => {
    const inPersonUrl = '/verify/doc_capture';

    it('logs the warning displayed to the user', () => {
      const isFailedResult = false;
      const isFailedDocType = false;

      renderContent({ isFailedDocType, isFailedResult, inPersonUrl });

      expect(trackEvent).to.have.been.calledWith('IdV: warning shown', {
        location: 'doc_auth_review_issues',
        heading: 'doc_auth.errors.rate_limited_heading',
        subheading: 'doc_auth.errors.rate_limited_subheading',
        error_message_displayed: 'general error',
        remaining_submit_attempts: 2,
        liveness_checking_required: false,
      });
    });

    context('not failed result from vendor', () => {
      const isFailedResult = false;
      it('renders not failed doc type', () => {
        const { getByRole, getByText } = renderContent({
          isFailedDocType: false,
          isFailedResult,
          inPersonUrl,
        });

        validateHeader('doc_auth.errors.rate_limited_heading', 1, true);
        validateHeader('doc_auth.errors.rate_limited_subheading', 2, true);
        expect(getByText('general error')).to.be.ok();
        expect(getByText('idv.failure.attempts_html')).to.be.ok();
        expect(getByRole('button', { name: 'idv.failure.button.try_online' })).to.be.ok();
        // ipp section
        validateIppSection(true);
        // troubleshooting section
        validateTroubleShootingSection();
      });

      it('renders with failed doc type', () => {
        const isFailedDocType = true;
        const { getByRole, getByText, queryByText } = renderContent({
          isFailedDocType,
          isFailedResult,
          inPersonUrl,
        });
        // error message section
        validateHeader('doc_auth.errors.rate_limited_heading', 1, true);
        validateHeader('doc_auth.errors.rate_limited_subheading', 2, true);
        expect(getByText(/general error/)).to.be.ok();
        expect(queryByText('idv.failure.attempts_html')).to.be.ok();
        expect(getByRole('button', { name: 'idv.failure.button.try_online' })).to.be.ok();
        // ipp section
        validateIppSection(true);
        // troubleshooting section
        validateTroubleShootingSection();
      });
    });

    context('failed result from vendor', () => {
      const isFailedResult = true;
      it('renders not failed doc type', () => {
        const isFailedDocType = false;
        const { getByRole, getByText } = renderContent({
          isFailedDocType,
          isFailedResult,
          inPersonUrl,
        });

        // error message section
        validateHeader('doc_auth.errors.rate_limited_heading', 1, true);
        validateHeader('doc_auth.errors.rate_limited_subheading', 2, false);
        expect(getByText('general error')).to.be.ok();
        expect(getByText('idv.failure.attempts_html')).to.be.ok();
        expect(getByRole('button', { name: 'idv.failure.button.warning' })).to.be.ok();
        // troubleshooting section
        validateTroubleShootingSection();
      });

      it('renders with failed doc type', () => {
        const isFailedDocType = true;
        const { getByRole, getByText, queryByText } = renderContent({
          isFailedDocType,
          isFailedResult,
          inPersonUrl,
        });

        // error message section
        validateHeader('doc_auth.errors.rate_limited_heading', 1, true);
        validateHeader('doc_auth.errors.rate_limited_subheading', 2, false);
        expect(getByText(/general error/)).to.be.ok();
        expect(queryByText('idv.failure.attempts_html')).to.be.ok();
        expect(getByRole('button', { name: 'idv.failure.button.warning' })).to.be.ok();
        // troubleshooting section
        validateTroubleShootingSection();
      });
    });

    it('renders with failed facematch for selfie', () => {
      const isFailedDocType = false;
      const isFailedResult = false;
      const isFailedSelfieFaceMatch = true;
      const { getByRole, getByText, queryByText } = renderContent({
        isFailedDocType,
        isFailedSelfieFaceMatch,
        isFailedResult,
        inPersonUrl,
      });

      // error message section
      validateHeader('doc_auth.errors.selfie_fail_heading', 1, true);
      validateHeader('doc_auth.errors.rate_limited_subheading', 2, true);
      expect(getByText('general error')).to.be.ok();
      expect(queryByText('idv.failure.attempts_html')).to.be.ok();
      expect(getByRole('button', { name: 'idv.failure.button.try_online' })).to.be.ok();
      // ipp section should exist
      validateIppSection(true);
      // troubleshooting section
      validateTroubleShootingSection();
    });

    it('renders with failed quality/liveness selfie', () => {
      const isFailedDocType = false;
      const isFailedResult = false;
      const isFailedSelfieLivenessOrQuality = true;
      const { getByRole, getByText, queryByText } = renderContent({
        isFailedDocType,
        isFailedSelfieLivenessOrQuality,
        isFailedResult,
        inPersonUrl,
      });

      // error message section
      validateHeader('doc_auth.errors.selfie_not_live_or_poor_quality_heading', 1, true);
      validateHeader('doc_auth.errors.rate_limited_subheading', 2, true);
      expect(getByText('general error')).to.be.ok();
      expect(queryByText('idv.failure.attempts_html')).to.be.ok();
      expect(getByRole('button', { name: 'idv.failure.button.try_online' })).to.be.ok();
      // ipp section exists
      validateIppSection(true);
      // troubleshooting section
      validateTroubleShootingSection();
    });
  });

  context('non ipp ', () => {
    const inPersonUrl = '';

    it('logs the warning displayed to the user', () => {
      const isFailedResult = true;
      const isFailedDocType = true;

      renderContent({ isFailedDocType, isFailedResult, inPersonUrl });

      expect(trackEvent).to.have.been.calledWith('IdV: warning shown', {
        location: 'doc_auth_review_issues',
        heading: 'doc_auth.errors.rate_limited_heading',
        subheading: '',
        error_message_displayed: 'general error',
        remaining_submit_attempts: 2,
        liveness_checking_required: false,
      });
    });

    context('not failed result', () => {
      const isFailedResult = false;
      it('renders not failed doc type', () => {
        const isFailedDocType = false;
        const { getByRole, getByText } = renderContent({
          isFailedDocType,
          isFailedResult,
          inPersonUrl,
        });

        // error message section
        validateHeader('doc_auth.errors.rate_limited_heading', 1, true);
        validateHeader('doc_auth.errors.rate_limited_subheading', 2, false);
        expect(getByText('general error')).to.be.ok();
        expect(getByText('idv.failure.attempts_html')).to.be.ok();
        expect(getByRole('button', { name: 'idv.failure.button.warning' })).to.be.ok();
        // ipp section not displayed for non ipp
        validateIppSection(false);
        // troubleshooting section
        validateTroubleShootingSection();
      });

      it('renders with failed doc type', () => {
        const isFailedDocType = true;
        const { getByRole, getByText, queryByText } = renderContent({
          isFailedDocType,
          isFailedResult,
          inPersonUrl,
        });

        // error message section
        validateHeader('doc_auth.errors.rate_limited_heading', 1, true);
        validateHeader('doc_auth.errors.rate_limited_subheading', 2, false);
        expect(getByText(/general error/)).to.be.ok();
        expect(queryByText('idv.failure.attempts_html')).to.be.ok();
        expect(getByRole('button', { name: 'idv.failure.button.warning' })).to.be.ok();
        // ipp section not displayed for non ipp
        validateIppSection(false);
        // troubleshooting section
        validateTroubleShootingSection();
      });
    });

    context('unexpected id type', () => {
      const isFailedResult = false;
      const isFailedDocType = false;

      context('expected id type is passport', () => {
        it('renders a unable to verify passport screen', () => {
          const unknownFieldErrors = [
            {
              field: 'unexpected_id_type',
              error: toFormEntryError({ field: 'unexpected_id_type', message: true }),
            },
            {
              field: 'expected_id_type',
              error: toFormEntryError({ field: 'expected_id_type', message: 'passport' }),
            },
          ];

          const { getByRole, getByText } = renderContent({
            isFailedResult,
            isFailedDocType,
            unknownFieldErrors,
            inPersonUrl,
          });

          // error message section
          validateHeader('doc_auth.errors.verify_passport_heading', 1, true);
          validateHeader('doc_auth.errors.rate_limited_subheading', 2, false);
          expect(getByText('doc_auth.errors.verify_passport_text')).to.be.ok();
          expect(getByText('idv.failure.attempts_html')).to.be.ok();
          expect(getByRole('button', { name: 'idv.failure.button.warning' })).to.be.ok();
          // the ipp section isn't displayed with isFailedResult=true
          validateIppSection(false);
          // troubleshooting section
          validateTroubleShootingSection();
        });
      });

      context('expected id type is drivers_license', () => {
        it('renders a unable to verify drivers_license screen', () => {
          const unknownFieldErrors = [
            {
              field: 'unexpected_id_type',
              error: toFormEntryError({ field: 'unexpected_id_type', message: 'passport' }),
            },
            {
              field: 'expected_id_type',
              error: toFormEntryError({ field: 'expected_id_type', message: 'drivers_license' }),
            },
          ];

          const { getByRole, getByText } = renderContent({
            isFailedResult,
            isFailedDocType,
            unknownFieldErrors,
            inPersonUrl,
          });

          // error message section
          validateHeader('doc_auth.errors.verify_drivers_license_heading', 1, true);
          validateHeader('doc_auth.errors.rate_limited_subheading', 2, false);
          expect(getByText('doc_auth.errors.verify_drivers_license_text')).to.be.ok();
          expect(getByText('idv.failure.attempts_html')).to.be.ok();
          expect(getByRole('button', { name: 'idv.failure.button.warning' })).to.be.ok();
          // the ipp section isn't displayed with isFailedResult=true
          validateIppSection(false);
          // troubleshooting section
          validateTroubleShootingSection();
        });
      });
    });

    context('failed result', () => {
      const isFailedResult = true;
      it('renders not failed doc type', () => {
        const isFailedDocType = false;
        const { getByRole, getByText } = renderContent({
          isFailedDocType,
          isFailedResult,
          inPersonUrl,
        });

        // error message section
        validateHeader('doc_auth.errors.rate_limited_heading', 1, true);
        validateHeader('doc_auth.errors.rate_limited_subheading', 2, false);
        expect(getByText('general error')).to.be.ok();
        expect(getByText('idv.failure.attempts_html')).to.be.ok();
        expect(getByRole('button', { name: 'idv.failure.button.warning' })).to.be.ok();
        // the ipp section isn't displayed with isFailedResult=true
        validateIppSection(false);
        // troubleshooting section
        validateTroubleShootingSection();
      });

      it('renders with failed doc type', () => {
        const isFailedDocType = true;
        const { getByRole, getByText, queryByText } = renderContent({
          isFailedDocType,
          isFailedResult,
          inPersonUrl,
        });
        // error message section
        validateHeader('doc_auth.errors.rate_limited_heading', 1, true);
        validateHeader('doc_auth.errors.rate_limited_subheading', 2, false);
        expect(getByText(/general error/)).to.be.ok();
        expect(queryByText('idv.failure.attempts_html')).to.be.ok();
        expect(getByRole('button', { name: 'idv.failure.button.warning' })).to.be.ok();
        // ipp section not existing
        validateIppSection(false);
        // troubleshooting section
        validateTroubleShootingSection();
      });
    });
  });

  context('in the NDS layout', () => {
    afterEach(() => {
      window.onbeforeunload = null;
    });

    it('lets "Use another ID type" leave without a leave-page prompt', () => {
      render(
        <AnalyticsContext.Provider value={analyticsValue(trackEvent)}>
          <InPersonContext.Provider
            value={
              { ndsLayout: true, chooseIdTypePath: '/verify/choose_id_type' } as ContextType<
                typeof InPersonContext
              >
            }
          >
            <DocumentCaptureWarning
              isResultCodeInvalid={false}
              isFailedDocType={false}
              isFailedResult={false}
              isFailedSelfie={false}
              isFailedSelfieLivenessOrQuality={false}
              remainingSubmitAttempts={2}
              unknownFieldErrors={[]}
              actionOnClick={() => {}}
              hasDismissed={false}
            />
          </InPersonContext.Provider>
        </AnalyticsContext.Provider>,
      );
      window.onbeforeunload = () => {};

      const link = screen.getByRole('link', {
        name: 'idv.troubleshooting.options.use_another_id_type',
      });
      link.addEventListener('click', (event) => event.preventDefault());
      link.click();

      expect(window.onbeforeunload).to.be.null();
    });
  });
});
