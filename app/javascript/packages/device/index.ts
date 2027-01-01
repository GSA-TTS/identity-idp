/**
 * Returns true if the device is an iPad, or false otherwise.
 *
 * iPadOS devices no longer list the correct user agent. As a proxy, we check for the incorrect
 * one (Macintosh) then test the number of touchpoints, which for iPads will be 5.
 */
export function isIPad(): boolean {
  const { userAgent, maxTouchPoints } = navigator;
  return /ipad/i.test(userAgent) || (/macintosh/i.test(userAgent) && maxTouchPoints === 5);
}

/**
 * Returns true if the device is likely a mobile device, or false otherwise. This is a rough
 * approximation, using device user agent sniffing.
 */
export function isLikelyMobile(): boolean {
  return isIPad() || /iphone|android/i.test(navigator.userAgent);
}

/**
 * Returns true if the current device allows access to camera device APIs.
 */
export function hasMediaAccess(): boolean {
  return !!navigator.mediaDevices;
}

/**
 * Returns true if the current device is assumed to be a mobile device where a camera is available,
 * or false otherwise. This is a rough approximation, using device user agent sniffing and
 * availability of camera device APIs.
 */
export function isCameraCapableMobile(): boolean {
  return isLikelyMobile() && hasMediaAccess();
}
