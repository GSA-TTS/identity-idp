// The NDS Home tab opens with a time-of-day greeting (Figma 447:9806, 721:23460). The server
// can't know the user's local time, so the view renders a neutral greeting that works without
// JavaScript, plus the three localized time-of-day variants as data attributes. This picks the
// variant for the browser's local hour and marks the heading resolved, which fades it in through
// the design system's `.dashboard-home__greeting[data-greeting].is-resolved` transition.
export type GreetingPeriod = 'morning' | 'afternoon' | 'evening';

export function getGreetingPeriod(hour: number): GreetingPeriod {
  if (hour >= 5 && hour < 12) {
    return 'morning';
  }

  if (hour >= 12 && hour < 18) {
    return 'afternoon';
  }

  return 'evening';
}

const DATASET_KEYS: Record<GreetingPeriod, string> = {
  morning: 'greetingMorning',
  afternoon: 'greetingAfternoon',
  evening: 'greetingEvening',
};

export function initialize(root: ParentNode = document, now: Date = new Date()) {
  root
    .querySelectorAll<HTMLElement>('.dashboard-home__greeting[data-greeting]')
    .forEach((heading) => {
      const greeting = heading.dataset[DATASET_KEYS[getGreetingPeriod(now.getHours())]];
      if (greeting) {
        heading.textContent = greeting;
      }

      heading.classList.add('is-resolved');
    });
}

if (process.env.NODE_ENV !== 'test') {
  initialize();
}
