# `@18f/identity-countdown`

Custom elements for countdown interface elements.

## Usage

### Countdown

Importing the element will register the `<lg-countdown>` custom element:

```ts
import '@18f/identity-countdown/countdown-element';
```

The custom element will implement the countdown behavior, but all markup must already exist.

```html
<lg-countdown
  data-expiration="2022-12-02T14:50:32Z"
  data-update-interval="1000"
  data-start-immediately="true"
>
  0 seconds
</lg-countdown>
```
