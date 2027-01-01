import sinon from 'sinon';
import { render } from '@testing-library/react';
import type { ComponentProps, ComponentType, ReactNode } from 'react';
import BaseCallbackOnMount from '@18f/identity-document-capture/components/callback-on-mount';

// The original spec renders text children, which the component passes through unchanged.
const CallbackOnMount = BaseCallbackOnMount as ComponentType<
  Omit<ComponentProps<typeof BaseCallbackOnMount>, 'children'> & { children?: ReactNode }
>;

describe('document-capture/components/callback-on-mount', () => {
  it('calls callback once on mount', () => {
    const callback = sinon.spy();

    render(<CallbackOnMount onMount={callback} />);

    expect(callback.calledOnce).to.be.true();
  });

  it('renders children', () => {
    const { getByText } = render(<CallbackOnMount onMount={() => {}}>Children</CallbackOnMount>);

    expect(getByText('Children')).to.be.ok();
  });
});
