import type { ComponentProps, ComponentType, ContextType } from 'react';
import type { SinonSpy } from 'sinon';
import sinon from 'sinon';
import userEvent from '@testing-library/user-event';
import { AnalyticsContext } from '@18f/identity-document-capture';
import BaseWarning from '@18f/identity-document-capture/components/warning';
import { TroubleshootingOptions } from '@18f/identity-components';
import { render } from '../../../support/document-capture';

// The original spec passes `troubleshootingHeading`, which `Warning` does not read.
const Warning = BaseWarning as ComponentType<
  ComponentProps<typeof BaseWarning> & { troubleshootingHeading?: string }
>;

// Specs only provide `trackEvent`; the remaining analytics context members are unused.
const analyticsValue = (trackEvent: SinonSpy) =>
  ({ trackEvent }) as Partial<ContextType<typeof AnalyticsContext>> as ContextType<
    typeof AnalyticsContext
  >;

describe('document-capture/components/warning', () => {
  it('renders a warning', async () => {
    const actionOnClick = sinon.spy();
    const trackEvent = sinon.spy();

    const { getByRole, getByText } = render(
      <AnalyticsContext.Provider value={analyticsValue(trackEvent)}>
        <Warning
          heading="Oops!"
          actionText="Try again"
          actionOnClick={actionOnClick}
          troubleshootingHeading="Having trouble?"
          troubleshootingOptions={
            <TroubleshootingOptions
              heading="Having trouble?"
              options={[{ text: 'Get help', url: '/' }]}
            />
          }
          location="example"
        >
          Something went wrong
        </Warning>
      </AnalyticsContext.Provider>,
    );

    const tryAgainButton = getByRole('button', { name: 'Try again' });
    await userEvent.click(tryAgainButton);

    expect(getByRole('heading', { name: 'Oops!' })).to.exist();
    expect(tryAgainButton).to.exist();
    expect(actionOnClick).to.have.been.calledOnce();
    expect(trackEvent).to.have.been.calledWith('IdV: warning action triggered', {
      location: 'example',
    });
    expect(getByText('Something went wrong')).to.exist();
    expect(getByRole('heading', { name: 'Having trouble?' })).to.exist();
    expect(getByRole('link', { name: 'Get help' }).getAttribute('href')).to.equal('/');
  });
});
