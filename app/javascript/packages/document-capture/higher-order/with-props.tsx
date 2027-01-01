import type { ComponentType } from 'react';

function withProps<B extends object>(boundProps: B) {
  return <P extends object>(Component: ComponentType<P>) =>
    (props: P) => <Component {...boundProps} {...props} />;
}

export default withProps;
