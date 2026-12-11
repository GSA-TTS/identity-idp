import { trackEvent as defaultTrackEvent } from '@18f/identity-analytics';

export type IncodeIdType = 'state_id_card' | 'passport' | 'passport_card';

export interface IncodeSession {
  token: string;
}

export interface IncodeCameraOptions {
  token: IncodeSession;
  onSuccess: () => void | Promise<void>;
  onError?: (error: unknown) => void;
}

export interface IncodeSdkInstance {
  initialize?: () => Promise<void>;
  sendFingerprint?: (options: { token: string }) => Promise<unknown>;
  sendGeolocation?: (options: { token: string }) => Promise<unknown>;
  renderCamera: (
    side: 'front' | 'back' | 'passport',
    container: HTMLElement,
    options: IncodeCameraOptions,
  ) => void;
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

function extractStringMetadata(value: unknown, key: string): string | undefined {
  if (typeof value === 'string') {
    return value;
  }
  if (value && typeof value === 'object') {
    const record = value as Record<string, unknown>;
    if (typeof record[key] === 'string') {
      return record[key];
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

  let fingerprint: string | undefined;
  if (typeof incode.sendFingerprint === 'function') {
    const fpResult = await incode.sendFingerprint({ token: sessionToken }).catch(() => undefined);
    fingerprint = extractStringMetadata(fpResult, 'fingerprint');
  }

  let geolocation: string | undefined;
  if (typeof incode.sendGeolocation === 'function') {
    const geoResult = await incode.sendGeolocation({ token: sessionToken }).catch(() => undefined);
    geolocation = extractStringMetadata(geoResult, 'location');
  }

  trackEvent('idv_incode_sdk_initialized', {
    ...basePayload,
    success: true,
    fingerprint,
    geolocation,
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

  if (idType === 'passport') {
    incode.renderCamera('passport', cameraContainer, {
      token: session,
      onSuccess: () => {
        trackEvent('idv_incode_passport_image_added', basePayload);
        return completeSubmission();
      },
      onError: (error) => {
        trackEvent('idv_incode_image_capture_failed', {
          ...basePayload,
          side: 'passport',
          error_codes: extractErrorCodes(error),
        });
      },
    });
    return;
  }

  if (idType === 'state_id_card' || idType === 'passport_card') {
    incode.renderCamera('front', cameraContainer, {
      token: session,
      onSuccess: () => {
        trackEvent('idv_incode_front_image_added', basePayload);
        incode.renderCamera('back', cameraContainer, {
          token: session,
          onSuccess: () => {
            trackEvent('idv_incode_back_image_added', basePayload);
            return completeSubmission();
          },
          onError: (error) => {
            trackEvent('idv_incode_image_capture_failed', {
              ...basePayload,
              side: 'back',
              error_codes: extractErrorCodes(error),
            });
          },
        });
      },
      onError: (error) => {
        trackEvent('idv_incode_image_capture_failed', {
          ...basePayload,
          side: 'front',
          error_codes: extractErrorCodes(error),
        });
      },
    });
  }
}

if (typeof window !== 'undefined') {
  window.initializeIncodeDocumentCapture = initialize;
}

if (process.env.NODE_ENV !== 'test') {
  initialize();
}
