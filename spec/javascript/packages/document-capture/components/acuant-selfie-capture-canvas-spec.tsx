import type { ComponentProps, ComponentType, ContextType } from 'react';
import BaseAcuantSelfieCaptureCanvas from '@18f/identity-document-capture/components/acuant-selfie-capture-canvas';
import { AcuantContext, DeviceContext } from '@18f/identity-document-capture';
import { render } from '../../../support/document-capture';

// Specs render these components with only the props relevant to each case.
const AcuantSelfieCaptureCanvas = BaseAcuantSelfieCaptureCanvas as ComponentType<
  Partial<ComponentProps<typeof BaseAcuantSelfieCaptureCanvas>>
>;

// Specs only provide `isReady`; the remaining Acuant context members are unused.
const acuantContextValue = (isReady: boolean) =>
  ({ isReady }) as Partial<ContextType<typeof AcuantContext>> as ContextType<typeof AcuantContext>;

it('shows the loading spinner when the script hasnt loaded', () => {
  const { container } = render(
    <DeviceContext.Provider value={{ isMobile: true }}>
      <AcuantContext.Provider value={acuantContextValue(false)}>
        <AcuantSelfieCaptureCanvas />
      </AcuantContext.Provider>
    </DeviceContext.Provider>,
  );

  expect(container.querySelector('#acuant-face-capture-container')).to.exist();
  expect(container.querySelector('.acuant-capture-canvas__spinner')).to.exist();
});

it('shows the Acuant div when the script has loaded', () => {
  const { container } = render(
    <DeviceContext.Provider value={{ isMobile: true }}>
      <AcuantContext.Provider value={acuantContextValue(true)}>
        <AcuantSelfieCaptureCanvas />
      </AcuantContext.Provider>
    </DeviceContext.Provider>,
  );

  expect(container.querySelector('#acuant-face-capture-container')).to.exist();
  expect(container.querySelector('.acuant-capture-canvas__spinner')).not.to.exist();
});

it('shows the fullscreen close button before acuant is hydrated in', () => {
  // Render the AcuantSelfieCaptureCanvas component with some text
  const imageCaptureText = 'Face not found';
  const { rerender, container, queryByRole } = render(
    <DeviceContext.Provider value={{ isMobile: true }}>
      <AcuantContext.Provider value={acuantContextValue(true)}>
        <AcuantSelfieCaptureCanvas imageCaptureText={imageCaptureText} />
      </AcuantContext.Provider>
    </DeviceContext.Provider>,
  );
  // Check that the button exists
  expect(queryByRole('button')).to.exist();

  // Mock how Acuant sets up the dom by creating this structure of divs
  // '#acuant-face-capture-container>#acuant-face-capture-camera>#cameraContainer'
  const acuantFaceCaptureDiv = document.createElement('div');
  acuantFaceCaptureDiv.id = 'acuant-face-capture-camera';
  const acuantFaceCaptureContainer = container.querySelector('#acuant-face-capture-container')!;
  acuantFaceCaptureContainer.appendChild(acuantFaceCaptureDiv);
  expect(
    container.querySelector('#acuant-face-capture-container>#acuant-face-capture-camera'),
  ).to.exist();

  // Mock how Acuant sets up the shadow dom with the #cameraContainer div inside it
  const cameraContainer = document.createElement('div');
  cameraContainer.id = 'cameraContainer';
  const shadow = container
    .querySelector('#acuant-face-capture-camera')!
    .attachShadow({ mode: 'open' });
  shadow.appendChild(cameraContainer);

  // Rerender the component, the shadow dom continues to exist
  const newImageCaptureText = 'Too many faces';
  rerender(
    <DeviceContext.Provider value={{ isMobile: true }}>
      <AcuantContext.Provider value={acuantContextValue(true)}>
        <AcuantSelfieCaptureCanvas imageCaptureText={newImageCaptureText} />
      </AcuantContext.Provider>
    </DeviceContext.Provider>,
  );
  // The button now disappears
  expect(queryByRole('button')).not.to.exist();
});
