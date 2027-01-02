import { trackEvent as defaultTrackEvent } from '@18f/identity-analytics';

export interface IncodeSession {
  token: string;
}

export interface IncodeCaptureIdOptions {
  session: IncodeSession;
  onSuccess: () => void | Promise<void>;
  onError?: (error: unknown) => void;
}

export interface IncodeCaptureIdResult {
  close: () => void;
}

export interface IncodeSdkInstance {
  initialize?: () => Promise<void>;
  sendFingerprint?: (options: { token: string }) => Promise<unknown>;
  renderCaptureId: (
    container: HTMLElement,
    options: IncodeCaptureIdOptions,
  ) => IncodeCaptureIdResult | void;
  processId: (options: { token: string }) => Promise<unknown>;
}

export interface IncodeOnBoardingGlobal {
  create: (config: { apiURL?: string }) => IncodeSdkInstance;
}

declare global {
  interface Window {
    OnBoarding?: IncodeOnBoardingGlobal;
    initializeIncodeDocumentCapture?: typeof initialize;
  }
}

export interface InitializeOptions {
  root?: ParentNode;
  onBoarding?: IncodeOnBoardingGlobal;
  navigate?: (url: string) => void;
  trackEvent?: (event: string, payload?: Record<string, unknown>) => void;
}

function defaultNavigate(url: string) {
  window.location.href = url;
}

function extractErrorCodes(error: unknown): string[] | undefined {
  if (!error) {
    return undefined;
  }
  if (typeof error === 'string') {
    return [error];
  }
  if (typeof error === 'object') {
    const err = error as Record<string, unknown>;
    if (Array.isArray(err.errorCodes)) {
      return err.errorCodes.map(String);
    }
    const candidate = err.code ?? err.type ?? err.message;
    if (candidate) {
      return [String(candidate)];
    }
  }
  return undefined;
}

export async function initialize({
  root = document,
  onBoarding = window.OnBoarding,
  navigate = defaultNavigate,
  trackEvent = defaultTrackEvent,
}: InitializeOptions = {}) {
  const appRoot = root.querySelector<HTMLElement>('#incode-document-capture');
  const cameraContainer = root.querySelector<HTMLElement>('#incode-camera-container');

  if (!appRoot || !cameraContainer || !onBoarding) {
    return;
  }

  const {
    idType = '',
    apiUrl = '',
    flowId = '',
    interviewId = '',
    sessionToken = '',
    updateUrl = '',
  } = appRoot.dataset;
  if (!sessionToken) {
    return;
  }

  const basePayload: Record<string, unknown> = {
    id_type: idType || undefined,
    flow_id: flowId || undefined,
    interview_id: interviewId || undefined,
  };

  const incode = onBoarding.create({
    apiURL: apiUrl,
  });

  try {
    if (typeof incode.initialize === 'function') {
      await incode.initialize();
    }
  } catch (error) {
    trackEvent('idv_incode_sdk_initialized', {
      ...basePayload,
      success: false,
      error_codes: extractErrorCodes(error),
    });
    return;
  }

  if (typeof incode.sendFingerprint === 'function') {
    await incode.sendFingerprint({ token: sessionToken }).catch(() => undefined);
  }

  trackEvent('idv_incode_sdk_initialized', {
    ...basePayload,
    success: true,
  });

  const session: IncodeSession = { token: sessionToken };

  const completeSubmission = async () => {
    try {
      await incode.processId({ token: session.token });
      trackEvent('idv_incode_process_id_completed', {
        ...basePayload,
        success: true,
      });
    } catch (error) {
      trackEvent('idv_incode_process_id_completed', {
        ...basePayload,
        success: false,
        error_codes: extractErrorCodes(error),
      });
    }
    navigate(updateUrl);
  };

  // renderCaptureId captures both sides of a state ID (or the passport photo page)
  // in a single call. The document type is determined by the Incode Dashboard flow
  // associated with the session's configurationId, so no per-side branching is needed.
  incode.renderCaptureId(cameraContainer, {
    session,
    onSuccess: () => {
      trackEvent('idv_incode_id_capture_completed', basePayload);
      return completeSubmission();
    },
    onError: (error) => {
      trackEvent('idv_incode_image_capture_failed', {
        ...basePayload,
        error_codes: extractErrorCodes(error),
      });
    },
  });
}

if (typeof window !== 'undefined') {
  window.initializeIncodeDocumentCapture = initialize;
}

if (process.env.NODE_ENV !== 'test') {
  initialize();
}
