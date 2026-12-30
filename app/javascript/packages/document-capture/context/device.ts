import { createContext } from 'react';

export interface DeviceContextValue {
  /**
   * Device is a mobile device.
   */
  isMobile: boolean;
}

const DeviceContext = createContext<DeviceContextValue>({ isMobile: false });

DeviceContext.displayName = 'DeviceContext';

export default DeviceContext;
