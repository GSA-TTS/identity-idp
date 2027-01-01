import { createContext, useContext, useState, useEffect } from 'react';
import type { Dispatch, SetStateAction } from 'react';

type Subscribers = Dispatch<SetStateAction<string | null>>[];

const CookieSubscriberContext = createContext<Map<string, Subscribers>>(new Map());

/**
 * React hook to access and manage a cookie value by name.
 *
 * @param name Cookie name.
 */
function useCookie(
  name: string,
): [value: string | null, setValue: (nextValue: string | null) => void, refreshValue: () => void] {
  const getValue = () =>
    document.cookie
      .split(';')
      .map((part) => part.trim().split('='))
      .find(([key]) => key === name)?.[1] ?? null;

  const subscriptions = useContext(CookieSubscriberContext);
  const [value, setStateValue] = useState(getValue);

  useEffect(() => {
    if (!subscriptions.has(name)) {
      subscriptions.set(name, []);
    }

    const subscribers = subscriptions.get(name) as Subscribers;
    subscribers.push(setStateValue);

    return () => {
      subscribers.splice(subscribers.indexOf(setStateValue), 1);
      if (!subscribers.length) {
        subscriptions.delete(name);
      }
    };
  }, [name]);

  /**
   * Refresh cookie value for all current subscribers.
   */
  function refreshValue() {
    const nextValue = getValue();
    const subscribers = subscriptions.get(name) as Subscribers;
    subscribers.forEach((setSubscriberValue) => setSubscriberValue(nextValue));
  }

  /**
   * @param nextValue Value to set, or null to delete the value.
   */
  function setValue(nextValue: string | null) {
    const cookieValue = nextValue === null ? '; Max-Age=0' : nextValue;
    document.cookie = `${name}=${cookieValue}`;
    refreshValue();
  }

  return [value, setValue, refreshValue];
}

export default useCookie;
