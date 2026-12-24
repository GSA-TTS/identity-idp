import { render } from '@testing-library/react';
import { FormStepsContext } from '@18f/identity-form-steps';
import { FlowContext } from '@18f/identity-verify-flow';
import NDSDocumentCapturePage from './nds-document-capture-page';

describe('NDSDocumentCapturePage', () => {
  function renderPage(isSubmitting = false) {
    return render(
      <FlowContext.Provider
        value={{ accountURL: '', cancelURL: '/verify/cancel', currentStep: 'document_capture' }}
      >
        <FormStepsContext.Provider value={{ isSubmitting } as any}>
          <NDSDocumentCapturePage
            title="Add a photo"
            intro="Intro copy"
            tipsTitle="How to take clear photos"
            tips={['Tip one', 'Tip two']}
            submitLabel="Submit"
          >
            <div>Upload fields</div>
          </NDSDocumentCapturePage>
        </FormStepsContext.Provider>
      </FlowContext.Provider>,
    );
  }

  it('renders the NDS form page header, tips, fields and actions in order', () => {
    const { container, getByRole } = renderPage();

    const section = container.querySelector('section.auth.auth--form-page')!;
    expect(section).to.exist();
    expect(getByRole('heading', { level: 1, name: 'Add a photo' })).to.exist();
    expect(section.querySelector('.auth__intro-description')!.textContent).to.equal('Intro copy');
    const items = [...section.querySelectorAll('.list li')].map((li) => li.textContent);
    expect(items).to.deep.equal(['Tip one', 'Tip two']);
    expect(section.querySelector('.auth__form-page-body')!.textContent).to.include('Upload fields');
    expect(getByRole('button', { name: 'Submit' }).className).to.include('usa-button--lg');
    const cancel = getByRole('link', { name: 'links.cancel' });
    expect(cancel.getAttribute('href')).to.match(/\/verify\/cancel\?step=document_capture$/);
    expect(cancel.className).to.include('usa-button--tertiary');
  });

  it('swaps the submit label for a spinner while submitting', () => {
    const { container, getByRole } = renderPage(true);

    const button = getByRole('button', { name: 'Submit' });
    expect(button.getAttribute('aria-disabled')).to.equal('true');
    expect(container.querySelector('.nds-spinner')).to.exist();
  });
});
