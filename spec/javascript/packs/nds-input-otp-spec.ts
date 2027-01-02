import { inputOtp } from '@18f/identity-design-system';
import { useSandbox } from '@18f/identity-test-helpers';

describe('nds-input-otp', () => {
  const sandbox = useSandbox();

  it('turns on the design system input otp behavior for the page', async () => {
    const on = sandbox.stub(inputOtp, 'on');

    await import('../../../app/javascript/packs/nds-input-otp');

    expect(on).to.have.been.calledOnceWithExactly(document.body);
  });
});
