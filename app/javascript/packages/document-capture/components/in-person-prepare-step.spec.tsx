import { render } from '@testing-library/react';
import { FormStepsContext } from '@18f/identity-form-steps';
import userEvent from '@testing-library/user-event';
import sinon from 'sinon';
import type { ComponentType } from 'react';
import { Provider as MarketingSiteContextProvider } from '../context/marketing-site';
import InPersonPrepareStep from './in-person-prepare-step';
import { InPersonContext } from '../context';

describe('InPersonPrepareStep', () => {
  const DEFAULT_PROPS = { toPreviousStep() {}, value: {} };

  it('renders a privacy disclaimer', () => {
    const { getByText, queryByRole } = render(<InPersonPrepareStep {...DEFAULT_PROPS} />);

    expect(getByText('in_person_proofing.body.prepare.privacy_disclaimer')).to.exist();
    expect(
      queryByRole('link', {
        name: 'in_person_proofing.body.prepare.privacy_disclaimer_link links.new_tab',
      }),
    ).not.to.exist();
  });

  it('renders all steps to verify your identity at a Post Office', () => {
    const { getByText } = render(<InPersonPrepareStep {...DEFAULT_PROPS} />);

    expect(getByText('in_person_proofing.body.prepare.verify_step_post_office')).to.exist();
    expect(getByText('in_person_proofing.body.prepare.verify_step_enter_pii')).to.exist();
    expect(getByText('in_person_proofing.body.prepare.verify_step_enter_phone')).to.exist();
  });

  it('renders about information', () => {
    const { getByText } = render(<InPersonPrepareStep {...DEFAULT_PROPS} />);

    expect(getByText('in_person_proofing.body.prepare.verify_step_about')).to.exist();
  });

  context('Outage message', () => {
    it('renders a warning when the flag is enabled', () => {
      const { queryByText } = render(
        <InPersonContext.Provider
          value={{
            locationsURL: 'https://localhost:3000/unused',
            inPersonOutageMessageEnabled: true,
            inPersonOutageExpectedUpdateDate: 'January 1, 2024',
            optedInToInPersonProofing: false,
            usStatesTerritories: [],
          }}
        >
          <InPersonPrepareStep {...DEFAULT_PROPS} />
        </InPersonContext.Provider>,
      );
      expect(
        queryByText('idv.failure.exceptions.in_person_outage_error_message.post_cta.title'),
      ).to.exist();
    });
    it('does not render a warning when the flag is disabled', () => {
      const { queryByText } = render(
        <InPersonContext.Provider
          value={{
            locationsURL: 'https://localhost:3000/unused',
            inPersonOutageMessageEnabled: false,
            optedInToInPersonProofing: false,
            usStatesTerritories: [],
          }}
        >
          <InPersonPrepareStep {...DEFAULT_PROPS} />
        </InPersonContext.Provider>,
      );
      expect(
        queryByText('idv.failure.exceptions.in_person_outage_error_message.post_cta.title'),
      ).not.to.exist();
    });
  });

  context('with marketing site context URL', () => {
    const securityAndPrivacyHowItWorksURL = 'http://example.com/security-and-privacy-how-it-works';
    const wrapper: ComponentType = ({ children }) => (
      <MarketingSiteContextProvider
        helpCenterRedirectURL="http://example.com/redirect/"
        securityAndPrivacyHowItWorksURL={securityAndPrivacyHowItWorksURL}
      >
        {children}
      </MarketingSiteContextProvider>
    );

    it('renders a privacy disclaimer link', () => {
      const { getByRole } = render(<InPersonPrepareStep {...DEFAULT_PROPS} />, { wrapper });

      const link = getByRole('link', {
        name: 'in_person_proofing.body.prepare.privacy_disclaimer_link links.new_tab',
      }) as HTMLAnchorElement;

      expect(link.href).to.equal(securityAndPrivacyHowItWorksURL);
    });
  });

  context('in the NDS layout', () => {
    const ndsWrapper: ComponentType = ({ children }) => (
      <MarketingSiteContextProvider
        helpCenterRedirectURL="http://example.com/redirect/"
        securityAndPrivacyHowItWorksURL="http://example.com/security-and-privacy-how-it-works"
      >
        <InPersonContext.Provider
          value={{
            locationsURL: 'https://localhost:3000/unused',
            inPersonOutageMessageEnabled: false,
            optedInToInPersonProofing: false,
            usStatesTerritories: [],
            ndsLayout: true,
          }}
        >
          {children}
        </InPersonContext.Provider>
      </MarketingSiteContextProvider>
    );

    it('renders the NDS heading, intro and steps', () => {
      const { getByRole, getByText, container } = render(
        <InPersonPrepareStep {...DEFAULT_PROPS} />,
        { wrapper: ndsWrapper },
      );

      expect(container.querySelector('section.auth.auth--form-page')).to.exist();
      expect(
        getByRole('heading', { level: 1, name: 'in_person_proofing.headings.prepare' }),
      ).to.exist();
      expect(
        getByText('nds.post_office.prepare.intro').parentElement!.classList.contains(
          'auth__intro-description',
        ),
      ).to.be.true();
      expect(container.querySelector('hr.divider')).to.exist();
      const steps = Array.from(container.querySelectorAll('ol.list > li')).map(
        (li) => li.textContent,
      );
      expect(steps).to.deep.equal([
        'nds.post_office.prepare.step_post_office',
        'nds.post_office.prepare.step_details',
        'nds.post_office.prepare.step_phone',
      ]);
    });

    it('omits the legacy intro paragraph the NDS frame replaces', () => {
      const { queryByText } = render(<InPersonPrepareStep {...DEFAULT_PROPS} />, {
        wrapper: ndsWrapper,
      });

      expect(queryByText('in_person_proofing.body.prepare.verify_step_about')).not.to.exist();
    });

    it('keeps the privacy disclaimer and its link', () => {
      const { getByRole, container } = render(<InPersonPrepareStep {...DEFAULT_PROPS} />, {
        wrapper: ndsWrapper,
      });

      const disclaimer = container.querySelector('p.copy.copy--muted')!;
      expect(disclaimer.textContent).to.contain(
        'in_person_proofing.body.prepare.privacy_disclaimer',
      );
      expect(disclaimer.textContent).to.contain(
        'in_person_proofing.body.prepare.privacy_disclaimer_questions',
      );
      const link = getByRole('link', {
        name: /in_person_proofing\.body\.prepare\.privacy_disclaimer_link/,
      }) as HTMLAnchorElement;
      expect(link.href).to.equal('http://example.com/security-and-privacy-how-it-works');
      expect(disclaimer.contains(link)).to.be.true();
      expect(disclaimer.nextElementSibling!.classList.contains('auth__actions')).to.be.true();
    });

    it('keeps the troubleshooting options as NDS tertiary buttons below the actions', () => {
      const { getByRole, container } = render(<InPersonPrepareStep {...DEFAULT_PROPS} />, {
        wrapper: ndsWrapper,
      });

      const options = container.querySelector('div.troubleshooting-options')!;
      expect(options.previousElementSibling!.classList.contains('auth__actions')).to.be.true();
      expect(
        getByRole('heading', {
          level: 2,
          name: 'components.troubleshooting_options.default_heading',
        }),
      ).to.exist();
      [
        'idv.troubleshooting.options.learn_more_verify_in_person',
        'idv.troubleshooting.options.learn_more_verify_by_phone_in_person',
      ].forEach((text) => {
        const link = getByRole('link', { name: `${text} links.new_tab` }) as HTMLAnchorElement;
        expect(options.contains(link)).to.be.true();
        expect(link.classList.contains('usa-button--tertiary')).to.be.true();
        expect(link.target).to.equal('_blank');
        expect(link.href).to.contain('http://example.com/redirect/');
      });
      expect(container.querySelector('section.troubleshooting-options')).not.to.exist();
    });

    it('renders a primary Continue submit button and a tertiary Back link-button', async () => {
      const toPreviousStep = sinon.stub();
      const { getByRole } = render(
        <InPersonPrepareStep {...DEFAULT_PROPS} toPreviousStep={toPreviousStep} />,
        { wrapper: ndsWrapper },
      );

      const continueButton = getByRole('button', { name: 'forms.buttons.continue' });
      expect(continueButton.getAttribute('type')).to.equal('submit');
      expect(continueButton.classList.contains('usa-button--lg')).to.be.true();

      const back = getByRole('link', { name: 'forms.buttons.back' });
      expect(back.classList.contains('usa-button--tertiary')).to.be.true();
      await userEvent.click(back);
      expect(toPreviousStep).to.have.been.calledOnce();
    });
    it('shows the spinner and ignores presses on Continue while the step submits', async () => {
      const onSubmit = sinon.stub().callsFake((event) => event.preventDefault());
      const { getByRole } = render(
        <FormStepsContext.Provider
          value={{
            isLastStep: false,
            changeStepCanComplete: () => {},
            isSubmitting: true,
            onPageTransition: () => {},
          }}
        >
          <form onSubmit={onSubmit}>
            <InPersonPrepareStep {...DEFAULT_PROPS} />
          </form>
        </FormStepsContext.Provider>,
        { wrapper: ndsWrapper },
      );

      const continueButton = getByRole('button', { name: 'forms.buttons.continue' });
      expect(continueButton.getAttribute('aria-disabled')).to.equal('true');
      expect(continueButton.classList.contains('usa-button--active')).to.be.true();
      expect(continueButton.querySelector('.nds-spinner[aria-hidden="true"]')).to.exist();

      await userEvent.click(continueButton);
      expect(onSubmit).not.to.have.been.called();
    });

    it('renders a plain Continue label when not submitting', () => {
      const { getByRole } = render(<InPersonPrepareStep {...DEFAULT_PROPS} />, {
        wrapper: ndsWrapper,
      });

      const continueButton = getByRole('button', { name: 'forms.buttons.continue' });
      expect(continueButton.hasAttribute('aria-disabled')).to.be.false();
      expect(continueButton.querySelector('.nds-spinner')).not.to.exist();
    });

    it('passes focus from the page section to the heading on arrival', () => {
      const { container, getByRole } = render(<InPersonPrepareStep {...DEFAULT_PROPS} />, {
        wrapper: ndsWrapper,
      });

      const section = container.querySelector('section.auth') as HTMLElement;
      section.setAttribute('tabindex', '-1');
      section.focus();

      expect(document.activeElement).to.equal(
        getByRole('heading', { level: 1, name: 'in_person_proofing.headings.prepare' }),
      );
    });
  });
});
