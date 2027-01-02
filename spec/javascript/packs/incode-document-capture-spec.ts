import sinon from 'sinon';
import {
  initialize,
  type IncodeCaptureIdOptions,
  type IncodeOnBoardingGlobal,
  type IncodeSdkInstance,
} from '../../../app/javascript/packs/incode-document-capture';

describe('incode-document-capture', () => {
  const apiUrl = 'https://fake-incode-api.test/0';
  const flowId = 'test-flow-id';
  const interviewId = 'interview-123';
  const sessionToken = 'incode-session-token';
  const updateUrl = 'https://example.test/verify/incode/document_capture_update';

  afterEach(() => {
    document.body.innerHTML = '';
  });

  function buildPage(token = sessionToken, idType = 'state_id_card') {
    document.body.innerHTML = `
      <div
        id="incode-document-capture"
        data-id-type="${idType}"
        data-api-url="${apiUrl}"
        data-flow-id="${flowId}"
        data-interview-id="${interviewId}"
        data-session-token="${token}"
        data-update-url="${updateUrl}"
      >
        <div id="incode-camera-container"></div>
      </div>
    `;

    return {
      cameraContainer: document.querySelector<HTMLElement>('#incode-camera-container')!,
    };
  }

  function createMockOnBoarding() {
    const sdkInstance = {
      initialize: sinon.stub().resolves(),
      sendFingerprint: sinon.stub().resolves({ fingerprint: 'fp-123' }),
      renderCaptureId: sinon.stub().returns({ close: sinon.stub() }),
      processId: sinon.stub().resolves({ success: true }),
    };

    const onBoarding: IncodeOnBoardingGlobal = {
      create: sinon.stub().returns(sdkInstance as unknown as IncodeSdkInstance),
    };

    return { onBoarding, sdkInstance };
  }

  it('initializes the Incode SDK with apiURL only, sends fingerprint, and logs initialized event', async () => {
    buildPage();
    const { onBoarding, sdkInstance } = createMockOnBoarding();
    const navigate = sinon.stub();
    const trackEvent = sinon.stub();

    await initialize({ onBoarding, navigate, trackEvent });

    expect(onBoarding.create).to.have.been.calledOnceWithExactly({
      apiURL: apiUrl,
    });
    expect(sdkInstance.initialize).to.have.been.calledOnce();
    expect(sdkInstance.sendFingerprint).to.have.been.calledOnceWithExactly({
      token: sessionToken,
    });
    expect(trackEvent).to.have.been.calledWithExactly('idv_incode_sdk_initialized', {
      id_type: 'state_id_card',
      flow_id: flowId,
      interview_id: interviewId,
      success: true,
    });
  });

  it('logs sdk initialized failure with error codes when initialize rejects', async () => {
    buildPage();
    const { onBoarding, sdkInstance } = createMockOnBoarding();
    sdkInstance.initialize.rejects({ code: 'SDK_INIT_FAILED' });
    const navigate = sinon.stub();
    const trackEvent = sinon.stub();

    await initialize({ onBoarding, navigate, trackEvent });

    expect(trackEvent).to.have.been.calledOnceWithExactly('idv_incode_sdk_initialized', {
      id_type: 'state_id_card',
      flow_id: flowId,
      interview_id: interviewId,
      success: false,
      error_codes: ['SDK_INIT_FAILED'],
    });
    expect(sdkInstance.renderCaptureId).not.to.have.been.called();
  });

  it('captures a State ID via renderCaptureId, logs analytics events, and redirects to updateUrl', async () => {
    const { cameraContainer } = buildPage();
    const { onBoarding, sdkInstance } = createMockOnBoarding();
    const navigate = sinon.stub();
    const trackEvent = sinon.stub();

    await initialize({ onBoarding, navigate, trackEvent });

    expect(sdkInstance.renderCaptureId).to.have.been.calledOnce();
    expect(sdkInstance.renderCaptureId.firstCall.args[0]).to.equal(cameraContainer);

    const options = sdkInstance.renderCaptureId.firstCall.args[1] as IncodeCaptureIdOptions;
    expect(options.session).to.deep.equal({ token: sessionToken });
    await options.onSuccess();

    expect(trackEvent).to.have.been.calledWithExactly('idv_incode_id_capture_completed', {
      id_type: 'state_id_card',
      flow_id: flowId,
      interview_id: interviewId,
    });
    expect(trackEvent).to.have.been.calledWithExactly('idv_incode_process_id_completed', {
      id_type: 'state_id_card',
      flow_id: flowId,
      interview_id: interviewId,
      success: true,
    });
    expect(sdkInstance.processId).to.have.been.calledOnceWithExactly({
      token: sessionToken,
    });
    expect(navigate).to.have.been.calledOnceWithExactly(updateUrl);
  });

  it('captures a passport via renderCaptureId, logs analytics events, and redirects to updateUrl', async () => {
    const { cameraContainer } = buildPage(sessionToken, 'passport');
    const { onBoarding, sdkInstance } = createMockOnBoarding();
    const navigate = sinon.stub();
    const trackEvent = sinon.stub();

    await initialize({ onBoarding, navigate, trackEvent });

    expect(sdkInstance.renderCaptureId).to.have.been.calledOnce();
    expect(sdkInstance.renderCaptureId.firstCall.args[0]).to.equal(cameraContainer);

    const options = sdkInstance.renderCaptureId.firstCall.args[1] as IncodeCaptureIdOptions;
    expect(options.session).to.deep.equal({ token: sessionToken });
    await options.onSuccess();

    expect(trackEvent).to.have.been.calledWithExactly('idv_incode_id_capture_completed', {
      id_type: 'passport',
      flow_id: flowId,
      interview_id: interviewId,
    });
    expect(trackEvent).to.have.been.calledWithExactly('idv_incode_process_id_completed', {
      id_type: 'passport',
      flow_id: flowId,
      interview_id: interviewId,
      success: true,
    });
    expect(sdkInstance.processId).to.have.been.calledOnceWithExactly({
      token: sessionToken,
    });
    expect(navigate).to.have.been.calledOnceWithExactly(updateUrl);
  });

  it('logs image capture failure with error codes on renderCaptureId onError', async () => {
    buildPage();
    const { onBoarding, sdkInstance } = createMockOnBoarding();
    const navigate = sinon.stub();
    const trackEvent = sinon.stub();

    await initialize({ onBoarding, navigate, trackEvent });

    const options = sdkInstance.renderCaptureId.firstCall.args[1] as IncodeCaptureIdOptions;
    options.onError?.({ type: 'PERMISSION_DENIED' });

    expect(trackEvent).to.have.been.calledWithExactly('idv_incode_image_capture_failed', {
      id_type: 'state_id_card',
      flow_id: flowId,
      interview_id: interviewId,
      error_codes: ['PERMISSION_DENIED'],
    });
  });

  it('logs process_id failure with error codes and still navigates to updateUrl', async () => {
    buildPage(sessionToken, 'passport');
    const { onBoarding, sdkInstance } = createMockOnBoarding();
    sdkInstance.processId.rejects({ errorCodes: ['PROCESS_FAILED'] });
    const navigate = sinon.stub();
    const trackEvent = sinon.stub();

    await initialize({ onBoarding, navigate, trackEvent });

    const options = sdkInstance.renderCaptureId.firstCall.args[1] as IncodeCaptureIdOptions;
    await options.onSuccess();

    expect(trackEvent).to.have.been.calledWithExactly('idv_incode_process_id_completed', {
      id_type: 'passport',
      flow_id: flowId,
      interview_id: interviewId,
      success: false,
      error_codes: ['PROCESS_FAILED'],
    });
    expect(navigate).to.have.been.calledOnceWithExactly(updateUrl);
  });

  it('is a no-op when required DOM elements, sessionToken, or OnBoarding SDK are not present', async () => {
    buildPage('');
    const { onBoarding, sdkInstance } = createMockOnBoarding();
    const navigate = sinon.stub();
    const trackEvent = sinon.stub();

    await initialize({ onBoarding, navigate, trackEvent });

    expect(sdkInstance.renderCaptureId).not.to.have.been.called();
    expect(navigate).not.to.have.been.called();
    expect(trackEvent).not.to.have.been.called();
  });
});
