import {
  accordion,
  animatedMedia,
  banner,
  popoverMenu,
  skipnav,
} from '@18f/identity-design-system';

const components = [accordion, animatedMedia, banner, popoverMenu, skipnav];
components.forEach((component) => component.on());

// Opt-out checkboxes (autocomplete="off", e.g. "Remember this browser") return to their
// rendered state when the browser restores the page from its back/forward cache.
window.addEventListener('pageshow', () => {
  document
    .querySelectorAll<HTMLInputElement>('input[type=checkbox][autocomplete=off]')
    .forEach((input) => {
      input.checked = input.defaultChecked;
    });
});
